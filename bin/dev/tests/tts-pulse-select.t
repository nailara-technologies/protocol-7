#!/usr/bin/env perl

## tts pulse order, bounded probes, status policy and stuck-stream healing ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our %data;
our %code;

sub load_module {
    my $name = shift;
    my $path = catfile( $root, 'src', $name );
    open my $fh, qw| < |, $path or die "$path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    my $cref = eval "sub {\n" . p7_syntax__translate($src) . "\n}";
    die "$name : $EVAL_ERROR" if $EVAL_ERROR or ref $cref ne qw| CODE |;
    $code{$name} = $cref;
}

my $dir = tempdir( CLEANUP => 1 );
open my $interop, qw| > |, "$dir/interop" or die $OS_ERROR;
close $interop;

my ( @probes, @routes, @logs );
$code{'file.which'}             = sub { return qw| /bin/false | };
$code{'base.exec.with_timeout'} = sub {
    my ( $timeout, $cmd ) = @ARG;
    push @probes, { 'server' => $ENV{'PULSE_SERVER'}, 'timeout' => $timeout };
    return $data{'test'}{'probe'}{ $ENV{'PULSE_SERVER'} // '' };
};
$code{'base.logs'} = sub { push @logs, $_[1]; return TRUE };
$code{'base.log'}  = sub { push @logs, $_[1]; return TRUE };
$code{'protocol-7.route-send'}
    = sub { push @routes, $_[0]; return TRUE };
$code{'tts.player.runtime_dir'} = sub { return qw| /run/user/1000 | };

load_module($_) for qw| pulse.wsl.select_server tts.player.env
    tts.pulse.handler.host_status tts.player.pos_tick |;

$data{'tts'}{'pulse'}{'wsl_interop_path'} = "$dir/no-interop";
$data{'tts'}{'pulse'}{'host_ip'}          = '192.0.2.13';
$data{'tts'}{'cfg'}{'pulse_server'}       = 'tcp:198.51.100.7:4713';
my $env = $code{'tts.player.env'}->();
is( $env->{'PULSE_SERVER'},
    'tcp:198.51.100.7:4713', 'explicit tts server wins' );
is( scalar @probes, 0, 'explicit server needs no probe' );

$data{'tts'}{'cfg'}{'pulse_server'} = undef;
$env = $code{'tts.player.env'}->();
ok( !exists $env->{'PULSE_SERVER'}, 'native linux keeps its session server' );
is( scalar @probes, 0, 'native linux runs no probes' );

$data{'tts'}{'pulse'}{'wsl_interop_path'} = "$dir/interop";

## default on wsl : the windows host first, wslg not probed when it answers ##
$data{'test'}{'probe'} = {
    'unix:/mnt/wslg/PulseServer' => 'ok',
    'tcp:192.0.2.13:4713'        => 'ok'
};
@probes = ();
$env    = $code{'tts.player.env'}->();
is( $env->{'PULSE_SERVER'},
    'tcp:192.0.2.13:4713', 'the host wins first by default on wsl' );
is( scalar @probes, 1, 'a reachable host needs no wslg probe' );

## the wslg-first order when tts.cfg.pulse_prefer asks for it ##
$data{'tts'}{'cfg'}{'pulse_prefer'} = 'wslg';
$data{'test'}{'probe'} = { 'unix:/mnt/wslg/PulseServer' => 'ok' };
@probes                = ();
$env                   = $code{'tts.player.env'}->();
is( $env->{'PULSE_SERVER'},
    'unix:/mnt/wslg/PulseServer', 'responsive wslg wins before the host' );
is_deeply( [ map { $_->{'timeout'} } @probes ],
    [2], 'wslg probe has a bounded timeout' );

$data{'test'}{'probe'} = { 'tcp:192.0.2.13:4713' => 'ok' };
@probes                = ();
$env                   = $code{'tts.player.env'}->();
is( $env->{'PULSE_SERVER'},
    'tcp:192.0.2.13:4713', 'reachable host follows an unresponsive wslg' );
is_deeply(
    [ map { $_->{'timeout'} } @probes ],
    [ 2, 2 ],
    'wslg and host probes are both bounded'
);

$data{'test'}{'probe'} = {};
@probes                = ();
@routes                = ();
$env                   = $code{'tts.player.env'}->();
ok( !exists $env->{'PULSE_SERVER'}, 'unreachable host is not selected' );
is( scalar @routes, 1, 'host failure requests pulse status' );
is( $routes[0]->{'command'},
    'powershell.pulse-status', 'status request uses the powershell zenka' );

$code{'tts.pulse.handler.host_status'}->(
    {   'cmd'       => 'FALSE',
        'call_args' => {
                  'args' => 'process : not running ; tcp '
                . '192.0.2.13:4713 : unreachable'
        }
    }
);
is( scalar @routes, 1, 'default configuration never starts host pulse' );

$data{'tts'}{'cfg'}{'pulse_host_autostart'} = TRUE;
$code{'tts.pulse.handler.host_status'}->(
    {   'cmd'       => 'FALSE',
        'call_args' => {
                  'args' => 'process : not running ; tcp '
                . '192.0.2.13:4713 : unreachable'
        }
    }
);
is( scalar @routes, 2, 'configured autostart requests host pulse' );
is( $routes[1]->{'command'},
    'powershell.pulse-start',
    'autostart uses the existing powershell command' );

my $handle = bless {}, 'test_handle';
my $held   = {
    'handle'     => $handle,
    'pos_serial' => 7,
    'pos_state'  => {}
};
my $entry = {
    'held'           => TRUE,
    'handle'         => $handle,
    'play_end'       => 10,
    'end_position'   => 42,
    'mpv_position'   => 1.20,
    'start_position' => 1.20
};
$data{'tts'}{'player'}{'held'} = $held;
$data{'tts'}{'play'}{'active'} = $entry;
my ( $stopped, $gone, $disarmed );
$code{'tts.player.ipc_position'} = sub { return 1.20 };
$code{'tts.now'}                 = sub { return 11 };
$code{'tts.player.disarm'}       = sub { $disarmed++; return TRUE };
$code{'stream_child.stop'}       = sub { $stopped++;  return TRUE };
$code{'tts.player.gone'}         = sub { $gone++;     return TRUE };
my $event = bless {
    'handle' => $handle,
    'serial' => 7
    },
    'test_event';
my $params = bless { 'w' => $event }, 'test_params';
$entry->{'start_position'} = 0.40;
ok( $code{'tts.player.pos_tick'}->($params),
    'a stall after progress finishes the phrase'
);
is( $stopped, undef, 'a draining held stream stays open' );
is( $gone,    1,     'phrase completes while the buffer drains' );
$gone                      = 0;
$entry->{'start_position'} = 1.20;
$entry->{'mpv_position'}   = 1.20;
ok( $code{'tts.player.pos_tick'}->($params),
    'stopped held position finishes the phrase'
);
is( $stopped,  1, 'stuck held stream is closed' );
is( $disarmed, 1, 'held stream timers are disarmed' );
is( $gone,     1, 'phrase completion continues after the close' );
ok( !defined $data{'tts'}{'player'}{'held'},
    'next phrase opens a fresh stream and reselects pulse' );

done_testing();

package test_params;
sub w { return $_[0]->{'w'} }

package test_event;
sub data { return $_[0] }

#,,..,,.,,...,,,,,,,,,...,...,,,.,.,.,.,,,.,,,..,,...,...,...,.,.,.,.,.,,,,.,,
#ERZFWMXEFL2S566N7ZBZWJMMMZBAY6BFWCKW7IYDHOLXLQ2R5QBQCHPPMLWFBSXD7QY2Z6364DTGC
#\\\|I6NPPKVMHQOYWXOD263X7AYMTK3EPSWNX4XSPHH65OTCPASGFF2 \ / AMOS7 \ YOURUM ::
#\[7]SQMWKHKIRX3F4GIT45D3CNAEBB2I4T5OTC5TBJWVPZ3ZBVCJ4KBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
