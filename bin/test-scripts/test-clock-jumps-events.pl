#!/usr/bin/env perl
use v5.32.0;
use strict;
use warnings;
use English;

use Test::More;
use FindBin     qw| $RealBin |;
use File::Temp  qw| tempdir |;
use POSIX       qw| strftime |;
use Date::Parse qw| str2time |;
use lib "$RealBin/../../data/lib-path/pm";

use constant { TRUE => 5, FALSE => 0 };

our ( %data, %code, $call );

sub translate_code {
    my $code = shift;
    $code =~ s{<\[(\$\w+)\]>(?=\s*->)}{chr(36).qq|code{$1}|}eg;
    $code =~ s{<\[(\$\w+)\]>}{chr(36).qq|code{$1}->()|}eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $code =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, ${^CAPTURE}[0];
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $code;
}

sub load_src {
    my $name = shift;
    my $path = "$RealBin/../../src/$name";
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR;
    my $src = <$fh>;
    close $fh;
    $src =~ s{^#,,.*}{}ms;
    my @seg = split m{('(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*"|\#[^\n]*)}x,
        $src, -1;

    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $sub
        = eval qq|sub {\n#line 1 "src/$name"\n| . join( '', @seg ) . qq|\n}|;
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
    return;
}

load_src("system.clock.$ARG")
    for qw| init_code post_init handler.poll sample save load path
    cmd.clock-jumps peers.start |;
load_src("system.watch.$ARG") for qw| emit send_outbox |;
load_src("events.clock.$ARG")
    for qw| state jump start handler.online handler.jumps |;
load_src("events.$ARG") for qw| fire recalc calc_unix_table set_up_timers
    handler.event_triggered cmd.signal |;
load_src('base.reply.mode_text');
load_src('plugin.events.action.send-command');

my $tmp = tempdir( 'clock-jumps-XXXXXX', 'TMPDIR' => 1, 'CLEANUP' => 1 );
my ( $wall, $steady ) = ( 1_760_000_000, 1_000 );
my ( @routes, @sent, @timers, @logs );

sub stamp {
    my $time = shift;
    return sprintf 'N%d', int( $time * 1000 );
}

$code{'base.ntime.b32'}        = sub { return stamp(shift) };
$code{'base.ntime.B32_2_unix'} = sub {
    my $stamp = shift // '';
    return $stamp =~ m{\AN(\d+)\z} ? $1 / 1000 : undef;
};
$code{'base.ntime.b32_is_shape_valid'}
    = sub { return ( $_[0] // '' ) =~ m{\AN\d+\z} ? TRUE : FALSE };
$code{'base.time'}   = sub { return $wall };
$code{'base.log'}    = sub { return TRUE };
$code{'base.logs'}   = sub { push @logs, join ' ', @ARG; return TRUE };
$code{'base.s_warn'} = sub { push @logs, join ' ', @ARG; return TRUE };
$code{'base.interval.next'}  = sub { return 13 };
$code{'system.clock.offset'} = sub {
    return {
        'offset' => $wall - $steady,
        'steady' => $steady,
        'wall'   => $wall
    };
};
$code{'system.watch.save'} = sub { return TRUE };

{

    package FakeTimer;
    sub new       { bless { 'active' => 1, 'args' => $_[1] }, $_[0] }
    sub cancel    { $_[0]{'active'} = 0 }
    sub is_active { $_[0]{'active'} }
}
$code{'event.add_timer'} = sub {
    my $args = shift;
    push @timers, $args;
    return FakeTimer->new($args);
};
$code{'protocol-7.route-send'} = sub {
    push @routes, shift;
    return TRUE;
};
$code{'protocol-7.command.send.local'} = sub {
    push @sent, shift;
    return TRUE;
};
$code{'dependency.ok'} = sub { return TRUE };
my $registry;
$code{'events.plugin.registry'} = sub {
    $registry //= {
        'action' => {
            'send-command' => $code{'plugin.events.action.send-command'}->()
        }
    };
    return $registry;
};

{

    package FakeEvent;
    sub new  { bless { 'data' => $_[1] }, $_[0] }
    sub w    { return $_[0] }
    sub data { return $_[0]{'data'} }
}

sub read_text {
    my $path = shift;
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR;
    my $text = <$fh>;
    close $fh;
    return $text;
}

## system : record, persist and emit through the existing watch outbox ##

$data{'system'}{'clock'}{'jumps_path'} = "$tmp/system-clock.jumps";
$code{'system.clock.init_code'}->();
## a start without history leaves the list empty ##
{
    local $data{'system'}{'clock'}{'timer'};
    $code{'system.clock.post_init'}->();
    is( scalar @{ $data{'system'}{'clock'}{'jumps'} },
        0, 'a start without history records no jump' );
    delete @{ $data{'system'}{'clock'} }{qw| last loaded since timer |};
}
ok( !$code{'system.clock.sample'}->(),
    'first sample only sets the baseline' );
my $before_jump = $wall;
$wall   += 3600;
$steady += 1;
ok( $code{'system.clock.sample'}->(), 'a forward clock step is recorded' );
is( scalar @{ $data{'system'}{'clock'}{'jumps'} }, 1, 'one jump is kept' );
my $jump    = $data{'system'}{'clock'}{'jumps'}[0];
my $history = read_text("$tmp/system-clock.jumps");
like(
    $history,
    qr{^clock\.jump\.\Q$jump->{'ntime'}\E = seconds:3599\.000000 steady:1001\.000$}m,
    'history is one native p7 config line with a base32 stamp'
);
is( scalar( grep {m{\Aclock\.jump\.}} split m{\n}, $history ),
    1, 'one jump is one history line' );
unlike( $history, qr{[\{\}]|^\s*---|sha}mi,
    'history has no json, yaml or sha' );
is( scalar @routes, 1, 'the jump was sent to the existing outbox route' );
is( $routes[0]{'command'}, 'events.signal', 'the route is events.signal' );
like(
    $routes[0]{'call_args'}{'args'},
    qr{\Aclock\.jump ntime=\S+ seconds=3599\.000000 steady=1001\.000\z},
    'the signal carries stamp, seconds and steady time'
);

## system restart : the list is read before sampling resumes ##

delete @{ $data{'system'}{'clock'} }{qw| jumps last loaded since timer |};
$code{'system.clock.post_init'}->();
is( scalar @{ $data{'system'}{'clock'}{'jumps'} },
    1, 'restart reads the jump list back' );
is( $data{'system'}{'clock'}{'jumps'}[0]{'ntime'},
    $jump->{'ntime'}, 'restart keeps the original stamp' );
is( scalar @routes, 1, 'restart itself records and emits nothing' );

local $call = { 'args' => stamp($before_jump) };
my $reply = $code{'system.clock.cmd.clock-jumps'}->();
is( $reply->{'mode'}, 'size', 'clock-jumps accepts an ntime base32 cursor' );
like(
    $reply->{'data'},
    qr{clock\.jump\.\Q$jump->{'ntime'}\E},
    'clock-jumps returns records after the cursor'
);
$call  = { 'args' => $jump->{'ntime'} };
$reply = $code{'system.clock.cmd.clock-jumps'}->();
is( $reply->{'data'}, '', 'the cursor record itself is not returned again' );
$call = { 'args' => 'not-a-stamp' };
is( $code{'system.clock.cmd.clock-jumps'}->()->{'mode'},
    'false', 'clock-jumps refuses a malformed cursor' );

## events : a forward jump runs a crossed slot once, including on ##
## redelivery                                                     ##

sub setup_event {
    my $slot = shift;
    $data{'events'} = {
        'setup' => {
            1 => {
                'name'   => 'crossed',
                'action' =>
                    { 'type' => 'send-command', 'command' => 'test.crossed' },
                'dep_id' => undef
            }
        },
        'enabled'   => { 'crossed' => 1 },
        'timetable' => {
            1 => {
                'name' => 'crossed',
                'at'   => strftime( '%H:%M:%S', localtime($slot) )
            }
        },
        'unix'   => { 'timetable' => { 1 => { 'at' => $slot } } },
        'timers' => {},
        'clock'  => { 'state_path' => "$tmp/events-clock.state" }
    };
    @sent   = ();
    @timers = ();
    return;
}

my $slot = $wall + 1800;
setup_event($slot);
$wall += 3600;
my $forward
    = { 'ntime' => stamp($wall), 'seconds' => 3600, 'steady' => 1002 };
ok( $code{'events.clock.jump'}->($forward), 'a forward jump is reconciled' );
is( scalar @sent,        1, 'the time of day jumped over runs once' );
is( $sent[0]{'command'}, 'cube.test.crossed', 'the real event action ran' );
ok( !$code{'events.clock.jump'}->($forward),
    'a duplicate signal is ignored' );
is( scalar @sent, 1, 'at-least-once delivery still runs the event once' );
$data{'events'}{'clock'}{'state'} = undef;
ok( !$code{'events.clock.jump'}->($forward),
    'saved seen state survives events restart'
);
is( scalar @sent, 1, 'a restart does not replay the same jump' );

## a backward jump does not run an already-fired slot a second time ##

$slot = $wall + 3600;
setup_event($slot);
$code{'events.fire'}->( { 'ev_id' => 1, 'ev_type' => 'at' } );
is( scalar @sent, 1, 'the slot fires before the backward jump' );
$data{'events'}{'fired_slot'}{'1:at'} = int $slot;
$wall -= 3600;
my $backward
    = { 'ntime' => stamp($wall), 'seconds' => -3600, 'steady' => 1003 };
ok( $code{'events.clock.jump'}->($backward), 'a backward jump recalculates' );
is( scalar @sent, 1, 'a backward jump runs nothing immediately' );
$code{'events.handler.event_triggered'}->(
    FakeEvent->new(
        { 'id' => 1, 'type' => 'at', 'at' => $slot, 'name' => 'crossed' }
    )
);
is( scalar @sent, 1, 'the already-fired slot does not run twice' );
ok( !$code{'events.clock.jump'}->($backward),
    'a duplicate backward jump is ignored'
);
is( scalar @sent, 1, 'duplicate backward delivery changes nothing' );

## events startup : notify_online first, then catch up from the saved ##
## cursor                                                             ##

$slot = $wall - 1800;
setup_event($slot);
$data{'events'}{'clock'}{'state_path'} = "$tmp/events-start.state";
my $cursor = stamp( $wall - 3600 );
ok( $code{'events.clock.state'}
        ->( { 'cursor' => $cursor, 'seen' => {}, 'order' => [] } ),
    'a previous events cursor is saved'
);
@routes = ();
ok( $code{'events.clock.start'}->(), 'events startup registers its query' );
is( scalar @routes, 1, 'startup sends one presence request' );
is( $routes[0]{'command'},
    'v7-zenki.notify_online',
    'startup asks notify_online before querying system' );
is( $routes[0]{'call_args'}{'args'},
    'system', 'presence wait never uses the :start: prefix' );
ok( $code{'events.clock.handler.online'}
        ->( { 'cmd' => 'TRUE', 'call_args' => { 'args' => 'online' } } ),
    'the online reply starts the history query'
);
is( $routes[1]{'command'},
    'system.clock-jumps', 'online presence leads to clock-jumps' );
is( $routes[1]{'call_args'}{'args'},
    $cursor, 'the query uses the saved cursor' );
my $startup_text = sprintf "clock.jump.%s = seconds:3600.000000 "
    . "steady:1004.000\n",
    stamp($wall);
ok( $code{'events.clock.handler.jumps'}
        ->( { 'mode' => 'size', 'data' => \$startup_text } ),
    'the history reply is accepted'
);
is( scalar @sent, 1, 'a jump missed while events was away runs once' );
$code{'events.clock.handler.jumps'}
    ->( { 'mode' => 'size', 'data' => \$startup_text } );
is( scalar @sent, 1, 'a repeated history reply runs nothing twice' );
my $empty_text = '';
ok( $code{'events.clock.handler.jumps'}
        ->( { 'mode' => 'size', 'data' => \$empty_text } ),
    'an empty history reply is accepted'
);
is( scalar @sent, 1, 'an empty history reply runs nothing' );

## the live command path : the system signal reaches the same reconciler ##

$wall += 1;
$slot = $wall - 1800;
setup_event($slot);
$code{'events.signal.access'} = sub { return TRUE };
$code{'events.signal.raise'}  = sub { return [] };
$call                         = {
    'args' => sprintf 'system clock.jump ntime=%s seconds=3600 steady=1005',
    stamp($wall)
};
my $signal_reply = $code{'events.cmd.signal'}->();
is( $signal_reply->{'mode'}, 'true', 'events.signal accepts the clock jump' );
is( scalar @sent, 1, 'events.signal runs the crossed timetable slot once' );

done_testing();

#,,,.,,.,,,..,,,,,..,,..,,...,.,.,...,...,.,,,..,,...,..,,..,,..,,..,,,.,,,..,
#6FGR7EK2SYJRPZX2MO65MWKEDS2BS4AYSGJSJ74SWV6AEUMIY6D7XYKHUFT3MLSDECHZRPPWYJ64A
#\\\|TDOJZCPOORE246RGIMTQD62R644F27FMFDOM3FX2YUHTIWXNPEF \ / AMOS7 \ YOURUM ::
#\[7]E5J7WTWON5FTWW6AS6KC7ENM7DQDIILEZG3XEVHNCPTKPG6LI6CA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
