#!/usr/bin/perl
## [:< ##
## invoke-web queue stash tests [ copied sqlite db, mocked api and lease ] ##

use v5.32;
use strict;
use warnings;
use utf8;
use English    qw| -no_match_vars |;
use open       qw| :encoding(UTF-8) |;
use Cwd        qw| abs_path |;
use FindBin    qw| $Bin |;
use File::Copy qw| copy |;
use File::Path qw| make_path |;
use File::Temp qw| tempdir |;
use JSON::PP   qw| encode_json decode_json |;
use Test::More;
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
unshift @INC, "$root/data/lib-path/pm";
require AMOS7::CHKSUM;
require DBI;

my ( %code, %data );
my ( @logs, @sent, $queue_changed );
$code{'base.logs'}             = sub { push @logs, [@_]; return TRUE };
$code{'base.time'}             = sub { return 1764800000 };
$code{'base.ntime'}            = sub { return 1764800000000 };
$code{'format.json.decode'}    = sub { return decode_json( $_[0] ) };
$code{'format.json.encode'}    = sub { return encode_json( $_[0] ) };
$code{'protocol-7.route-send'} = sub { push @sent, $_[0]; return TRUE };
$code{'invoke-web.gpu_lease.queue_changed'}
    = sub { $queue_changed++; return TRUE };
$code{'invoke-web.gpu_lease.interactive'} = sub { return FALSE };
$code{'invoke-web.gpu_lease.request'}     = sub { return TRUE };

sub load_module {
    my ( $name, $source_name ) = @_;
    $source_name //= $name;
    my $path = "$root/src/$source_name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;

    if ( $name =~ m|\.cmd\.| ) {
        $src = "my \$call = shift // {};\n" . $src;
    }
    my $cref = eval "sub {\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
    return $cref;
}

load_module( 'chk-sum.amos',  'base.chk-sum.amos' );
load_module( 'base32.encode', 'base.base32.encode' );
load_module( 'base32.decode', 'base.base32.decode' );
load_module( 'format.inline-nested.encode',
    'base.format.inline-nested.encode' );
load_module( 'format.inline-nested.decode',
    'base.format.inline-nested.decode' );
load_module($ARG) for qw|
    invoke-web.queue.select
    invoke-web.queue.stash-store
    invoke-web.queue.stash-dependencies
    invoke-web.queue.stash
    invoke-web.queue.stash-resolve
    invoke-web.queue.load
    invoke-web.queue.stash-drop
    invoke-web.queue.stash-idle
    invoke-web.queue.idle-load
    invoke-web.cmd.queue-stash
    invoke-web.cmd.queue-stash-list
    invoke-web.cmd.queue-stash-show
    invoke-web.cmd.queue-load
    invoke-web.cmd.queue-stash-drop
    invoke-web.cmd.queue-stash-idle
    |;

my $tmp_root = "$ENV{'HOME'}/.cache/kimi-test-tmp";
make_path($tmp_root);
my $tmp = tempdir(
    'invoke-web-stash-XXXXXX',
    'DIR'     => $tmp_root,
    'CLEANUP' => 1
);
my $template     = "$tmp/template-invokeai.db";
my $template_dbh = DBI->connect( "dbi:SQLite:dbname=$template", '', '',
    { 'RaiseError' => 1, 'PrintError' => 0, 'AutoCommit' => 1 } );
$template_dbh->do(
    'CREATE TABLE session_queue ( item_id INTEGER PRIMARY KEY, session_id '
        . 'TEXT, batch_id TEXT, session TEXT, status TEXT, priority INTEGER, '
        . 'created_at TEXT, updated_at TEXT, completed_at TEXT, '
        . 'error_message TEXT, origin TEXT, retried_from_item_id INTEGER )' );
$template_dbh->do('CREATE TABLE images ( image_name TEXT PRIMARY KEY )');
$template_dbh->do("INSERT INTO images VALUES ( 'original.png' )");
$template_dbh->disconnect;
my $db_path = "$tmp/invokeai.db";
copy( $template, $db_path ) or die "cannot copy test db : $OS_ERROR";
my $dbh = DBI->connect( "dbi:SQLite:dbname=$db_path", '', '',
    { 'RaiseError' => 1, 'PrintError' => 0, 'AutoCommit' => 1 } );
