#!/usr/bin/env perl
use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

## all power operations are temporary fakes, never host power operations ##

use File::Spec;
use File::Path qw| make_path |;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use Cwd        qw| abs_path |;
use Fcntl;
use POSIX;

use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up   = File::Spec->updir;
    my $root = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    $main::root_path = $root;
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our %data;
our %code;
our $call;
our @ARG;

my $checks = 0;
my $failed = 0;

sub check {
    my ( $label, $condition ) = @ARG;
    $checks++;
    if ($condition) { say "ok   : $label"; return TRUE }
    $failed++;
    say "FAIL : $label";
    return FALSE;
}

sub compile_module {
    my ($name) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open( my $fh, '<:raw', $path ) or die "cannot read $name : $OS_ERROR";
    my $source = join '', <$fh>;
    close($fh);
    my $compiled = eval 'sub { ' . p7_syntax__translate($source) . ' }';
    die "$name compile : $EVAL_ERROR" if not $compiled;
    $code{$name} = $compiled;
    return $compiled;
}

sub slurp {
    my ($path) = @ARG;
    open( my $fh, '<', $path ) or return '';
    my $text = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> }
        // '';
    close($fh);
    return $text;
}

sub put_file {
    my ( $path, $text ) = @ARG;
    open( my $fh, '>', $path ) or die "cannot write $path : $OS_ERROR";
    print {$fh} $text;
    close($fh);
}

my $tmp           = tempdir( CLEANUP => 1 );
my $rtc_log       = File::Spec->catfile( $tmp, 'rtcwake-log' );
my $ctl_log       = File::Spec->catfile( $tmp, 'systemctl-log' );
my $query_log     = File::Spec->catfile( $tmp, 'work-query-log' );
my $announce_log  = File::Spec->catfile( $tmp, 'announce-log' );
my $reply_file    = File::Spec->catfile( $tmp, 'work-reply' );
my $query_exit    = File::Spec->catfile( $tmp, 'query-exit' );
my $activity_file = File::Spec->catfile( $tmp, 'activity-ms' );

my $fake_logger = <<'PERL';
#!/usr/bin/env perl
use strict;
use warnings;
my $root = $0;
$root =~ s{/[^/]+$}{};
my $name = $0;
$name =~ s{^.*/}{};
open my $log, '>>', "$root/$name-log" or die $!;
print {$log} join(' ', @ARGV), "\n";
close $log;
PERL

foreach my $name (qw| rtcwake systemctl announce |) {
    my $path = File::Spec->catfile( $tmp, $name );
    put_file( $path, $fake_logger );
    chmod 0755, $path;
}
my $query = File::Spec->catfile( $tmp, 'work-query' );
put_file(
    $query,
    $fake_logger . <<'PERL'
my $reply = 'idle -';
if (open my $fh, '<', "$root/work-reply") {
    $reply = <$fh> // $reply;
    close $fh;
}
print $reply;
my $exit = 0;
if (open my $fh, '<', "$root/query-exit") {
    $exit = <$fh> // 0;
    close $fh;
}
exit int $exit;
PERL
);
chmod 0755, $query;
my $activity = File::Spec->catfile( $tmp, 'activity' );
put_file(
    $activity,
    <<'PERL'
#!/usr/bin/env perl
use strict;
use warnings;
my $root = $0;
$root =~ s{/[^/]+$}{};
open my $fh, '<', "$root/activity-ms" or die $!;
my $idle = <$fh> // 0;
print $idle;
close $fh;
PERL
);
chmod 0755, $activity;

my $power_dir   = File::Spec->catdir( $tmp,       'power' );
my $battery_dir = File::Spec->catdir( $power_dir, 'BAT0' );
make_path($battery_dir);
put_file( File::Spec->catfile( $battery_dir, 'type' ),   "Battery\n" );
put_file( File::Spec->catfile( $battery_dir, 'status' ), "Charging\n" );
my $temperature = File::Spec->catfile( $tmp, 'thermal-temp' );
put_file( $temperature, "40000\n" );

