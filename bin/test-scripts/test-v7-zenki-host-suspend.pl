#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## fake rtc and systemctl only : no real suspend, poweroff or power cycle ##

use File::Spec;
use File::Temp  qw| tempdir |;
use FindBin     qw| $RealBin |;
use Cwd         qw| abs_path |;
use Time::HiRes qw| sleep |;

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
    open( my $fh, '<:raw', $path ) or die "cannot read $name";
    my $source = join( '', <$fh> );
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

my $tmp       = tempdir( CLEANUP => 1 );
my $state     = File::Spec->catfile( $tmp, 'power-state' );
my $alarm     = File::Spec->catfile( $tmp, 'wakealarm' );
my $rtc_log   = File::Spec->catfile( $tmp, 'rtc-log' );
my $ctl_state = File::Spec->catfile( $tmp, 'systemctl-state' );
my $ctl_log   = File::Spec->catfile( $tmp, 'systemctl-log' );
my $systemctl = File::Spec->catfile( $tmp, 'systemctl' );
put_file( $state,     "freeze mem disk\n" );
put_file( $alarm,     "0\n" );
put_file( $ctl_state, "enabled\n" );
put_file( $systemctl,
          "#!/usr/bin/perl\nuse strict;\nmy \$root = \$0; \$root =~ "
        . "s{/systemctl\$}{};\nopen my \$log, '>>', "
        . "\"\$root/systemctl-log\";\nprint {\$log} join(' ', \@ARGV), "
        . "\"\\n\"; close \$log;\nif ( \$ARGV[0] eq 'is-enabled' ) {\n "
        . " open my \$fh, '<', \"\$root/systemctl-state\";\n  my "
        . "\$state = <\$fh>; print \$state;\n  exit( \$state =~ "
        . "/^masked/ ? 1 : 0 );\n}\nif ( \$ARGV[0] eq 'suspend' ) { "
        . "exit \$ENV{'FAKE_SUSPEND_RC'} // 0 }\nexit 99;\n" );
chmod 0755, $systemctl;

$data{'v7-zenki'}{'host-suspend'}{'power-state'}       = $state;
$data{'v7-zenki'}{'host-suspend'}{'systemctl'}         = $systemctl;
$data{'v7-zenki'}{'rtc-wake-alarm'}{'path'}            = $alarm;
$data{'login-screen'}{'suspend-button'}{'power-state'} = $state;
$data{'login-screen'}{'suspend-button'}{'systemctl'}   = $systemctl;

my @logs;
my @timers;
my @io_watchers;
my @routes;
my $cancelled = 0;
sub Fixture::Timer::cancel { $cancelled++; TRUE }
$code{'base.log'}  = sub { push @logs, $ARG[1]; TRUE };
$code{'base.logs'} = sub {
    my $level = shift;
    my $fmt   = shift;
    push @logs, sprintf( $fmt, @ARG );
    TRUE;
};
$code{'base.fork'}            = sub { return CORE::fork() };
$code{'base.event.once'}      = sub {TRUE};
$code{'base.event.add_timer'} = sub {
    push @timers, $ARG[0];
    return bless {}, 'Fixture::Timer';
};
$code{'base.event.add_io'} = sub {
    push @io_watchers, $ARG[0];
    return bless {}, 'Fixture::Io';
};
$code{'protocol-7.route-send'} = sub {
    push @routes, $ARG[0]->{'command'};
    TRUE;
};
$code{'event.once'}                       = $code{'base.event.once'};
$code{'event.add_timer'}                  = $code{'base.event.add_timer'};
$code{'event.add_io'}                     = $code{'base.event.add_io'};
$code{'v7-zenki.instance_ids'}            = sub { return (7) };
$data{'v7-zenki'}{'zenka'}{'instance'}{7} = {
    'zenka_name' => 'login-screen',
    'status'     => 'online',
    'cube_sid'   => 'fixture'
};