$code{'invoke-web.queue.db'}        = sub { return $dbh };
$data{'invoke-web.queue.stash_dir'} = "$tmp/stashes";

my $available = TRUE;
$code{'invoke-web.api'} = sub {
    return {
        'ok'   => TRUE,
        'data' => {
            'models' => [
                { 'key' => 'model-a', 'name' => 'Model A' },
                $available ? { 'key' => 'lora-a', 'name' => 'Lora A' } : (),
            ]
        },
    };
};

sub session {
    my $id = shift;
    return JSON::PP->new->canonical->encode(
        {   'graph' => {
                'nodes' => {
                    'loader' => {
                        'type'  => 'model_loader',
                        'model' =>
                            { 'key' => 'model-a', 'name' => 'Model A' },
                    },
                    'lora' => {
                        'type'   => 'model_lora_loader',
                        'lora'   => { 'key' => 'lora-a', 'name' => 'Lora A' },
                        'weight' => 1,
                    },
                    'denoise' =>
                        { 'type' => 'denoise_latents', 'steps' => 8 },
                    'reference' => {
                        'type'  => 'image',
                        'image' => { 'image_name' => 'original.png' },
                    },
                },
            },
            'source' => $id,
        }
    );
}
for my $id ( 1 .. 3 ) {
    $dbh->do(
        'INSERT INTO session_queue ( item_id, session_id, batch_id, session, '
            . 'status, priority, created_at, origin ) '
            . "VALUES ( ?, ?, 'batch-a', ?, 'pending', ?, 'now', 'test' )",
        undef, $id, "session-$id", session($id), $id
    );
}

my $stashed = $code{'invoke-web.queue.stash'}
    ->( $dbh, { 'last' => 2 }, 'evening', TRUE, 7 );
ok( !exists $stashed->{'error'}, 'last=N stash completes' );
my $evening = $stashed->{'stash'};
is( $evening->{'item_count'},  2,  'stash records its item count' );
is( $evening->{'total_steps'}, 16, 'stash sums denoise steps' );
like( $evening->{'id'}, qr|^[A-Z2-7]{7}$|, 'stash id is an AMOS checksum' );
is( $evening->{'models'},     'model-a', 'model dependency is native text' );
is( $evening->{'loras'},      'lora-a',  'lora dependency is native text' );
is( $evening->{'ref_images'}, 'original.png', 'reference image is recorded' );
is( $dbh->selectrow_array(
        "SELECT COUNT(*) FROM session_queue WHERE status = 'pending'"),
    1,
    'selected pending rows leave the queue'
);
my $saved_evening
    = $code{'invoke-web.queue.stash-store'}->( 'read', $evening->{'id'} );
is( $saved_evening->{'items'}[0]{'session'},
    session(2), 'native file preserves the exact rendering payload' );
ok( -f "$tmp/stashes/$evening->{'id'}.p7",
    'each stash is one native record file in the test tmpdir' );
is( $dbh->selectrow_array(
              "SELECT COUNT(*) FROM sqlite_master WHERE name IN ( "
            . "'invoke_web_queue_stashes', "
            . "'invoke_web_queue_stash_items' )"
    ),
    0,
    'stash persistence adds no tables to invoke.ai database'
);

