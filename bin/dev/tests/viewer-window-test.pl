#!/usr/bin/perl
## [:< ##
## standalone viewer window tests [ fake gtk objects, no display ] ##

use v5.32;
use strict;
use warnings;
use English qw| -no_match_vars |;
use open    qw| :encoding(UTF-8) |;
use Cwd     qw| abs_path |;
use FindBin qw| $Bin |;
use constant { TRUE => 5, FALSE => 0 };    ## as bin/Protocol-7 ##

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data );

sub load_module {
    my $name = shift;
    my $path = "$root/src/$name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    my $cref = eval "sub {\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
    return $cref;
}

load_module($ARG) for qw|
    viewer.window.scale-fit
    viewer.window.overlay-geometry
    viewer.window.panel-lines
    viewer.window.ensure
    viewer.window.open
    viewer.window.close
    viewer.window.key-press
    viewer.window.fade-alpha
    viewer.window.fade-tick
    |;
## session.show stops the pan spring [ newer than these stubs ] ##
$code{'viewer.live.spring-start'} //= sub {1};
$code{'viewer.live.stop'}         //= sub {1};

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @_;
    if ($condition) {
        $pass++;
        print "ok     - $label\n";
    } else {
        $fail++;
        print "NOT OK - $label\n";
    }
}

my $wide = $code{'viewer.window.scale-fit'}
    ->( 1000, 500, { 'x' => 0, 'y' => 0, 'width' => 500, 'height' => 500 } );
ok( $wide->{'scale'} == 0.5
        && $wide->{'width'} == 500
        && $wide->{'height'} == 250
        && $wide->{'y'} == 125,
    'scale-fit letterboxes a wide image on both axes'
);
my $tall = $code{'viewer.window.scale-fit'}->( 500, 1000,
    { 'x' => 10, 'y' => 20, 'width' => 300, 'height' => 300 } );
ok( $tall->{'scale'} == 0.3
        && $tall->{'width'} == 150
        && $tall->{'height'} == 300
        && $tall->{'x'} == 85
        && $tall->{'y'} == 20,
    'scale-fit centres a tall image with the area offset'
);
my $empty = $code{'viewer.window.scale-fit'}
    ->( 100, 100, { 'x' => 7, 'y' => 8, 'width' => 0, 'height' => 50 } );
ok( $empty->{'scale'} == 0
        && $empty->{'width'} == 0
        && $empty->{'x'} == 7
        && $empty->{'y'} == 8,
    'scale-fit handles an unusable allocation without division'
);

my $geometry = $code{'viewer.window.overlay-geometry'}->( [
        {   'rect'         => [ 10, 20, 100, 50 ],
            'label'        => 'person',
            'score'        => 0.9,
            'colour-class' => 'person',
        },
        { 'rect' => [ 0, 0, -2, 4 ], 'label' => 'invalid' },
    ],
    $wide
);
ok( @{$geometry} == 1
        && $geometry->[0]{'x'} == 5
        && $geometry->[0]{'y'} == 135
        && $geometry->[0]{'width'} == 50
        && $geometry->[0]{'height'} == 25
        && $geometry->[0]{'text'} eq 'person 0.9'
        && $geometry->[0]{'colour'}[0] == 0.20,
    'overlay geometry scales rects, labels and class colours together'
);
my $unknown_a = $code{'viewer.window.overlay-geometry'}->(
    [ { 'rect' => [ 0, 0, 1, 1 ], 'colour-class' => 'ring-node' } ], $wide
);
my $unknown_b = $code{'viewer.window.overlay-geometry'}->(
    [ { 'rect' => [ 0, 0, 1, 1 ], 'colour-class' => 'ring-node' } ], $wide
);
ok( join( ',', @{ $unknown_a->[0]{'colour'} } ) eq
        join( ',', @{ $unknown_b->[0]{'colour'} } ),
    'unknown colour classes have a stable palette entry'
);