compile_module($ARG) for qw|
    v7-zenki.rtc_wake_alarm.clear
    v7-zenki.rtc_wake_alarm
    v7-zenki.host-suspend.check
    v7-zenki.host-suspend
    v7-zenki.cmd.host-suspend
    v7-zenki.cmd.host-suspend-cycle
    v7-zenki.callback.host-suspend
    v7-zenki.handler.host-suspend-exit
    v7-zenki.handler.host-suspend-lock
    v7-zenki.cmd.host-power-cycle
    login-screen.suspend_capable
    |;

my $set_rtc = $code{'v7-zenki.rtc_wake_alarm'};
$code{'v7-zenki.rtc_wake_alarm'} = sub {
    my ($seconds) = @ARG;
    $code{'v7-zenki.rtc_wake_alarm.clear'}->();
    put_file( $alarm, "+$seconds\n" );
    open( my $log, '>>', $rtc_log ) or die $OS_ERROR;
    print {$log} "+$seconds\n";
    close($log);
    return {
        'mode' => 'true',
        'data' => { 'wake_epoch' => time + $seconds }
    };
};

sub invoke {
    my ( $name, $args ) = @ARG;
    local $call = { 'args' => $args };
    return $code{$name}->();
}

my $plain = invoke( 'v7-zenki.cmd.host-suspend', 'nosync' );
check( 'plain suspend accepted', $plain->{'mode'} eq 'true' );
check( 'plain suspend schedules callback',
    @timers == 1 && !$timers[0]->{'data'}->{'cycle'} );
check( 'plain suspend locks an already present login-screen',
    "@routes" eq 'login-screen.lock' );
check( 'plain suspend leaves rtc alarm alone', !-s $rtc_log );

check( 'suspend waits for the lock answer', $timers[0]->{'after'} > 1 );
my $twice = invoke( 'v7-zenki.cmd.host-suspend', 'nosync' );
check(
    'second suspend refused while one is pending',
    $twice->{'data'} =~ m|already in progress|
);
$code{'v7-zenki.handler.host-suspend-lock'}->( { 'cmd' => 'TRUE' } );
check( 'lock answer replaces the fallback timer',
    @timers == 2 && $timers[1]->{'after'} < 1 && $cancelled == 1 );
splice @timers, 1;
delete $data{'v7-zenki'}{'host-suspend'}{'pending'};

my $cycle = invoke( 'v7-zenki.cmd.host-suspend-cycle', '32 nosync' );
check( 'cycle suspend accepted [ ' . $cycle->{'data'} . ' ]',
    $cycle->{'mode'} eq 'true' );
check( 'cycle readback is in the future',
    $cycle->{'data'} =~ m|wake at \d+| && slurp($rtc_log) =~ m|[+]32| );
check( 'cycle callback owns its alarm', $timers[1]->{'data'}->{'cycle'} );

my $power = invoke( 'v7-zenki.cmd.host-power-cycle', '32 nosync' );
check( 'power cycle uses shared rtc readback',
    $power->{'mode'} eq 'true' && $power->{'data'} =~ m|wake at \d+| );

my $bad = invoke( 'v7-zenki.cmd.host-suspend-cycle', '604801 nosync' );
check( 'cycle maximum enforced', $bad->{'data'} =~ m|7 and 604800| );
$bad = invoke( 'v7-zenki.cmd.host-suspend', '32' );
check(
    'plain suspend rejects seconds',
    $bad->{'data'} =~ m|expected : nosync|
);

put_file( $ctl_state, "masked\n" );
$bad = invoke( 'v7-zenki.cmd.host-suspend', 'nosync' );
check(
    'masked target explains suspending host-power mode [ '
        . $bad->{'data'} . ' ]',
    $bad->{'data'} =~ m|p7-deps host-power suspending|
);
put_file( $state,     "freeze disk\n" );
put_file( $ctl_state, "enabled\n" );
$bad = invoke( 'v7-zenki.cmd.host-suspend', 'nosync' );
check( 'missing mem state refused', $bad->{'data'} =~ m|no 'mem'| );
put_file( $state, "freeze mem disk\n" );

