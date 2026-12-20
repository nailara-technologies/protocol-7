#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use File::Path qw| make_path |;
use FindBin    qw| $RealBin |;
use Cwd        qw| abs_path |;
use GD;
use YAML::XS qw| Load Dump |;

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
our $call;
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
    protocol-7-menu.logo-fade.frames
    protocol-7-menu.logo-layer.state
    protocol-7-menu.logo-layer.load
    protocol-7-menu.logo-layer.save
    protocol-7-menu.logo-layer.apply
    protocol-7-menu.cmd.logo-layer
    protocol-7-menu.position.save
    protocol-7-menu.pending-indicator-update
    protocol-7-menu.cmd.show-graphical-menu
    protocol-7-menu.cmd.gtk-focus-recover
    protocol-7-menu.gkrellm.x11
    protocol-7-menu.graphical-window-init
    protocol-7-menu.graphical-startup-init
    |;
my %module = map { $ARG => compile_module($ARG) } @modules;
$code{$ARG} = $module{$ARG} for keys %module;
ok( TRUE, 'fade and layer modules compile through the p7 translator' );

my $fade      = $module{'protocol-7-menu.logo-fade.frames'};
my $state     = $module{'protocol-7-menu.logo-layer.state'};
my $near_rgba = pack( 'C*',
    255, 255, 255, 200, 20, 40, 180, 100, 0, 0, 0, 0, 0, 0, 0, 17 );
my $frames = $fade->( 'frames', $near_rgba, 2, 2, 8, '#6A5CFF' );
ok( ref($frames) eq 'ARRAY' and @$frames == 16,
    'exactly sixteen frames are precomputed'
);
ok( $frames->[0] eq $near_rgba,  'the near frame is byte-identical' );
ok( $frames->[-1] ne $near_rgba, 'the far frame derives new colors' );

my $alpha_ok   = TRUE;
my $length_ok  = TRUE;
my $colored_ok = TRUE;
for my $frame (@$frames) {
    $length_ok = FALSE if length($frame) != length($near_rgba);
    for my $offset ( 0, 4, 8, 12 ) {
        my ( $red, $green, $blue, $alpha )
            = unpack( 'C4', substr( $frame, $offset, 4 ) );
        my ( undef, undef, undef, $near_alpha )
            = unpack( 'C4', substr( $near_rgba, $offset, 4 ) );
        $alpha_ok = FALSE if $alpha != $near_alpha;
        next              if $frame ne $frames->[-1] or not $alpha;
        my $max = $red > $green ? $red : $green;
        $max = $blue if $blue > $max;
        my $min = $red < $green ? $red : $green;
        $min        = $blue if $blue < $min;
        $colored_ok = FALSE if $max == $min;
    }
}
ok( $length_ok,  'every frame retains the rgba geometry' );
ok( $alpha_ok,   'every frame retains the original alpha channel' );
ok( $colored_ok, 'every visible far pixel retains a colored hue' );
my @far_pale = unpack( 'C4', substr( $frames->[-1], 0, 4 ) );
ok( join( ',', @far_pale[ 0 .. 2 ] ) eq '106,92,255',
    'a pale line reaches the configured saturated far color'
);
my @far_glow = unpack( 'C4', substr( $frames->[-1], 4, 4 ) );
ok( $far_glow[2] > $far_glow[0]
        and $far_glow[2] > $far_glow[1]
        and $far_glow[2] < 180,
    'the blue glow becomes softer and stays blue'
);

my $levels = $fade->( 'levels', 0.5 );
ok( near( $levels->{'color'}, sqrt(0.5) )
        and near( $levels->{'opacity'}, 0.5**1.5 ),
    'half distance leads with color and slows the opacity response'
);
ok( $levels->{'color'} > 0.5 and $levels->{'opacity'} < 0.5,
    'both new responses differ from the old half-distance curve'
);
$levels = $fade->( 'levels', 0 );
ok( $levels->{'color'} == 0 and $levels->{'opacity'} == 0,
    'the near endpoint remains unchanged' );
$levels = $fade->( 'levels', 1 );
ok( $levels->{'color'} == 1 and $levels->{'opacity'} == 1,
    'the far endpoint remains unchanged' );
ok( $fade->( 'index', 0, 16 ) == 0
        and $fade->( 'index', 1,   16 ) == 15
        and $fade->( 'index', 0.5, 16 ) >= 10,
    'frame selection uses the same clamped distance value'
);