my $panel_session = {
    'name'          => 'detections',
    'current-index' => 0,
    'sort-field'    => 'score',
    'items'         => [
        {   'path'    => '/images/a-very-long-image-name.png',
            'score'   => 3,
            'metrics' => { 'blur' => 42.5 },
            'tags'    => [ 'review', 'ring' ],
            'overlay' => [],
        }
    ],
};
my $panel      = $code{'viewer.window.panel-lines'}->( $panel_session, 80 );
my $panel_text = join "\n", map { $_->{'text'} } @{$panel};
ok( $panel_text        =~ m|blur : 42\.5|
        && $panel_text =~ m|tags\nreview, ring|
        && $panel_text =~ m|item 1 / 1|
        && $panel_text !~ m|overlay|,
    'panel lines expose free fields without internal overlay data'
);
my $wrapped = $code{'viewer.window.panel-lines'}->( $panel_session, 12 );
ok( not( grep { length $_->{'text'} > 15 } @{$wrapped} ),
    'panel lines wrap long paths and values to the available width'
);

{

    package Gtk3;
    our $inits = 0;
    sub init { $inits++; return 5 }

    package Gtk3::Window;
    our ( $created, $destroyed ) = ( 0, 0 );
    sub new       { $created++; return bless { 'signals' => 0 }, shift }
    sub set_title { }
    sub set_app_paintable { }
    sub set_accept_focus  { }
    sub set_focus_on_map  { }
    sub set_border_width  { }
    sub add               { }
    sub add_events        { }
    sub get_screen        { return bless {}, 'Gtk3::Screen' }
    sub signal_connect    { $_[0]->{'signals'}++; return $_[0]->{'signals'} }
    sub show_all          { $_[0]->{'mapped'}               = 1 }
    sub set_decorated     { $_[0]->{'decorated'}            = $_[1] }
    sub destroy           { $destroyed++; $_[0]->{'mapped'} = 0 }

    package Gtk3::DrawingArea;
    sub new            { return bless { 'signals' => 0 }, shift }
    sub signal_connect { $_[0]->{'signals'}++; return $_[0]->{'signals'} }

    ## gesture controllers [ touch drag \ swipe \ zoom \ press ] ##
    package FakeGesture;
    sub new            { return bless { 'signals' => 0 }, shift }
    sub set_button     {1}
    sub set_touch_only {1}
    sub signal_connect { $_[0]->{'signals'}++; return $_[0]->{'signals'} }
    @Gtk3::GestureDrag::ISA       = qw| FakeGesture |;
    @Gtk3::GestureSwipe::ISA      = qw| FakeGesture |;
    @Gtk3::GestureZoom::ISA       = qw| FakeGesture |;
    @Gtk3::GestureMultiPress::ISA = qw| FakeGesture |;

    package Gtk3::Gdk;
    sub KEY_Left          { return 65361 }
    sub KEY_Right         { return 65363 }
    sub keyval_to_unicode { return $_[0] < 128 ? $_[0] : 0 }
}

{

    package Glib::Object::Introspection;
    our $setups = 0;
    sub setup { $setups++ }
}
my @loaded;
my @timers;
$data{'viewer.child.active'}   = TRUE;
$data{'system.root_path'}      = $root;
$code{'base.perlmod.autoload'} = sub { push @loaded, $_[0]; return TRUE };
$code{'base.perlmod.loaded'}   = sub { return TRUE };
$code{'event.add_timer'}       = sub { push @timers, $_[0]; return TRUE };
$code{'base.logs'}             = sub { return TRUE };
## event watchers run from a glib timer pump [ no Glib::Event leak ] ##
$code{'base.gtk.attempt_load.glib_event'}
    = sub { $data{'base.gtk.event_integrated'} = TRUE; return TRUE };
my $ensured           = $code{'viewer.window.ensure'}->();
my $calls_after_first = @loaded;
my $ensured_again     = $code{'viewer.window.ensure'}->();
ok( $ensured
        && $ensured_again
        && join( ',', @loaded ) eq
        'Gtk3,Cairo,Glib,Font::FreeType,Cairo::GObject'
        && $Gtk3::inits == 1
        && @loaded == $calls_after_first
        && $data{'viewer.window.ready'}
        && $Glib::Object::Introspection::setups == 1
        && @timers == 1
        && $timers[0]{'handler'} eq 'viewer.window.gtk-main'
        && $ENV{'GDK_BACKEND'} eq 'x11',
    'ensure loads graphical dependencies and initializes gtk only once'
);

$code{'window.gtk.is_mapped'}
    = sub { return $_[0]->{'mapped'} ? TRUE : FALSE };
$code{'window.gtk.get_screen_size'}
    = sub { return { 'width' => 1000, 'height' => 800 } };
