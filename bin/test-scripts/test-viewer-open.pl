#!/usr/bin/env perl
use v5.32;
use strict;
use warnings;
use utf8;
use English;
use Encode         qw| decode_utf8 |;
use Cwd            qw| abs_path getcwd |;
use File::Basename qw| basename |;
use File::Path     qw| make_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use Gtk3;
use Time::HiRes qw| time sleep |;
use YAML::XS    qw| Dump Load |;
use constant { TRUE => 5, FALSE => 0 };
$OUTPUT_AUTOFLUSH = TRUE;

BEGIN {
    my $up   = File::Spec->updir;
    my $root = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    $main::root_path = $root;
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
Glib::Object::Introspection->setup(
    basename => 'Gdk',
    version  => '3.0',
    package  => 'Gtk3::Gdk'
);

our %data;
our %code;
our $call;
our @ARG;
my $checks = 0;
my $failed = 0;
my $first_picture_seconds;

sub verify {
    my ( $label, $condition ) = @_;
    $checks++;
    if ($condition) { say "ok   : $label"; return TRUE }
    $failed++;
    say "FAIL : $label";
    return FALSE;
}

sub compile_module {
    my ($name) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    CORE::open( my $fh, '<:raw', $path ) or die "cannot read $name";
    my $source = join '', <$fh>;
    CORE::close $fh;
    my $compiled = eval 'sub { ' . p7_syntax__translate($source) . ' }';
    die "$name compile : $EVAL_ERROR" if not $compiled;
    return $code{$name} = $compiled;
}

## native records : the real encoder and decoder ##
foreach my $kind (qw| encode decode |) {
    compile_module("base.format.inline-nested.$kind");
    $code{"format.inline-nested.$kind"}
        = $code{"base.format.inline-nested.$kind"};
}

sub put_bytes {
    my ( $path, $bytes ) = @ARG;
    CORE::open( my $fh, '>:raw', $path )
        or die "cannot write $path : $OS_ERROR";
    print {$fh} $bytes;
    CORE::close $fh;
}

sub get_bytes {
    my ($path) = @ARG;
    CORE::open( my $fh, '<:raw', $path )
        or die "cannot read $path : $OS_ERROR";
    my $bytes = join '', <$fh>;
    CORE::close $fh;
    return $bytes;
}

sub picture {
    my ( $path, $width, $height, $alpha ) = @ARG;
    my $pixbuf = Gtk3::Gdk::Pixbuf->new(
        'rgb', $alpha // FALSE,
        8,
        $width  // 3,
        $height // 2
    );
    $pixbuf->fill( $alpha ? 0x33669980 : 0x336699ff );
    $pixbuf->savev( $path, 'png', [], [] );
}

my $tmp = tempdir( CLEANUP => 1 );
my @timers;
my @sent;
my @local;
my $next_id      = 0;
my $next_session = 0;
## display grant helpers [ brief 72b ] : in-process calls carry no caller ##
$code{'base.display.caller'} = sub { return undef };
$code{'X-11.display.grant'}  = sub { return { 'mode' => 'true' } };
$code{'base.logs'}           = sub { return TRUE };
$code{'base.ntime'}          = sub { return ++$next_id };
$code{'base.time.steady'}    = sub { return time() };
$code{'base.interval.next'}  = sub {
    my ($args) = @ARG;
    return $args->{'state'}->{'delay'} // 0.013;
};
$code{'event.add_timer'} = sub {
    my ($args) = @ARG;
    my $timer  = bless { %{$args}, active => TRUE }, 'Fixture::Timer';
    push @timers, $timer;
    return $timer;
};
$code{'viewer.parent.send'}         = sub { push @sent, [@ARG]; return TRUE };
$code{'viewer.parent.push-session'} = sub { return TRUE };
$code{'viewer.parent.action'}       = sub {
    return { mode => qw| true |, data => 'action' };
};
$code{'protocol-7.command.send.local'}
    = sub { push @local, $ARG[0]; return TRUE };
$code{'protocol-7.route-send'} = sub { return TRUE };
$code{'viewer.window.ensure'}  = sub { return TRUE };
$code{'viewer.window.open'}    = sub {
    my ($id) = @ARG;
    $data{'viewer'}{'sessions'}{$id}{'window-wanted'} = TRUE;
    return { mode => qw| true |, data => $id };
};
$code{'viewer.window.close'} = sub {
    my ($id) = @ARG;
    delete $data{'viewer'}{'sessions'}{$id}{'window-wanted'};
    return { mode => qw| true |, data => $id };
};
$code{'chk-sum.amos'} = sub {
    my $number = ++$next_session;
    return join '',
        map { chr( 65 + ( $number / 26**$_ % 26 ) ) } reverse 0 .. 6;
};
$code{'format.yaml.load_str'} = sub {
    my ($text) = @ARG;
    my $value = eval { Load($text) };
    return ( undef,  $EVAL_ERROR ) if length $EVAL_ERROR;
    return ( $value, undef );
};
$code{'format.yaml.dump_str'} = sub { return Dump( $ARG[0] ) };
$code{'file.zenka_dir.data_path'}
    = sub { return File::Spec->catdir( $tmp, 'zenka-data' ) };
$code{'file.make_path'} = sub {
    make_path( $ARG[0] );
    return $ARG[0];
};
$code{'base.zenki.pause_ondemand_timeout'}  = sub { return TRUE };
$code{'base.zenki.resume_ondemand_timeout'} = sub { return TRUE };
$code{'window.gtk.is_mapped'}               = sub { return TRUE };

compile_module($_) for qw|
    viewer.attach viewer.cmd.params viewer.cmd.open viewer.open.image-info
    viewer.display.option
    viewer.open.scan viewer.open.detail viewer.session.light-start viewer.session.light-reset
    viewer.session.light-insert viewer.session.light-tick
    viewer.session.arm-timer viewer.session.detail-cache
    viewer.session.window-request viewer.session.window-range
    viewer.session.fill-tick viewer.session.window-push viewer.session.item-at
    viewer.session.set-items viewer.session.show viewer.session.close
    viewer.session.cleanup-temp viewer.window.pixbuf-cache
    viewer.window.pixbuf-load viewer.window.pixbuf-current
    viewer.window.neighbour-thumb viewer.window.panel-lines
    viewer.window.panel-thumb-layout viewer.window.gesture
    viewer.window.decode-arm viewer.window.decode-tick
    viewer.window.scale-fit viewer.window.image-area
    viewer.live.geometry viewer.live.zoom-geometry
    viewer.live.pan-limits viewer.live.pan-resist viewer.live.pan-apply
    viewer.live.current-geometry viewer.live.spring-start
    viewer.live.spring-tick
    viewer.cmd.current viewer.cmd.snapshot viewer.window.snapshot-view
    viewer.snapshot.cleanup
    viewer.live.zoom viewer.live.drag viewer.live.rotate viewer.live.update
    viewer.live.pointer-scroll viewer.live.pointer-button
    viewer.live.pointer-motion viewer.window.key-press viewer.parent.key-decide
    viewer.session.expire viewer.parent.cmd.window-state
    viewer.parent.cmd.session-activity
    viewer.window.fullscreen viewer.child.cmd.session-update
    viewer.window.animation-start viewer.window.animation-arm
    viewer.window.animation-tick viewer.window.animation-stop
    viewer.window.watch-arm viewer.window.watch-tick
    base.interval.rhythm.external
    |;
$data{'viewer'}{'child'}{'active'} = FALSE;

sub open_paths {
    my ( $paths, %extra ) = @ARG;
    my @unicode
        = map { utf8::is_utf8($ARG) ? $ARG : decode_utf8($ARG) } @{$paths};
    $call = { data => Dump( { paths => \@unicode, %extra } ) };
    return $code{'viewer.cmd.open'}->();
}

sub drain_open {
    my ($id) = @ARG;
    foreach my $round ( 0 .. 20000 ) {
        my $session = $data{'viewer'}{'sessions'}{$id};
        last if $session->{'list-done'} && not $session->{'fill'};
        $code{'viewer.session.light-tick'}->( { id => $id } )
            if not $session->{'list-done'};
        $code{'viewer.session.fill-tick'}->( { id => $id } )
            if $session->{'fill'};
    }
    return $data{'viewer'}{'sessions'}{$id};
}

my $images = File::Spec->catdir( $tmp, 'pictures' );
make_path($images);
picture( File::Spec->catfile( $images, 'image2.png' ) );
picture( File::Spec->catfile( $images, 'image10.png' ) );
picture( File::Spec->catfile( $images, "space ' quote\n雪.data" ) );
picture( File::Spec->catfile( $images, '.hidden.png' ) );
put_bytes( File::Spec->catfile( $images, 'notes.txt' ), 'not an image' );
my $named   = File::Spec->catfile( $images, 'image10.png' );
my $started = time();
my $opened  = open_paths( [$named] );
$first_picture_seconds = time() - $started;
verify( 'named image opens through native yaml arguments',
    $opened->{'mode'} eq 'true' );
my $id      = $data{'viewer'}{'open'}{'session'};
my $session = $data{'viewer'}{'sessions'}{$id};
verify(
    'named picture is selected before the directory completes',
    $session->{'item-total'} == 1
        && $session->{'light-items'}[0]{'path'} eq $named
        && not $session->{'list-done'}
);
verify( 'first picture stays within one interactive time budget',
    $first_picture_seconds < 0.5 );
drain_open($id);
my @paths = map { $ARG->{'path'} } @{ $session->{'light-items'} };
verify(
    'directory uses natural sort && leaves hidden && non-images out',
    scalar(@paths) == 3
        && $paths[0]                =~ m|image2\.png$|
        && $paths[1]                =~ m|image10\.png$|
        && decode_utf8( $paths[2] ) =~ m|雪\.data$|
);
verify( 'wrong extension opens by gdk loader content',
    scalar( grep { decode_utf8($ARG) =~ m|雪\.data$| } @paths ) == 1 );
verify(
    'the selected image keeps its place while earlier names insert',
    $session->{'light-items'}[ $session->{'current-index'} ]{'path'} eq $named
);

my $link = File::Spec->catfile( $tmp, 'given-link' );
symlink $named, $link or die "symlink : $OS_ERROR";
$opened = open_paths( [$link] );
drain_open( $data{'viewer'}{'open'}{'session'} );
verify(
    'a directly named symlink stays exactly as given',
    $opened->{'mode'} eq 'true' && grep { $ARG eq $link }
        map { $ARG->{'path'} } @{
        $data{'viewer'}{'sessions'}{ $data{'viewer'}{'open'}{'session'} }
            {'light-items'}
        }
);

my @multi = ( $paths[2], $paths[0], $named );
$opened = open_paths( \@multi );
$id     = $data{'viewer'}{'open'}{'session'};
verify(
    'several files keep exactly their argument order',
    $opened->{'mode'} eq 'true' && join( "\0",
        map { $ARG->{'path'} }
            @{ $data{'viewer'}{'sessions'}{$id}{'items'} } ) eq
        join( "\0", @multi )
);
my $reused = $id;
$opened = open_paths( [$named], new => TRUE );
verify( 'new opens a separate session',
    $opened->{'mode'} eq 'true' && $opened->{'data'} ne "viewer : $reused" );
$opened = open_paths( [$named] );
$id     = $data{'viewer'}{'open'}{'session'};
$code{'viewer.session.close'}->( $id, TRUE );
verify(
    'q-style close leaves the reusable session reopenable',
    not $data{'viewer'}{'sessions'}{$id}{'window-wanted'}
        && open_paths( [$named] )->{'mode'} eq 'true'
        && $data{'viewer'}{'open'}{'session'} eq $id
);

my $empty = File::Spec->catdir( $tmp, 'empty' );
make_path($empty);
verify( 'empty directory refuses clearly',
    open_paths( [$empty] )->{'data'} =~ m|^no images :| );
verify(
    'missing path refuses clearly',
    open_paths( [ File::Spec->catfile( $tmp, 'missing' ) ] )->{'data'}
        =~ m|^path missing :|
);
verify( 'relative path refuses clearly',
    open_paths( ['relative.png'] )->{'data'} eq 'path is not absolute' );
my $unreadable = File::Spec->catfile( $tmp, 'unreadable.png' );
picture($unreadable);
chmod 0000, $unreadable;
my $user = getpwuid($<) // $<;
verify(
    'unreadable path names the user',
    open_paths( [$unreadable] )->{'data'} eq "not readable for user "
        . "$user : $unreadable"
);
chmod 0600, $unreadable;

my $large = File::Spec->catdir( $tmp, 'large' );
make_path($large);
my $large_bytes = get_bytes($named);
for my $number ( 1 .. 5000 ) {
    my $path = File::Spec->catfile( $large, "$number.txt" );
    put_bytes( $path, $large_bytes );
}
picture( File::Spec->catfile( $large, '5001.png' ) );
$started = time();
$opened  = open_paths( [ File::Spec->catfile( $large, '5001.png' ) ] );
my $large_elapsed = time() - $started;
verify(
    '5000 entries do not delay the named first picture',
    $opened->{'mode'} eq 'true' && $large_elapsed < 0.5
);
$id = $data{'viewer'}{'open'}{'session'};
drain_open($id);
verify(
    '5000 entries complete through the existing light session',
    $data{'viewer'}{'sessions'}{$id}{'item-total'} == 5001
        && $data{'viewer'}{'sessions'}{$id}{'list-done'}
);
verify(
    'natural sort places two before ten',
    $data{'viewer'}{'sessions'}{$id}{'light-items'}[1]{'path'} =~ m|/2\.txt$|
        && $data{'viewer'}{'sessions'}{$id}{'light-items'}[2]{'path'}
        =~ m|/3\.txt$|
);

my $exif = File::Spec->catfile( $tmp, 'exif.jpg' );
my $jpeg = Gtk3::Gdk::Pixbuf->new( 'rgb', FALSE, 8, 2, 3 );
$jpeg->fill(0x336699ff);
$jpeg->savev( $exif, 'jpeg', [], [] );
my $tiff = "II*\x00\x08\x00\x00\x00\x01\x00\x12\x01\x03\x00"
    . "\x01\x00\x00\x00\x06\x00\x00\x00\x00\x00\x00\x00";
my $app1  = "Exif\x00\x00" . $tiff;
my $bytes = get_bytes($exif);
substr( $bytes, 2, 0, "\xff\xe1" . pack( 'n', length($app1) + 2 ) . $app1 );
put_bytes( $exif, $bytes );
my $window = {
    'decode-cache' => {},
    'decode-order' => [],
    'canvas'       => bless( {}, 'Fixture::Canvas' )
};
$data{'viewer'}{'sessions'}{'decode'} = {
    id              => 'decode',
    items           => [ { path => $exif } ],
    'current-index' => 0,
    'window-wanted' => TRUE,
    window          => $window,
};
my $area    = { width => 100, height => 100 };
my $decoded = $code{'viewer.window.pixbuf-load'}
    ->( 'decode', { path => $exif }, $area, 'original' );
verify(
    'exif orientation is applied once at decode',
    $decoded->get_width == 3 && $decoded->get_height == 2
);
my $entry = $window->{'decode-cache'}{"original:$exif"};
verify(
    'oriented decode retains a small neighbour copy',
    defined $entry->{'neighbour-thumb'}
        && $entry->{'neighbour-thumb'}->get_width == 3
);
my $fit = $code{'viewer.live.geometry'}
    ->( 2, 3, $area, { 'fit-max-one' => TRUE } );
verify( 'small plain images are not enlarged by fit', $fit->{'scale'} == 1 );
my $fit_limits = $code{'viewer.live.pan-limits'}->(
    { width => 100, height => 50, area => { width => 100, height => 100 } } );
verify( 'pan limits center a fitting picture on both axes',
    join( ',', @{$fit_limits}{qw| min-x max-x min-y max-y |} ) eq '0,0,0,0' );
my $large_limits
    = $code{'viewer.live.pan-limits'}->(
    { width => 300, height => 240, area => { width => 100, height => 100 } }
    );
verify(
    'pan limits allow exactly half the excess on both sides',
    join( ',', @{$large_limits}{qw| min-x max-x min-y max-y |} ) eq
        '-100,100,-70,70'
);
my $mixed_limits = $code{'viewer.live.pan-limits'}->(
    { width => 300, height => 80, area => { width => 100, height => 100 } } );
verify(
    'pan limits are independent per axis',
    $mixed_limits->{'max-x'} == 100
        && $mixed_limits->{'min-y'} == 0
        && $mixed_limits->{'max-y'} == 0
);
my $resisted_right
    = $code{'viewer.live.pan-resist'}->( 150, -100, 100, 13, FALSE );
my $resisted_left
    = $code{'viewer.live.pan-resist'}->( -150, -100, 100, 13, FALSE );
my $expected_right = 100 + 13 * ( 1 - 1 / ( 1 + 50 / 13 ) );
verify(
    'resistance matches the agreed curve on both sides',
    abs( $resisted_right - $expected_right ) < 0.000001
        && abs( $resisted_left + $expected_right ) < 0.000001
);
my $near_limit
    = $code{'viewer.live.pan-resist'}->( 101, -100, 100, 13, FALSE );
my $far_limit
    = $code{'viewer.live.pan-resist'}->( 1000000, -100, 100, 13, FALSE );
verify(
    'resistance starts one to one and remains below maximum overshoot',
    $near_limit > 100
        && $near_limit < 101
        && $far_limit < 113
        && $code{'viewer.live.pan-resist'}->( 90, -100, 100, 13, FALSE )
        == 90
);
my $reclamped = $code{'viewer.live.pan-apply'}->(
    { width => 120, height => 120, area => { width => 100, height => 100 } },
    150, -180, qw| clamp |, 0.13
);
verify(
    'zoom reclamp moves both outlying positions to the new limits',
    $reclamped->{'pan-x'} == 10 && $reclamped->{'pan-y'} == -10
);
my $reclamped_fit = $code{'viewer.live.pan-apply'}->(
    { width => 80, height => 90, area => { width => 100, height => 100 } },
    $reclamped->{'pan-x'}, $reclamped->{'pan-y'}, qw| clamp |, 0.13
);
verify( 'zooming back to fit recentres both axes',
    $reclamped_fit->{'pan-x'} == 0 && $reclamped_fit->{'pan-y'} == 0 );
my $right_area = $code{'viewer.window.image-area'}
    ->( { 'panel-hidden' => FALSE, 'panel-side' => 'right' }, 1000, 600 );
my $left_area = $code{'viewer.window.image-area'}
    ->( { 'panel-hidden' => FALSE, 'panel-side' => 'left' }, 1000, 600 );
verify(
    'panel side mirrors the picture area without changing its size',
    $right_area->{'x'} == 13
        && $left_area->{'x'} == 1000 - $right_area->{'width'} - 13
        && $left_area->{'width'} == $right_area->{'width'}
);

my $transparent = File::Spec->catfile( $tmp, 'transparent.png' );
picture( $transparent, 2, 2, TRUE );
my $alpha = $code{'viewer.window.pixbuf-load'}
    ->( 'decode', { path => $transparent }, $area, 'original' );
verify( 'transparent pixels survive for the dark cairo background',
    $alpha->get_has_alpha );

{

    package Fixture::Timer;
    sub cancel    { $_[0]->{'active'} = main::FALSE() }
    sub is_active { return $_[0]->{'active'} }

    package Fixture::Canvas;
    sub queue_draw           { $_[0]->{'draws'}++; return main::TRUE() }
    sub get_allocated_width  { return $_[0]->{'width'}  // 100 }
    sub get_allocated_height { return $_[0]->{'height'} // 100 }

    package Fixture::Window;
    sub fullscreen   { $_[0]->{'full'} = main::TRUE() }
    sub unfullscreen { $_[0]->{'full'} = main::FALSE() }

    package Fixture::KeyEvent;
    sub keyval    { return $_[0]->{'key'} }
    sub state     { my $state = $_[0]->{'state'} // 0; return \$state }
    sub x         { return 50 }
    sub y         { return 50 }
    sub direction { return $_[0]->{'direction'} // 'up' }
    sub button    { return 1 }

    package Fixture::ButtonEvent;
    sub x      { return $_[0]->{'x'} }
    sub y      { return $_[0]->{'y'} }
    sub button { return 1 }

    package Fixture::Gesture;
    sub set_state { $_[0]->{'state'} = $_[1]; return main::TRUE() }
    sub get_bounding_box_center { return ( 50, 50 ) }

    package Fixture::TimerEvent;
    sub w    { return $_[0] }
    sub data { return $_[0]->{'data'} }
}

sub finish_spring {
    my ($id) = @ARG;
    my $spring = $data{'viewer'}{'sessions'}{$id}{'live-spring'} // return;
    $spring->{'started'}
        = $code{'base.time.steady'}->(4) - $spring->{'duration'};
    $code{'viewer.live.spring-tick'}
        ->( bless { data => { id => $id } }, 'Fixture::TimerEvent' );
}

my $panel_session = {
    'name'          => 'panel',
    'current-index' => 0,
    'items'         => [
        {   'path'           => '/tmp/picture.png',
            'image-checksum' => '/tmp/picture.png',
            'detail-kinds'   => 0,
            'tags'           => [],
        }
    ],
};
my $panel_lines = $code{'viewer.window.panel-lines'}->($panel_session);
verify(
    'path identities and empty detail counts stay out of panel text',
    not grep { $ARG->{'text'} =~ m{^(?:sum|detail-kinds)\s*: } }
        @{$panel_lines}
);
$panel_session->{'items'}[0]{'image-checksum'} = 'A' x 77;
$panel_session->{'items'}[0]{'detail-kinds'}   = 2;
$panel_lines = $code{'viewer.window.panel-lines'}->($panel_session);
verify(
    'real checksums and nonzero detail counts remain visible',
    grep( { $ARG->{'text'} =~ m|^sum\s*: A+ | } @{$panel_lines} )
        && grep( { $ARG->{'text'} =~ m|^detail-kinds\s*: 2$| }
        @{$panel_lines} )
);

my $gesture_path = File::Spec->catfile( $tmp, 'gesture.png' );
picture( $gesture_path, 400, 300 );
my $thumb_session = $data{'viewer'}{'sessions'}{'decode'};
$thumb_session->{'items'} = [
    { path => $named },
    { path => $gesture_path },
    { path => $transparent },
];
$thumb_session->{'current-index'} = 1;
$thumb_session->{'panel-hidden'}  = FALSE;
$thumb_session->{'panel-side'}    = 'right';
$code{'viewer.window.pixbuf-load'}->( 'decode', $ARG, $area, 'full' )
    for @{ $thumb_session->{'items'} };
$panel_lines = $code{'viewer.window.panel-lines'}->($thumb_session);
verify(
    'the current item line sits between previous and next slots',
    join( ',', map { $ARG->{'kind'} } @{$panel_lines} )
        =~ m|thumb,muted,thumb|
);
my $right_slots = $code{'viewer.window.panel-thumb-layout'}
    ->( $thumb_session, 1000, 600, 8 );
$thumb_session->{'panel-side'} = 'left';
my $left_slots = $code{'viewer.window.panel-thumb-layout'}
    ->( $thumb_session, 1000, 600, 8 );
verify(
    'both neighbours have cached thumbnails and mirror with the panel',
    @{$right_slots} == 2
        && @{$left_slots} == 2
        && $right_slots->[0]{'index'} == 0
        && $right_slots->[1]{'index'} == 2
        && defined $right_slots->[0]{'pixbuf'}
        && defined $right_slots->[1]{'pixbuf'}
        && $left_slots->[0]{'x'} < $right_slots->[0]{'x'}
        && $left_slots->[0]{'x'} + $right_slots->[0]{'x'}
        == 1000 - $right_slots->[0]{'width'} - 13
);
$thumb_session->{'panel-side'} = 'right';
$panel_lines = $code{'viewer.window.panel-lines'}->( $thumb_session, 1 );
verify( 'narrow panel wrapping always makes progress', @{$panel_lines} > 3 );
my $thumb_canvas = $thumb_session->{'window'}{'canvas'};
@{$thumb_canvas}{qw| width height |} = ( 300, 300 );
my $small_slots = $code{'viewer.window.panel-thumb-layout'}
    ->( $thumb_session, 300, 300, 8 );
my $previous_slot = $small_slots->[0];
my $thumb_hit     = $code{'viewer.window.panel-thumb-layout'}->(
    $thumb_session, 300, 300, 8,
    $previous_slot->{'x'} + $previous_slot->{'width'} / 2,
    $previous_slot->{'y'} + $previous_slot->{'height'} / 2
);
verify(
    'thumbnail geometry supports cache-aware hit testing',
    defined $thumb_hit && $thumb_hit->{'index'} == 0
);
my $next_path = $thumb_session->{'items'}[2]{'path'};
$code{'viewer.window.pixbuf-cache'}
    ->( $thumb_session->{'window'}, 'drop', "full:$next_path" );
$code{'viewer.window.pixbuf-cache'}
    ->( $thumb_session->{'window'}, 'drop', "original:$next_path" );
my $empty_hit = $code{'viewer.window.panel-thumb-layout'}->(
    $thumb_session, 300, 300, 8,
    $small_slots->[1]{'x'} + $small_slots->[1]{'width'} / 2,
    $small_slots->[1]{'y'} + $small_slots->[1]{'height'} / 2
);
verify( 'an empty thumbnail slot is not clickable', not defined $empty_hit );
$code{'viewer.window.pixbuf-load'}
    ->( 'decode', $thumb_session->{'items'}[2], $area, 'full' );

## thumb alignment : top, center, bottom, too little room, hit test ##
{
    my $align_cfg
        = sub { $data{'viewer'}{'cfg'}{'panel'}{'thumb_align'} = shift };
    my $layout = sub {
        $code{ 'viewer.window.pane' . 'l-thumb-layout' }
            ->( $thumb_session, 1000, 600, 8, @ARG );
    };
    $align_cfg->('top');
    my $top = $layout->();
    $align_cfg->('bottom');
    my $bottom = $layout->();
    $align_cfg->('center');
    my $center = $layout->();
    verify(
        'thumb align bottom ends at height minus margin, top is unchanged',
        @{$bottom} == 2
            && $bottom->[1]{'y'} + $bottom->[1]{'height'} == 600 - 13
            && $bottom->[1]{'y'} - $bottom->[0]{'y'} - $bottom->[0]{'height'}
            == 13
            && $bottom->[0]{'y'} > $top->[0]{'y'}
    );
    verify(
        'thumb align center sits between top and bottom',
        $center->[0]{'y'} > $top->[0]{'y'} + 0
            && $center->[0]{'y'} < $bottom->[0]{'y'}
    );
    $align_cfg->('sideways');
    my $unknown = $layout->();
    verify(
        'unknown thumb align is bottom',
        $unknown->[0]{'y'} == $bottom->[0]{'y'}
    );
    $align_cfg->('bottom');
    my $tight = $code{ 'viewer.window.panel' . '-thumb-layout' }
        ->( $thumb_session, 300, 300, 8 );
    $align_cfg->('top');
    my $tight_top = $code{ 'viewer.window.panel-thu' . 'mb-layout' }
        ->( $thumb_session, 300, 300, 8 );
    verify( 'too little room falls back to the text flow',
        $tight->[0]{'y'} == $tight_top->[0]{'y'} && !$tight->[0]{'moved'} );
    $align_cfg->('bottom');
    my $moved     = $bottom->[1];
    my $moved_hit = $layout->( $moved->{'x'} + 3,  $moved->{'y'} + 3 );
    my $old_spot  = $layout->( $top->[1]{'x'} + 3, $top->[1]{'y'} + 3 );
    verify(
        'hit test follows a moved thumbnail',
        defined $moved_hit
            && $moved_hit->{'index'} == 2
            && !defined $old_spot
    );
    $align_cfg->('top');
}

my $press_event = bless {
    x => $previous_slot->{'x'} + $previous_slot->{'width'} / 2,
    y => $previous_slot->{'y'} + $previous_slot->{'height'} / 2,
    },
    'Fixture::ButtonEvent';
$code{'viewer.live.pointer-button'}
    ->( 'decode', $thumb_canvas, $press_event, TRUE );
verify(
    'a thumbnail press does not begin an image drag',
    not defined $thumb_session->{'live-drag-pointer'}
);
$code{'viewer.live.pointer-button'}
    ->( 'decode', $thumb_canvas, $press_event, FALSE );
verify(
    'a thumbnail release uses the arrow-key command path',
    $local[-1]{'command'} eq 'parent.key'
        && $local[-1]{'call_args'}{'args'} eq 'decode left'
);

my $gesture      = bless {}, 'Fixture::Gesture';
my $zoom_before  = $thumb_session->{'live-zoom'} // 1;
my $local_before = @local;
$code{'viewer.window.gesture'}
    ->( 'decode', 'pressed', $gesture, 1, $press_event->x, $press_event->y );
$code{'viewer.window.gesture'}->( 'decode', 'swipe', $gesture, -20, 0 );
$code{'viewer.window.gesture'}->( 'decode', 'zoom', $gesture, 2 );
$code{'viewer.window.gesture'}
    ->( 'decode', 'pressed', $gesture, 2, $press_event->x, $press_event->y );
verify(
    'thumbnail presses suppress swipe pinch and double tap',
    @local == $local_before
        && ( $thumb_session->{'live-zoom'} // 1 ) == $zoom_before
);
$code{'viewer.window.gesture'}->( 'decode', 'pressed', $gesture, 1, 50, 50 );
$code{'viewer.window.gesture'}->( 'decode', 'swipe', $gesture, -20, 0 );
verify(
    'a left swipe sends the next-item arrow token',
    $local[-1]{'call_args'}{'args'} eq 'decode right'
);

my $old_child_active = $data{'viewer'}{'child'}{'active'};
$data{'viewer'}{'child'}{'active'} = TRUE;
my $zoom_module = $code{'viewer.live.zoom'};
my @double_zoom;
$code{'viewer.live.zoom'} = sub {
    push @double_zoom, $_[1];
    return $zoom_module->(@_);
};
$thumb_session->{'live-zoom'} = 2;
$code{'viewer.window.gesture'}->( 'decode', 'pressed', $gesture, 2, 50, 50 );
$thumb_session->{'live-zoom'} = 1;
$code{'viewer.window.gesture'}->( 'decode', 'pressed', $gesture, 2, 50, 50 );
$code{'viewer.live.zoom'} = $zoom_module;
verify( 'double tap alternates fit and actual through the shared zoom module',
    join( ',', @double_zoom ) eq 'reset,actual' );
$thumb_session->{'live-zoom'} = 1;
$code{'viewer.window.gesture'}->( 'decode', 'pressed', $gesture, 1, 50, 50 );
$code{'viewer.window.gesture'}->( 'decode', 'zoom', $gesture, 2 );
verify( 'pinch updates the same zoom state as the keys',
    $thumb_session->{'live-zoom'} > 1 );
$data{'viewer'}{'child'}{'active'} = $old_child_active;
delete @{$thumb_canvas}{qw| width height |};
my $timer_area
    = $code{'viewer.window.image-area'}->( $thumb_session, 100, 100 );
$code{'viewer.window.pixbuf-load'}
    ->( 'decode', $thumb_session->{'items'}[1], $timer_area, 'full' );

$code{'viewer.window.pixbuf-cache'}
    ->( $thumb_session->{'window'}, 'drop', "full:$named" );
$code{'viewer.window.pixbuf-cache'}
    ->( $thumb_session->{'window'}, 'drop', "full:$next_path" );
$thumb_session->{'live-zoom'} = 1;
$code{'viewer.window.decode-tick'}->( { id => 'decode' } );
verify(
    'decode timers fetch the missing previous thumbnail first',
    defined $thumb_session->{'window'}{'decode-cache'}{"full:$named"}
        {'neighbour-thumb'}
        && not
        exists $thumb_session->{'window'}{'decode-cache'}{"full:$next_path"}
);
$code{'viewer.window.decode-tick'}->( { id => 'decode' } );
verify(
    'the following decode timer fetches the next thumbnail',
    defined $thumb_session->{'window'}{'decode-cache'}{"full:$next_path"}
        {'neighbour-thumb'}
);

my $animated = File::Spec->catfile( $tmp, 'animated.gif' );
my $gif      = "GIF89a\x01\x00\x01\x00\x80\x00\x00\x00\x00\x00\xff\xff\xff";
my $frame    = "\x21\xf9\x04\x00\x0a\x00\x00\x00\x2c\x00\x00\x"
    . "00\x00\x01\x00\x01\x00\x00\x02\x02\x44\x01\x00";
$gif .= $frame;
my $second_frame = $frame;
substr( $second_frame, 4,  1, "\x14" );
substr( $second_frame, 18, 1, "\x4c" );
put_bytes( $animated, $gif . $second_frame . "\x3b" );
my $animation_session = $data{'viewer'}{'sessions'}{'decode'};
$animation_session->{'items'}         = [ { path => $animated } ];
$animation_session->{'current-index'} = 0;
$code{'viewer.window.pixbuf-load'}
    ->( 'decode', { path => $animated }, $area, 'full' );
verify(
    'animated gif arms its own first frame deadline',
    abs($animation_session->{'window'}{'animation-interval'}{'delay'} - 0.1
    ) < 0.001
);
$code{'viewer.window.animation-tick'}->( { id => 'decode' } );
verify(
    'animation tick advances and rearms a source deadline',
    $animation_session->{'window'}{'animation-interval'}{'delay'} > 0
        && grep { $ARG->{'handler'} eq 'viewer.window.animation-tick' }
        @timers
);
$code{'viewer.window.animation-stop'}->('decode');
verify( 'animation stops when its window is hidden',
    not defined $animation_session->{'window'}{'animation-timer'} );

my $plain = $data{'viewer'}{'sessions'}{'decode'};
$plain->{'items'}                                = [ { path => $exif } ];
$plain->{'window'}{'decode-cache'}{"full:$exif"} = $entry;
$data{'viewer'}{'child'}{'active'}               = TRUE;
$plain->{'live-zoom'}                            = 1;
$plain->{'live-pan-x'}                           = 0;
$plain->{'live-pan-y'}                           = 0;
$plain->{'window'}{'gtk-window'} = bless {}, 'Fixture::Window';
$plain->{'window'}{'canvas'}     = bless {}, 'Fixture::Canvas';
$code{'viewer.live.zoom'}->( 'decode', 2, 50, 50 );
verify( 'plain zoom uses the same pointer geometry',
    $plain->{'live-zoom'} > 1 );
$code{'viewer.window.pixbuf-current'}->( 'decode', { path => $exif }, $area );
verify(
    'zoomed plain pictures decode at original resolution',
    $plain->{'window'}{'current-decode-key'} eq "original:$exif"
);
$code{'viewer.live.spring-start'}->('decode');
finish_spring('decode');
$code{'viewer.live.drag'}->( 'decode', 0,  0, qw| begin | );
$code{'viewer.live.drag'}->( 'decode', 7, -3, qw| elastic | );
verify(
    'plain drag resists movement while the picture fits',
    $plain->{'live-pan-x'} > 0 && $plain->{'live-pan-x'} < 7
);
$code{'viewer.live.drag'}->( 'decode', 0, 0, qw| end | );
verify(
    'drag release arms the viewer spring timer',
    defined $plain->{'live-spring-timer'}
        && grep { $ARG->{'handler'} eq 'viewer.live.spring-tick' } @timers
);
finish_spring('decode');
verify(
    'spring completion restores exact centred pan',
    $plain->{'live-pan-x'} == 0
        && $plain->{'live-pan-y'} == 0
        && not defined $plain->{'live-spring'}
);
$code{'viewer.live.drag'}->( 'decode', 0,    0, qw| begin | );
$code{'viewer.live.drag'}->( 'decode', 1000, 0, qw| free | );
verify( 'shift-style free drag bypasses the fitting limit',
    $plain->{'live-pan-x'} == 1000 );
$code{'viewer.live.drag'}->( 'decode', 0, 0, qw| end | );
finish_spring('decode');
verify( 'free drag release still springs back to centre',
    $plain->{'live-pan-x'} == 0 );
$code{'viewer.live.zoom'}->( 'decode', 'reset' );
$code{'viewer.live.zoom'}->( 'decode', 2 );
$code{'viewer.live.zoom'}->( 'decode', 'actual' );
verify( 'actual size maps one image pixel to one screen pixel',
    $plain->{'live-zoom'} == 1 );
$code{'viewer.live.zoom'}->( 'decode', 32 );
my $pan_geometry = $code{'viewer.live.current-geometry'}->('decode');
my $pan_limits   = $code{'viewer.live.pan-limits'}->($pan_geometry);
$code{'viewer.live.drag'}->( 'decode', 1000, 0 );
verify(
    'keyboard-style drag clamps at the positive picture edge',
    $plain->{'live-pan-x'} == $pan_limits->{'max-x'}
);
$code{'viewer.live.drag'}->( 'decode', -2000, 0 );
verify(
    'keyboard-style drag clamps at the negative picture edge',
    $plain->{'live-pan-x'} == $pan_limits->{'min-x'}
);
$code{'viewer.live.zoom'}->( 'decode', 'reset' );
verify( 'zooming out from a pan limit starts a reclamp spring',
    defined $plain->{'live-spring'} );
finish_spring('decode');
$code{'viewer.live.rotate'}->('decode');
verify(
    'plain rotation belongs to its path',
    $plain->{'image-rotations'}{$exif} == 90
);
$code{'viewer.window.fullscreen'}->('decode');
verify( 'fullscreen hides the panel',
    $plain->{'fullscreen'} && $plain->{'panel-hidden'} );
$code{'viewer.window.fullscreen'}->('decode');
verify( 'leaving fullscreen restores the panel',
    not $plain->{'fullscreen'} && not $plain->{'panel-hidden'} );
$code{'viewer.parent.key-decide'}->( 'decode', 'panel-side' );
verify( 'shift i moves an open panel to the left',
    $plain->{'panel-side'} eq 'left' && not $plain->{'panel-hidden'} );
$code{'viewer.parent.key-decide'}->( 'decode', 'panel' );
$code{'viewer.parent.key-decide'}->( 'decode', 'panel-side' );
verify( 'shift i opens a closed panel on the left',
    $plain->{'panel-side'} eq 'left' && not $plain->{'panel-hidden'} );
$code{'viewer.parent.key-decide'}->( 'decode', 'panel' );
$code{'viewer.parent.key-decide'}->( 'decode', 'panel' );
verify( 'i reopens on the remembered side',
    $plain->{'panel-side'} eq 'left' && not $plain->{'panel-hidden'} );
$code{'viewer.parent.key-decide'}->( 'decode', 'panel-side' );
verify( 'shift i moves the open panel back to the right',
    $plain->{'panel-side'} eq 'right' && not $plain->{'panel-hidden'} );
$code{'viewer.parent.key-decide'}->( 'decode', 'panel' );
$plain->{'panel-side'} = 'right';
$code{'viewer.parent.key-decide'}->( 'decode', 'panel-side' );
verify(
    'shift i always opens a closed default panel on the left',
    $plain->{'panel-side'} eq 'left' && not $plain->{'panel-hidden'}
);
$code{'viewer.parent.key-decide'}->( 'decode', 'panel-side' );

$call = { args => 'decode' };
my $current = $code{'viewer.cmd.current'}->();
verify(
    'current reports path, item position and explicit session',
    $current->{'mode'} eq 'size'
        && $current->{'data'} eq "$exif\nitem 1 / 1\nsession : decode\n"
);
$call = { args => 'MISSING' };
verify( 'current refuses a missing session clearly',
    $code{'viewer.cmd.current'}->()->{'data'} eq 'session not found' );
$data{'viewer'}{'sessions'}{'live-current'} = {
    'window-wanted' => TRUE,
    'live-mode'     => TRUE,
    'current-index' => 0,
    items           => [],
};
$call = { args => 'live-current' };
verify(
    'current describes a live picture without inventing a file',
    $code{'viewer.cmd.current'}->()->{'data'} eq
        "live picture without a file\nitem 0 / 0\nsession : live-current\n"
);
$data{'viewer'}{'sessions'}{'live-current'}{'items'}
    = [ { path => $named }, { path => $exif } ];
verify(
    'current prefers the newest saved live-camera picture',
    $code{'viewer.cmd.current'}->()->{'data'} eq
        "$exif\nitem 2 / 2\nsession : live-current\n"
);

$code{'chk-sum.amos'} = sub { return 'A' x 77 };
$code{'viewer.live.rotate'}->('decode');
$code{'viewer.live.rotate'}->('decode');
$code{'viewer.live.rotate'}->('decode');
$code{'viewer.live.zoom'}->( 'decode', 'reset' );
$call = { args => 'decode', reply_id => 'snapshot-test' };
my $snapshot = $code{'viewer.cmd.snapshot'}->();
verify(
    'unchanged snapshot returns the original without writing',
    $snapshot->{'data'} eq "unchanged : $exif"
        && not -d File::Spec->catdir( $tmp, 'zenka-data', 'snapshots' )
);
$code{'viewer.live.zoom'}->( 'decode', 2 );
my $zoomed        = $code{'viewer.cmd.snapshot'}->();
my ($zoomed_path) = $zoomed->{'data'} =~ m|^written : (/.+\.png)$|;
my $zoomed_png    = Gtk3::Gdk::Pixbuf->new_from_file($zoomed_path);
my $zoomed_record = {
    map { $ARG->[0] => $ARG->[1] } @{
        $code{'format.inline-nested.decode'}
            ->( get_bytes( $zoomed_path =~ s|\.png$|.p7|r ) )
    }
};
verify(
    'zoom writes a source-resolution crop and native state record',
    $zoomed->{'data'} =~ m|^written : |
        && $zoomed_png->get_width <= 3
        && $zoomed_png->get_height <= 2
        && $zoomed_record->{'source'} eq $exif
        && $zoomed_record->{'zoom'} > 1
        && $zoomed_record->{'mode'} eq 'view'
        && ( ( CORE::stat($zoomed_path) )[2] & 0777 ) == 0640
);
my $zoomed_again = $code{'viewer.cmd.snapshot'}->();
verify(
    'the identical zoom returns its existing file',
    $zoomed_again->{'data'} eq "existing : $zoomed_path"
);
$code{'viewer.live.zoom'}->( 'decode', 'reset' );
$code{'viewer.live.rotate'}->('decode');
my $rotated        = $code{'viewer.cmd.snapshot'}->();
my ($rotated_path) = $rotated->{'data'} =~ m|^written : (/.+\.png)$|;
my $rotated_again  = $code{'viewer.cmd.snapshot'}->();
verify(
    'rotation writes once and reuses the second result',
    $rotated->{'data'} =~ m|^written : |
        && $rotated_again->{'data'} eq "existing : $rotated_path"
        && $rotated_path ne $zoomed_path
);
my $snapshot_dir = File::Spec->catdir( $tmp, 'zenka-data', 'snapshots' );
my $whole        = $code{'viewer.window.snapshot-view'}
    ->( 'decode', 'image', $snapshot_dir );
my ($whole_path) = $whole->{'data'} =~ m{^(?:written|existing) : (/.+\.png)$};
my $whole_png = Gtk3::Gdk::Pixbuf->new_from_file($whole_path);
verify(
    'image mode retains full rotated source dimensions without a zoom crop',
    $whole_png->get_width == 2 && $whole_png->get_height == 3
);
$plain->{'panel-side'} = 'left';
$code{'viewer.live.zoom'}->( 'decode', 2 );
my $left_snapshot = $code{'viewer.window.snapshot-view'}
    ->( 'decode', 'view', $snapshot_dir );
my ($left_snapshot_path)
    = $left_snapshot->{'data'} =~ m|^written : (/.+\.png)$|;
my $left_snapshot_png = Gtk3::Gdk::Pixbuf->new_from_file($left_snapshot_path);
verify(
    'left-panel view snapshot contains only source picture pixels',
    $left_snapshot->{'data'} =~ m|^written : |
        && $left_snapshot_png->get_width <= 2
        && $left_snapshot_png->get_height <= 3
);
$code{'viewer.live.zoom'}->( 'decode', 'reset' );
my $expired = File::Spec->catfile( $snapshot_dir,
    'viewer.1.' . ( 'B' x 77 ) . '.png' );
my $unrelated = File::Spec->catfile( $snapshot_dir, 'viewer.1.old.png' );
my $outside   = File::Spec->catfile( $tmp,          'outside.png' );
put_bytes( $expired,   'old snapshot' );
put_bytes( $unrelated, 'keep' );
picture($outside);
my $old_link = File::Spec->catfile( $snapshot_dir,
    'viewer.1.' . ( 'C' x 77 ) . '.p7' );
symlink $outside, $old_link or die "snapshot symlink : $OS_ERROR";
my $old_time = time() - 14 * 86400;
utime $old_time, $old_time, $expired, $unrelated;
$code{'viewer.snapshot.cleanup'}->( time() );
verify(
    'cleanup removes only expired matching '
        . 'plain files and keeps link targets',
    not -e $expired && -f $unrelated && -l $old_link && -f $outside
);

my %before_live;
foreach my $character ( ' ', 'o', 'd', 'r', '+', '-' ) {
    my $key   = Gtk3::Gdk::unicode_to_keyval( ord $character );
    my $event = bless { key => $key }, 'Fixture::KeyEvent';
    $data{'viewer'}{'sessions'}{'key-live'}
        = { 'live-source' => {}, 'live-zoom' => 1 };
    $code{'viewer.window.key-press'}->( 'key-live', undef, $event );
    $before_live{$character} = $local[-1]{'call_args'}{'args'};
}
verify(
    'live source keys keep their existing semantic tokens',
    $before_live{' '}        =~ m| snap$|
        && $before_live{'o'} =~ m| overlay$|
        && $before_live{'d'} =~ m| delay$|
        && $before_live{'r'} =~ m| rotate$|
        && $before_live{'+'} =~ m| zoom-in$|
        && $before_live{'-'} =~ m| zoom-out$|
);
$data{'viewer'}{'sessions'}{'key-plain'} = {
    items           => [ { path => $exif } ],
    'current-index' => 0,
    'live-zoom'     => 1,
    window          => $plain->{'window'},
};
my %plain_tokens;
foreach my $character ( 'a', 'f', 'r', '+', '-', '0', '1' ) {
    my $key   = Gtk3::Gdk::unicode_to_keyval( ord $character );
    my $event = bless { key => $key }, 'Fixture::KeyEvent';
    $code{'viewer.window.key-press'}->( 'key-plain', undef, $event );
    $plain_tokens{$character} = $local[-1]{'call_args'}{'args'};
}
verify(
    'plain key table uses a for actual size && preserves digit jump',
    $plain_tokens{'a'}        =~ m| actual$|
        && $plain_tokens{'f'} =~ m| fullscreen$|
        && $plain_tokens{'r'} =~ m| rotate$|
        && $plain_tokens{'1'} =~ m| 1$|
);
my $shift = eval { Gtk3::Gdk::SHIFT_MASK() } // 1;
my $arrow = bless { key => Gtk3::Gdk::KEY_Right(), state => $shift },
    'Fixture::KeyEvent';
$data{'viewer'}{'sessions'}{'key-plain'}{'live-zoom'} = 32;
$code{'viewer.window.key-press'}
    ->( 'key-plain', bless( {}, 'Fixture::Canvas' ), $arrow );
verify( 'shift arrows pan a plain session',
    $data{'viewer'}{'sessions'}{'key-plain'}{'live-pan-x'} < 0 );
my $lock = eval { Gtk3::Gdk::LOCK_MASK() } // 2;

foreach my $case ( [ 'I', $shift ], [ 'i', $shift | $lock ], ) {
    my ( $character, $state ) = @{$case};
    my $event = bless {
        key   => Gtk3::Gdk::unicode_to_keyval( ord $character ),
        state => $state,
        },
        'Fixture::KeyEvent';
    $code{'viewer.window.key-press'}->( 'key-plain', undef, $event );
}
verify(
    'shift i maps to panel side and ignores caps lock',
    $local[-2]{'call_args'}{'args'} =~ m| panel-side$|
        && $local[-1]{'call_args'}{'args'} =~ m| panel-side$|
);

my $watch_path = File::Spec->catfile( $tmp, 'watch.png' );
picture($watch_path);
$plain->{'items'}         = [ { path => $watch_path }, { path => $exif } ];
$plain->{'current-index'} = 0;
$code{'viewer.window.watch-arm'}->('decode');
sleep 0.01;
picture( $watch_path, 4, 5 );
utime time(), time() + 2, $watch_path;
$code{'viewer.window.watch-tick'}->( { id => 'decode' } );
verify(
    'a changed file invalidates its full && original cache',
    $plain->{'image-note'} eq 'image reloaded'
        && not exists $plain->{'window'}{'decode-cache'}{"full:$watch_path"}
);
unlink $watch_path;
$code{'viewer.window.watch-tick'}->( { id => 'decode' } );
verify(
    'a disappeared file skips to a live item',
    $plain->{'current-index'} == 1
        && $plain->{'image-note'} eq 'image disappeared'
);

my $mock = File::Spec->catdir( $tmp, 'mock-bin' );
make_path($mock);
my $seen        = File::Spec->catfile( $tmp,  'wrapper.yaml' );
my $p7c         = File::Spec->catfile( $mock, 'p7c' );
my $mock_source = <<'MOCK';
#!/usr/bin/env perl
use strict;
use warnings;
local $/;
my $body = <STDIN>;
open my $fh, '>:raw', $ENV{'WRAPPER_SEEN'} or die $!;
print {$fh} $body;
close $fh;
if ( $ENV{'WRAPPER_MODE'} eq 'fail' ) {
    print "path missing : fixture\n";
    exit 1;
}
print "viewer : WRAPPER\n";
MOCK
put_bytes( $p7c, $mock_source );
chmod 0755, $p7c;
my $wrapper = File::Spec->catfile( $main::root_path, 'bin', 'p7-view' );
my $old_cwd = getcwd();
chdir $images or die "chdir fixture : $OS_ERROR";
my $command = 'WRAPPER_SEEN=' . quotemeta($seen);
$command = "WRAPPER_SEEN='$seen' PATH='$mock:$ENV{'PATH'}' DISPLAY=:fixture "
    . "$EXECUTABLE_NAME '$wrapper' \"space ' quote\n雪.data\" 2>&1";
my $wrapper_output = qx| $command |;
my $wrapper_status = $CHILD_ERROR >> 8;
chdir $old_cwd or die "chdir restore : $OS_ERROR";
my $transport = eval { Load( get_bytes($seen) ) };
verify(
    'wrapper preserves spaces quotes newline && utf-8 in native arguments',
    $wrapper_status == 0
        && ref $transport eq 'HASH'
        && $transport->{'paths'}[0] eq
        File::Spec->catfile( $images, "space ' quote\n雪.data" )
);
verify(
    'wrapper makes paths absolute from the caller directory',
    $transport->{'paths'}[0] =~ m|^\Q$images\E/|
);
$command = "WRAPPER_SEEN='$seen' WRAPPER_MODE=fail PATH='$mock:$ENV{'PATH'}' "
    . "DISPLAY=:fixture $EXECUTABLE_NAME '$wrapper' missing.png " . "2>&1";
$wrapper_output = qx| $command |;
$wrapper_status = $CHILD_ERROR >> 8;
verify( 'wrapper prints the zenka refusal && exits one',
    $wrapper_status == 1 && $wrapper_output =~ m|path missing : fixture| );
$command = "PATH='$mock:$ENV{'PATH'}' DISPLAY= "
    . "$EXECUTABLE_NAME '$wrapper' x 2>&1";
$wrapper_output = qx| $command |;
$wrapper_status = $CHILD_ERROR >> 8;
verify(
    'no display gives one clear line without calling p7c',
    $wrapper_status == 1 && $wrapper_output eq "p7-view : no display\n"
);
$command = "PATH='$mock/missing' DISPLAY=:fixture "
    . "$EXECUTABLE_NAME '$wrapper' x 2>&1";
$wrapper_output = qx| $command |;
$wrapper_status = $CHILD_ERROR >> 8;
verify(
    'no running protocol-7 gives one clear line without hanging',
    $wrapper_status == 1
        && $wrapper_output eq "p7-view : protocol-7 is not running\n"
);

my $stdin_image = File::Spec->catfile( $tmp, 'stdin.png' );
picture($stdin_image);
$command = "WRAPPER_SEEN='$seen' PATH='$mock:$ENV{'PATH'}' DISPLAY=:fixture "
    . "$EXECUTABLE_NAME '$wrapper' - < '$stdin_image' 2>&1";
$wrapper_output = qx| $command |;
$wrapper_status = $CHILD_ERROR >> 8;
$transport      = Load( get_bytes($seen) );
my $temporary = $transport->{'paths'}[0];
verify(
    'stdin arrives as a private readable temporary image',
    $wrapper_status == 0
        && -f $temporary
        && $transport->{'temporary'} eq $temporary
);
$data{'viewer'}{'sessions'}{'temporary'} = {
    'open-session' => TRUE,
    items => [ { path => $temporary, 'temporary-path' => $temporary } ],
};
$code{'viewer.session.cleanup-temp'}->('temporary');
verify( 'closing the owning session removes the stdin image',
    not -e $temporary );

{
    local $data{'viewer'}{'sessions'} = {
        'idle-open' => {
            name            => 'open',
            'open-session'  => TRUE,
            'window-wanted' => TRUE,
            'last-activity' => 1000,
        },
        'idle-system' => {
            name            => 'table-cam-live',
            'live-source'   => {},
            'window-wanted' => TRUE,
            'last-activity' => 1000,
        },
        'idle-hidden' => {
            name            => 'open-hidden',
            'open-session'  => TRUE,
            'window-wanted' => TRUE,
            'window-shown'  => FALSE,
            'last-activity' => 1000,
        },
    };
    local $code{'base.interval.next'} = sub { return 780 };
    foreach my $id (qw| idle-open idle-system |) {
        $call = { args => "$id 1" };
        $code{'viewer.parent.cmd.window-state'}->();
    }
    my $swept = $code{'viewer.session.expire'}->(2000);
    verify(
        'shown open survives while system && hidden open sessions expire',
        $swept->{'mode'} eq 'true'
            && join( ',', @{ $swept->{'data'} } ) eq
            'idle-hidden,idle-system'
            && exists $data{'viewer'}{'sessions'}{'idle-open'}
    );

    $data{'viewer'}{'sessions'}{'idle-open'}{'last-activity'} = 1000;
    local $data{'viewer'}{'cfg'}{'idle'}{'open'} = 2;
    local $code{'base.interval.next'} = sub {
        return $data{'base'}{'interval'}{'cfg'}{'type'}
            {'viewer-session-idle'}{'minutes'} * 60;
    };
    $swept = $code{'viewer.session.expire'}->(2000);
    verify(
        'numeric kind override expires a shown open session',
        join( ',', @{ $swept->{'data'} } ) eq 'idle-open'
    );
}

$data{'viewer'}{'sessions'}{'idle-pointer'} = {
    name            => 'opencv',
    'window-wanted' => TRUE,
    'window-shown'  => TRUE,
    'last-activity' => 0,
};
$code{'viewer.live.pointer-motion'}
    ->( 'idle-pointer', undef, bless( {}, 'Fixture::MotionEvent' ) );
$call = { args => $local[-1]{'call_args'}{'args'} };
$code{'viewer.parent.cmd.session-activity'}->();
verify(
    'system pointer motion reaches parent idle activity',
    $local[-1]{'command'} eq 'parent.session-activity'
        && $data{'viewer'}{'sessions'}{'idle-pointer'}{'last-activity'} > 0
);

$data{'viewer'}{'sessions'} = {};
$call = { args => '' };
verify( 'current without a session reports no open window',
    $code{'viewer.cmd.current'}->()->{'data'} eq 'no viewer window open' );
verify( 'snapshot without a session reports no open window',
    $code{'viewer.cmd.snapshot'}->()->{'data'} eq 'no viewer window open' );

say 'key table before : live space snap, o '
    . 'overlay, r rotate, d delay, + - zoom, 0 reset';
say 'key table before : plain a actual size, f fullscreen, arrows '
    . 'navigate, shift arrows pan, i panel, q close, digits jump';
say 'key table after  : unchanged live and plain tables, '
    . 'shared shift i moves or opens the panel on the left';
say 'key table shared : i toggles the panel on its '
    . 'remembered side, shift i changes side, caps lock ignored';
printf "time to first picture : %.6f s\n",  $first_picture_seconds;
printf "time with 5000 entries : %.6f s\n", $large_elapsed;
printf "\n: %d checks passed, %d failed\n", $checks - $failed, $failed;
exit( $failed ? 1 : 0 );

#,,.,,,..,.,.,,..,,,.,,.,,...,,,.,,.,,.,.,,..,..,,...,...,..,,,,.,...,,..,,..,
#IBS37IBNK34AQUZIUVZRRTCQAZUQ732C4NY5T46Q5GHIFHRG5B55QUID64TQFB5WTGJIFKZMI6IDU
#\\\|CYJXBJCQZHFH46AKVVES4NO4JBXUOULG7HJZEMP73SSUZLSUMEE \ / AMOS7 \ YOURUM ::
#\[7]OOHSNM75VA2VYEZEHD4HHPPQR7CUN22PV4VZ7AJC5HHEDSH6N4AA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
