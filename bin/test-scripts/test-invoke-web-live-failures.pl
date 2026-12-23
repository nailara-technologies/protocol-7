#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## invoke-web renewal, queue locking, v7 holds and recovery requeue ##

use Test::More;
use DBI;
use POSIX ();
use File::Spec;
use File::Temp  qw| tempdir |;
use Time::HiRes qw| time |;
use Cwd         qw| abs_path |;
use FindBin     qw| $RealBin |;

BEGIN {
    my $root = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir(
                $RealBin, File::Spec->updir, File::Spec->updir
            )
        )
    );
    $main::root_path = $root;
}
use constant TRUE  => 5;
use constant FALSE => 0;

my $root_path = $main::root_path;
our %code;
our %data;
my $dbh;
my $lease_state = qw| live |;
my $write_fails = FALSE;
my $release_calls;
my ( @logs, @sent, @timers, @api_calls, @unlinks );
my %state_files;

sub translate_code {
    my $code = shift;
    $code =~ s|<\[(\$[A-Za-z]\w*)\]>(?=\s*->)|"\$code{$1}"|eg;
    $code =~ s|<\[(\$[A-Za-z]\w*)\]>|"\$code{$1}->()"|eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $code =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $code;
}

sub load_module {
    my $name = shift;
    my $path = File::Spec->catfile( $root_path, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $src = <$fh>;
    close $fh;
    $src =~ s{\n#[^\n]*\z}{\n} while $src =~ m{\n#[,\[\\|:][^\n]*\z};
    my @seg = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $src, -1;

    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $sub = eval "sub { ${\(join '', @seg)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

load_module($ARG) for qw| invoke-web.gpu_lease.handler.renew
    invoke-web.gpu_lease.handler.processor_poll
    invoke-web.handler.queue_watch invoke-web.queue.hold
    invoke-web.queue.release invoke-web.recover.requeue |;

{

    package FakeTimer;
    sub new       { bless { 'active' => $_[1] // 1 }, $_[0] }
    sub cancel    { $_[0]->{'active'} = 0 }
    sub is_active { $_[0]->{'active'} }
}

$code{'base.time'} = sub {1000};
$code{'base.logs'} = sub {
    my $level = shift;
    push @logs, [ $level, sprintf shift, @ARG ];
    return TRUE;
};
$code{'base.cfg_bool'}   = sub {FALSE};
$code{'event.add_timer'} = sub {
    push @timers, $_[0];
    return FakeTimer->new;
};
$code{'protocol-7.route-send'} = sub { push @sent, $_[0]; return TRUE };
$code{'invoke-web.recover.lease_state'}   = sub {$lease_state};
$code{'invoke-web.recover.release_lease'} = sub {
    $release_calls++;
    return TRUE;
};
$code{'invoke-web.api_async'} = sub { push @api_calls, [@ARG]; return TRUE };
$code{'invoke-web.retried'}   = sub { {} };
$code{'invoke-web.queue.db'}  = sub {$dbh};
$code{'invoke-web.gpu_lease.queue_changed'} = sub {TRUE};
$code{'invoke-web.gpu_lease.interactive'}   = sub {FALSE};
$code{'invoke-web.state_name'}              = sub { 'state/' . $_[0] };
$code{'file.zenka_dir.write'}               = sub {
    return undef if $write_fails;
    $state_files{ $_[0] } = $_[1]->$*;
    return length $_[1]->$*;
};
$code{'file.zenka_dir.load'} = sub {
    return defined $state_files{ $_[0] } ? \$state_files{ $_[0] } : undef;
};
$code{'file.zenka_dir.unlink_file'} = sub {
    push @unlinks, $_[0];
    delete $state_files{ $_[0] };
    return TRUE;
};

my $temp_dir = tempdir( CLEANUP => 1 );
my $db_path  = File::Spec->catfile( $temp_dir, 'invokeai-test.db' );
$dbh = DBI->connect( "dbi:SQLite:dbname=$db_path", '', '',
    { 'RaiseError' => 0, 'PrintError' => 0, 'AutoCommit' => 1 } );
ok( defined $dbh, 'isolated sqlite queue database opens' );
$dbh->do('PRAGMA journal_mode = WAL') or die $dbh->errstr;
$dbh->sqlite_busy_timeout(50);
$dbh->do(
    'CREATE TABLE session_queue ( item_id INTEGER PRIMARY KEY, session_id '
        . 'TEXT, status TEXT, priority INTEGER, error_message TEXT, '
        . 'updated_at TEXT, completed_at TEXT, retried_from_item_id INTEGER '
        . ')' )
    or die $dbh->errstr;

sub reset_state {
    %data = (
        'invoke-web' => {
            'variant_active'    => 'v7',
            'queue_interactive' => TRUE,
            'queue'             => { 'last_seen' => 0 },
            'gpu_lease'         => { 'holder'    => 'invoke-web' },
        },
        'models' => { 'cfg' => { 'gpu_lease' => { 'timeout' => 45 } } },
    );
    @logs          = ();
    @sent          = ();
    @timers        = ();
    @api_calls     = ();
    @unlinks       = ();
    %state_files   = ();
    $lease_state   = qw| live |;
    $write_fails   = FALSE;
    $release_calls = 0;
}

sub reset_queue {
    $dbh->do('DELETE FROM session_queue') or die $dbh->errstr;
    reset_state();
}

sub add_item {
    my ( $id, $status, $priority ) = @_;
    $dbh->do(
        'INSERT INTO session_queue ( item_id, session_id, '
            . 'status, priority ) VALUES ( ?, ?, ?, ? )',
        undef,
        $id,
        "session-$id",
        $status,
        $priority // 0
    ) or die $dbh->errstr;
}

sub item_status {
    return $dbh->selectrow_array(
        'SELECT status FROM session_queue WHERE item_id = ?',
        undef, $_[0] );
}

sub item_priority {
    return $dbh->selectrow_array(
        'SELECT priority FROM session_queue WHERE item_id = ?',
        undef, $_[0] );
}

reset_state();
$data{'invoke-web'}{'gpu_lease'}{'renew_timer'} = FakeTimer->new(0);
$code{'invoke-web.gpu_lease.handler.processor_poll'}->();
is( scalar @sent, 1, 'a lost renewal chain is restarted after reinit' );
is( $sent[0]->{'command'},
    'models.gpu-lease-renew', 'the restored chain renews the held lease' );
ok( $data{'invoke-web'}{'gpu_lease'}{'renew_timer'}->is_active,
    'the restored renewal timer is active' );
ok( scalar( grep { $ARG->[0] == 0 && $ARG->[1] =~ m|chain lost| } @logs ),
    'renewal chain recovery logs at level zero' );
$code{'invoke-web.gpu_lease.handler.processor_poll'}->();
is( scalar @sent, 1, 'an active renewal chain is not duplicated' );

@logs = @sent = ();
$data{'invoke-web'}{'gpu_lease'}{'holder'} = undef;
is( $code{'invoke-web.gpu_lease.handler.renew'}->(),
    FALSE, 'a non-holder does not renew' );
ok( scalar( grep { $ARG->[0] == 1 && $ARG->[1] =~ m|holder| } @logs ),
    'a holder terminal path logs its reason' );

@logs                                      = ();
$data{'invoke-web'}{'gpu_lease'}{'holder'} = 'invoke-web';
$lease_state                               = qw| release |;
$code{'invoke-web.gpu_lease.handler.renew'}->();
is( $release_calls, 1, 'a dead backend ends renewal through lease release' );
ok( scalar(
        grep { $ARG->[0] == 1 && $ARG->[1] =~ m|no live backend| } @logs
    ),
    'a backend terminal path logs its reason'
);

reset_queue();
add_item( 1, 'pending', 3 );
add_item( 2, 'pending', 0 );
add_item( 3, 'pending', 0 );
$data{'invoke-web'}{'queue'}{'last_seen'} = 1;
$code{'invoke-web.handler.queue_watch'}->();
is( item_priority(1), 3, 'the existing queue priority is untouched' );
is( item_priority(2), 4, 'the first new item moves above the old queue' );
is( item_priority(3), 4, 'one batch shares one front priority' );
is( $data{'invoke-web'}{'queue'}{'last_seen'},
    3, 'a successful queue watch advances its cursor' );
ok( $dbh->{'AutoCommit'}, 'the queue watch leaves no transaction open' );

add_item( $ARG, 'pending', 0 ) for 4 .. 20;
my $lock_dbh = DBI->connect( "dbi:SQLite:dbname=$db_path", '', '',
    { 'RaiseError' => 0, 'PrintError' => 0, 'AutoCommit' => 1 } );
ok( defined $lock_dbh, 'a competing sqlite connection opens' );
$lock_dbh->sqlite_busy_timeout(50);
$lock_dbh->begin_work or die $lock_dbh->errstr;
$lock_dbh->do(
    'UPDATE session_queue SET priority = priority WHERE item_id = 1')
    or die $lock_dbh->errstr;
my $watch_start = time();
$code{'invoke-web.handler.queue_watch'}->();
my $watch_elapsed = time() - $watch_start;
cmp_ok( $watch_elapsed, '<', 2,
    'a locked multi-item watch returns within one short busy wait' );
is( $data{'invoke-web'}{'queue'}{'last_seen'},
    3, 'a locked watch keeps its cursor for the next tick' );
ok( $dbh->{'AutoCommit'}, 'a locked watch leaves no transaction open' );
$lock_dbh->rollback;
$lock_dbh->disconnect;
$code{'invoke-web.handler.queue_watch'}->();
is( $data{'invoke-web'}{'queue'}{'last_seen'},
    20, 'the same watch succeeds after the writer releases its lock' );

reset_queue();
add_item( $ARG, 'pending',     0 ) for 10, 11;
add_item( 12,   'waiting',     0 );
add_item( 13,   'in_progress', 0 );
is( $code{'invoke-web.queue.hold'}->(), 2, 'v7 holds its two pending items' );
is( item_status(10), 'waiting', 'v7 hold uses its valid waiting status' );
is( item_status(11), 'waiting', 'all invoke-web held items use waiting' );
is( item_status(13), 'in_progress',
    'hold leaves the interrupted item readable' );
like( $state_files{'state/held-items'},
    qr{(?m)^10\n11\n$}, 'the state file records the exact held ids' );
unlike( $state_files{'state/held-items'},
    qr{(?m)^12$}, 'an existing v7 workflow parent is not recorded as ours' );
add_item( 14, 'waiting',  0 );
add_item( 15, 'canceled', 0 );
$dbh->do( "UPDATE session_queue SET status = 'canceled', "
        . "completed_at = 'startup-cancel' WHERE item_id = 11" )
    or die $dbh->errstr;
is( $code{'invoke-web.queue.release'}->(),
    2, 'v7 release handles only our ids' );
is( item_status(10), 'pending', 'a waiting invoke-web held item resumes' );
is( item_status(11), 'pending',
    'v7 startup cancellation is undone for our id' );
is( $dbh->selectrow_array(
        'SELECT completed_at FROM session_queue WHERE item_id = 11'),
    undef,
    'restoring a startup-canceled id clears its completion stamp'
);
is( item_status(12), 'waiting',
    'the original workflow parent stays waiting' );
is( item_status(14), 'waiting',
    'a later external waiting item stays waiting' );
is( item_status(15), 'canceled', 'an external canceled item stays canceled' );
is( scalar @unlinks, 1, 'a successful release clears its ownership state' );

reset_queue();
add_item( 20, 'held',    0 );
add_item( 21, 'waiting', 0 );
$state_files{'state/held-items'} = "1\n1000\n";
is( $code{'invoke-web.queue.release'}->(),
    1, 'a legacy state file releases the old private held status' );
is( item_status(20), 'pending', 'the legacy held row becomes pending' );
is( item_status(21), 'waiting',
    'legacy release never touches v7 waiting rows' );

reset_queue();
$data{'invoke-web'}{'variant_active'} = 'default';
add_item( $ARG, 'pending', 0 ) for 30, 31;
add_item( 32,   'waiting', 0 );
add_item( 33,   'held',    0 );
is( $code{'invoke-web.queue.hold'}->(), 2, 'the old fork keeps held status' );
is( item_status(30),                    'held', 'old fork hold uses held' );
add_item( 34, 'held', 0 );
$code{'invoke-web.queue.release'}->();
is( item_status(30), 'pending', 'old fork releases its first recorded item' );
is( item_status(31), 'pending',
    'old fork releases its second recorded item' );
is( item_status(33), 'held',
    'old fork does not release an unrecorded held row' );
is( item_status(34), 'held', 'old fork does not release a later held row' );

reset_queue();
add_item( 40, 'held',    0 );
add_item( 41, 'waiting', 0 );
is( $code{'invoke-web.queue.release'}->(),
    0, 'release without ownership state is a no-op' );
is( item_status(40), 'held',    'an unowned held row is untouched' );
is( item_status(41), 'waiting', 'an unowned waiting row is untouched' );

reset_queue();
add_item( 50, 'pending', 0 );
$write_fails = TRUE;
is( $code{'invoke-web.queue.hold'}->(),
    undef, 'a state write failure refuses the hold' );
is( item_status(50), 'pending', 'a failed ownership write holds nothing' );

reset_state();
$data{'invoke-web'}{'recover'} = { 'time' => 1000, 'interrupted' => [50] };
my @warnings;
{
    local $SIG{'__WARN__'} = sub { push @warnings, @ARG };
    $code{'invoke-web.recover.requeue'}->();
}
is( scalar @warnings,  0, 'a missing recovery kind emits no undef warning' );
is( scalar @api_calls, 1, 'the interrupted item is still re-queued' );
is_deeply( $api_calls[0]->[2],
    [50], 'the recorded interrupted id is retried' );

$dbh->disconnect;
done_testing();

#,,.,,.,,,,,,,.,.,.,,,...,,,.,...,,..,,,.,..,,..,,...,...,...,,.,,,..,,.,,...,
#CWABZWFKHIGO36ARPXE3GTKGLB5NJ7TPSQW2MP77PBMBDW3T3QHIVYNLPAQ6VQJ4ZAMXCKC2W4KDK
#\\\|EIFWZ3MFPYBXH5ROSFIFBVLTW4CIXKWVEJAJV7LOO7RAMNVGOJP \ / AMOS7 \ YOURUM ::
#\[7]7PFC6ZDQXLIZCZU6YCXC6FL5UQJSWAUY2LXJZAS5MKAMUA75MIBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