my $transition_file = File::Spec->catfile( $tmp, 'transitions.p7' );
my $timetable_file  = File::Spec->catfile( $tmp, 'timetable.p7' );
$data{'power'}{'cfg'}{'suspend-cycle'} = {
    'rtcwake'           => File::Spec->catfile( $tmp, 'rtcwake' ),
    'systemctl'         => File::Spec->catfile( $tmp, 'systemctl' ),
    'work_query'        => $query,
    'announce_command'  => File::Spec->catfile( $tmp, 'announce' ),
    'activity_command'  => $activity,
    'activity_idle_ms'  => 13000,
    'battery_factor'    => 1.5,
    'power_supply_dir'  => $power_dir,
    'thermal_temp_glob' => $temperature,
    'hot_millicelsius'  => 75000,
    'minimum_seconds'   => 7,
    'transition_file'   => $transition_file,
    'timetable_file'    => $timetable_file
};
$data{'system'}{'host'}{'hostname'} = 'test-host';

my @logs;
my @timers;
my @io_watchers;
my @routes;
my @interval_types;
my @holds;

sub Fixture::Timer::cancel {TRUE}
$code{'base.log'}  = sub { push @logs, $ARG[1]; TRUE };
$code{'base.logs'} = sub {
    my $level = shift;
    my $fmt   = shift;
    push @logs, sprintf( $fmt, @ARG );
    TRUE;
};
$code{'base.fork'}                 = sub { return CORE::fork() };
$code{'base.perlmod.load'}         = sub {TRUE};
$code{'base.perlmod.loaded'}       = sub {TRUE};
$code{'base.ntime'}                = sub {1000};
$code{'base.ntime.epoch_to_ntime'} = sub { return $ARG[0] };
$code{'base.encode_ntime_to_B32'}  = sub { return 'V7' . $ARG[0] };
$code{'base.ntime.B32_2_unix'}     = sub {
    my ($stamp) = @ARG;
    return $stamp =~ m{^D(\d+)$} ? $1 : undef;
};
$code{'base.ntime.b32_is_shape_valid'} = sub {
    return ( $ARG[0] // '' ) =~ m{^V7\d+$} ? TRUE : FALSE;
};
$code{'base.zenki.pause_ondemand_timeout'} = sub {
    push @holds, 'pause';
    TRUE;
};
$code{'base.zenki.resume_ondemand_timeout'} = sub {
    push @holds, 'resume';
    TRUE;
};
$code{'base.interval.next'} = sub {
    my ($args) = @ARG;
    push @interval_types, $args->{'type'};
    my %delay = (
        'host-sleep-cycle'        => 780,
        'host-sleep-work-check'   => 780,
        'host-sleep-network-wait' => 13,
        'host-sleep-wake-settle'  => 3,
        'host-sleep-query-retry'  => 3,
        'host-sleep-lock-wait'    => 3.7,
        'host-sleep-lock-draw'    => 0.77
    );
    return $delay{ $args->{'type'} };
};
$code{'event.add_timer'} = sub {
    push @timers, $ARG[0];
    return bless {}, 'Fixture::Timer';
};
$code{'event.add_io'} = sub {
    push @io_watchers, $ARG[0];
    return bless {}, 'Fixture::Io';
};
$code{'protocol-7.route-send'} = sub {
    push @routes, $ARG[0]->{'command'};
    TRUE;
};

compile_module($ARG) for qw|
    power.suspend-cycle.command
    power.suspend-cycle.activity
    power.suspend-cycle.environment
    power.suspend-cycle.interval
    power.suspend-cycle.later
    power.suspend-cycle.query
    power.suspend-cycle.append_record
    power.suspend-cycle.transition
    power.suspend-cycle.announce
    power.suspend-cycle.clear_alarm
    power.suspend-cycle.sleep
    power.suspend-cycle.begin
    power.suspend-cycle.resume
    power.suspend-cycle.stop
    power.suspend-cycle.round
    power.suspend-cycle.network_sleep
    power.handler.suspend-cycle-lock
    power.handler.suspend-cycle-exit
    power.cmd.suspend-cycle
    power.cmd.work-query
    power.cmd.sleep-announce
    power.cmd.awake-timetable
    |;

sub invoke {
    my ( $name, $args ) = @ARG;
    local $call = { 'args' => $args // '' };
    return $code{$name}->();
}

sub reset_case {
    $data{'power'}{'suspend-cycle'}{'state'} = {
        'active' => TRUE,
        'host'   => 'test-host'
    };
    @timers         = ();
    @io_watchers    = ();
    @routes         = ();
    @interval_types = ();
    put_file( $reply_file,                                   "idle -\n" );
    put_file( $query_exit,                                   "0\n" );
    put_file( $activity_file,                                "999999\n" );
    put_file( $rtc_log,                                      '' );
    put_file( $ctl_log,                                      '' );
    put_file( $query_log,                                    '' );
    put_file( $announce_log,                                 '' );
    put_file( $transition_file,                              '' );
    put_file( $timetable_file,                               '' );
    put_file( File::Spec->catfile( $battery_dir, 'status' ), "Charging\n" );
    put_file( $temperature,                                  "40000\n" );
}

sub rtc_seconds {
    my ($line) = slurp($rtc_log) =~ m{^[^\n]*-s\s+(\d+)}m;
    return $line;
}

reset_case();
$data{'power'}{'suspend-cycle'}{'state'}{'active'} = FALSE;
my $reply = invoke( 'power.cmd.suspend-cycle', 'start' );
check(
    'no work sets the rtc alarm [ ' . ( $reply->{'data'} // '' ) . ' ]',
    $reply->{'data'} =~ m{^asleep until V7} && rtc_seconds() == 780
);
check( 'no work queues the lock then suspend flow',
    @timers == 1 && $timers[0]->{'handler'} eq 'power.suspend-cycle.begin' );
check(
    'announcement and transition records written',
    slurp($timetable_file) =~ m{host test-host asleep-until V7}
        && slurp($transition_file)
        =~ m{^sleep V71000 host test-host reason idle}m
        && slurp($announce_log) =~ m{^test-host V7}
);
$code{'power.handler.suspend-cycle-lock'}->();
check( 'lock reply gives the lock time to draw',
    $timers[-1]->{'after'} == 0.77 );
$code{'power.suspend-cycle.begin'}->();
my $child = $data{'power'}{'suspend-cycle'}{'state'}{'child'};
waitpid( $child->{'pid'}, 0 );
$data{'base'}{'process'}{'exit_status'}{ $child->{'pid'} } = 0;
{

    package Fixture::Watcher;
    sub cancel { return 1 }
    sub data   { return $ARG[0]->{'data'} }

    package Fixture::Event;
    sub w { return $ARG[0]->{'w'} }
}
my $event = bless {
    'w' => bless { 'data' => $child },
    'Fixture::Watcher'
    },
    'Fixture::Event';
$code{'power.handler.suspend-cycle-exit'}->($event);
check(
    'systemctl stub was called and wake logged',
    slurp($ctl_log) =~ m{^suspend}m
        && slurp($transition_file) =~ m{^wake V71000.*reason alarm}m
);
check(
    'alarm wake stays dark and locked',
    join( ' ', @routes ) =~ m{login-screen.lock X-11.dpms-force-off}
        && $routes[-2] eq 'login-screen.lock'
        && $routes[-1] eq 'X-11.dpms-force-off'
);
check( 'wake schedules a network settle check', $timers[-1]->{'after'} == 3 );

reset_case();
put_file( $reply_file, "work 2 -\n" );
$reply = $code{'power.suspend-cycle.round'}->();
check(
    'work keeps the host awake without rtcwake or systemctl',
    $reply->{'data'} =~ m{staying awake}
        && !-s $rtc_log
        && !-s $ctl_log
        && $timers[-1]->{'handler'} eq 'power.suspend-cycle.round'
);
put_file( $reply_file, "idle -\n" );
$code{'power.suspend-cycle.round'}->();
check( 'host sleeps once work becomes idle', rtc_seconds() == 780 );

reset_case();
my $deadline = time + 120;
put_file( $reply_file, "idle D$deadline\n" );
$code{'power.suspend-cycle.round'}->();
check(
    'known deadline sets an earlier alarm [ '
        . ( rtc_seconds() // 'none' ) . ' ]',
    defined rtc_seconds() && rtc_seconds() <= 120 && rtc_seconds() < 780
);

reset_case();
put_file( File::Spec->catfile( $battery_dir, 'status' ), "Discharging\n" );
$code{'power.suspend-cycle.round'}->();
check( 'battery makes the sleep cycle longer', rtc_seconds() == 1170 );

reset_case();
put_file( $activity_file, "0\n" );
$reply = $code{'power.suspend-cycle.round'}->();
check(
    'user activity ends the mode before sleep',
    !$data{'power'}{'suspend-cycle'}{'state'}{'active'}
        && !-s $rtc_log
        && $reply->{'data'} =~ m{user activity}
);
$reply = invoke( 'power.cmd.suspend-cycle', 'status' );
check(
    'status reports stopped after activity',
    $reply->{'data'} =~ m{^stopped}
);

reset_case();
$data{'power'}{'suspend-cycle'}{'state'}{'resume_pending'} = TRUE;
put_file( $query_exit, "7\n" );
$reply = $code{'power.suspend-cycle.round'}->();
check(
    'no network after wake queues a short re-sleep',
    $timers[-1]->{'after'} == 13
        && $timers[-1]->{'handler'} eq 'power.suspend-cycle.network_sleep'
);
$code{'power.suspend-cycle.network_sleep'}->();
check( 'network-offline re-sleep sets an alarm without remote announce',
    rtc_seconds() == 780 && !-s $announce_log );

reset_case();
put_file( $query_exit, "7\n" );
$reply = $code{'power.suspend-cycle.round'}->();
check(
    'initial network failure stays awake and retries',
    !-s $rtc_log && $timers[-1]->{'after'} == 3
);

reset_case();
put_file( $temperature, "80000\n" );
$reply = $code{'power.suspend-cycle.round'}->();
check(
    'hot host asks for no work and sleeps to cool',
    slurp($query_log) =~ m{test-host hot}
        && slurp($transition_file) =~ m{reason hot-idle}
);

reset_case();
$reply = invoke( 'power.cmd.suspend-cycle', 'stop' );
check( 'owner stop releases the mode', $reply->{'mode'} eq 'true' );
$reply = invoke( 'power.cmd.suspend-cycle', 'start' );
$reply = invoke( 'power.cmd.suspend-cycle', 'stop' );
check(
    'owner stop clears a prepared rtc alarm',
    slurp($rtc_log) =~ m{-m disable}
        && !$data{'power'}{'suspend-cycle'}{'state'}{'active'}
);

$data{'power'}{'suspend-cycle'}{'jobs'} = {
    'one' => {
        'target_host'    => 'test-host',
        'status'         => 'queued',
        'deadline_ntime' => 5000
    },
    'done' => {
        'target_host' => 'test-host',
        'status'      => 'completed'
    }
};
$reply = invoke( 'power.cmd.work-query', 'test-host cool' );
check( 'native query reports addressed queued work and deadline',
    $reply->{'data'} eq 'work 1 V75000' );
$reply = invoke( 'power.cmd.work-query', 'test-host hot' );
check(
    'native query suppresses work while hot',
    $reply->{'data'} eq 'idle V75000'
);
$reply = invoke( 'power.cmd.work-query', 'other-host cool' );
check( 'native query ignores jobs for other hosts',
    $reply->{'data'} eq 'idle -' );

$reply = invoke( 'power.cmd.sleep-announce', 'test-host V71000 V71000' );
check( 'native sleep announcement returns asleep until ntime',
    $reply->{'data'} eq 'asleep until V71000' );
$reply = invoke( 'power.cmd.awake-timetable', 'test-host' );
check( 'shared timetable is readable by host',
    $reply->{'data'} =~ m{host test-host asleep-until V71000 awake V71000} );

printf "\n: %d checks passed, %d failed\n", $checks - $failed, $failed;
exit( $failed ? 1 : 0 );

#,,.,,..,,.,.,..,,,.,,.,.,,,.,,,,,..,,.,.,...,..,,...,...,.,,,.,.,.,,,,,.,,..,
#MSUSH3BPC4RJZUXJJGO7XR2UOMPQ4RVBCHMJJHGCBOEE3PHL32BB4MZ6O46OIQEDHU6FLCYQCZTT6
#\\\|JTANSGC2DDCFXM7FEVV6QYK4OAAX7DHC3K3RBZVYXU4RQ4TUWPG \ / AMOS7 \ YOURUM ::
#\[7]BWTW7ST5PCKVPUH5HWAQZHWLUF5BNFOYWSBO45EO6PC5IAWN6CDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
