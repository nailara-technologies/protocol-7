#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;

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
our %keys;
our $ARG;
our @ARG;

my $checks = 0;
my $failed = 0;

sub ok {
    my ( $condition, $label ) = @ARG;
    $checks++;
    if ($condition) { say "ok   : $label"; return TRUE }
    $failed++;
    say "FAIL : $label";
    return FALSE;
}

sub near {
    my ( $got, $expected ) = @ARG;
    return ( defined $got and abs( $got - $expected ) < 0.0001 );
}

sub compile_module {
    my ($name) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open( my $fh, '<:raw', $path ) or die "cannot read $name";
    my $source = join( '', <$fh> );
    close($fh);
    my $compiled = eval 'sub { ' . p7_syntax__translate($source) . ' }';
    die "$name compile : $EVAL_ERROR" if not $compiled;
    return $compiled;
}

my @modules = qw|
    protocol-7-menu.gkrellm.drag-opacity
    protocol-7-menu.gkrellm.placement
    protocol-7-menu.gkrellm.distance-opacity
    protocol-7-menu.gkrellm.fade-step
    protocol-7-menu.gkrellm.x11
    protocol-7-menu.pointer.use-native
    protocol-7-menu.pointer.native-position
    protocol-7-menu.pointer-stream-init
    protocol-7-menu.handler.pointer-stream-path
    protocol-7-menu.graphical-startup-init
    |;
my %module = map { $ARG => compile_module($ARG) } @modules;
$code{$ARG} = $module{$ARG} for keys %module;
$code{'base.curve.eval'} = sub {
    my ( $type, $t ) = @ARG;
    return $t < 0.5 ? 4 * $t**3 : 1 - ( -2 * $t + 2 )**3 / 2;
};
ok( TRUE, 'all changed menu modules compile through the p7 translator' );

my @source_names;
opendir( my $src_dir, File::Spec->catdir( $main::root_path, 'src' ) )
    or die 'cannot read src';
@source_names = readdir($src_dir);
closedir($src_dir);
my $runtime_path
    = File::Spec->catfile( $main::root_path, 'bin', 'Protocol-7' );
open( my $runtime_fh, '<:raw', $runtime_path ) or die 'cannot read runtime';
my $runtime_source = join( '', <$runtime_fh> );
close($runtime_fh);
my %missing;

for my $name (@modules) {
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open( my $fh, '<:raw', $path ) or die "cannot read $name";
    my $source = join( '', <$fh> );
    close($fh);
    while ( $source =~ m|<\[\s*([^]\s]+)\s*\]>|g ) {
        my $called = $1;
        next
            if grep { $ARG eq $called or $ARG =~ m|[.]\Q$called\E$| }
            @source_names;
        next if index( $runtime_source, "'$called'" ) >= 0;
        $missing{$called} = 1;
    }
}
ok( !keys %missing,
    'every runtime helper call resolves to an existing module name' );
say 'missing : ' . join( ' ', sort keys %missing ) if keys %missing;

my $drag = $module{'protocol-7-menu.gkrellm.drag-opacity'};
ok( near( $drag->( 0.8, 0, 100, 0.13, 3 ), 0.8 ),
    'drag starts at the current opacity'
);
ok( near( $drag->( 0.8, 300, 100, 0.13, 3 ), 0.13 ),
    'three logo widths reach drag_min' );
ok( near( $drag->( 0.8, 600, 100, 0.13, 3 ), 0.13 ),
    'drag opacity remains clamped beyond the span'
);
my $half = $drag->( 0.8, 150, 100, 0.13, 3 );
ok( $half < 0.8 && $half > 0.13, 'drag darkens reversibly inside the span' );
ok( near( $drag->( 0.8, 0, 100, 0.13, 3 ), 0.8 ),
    'returning to the drag origin restores the start opacity' );

my $place   = $module{'protocol-7-menu.gkrellm.placement'};
my $monitor = {
    'index'  => 0,
    'x'      => 0,
    'y'      => 0,
    'width'  => 1920,
    'height' => 1080
};
my $logo   = { 'x'     => 1000, 'y' => 20, 'width' => 100, 'height' => 100 };
my $gk     = { 'width' => 80,   'height' => 300 };
my $target = $place->( $logo, $gk, [$monitor], 13 );
ok( $target->{'x'} == 1010 && $target->{'y'} == 133,
    'normal placement is centered below with a 13 pixel gap'
);
$logo->{'y'} = 800;
$target = $place->( $logo, $gk, [$monitor], 13 );
ok( $target->{'x'} == 907 && $target->{'y'} == 0,
    'short space below selects the left side at monitor top'
);

