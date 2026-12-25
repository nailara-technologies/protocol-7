#!/usr/bin/perl
## [:< ##
## standalone viewer parent tests [ native inline-nested, no gtk ] ##

use v5.32;
use strict;
use warnings;
use English qw| -no_match_vars |;
use open    qw| :encoding(UTF-8) |;
use Cwd     qw| abs_path |;
use FindBin qw| $Bin |;
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data, $call );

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
    viewer.parent.session-state
    viewer.parent.session-encode
    viewer.child.session-decode
    base.format.inline-nested.encode
    base.format.inline-nested.decode
    viewer.parent.push-session
    viewer.parent.send
    viewer.parent.replay
    viewer.child.schedule-restart
    viewer.child.retry
    viewer.child.start
    viewer.child.reaped
    viewer.child.cmd.session-update
    viewer.cmd.params
    viewer.parent.key-decide
    viewer.parent.action
    viewer.session.show
    viewer.session.sort
    viewer.session.action
    viewer.session.drop
    viewer.window.snapshot
    viewer.handler.snapshot_reply
    window.place.cmd.coords
    |;
## session.show stops the pan spring [ newer than these stubs ] ##
$code{'viewer.live.spring-start'} //= sub {1};
$code{'format.inline-nested.encode'}
    = $code{'base.format.inline-nested.encode'};
$code{'format.inline-nested.decode'}
    = $code{'base.format.inline-nested.decode'};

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

my @logs;
$code{'base.logs'}  = sub { push @logs, [@_]; return TRUE };
$code{'base.ntime'} = sub { return 1000 };

$data{'viewer.sessions'}{PARENT} = {
    'id'    => 'PARENT',
    'name'  => 'parent',
    'route' => 'client.action',
    'items' => [
        {   'path'    => '/tmp/a.png',
            'name'    => 'z',
            'score'   => 2,
            'overlay' => [
                {   'rect'  => [ 1, 2, 3, 4 ],
                    'label' => 'face: left side',
                }
            ],
            'tags' => [
                { 'name' => 'review: urgent', 'id' => 7 },
                { 'name' => 'two words' },
            ],
            'votes' => {
                'up'     => 2,
                'down'   => 0,
                'events' => 2,
                'note'   => "first line: yes\nsecond line",
            },
            'analysis' => {
                'ran'     => [ 'faces', 'metrics' ],
                'not-run' => [],
                'details' => { 'source' => 'record: one' },
            },
            'image-size'     => [ 1000, 500 ],
            'metrics.blur'   => 42.5,
            'free-field'     => "two words: value\nnext line",
            'optional-value' => undef,
            'empty-hash'     => {},
            'empty-array'    => [],
        },
        { 'path' => '/tmp/b.png', 'name' => 'a', 'score' => 1 },
    ],
    'current-index' => 1,
    'sort-field'    => 'score',
    'panel-hidden'  => TRUE,
    'window-wanted' => TRUE,
    'window'        => { 'wanted' => TRUE },
};
my $state = $code{'viewer.parent.session-state'}->('PARENT');
ok( $state->{'current-index'} == 1
        && $state->{'sort-field'} eq 'score'
        && $state->{'panel-hidden'}
        && $state->{'items'}[0]{'votes'}{'up'} == 2
        && $state->{'items'}[0]{'overlay'}[0]{'label'} eq 'face: left side'
        && !exists $state->{'window'},
    'parent replay carries full state without a window object'
);

