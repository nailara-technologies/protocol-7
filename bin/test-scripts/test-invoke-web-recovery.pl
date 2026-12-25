#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## unplanned invoke.ai recovery [ fake timers, routes and backend only ] ##

use Test::More;
use POSIX ();
use File::Spec;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;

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
my $now = 10_000;
my ( @sent, @timers, @logs, @starts );
my $start_result;
my $alive = FALSE;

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

load_module($ARG) for qw| base.reply.mode_text invoke-web.handler.check_health
    invoke-web.recover.unplanned invoke-web.recover.schedule
    invoke-web.recover.defer invoke-web.recover.start
    invoke-web.recover.give_up invoke-web.recover.notify
    invoke-web.recover.release_lease invoke-web.recover.lease_state
    invoke-web.handler.unplanned_safe_check
    invoke-web.handler.unplanned_safe_reply
    invoke-web.handler.recover_requeue_reply
    invoke-web.gpu_lease.handler.renew |;

{

    package FakeTimer;
    sub new       { bless { 'active' => 1 }, shift }
    sub cancel    { $_[0]->{'active'} = 0 }
    sub is_active { $_[0]->{'active'} }
}
{

    package FakeEvent;
    sub new  { bless { 'data' => $_[1] }, $_[0] }
    sub w    { $_[0] }
    sub data { $_[0]->{'data'} }
}

$code{'base.time'}          = sub {$now};
$code{'base.interval.next'} = sub {13};
$code{'base.logs'}          = sub {
    my $level = shift;
    push @logs, sprintf shift, @ARG;
    return TRUE;
};
$code{'event.add_timer'} = sub {
    push @timers, $_[0];
    return FakeTimer->new;
};
$code{'protocol-7.route-send'}    = sub { push @sent, $_[0]; return TRUE };
$code{'invoke-web.is_alive'}      = sub {$alive};
$code{'invoke-web.output.read'}   = sub {TRUE};
$code{'invoke-web.output.stop'}   = sub {TRUE};
$code{'invoke-web.queue.release'} = sub {TRUE};
$code{'invoke-web.queue.db'}      = sub {undef};
$code{'invoke-web.retried'}       = sub {TRUE};
$code{'invoke-web.api_async'}     = sub {TRUE};
$code{'invoke-web.gpu_lease.interactive'}   = sub {FALSE};
$code{'base.zenki.resume_ondemand_timeout'} = sub {TRUE};
$code{'file.zenka_dir.unlink_file'}         = sub {TRUE};
## restart marker \ held submits [ test-invoke-web-restart-resume.pl ] ##
$code{'invoke-web.restart_marker.write'} = sub {TRUE};
$code{'invoke-web.restart_marker.clear'} = sub {TRUE};
$code{'invoke-web.submit.unpark'}        = sub {0};
$code{'invoke-web.cmd.start'}            = sub {
    push @starts, $_[0];
    if (    $start_result->{'mode'} ne 'false'
        and $start_result->{'data'} =~ m{starting \[pid:(\d+)\]} ) {
        $data{'invoke-web'}{'pid'} = $1;
        $alive = TRUE;
    }
    return $start_result;
};

sub reset_state {
    %data = (
        'invoke-web' => {
            'pid'          => 4242,
            'status'       => 'running',
            'ready_logged' => TRUE,
            'gpu_lease'    => { 'holder' => 'invoke-web' },
            'recover'      => undef,
        },
        'models' => { 'cfg' => { 'gpu_lease' => { 'timeout' => 45 } } },
    );
    @sent  = @timers = @logs = @starts = ();
    $alive = FALSE;
    $start_result
        = { 'mode' => 'size', 'data' => "invoke.ai starting [pid:4242]\n" };
}

sub safe_reply {
    my $text = shift;
    return $code{'invoke-web.handler.unplanned_safe_reply'}->(
        {   'mode'   => 'true',
            'data'   => $text,
            'params' => { 'time' => $data{'invoke-web'}{'recover'}{'time'} }
        }
    );
}

reset_state();
$code{'invoke-web.handler.check_health'}->();
is( $data{'invoke-web'}{'status'},
    'crashed', 'health records the ended backend' );
is( $data{'invoke-web'}{'recover'}{'kind'},
    'unplanned', 'an unplanned end starts bounded recovery' );
is( scalar @timers, 1, 'the first safe check uses a delayed timer' );
is( $code{'invoke-web.recover.lease_state'}->(),
    'quick', 'a quick restart may retain the lease without a backend' );
$code{'invoke-web.gpu_lease.handler.renew'}->();
is( $sent[-1]->{'command'},
    'models.gpu-lease-renew',
    'quick recovery still renews the retained lease' );

safe_reply('not : gpu lease held by invoke-web');
is( scalar @starts, 1,
    'the exact self-lease reason does not block recovery' );
is( scalar @{ $data{'invoke-web'}{'unplanned_restarts'} },
    1, 'one start attempt is recorded' );
