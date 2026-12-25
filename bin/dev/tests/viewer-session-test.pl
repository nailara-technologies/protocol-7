#!/usr/bin/perl
## [:< ##
## standalone viewer session core tests [ no zenka, timers or graphics ] ##

use v5.32;
use strict;
use warnings;
use English qw| -no_match_vars |;
use open    qw| :encoding(UTF-8) |;
use Cwd     qw| abs_path |;
use FindBin qw| $Bin |;
use constant { TRUE => 5, FALSE => 0 };    ## as bin/Protocol-7 ##

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
unshift @INC, "$root/data/lib-path/pm";
require AMOS7::CHKSUM;

my ( %code, %data );
my $ntime = 2455747200000;
$code{'base.ntime'} = sub { return ++$ntime };
my @interval_calls;
$code{'base.interval.next'} = sub {
    my $args = shift;
    push @interval_calls, $args;
    return 13;
};

sub load_module {
    my ( $name, $source_name ) = @_;
    $source_name //= $name;
    my $path = "$root/src/$source_name";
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

load_module( 'chk-sum.amos', 'base.chk-sum.amos' );
load_module($ARG) for qw|
    viewer.init_code
    viewer.attach
    viewer.detach
    viewer.session.set-items
    viewer.session.show
    viewer.session.sort
    viewer.session.overlay
    viewer.session.action
    viewer.session.expire
    viewer.window.ensure
    |;
## session.show stops the pan spring [ newer than these stubs ] ##
$code{'viewer.live.spring-start'} //= sub {1};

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

sub paths {
    my $reply = shift;
    return join ',', map { $_->{'path'} } @{ $reply->{'data'} };
}

{

    package Viewer::Test::Canvas;
    sub new        { return bless { 'draws' => 0 }, shift }
    sub queue_draw { $_[0]->{'draws'}++ }
}

## init_code returns TRUE [ the viewer child commit : parent-only init ] ##
my $init = $code{'viewer.init_code'}->();
ok( $init && ref $data{'viewer.sessions'} eq 'HASH',
    'init creates only the session defaults'
);
my ( @autoloaded, @child_starts );
$code{'base.perlmod.autoload'} = sub { push @autoloaded,   $_[0] };
$code{'viewer.child.start'}    = sub { push @child_starts, 1; return TRUE };
$code{'base.logs'}             = sub { return TRUE };
my $window = $code{'viewer.window.ensure'}->();
ok( $window
        && @child_starts == 1
        && @autoloaded == 0
        && !exists $data{'viewer.window.ready'}
        && !exists $INC{'Gtk3.pm'},
    'parent window ensure starts the child without loading gtk'
);

my ( @opened, @closed, @pushes, @parent_messages );
$code{'viewer.parent.push-session'} = sub {
    push @pushes, $_[0];
    return TRUE;
};
$code{'viewer.parent.send'} = sub {
    push @parent_messages, [ $_[0], $_[1] ];
    return TRUE;
};
$code{'viewer.window.open'} = sub {
    my $id = shift;
    push @opened, $id;
    return { 'mode' => 'true', 'data' => $id };
};
$code{'viewer.window.close'} = sub {
    my $id = shift;
    push @closed, $id;
    delete $data{'viewer.sessions'}{$id}{'window'};
    return { 'mode' => 'true', 'data' => $id };
};

my $attach = $code{'viewer.attach'}
    ->( 'opencv detections', 'opencv.viewer.action', ['metrics'] );
my $id = $attach->{'data'};
ok( $attach->{'mode'} eq 'true' && $id =~ m|^[A-Z2-7]{7}$|,
    'attach returns a canonical session id' );
my $session  = $data{'viewer.sessions'}{$id};
my $identity = join ':', 'opencv detections', $session->{'created'};
ok( $id eq $code{'chk-sum.amos'}->( \$identity )
        && $session->{'route'} eq 'opencv.viewer.action'
        && join( ',', @{ $session->{'plugins'} } ) eq 'metrics',
    'attach hashes name and ntime and stores route and plugins'
);
my $working_open = $code{'viewer.window.open'};
$code{'viewer.window.open'}
    = sub { return { 'mode' => 'false', 'data' => 'no display' } };
my $failed_attach = $code{'viewer.attach'}->( 'no display', 'client.action' );
$code{'viewer.window.open'} = $working_open;
ok( $failed_attach->{'mode'} eq 'false'
        && $failed_attach->{'data'} =~ m|no display|
        && keys %{ $data{'viewer.sessions'} } == 1,
    'attach rolls back the new session when window startup fails'
);

my $items = [
    {   'path'    => '/images/first.png',
        'score'   => 10,
        'name'    => 'zulu',
        'metrics' => { 'blur' => 42.5 },
        'tags'    => ['review'],
        'overlay' => [
            {   'rect'         => [ 1, 2, 30, 40 ],
                'label'        => 'face',
                'score'        => 0.9,
                'colour-class' => 'person',
            }
        ],
    },
    {   'path'    => '/images/second.png',
        'score'   => 2,
        'name'    => 'alpha',
        'overlay' => [],
    },
    {   'path'    => '/images/third.png',
        'score'   => 10,
        'name'    => 'yankee',
        'overlay' => [],
    },
];
my $set_items = $code{'viewer.session.set-items'}->( $id, $items );
ok( $set_items->{'mode'} eq 'true'
        && @{ $set_items->{'data'} } == 3
        && $set_items->{'data'}[0]{'metrics'}{'blur'} == 42.5
        && $set_items->{'data'}[0]{'overlay'}[0]{'rect'}[2] == 30
        && @opened == 1
        && $opened[0] eq $id
        && join( ',', @pushes ) eq $id
        && !exists $session->{'window'},
    'set-items stores item fields and pushes parent state to the child'
);
ok( $code{'viewer.session.set-items'}->( $id, [ {} ] )->{'mode'} eq 'false'
        && @{ $session->{'items'} } == 3,
    'invalid replacement leaves the current items intact'
);

my $show_last = $code{'viewer.session.show'}->( $id, 99 );
ok( $show_last->{'mode'} eq 'true'
        && $show_last->{'data'}{'index'} == 2
        && $show_last->{'data'}{'item'}{'path'} eq '/images/third.png'
        && $parent_messages[-1][0] eq 'session.update'
        && $parent_messages[-1][1]{'param'}{'mode'} eq 'show'
        && $parent_messages[-1][1]{'param'}{'index'} == 2,
    'show clamps a high index and sends the selection to the child'
);
my $show_first = $code{'viewer.session.show'}->( $id, -4 );
ok( $show_first->{'data'}{'index'} == 0,
    'show clamps a negative index to the first item' );

my $numeric = $code{'viewer.session.sort'}->( $id, 'score' );
ok( $numeric->{'mode'} eq 'true'
        && paths($numeric) eq
        '/images/second.png,/images/first.png,/images/third.png',
    'sort is numeric and stable for equal values'
);
my $lexical = $code{'viewer.session.sort'}->( $id, 'name' );
ok( paths($lexical) eq
        '/images/second.png,/images/third.png,/images/first.png'
        && $session->{'sort-field'} eq 'name',
    'sort compares non-numeric fields lexically'
);

my $overlay = $code{'viewer.session.overlay'}->(
    $id, 0,
    [
        {   'rect'         => [ 5, 6, 7, 8 ],
            'label'        => 'updated',
            'score'        => 0.75,
            'colour-class' => 'selected',
        }
    ]
);
ok( $overlay->{'mode'} eq 'true'
        && $overlay->{'data'}{'overlay'}[0]{'label'} eq 'updated'
        && $overlay->{'data'}{'name'} eq 'alpha',
    'overlay replaces only the selected item overlay'
);

my $action = $code{'viewer.session.action'}
    ->( $id, 0, 'tag-set', 'safe-for-all-audiences' );
ok( $action->{'mode'} eq 'true'
        && $action->{'data'} eq
        "opencv.viewer.action $id 0 tag-set safe-for-all-audiences",
    'action returns the complete routed command without sending it'
);

my $sessions_ref = $data{'viewer.sessions'};
load_module('viewer.init_code')->();
ok( $data{'viewer.sessions'} == $sessions_ref
        && $data{'viewer.sessions'}{$id} == $session
        && @{ $session->{'items'} } == 3,
    'simulated module reload preserves live sessions and items'
);

my $second
    = $code{'viewer.attach'}->( 'active client', 'other.action' )->{'data'};
my $second_activity = $data{'viewer.sessions'}{$second}{'last-activity'};
my $expired = $code{'viewer.session.expire'}->( $second_activity + 12 );
ok( $expired->{'mode'} eq 'true'
        && join( ',', @{ $expired->{'data'} } ) eq $id
        && exists $data{'viewer.sessions'}{$second},
    'expire removes only sessions idle for the helper delay'
);
## one delay per session [ per-kind idle policies ] ##
ok( @interval_calls >= 1 && !grep( { $_->{'type'} ne 'viewer-session-idle'
                or ref $_->{'state'} ne 'HASH' } @interval_calls ),
    'expire obtains its delay from base.interval.next'
);
my $expired_second
    = $code{'viewer.session.expire'}->( $second_activity + 13 );
ok( join( ',', @{ $expired_second->{'data'} } ) eq $second
        && scalar( keys %{ $data{'viewer.sessions'} } ) == 0,
    'expire removes a session at the idle threshold'
);

my $detached
    = $code{'viewer.attach'}->( 'detach me', 'client.action' )->{'data'};
my $detach = $code{'viewer.detach'}->($detached);
ok( $detach->{'mode'} eq 'true'
        && !exists $data{'viewer.sessions'}{$detached}
        && $code{'viewer.session.show'}->( $detached, 0 )->{'mode'} eq
        'false',
    'detach removes the session and rejects later operations'
);

my ( @plugin_loads, @plugin_attaches, @plugin_renders );
$code{'base.load_plugins'} = sub {
    my $module = shift;
    push @plugin_loads, $module;
    return 1 if $module eq 'plugin.viewer.unknown';
    $data{'plugins.status'}{$module} //= {};
    $code{"$module.attach"} = sub {
        push @plugin_attaches, [ $module, $_[0] ];
        return { 'mode' => 'true', 'data' => 'ready' };
    };
    return 0;
};
$code{'plugin.viewer.good.render'} = sub {
    push @plugin_renders, 'good';
    return TRUE;
};
$code{'plugin.viewer.unknown.render'} = sub {
    push @plugin_renders, 'unknown';
    return TRUE;
};
my $plugin_attach = $code{'viewer.attach'}
    ->( 'plugin session', 'client.action', [ 'good', 'unknown' ] );
my $plugin_id = $plugin_attach->{'data'};
ok( $plugin_attach->{'mode'} eq 'true'
        && exists $data{'viewer.sessions'}{$plugin_id}
        && $data{'viewer.sessions'}{$plugin_id}{'plugin-status'}{'unknown'}
        =~ m|plugin load failed|,
    'unknown plugin is disabled without failing the session attach'
);
$code{'viewer.attach'}
    ->( 'second plugin session', 'client.action', ['good'] );
ok( join( ',', @plugin_loads ) eq 'plugin.viewer.good,plugin.viewer.unknown'
        && @plugin_attaches == 2
        && $plugin_attaches[0][1] eq $plugin_id,
    'requested plugin family loads once and attaches to each session'
);

{

    package Viewer::Test::RenderCanvas;
    sub new                  { return bless {}, shift }
    sub get_allocated_width  { return 640 }
    sub get_allocated_height { return 480 }

    package Viewer::Test::RenderContext;
    sub new            { return bless {}, shift }
    sub set_source_rgb { }
    sub paint          { }
    sub rectangle      { }
    sub fill           { }
    sub set_font_size  { }
    sub move_to        { }
    sub show_text      { }
}
load_module('viewer.window.render');
$code{'viewer.window.image-area'}
    = sub { return { 'x' => 0, 'y' => 0, 'width' => 640, 'height' => 480 } };
$code{'viewer.window.panel-lines'} = sub { return [] };
my $render_canvas = Viewer::Test::RenderCanvas->new;
$data{'viewer.sessions'}{$plugin_id}{'panel-hidden'} = TRUE;
$data{'viewer.sessions'}{$plugin_id}{'window'}{'canvas'}
    = $render_canvas;
my $render_context = Viewer::Test::RenderContext->new;
$code{'viewer.window.render'}
    ->( $plugin_id, $render_canvas, $render_context );
ok( join( ',', @plugin_renders ) eq 'good',
    'window render calls enabled plugins and skips disabled plugins' );
$code{'plugin.viewer.good.render'} = sub {
    push @plugin_renders, 'good';
    die "good render failed\n";
};
$code{'viewer.window.render'}
    ->( $plugin_id, $render_canvas, $render_context );
$code{'viewer.window.render'}
    ->( $plugin_id, $render_canvas, $render_context );
ok( join( ',', @plugin_renders ) eq 'good,good'
        && $data{'viewer.sessions'}{$plugin_id}{'plugin-status'}{'good'}
        =~ m|good render failed|,
    'render errors disable only the failing session plugin'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,,.,...,,.,,..,,...,,,.,.,.,,,.,..,,...,,..,..,,...,...,.,.,.,,,..,,,..,...,
#2MFH2JB5U6CSR4AUDGH7ZTSXR7A2LYX3XPIVRLBK4YFOC4EGHZSSZ4TD6CVG2TWD47UPNKASHQEAQ
#\\\|IH6F6P245D6MAPMVAROGY3X33BBNEBWZYWVLN7OJREX5KAWDZUS \ / AMOS7 \ YOURUM ::
#\[7]TJZIRQMNGTARN4C2GJXUMZE6ALYBTGMB57LUYJTRE2XPNENSL2CQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