ok( $state->( 'resolve', 'above', '' ) eq 'below'
        and $state->( 'resolve', 'below', 'toggle' ) eq 'above'
        and $state->( 'resolve', 'above', 'below' ) eq 'below',
    'default toggle and explicit layer transitions resolve correctly'
);
my $invalid_state = $state->( 'resolve', 'above', 'sideways' );
ok( !defined $invalid_state, 'an invalid layer transition is rejected' );
ok( $state->( 'effective', 'below', 0 ) eq 'below'
        and $state->( 'effective', 'below', 2 ) eq 'above'
        and $state->( 'effective', 'above', 0 ) eq 'above',
    'pending questions override the effective but not chosen layer'
);

my $stored_yaml = Dump(
    {   'positions'   => { '1920x1080' => { 'x' => 13, 'y' => 21 } },
        'calibration' =>
            { '1920x1080' => { 'offset_x' => 2, 'max_dist' => 900 } },
        'logo_layer' => 'above',
        'metadata'   => { 'saved_at' => 123 },
    }
);
$code{'file.zenka_dir.load'}  = sub { return \$stored_yaml };
$code{'file.zenka_dir.write'} = sub {
    my ( undef, $content_ref ) = @ARG;
    $stored_yaml = $$content_ref;
    return length $stored_yaml;
};
$code{'base.ntime'}  = sub { return 456 };
$code{'base.log'}    = sub { return TRUE };
$code{'base.logs'}   = sub { return TRUE };
$code{'base.s_warn'} = sub { return TRUE };

my $written  = $module{'protocol-7-menu.logo-layer.save'}->('below');
my $document = Load($stored_yaml);
ok( defined $written
        and $document->{'logo_layer'} eq 'below'
        and $document->{'positions'}{'1920x1080'}{'x'} == 13
        and $document->{'calibration'}{'1920x1080'}{'max_dist'} == 900,
    'layer save preserves positions and calibration'
);
ok( $module{'protocol-7-menu.logo-layer.load'}->() eq 'below',
    'the chosen layer restores from the shared yaml file'
);
$module{'protocol-7-menu.position.save'}->( 30, 40, '1920x1080' );
$document = Load($stored_yaml);
ok( $document->{'logo_layer'} eq 'below'
        and $document->{'positions'}{'1920x1080'}{'x'} == 30
        and $document->{'calibration'}{'1920x1080'}{'offset_x'} == 2,
    'position save retains the layer and calibration'
);
$stored_yaml = Dump( { 'logo_layer' => 'invalid' } );
ok( $module{'protocol-7-menu.logo-layer.load'}->() eq 'above',
    'an invalid saved layer restores the safe above default'
);

{

    package MockMenuWindow;
    sub new            { return bless {}, shift }
    sub set_keep_above { $_[0]->{'above'} = $_[1] }
    sub set_keep_below { $_[0]->{'below'} = $_[1] }
    sub get_toplevel   { return $_[0] }
    sub get_window     { return $_[0] }
    sub get_xid        { return 42 }
}

my @x11_calls;
$code{'base.X-11.keep_above'} = sub { push @x11_calls, 'above'; return TRUE };
$code{'base.X-11.raise-window'}
    = sub { push @x11_calls, 'raise'; return TRUE };
$code{'base.X-11.keep_below'} = sub { push @x11_calls, 'below'; return TRUE };
$code{'base.X-11.lower-window'}
    = sub { push @x11_calls, 'lower'; return TRUE };
my @gk_layers;
$code{'protocol-7-menu.gkrellm.x11'} = sub {
    my ( $action, undef, $layer ) = @ARG;
    push @gk_layers, $layer if $action eq 'layer';
    return TRUE;
};

$data{'protocol-7-menu'}{'logo-layer'}        = 'below';
$data{'protocol-7-menu'}{'pending-questions'} = [];
$data{'protocol-7-menu'}{'graphical-window'}  = MockMenuWindow->new;
my $effective = $module{'protocol-7-menu.logo-layer.apply'}->();
ok( $effective eq 'below'
        and $data{'protocol-7-menu'}{'logo-layer'} eq 'below'
        and !$data{'protocol-7-menu'}{'graphical-window'}{'above'}
        and $data{'protocol-7-menu'}{'graphical-window'}{'below'}
        and !scalar(@gk_layers),
    'below applies to the logo, gkrellm is left alone'
);
$data{'protocol-7-menu'}{'pending-questions'} = [ { 'id' => 'one' } ];
$effective = $module{'protocol-7-menu.logo-layer.apply'}->();
ok( $effective eq 'above'
        and $data{'protocol-7-menu'}{'logo-layer'} eq 'below'
        and $data{'protocol-7-menu'}{'graphical-window'}{'above'}
        and !$data{'protocol-7-menu'}{'graphical-window'}{'below'}
        and !scalar(@gk_layers),
    'a pending question raises the logo without changing the choice'
);
$data{'protocol-7-menu'}{'pending-questions'} = [];
$effective = $module{'protocol-7-menu.logo-layer.apply'}->();
ok( $effective eq 'below' and !scalar(@gk_layers),
    'answering the last question restores the chosen below layer' );

