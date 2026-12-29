#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;
use open qw| :encoding(UTF-8) |;
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;

## settings zenka : record, user-checked minimal diffs, revisions,        ##
## requester, display writer read back through the real ticker.hue.apply, ##
## settings lane envelope and fanout, protocol-7-menu hue-set forward.    ##
## file io,  sessions and routing are stubs : file modes, drop_privs and  ##
## the live lane need a running zenka [ see the report ]                  ##

use constant { TRUE => 5, FALSE => 0, UNKNOWN => 2 };

BEGIN {
    my $up = File::Spec->updir;
    $main::root_path = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    unshift @INC,
        File::Spec->catdir( $main::root_path, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use AMOS7::B32                ();
use Digest::BMW               ();
no warnings qw| once |;
*main::encode_b32r = \&AMOS7::B32::encode_b32r;

our %data;
our %code;
our %keys;
our $call;
our $ARG;
our @ARG;

my $checks = 0;
my $failed = 0;

sub ok {
    my ( $cond, $label ) = @ARG;
    $checks++;
    $failed++ if not $cond;
    say $cond ? "ok   : $label" : "FAIL : $label";
    return $cond;
}

sub load_module {
    my ($name) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open( my $fh, '<', $path ) or die "cannot read $path";
    local $RS = undef;
    my $src = <$fh>;
    close $fh;
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;
    $code{$name}
        = eval "sub {\n#line 1 $name\n" . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
    return;
}

my @names = qw|
    settings.init_code settings.after_init settings.keys settings.requester
    settings.record settings.apply settings.plugins.run settings.plugin.display
    settings.notify settings.diff settings.publish settings.route_send
    settings.sync settings.sync_fallback settings.handler.sync
    settings.receive settings.cmd.set settings.cmd.get settings.cmd.sync
    settings.cmd.subscribe
    protocol-7-menu.hue-color protocol-7-menu.hue-settings
    protocol-7-menu.hue-pending protocol-7-menu.cmd.hue-set
    protocol-7-menu.handler.settings-forward
    ticker.hue.apply
    base.chk-sum.bmw.512.B32 base.base32.encode
    channels.envelope.new channels.envelope.validate
    channels.envelope.encode channels.envelope.decode
    channels.lane.cfg_defaults channels.lane.category channels.publish
    |;
load_module($ARG) for @names;
ok( TRUE, 'settings, channels and consumer modules compile' );

##  stubs  ##
my $ntime = 1_000_000_000_000;
my ( %files, %modes, @routes, @logs, @pushed, @ticker_colors );
$code{'base.logs'}  = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
$code{'base.log'}   = $code{'base.logs'};
$code{'base.ntime'} = sub {$ntime};
$code{'base.ntime.b32'}
    = sub { AMOS7::B32::encode_b32r( sprintf '%d', $ntime ) };
$code{'base.prng.chars-anum'}  = sub { 'x' x $ARG[0] };
$code{'base.perlmod.load'}     = sub { eval "require $ARG[0]; 1" };
$code{'base.perlmod.loaded'}   = sub {1};
$code{"base.perlmod.autoload"} = sub { eval "require $ARG[0]; 1" };
$code{'chk-sum.bmw.512.B32'}   = $code{'base.chk-sum.bmw.512.B32'};
$code{'base32.encode'}         = $code{'base.base32.encode'};
$code{'base.path-set-up.check-zenka-paths'} = sub {TRUE};
$code{'file.zenka_dir.load'}                = sub {
    my ($path) = @ARG;
    return exists $files{$path} ? \( my $copy = $files{$path} ) : undef;
};
$code{'file.zenka_dir.write'} = sub {
    my ( $path, $content, undef, $mode ) = @ARG;
    $files{$path} = $$content;
    $modes{$path} = $mode;
    return length $$content;
};
$code{'base.session.user'}
    = sub { $data{'test'}{'session'}{ $ARG[0] } // '' };
$code{'base.stream.push'}       = sub { push @pushed, ${ $ARG[1] }; TRUE };
$code{'base.stream.close'}      = sub {TRUE};
$code{'base.stream.open'}       = sub { { 'handle' => $ARG[0] } };
$code{'ticker.calc_colors'}     = sub { push @ticker_colors, 1; TRUE };
$data{'system'}{'node'}{'name'} = 'host-a';
$data{'system'}{'AMOS-user'}    = 'alice';
$data{'settings'}{'test'}{'route_send'} = sub { push @routes, $ARG[0]; 1 };
$data{'test'}{'session'}{1}             = 'alice';
$data{'test'}{'session'}{2}             = 'cube';

$code{'settings.init_code'}->();
ok( $data{'settings'}{'cfg'}{'plugins'} eq 'display'
        and $data{'settings'}{'cfg'}{'amos_user'} eq 'alice',
    'init sets the display writer plugin and the lane amos_user as defaults'
);

$code{'channels.lane.cfg_defaults'}->();
my $contract = $code{'channels.lane.category'}->('settings');
ok( ref $contract eq 'HASH'
        and $contract->{'policy'} eq 'supersede'
        and $contract->{'fanout'},
    'the settings lane category exists, supersede with fanout'
);

##  keys  ##
my $keys = $code{'settings.keys'};
ok( $keys->( 'display.hue', 37.4 ) == 37
        and $keys->( 'display.s', 0.345 ) == 0.35
        and !defined $keys->( 'display.hue', 181 )
        and !defined $keys->( 'other.key',   1 )
        and !defined $keys->( 'display.s',   '1e3' ),
    'key table normalizes in range values and refuses the rest'
);
ok( $keys->( 'display.hue', -900, TRUE ) == -180
        and $keys->( 'display.s', 9, TRUE ) == 1
        and !defined $keys->( 'other.key', 1, TRUE ),
    'the receive clamp bounds known keys and still refuses unknown keys'
);

##  set through the command  ##
local $call = { 'args' => 'display.s 0.5 display.hue 20', 'session_id' => 1 };
my $reply = $code{'settings.cmd.set'}->();
ok( $reply->{'mode'} eq 'true', 'a user session sets its own record' );
ok( $files{'data/records/alice.p7'} eq "display.hue = 20\nrev.display.hue = "
        . "$ntime\ndisplay.s = "
        . "0.5\nrev.display.s = $ntime\n"
        and $modes{'data/records/alice.p7'} == 0600,
    'the record is native lines with revisions, mode 0600'
);
my $display = $files{'data/display/alice.p7'} // '';
ok( $display         =~ m|^user = alice$|m
        and $display =~ m|^hue = 20$|m
        and $display =~ m|^s = 0.50$|m
        and $display =~ m|^scale = 1.00$|m,
    'the display plugin writes the pair in ticker line format'
);

$code{'ticker.hue.apply'}->($display);
ok( $data{'ticker'}{'hue'}{'offset'} == 20
        and abs( $data{'ticker'}{'hue'}{'intensity'} - 0.5**2.2 ) < 1e-6,
    'the real ticker.hue.apply reads the written display file'
);

ok( @routes == 2 and $routes[0]{'command'} eq 'channels.publish',
    'a local change is published once per key on the settings lane'
);
my $env
    = $code{'channels.envelope.decode'}->( $routes[0]{'call_args'}{'data'} );
ok( ref $env eq 'HASH'
        and $env->{'channel.category'} eq 'settings'
        and $env->{'event.id'} eq 'settings.alice.display.hue'
        and $env->{'event.revision'} == $ntime
        and $env->{'payload.data'} eq "user = alice\ndisplay.hue "
        . "= 20 $ntime\n",
    'the envelope decodes : stable per key event id, revision, minimal diff'
);

##  only changed keys travel  ##
@routes = ();
$ntime += 4200;
$call = { 'args' => 'display.s 0.5 display.hue 21', 'session_id' => 1 };
$code{'settings.cmd.set'}->();
my $diff_env
    = $code{'channels.envelope.decode'}->( $routes[0]{'call_args'}{'data'} );
ok( $diff_env->{'payload.data'} eq "user = alice\ndisplay.hue = 21 $ntime\n",
    'an unchanged key stays out of the diff'
);

##  no-op set publishes nothing  ##
@routes = ();
$code{'settings.cmd.set'}->();
ok( !@routes, 'a set without change publishes nothing' );

##  remote diffs : newer wins, stale ignored, no echo  ##
@routes = ();
my $remote = sub {
    my ( $host, $text ) = @ARG;
    return $code{'settings.receive'}->(
        {   'channel.category' => 'settings',
            'origin.host'      => $host,
            'payload.kind'     => 'inline',
            'payload.data'     => $text,
        }
    );
};
$remote->(
    'host-b', "user = alice\ndisplay.hue = -40 " . ( $ntime + 1 ) . "\n"
);
my $record = $code{'settings.record'}->( 'get', 'alice' );
ok( $record->{'display.hue'}[0] == -40 and !@routes,
    'a newer remote diff applies and is not published again'
);
ok( !$remote->(
        'host-b', "user = bob\ndisplay.hue = 77 " . ( $ntime + 2 ) . "\n"
        )
        and $record->{'display.hue'}[0] == -40,
    'a diff for another user is refused from its lane identity'
);
$remote->(
    'host-b', "user = alice\ndisplay.hue = 90 " . ( $ntime - 99 ) . "\n"
);
ok( $record->{'display.hue'}[0] == -40, 'a stale remote diff is ignored' );
$remote->(
    'host-a', "user = alice\ndisplay.hue = 90 " . ( $ntime + 9 ) . "\n"
);
ok( $record->{'display.hue'}[0] == -40, 'the own host echo is skipped' );
my $display_before = $files{'data/display/alice.p7'};
$remote->(
    'host-c', "user = alice\ndisplay.hue = -40 " . ( $ntime + 5 ) . "\n"
);
ok( $record->{'display.hue'}[1] == $ntime + 5
        and $files{'data/records/alice.p7'}
        =~ m|rev.display.hue = @{[ $ntime + 5 ]}|
        and $files{'data/display/alice.p7'} eq $display_before,
    'a newer revision of the same value '
        . 'keeps its revision, plugins stay quiet'
);
$remote->(
    'host-b', "user = alice\ndisplay.hue = -10 " . ( $ntime + 3 ) . "\n"
);
ok( $record->{'display.hue'}[0] == -40,
    'a later in-between revision loses after the same value update' );
ok( $files{'data/display/alice.p7'} =~ m|^hue = -40$|m,
    'a remote diff rewrites the display file through the plugin'
);

##  reload from disk  ##
delete $data{'settings'}{'records'}{'alice'};
$record = $code{'settings.record'}->( 'get', 'alice' );
ok( $record->{'display.hue'}[0] == -40
        and $record->{'display.s'}[0] == 0.5
        and $record->{"display.hue"}[1] == $ntime + 5,
    'the record loads back from its native file'
);

##  requester  ##
my $set_as = sub {
    my ( $sid, $args, $param ) = @ARG;
    local $call = { 'args' => $args, 'session_id' => $sid };
    $call->{'param'} = $param if $param;
    return $code{'settings.cmd.set'}->()->{'mode'};
};
ok( $set_as->( 1, 'user=bob display.hue 5' ) eq 'false',
    'a user session cannot claim user=' );
ok( $set_as->( 2, 'protocol-7-menu kind:zenka user=bob display.hue 5' ) eq
        'true'
        and $code{'settings.record'}->( 'get', 'bob' )->{'display.hue'}[0]
        == 5,
    'a trusted caller zenka named by the cube alias sets a user record'
);
ok( $set_as->( 2, 'tts kind:zenka user=bob display.hue 6' ) eq 'false',
    'an untrusted zenka cannot claim user=' );
my ($ticker_user) = $code{'settings.requester'}->(
    {   'args'       => 'ticker kind:zenka user=alice display.hue',
        'session_id' => 2,
    }
);
ok( $ticker_user eq 'alice',
    'ticker can name the record user for its granted settings read' );
ok( $set_as->( 2, 'protocol-7-menu kind:user user=bob display.hue 6' ) eq
        'false',
    'a user kind cannot claim user= even under a trusted name'
);
ok( $set_as->( 2, 'bob kind:user display.hue 7' ) eq 'true'
        and $code{'settings.record'}->( 'get', 'bob' )->{'display.hue'}[0]
        == 7,
    'a routed user owns its own record'
);
ok( $set_as->( 2, 'protocol-7-menu kind:zenka display.hue 8' ) eq 'false',
    'a zenka without user= owns no record' );
ok( $set_as->( 2, 'display.hue 8' ) eq 'false',
    'a routed call without caller identity is refused'
);
ok( $set_as->(
        2,
        'user=bob display.hue 9',
        { 'route_source' => 'protocol-7-menu' }
    ) eq 'false',
    'route_source is no identity, the cube alias is the only path'
);
ok( $set_as->( 2, 'protocol-7-menu kind:zenka user=../x display.hue 6' ) eq
        'false',
    'a path-like user name is refused'
);

##  get and subscribe  ##
$call = { 'args' => 'display.hue', 'session_id' => 1 };
my $got = $code{'settings.cmd.get'}->();
ok( $got->{'mode'} eq 'size'
        and $got->{'data'} eq "user = alice\ndisplay.hue = -40\n",
    'get returns native lines of the own record'
);
$call = { 'args' => 'ui.hue', 'session_id' => 1 };
$got  = $code{'settings.cmd.get'}->();
ok( $got->{'mode'} eq 'false'
        && $got->{'data'}
        =~ m{\Ano such key 'ui\.hue' \[ known : display\.hue },
    'get of an unknown key answers false, never the bare user line'
);
$call = { 'args' => 'display.scale', 'session_id' => 1 };
$got  = $code{'settings.cmd.get'}->();
ok( $got->{'mode'} eq 'false'
        && $got->{'data'} eq "no such key 'display.scale' "
        . "[ not set for alice ]",
    'get of a known but unset key names it as not set'
);
$call = { 'session_id' => 1 };
$got  = $code{'settings.cmd.get'}->();
ok( $got->{'mode'} eq 'size' && $got->{'data'} =~ m{\Auser = alice\n},
    'get without a key keeps the full record shape' );
$call = { 'session_id' => 1, 'command_id' => 7 };
ok( $code{'settings.cmd.subscribe'}->()->{'mode'} eq 'deferred',
    'subscribe opens a deferred stream' );
@pushed = ();
$call   = { 'args' => 'display.scale 1.3', 'session_id' => 1 };
$code{'settings.cmd.set'}->();
ok( @pushed == 1
        and $pushed[0] eq
        "event = settings-changed\nuser = alice\ndisplay.scale = 1.3\n",
    'subscribers receive only the changed keys'
);

##  receive clamp and local notification  ##
my $last_local_route = $routes[-1];
@pushed = ();
@routes = ();
$remote->(
    'host-b', "user = alice\ndisplay.s = 9 " . ( $ntime + 100 ) . "\n"
);
ok( $record->{'display.s'}[0] == 1
        and @pushed == 1
        and $pushed[0] eq
        "event = settings-changed\nuser = alice\ndisplay.s = 1\n"
        and !@routes,
    'a remote value is clamped, saved and notified without republication'
);
$remote->(
    'host-b',
    "user = alice\ndisplay.hue = -900 "
        . ( $ntime + 200 )
        . "\nother.key = 4 "
        . ( $ntime + 200 ) . "\n"
);
ok( $record->{'display.hue'}[0] == -180
        and not exists $record->{'other.key'}
        and @pushed == 2
        and $pushed[1] eq
        "event = settings-changed\nuser = alice\ndisplay.hue = -180\n",
    'a mixed remote diff notifies only its known clamped keys'
);
ok( !$remote->(
        'host-b', "user = bob\ndisplay.s = 0.2 " . ( $ntime + 300 ) . "\n"
        )
        and @pushed == 2
        and $record->{'display.s'}[0] == 1,
    'another user cannot claim this record through the diff user field'
);

##  channels.publish fanout  ##
my ( @lane_sent, @fanout );
$code{'channels.lane.open'} = sub { { 'link' => 'local' } };
$code{'channels.lane.send'} = sub { push @lane_sent, $ARG[0]; ('queued') };
$code{'channels.forward.cfg_defaults'}
    = sub { $data{'channels'}{'cfg'}{'forward'} = {} };
$code{'channels.forward.submit'}   = sub { [] };
$code{'channels.lane.count'}       = sub {TRUE};
$code{'channels.presence.current'} = sub {'host-c'};
$code{'protocol-7.route-send'} = sub { push @fanout, $ARG[0]{'command'}; 1 };
$data{'channels'}{'cfg'}{'amos_user'} = 'alice';
$data{'channels'}{'presence'}{'alice'}
    = { 'host-a' => {}, 'host-b' => {}, 'host-c' => {} };
$data{'channels'}{'event_subscriptions'}{'s1'} = {
    'present'  => TRUE,
    'category' => 'settings',
    'channel'  => '*',
    'host'     => 'host-a',
    'lane'     => { 'sub' => 1 },
};
my $fan_env = $code{'channels.envelope.decode'}
    ->( $last_local_route->{'call_args'}{'data'} );
$code{'channels.publish'}->($fan_env);
ok( ( grep { ref $ARG and $ARG->{'sub'} } @lane_sent ) == 1,
    'a local settings consumer receives '
        . 'while the amos user is on another host'
);
ok( join( ' ', sort @fanout ) eq 'host-b.channels.publish '
        . 'host-c.channels.publish',
    'fanout sends to every other known host of the amos user once'
);
@fanout = ();
$fan_env->{'origin.host'} = 'host-b';
$code{'channels.publish'}->($fan_env);
ok( !@fanout, 'a forwarded copy is not routed again' );

##  startup sync : lane request, answers and one direct host fallback  ##
my @sync_timers;
$code{'channels.client.subscribe'} = sub {TRUE};
$code{'base.interval.next'}        = sub {0.75};
$code{'event.add_timer'}           = sub { push @sync_timers, $ARG[0]; {} };
@routes                            = ();
$code{'settings.after_init'}->();
my $sync_request
    = $code{'channels.envelope.decode'}->( $routes[0]{'call_args'}{'data'} );
my ($sync_id) = $sync_request->{'payload.data'} =~ m|^request = (\S+)$|m;
ok( $sync_request->{'payload.data'} =~ m|^event = settings-sync-request$|m
        and $sync_request->{'payload.data'} =~ m|^user = alice$|m
        and @sync_timers == 1
        and $sync_timers[0]{'after'} == 0.75
        and $sync_timers[0]{'handler'} eq 'settings.sync_fallback',
    'startup subscribes and sends one lane sync request with a bounded wait'
);

@routes = ();
$code{'settings.receive'}->(
    {   'channel.category' => 'settings',
        'origin.host'      => 'host-b',
        'payload.kind'     => 'inline',
        'payload.data'     => "event = settings-sync-request\nuser "
            . "= alice\nrequest = peer-request\n",
    }
);
my $sync_answer
    = $code{'channels.envelope.decode'}->( $routes[0]{'call_args'}{'data'} );
ok( $sync_answer->{'payload.data'} =~ m|^event = settings-sync-answer$|m
        and $sync_answer->{'payload.data'} =~ m|^request = peer-request$|m
        and $sync_answer->{'payload.data'} =~ m|^display\.hue = -?\d+ \d+$|m,
    'a present settings zenka answers a lane request with record revisions'
);

@routes = ();
my $unknown_answer = $code{'settings.receive'}->(
    {   'channel.category' => 'settings',
        'origin.host'      => 'host-b',
        'payload.kind'     => 'inline',
        'payload.data'     => "event = settings-sync-answer\nuser "
            . "= alice\nrequest = unknown\n",
    }
);
ok( !$unknown_answer && !@routes,
    'an unrelated answer neither requests nor publishes anything' );

@routes = ();
my $new_rev = $ntime + 1000;
my $answer
    = "event = settings-sync-answer\nuser = alice\n"
    . "request = $sync_id\ndisplay.hue = 42 $new_rev\n"
    . 'display.s = 0.2 '
    . ( $ntime - 1 ) . "\n";
$code{'settings.receive'}->(
    {   'channel.category' => 'settings',
        'origin.host'      => 'host-b',
        'payload.kind'     => 'inline',
        'payload.data'     => $answer,
    }
);
$record = $code{'settings.record'}->( 'get', 'alice' );
ok(         $record->{'display.hue'}[0] == 42
        and $record->{'display.hue'}[1] == $new_rev
        and @routes == 2
        and join(
        ' ',
        sort map {
            $code{'channels.envelope.decode'}
                ->( $ARG->{'call_args'}{'data'} )->{'event.id'}
        } @routes
        ) eq 'settings.alice.display.s settings.alice.display.scale',
    'newer answer keys apply while newer own keys publish once per key'
);
@routes = ();
$code{'settings.receive'}->(
    {   'channel.category' => 'settings',
        'origin.host'      => 'host-b',
        'payload.kind'     => 'inline',
        'payload.data'     => $answer,
    }
);
ok( !@routes, 'a repeated answer does not republish newer own values' );

my $sync_cmd_reply;
{
    local $call = { 'args' => '', 'session_id' => 2 };
    $sync_cmd_reply = $code{'settings.cmd.sync'}->();
}
ok( $sync_cmd_reply->{'mode'} eq 'size'
        and $sync_cmd_reply->{'data'} =~ m|^display\.hue = 42 $new_rev$|m,
    'the direct sync command returns native values and revisions'
);

@routes      = ();
@sync_timers = ();
$code{'settings.sync'}->(qw| request |);
@routes = ();
$code{'settings.sync_fallback'}->();
ok( @routes == 1
        and $routes[0]{'command'} eq 'host-b.settings.sync'
        and not exists $routes[0]{'call_args'}
        and $routes[0]{'reply'}{'handler'} eq 'settings.handler.sync',
    'a silent lane falls back to exactly one other owner host'
);
$code{'settings.handler.sync'}->(
    {   'cmd'  => 'SIZE',
        'data' => 'user = alice'
            . "\ndisplay.hue = 99 "
            . ( $new_rev + 1 ) . "\n",
    }
);
ok( $record->{'display.hue'}[0] == 99
        and $record->{'display.hue'}[1] == $new_rev + 1,
    'the direct fallback reply uses the same per-key revision rule'
);
@routes = ();
ok( !$code{'settings.sync_fallback'}->() && !@routes,
    'the one direct fallback is not repeated'
);

##  protocol-7-menu hue-set forward  ##
my @menu_routes;
$code{'protocol-7.route-send'} = sub { push @menu_routes, $ARG[0]; 1 };
$code{'base.ntime.b32'}        = sub {1};
$data{'protocol-7-menu'}{'menu-structure'} = {};
$code{'protocol-7-menu.hue-provider'}      = sub {TRUE};
$code{'protocol-7-menu.hue-changed'}       = sub {TRUE};
$code{'protocol-7-menu.style.update'}      = sub {TRUE};
$call  = { 'args' => 'hue 33', 'session_id' => 1 };
$reply = $code{'protocol-7-menu.cmd.hue-set'}->();
ok( $reply->{'mode'} eq 'true'
        and ( $files{'data/color-hue.p7'} // '' ) =~ m|user.alice.hue = 33|,
    'hue-set keeps its own store'
);
ok( @menu_routes == 1
        and $menu_routes[0]{'command'} eq 'v7-zenki.notify_online'
        and $menu_routes[0]{'call_args'}{'args'} eq 'settings',
    'hue-set asks whether the settings zenka runs, never starts it'
);
my $forward = $code{'protocol-7-menu.handler.settings-forward'};
my $params  = $menu_routes[0]{'reply'}{'params'};
@menu_routes = ();
$forward->(
    { 'cmd' => 'FALSE', 'data' => 'no matches found', 'params' => $params } );
ok( !@menu_routes, 'settings not running : hue-set stays local' );
$forward->( { 'cmd' => 'TRUE', 'data' => 'abc123', 'params' => $params } );
ok( @menu_routes == 1 and $menu_routes[0]{'command'} eq 'settings.get',
    'the first running settings contact reads before any hue forward'
);
@menu_routes = ();
$data{'protocol-7-menu'}{'style'}{'settings-active'} = TRUE;
$forward->( { 'cmd' => 'TRUE', 'data' => 'abc123', 'params' => $params } );
ok( @menu_routes == 1
        and $menu_routes[0]{'command'} eq 'settings.set'
        and $menu_routes[0]{'call_args'}{'args'} eq 'user=alice '
        . 'display.hue 33',
    'settings running : the change is forwarded with the resolved user'
);

##  real lane modules : a slider drag on the undrained local lane  ##
load_module($ARG)
    for qw| channels.lane.open channels.lane.close channels.lane.send
    channels.lane.enqueue channels.lane.chunk channels.lane.schedule channels.lane.pick
    channels.lane.segment.adapt channels.lane.drive_later |;
$code{'base.interval.next'} = sub {0.1};
$code{'event.add_timer'}    = sub { {} };
$code{'base.stream.push'}   = sub {FALSE};
delete $data{'channels'}{'lanes'};
my $flood_lane = $code{'channels.lane.open'}
    ->( { 'link' => 'local', 'category' => 'settings' } );
my %flood_status;

foreach my $step ( 1 .. 200 ) {
    my $flood_env = $code{'channels.envelope.new'}->(
        {   'channel'  => 'settings',
            'category' => 'settings',
            'event_id' => 'settings.alice.display.s',
            'revision' => $ntime + $step,
            'payload'  => "user = alice\n",
        }
    );
    my ($status) = $code{'channels.lane.send'}->( $flood_lane, $flood_env );
    $flood_status{$status}++;
}
ok( !$flood_status{'refused'}
        and !$flood_status{'fenced'}
        and @{ $flood_lane->{'queue'} } <= 2,
    'the real local settings lane takes 200 slider steps without refusing'
);
say 'lane status : ' . join ' ',
    map {"$ARG=$flood_status{$ARG}"} sort keys %flood_status;

say '';
say sprintf ':: %d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,,.,.,,,,,,,.,,,.,,,..,,,,.,,.,,,..,,..,.,.,..,,...,...,.,.,.,.,,..,,,,,,,,,
#M62HPQ6KQJVHRHD574F2ZTRFI2ZLOMXPQ7GJZ6ZJV46N4INPE5OJDM6DSPW6QMKW64HTPGMXBYJUY
#\\\|2NHMNETHQEOQNRPVDPYWUTWHMTMKYDC4E6I6EWLSSEKUFGYUTAI \ / AMOS7 \ YOURUM ::
#\[7]NC5PSHBIZILXPZ7ZEMAHCMTVXVX6E4R3CCECQ5HMGP46LENLK2CI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