$code{'window.gtk.get_pointer_monitor_geometry'}
    = sub { return { 'x' => 0, 'y' => 0, 'width' => 1000, 'height' => 800 } };
my ( $paused, $resumed, @placed ) = ( 0, 0 );
$code{'base.zenki.pause_ondemand_timeout'}  = sub { $paused++ };
$code{'base.zenki.resume_ondemand_timeout'} = sub { $resumed++ };
$code{'viewer.window.place'}
    = sub { push @placed, $_[0]; return { 'mode' => 'true' } };
$code{'window.gtk.profile.apply'} = sub {
    $_[0]->{'geometry'} = $_[1];
    return TRUE;
};
$code{'base.gtk.style'} = sub { $_[0]->{'style'} = $_[1]; return TRUE };

$data{'viewer.sessions'}{ABCDEFG} = {
    'name'          => 'fake',
    'route'         => 'client.action',
    'current-index' => 0,
    'items'         => [
        { 'path' => 'a', 'name' => 'z', 'score' => 2 },
        { 'path' => 'b', 'name' => 'a', 'score' => 1 },
    ],
    'action-words' => { '1' => [ 'tag-set', 'selected' ] },
};
## a second open redraws and decodes the replayed state ##
my $decode_armed = 0;
$code{'viewer.window.decode-arm'} = sub { $decode_armed++; return TRUE };
my $opened            = $code{'viewer.window.open'}->('ABCDEFG');
my $state             = $data{'viewer.sessions'}{ABCDEFG}{'window'};
my $shown_immediately = $state->{'gtk-window'}{'mapped'};
my $again             = $code{'viewer.window.open'}->('ABCDEFG');
ok(        $opened->{'mode'} eq 'true'
        && $again->{'mode'} eq 'true'
        && $Gtk3::Window::created == 1
        && $state->{'gtk-window'}{'signals'} == 9    ## window signals ##
        && $state->{'canvas'}{'signals'} == 1
        && $state->{'gtk-window'}{'geometry'}{'width'} == 450
        && defined $state->{'gtk-window'}{'decorated'}
        && !$state->{'gtk-window'}{'decorated'}
        && $shown_immediately
        && @placed == 0
        && $paused == 0,
    'child open draws without parent placement or on-demand holds'
);
my $closed = $code{'viewer.window.close'}->('ABCDEFG');
ok( $closed->{'mode'} eq 'true'
        && $Gtk3::Window::destroyed == 1
        && !exists $data{'viewer.sessions'}{ABCDEFG}{'window'}
        && $resumed == 0,
    'child close destroys only its local gtk window'
);

{

    package FakeEvent;
    sub keyval { return $_[0]->{'keyval'} }
    sub state  { my $mask = 0; return \$mask }    ## no modifier ##
}
$data{'viewer.sessions'}{ABCDEFG}{'window'}{'canvas'} = bless {},
    'FakeCanvas';
my @commands;
$code{'protocol-7.command.send.local'} = sub {
    push @commands, $_[0];
    return 1;
};
$code{'viewer.window.key-press'}
    ->( 'ABCDEFG', undef, bless( { 'keyval' => 65363 }, 'FakeEvent' ) );
ok( $data{'viewer.sessions'}{ABCDEFG}{'current-index'} == 0
        && $commands[0]{'command'} eq 'parent.key'
        && $commands[0]{'call_args'}{'args'} eq 'ABCDEFG right',
    'right arrow is forwarded without changing child-owned state'
);
$code{'viewer.window.key-press'}
    ->( 'ABCDEFG', undef, bless( { 'keyval' => ord('s') }, 'FakeEvent' ) );
$code{'viewer.window.key-press'}
    ->( 'ABCDEFG', undef, bless( { 'keyval' => ord('s') }, 'FakeEvent' ) );
ok( !defined $data{'viewer.sessions'}{ABCDEFG}{'sort-field'}
        && $commands[1]{'call_args'}{'args'} eq 'ABCDEFG sort'
        && $commands[2]{'call_args'}{'args'} eq 'ABCDEFG sort',
    'sort keys reach the parent without local sorting'
);
$code{'viewer.window.key-press'}
    ->( 'ABCDEFG', undef, bless( { 'keyval' => ord('1') }, 'FakeEvent' ) );
ok( @commands == 4 && $commands[3]{'call_args'}{'args'} eq 'ABCDEFG 1',
    'digit keys are semantic parent commands' );