my $left_monitor = {
    'index'  =>  1,
    'x'      => -1280,
    'y'      => -200,
    'width'  =>  1280,
    'height' => 1024
};
$logo   = { 'x' => -1200, 'y' => -100, 'width' => 100, 'height' => 100 };
$target = $place->( $logo, $gk, [ $monitor, $left_monitor ], 13 );
ok( $target->{'monitor'} == 1
        && $target->{'x'} >= -1280
        && $target->{'y'} >= -200
        && $target->{'x'} + 80 <= 0
        && $target->{'y'} + 300 <= 824,
    'negative monitor coordinates remain inside the logo monitor'
);
$logo   = { 'x' => 1800, 'y' => 20, 'width' => 100, 'height' => 100 };
$target = $place->( $logo, $gk, [$monitor], 13 );
ok( $target->{'x'} + 80 <= 1920 && $target->{'y'} + 300 <= 1080,
    'wide or edge placement is clamped to the same monitor'
);

my $column_monitor = {
    'index'  => 2,
    'x'      => 0,
    'y'      => 0,
    'width'  => 1366,
    'height' => 768
};
my $column_logo = { 'x' => 1200,   'y' => 20, 'width' => 59, 'height' => 59 };
my $column_gk   = { 'width' => 72, 'height' => 670 };
$target = $place->( $column_logo, $column_gk, [$column_monitor], 13 );
ok( $target->{'x'} == 1281
        && $target->{'y'} == 85
        && $target->{'logo_x'} == 1288
        && $target->{'logo_y'} == 13
        && $target->{'margin'} == 13,
    '1366x768 column uses the exact equal-margin example positions'
);

$column_monitor->{'width'}  = 1920;
$column_monitor->{'height'} = 1080;
$column_logo->{'x'}         = 1800;
$target = $place->( $column_logo, $column_gk, [$column_monitor], 13 );
ok( $target->{'x'} == 1835
        && $target->{'y'} == 85
        && $target->{'logo_x'} == 1842
        && $target->{'logo_y'} == 13
        && $target->{'margin'} == 13,
    '1920x1080 column keeps capped margins at the top right'
);

$column_monitor->{'width'}  = 1366;
$column_monitor->{'height'} = 768;
$column_logo->{'x'}         = 20;
$target = $place->( $column_logo, $column_gk, [$column_monitor], 13 );
ok( $target->{'x'} == 13
        && $target->{'y'} == 85
        && $target->{'logo_x'} == 20
        && $target->{'logo_y'} == 13
        && $target->{'margin'} == 13,
    'left edge column mirrors the top right layout'
);

$column_monitor->{'width'}  = 1920;
$column_monitor->{'height'} = 1080;
$column_logo = { 'x'     => 930, 'y' => 400, 'width' => 59, 'height' => 59 };
$column_gk   = { 'width' => 72,  'height' => 300 };
$target      = $place->( $column_logo, $column_gk, [$column_monitor], 13 );
ok( $target->{'x'} == 924
        && $target->{'y'} == 472
        && !exists $target->{'logo_x'}
        && !exists $target->{'logo_y'},
    'middle screen placement retains the old centered-below behaviour'
);

$column_monitor->{'width'}  = 1366;
$column_monitor->{'height'} = 768;
$column_logo = { 'x'     => 1288, 'y' => 13, 'width' => 59, 'height' => 59 };
$column_gk   = { 'width' => 72,   'height' => 707 };
$target      = $place->( $column_logo, $column_gk, [$column_monitor], 13 );
ok( $target->{'x'} == 1203
        && $target->{'y'} == 0
        && !exists $target->{'logo_x'}
        && !exists $target->{'logo_y'},
    'no room for the column retains the old left-side fallback'
);

my $distance = $module{'protocol-7-menu.gkrellm.distance-opacity'};
my $rects    = [
    { 'x' => 0, 'y' => 0,   'width' => 100, 'height' => 100 },
    { 'x' => 0, 'y' => 113, 'width' => 80,  'height' => 300 },
];
ok( near( $distance->( 50, 200, $rects, 0.2, 0.8, 1000 ), 0.8 ),
    'pointer inside either group rectangle gives maximum opacity'
);
ok( near( $distance->( 50, 2000, $rects, 0.2, 0.8, 1000 ), 0.2 ),
    'far pointer reaches minimum opacity' );
