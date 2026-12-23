#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use utf8;

use Cwd qw| abs_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use Cairo      ();
use Gtk3;
use IO::Select;
use POSIX       ();
use Time::HiRes qw| sleep |;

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
    'basename' => 'Gdk',
    'version'  => '3.0',
    'package'  => 'Gtk3::Gdk'
);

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
    CORE::open( my $fh, '<:raw', $path ) or die "cannot read $name";
    my $source = join( '', <$fh> );
    CORE::close($fh);
    my $compiled = do {
        local $SIG{__WARN__} = sub { warn "$name : $ARG[0]" };
        eval 'sub { ' . p7_syntax__translate($source) . ' }';
    };
    die "$name compile : $EVAL_ERROR" if not $compiled;
    $code{$name} = $compiled;
    return $compiled;
}

sub slurp {
    my ($path) = @ARG;
    CORE::open( my $fh, '<:raw', $path ) or return '';
    my $text = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> }
        // '';
    CORE::close($fh);
    return $text;
}

sub put_file {
    my ( $path, $text ) = @ARG;
    CORE::open( my $fh, '>:raw', $path ) or die "cannot write $path";
    print {$fh} $text;
    CORE::close($fh);
}

my $tmp       = tempdir( CLEANUP => 1 );
my $data_root = File::Spec->catdir( $tmp, 'data' );
my $pid_file  = File::Spec->catfile( $tmp, 'ffmpeg.pid' );
my $fake      = File::Spec->catfile( $tmp, 'ffmpeg' );
my $frame_one = "\xFF\xD8first\xFF\xD9\x00\x00";
my $frame_two = "\xFF\xD8second\xFF\xD9\x00\x00\x00";
$ENV{'FAKE_PID_FILE'} = $pid_file;