$data{'login-screen'}{'suspend-button'}{'enabled'} = 0;
check( 'button disabled by default',
    !$code{'login-screen.suspend_capable'}->() );
$data{'login-screen'}{'suspend-button'}{'enabled'} = 1;
check(
    'button enabled on capable host',
    $code{'login-screen.suspend_capable'}->()
);
put_file( $ctl_state, "masked\n" );
check(
    'button hidden for masked target',
    !$code{'login-screen.suspend_capable'}->()
);
put_file( $ctl_state, "enabled\n" );

{

    package Fixture::Watcher;
    sub cancel { return 1 }
    sub data   { return $ARG[0]->{'data'} }

    package Fixture::Event;
    sub w { return $ARG[0]->{'w'} }
}

$ENV{'FAKE_SUSPEND_RC'} = 23;
put_file( $alarm, sprintf "%d\n", time + 100 );
$code{'v7-zenki.callback.host-suspend'}->(
    bless {
        'w' => bless { 'data' => { 'cycle' => TRUE } },
        'Fixture::Watcher'
    },
    'Fixture::Event'
);
check( 'systemctl runs through an io watcher', @io_watchers == 1 );
my $state_io = $io_watchers[0]->{'data'};
$code{'v7-zenki.handler.host-suspend-exit'}->(
    bless { 'w' => bless { 'data' => $state_io }, 'Fixture::Watcher' },
    'Fixture::Event'
);
check( 'failed systemctl clears cycle alarm', slurp($alarm) eq "0\n" );
check( 'systemctl exit code logged',          grep {m|exit code 23|} @logs );
check( 'fake systemctl received suspend',     slurp($ctl_log) =~ m|suspend| );

put_file( $alarm, sprintf "%d\n", time + 100 );
$code{'v7-zenki.callback.host-suspend'}->(
    bless {
        'w' => bless { 'data' => { 'cycle' => FALSE } },
        'Fixture::Watcher'
    },
    'Fixture::Event'
);
$state_io = $io_watchers[1]->{'data'};
$code{'v7-zenki.handler.host-suspend-exit'}->(
    bless { 'w' => bless { 'data' => $state_io }, 'Fixture::Watcher' },
    'Fixture::Event'
);
check( 'plain suspend failure leaves other alarm alone',
    slurp($alarm) > time );

## sig_chld reaps first : the status comes from base.waitpid's record ##
$ENV{'FAKE_SUSPEND_RC'} = 0;
$code{'v7-zenki.callback.host-suspend'}->(
    bless {
        'w' => bless { 'data' => { 'cycle' => TRUE } },
        'Fixture::Watcher'
    },
    'Fixture::Event'
);
$state_io = $io_watchers[2]->{'data'};
waitpid( $state_io->{'pid'}, 0 );
$data{'base'}{'process'}{'exit_status'}{ $state_io->{'pid'} } = $CHILD_ERROR;
put_file( $alarm, sprintf "%d\n", time + 100 );
$code{'v7-zenki.handler.host-suspend-exit'}->(
    bless { 'w' => bless { 'data' => $state_io }, 'Fixture::Watcher' },
    'Fixture::Event'
);
check(
    'status kept when sig_chld reaped first',
    $logs[-1] =~ m|exit code 0| && slurp($alarm) > time
);

printf "\n: %d checks passed, %d failed\n", $checks - $failed, $failed;
exit( $failed ? 1 : 0 );

#,,.,,.,,,,..,..,,.,.,,..,,.,,...,,,.,,,,,.,.,..,,...,...,.,.,,,,,.,,,,..,,.,,
#4HDDNATRYXCZOBIIM6PUEACVDRI6YUIKSXOBUGKMJYLBO7U5F6VSBEHFQ5XQGFJ2UN36KUJE4IWDW
#\\\|LFAQ3244PCTQVRHDCUSTPWC6VA57DZNKIPU2O6UDRFRBXKPRMAE \ / AMOS7 \ YOURUM ::
#\[7]2B7SEILPKBEY3VCK2OMEG6QR3DSWL33PTRKBUPUTBL3CSQOYNUBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
