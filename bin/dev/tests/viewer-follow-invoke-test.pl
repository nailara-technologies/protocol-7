#!/usr/bin/perl
## [:< ##
## standalone p7-view follow-invoke tests : invoke-web follower registry, ##
## render push, viewer follow session append [ fake stream and gtk ]      ##

use v5.32;
use strict;
use warnings;
use English    qw| -no_match_vars |;
use open       qw| :encoding(UTF-8) |;
use Cwd        qw| abs_path |;
use FindBin    qw| $Bin |;
use File::Temp qw| tempdir |;
use YAML::XS   qw| Load Dump |;
## as bin/Protocol-7 ##
use constant { TRUE => 5, FALSE => 0, UNKNOWN => 2 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
unshift @INC, "$root/data/lib-path/pm";
require AMOS7::CHKSUM;

my ( %code, %data );
my $ntime = 2455747200000;
my @logs;
## display grant helpers [ brief 72b ] : in-process calls carry no caller ##
$code{'base.display.caller'} = sub { return undef };
$code{'X-11.display.grant'}  = sub { return { 'mode' => 'true' } };
$code{'base.ntime'}          = sub { return ++$ntime };
$code{'base.logs'}
    = sub { push @logs, sprintf( $_[1], @_[ 2 .. $#_ ] ); TRUE };
$code{'format.yaml.load_str'} = sub {
    my $value = eval { Load( $_[0] ) };
    return wantarray ? ( undef, $EVAL_ERROR ) : undef if length $EVAL_ERROR;
    return wantarray ? ( $value, undef ) : $value;
};
$code{'format.yaml.dump_str'} = sub { return Dump( $_[0] ) };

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
    $src = "my \$call = shift;\n" . $src if $name =~ m|\.cmd\.|;
    my $cref = eval "sub {\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
    return $cref;
}

load_module( 'chk-sum.amos', 'base.chk-sum.amos' );
load_module($ARG) for qw|
    invoke-web.cmd.follow-renders
    invoke-web.cmd.unfollow-renders
    invoke-web.follow.push
    viewer.attach
    viewer.detach
    viewer.cmd.params
    viewer.cmd.follow
    viewer.display.option
    viewer.handler.follow_reply
    viewer.follow.add
    viewer.follow.stop
    viewer.session.expire
    viewer.window.close
    |;

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @_;
    if   ($condition) { $pass++; print "ok     - $label\n" }
    else              { $fail++; print "NOT OK - $label\n" }
}

## -- invoke-web side ---------------------------------------------------- ##

my ( %alive, @pushed, @closed_streams, @replies );
$code{'base.stream.open'} = sub {
    my $arg = shift;
    my $h   = { 'sid' => $arg->{'sid'}, 'cmd_id' => $arg->{'cmd_id'} };
    $alive{"$h->{'sid'}:$h->{'cmd_id'}"} = TRUE;
    return $h;
};
$code{'base.stream.push'} = sub {
    my ( $h, $ref ) = @_;
    return 0 if not $alive{"$h->{'sid'}:$h->{'cmd_id'}"};
    push @pushed, [ "$h->{'sid'}:$h->{'cmd_id'}", $$ref ];
    return length $$ref;
};
$code{'base.stream.close'} = sub {
    my $h = shift;
    push @closed_streams, "$h->{'sid'}:$h->{'cmd_id'}";
    delete $alive{"$h->{'sid'}:$h->{'cmd_id'}"};
    return 1;
};
$code{'base.callback.cmd_reply'} = sub { push @replies, [@_]; TRUE };
$code{'protocol-7.route-send'}   = sub { return TRUE };

my $follow = sub {
    my ( $token, $sid, $cmd ) = @_;
    return $code{'invoke-web.cmd.follow-renders'}->(
        {   'args'       => $token,
            'session_id' => $sid,
            'command_id' => $cmd,
            'reply_id'   => "$sid:$cmd",
        }
    );
};

ok( $follow->( 'bad token!', 1, 1 )->{'mode'} eq 'false',
    'follow-renders refuses a token with spaces'
);
ok( $follow->( 'AAAAAAA', 4, 10 )->{'mode'} eq 'deferred',
    'follow-renders opens a deferred stream' );
ok( exists $data{'invoke-web.followers'}{'AAAAAAA'}, 'follower registered' );
$follow->( 'AAAAAAA', 4, 11 );
ok( ( grep { $_ eq '4:10' } @closed_streams )
        && $data{'invoke-web.followers'}{'AAAAAAA'}{'handle'}{'cmd_id'} == 11,
    'a repeated follow replaces the older stream'
);
$follow->( 'BBBBBBB', 5, 20 );

## a reload reruns init_code : the //= keeps the registry ##
{
    my $before = $data{'invoke-web.followers'};
    $data{'invoke-web.followers'} //= {};
    ok( $before == $data{'invoke-web.followers'}
            && keys %{ $data{'invoke-web.followers'} } == 2,
        'registry survives the init_code //= of a reload'
    );
    my $init
        = do { local ( @ARGV, $RS ) = "$root/src/invoke-web.init_code"; <> };
    ok( $init =~ m|<invoke-web\.followers>\s+//= \{\};|,
        'init_code keeps followers with //=' );
}

$data{'invoke-web.root'} = '/srv/invoke';
my $push = $code{'invoke-web.follow.push'};
ok( $push->(
        { 'result' => 'failed', 'images' => [ { 'name' => 'a.png' } ] }
    ) == 0,
    'no push for a failed render'
);
ok( $push->( { 'result' => 'done' } ) == 0 && !@pushed,
    'no push and no death when the check found no images'
);
ok( $push->(
        {   'result' => 'done',
            'item'   => 42,
            'images' => [
                { 'name' => 'x.png' },
                { 'name' => '../evil' },
                { 'name' => 'y.png' }
            ],
        }
    ) == 2,
    'done render pushed to both followers'
);
ok( $pushed[0][1] eq "42\t/srv/invoke/outputs/images/x.png\n"
        . "42\t/srv/invoke/outputs/images/y.png\n",
    'payload : item tab absolute path per image, no slash names'
);
delete $alive{'5:20'};
@pushed = ();
$push->(
    {   'result' => 'done',
        'item'   => 43,
        'images' => [ { 'name' => 'z.png' } ]
    }
);
ok( !exists $data{'invoke-web.followers'}{'BBBBBBB'}
        && exists $data{'invoke-web.followers'}{'AAAAAAA'},
    'a gone stream drops only its follower'
);
my $unf = $code{'invoke-web.cmd.unfollow-renders'};
ok( $unf->( { 'args' => 'AAAAAAA' } )->{'mode'} eq 'true'
        && !keys %{ $data{'invoke-web.followers'} },
    'unfollow-renders removes the follower'
);
ok( $unf->( { 'args' => 'AAAAAAA' } )->{'mode'} eq 'false',
    'unfollow of an unknown token answers false'
);

## the report calls push only after the done log ##
{
    my $report = do {
        local ( @ARGV, $RS ) = "$root/src/invoke-" . "web.render.report";
        <>;
    };
    my $done = index( $report, "'render done" );
    my $call = index( $report, '<[invoke-web.follow.push]>' );
    ok( $done > 0 && $call > $done,
        'render.report pushes in the done branch' );
}

## -- output path to the follower : any queue item [ planner \ batch \ ui ] ##
## -- reaches render.report from invoke.ai's output, the image layer dead   ##
{
    load_module($ARG) for qw|
        invoke-web.parse_output_line
        invoke-web.render.report
        invoke-web.render.check_images
        invoke-web.handler.render_check
        |;

    ## the real pattern list of init_code ##
    my $init
        = do { local ( @ARGV, $RS ) = "$root/src/invoke-web.init_code"; <> };
    my ($list) = $init =~ m|<invoke-web\.output_patterns> = (\[.*?\n\]);|s;
    $data{'invoke-web.output_patterns'} = eval $list;
    $data{'invoke-web.output_tail_max'} = 200;
    ok( ref $data{'invoke-web.output_patterns'} eq 'ARRAY',
        'init_code output patterns load' );

    my $iroot = tempdir( CLEANUP => 1 );
    mkdir "$iroot/outputs";
    mkdir "$iroot/outputs/images";
    open( my $fh, '>', "$iroot/outputs/images/p1.png" ) or die;
    print {$fh} 'png';
    close $fh;
    $data{'invoke-web.root'} = $iroot;

    my @timers;
    $code{'invoke-web.activity.touch'}     = sub {TRUE};
    $code{'invoke-web.stats.render_start'} = sub {TRUE};
    $code{'invoke-web.index.session'}      = sub {TRUE};
    $code{'invoke-web.wait.finished'}      = sub {FALSE};
    $code{'invoke-web.batch.chain_result'} = sub {FALSE};
    $code{'base.time'}                     = sub { return time };
    $code{'base.cfg_bool'}                 = sub { return $_[0] ? 1 : 0 };
    $code{'event.once'}                    = sub {TRUE};
    $code{'event.add_timer'}    = sub { push @timers, $_[0]; return TRUE };
    $code{'image.analyze.file'} = sub {
        die "Imager object version 1.040 does not match bootstrap 1.041\n";
    };
    {

        package FakeDbh;
        sub selectcol_arrayref { return ['p1.png'] }
        sub selectrow_array    { return 'completed' }

        package FakeWatcher;
        sub data { return $_[0]->{'data'} }

        package FakeEvent;
        sub w { return $_[0]->{'w'} }
    }
    $code{'invoke-web.queue.db'} = sub { return bless {}, 'FakeDbh' };

    @pushed = ();
    $follow->( 'CCCCCCC', 6, 30 );
    my $parse = $code{'invoke-web.parse_output_line'};
    $parse->($ARG)
        for (
          '[2026-12-25 15:26:17,166]::[InvokeAI]::INFO --> '
        . 'Executing queue item 17712, session abc123 on cuda:0',
        '[2026-12-25 15:28:02,782]::[InvokeAI]::INFO --> Graph stats: abc123',
        '                          Node   Calls   Seconds VRAM Change',
        '             qwen_image_2_1_denoise       1   80.496s     -0.798G',
        '                 qwen_image_2_1_l2i       1    2.758s     +0.629G',
        'TOTAL GRAPH EXECUTION TIME: 109.106s',
        'RAM used by InvokeAI process: 6.69G (+0.053G)',
        'VRAM in use: 4.808G',
        '   Cache high water mark: 5.98/8.00G',
        );
    my ($check)
        = grep { $_->{'handler'} eq 'invoke-web.handler.render_check' }
        @timers;
    ok( defined $check, 'graph stats of item 17712 arm the render check' );

    @logs = ();
    my $event
        = bless {
        'w' => bless( { 'data' => $check->{'data'} }, 'FakeWatcher' ) },
        'FakeEvent';
    eval { $code{'invoke-web.handler.render_check'}->($event) };
    ok( !length $EVAL_ERROR, 'a dying image layer does not kill the check' );
    ok( ( grep {m|^render done \[ item 17712 :|} @logs ),
        'render done logged with the image layer dead'
    );
    ok( ( grep {m|images unchecked|} @logs ),
        'the unchecked images are logged'
    );
    ok( @pushed == 1
            && $pushed[0][1] eq "17712\t$iroot/outputs/images/p1.png\n",
        'the follower gets the rendered image'
    );

    ## the whole check dying still reports ##
    @logs                        = ();
    @pushed                      = ();
    $code{'invoke-web.queue.db'} = sub { die "db locked\n" };
    my $render = { %{ $check->{'data'}{'render'} } };
    delete $render->{$ARG} for qw| stats_armed images |;
    $code{'invoke-web.handler.render_check'}->(
        bless {
            'w' =>
                bless( { 'data' => { 'render' => $render } }, 'FakeWatcher' )
        },
        'FakeEvent'
    );
    ok( ( grep {m|render check \[ item 17712 \] failed : db locked|} @logs )
            && ( grep {m|^render done \[ item 17712|} @logs ),
        'a dying check is logged and the render still reported'
    );
    $code{'invoke-web.cmd.unfollow-renders'}->( { 'args' => 'CCCCCCC' } );
}

## -- viewer side --------------------------------------------------------- ##

my $dir = tempdir( CLEANUP => 1 );
my @images;
for my $n ( 1 .. 5 ) {
    my $path = "$dir/r$n.png";
    open( my $fh, '>', $path ) or die;
    print {$fh} 'x';
    close $fh;
    push @images, $path;
}
$code{'viewer.open.image-info'} = sub {
    my $path = shift;
    return undef if not -f $path;
    return { 'path' => $path, 'image-checksum' => $path, 'overlay' => [] };
};
my ( @opens, @session_pushes, @routes, %consumers, @cancelled, @paused );
$code{'viewer.window.open'} = sub {
    my $id = shift;
    push @opens, $id;
    $data{'viewer.sessions'}{$id}{'window-wanted'} = TRUE;
    return { 'mode' => 'true', 'data' => $id };
};
my @resumed;
$data{'viewer.child.active'} = FALSE;        ## parent side, the real close ##
$code{'viewer.parent.send'}  = sub {TRUE};
$code{'base.zenki.resume_ondemand_timeout'} = sub { push @resumed, $_[0] };
$code{'viewer.parent.push-session'} = sub { push @session_pushes, $_[0]; 1 };
$code{'protocol-7.route-send'}      = sub { push @routes, $_[0]; TRUE };
$code{'strm.local.register'} = sub { $consumers{ $_[0] } = $_[1]; TRUE };
$code{'strm.local.terminate'}
    = sub { push @cancelled, $_[0]; delete $consumers{ $_[0] } };
$code{'base.zenki.pause_ondemand_timeout'} = sub { push @paused, $_[0] };
$code{'base.reply.mode_text'}              = sub {
    my $c = shift;
    return ( lc( $c->{'cmd'} // '' ), $c->{'call_args'}->{'args'} // '' );
};

my $reply = $code{'viewer.cmd.follow'}->( { 'args' => '' } );
ok( $reply->{'mode'} eq 'true'
        && $reply->{'data'} =~ m|^viewer : ([A-Z2-7]{7})$|,
    'viewer.follow answers viewer : <id> for p7-view'
);
my ($id) = $reply->{'data'} =~ m|: (\S+)$|;
my $session = $data{'viewer.sessions'}{$id};
ok( !@opens, 'the follow session starts closed' );
ok( $routes[0]{'command'} eq 'invoke-web.follow-renders'
        && $routes[0]{'call_args'}{'args'} eq $id,
    'follow-renders sent with the session id as token'
);
ok( $code{'viewer.cmd.follow'}->( { 'args' => '' } )->{'data'} eq "viewer : "
        . "$id" && @routes == 2 && $routes[1]{'call_args'}{'args'} eq $id,
    'a second follow subscribes the same session again'
);
ok( @paused, 'the on-demand idle stop is paused while waiting closed' );

## expire sweep before the first image keeps the waiting session ##
$code{'base.interval.next'} = sub { return 1 };
$data{'viewer.cfg.idle'}    = {};
$code{'viewer.session.expire'}->( $ntime + 10**9 );
ok( exists $data{'viewer.sessions'}{$id},
    'a waiting follow session never expires'
);

$code{'viewer.handler.follow_reply'}->(
    {   'cmd'    => 'STRM',
        'args'   => 'open',
        'cmd_id' => 77,
        'params' => { 'id' => $id }
    }
);
ok( ref $consumers{77}{'watcher'} eq 'CODE',
    'STRM open registers a consumer'
);

## a re-follow while open : the old stream ends, its eof is ignored ##
{
    my $stale = $consumers{77};
    $code{'viewer.cmd.follow'}->( { 'args' => '' } );
    ok( ( grep { $_ == 77 } @cancelled )
            && !defined $session->{'follow-cmd-id'},
        're-follow terminates the older stream'
    );
    $code{'viewer.handler.follow_reply'}->(
        {   'cmd'    => 'STRM',
            'args'   => 'open',
            'cmd_id' => 78,
            'params' => { 'id' => $id }
        }
    );
    $stale->{'on_eof'}->( { 'buf' => '' } );
    ok( defined $session->{'follow'} && $session->{'follow-cmd-id'} == 78,
        'an eof of the replaced stream keeps the newer follow'
    );
    $consumers{77} = $consumers{78};    ## the feed below uses one consumer ##
}

## another window closing while the follow waits keeps the zenka held ##
$data{'viewer.sessions'}{'OTHERID'}
    = { 'id' => 'OTHERID', 'window-wanted' => TRUE };
$code{'viewer.window.close'}->('OTHERID');
delete $data{'viewer.sessions'}{'OTHERID'};
ok( !@resumed, 'a waiting follow keeps the on-demand idle stop paused' );

my $feed = sub {
    my $text = shift;
    my $lc   = { 'buf' => $text };
    $consumers{77}{'watcher'}->($lc);
    return $lc->{'buf'};
};
my $rest = $feed->("1\t$images[0]\n1\t$images[1]");
ok( @{ $session->{'items'} } == 1 && $rest eq "1\t$images[1]",
    'a partial line waits for its rest' );
ok( @opens == 1, 'the first image opens the window' );
$feed->("1\t$images[1]\n");
ok( @{ $session->{'items'} } == 2 && $session->{'current-index'} == 1,
    'newest image selected, older stays in the group' );
ok( @opens == 1, 'later images do not reopen the window' );
$feed->("2\t$images[0]\n");
ok( @{ $session->{'items'} } == 2
        && $session->{'items'}[-1]{'path'} eq $images[0],
    'a path seen again moves to the end without a duplicate'
);
$data{'viewer.cfg.follow.cap'} = 3;
$feed->("3\t$_\n") for @images[ 2 .. 4 ];
ok( @{ $session->{'items'} } == 3
        && $session->{'items'}[0]{'path'} eq $images[2]
        && $session->{'current-index'} == 2,
    'the cap drops the oldest images'
);
$feed->("4\t$dir/missing.png\n");
ok( @{ $session->{'items'} } == 3,
    'an unreadable image is skipped, the follow stays' );

## the user closes the window : the follow ends ##
@routes    = ();
@cancelled = ();
$code{'viewer.window.close'}->($id);
ok( !defined $session->{'follow'}
        && ( grep { $_ == 78 } @cancelled )
        && !@routes,
    'a closed window ends the follow with '
        . '!TRM!, no command that starts invoke-web'
);
ok( @resumed == 1,
    'the idle stop resumes once nothing is shown or followed' );

## refusal while waiting closed removes the session ##
my $second = $code{'viewer.cmd.follow'}->( { 'args' => 'invoke-web' } );
my ($id2) = $second->{'data'} =~ m|: (\S+)$|;
ok( $id2 ne $id, 'a new follow after an unfollow gets a new session' );
$code{'viewer.handler.follow_reply'}->(
    {   'cmd'       => 'FALSE',
        'call_args' => { 'args' => 'no perm.' },
        'params'    => { 'id'   => $id2 }
    }
);
ok( !exists $data{'viewer.sessions'}{$id2},
    'a refused follow drops the closed session'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,,,,..,,,.,,..,,,.,,,.,,..,,,..,,.,,.,,,.,,,..,,...,..,,,,.,,..,...,...,,..,
#IEMXK2EZI3C2E3XNCCYIDTG4MCZP2ZJMKSXLHHSKWBGUE4774TSGDAQ46OMUCL3QPA25GJZFHPYRG
#\\\|RVUWPSQTJ5I5AL4FV4FBYFP5HU7OCDXN2LVLLFOVFAJCJKATUQS \ / AMOS7 \ YOURUM ::
#\[7]AT5CVVZ5HU3SCT3ZWMFUYSKCMKIFGJMJRLQQUMIJOIQQAKSQ7CBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