$code{'viewer.window.key-press'}
    ->( 'ABCDEFG', undef, bless( { 'keyval' => ord('b') }, 'FakeEvent' ) );
$code{'viewer.window.key-press'}
    ->( 'ABCDEFG', undef, bless( { 'keyval' => ord('B') }, 'FakeEvent' ) );
ok( $commands[4]{'call_args'}{'args'} eq 'ABCDEFG invoke'
        && $commands[5]{'call_args'}{'args'} eq 'ABCDEFG background',
    'b keeps invoke and shift+B forwards the background toggle'
);

{

    package FakeFadeCanvas;
    sub queue_draw { $_[0]->{'draws'}++ }

    package FakeFadeTimer;
    sub is_active { return $_[0]->{'active'} }
    sub cancel    { $_[0]->{'active'} = 0 }

    package FakeFadeEvent;
    sub w    { return $_[0] }
    sub data { return $_[0]->{'data'} }
}
my @fade_timers;
my $fade_now = 100;
$code{'base.time'} = sub { return $fade_now };
## fade-alpha moved to the steady clock ##
$code{'base.time.steady'}   = sub { return $fade_now };
$code{'base.interval.next'} = sub { return 0.021 };
$code{'event.add_timer'}    = sub {
    my $timer = bless { %{ $_[0] }, 'active' => 1 }, 'FakeFadeTimer';
    push @fade_timers, $timer;
    return $timer;
};
$data{'viewer.sessions'}{FADE001} = {
    'current-index' => 0,
    'items'         => [ { 'path' => '/images/fade.png' } ],
    'window'        => { 'canvas' => bless {}, 'FakeFadeCanvas' },
};
## curve timing without the map hold ##
$data{'viewer.cfg.fade_map_delay'} = 0;
my $fade_alpha = $code{'viewer.window.fade-alpha'}
    ->( 'FADE001', '0:/images/fade.png', FALSE, FALSE );
ok( $fade_alpha == 1 && @fade_timers == 0,
    'an unavailable first frame stays fully transparent to fade tracking' );
$fade_alpha = $code{'viewer.window.fade-alpha'}
    ->( 'FADE001', '0:/images/fade.png', TRUE, FALSE );
$fade_now = 100.21;
my $fade_half = $code{'viewer.window.fade-alpha'}
    ->( 'FADE001', '0:/images/fade.png', TRUE, FALSE );
ok( $fade_alpha == 0
        && abs( $fade_half - 0.875 ) < 0.000001
        && @fade_timers == 1
        && !$fade_timers[0]{'repeat'},
    'fade follows the cubic ease-out curve from an invisible first frame'
);
$code{'viewer.window.fade-tick'}->(
    bless { 'data' => { 'id' => 'FADE001', 'key' => '0:/images/fade.png' } },
    'FakeFadeEvent'
);
$fade_now = 100.42;
$code{'viewer.window.fade-tick'}->(
    bless { 'data' => { 'id' => 'FADE001', 'key' => '0:/images/fade.png' } },
    'FakeFadeEvent'
);
my $fade_state = $data{'viewer.sessions'}{FADE001}{'window'};
ok( @fade_timers == 2
        && $fade_state->{'canvas'}{'draws'} == 2
        && $fade_state->{'fade-done'}
        && !exists $fade_state->{'fade-start'}
        && !exists $fade_state->{'fade-timer'},
    'one-shot fade redraw chain stops at full alpha'
);
my $cached_alpha = $code{'viewer.window.fade-alpha'}
    ->( 'FADE001', '1:/images/cached.png', TRUE, TRUE );
ok( $cached_alpha == 1 && @fade_timers == 2,
    'an image decoded before navigation appears without a fade timer' );

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,.,,,,.,..,,,..,,.,,.,.,.,,,,..,,,.,..,,...,..,,...,...,.,,,,.,,,,,,,..,,,,,
#S35EYVSTNGVXK7WJQ5ZCQV6S55MCAXTTHPBKN3GKXPS6I7LLJSCSP6QEMSVSQ6N2YYB7ERJU3QASG
#\\\|BUEPFXA4M6JWVXCMEY7WWD3HV7AV6UAOPWG5VI5BALPKAXIWHPR \ / AMOS7 \ YOURUM ::
#\[7]CKZKS5U66YWFMQUYZ7KH2P4BVXRK4Q5WMOE3ZKROCGN7XOW4XWCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