$call = { 'args' => '' };
my $reply = $module{'protocol-7-menu.cmd.logo-layer'}->();
$document = Load($stored_yaml);
ok( $reply->{'mode'} eq 'true'
        and $reply->{'data'} eq 'logo layer above'
        and $document->{'logo_layer'} eq 'above',
    'the cube command defaults to toggle saves and names the new state'
);
$call  = { 'args' => 'invalid' };
$reply = $module{'protocol-7-menu.cmd.logo-layer'}->();
ok( $reply->{'mode'} eq 'false'
        and $data{'protocol-7-menu'}{'logo-layer'} eq 'above',
    'an invalid cube command leaves the chosen state unchanged'
);

my $logo_path = File::Spec->catfile( $main::root_path,
    qw| data gfx logos nailara.png | );
open( my $logo_fh, '<:raw', $logo_path ) or die 'cannot read logo png';
my $logo = GD::Image->newFromPng($logo_fh);
close($logo_fh);
my ( $logo_w, $logo_h ) = $logo->getBounds;
my $logo_rgba = '';
for my $y ( 0 .. $logo_h - 1 ) {
    for my $x ( 0 .. $logo_w - 1 ) {
        my $pixel = $logo->getPixel( $x, $y );
        my ( $red, $green, $blue ) = $logo->rgb($pixel);
        my $alpha = 255 - int( $logo->alpha($pixel) * 255 / 127 + 0.5 );
        $logo_rgba .= pack( 'C4', $red, $green, $blue, $alpha );
    }
}
my $logo_frames
    = $fade->( 'frames', $logo_rgba, $logo_w, $logo_h, $logo_w * 4,
    '#6A5CFF' );
my $output_dir = File::Spec->catdir( $main::root_path,
    qw| data scratchpad menu-logo-fade | );
make_path($output_dir);

sub write_png_frame {
    my ( $name, $rgba ) = @ARG;
    my $image = GD::Image->new( $logo_w, $logo_h, 1 );
    $image->alphaBlending(0);
    $image->saveAlpha(1);
    for my $y ( 0 .. $logo_h - 1 ) {
        for my $x ( 0 .. $logo_w - 1 ) {
            my ( $red, $green, $blue, $alpha )
                = unpack( 'C4',
                substr( $rgba, ( $y * $logo_w + $x ) * 4, 4 ) );
            my $gd_alpha = 127 - int( $alpha * 127 / 255 + 0.5 );
            $image->setPixel( $x, $y,
                $image->colorAllocateAlpha( $red, $green, $blue, $gd_alpha )
            );
        }
    }
    my $path = File::Spec->catfile( $output_dir, $name );
    open( my $fh, '>:raw', $path ) or die "cannot write $name";
    print {$fh} $image->png;
    close($fh);
    return -s $path;
}

my @rendered = (
    write_png_frame( 'near.png',   $logo_frames->[0] ),
    write_png_frame( 'middle.png', $logo_frames->[7] ),
    write_png_frame( 'far.png',    $logo_frames->[-1] )
);
ok( scalar( grep { $_ and $_ > 8 } @rendered ) == 3,
    'near middle and far review pngs render from the existing logo' );

for my $name (qw| rc.xml lxde-rc.xml |) {
    my $path = File::Spec->catfile( $main::root_path,
        qw| data configs desktop photonic .config openbox |, $name );
    open( my $fh, '<:raw', $path ) or die "cannot read $name";
    my $source = join( '', <$fh> );
    close($fh);
    my @bindings = $source =~ m|<keybind\s+key="W-M">|g;
    ok( @bindings == 1
            and $source =~ m|p7c protocol-7-menu[.]logo-layer toggle|,
        "$name has one W-M logo layer binding"
    );
}

say '';
say sprintf ':: %d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,.,,,.,,,,,,...,...,.,.,..,,.,.,.,.,,,,,.,,,..,,...,...,.,,,.,.,,,,,,,,,..,,
#T6AFANUHJ52RNEWMVOAS3ZQ2ON4NTQGFGRCTJBQC6WD43OQXCXRDY4L6S3Z6I7QQTBXD2GXWV62QS
#\\\|I5LGQKZ2NUC2GLM372UK6XJTCABXWZV2TRE6EQJP377SANOEPPE \ / AMOS7 \ YOURUM ::
#\[7]Z5GMZXYO3ADWHOLIDVTY2BEI3W7Q2H5YKQOBIE4PWJXHUWR4FGAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