my $ffmpeg_source = <<'FAKE_FFMPEG';
use strict;
use warnings;
CORE::open( my $pid_fh, '>', $ENV{'FAKE_PID_FILE'} ) or die $!;
print {$pid_fh} $$;
CORE::close($pid_fh);
my ( $jpeg_fd, $raw_fd ) = @ARGV;
$jpeg_fd =~ s|^pipe:||;
$raw_fd  =~ s|^pipe:||;
CORE::open( my $jpeg, '>&=', $jpeg_fd ) or die $!;
CORE::open( my $raw,  '>&=', $raw_fd )  or die $!;
binmode($jpeg);
binmode($raw);
select( ( select($jpeg), $| = 1 )[0] );
select( ( select($raw),  $| = 1 )[0] );
my $one = "\xFF\xD8first\xFF\xD9\x00\x00";
my $two = "\xFF\xD8second\xFF\xD9\x00\x00\x00";
my $raw_one = 'A' x 48;
my $raw_two = 'B' x 48;
if ( length( $ENV{'FAKE_FFMPEG_ARGS'} // '' ) ) {
    CORE::open( my $seen, '>', $ENV{'FAKE_FFMPEG_ARGS'} ) or die $!;
    print {$seen} join "\n", @ARGV;
    CORE::close($seen);
}
my $mode = $ENV{'FAKE_FFMPEG_MODE'} // 'normal';
if ( $mode eq 'hang' ) {
    sleep 60;
    exit 0;
}
if ( $mode ne 'stall-jpeg' ) {
    my $bytes = "garbage" . $one . "noise" . $two;
    foreach my $part ( $bytes =~ m|.{1,3}|gs ) {
        print {$jpeg} $part;
        select( undef, undef, undef, 0.001 );
    }
}
if ( $mode ne 'stall-raw' ) {
    foreach my $part ( ( $raw_one . $raw_two ) =~ m|.{1,7}|gs ) {
        print {$raw} $part;
        select( undef, undef, undef, 0.001 );
    }
}
exit 0 if $mode eq 'once';
sleep 60;
exit 0;
FAKE_FFMPEG
put_file( $fake, "#!$EXECUTABLE_NAME\n$ffmpeg_source" );
chmod 0755, $fake;

my @io_watchers;
my @timers;
my @replies;
my @interval_calls;
my $clock  = 100;
my $ntime  = 8_000_000_000;
my %loaded = ( 'Fcntl' => TRUE );

{

    package Fixture::Watcher;

    sub new {
        my ( $class, $kind, $args ) = @ARG;
        return bless { %{$args}, 'kind' => $kind, 'active' => 1 }, $class;
    }
    sub cancel    { $_[0]->{'active'} = 0; return main::TRUE() }
    sub is_active { return $_[0]->{'active'} ? main::TRUE() : main::FALSE() }
    sub data      { return $_[0]->{'data'} }

    package Fixture::Event;
    sub w { return $_[0]->{'w'} }
}

$code{'base.logs'}           = sub { return TRUE };
$code{'base.perlmod.loaded'} = sub { return $loaded{ $ARG[0] } // FALSE };
$code{'base.perlmod.load'}   = sub {
    my $module = shift // return FALSE;
    ( my $file = "$module.pm" ) =~ s|::|/|g;
    require $file;
    $loaded{$module} = TRUE;
    return TRUE;
};
$code{'base.fork'}    = sub { return CORE::fork() };
$code{'base.waitpid'} = sub {
    my ( $pid, $flags ) = @ARG;
    return CORE::waitpid( $pid, $flags // 0 );
};
$code{'base.time.steady'}  = sub { return $clock += 0.001 };
$code{'base.ntime'}        = sub { return ++$ntime };
$code{'base.n2u_time'}     = sub { return $ARG[0] / 4200 + 1023228000 };
$code{'base.u2n_time'}     = sub { return ( $ARG[0] - 1023228000 ) * 4200 };
$code{'base.event.add_io'} = sub {
    my $watcher = Fixture::Watcher->new( 'io', $ARG[0] );
    push @io_watchers, $watcher;
    return $watcher;
};
$code{'base.event.add_timer'} = sub {
    my $timer = Fixture::Watcher->new( 'timer', $ARG[0] );
    push @timers, $timer;
    return $timer;
};
$code{'event.add_io'}       = $code{'base.event.add_io'};
$code{'event.add_timer'}    = $code{'base.event.add_timer'};
$code{'base.interval.next'} = sub {
    my $args = shift;
    push @interval_calls, $args;
    my $count = ++$args->{'state'}->{'count'};
    return 0.05 * $count;
};
$code{'base.callback.cmd_reply'} = sub {
    push @replies, { 'id' => $ARG[0], %{ $ARG[1] } };
    return TRUE;
};
$code{'base.zenki.pause_ondemand_timeout'}  = sub { return TRUE };
$code{'base.zenki.resume_ondemand_timeout'} = sub { return TRUE };
$code{'file.zenka_dir.data_path'}           = sub { return $data_root };
$code{'viewer.parent.send'}                 = sub { return TRUE };
$code{'viewer.parent.push-session'}         = sub { return TRUE };

compile_module($_) for qw|
    viewer.window.scale-fit viewer.window.image-area viewer.live.jpeg-push
    viewer.live.raw-push viewer.live.geometry viewer.live.zoom-geometry
    viewer.live.output-size viewer.live.update viewer.live.overlay
    viewer.live.start viewer.live.handler.io viewer.live.drain viewer.live.stop
    viewer.live.ended viewer.live.reconnect-arm viewer.live.retry
    viewer.live.snap viewer.live.full viewer.live.home viewer.live.rotate
    viewer.live.zoom viewer.live.current-geometry viewer.live.spring-start
    viewer.live.note viewer.live.resize-tick viewer.live.turn
    viewer.child.cmd.session-update
    |;

my $state = {};
$code{'viewer.live.jpeg-push'}->( $state, "junk\xFF" );
$code{'viewer.live.jpeg-push'}->( $state, "\xD8first\xFF" );
$code{'viewer.live.jpeg-push'}->( $state, "\xD9\x00\x00noise" );
foreach my $chunk ( $frame_two =~ m|.{1,2}|gs ) {
    $code{'viewer.live.jpeg-push'}->( $state, $chunk );
}
check( 'jpeg split, padding and garbage yield exact newest bytes',
    $state->{'newest'} eq $frame_two );
check( 'only newest jpeg sequence is retained', $state->{'sequence'} == 2 );
check( 'jpeg parser buffer stays bounded', length $state->{'buffer'} <= 2 );
my $oversize = { 'maximum' => 1024 };
$code{'viewer.live.jpeg-push'}->( $oversize, "\xFF\xD8" . 'x' x 2048 );
check( 'broken jpeg cannot grow parser memory',
    length $oversize->{'buffer'} == 0 && defined $oversize->{'error'} );

my $raw = {};
$code{'viewer.live.raw-push'}->( $raw, 'A' x 3, 4 );
$code{'viewer.live.raw-push'}->( $raw, 'A' . 'BBBBCCCC', 4 );
check( 'raw split frames retain only the newest frame',
    $raw->{'newest'} eq 'CCCC' );
check( 'raw parser keeps less than one incomplete frame',
    length $raw->{'buffer'} < 4 );
my $surface
    = Cairo::ImageSurface->create_for_data( 'B' x 48, 'argb32', 4, 3, 16 );
check(
    'raw bgra bytes create a cairo surface without pixel loops',
    $surface->get_width == 4 && $surface->get_stride == 16
);

my $area = { 'x' => 10, 'y' => 20, 'width' => 800, 'height' => 600 };
my $fit  = $code{'viewer.live.geometry'}->( 1600, 1200, $area, {} );
check( 'fit geometry preserves aspect ratio',
    abs( $fit->{'scale'} - 0.5 ) < 0.0001 && $fit->{'width'} == 800 );
my $rotated = $code{'viewer.live.geometry'}
    ->( 1600, 1200, $area, { 'rotate' => 90 } );
check(
    'rotation geometry swaps displayed dimensions',
    $rotated->{'width'} == 450 && $rotated->{'height'} == 600
);
my $zoomed = $code{'viewer.live.zoom-geometry'}
    ->( {}, 2, 210, 220, 1600, 1200, $area );
my $before_x = ( 210 - $fit->{'x'} ) / $fit->{'scale'};
my $after_x  = ( 210 - $zoomed->{'geometry'}->{'x'} )
    / $zoomed->{'geometry'}->{'scale'};
check( 'wheel zoom keeps the pointer image coordinate stationary',
    abs( $before_x - $after_x ) < 0.0001 );
my @output = $code{'viewer.live.output-size'}->( 3264, 2448, 800, 600 );
check( 'raw output follows canvas aspect without distortion',
    $output[0] == 800 && $output[1] == 600 );
$data{'viewer'}{'sessions'}{'geometry'} = { 'live-overlay' => 'off' };
$code{'viewer.live.overlay'}->('geometry');
$code{'viewer.live.overlay'}->('geometry');
check( 'overlay action reaches difference mode',
    $data{'viewer'}{'sessions'}{'geometry'}{'live-overlay'} eq 'difference' );

$code{'viewer.window.image-area'} = sub {
    return { 'x' => 0, 'y' => 0, 'width' => 4, 'height' => 3 };
};
$data{'viewer'}{'child'}{'active'}  = TRUE;
$data{'viewer'}{'sessions'}{'live'} = {
    'id'          => 'live',
    'window'      => {},
    'live-source' => {
        'argv' => [
            $fake,
            qw| pipe:jpeg pipe:raw |,
            'scale={raw-width}:{raw-height}:flags=x',
            '-lowres', '{half}'
        ],
        'source-width'  => 4,
        'source-height' => 3,
        'raw-width'     => 4,
        'raw-height'    => 3,
    },
};

sub pump_events {
    my $activity = FALSE;
    for my $watcher (@io_watchers) {
        next if not $watcher->is_active;
        my $selector = IO::Select->new( $watcher->{'fd'} );
        next if not $selector->can_read(0.01);
        my $handler = $watcher->{'handler'};
        $code{$handler}->( bless { 'w' => $watcher }, 'Fixture::Event' );
        $activity = TRUE;
    }
    return $activity;
}

sub wait_for {
    my ( $condition, $label ) = @ARG;
    foreach my $round ( 0 .. 499 ) {
        return TRUE if $condition->();
        sleep(0.01) if not pump_events();
    }
    my $error = $data{'viewer'}{'sessions'}{'live'}{'live-source-error'}
        // '';
    die "timeout : $label : $error";
}

sub start_fake {
    my ($mode) = @ARG;
    $code{'viewer.live.stop'}->('live');
    my $session = $data{'viewer'}{'sessions'}{'live'};
    delete $session->{'live-frames'};
    delete $session->{'live-reconnect-timer'};
    $session->{'live-source'}->{'raw-frame-bytes'} = 48;
    $ENV{'FAKE_FFMPEG_MODE'} = $mode;
    my $started = $code{'viewer.live.start'}->('live');
    check( "fake ffmpeg $mode starts", $started->{'mode'} eq 'true' );
    return $started;
}

sub process_gone {
    my ($pid) = @ARG;
    return TRUE  if not defined $pid or $pid !~ m|^\d+$|;
    return FALSE if CORE::open( my $fh, '<', "/proc/$pid/stat" );
    return TRUE;
}

start_fake('normal');
wait_for(
    sub {
        ( $data{'viewer'}{'sessions'}{'live'}{'live-frames'}{'jpeg'}
                {'sequence'} // 0 ) == 2
            and ( $data{'viewer'}{'sessions'}{'live'}{'live-frames'}{'raw'}
            {'sequence'} // 0 ) == 2;
    },
    'both fragmented streams'
);
my $live = $data{'viewer'}{'sessions'}{'live'};
check( 'fake two-stream newest jpeg wins',
    $live->{'live-frames'}{'jpeg'}{'data'} eq $frame_two );
check( 'fake two-stream newest raw wins',
    $live->{'live-frames'}{'raw'}{'data'} eq 'B' x 48 );
my $snap_path = File::Spec->catfile( $tmp, 'snap.jpg' );
my $snapped   = $code{'viewer.live.snap'}->( 'live', $snap_path );
check(
    'snap writes bytes identical to the source frame',
    $snapped->{'mode'} eq 'true' && slurp($snap_path) eq $frame_two
);
$code{'viewer.live.stop'}->('live');

start_fake('stall-raw');
wait_for(
    sub {
        ( $data{'viewer'}{'sessions'}{'live'}{'live-frames'}{'jpeg'}
                {'sequence'} // 0 ) == 2;
    },
    'stalled raw pipe'
);
check( 'stalled raw pipe does not block jpeg',
    $live->{'live-frames'}{'jpeg'}{'data'} eq $frame_two );
$code{'viewer.live.stop'}->('live');

start_fake('stall-jpeg');
wait_for(
    sub {
        ( $data{'viewer'}{'sessions'}{'live'}{'live-frames'}{'raw'}
                {'sequence'} // 0 ) == 2;
    },
    'stalled jpeg pipe'
);
check(
    'stalled jpeg pipe does not block raw pixels',
    $live->{'live-frames'}{'raw'}{'data'} eq 'B' x 48
);
$code{'viewer.live.stop'}->('live');

start_fake('hang');
my $camera_pid = $live->{'live-process'}{'pid'};
$code{'viewer.live.stop'}->('live');
check( 'close kills and reaps ffmpeg',
    process_gone($camera_pid) && not defined $live->{'live-process'} );

start_fake('once');
wait_for( sub { not defined $live->{'live-process'} }, 'source reconnect' );
check(
    'source end retains last frame and clear reconnect line',
    $live->{'live-frames'}{'jpeg'}{'data'} eq $frame_two
        && $live->{'live-status'} =~ m|reconnecting|
);
check(
    'source end arms reconnect through interval helper',
    grep { $_->{'type'} eq 'viewer-live-reconnect' } @interval_calls
);
my $timer = delete $live->{'live-reconnect-timer'};
$timer->cancel if defined $timer;
$code{'viewer.live.reconnect-arm'}->('live');
my @delays = map { $_->{'after'} }
    grep { $_->{'handler'} eq 'viewer.live.retry' } @timers;
check( 'reconnect delays grow', @delays >= 2 && $delays[1] > $delays[0] );
$code{'viewer.live.stop'}->('live');

my $decode_session = $data{'viewer'}{'sessions'}{'live'};
my $tiny_path      = File::Spec->catfile( $tmp, 'tiny.jpg' );
my $tiny_pixbuf    = Gtk3::Gdk::Pixbuf->new( 'rgb', FALSE, 8, 2, 3 );
$tiny_pixbuf->fill(0x336699ff);
$tiny_pixbuf->savev( $tiny_path, 'jpeg', [], [] );
$decode_session->{'live-frames'}{'jpeg'} = {
    'data'     => slurp($tiny_path) . "\x00\x00\x00",
    'sequence' => 9,
    'arrival'  => 1,
};
my $full = $code{'viewer.live.full'}->('live');
check(
    'full jpeg with zero padding becomes a drawable surface',
    ref $full
        && $full->{'width'} == 2
        && $full->{'height'} == 3
        && $full->{'surface'}->isa('Cairo::ImageSurface')
);
$decode_session->{'live-frames'}{'jpeg'}{'sequence'} = 10;
$decode_session->{'live-full-next'} = 9e9;
check(
    'full decode is paced, the last picture stays',
    $code{'viewer.live.full'}->('live')->{'sequence'} == 9
);
$decode_session->{'live-full-next'} = 0;
check( 'a newer full frame follows',
    $code{'viewer.live.full'}->('live')->{'sequence'} == 10 );

## window process side : what a snap, a key and a moved window may not ##
## break                                                               ##
{
    local $data{'viewer'}{'child'}{'active'} = TRUE;
    local $code{'viewer.window.open'}
        = sub { return { 'mode' => 'true', 'data' => 'live' } };
    local $code{'viewer.window.decode-arm'}    = sub { return TRUE };
    local $code{'viewer.live.resize-arm'}      = sub { return TRUE };
    local $code{'viewer.child.session-decode'} = sub {
        return {
            'id'          => 'live',
            'live-source' => { 'argv' => ['other'] },
            'live-mode'   => TRUE,
            'live-rotate' => 90,
            'items'       => [ { 'path' => '/new.jpg' } ],
        };
    };
    local $code{'viewer.cmd.params'} = sub {
        return {
            'mode' => 'true',
            'data' => { 'params' => $call->{'param'} }
        };
    };
    start_fake('hang');
    my $session = $data{'viewer'}{'sessions'}{'live'};
    my $pid     = $session->{'live-process'}{'pid'};
    $session->{'live-zoom'}           = 3;
    $session->{'live-frames'}{'jpeg'} = { 'sequence' => 3 };
    $session->{'live-pan-x'}          = 40;
    my $update = sub {
        local $call = { 'param' => { 'id' => 'live', @ARG }, 'data' => 'x' };
        return $code{'viewer.child.cmd.session-update'}->();
    };
    $update->( 'mode' => 'replay' );
    $session = $data{'viewer'}{'sessions'}{'live'};
    check(
        'replay after a snap keeps the running camera, frames and zoom',
        ( $session->{'live-process'}{'pid'} // 0 ) == $pid
            && $session->{'live-source'}{'argv'}[0] ne 'other'
            && $session->{'live-zoom'} == 3
            && defined $session->{'live-frames'}{'jpeg'}
    );
    check(
        'replay brings the new steps and parent-owned view',
        $session->{'items'}[0]{'path'} eq '/new.jpg'
            && $session->{'live-rotate'} == 90
    );
    $update->( 'mode' => 'live-state', 'live-overlay' => 'half' );
    check(
        'an overlay key keeps the pointer zoom',
        $session->{'live-zoom'} == 3
            && $session->{'live-pan-x'} == 40
            && $session->{'live-overlay'} eq 'half'
    );
    $update->( 'mode' => 'live-state', 'live-note' => 'saved step 000007' );
    check(
        'a note clears by its own timer in the window process',
        $session->{'live-note'} eq 'saved step 000007'
            && grep { $_->{'handler'} eq 'viewer.live.note-tick' } @timers
    );
    $update->( 'mode' => 'live-zoom', 'factor' => 'reset' );
    check( 'zoom reset centers the picture',
        $session->{'live-zoom'} == 1 && $session->{'live-pan-x'} == 0 );

    ## a moved window : same size, same camera process ##
    local $code{'viewer.window.image-area'} = sub {
        return {
            'x'      => 0,
            'y'      => 0,
            'width'  => $ARG[1],
            'height' => $ARG[2]
        };
    };
    my $size = [ 640, 480 ];
    local $session->{'window'}
        = { 'canvas' => bless( $size, 'Test::Canvas' ) };
    {
        no warnings 'once';
        *Test::Canvas::get_allocated_width  = sub { $ARG[0]->[0] };
        *Test::Canvas::get_allocated_height = sub { $ARG[0]->[1] };
        *Test::Canvas::queue_draw           = sub {1};
        *Test::Tick::w                      = sub { $ARG[0] };
        *Test::Tick::data = sub { return { 'id' => 'live' } };
    }
    $session->{'live-source'}{'source-width'}  = 4;
    $session->{'live-source'}{'source-height'} = 3;
    my $tick = bless {}, 'Test::Tick';
    $code{'viewer.live.resize-tick'}->($tick);
    my $sized = $session->{'live-process'}{'pid'};
    $code{'viewer.live.resize-tick'}->($tick);
    check(
        'a moved window does not restart the camera',
        $session->{'live-process'}{'pid'} == $sized
    );
    @{$size} = ( 320, 240 );
    $code{'viewer.live.resize-tick'}->($tick);
    check( 'another window size restarts the scaled stream',
        $session->{'live-process'}{'pid'} != $sized && process_gone($sized) );

    $session->{'live-frames'}{'jpeg'}
        = { 'data' => $frame_two, 'sequence' => 3, 'arrival' => -99 };
    my $stale = $code{'viewer.live.snap'}
        ->( 'live', File::Spec->catfile( $tmp, 'stale.jpg' ) );
    check( 'an old frame is not saved as a new step',
        $stale->{'mode'} eq 'false' );
    $code{'viewer.live.stop'}->('live');
}

## the picture kind : anything but full breaks the viewer cache of opencv ##
{
    my @kinds;
    local $code{'viewer.window.pixbuf-cache'} = sub { return undef };
    local $code{'viewer.window.decode-arm'}   = sub { return TRUE };
    local $code{'viewer.window.pixbuf-load'}
        = sub { push @kinds, $ARG[3]; return undef };
    compile_module('viewer.window.pixbuf-current');
    my $area = { 'width' => 100, 'height' => 100 };
    local $data{'viewer'}{'sessions'}{'plain'} = { 'window' => {} };
    local $data{'viewer'}{'sessions'}{'zoomed'}
        = { 'window' => {}, 'live-source' => {}, 'live-zoom' => 3 };
    $code{'viewer.window.pixbuf-current'}->( $_, { 'path' => '/a' }, $area )
        for qw| plain zoomed |;
    check( 'stored pictures : full by default, original only zoomed in live',
        "@kinds" eq 'full original' );
}

{
    my $seen = File::Spec->catfile( $tmp, 'seen-args' );
    local $ENV{'FAKE_FFMPEG_ARGS'} = $seen;
    $data{'viewer'}{'sessions'}{'live'}{'live-source'}{$_} = 400
        for qw| source-width raw-width |;
    $data{'viewer'}{'sessions'}{'live'}{'live-source'}{$_} = 300
        for qw| source-height raw-height |;
    start_fake('hang');
    wait_for( sub { -s $seen }, 'recorded arguments' );
    my ($scale) = grep {m|^scale=|} split m|\n|, slurp($seen);
    check(
        'source gets a separate width and height',
        $scale =~ m|^scale=[1-9]\d*:[1-9]\d*:flags=x\z|
    );
    $code{'viewer.live.stop'}->('live');
}
{
    my $area = { 'x' => 0, 'y' => 0, 'width' => 400, 'height' => 300 };
    my $view
        = { 'rotate' => 0, 'zoom' => 3, 'pan-x' => -250, 'pan-y' => -100 };
    my ( $x, $y ) = ( $view->{'pan-x'}, $view->{'pan-y'} );
    foreach my $rotate ( 90, 180, 270, 0 ) {
        my ( $next_x, $next_y )
            = $code{'viewer.live.turn'}->( 400, 300, $area, $view, $rotate );
        $view = {
            'rotate' => $rotate,
            'zoom'   => 3,
            'pan-x'  => $next_x,
            'pan-y'  => $next_y
        };
    }
    check(
        'four turns of a zoomed view end where they began',
        abs( $view->{'pan-x'} - $x ) < 0.01
            && abs( $view->{'pan-y'} - $y ) < 0.01
    );
}

{
    ## looking at a stored picture may not invent a running camera ##
    my $session = $data{'viewer'}{'sessions'}{'live'};
    delete $session->{'live-process'};
    local $code{'viewer.window.image-area'}
        = sub { return { 'width' => $ARG[1], 'height' => $ARG[2] } };
    local $session->{'live-mode'} = FALSE;
    compile_module('plugin.viewer.live.render');
    $code{'plugin.viewer.live.render'}->( $session, undef, {} );
    check( 'drawing a stored picture leaves no empty camera process',
        not exists $session->{'live-process'} );
}

my $child_death_pid;
CORE::unlink($pid_file);
CORE::pipe( my $child_read, my $child_write ) or die 'child test pipe';
my $viewer_pid = CORE::fork();
die 'viewer child fork failed' if not defined $viewer_pid;
if ( $viewer_pid == 0 ) {
    CORE::close($child_read);
    $data{'viewer'}{'sessions'}{'live'}{'live-process'} = undef;
    $ENV{'FAKE_FFMPEG_MODE'} = 'hang';
    $code{'viewer.live.start'}->('live');
    print {$child_write} "started\n";
    CORE::close($child_write);
    sleep 60;
    POSIX::_exit(0);
}
CORE::close($child_write);
CORE::readline($child_read);
CORE::close($child_read);
wait_for( sub { -s $pid_file }, 'ffmpeg pid file' );
$child_death_pid = 0 + slurp($pid_file);
CORE::kill( qw| KILL |, $viewer_pid );
CORE::waitpid( $viewer_pid, 0 );

foreach my $round ( 0 .. 199 ) {
    last if process_gone($child_death_pid);
    sleep(0.01);
}
check( 'viewer child death kills its ffmpeg',
    process_gone($child_death_pid) );
delete $data{'viewer'}{'sessions'}{'live'}{'live-process'};

map {
    my ($name) = $_ =~ m|([^/]+)$|;
    compile_module($name) if not defined $code{$name};
} glob File::Spec->catfile( $main::root_path, 'src', 'table-cam.*' );
$data{'table-cam'}{'cfg'}{'data-dir'} = $data_root;
$data{'table-cam'}{'cfg'}{'deadline'} = 21;
$code{'table-cam.init_code'}->();
$code{'table-cam.series.ensure'}->('repair');
my $number_state = {
    'series'   => 'repair',
    'text'     => 'live',
    'reply_id' => 1,
    'number'   => 0
};
my $prepared = $code{'table-cam.snap.prepare'}->($number_state);
put_file( $number_state->{'temp'}, $frame_two );
$code{'table-cam.snap.publish'}->($number_state);
check(
    'live publish reuses phase-one numbering and bytes',
    $prepared->{'mode'} eq 'true'
        && $number_state->{'number'} == 1
        && slurp( $number_state->{'path'} ) eq $frame_two
        && $replies[-1]{'data'} =~ m|number : 000001|
);
my $next_state = { 'series' => 'repair', 'text' => '', 'number' => 0 };
$code{'table-cam.snap.prepare'}->($next_state);
check( 'next live snapshot shares the phase-one high-water number',
    $next_state->{'number'} == 2 );
my $args = $code{'table-cam.live.args'}->('/dev/video0');
my @argv = @{ $args->{'argv'} };
check(
    'camera command has one input and two outputs',
    scalar( grep { $_ eq '-i' } @argv ) == 1
        && scalar( grep { $_ =~ m{^pipe:(?:jpeg|raw)$} } @argv ) == 2
);
check(
    'jpeg output copies while raw output alone scales',
    join( ' ', @argv ) =~ m|-c:v copy -f mjpeg pipe:jpeg|
        && join( ' ', @argv )
        =~ m|-vf scale=\{raw-width\}:\{raw-height\}:.*pipe:raw|
);

compile_module($_) for qw| viewer.live.home viewer.live.note |;
$data{'viewer'}{'child'}{'active'} = FALSE;
$data{'viewer'}{'child'}{'pid'}    = 4242;
$code{'viewer.window.ensure'}      = sub { return TRUE };
$code{'viewer.attach'}             = sub {
    my ( $name, $route, $plugins, $source ) = @ARG;
    my $id = 'command-live';
    $data{'viewer'}{'sessions'}{$id} = {
        'id'            => $id,
        'name'          => $name,
        'route'         => $route,
        'plugins'       => $plugins,
        'live-source'   => $source,
        'live-mode'     => TRUE,
        'window-wanted' => TRUE,
        'items'         => [],
        'current-index' => 0,
    };
    return { 'mode' => 'true', 'data' => $id };
};
$code{'viewer.session.set-items'} = sub {
    my ( $id, $items ) = @ARG;
    $data{'viewer'}{'sessions'}{$id}{'items'}         = $items;
    $data{'viewer'}{'sessions'}{$id}{'current-index'} = 0;
    return { 'mode' => 'true', 'data' => $items };
};
$code{'viewer.parent.send'} = sub {
    my ( $command, $call_args, $reply ) = @ARG;
    return TRUE if $command ne 'live.snap';
    my $path = $call_args->{'param'}->{'path'};
    put_file( $path, $frame_two );
    $code{'table-cam.live.snap-reply'}->(
        {   'cmd'       => 'true',
            'params'    => $reply->{'params'},
            'call_args' => { 'args' => $path },
        }
    );
    return TRUE;
};
$data{'table-cam'}{'cfg'}{'device'} = '/dev/video0';
$call = { 'args' => '', 'reply_id' => 90 };
my $live_direct = $code{'table-cam.cmd.live'}->();
check(
    'live command opens the generic source and reports its session',
    $live_direct->{'mode'} eq 'deferred'
        && $replies[-1]{'mode'} eq 'true'
        && $replies[-1]{'data'} eq 'live viewer : command-live'
        && $data{'viewer'}{'sessions'}{'command-live'}{'live-source'}
        {'source-width'} == 3264
);
$call = { 'args' => 'from live', 'reply_id' => 91 };
my $snap_direct = $code{'table-cam.cmd.snap'}->();
my $command_picture
    = File::Spec->catfile( $data_root, 'repair', '000002.jpg' );
check(
    'snap command uses the live handoff and shared publication path',
    $snap_direct->{'mode'} eq 'deferred'
        && $replies[-1]{'data'} =~ m|number : 000002|
        && $replies[-1]{'data'} =~ m|text : from live|
        && slurp($command_picture) eq $frame_two
);
check(
    'published live snap joins the browsable step items',
    scalar @{ $data{'viewer'}{'sessions'}{'command-live'}{'items'} } == 2
        && $data{'viewer'}{'sessions'}{'command-live'}{'live-mode'}
);

## idle sweep : watching a live picture uses no keys ##
{
    compile_module('viewer.session.expire');
    my @closed;
    no warnings qw| redefine |;
    local $code{'base.interval.next'}  = sub {780};
    local $code{'viewer.window.close'} = sub { push @closed, shift };
    my $old = { 'last-activity' => 1000, 'window-wanted' => TRUE };
    local $data{'viewer'}{'sessions'} = {
        'live'        => { %{$old}, 'live-source' => {} },
        'live-closed' => {
            %{$old},
            'live-source'   => {},
            'window-wanted' => FALSE
        },
        'pinned' => { %{$old}, 'keep-open' => TRUE },
        'plain'  => { %{$old} },
        'fresh'  => { %{$old}, 'last-activity' => 1900 },
    };
    $code{'viewer.session.expire'}->(2000);
    check(
        'idle sweep expires live windows and retains only pinned && fresh',
        "@closed" eq 'live live-closed plain'
            && join( ' ', sort keys $data{'viewer'}{'sessions'}->%* ) eq
            'fresh pinned'
    );
}

printf "\n: %d checks passed, %d failed\n", $checks - $failed, $failed;
exit( $failed ? 1 : 0 );

#,,..,..,,.,,,,..,..,,,,,,,,,,,..,,.,,,,,,,.,,..,,...,...,...,,.,,,.,,,.,,..,,
#UF2AMYTZ6CFNEEUJV3E3GMJAM3ATFJCIYOJCHZ5WK56OFHBCJXFVROZSCHHPA6JHS7HZPV4XUWWV4
#\\\|E3HVGS35XWSCJTRYEAR47VM6WVD7W6CGQO6PXDKI62AMHE7YCWB \ / AMOS7 \ YOURUM ::
#\[7]ZBEF5YO6TAUD3M73QGBLQY4IKZRXS3UUQL7K3HVOF4SFCXDL5KAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