my @sent;
$data{'viewer.child.ready'}            = TRUE;
$data{'viewer.child.session-id'}       = 7;
$data{'session'}{7}                    = {};
$code{'protocol-7.command.send.local'} = sub {
    push @sent, $_[0];
    return 1;
};
my $pushed = $code{'viewer.parent.push-session'}->('PARENT');
ok( $pushed
        && $sent[-1]{'command'} eq 'child.session-update'
        && $sent[-1]{'call_args'}{'param'}{'mode'} eq 'replay'
        && $sent[-1]{'call_args'}{'param'}{'id'} eq 'PARENT',
    'full replay is a native child session update'
);
my $native  = $sent[-1]{'call_args'}{'data'};
my $decoded = $code{'viewer.child.session-decode'}->($native);
my $item    = $decoded->{'items'}[0];
ok( $item->{'votes'}{'up'} == 2
        && $item->{'overlay'}[0]{'rect'}[2] == 3
        && $item->{'tags'}[0]{'name'} eq 'review: urgent'
        && $item->{'tags'}[1]{'name'} eq 'two words'
        && $item->{'analysis'}{'ran'}[1] eq 'metrics'
        && $item->{'analysis'}{'details'}{'source'} eq 'record: one'
        && !@{ $item->{'analysis'}{'not-run'} }
        && $item->{'image-size'}[0] == 1000
        && $item->{'metrics.blur'} == 42.5
        && $item->{'free-field'} eq "two words: value\nnext line"
        && $item->{'votes'}{'note'} eq "first line: yes\nsecond line"
        && exists $item->{'optional-value'}
        && !defined $item->{'optional-value'}
        && ref $item->{'empty-hash'} eq 'HASH'
        && !keys %{ $item->{'empty-hash'} }
        && ref $item->{'empty-array'} eq 'ARRAY'
        && !@{ $item->{'empty-array'} }
        && $decoded->{'panel-hidden'},
    'native round trip preserves realistic nested session state'
);

my $marker = { 'gtk-window' => 'child-only' };
$data{'viewer.sessions'}{PARENT}{'window'} = $marker;
$data{'viewer.child.active'}               = TRUE;
$call                                      = {
    'param' => { 'id' => 'PARENT', 'mode' => 'replay' },
    'data'  => $native,
    'args'  => '',
};
$code{'viewer.window.open'}       = sub { return { 'mode' => 'true' } };
$code{'viewer.window.decode-arm'} = sub { return TRUE };
my $applied = $code{'viewer.child.cmd.session-update'}->();
ok( $applied->{'mode'} eq 'true'
        && $data{'viewer.sessions'}{PARENT}{'window'} == $marker
        && $data{'viewer.sessions'}{PARENT}{'current-index'} == 1
        && $data{'viewer.sessions'}{PARENT}{'items'}[0]{'votes'}{'up'} == 2,
    'child replay replaces state but preserves its gtk window'
);

$data{'viewer.child.active'} = FALSE;
$data{'viewer.sessions'}     = {
    ONE => { 'window-wanted' => TRUE },
    TWO => { 'window-wanted' => TRUE },
};
$data{'viewer.child.pid'}        = 321;
$data{'viewer.child.ready'}      = TRUE;
$data{'viewer.child.session-id'} = 7;
$data{'viewer.pipe'}{'child'}    = 'pipe';
my @delays = ( 0.77, 0.924, 1.2 );
my @interval_types;
$code{'base.interval.next'} = sub {
    push @interval_types, $_[0]{'type'};
    return shift @delays;
};

