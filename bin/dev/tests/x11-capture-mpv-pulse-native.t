#!/usr/bin/env perl

## X-11 capture sets DISPLAY and reports stderr, mpv pulse keeps native ##
## linux                                                                ##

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
our $call;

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

## fake capture tool : records DISPLAY, fails with a stderr line on demand ##
my $fake = catfile( $dir, 'scrot' );
open my $fh, qw| > |, $fake or die $OS_ERROR;
print {$fh} <<"SH";
#!/bin/sh
echo "\$DISPLAY" > $dir/display
if [ -n "\$FAIL" ]; then echo 'first line' >&2 ; echo 'cannot open display' >&2 ; exit 2 ; fi
exit 0
SH
close $fh;
chmod 0755, $fake;

## display grant helpers [ brief 72b ] : in-process calls carry no caller ##
$code{'base.display.caller'} = sub { return undef };
$code{'X-11.display.grant'}  = sub { return { 'mode' => 'true' } };
$code{'file.which'} = sub { return $_[0] eq 'scrot' ? $fake : undef };
$code{'file.slurp'} = sub {
    open my $in, qw| < |, $_[0] or return undef;
    my $s = do { local $RS = undef; <$in> };
    return \$s;
};
$data{'X-11'}{'mode'}    = 'xorg';
$data{'X-11'}{'display'} = { 'xorg' => ':7' };

load_module($_) for qw| X-11.cmd.capture-region X-11.cmd.capture-window |;

sub read_display {
    open my $in, qw| < |, "$dir/display" or return '';
    chomp( my $d = <$in> // '' );
    unlink "$dir/display";
    return $d;
}

{
    local $ENV{'DISPLAY'};
    delete $ENV{'FAIL'};
    my $r = do {
        local $call = { 'args' => "1 2 3 4 $dir/out.png" };
        $code{'X-11.cmd.capture-region'}->();
    };
    is( $r->{'mode'},   'true', 'region capture succeeds' );
    is( read_display(), ':7',   'region capture sees the zenka display' );
    ok( !defined $ENV{'DISPLAY'}, 'DISPLAY restored after the call' );

    $r = do {
        local $call = { 'args' => "42 $dir/out.png" };
        $code{'X-11.cmd.capture-window'}->();
    };
    is( $r->{'mode'},   'true', 'window capture succeeds' );
    is( read_display(), ':7',   'window capture sees the zenka display' );

    local $ENV{'FAIL'} = 1;
    $r = do {
        local $call = { 'args' => "42 $dir/out.png" };
        $code{'X-11.cmd.capture-window'}->();
    };
    is( $r->{'mode'}, 'false', 'failed window capture' );
    like(
        $r->{'data'},
        qr|: cannot open display$|,
        'last stderr line in the window reply'
    );
    $r = do {
        local $call = { 'args' => "1 2 3 4 $dir/out.png" };
        $code{'X-11.cmd.capture-region'}->();
    };
    like(
        $r->{'data'},
        qr|^capture failed \[ \d+ \] : cannot open display$|,
        'last stderr line in the region reply'
    );
}

## mpv pulse ##

my ( @execs, @routed, $opened, $suspends );
$code{'base.logs'}       = sub { return TRUE };
$code{'base.log'}        = sub { return TRUE };
$code{'mpv.open_player'} = sub { $opened++; return TRUE };
$code{'base.exec.with_timeout'}
    = sub { push @execs, [ $ENV{'PULSE_SERVER'}, $_[1] ]; return 'ok' };
$code{'protocol-7.route-send'} = sub { push @routed, $_[0]; return TRUE };
$code{'event.add_timer'}       = sub { return 1 };
$code{'base.interval.next'}    = sub { return 1 };
$code{'file.which'}            = sub { return undef };
load_module($_) for qw| pulse.wsl.select_server mpv.pulse.select_server
    mpv.pulse.disable_idle_suspend |;

{
    local $ENV{'PULSE_SERVER'} = 'native:session';
    $data{'mpv'}{'pulse'}{'wsl_interop_path'} = "$dir/no-such-interop";
    ( @execs, @routed, $opened ) = ();
    $code{'mpv.pulse.select_server'}->();
    is( $ENV{'PULSE_SERVER'}, 'native:session',
        'native linux keeps PULSE_SERVER' );
    is( scalar @execs,  0, 'native linux runs no pactl probe' );
    is( scalar @routed, 0, 'native linux asks no powershell start' );
    is( $opened,        1, 'native linux opens the player' );

    local $ENV{'PULSE_SERVER'} = 'unix:/run/user/1000/pulse/native';
    is( $code{'mpv.pulse.disable_idle_suspend'}->(),
        FALSE, 'native linux keeps module-suspend-on-idle' );
    is( scalar @execs, 0, 'no pactl unload on native linux' );

    ## wsl : fake interop path present ##
    open my $w, qw| > |, "$dir/interop" or die $OS_ERROR;
    close $w;
    $data{'mpv'}{'pulse'}{'wsl_interop_path'} = "$dir/interop";
    is( $code{'mpv.pulse.disable_idle_suspend'}->(),
        TRUE, 'wsl unloads module-suspend-on-idle' );
    is( scalar @execs, 1, 'wsl runs the pactl unload' );

    @execs                       = ();
    $opened                      = 0;
    $data{'mpv'}{'pulse_prefer'} = 'wslg';
    $code{'mpv.pulse.select_server'}->();
    is( $ENV{'PULSE_SERVER'}, 'unix:/mnt/wslg/PulseServer',
        'wsl still selects the responsive wslg server' );
    is( $opened, 1, 'wsl opens the player' );
}

done_testing();

#,,,.,,.,,.,.,.,,,,..,.,,,,,,,,,,,...,..,,,,.,..,,...,...,...,.,.,.,.,,,,,...,
#7YTT33TJRPVV4WJTS47JNXEEBV2XTK42OPQLE3WX37CINLC3FSBWX5IRP4PKMFNY3UOODUFLUQ7QK
#\\\|ZXWJNWBM35A5C6342D6MD5ACW2SW4BRZVZHELZTYFPHSWFP67XH \ / AMOS7 \ YOURUM ::
#\[7]UOVEP7J4VWRTN23TIR77YIRAMMENI7ZTVAJY7MSI4PIUP4PPYKBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