$code{'invoke-web.handler.recover_requeue_reply'}
    ->( { 'ok' => TRUE, 'params' => { 'count' => 1, 'ids' => [42] } } );
my @notices = grep { $_->{'command'} eq 'notify.warn' } @sent;
is( scalar @notices, 1, 'a completed event sends one notification' );
like(
    $notices[0]->{'call_args'}{'args'},
    qr{ended at .*restarted.*re-queued},
    'the notice includes the end, restart and re-queue'
);
ok( !defined $data{'invoke-web'}{'recover'},
    'recovery state ends after re-queue'
);

reset_state();
$code{'invoke-web.recover.unplanned'}->(4242);
safe_reply('not : sign run pending');
is( scalar @starts, 0, 'any other safety reason defers the start' );
is( $sent[-1]->{'command'},
    'models.gpu-lease-release', 'a deferred restart releases the lease' );
ok( !$data{'invoke-web'}{'recover'}{'keep_lease'},
    'deferred recovery cannot keep renewing the lease'
);
is( $code{'invoke-web.recover.lease_state'}->(),
    'release', 'deferred no-backend state refuses renewal' );
safe_reply('holds');
is( scalar @starts, 1, 'a later safe answer calls the normal start path' );

reset_state();
$code{'invoke-web.recover.unplanned'}->(4242);
$start_result = { 'mode' => 'false', 'data' => 'spawn failed [ fake ]' };
safe_reply('holds');
is( scalar @{ $data{'invoke-web'}{'unplanned_restarts'} },
    1, 'a failed spawn consumes one attempt' );
ok( defined $data{'invoke-web'}{'recover'}{'timer'},
    'a failed spawn schedules backoff' );
$code{'invoke-web.recover.start'}->();
$code{'invoke-web.recover.start'}->();
ok( !defined $data{'invoke-web'}{'recover'},
    'the third failed attempt stops recovery'
);
@notices = grep { $_->{'command'} eq 'notify.warn' } @sent;
is( scalar @notices, 1, 'giving up sends one terminal notification' );
like(
    $notices[0]->{'call_args'}{'args'},
    qr{gave up after 3 restart attempts},
    'the give-up notice includes the attempt count'
);

reset_state();
$data{'invoke-web'}{'unplanned_restarts'}
    = [ $now - 10, $now - 20, $now - 30 ];
$code{'invoke-web.recover.unplanned'}->(4242);
is( scalar @timers, 0, 'three recent attempts prevent another timer' );
ok( !defined $data{'invoke-web'}{'recover'},
    'the hourly cap gives up immediately'
);

reset_state();
$data{'invoke-web'}{'recover'} = {
    'kind'       => 'unplanned',
    'time'       => $now - 234,
    'keep_lease' => TRUE,
};
is( $code{'invoke-web.recover.lease_state'}->(),
    'release', 'quick-restart lease retention has a hard time limit' );
$code{'invoke-web.gpu_lease.handler.renew'}->();
is( $sent[-1]->{'command'},
    'models.gpu-lease-release',
    'renewal beyond the grace releases instead of renewing' );

reset_state();
$code{'invoke-web.recover.unplanned'}->(4242);
$start_result = {
    'mode' => 'size',
    'data' => 'invoke.ai start queued : waiting for memory'
};
my $timer_count = scalar @timers;
safe_reply('holds');
is( scalar @timers,
    $timer_count, 'memory wait uses the existing start guard' );
is( $sent[-1]->{'command'},
    'models.gpu-lease-release',
    'a memory-deferred start releases the lease' );

reset_state();
$code{'invoke-web.recover.unplanned'}->(4242);
safe_reply('holds');
$alive                     = FALSE;
$data{'invoke-web'}{'pid'} = 4242;
@timers                    = ();
$code{'invoke-web.handler.check_health'}->();
ok( defined $data{'invoke-web'}{'recover'}
        && !$data{'invoke-web'}{'recover'}{'started'},
    'a backend that dies before ready re-enters recovery'
);
is( scalar @timers, 1, 'the early death schedules another safe attempt' );
safe_reply('holds');
is( scalar @{ $data{'invoke-web'}{'unplanned_restarts'} },
    2, 'the early death retry consumes the next hourly attempt' );

done_testing();

#,,.,,..,,.,.,,.,,,,,,.,,,,,,,...,,.,,..,,,.,,..,,...,..,,,..,...,,..,,,.,,..,
#G6CGVCI2ICFYJYLCCIMAWO7QPAI2ENPCRCKUIX7SQDXP72FKDSXZWGJJAO2YC6O6MR4PQXZHTV7VG
#\\\|5EOCZOLVMCGG5LQ34LHW4RDUMGKHENV4LZQIJ4UEQRQH55DWHOH \ / AMOS7 \ YOURUM ::
#\[7]L4W2KYCYISJICVFY2WPX4KDXCGEYXXJX4VGR4XMVRJCPNBIYBODY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