{

    package FakeTimer;
    sub new       { return bless { 'active' => 1, %{ $_[1] } }, $_[0] }
    sub is_active { return $_[0]{'active'} }
    sub cancel    { $_[0]{'active'} = 0 }
}
my @timers;
$code{'event.add_timer'} = sub {
    my $timer = FakeTimer->new( $_[0] );
    push @timers, $timer;
    return $timer;
};
my @log_start = @logs;
$code{'viewer.child.reaped'}->(321);
my @loss_logs = grep { $_->[0] == 1 } @logs[ @log_start .. $#logs ];
ok( $data{'viewer.sessions'}{ONE}{'window-wanted'}
        && $data{'viewer.sessions'}{TWO}{'window-wanted'}
        && !exists $data{'viewer.child'}{'pid'}
        && @loss_logs == 1
        && $interval_types[-1] eq 'viewer-child-restart'
        && $timers[-1]{'after'} == 0.77,
    'child loss retains wanted sessions and arms backoff with one log'
);

my ( $probes, $forks ) = ( 0, 0 );
$code{'viewer.child.display-probe'} = sub { $probes++; return $probes > 1 };
$code{'viewer.child.fork'}          = sub { $forks++;  return 456 };
$code{'viewer.child.retry'}->();
ok( $probes == 1
        && $forks == 0
        && @timers == 2
        && $timers[-1]{'after'} == 0.924,
    'an unreachable display schedules the next backoff without a fork'
);
$code{'viewer.child.retry'}->();
ok( $probes == 2 && $forks == 1 && @timers == 2,
    'a successful display probe precedes the child fork'
);

$data{'viewer.child.lost'} = TRUE;
$data{'viewer.child.pid'}  = 456;
my ( @placement, @replayed );
$code{'viewer.window.place'} = sub {
    push @placement, [@_];
    return { 'mode' => 'true' };
};
$code{'viewer.parent.push-session'}
    = sub { push @replayed, $_[0]; return TRUE };
@log_start = @logs;
my $replay_count = $code{'viewer.parent.replay'}->();
my @restore_logs = grep { $_->[0] == 1 } @logs[ @log_start .. $#logs ];
ok( $replay_count == 2
        && join( ',', @replayed ) eq 'ONE,TWO'
        && @placement == 2
        && $placement[0][2]
        && !$data{'viewer.sessions'}{ONE}{'await-placement'}
        && @restore_logs == 1,
    'reconnect replays all wanted sessions with saved-only placement'
);

$data{'viewer.sessions'} = {
    KEY => {
        'name'          => 'keys',
        'route'         => 'client.action',
        'current-index' => 0,
        'items'         => [
            { 'path' => 'a', 'name' => 'z', 'score' => 2 },
            { 'path' => 'b', 'name' => 'a', 'score' => 1 },
        ],
        'action-words' => { '1' => [ 'tag-set', 'selected' ] },
    },
};
$data{'viewer.child.ready'}      = TRUE;
$data{'viewer.child.session-id'} = 7;
my @client_action;
$code{'client.action'} = sub {
    @client_action = @_;
    return { 'mode' => 'true', 'data' => 'done' };
};
$code{'viewer.parent.key-decide'}->( 'KEY', 'right' );
ok( $data{'viewer.sessions'}{KEY}{'current-index'} == 1,
    'parent right key selects the next item'
);
$code{'viewer.parent.key-decide'}->( 'KEY', 'sort' );
ok( $data{'viewer.sessions'}{KEY}{'sort-field'} eq 'name'
        && $data{'viewer.sessions'}{KEY}{'items'}[0]{'name'} eq 'a',
    'parent sort key sorts the authoritative item list'
);
$code{'viewer.parent.key-decide'}->( 'KEY', 'panel' );
ok( $data{'viewer.sessions'}{KEY}{'panel-hidden'}
        && $sent[-1]{'call_args'}{'param'}{'mode'} eq 'panel'
        && $sent[-1]{'call_args'}{'param'}{'hidden'} == 1,
    'parent panel key decides and pushes the toggle'
);
$code{'viewer.parent.key-decide'}->( 'KEY', '1' );
ok( join( ' ', @client_action ) eq 'KEY 0 tag-set selected',
    'parent digit key expands and routes the session action'
);
$code{'viewer.parent.key-decide'}->( 'KEY', 'vote-up' );
ok( join( ' ', @client_action ) eq 'KEY 0 vote-up',
    'parent vote key routes a vote action'
);
$code{'tags.resolve'}
    = sub { return { 'mode' => 'true', 'data' => 'TAGBG' } };
$code{'viewer.session.item-at'} = sub {
    my ( $id, $index ) = @_;
    return $data{'viewer.sessions'}{$id}{'items'}[$index];
};
$code{'viewer.parent.key-decide'}->( 'KEY', 'background' );
ok( join( ' ', @client_action ) eq 'KEY 0 tag-set background allow'
        && $data{'viewer.sessions'}{KEY}{'items'}[0]{'tags'}[0] eq
        'background',
    'parent background key sets the tag and refreshes panel state'
);
$code{'viewer.parent.key-decide'}->( 'KEY', 'background' );
ok( join( ' ', @client_action ) eq 'KEY 0 tag-unset background'
        && !@{ $data{'viewer.sessions'}{KEY}{'items'}[0]{'tags'} },
    'a second background key removes the tag and refreshes panel state'
);
$code{'viewer.parent.key-decide'}->( 'KEY', 'drop' );
ok( join( ' ', @client_action ) eq 'KEY 0 drop'
        && @{ $data{'viewer.sessions'}{KEY}{'items'} } == 1,
    'parent delete key records and removes the shown item'
);
my @place_requests;
$code{'protocol-7.route-send'} = sub {
    push @place_requests, $_[0];
    return 1;
};
$code{'viewer.parent.key-decide'}->( 'KEY', 'place', 42 );
ok( @place_requests == 1
        && $place_requests[0]{'command'} eq 'window-place.place-for-window'
        && $place_requests[0]{'call_args'}{'args'} =~ m|winid=42|,
    'parent alt period routes interactive placement with the xid'
);

$code{'window.profile.load'} = sub { return undef };
my @saved_only_replies;
foreach my $flag ( 'saved-only', 'saved-only=1', ':saved-only:' ) {
    $call = { 'args' => "caller=viewer $flag" };
    push @saved_only_replies, $code{'window.place.cmd.coords'}->();
}
ok(
    (   grep { $_->{'mode'} eq 'false' && $_->{'data'} eq 'no saved profile' }
            @saved_only_replies
    ) == 3,
    'saved-only accepts bare, assigned and colon-wrapped flags'
);

$data{'viewer.sessions'}         = { SNAP => { 'window-wanted' => TRUE } };
$data{'viewer.child.ready'}      = TRUE;
$data{'viewer.child.session-id'} = 7;
my $snapshot = $code{'viewer.window.snapshot'}
    ->( 'SNAP', '/tmp/parent selected.png', 77 );
ok( $snapshot->{'mode'} eq 'deferred'
        && $sent[-1]{'command'} eq 'child.window-snapshot'
        && $sent[-1]{'call_args'}{'param'}{'path'} eq
        '/tmp/parent selected.png'
        && $sent[-1]{'reply'}{'params'}{'reply_id'} == 77,
    'snapshot routes to the child with the parent-selected path'
);
my @cmd_reply;
$code{'base.callback.cmd_reply'} = sub { push @cmd_reply, [@_]; return TRUE };
$code{'viewer.handler.snapshot_reply'}->(
    {   'cmd'       => 'TRUE',
        'call_args' => { 'args'     => '/tmp/parent selected.png [ 10x20 ]' },
        'params'    => { 'reply_id' => 77 },
    }
);
ok( @cmd_reply == 1
        && $cmd_reply[0][0] == 77
        && $cmd_reply[0][1]{'mode'} eq 'true'
        && $cmd_reply[0][1]{'data'} =~ m{^/tmp/parent selected\.png},
    'snapshot completion reaches the original deferred caller'
);

ok( ( grep {m{^(?:Gtk3|Cairo|Glib)(?:/|\.pm)}} keys %INC ) == 0,
    'parent-side tests never load gtk, cairo or glib'
);
my $startup = do {
    open( my $fh, '<', "$root/cfg/zenki/viewer/start.cfg" )
        or die "cannot read viewer start config : $OS_ERROR";
    local $RS = undef;
    <$fh>;
};
my $opencv_startup = do {
    open( my $fh, '<', "$root/cfg/zenki/opencv/start.cfg" )
        or die "cannot read opencv start config : $OS_ERROR";
    local $RS = undef;
    <$fh>;
};
## loading Gtk3 at start is wanted                                        ##
## [ the introspection INIT block runs too late otherwise, 2026-12-06 ] : ##
## only its init stays in the child                                       ##
ok( $startup !~ m|command_line_modules\s*=.*Gtk3.*\#\#init\#\#|
        && $opencv_startup !~ m|command_line_modules\s*=.*Gtk3.*\#\#init\#\#|,
    'neither host startup configuration initializes gtk in the parent'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,,.,,..,,.,,.,.,.,,,...,,.,,,,.,.,,,...,,,.,..,,...,...,...,,..,,.,,.,,,.,.,
#AM7BSVWXW3N765IB4FZKHS4O4CSTY6K3JGUBGWSGHU3ULMBCHYHZ6BPIDXPJRLALNKGU36VRONFNI
#\\\|WL2GGR2GZJGCLATRZREAEWND3BWAGJQJQF6MHZSF5P4BKAFJZ32 \ / AMOS7 \ YOURUM ::
#\[7]G24QXTMQULV2F2NQTIGRN23KO67UZECJ2CMSKVWS7S3KEKP43OCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