my $near_logo = $distance->( 50, 106, $rects, 0.2, 0.8, 1000 );
my $near_gk   = $distance->( 50, 419, $rects, 0.2, 0.8, 1000 );
ok( near( $near_logo, $near_gk ),
    'the nearer rectangle determines the group distance' );

my $step  = $module{'protocol-7-menu.gkrellm.fade-step'};
my $state = {
    'phase'        => 'fade_out',
    'started'      => 10,
    'duration'     => 0.3,
    'from_opacity' => 0.6,
    'to_x'         => 200,
    'to_y'         => 300
};
my $frame = $step->( $state, 10.15, 0.7 );
ok( $frame->{'opacity'} < 0.6 && $frame->{'opacity'} > 0 && !$frame->{'done'},
    'fade out progresses from its current opacity'
);
$frame = $step->( $state, 10.3, 0.7 );
ok( near( $frame->{'opacity'}, 0 ) && $frame->{'done'},
    'fade out reaches zero at its scaled deadline'
);
$state = {
    'phase'        => 'fade_in',
    'started'      => 20,
    'duration'     => 0.7,
    'from_opacity' => 0
};
$frame = $step->( $state, 20.35, 0.4 );
ok( $frame->{'opacity'} > 0 && $frame->{'opacity'} < 0.4,
    'fade in brightens from zero' );
$frame = $step->( $state, 20.7, 0.55 );
ok( near( $frame->{'opacity'}, 0.55 ) && $frame->{'done'},
    'fade in ends at the current distance target without a final jump'
);
$state = {
    'phase'        => 'glide',
    'started'      => 30,
    'duration'     => 0.7,
    'from_opacity' => 0.2,
    'from_x'       => 10,
    'from_y'       => 20,
    'to_x'         => 110,
    'to_y'         => 220
};
$frame = $step->( $state, 30.35, 0.8 );
ok( $frame->{'x'} > 10
        && $frame->{'x'} < 110
        && $frame->{'y'} > 20
        && $frame->{'y'} < 220
        && $frame->{'opacity'} > 0.2,
    'short release brightens and glides together'
);
$frame = $step->( $state, 30.7, 0.65 );
ok( $frame->{'x'} == 110
        && $frame->{'y'} == 220
        && near( $frame->{'opacity'}, 0.65 )
        && $frame->{'done'},
    'glide finishes exactly at its place and live opacity target'
);
my $resumed = $drag->( $frame->{'opacity'}, 0, 100, 0.13, 3 );
ok( near( $resumed, 0.65 ),
    'a new grab continues from the interrupted animation opacity' );

my @sent;
$code{'protocol-7.route-send'} = sub { push @sent, $ARG[0]; return TRUE };
$code{'base.zenka.on_restart'} = sub { return TRUE };
{
    local %ENV = %ENV;
    delete @ENV{qw| WAYLAND_DISPLAY WSL_DISTRO_NAME WSL_INTEROP |};
    @sent = ();
    $code{'protocol-7-menu.pointer.use-native'} = sub { return TRUE };
    $module{'protocol-7-menu.pointer-stream-init'}->();
    ok( !@sent, 'native xorg does not start the powershell pointer zenka' );

    $code{'protocol-7-menu.pointer.use-native'}
        = $module{'protocol-7-menu.pointer.use-native'};
    $ENV{'WAYLAND_DISPLAY'} = 'wayland-1';
    @sent = ();
    $module{'protocol-7-menu.pointer-stream-init'}->();
    ok( @sent == 1 && $sent[0]->{'command'} eq 'powershell.pointer-stream',
        'the wsl and wayland shared-memory handshake is unchanged'
    );
}

say '';
say sprintf ':: %d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,,.,...,,.,,,,,,,..,.,.,...,..,,,.,,...,.,,,..,,...,...,..,,,,,,,,,,,,.,,,.,
#X4YJ2DBNSI2WD3SJ4DKUGGFFB6HPTYXVAJGVSNVYI6VMP4AKLYZMCTL76RBUVH2DCBCBCM2GRDKO6
#\\\|S66RFISFRS2V7T3OGJY2GRBHTNGMIG3EJMHM7PX4BFVE6AECTZD \ / AMOS7 \ YOURUM ::
#\[7]DXET3OCXK4OQUTFW3AYLG6VLMPEECGPQFFPOAGNQB4CQBH5MJ6CI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