my $large_session = qq|{"prompt":"quoted \\" and €\\n"}\n| x 2000;
my $special_row   = {
    'item_id'       => 42,
    'session_id'    => "first line\n\"quoted\" €",
    'batch_id'      => undef,
    'session'       => $large_session,
    'status'        => 'pending',
    'priority'      => 0,
    'created_at'    => "two  spaces\nthird ☃",
    'completed_at'  => undef,
    'error_message' => '',
    'origin'        => 'native',
};
my $special = {
    'id'          => 'SPECIAL',
    'name'        => 'Unicode €',
    'created_at'  => 17,
    'idle'        => 0,
    'priority'    => 0,
    'item_count'  => 1,
    'total_steps' => 13,
    'models'      => '',
    'loras'       => undef,
    'ref_images'  => '',
    'columns'     => [ grep { $ARG ne 'item_id' } sort keys %{$special_row} ],
    'items'       => [$special_row],
};
$code{'invoke-web.queue.stash-store'}->( 'write', $special );
my $special_read
    = $code{'invoke-web.queue.stash-store'}->( 'read', 'SPECIAL' );
is_deeply( $special_read->{'items'}[0],
    $special_row,
    'inline-nested row round trip preserves every value exactly' );
ok( exists $special_read->{'items'}[0]{'batch_id'}
        && !defined $special_read->{'items'}[0]{'batch_id'},
    'a NULL column remains NULL and distinct from an empty value'
);
ok( defined $special_read->{'items'}[0]{'error_message'}
        && $special_read->{'items'}[0]{'error_message'} eq '',
    'an empty column remains defined and empty'
);
is( length $special_read->{'items'}[0]{'session'},
    length $large_session,
    'a large session string retains its exact byte length'
);
$code{'invoke-web.queue.stash-store'}->( 'delete', 'SPECIAL' );

my $morning = $code{'invoke-web.cmd.queue-stash'}
    ->( { 'args' => 'morning :all: :idle:' } );
is( $morning->{'mode'}, 'size', 'queue-stash command accepts :all:' );
is( $dbh->selectrow_array(
        "SELECT COUNT(*) FROM session_queue WHERE status = 'pending'"),
    0,
    ':all: leaves no pending rows'
);
my $shown
    = $code{'invoke-web.cmd.queue-stash-show'}->( { 'args' => 'evening' } );
like(
    $shown->{'data'},
    qr|dependencies : ready|,
    'show reports ready dependencies'
);
like(
    $shown->{'data'},
    qr|row 1 : session session-3|,
    'show retains original item order'
);

$available = FALSE;
my $refused
    = $code{'invoke-web.queue.load'}->( $dbh, 'evening', 'front', FALSE );
like( $refused->{'error'}, qr|loras:lora-a|,
    'manual load names missing dependencies' );
is( $dbh->selectrow_array(
        "SELECT COUNT(*) FROM session_queue WHERE status = 'pending'"),
    0,
    'unmet dependencies cause no load attempt'
);
$available = TRUE;
my $loaded
    = $code{'invoke-web.cmd.queue-load'}->( { 'args' => 'evening :front:' } );
is( $loaded->{'mode'}, 'size',
    'manual front load succeeds when dependencies return' );
my $front = $dbh->selectall_arrayref(
    "SELECT item_id, session FROM session_queue WHERE status = 'pending' "
        . 'ORDER BY priority DESC, item_id ASC',
    { 'Slice' => {} }
);
is_deeply(
    [ map { $ARG->{'item_id'} } @$front ],
    [ 4, 5 ],
    'load allocates fresh item ids'
);
is( $front->[0]{'session'},
    session(2), 'front load keeps the first item first' );
like( $loaded->{'data'}, qr|stash retained|,
    'manual load retains the stash' );

my $back = $code{'invoke-web.queue.load'}
    ->( $dbh, $evening->{'id'}, 'back', FALSE );
ok( !exists $back->{'error'}, 'a retained stash can load again by id' );
my $ordered
    = $dbh->selectcol_arrayref(
          "SELECT session FROM session_queue WHERE status = 'pending' "
        . 'ORDER BY priority DESC, item_id ASC' );
is_deeply(
    $ordered,
    [ session(2), session(3), session(2), session(3) ],
    'back load appends duplicate work in original order'
);

my $idle_off = $code{'invoke-web.cmd.queue-stash-idle'}
    ->( { 'args' => 'evening off' } );
is( $idle_off->{'mode'}, 'true', 'idle flag can be switched off' );
$code{'invoke-web.cmd.queue-stash-idle'}->( { 'args' => 'evening prio=9' } );
$dbh->do('DELETE FROM session_queue');
$code{'invoke-web.gpu_lease.interactive'} = sub { return TRUE };
ok( !$code{'invoke-web.queue.idle-load'}->(),
    'active interaction blocks idle-load'
);
$code{'invoke-web.gpu_lease.interactive'}      = sub { return FALSE };
$data{'invoke-web.gpu_lease.handover_waiting'} = TRUE;
ok( !$code{'invoke-web.queue.idle-load'}->(),
    'a requested handover wins over idle-load'
);
$data{'invoke-web.gpu_lease.handover_waiting'} = FALSE;
my $idle = $code{'invoke-web.queue.idle-load'}->();
is( $idle->{'stash'}{'name'},
    'evening', 'priority override selects the idle stash' );
is( scalar $idle->{'item_ids'}->@*,
    2, 'idle-load restores the selected stash' );
ok( scalar( grep { $ARG->{'command'} eq 'notify.info' } @sent ) > 0,
    'idle-load sends notify.info' );
$code{'invoke-web.cmd.queue-stash-drop'}->( { 'args' => 'evening' } );
$dbh->do('DELETE FROM session_queue');
my $next_idle = $code{'invoke-web.queue.idle-load'}->();
is( $next_idle->{'stash'}{'name'},
    'morning',
    'the next idle stash loads after the higher priority stash is dropped' );
my $dropped
    = $code{'invoke-web.cmd.queue-stash-drop'}->( { 'args' => 'morning' } );
is( $dropped->{'mode'}, 'true', 'stash-drop removes a retained stash' );
is( $dbh->selectrow_array(
        "SELECT COUNT(*) FROM session_queue WHERE status = 'pending'"),
    1,
    'dropping a stash does not remove restored queue rows'
);

$dbh->do(
    'INSERT INTO session_queue ( item_id, session_id, batch_id, session, '
        . "status, priority, created_at, origin ) VALUES ( 99, 'session-99', "
        . "'batch-a', ?, 'pending', 99, 'now', 'test' )",
    undef, session(99)
);
my $working_select = $code{'invoke-web.queue.select'};
$code{'invoke-web.queue.select'} = sub {
    my $result = $working_select->(@_);
    $dbh->do("UPDATE session_queue SET status = 'held' WHERE item_id = 99");
    return $result;
};
my $failed_stash = $code{'invoke-web.queue.stash'}
    ->( $dbh, { 'items' => [99] }, 'delete-fails', FALSE, 0 );
like(
    $failed_stash->{'error'},
    qr|queue stash rolled back|,
    'a failed pending-row delete rolls back the stash'
);
my @remaining_records = glob "$tmp/stashes/*.p7";
is( scalar @remaining_records,
    0, 'failed queue deletion removes the newly written native record' );
is( $dbh->selectrow_array(
        'SELECT status FROM session_queue WHERE item_id = 99'),
    'held',
    'the failed delete transaction leaves the queue row intact'
);

open( my $zenka_fh, '<', "$root/cfg/zenki/invoke-web/zenka.v7" )
    or die $OS_ERROR;
my $zenka = do { local $RS = undef; <$zenka_fh> };
close $zenka_fh;
for my $command (
    qw| queue-stash queue-stash-list queue-stash-show queue-load queue-stash-drop queue-stash-idle |
) {
    like(
        $zenka,
        qr|access\.cmd\.usr\.cube =.*\b\Q$command\E\b|s,
        "$command is publicly routed"
    );
}
ok( !$template_dbh->ping, 'template db remained closed throughout the test' );
$dbh->disconnect;
done_testing;

#,,,,,,,,,.,,,.,.,,..,.,.,,..,...,.,,,.,.,.,.,..,,...,...,...,..,,.,,,...,.,,,
#NZFGCULSSWMVGSOKNC4GBLSX3OTWP2BYDBURI2JCT6VHYFRYNY4UEAXC73WV4EROIE6Q7Z4AYURJK
#\\\|P5AYZK65CNRCEFE7JEI6DEAQGAXCGZXFVCYUUOCJSK65EQGRNCQ \ / AMOS7 \ YOURUM ::
#\[7]24C7BOSAMQTG32D34HXY7GLNYWHFJ2ZUQKD3IKYCFNLCN6TVTYDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
