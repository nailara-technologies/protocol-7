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

## categorized channels phase 2 : real forwarding, envelope, lane receive and
## priority rhythm modules under the loader's pragmas. timers, sessions and
## remote routing are explicit stubs. live presence, popup and audible output
## need a live zenka and two hosts, as the report records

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
use YAML::XS                  ();
use AMOS7::Switch             ();

*main::encode_b32r = \&AMOS7::B32::encode_b32r;

our ( %data, %code, $ARG, @ARG, $call );
my ( $checks, $failed ) = ( 0, 0 );
$OUTPUT_AUTOFLUSH = 1;

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $checks++;
    $failed++ if not $cond;
    say $cond ? "ok   : $label" : "FAIL : $label";
}

sub slurp_src {
    my $path = File::Spec->catfile( $main::root_path, @ARG );
    open( my $fh, '<', $path ) or die "cannot read $path";
    local $RS = undef;
    return scalar <$fh>;
}

my @names = (
    qw| base.interval.next base.interval.rhythm.non-linear base.cfg_bool
        base.chk-sum.bmw.512.B32 base.base32.encode
        channels.forward.cfg_defaults channels.forward.submit
        channels.forward.run channels.forward.handler channels.forward.deliver
        channels.react channels.presence.current channels.hosts channels.publish
        channels.state.save channels.state.load
        channels.cmd.publish channels.cmd.ack channels.client.strm_open
        ticker.channel.publish ticker.channel.react ticker.cmd.read
        notify.channel.publish |,
    qw| channels.envelope.new channels.envelope.validate
        channels.envelope.encode channels.envelope.decode
        channels.lane.cfg_defaults channels.lane.category channels.lane.receive
        channels.lane.count |
);
foreach my $name (@names) {
    my $src = slurp_src( 'src', $name );
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;
    $code{$name}
        = eval "sub {\n#line 1 $name\n" . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
}

my $ntime = 1_000_000_000_000;
my ( @logs, @timers, @published, @sent, @write_args );
my $saved_text;
$code{'base.logs'} = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
$code{'base.log'}  = $code{'base.logs'};
$code{'base.s_warn'}
    = sub { push @logs, sprintf $ARG[0], @ARG[ 1 .. $#ARG ] };
$code{'base.ntime'}           = sub {$ntime};
$code{'base.ntime.b32'}       = sub { encode_b32r( sprintf '%d', $ntime ) };
$code{'base.prng.chars-anum'} = sub {
    join '', map { ( 'a' .. 'z' )[ int rand 26 ] } 1 .. $ARG[0];
};
$code{'base.perlmod.load'}   = sub { eval "require $ARG[0]; 1" };
$code{'base.perlmod.loaded'} = sub {1};
$code{'chk-sum.bmw.512.B32'} = $code{'base.chk-sum.bmw.512.B32'};
$code{'base32.encode'}       = $code{'base.base32.encode'};
$code{'event.add_timer'}     = sub { push @timers, $ARG[0]; return {} };
$data{'format'}{'yaml'}{'load_str_fn'} = \&YAML::XS::Load;
$data{'format'}{'yaml'}{'backend'}     = 'YAML::XS';
$data{'system'}{'node'}{'name'}        = 'host-a';
$code{'file.zenka_dir.write'}          = sub {
    @write_args = @ARG;
    $saved_text = ${ $ARG[1] };
    return 1;
};
$code{'file.zenka_dir.load'} = sub {
    return defined $saved_text ? \$saved_text : undef;
};

my $real_publish = $code{'channels.publish'};
$code{'channels.publish'} = sub {
    my $env = shift;
    push @published, $env;
    return $env->{'channel.name'} ne qw| failed |;
};

$code{'channels.lane.cfg_defaults'}->();
$code{'channels.forward.cfg_defaults'}->();

sub reset_state {
    @timers     = @published = @sent = @write_args = ();
    $saved_text = undef;
    $data{'channels'}{'forward'}{'events'}  = {};
    $data{'channels'}{'forward'}{'pending'} = {};
    $data{'channels'}{'forward'}{'done'}    = {};
    $data{'channels'}{'forward'}{'failed'}  = {};
    $data{'channels'}{'reactions'}          = {};
    $data{'channels'}{'presence'}           = {};
    $data{'channels'}{'state'}{'loaded'}    = TRUE;
    $data{'channels'}{'state'}{'loading'}   = FALSE;
    $data{'channels'}{'cfg'}{'owner'}       = '';
    $data{'system'}{'node'}{'name'}         = 'host-a';
}

sub event {
    my %arg = @_;
    return $code{'channels.envelope.new'}->(
        {   'channel'      => $arg{'channel'}  // 'ticker',
            'category'     => $arg{'channel'}  // 'ticker',
            'event_id'     => $arg{'id'}       // 'event-1',
            'revision'     => $arg{'revision'} // 0,
            'priority'     => $arg{'priority'} // 4,
            'classes'      => $arg{'classes'}  // [qw| ordinary |],
            'payload'      => $arg{'payload'}  // 'visible text',
            'deadline'     => $arg{'deadline'},
            'state'        => $arg{'state'},
            'forward_path' => $arg{'path'} // [],
        }
    );
}

sub run_all {
    my @run = @timers;
    @timers = ();
    return map { $code{'channels.forward.run'}->( $ARG->{'data'} ) } @run;
}

######################################################################
say '## priority rhythms and unreacted delivery';
reset_state();
my $e     = event();
my $armed = $code{'channels.forward.submit'}->($e);
ok join( ',', @$armed ) eq 'ticker-speech', 'ticker rule armed';
ok @timers == 1,                            'one ticker forwarding timer';
my $delay = $timers[0]{'after'};
ok $delay
    == $data{'channels'}{'forward'}{'pending'}{'event-1'}{'ticker-speech'}
    {'delay'}, 'timer uses the named rhythm result';
ok !@published, 'nothing forwards before its deadline';
my ($result) = run_all();
ok $result eq 'forwarded', 'unreacted ticker event forwarded';
ok @published == 1
    && $published[0]{'channel.name'} eq 'speech'
    && $published[0]{'channel.category'} eq 'speech',
    'ticker reached the speech channel';
ok $published[0]{'event.id'} eq 'event-1'
    && $published[0]{'priority'} == 4
    && $published[0]{'payload.data'} eq 'visible text'
    && $published[0]{'content.classes'}[0] eq 'ordinary',
    'identity priority payload and classes preserved';
ok $published[0]{'forward.path'}[-1] eq 'speech@host-a',
    'destination hop recorded';

reset_state();
$e     = event( 'channel' => 'notify', 'id' => 'notice-1' );
$armed = $code{'channels.forward.submit'}->($e);
ok join( ',', @$armed ) eq 'notify-speech,notify-ticker',
    'notify arms ticker and speech independently';
run_all();
ok scalar(@published) == 2
    && ( grep { $ARG->{'channel.name'} eq 'speech' } @published )
    && ( grep { $ARG->{'channel.name'} eq 'ticker' } @published ),
    'both notify destinations accepted one event identity';
my ($ticker_copy) = grep { $ARG->{'channel.name'} eq 'ticker' } @published;
$code{'channels.forward.submit'}->($ticker_copy);
my @dedupe = run_all();
ok $dedupe[0] eq 'deduped'
    && scalar( grep { $ARG->{'channel.name'} eq 'speech' } @published ) == 1,
    'direct and indirect speech paths dedupe';
ok $ticker_copy->{'event.id'} eq 'notice-1',
    'indirect path retains the source event id';

######################################################################
say '## reactions skips expiry resolution and replacement';
foreach my $kind (qw| read dismissed heard |) {
    reset_state();
    $e = event( 'id' => "react-$kind" );
    $code{'channels.forward.submit'}->($e);
    my $r
        = $code{'channels.react'}->(
        { 'key' => $e->{'reaction.key'}, 'kind' => $kind, 'context' => 'ui' }
        );
    ok $r->{'revision'} == 1, "$kind increments reaction revision";
    ($result) = run_all();
    ok $result eq 'cancelled' && !@published, "$kind cancels delayed speech";
}

reset_state();
$e = event( 'id' => 'race' );
$code{'channels.forward.submit'}->($e);
my $pending
    = $data{'channels'}{'forward'}{'pending'}{'race'}{'ticker-speech'};
$code{'channels.react'}->( { 'key' => 'race', 'kind' => 'read' } );
$data{'channels'}{'forward'}{'pending'}{'race'}{'ticker-speech'} = $pending;
($result) = run_all();
ok $result eq 'reacted' && !@published,
    'deadline reaction revision compare wins a concurrent race';

reset_state();
$code{'channels.react'}
    ->( { 'key' => 'history', 'kind' => 'heard', 'context' => 'speech' } );
$code{'channels.react'}
    ->( { 'key' => 'history', 'kind' => 'read', 'context' => 'speech' } );
ok $data{'channels'}{'reactions'}{'history'}{'revision'} == 2
    && $data{'channels'}{'reactions'}{'history'}{'contexts'}{'speech'}{'kind'}
    eq 'heard',
    'later visual reaction does not erase completed listening history';

reset_state();
$code{'channels.forward.submit'}
    ->( event( 'id' => 'ad', 'classes' => [qw| ordinary ad |] ) );
ok !@timers && defined $data{'channels'}{'forward'}{'events'}{'ad'},
    'skipped class stays in source history without forwarding';
$code{'channels.forward.submit'}
    ->( event( 'id' => 'plug', 'classes' => [qw| plug |] ) );
ok !@timers, 'plug class skipped before any render request';

reset_state();
$e = event( 'id' => 'expired', 'deadline' => $ntime );
$code{'channels.forward.submit'}->($e);
($result) = run_all();
ok $result eq 'expired' && !@published, 'deadline recheck refuses expiry';

reset_state();
$code{'channels.forward.submit'}
    ->( event( 'id' => 'resolved', 'state' => 'resolved' ) );
ok !@timers
    && $data{'channels'}{'reactions'}{'resolved'}{'kind'} eq 'resolved',
    'resolved revision never schedules forwarding';

reset_state();
$code{'channels.forward.submit'}
    ->( event( 'id' => 'replace', 'revision' => 0 ) );
my $old_timer = $timers[0];
$code{'channels.forward.submit'}
    ->( event( 'id' => 'replace', 'revision' => 1 ) );
ok @timers == 2, 'replacement revision has one new pending schedule';
my $new_timer = $timers[1];
my @r         = ( $code{'channels.forward.run'}->( $old_timer->{'data'} ) );
push @r, $code{'channels.forward.run'}->( $new_timer->{'data'} );
@timers = ();
ok $r[0] eq 'superseded' && $r[1] eq 'forwarded',
    'old revision loses and replacement forwards once';
ok $published[0]{'event.id'} eq 'replace'
    && $published[0]{'event.revision'} == 1,
    'replacement retains identity';

reset_state();
$code{'channels.forward.submit'}->( event( 'id' => 'cancel' ) );
$code{'channels.forward.submit'}
    ->( event( 'id' => 'cancel', 'revision' => 1, 'state' => 'resolved' ) );
($result) = run_all();
ok $result eq 'cancelled' && !@published,
    'later source resolution cancels pending forwarding';

######################################################################
say '## high low and disabled priority policy';
foreach my $case ( [ 8, 'high' ], [ 4, 'normal' ], [ 1, 'low' ] ) {
    reset_state();
    $code{'channels.forward.submit'}
        ->( event( 'id' => "prio-$case->[0]", 'priority' => $case->[0] ) );
    my $p = $data{'channels'}{'forward'}{'pending'}{"prio-$case->[0]"}
        {'ticker-speech'};
    my $type = $data{'base'}{'interval'}{'cfg'}{'type'};
    my $name = "channels-forward-$case->[1]";
    ok defined $p && $p->{'state'}{'type'} eq $name,
        "priority $case->[0] selects $case->[1] rhythm";
    ok defined $type->{$name}{'start'} && $p->{'delay'} > 0,
        "$case->[1] delay comes from base.interval.next";
}
reset_state();
$data{'channels'}{'cfg'}{'forward'}{'ticker-speech'}{'enabled'}{'low'} = 0;
$code{'channels.forward.submit'}->( event( 'priority' => 1 ) );
ok !@timers, 'low priority can disable forwarding';
$data{'channels'}{'cfg'}{'forward'}{'ticker-speech'}{'enabled'}{'low'} = 1;
reset_state();
$code{'channels.forward.submit'}->( event() );
$data{'channels'}{'cfg'}{'forward'}{'ticker-speech'}{'enabled'}{'normal'} = 0;
($result) = run_all();
ok $result eq 'disabled' && !@published,
    'deadline recheck honors newly disabled category policy';
$data{'channels'}{'cfg'}{'forward'}{'ticker-speech'}{'enabled'}{'normal'} = 1;

######################################################################
say '## cycles destination failure and presence selection';
reset_state();
$code{'channels.forward.submit'}
    ->( event( 'channel' => 'notify', 'path' => [qw| speech@host-a |] ) );
my @cycle = run_all();
ok( ( grep { $ARG eq 'failed' } @cycle )
        && ( grep { $ARG eq 'forwarded' } @cycle ),
    'one cyclic destination does not block the other'
);
ok scalar(@published) == 1 && $published[0]{'channel.name'} eq 'ticker',
    'cycle refused without withdrawing visual delivery';

reset_state();
my $old_publish = $code{'channels.publish'};
$code{'channels.publish'} = sub {
    my $env = shift;
    return FALSE if $env->{'channel.name'} eq 'speech';
    push @published, $env;
    return TRUE;
};
$code{'channels.forward.submit'}->( event( 'channel' => 'notify' ) );
run_all();
ok @published == 1 && $published[0]{'channel.name'} eq 'ticker',
    'speech failure leaves ticker delivery intact';
ok $data{'channels'}{'forward'}{'failed'}{'event-1'}{'speech'} == 0,
    'failure recorded only for its destination';
$code{'channels.publish'} = $old_publish;

reset_state();
$data{'channels'}{'cfg'}{'owner'} = 'owner-a';
$data{'channels'}{'presence'}{'owner-a'}
    = { 'host-b' => { 'state' => 'present', 'ntime' => $ntime } };
$code{'channels.forward.submit'}->( event() );
($result) = run_all();
ok $result eq 'elsewhere' && !@published,
    'non-present host does not create a duplicate presentation';
reset_state();
$data{'channels'}{'cfg'}{'owner'} = 'owner-a';
$data{'channels'}{'presence'}{'owner-a'}
    = { 'host-a' => { 'state' => 'present', 'ntime' => $ntime } };
$code{'channels.forward.submit'}->( event() );
($result) = run_all();
ok $result eq 'forwarded', 'present owner host forwards';

######################################################################
say '## ticker feed and notify publishers use common envelopes';
reset_state();
my @client_events;
$code{'channels.client.publish'}
    = sub { push @client_events, $ARG[0]; return 1 };
$code{'ticker.channel.publish'}
    ->( { 'key' => 'feed', 'text' => 'feed sentence', 'priority' => 4 } );
ok @client_events == 1
    && $client_events[0]{'channel'} eq 'ticker'
    && $client_events[0]{'category'} eq 'ticker'
    && $client_events[0]{'event_id'} eq 'ticker.feed',
    'feed ticker uses the ordinary ticker rule';
ok join( ',', @{ $client_events[0]{'classes'} } ) eq 'ordinary',
    'feed needs no feed-specific speech class or renderer';
$code{'ticker.channel.publish'}
    ->( { 'key' => 'feed', 'state' => 'resolved' } );
ok $client_events[1]{'state'} eq 'resolved'
    && $client_events[1]{'event_id'} eq 'ticker.feed',
    'ticker resolution keeps the same identity';

$code{'notify.channel.publish'}
    ->( { 'title' => 'title', 'text' => 'notice', 'level' => 'warn' } );
ok @client_events == 3
    && $client_events[2]{'channel'} eq 'notify'
    && $client_events[2]{'priority'} == 8,
    'notify publisher uses its own channel and priority';
ok $client_events[2]{'payload'} eq "title\nnotice",
    'notify payload preserves popup text';

my @reactions;
$code{'channels.client.react'} = sub { push @reactions, $ARG[0]; return 1 };
$data{'ticker'}{'channel'}{'active'} = { 'ticker.feed' => 'feed' };
$code{'ticker.channel.react'}->('dismissed');
ok @reactions == 1
    && $reactions[0]{'key'} eq 'ticker.feed'
    && $reactions[0]{'kind'} eq 'dismissed',
    'ticker dismissal is an event-keyed reaction';
my $read_calls = 0;
$code{'custom.read'}                   = sub { $read_calls++; return 1 };
$data{'ticker'}{'cfg'}{'read_handler'} = 'custom.read';
$call                                  = { 'args' => 'ticker.feed' };
my $reply = $code{'ticker.cmd.read'}->();
ok $read_calls == 1 && $reply->{'mode'} eq 'true',
    'explicit read marker is pluggable';

######################################################################
say '## per-host presence and native state restoration';
reset_state();
$data{'channels'}{'cfg'}{'hosts'} = 'host-a host-b';
ok join( ',', $code{'channels.hosts'}->() ) eq 'host-a,host-b',
    'native space-separated host configuration parsed';
$data{'channels'}{'cfg'}{'hosts'} = [qw| host-b |];
ok join( ',', $code{'channels.hosts'}->() ) eq 'host-b',
    'native host list configuration parsed';
$data{'channels'}{'presence'}{'owner-a'} = {
    'host-a' => { 'state' => 'present', 'ntime' => $ntime - 42 },
    'host-b' => { 'state' => 'gone',    'ntime' => $ntime },
};
ok $code{'channels.presence.current'}->('owner-a') eq 'host-a',
    'gone on one host does not erase another present host';
$data{'channels'}{'presence'}{'owner-a'}{'host-b'}
    = { 'state' => 'present', 'ntime' => $ntime + 42 };
ok $code{'channels.presence.current'}->('owner-a') eq 'host-b',
    'latest present host snapshot wins';

reset_state();
$code{'channels.forward.submit'}->( event( 'id' => 'stored-done' ) );
run_all();
$code{'channels.forward.submit'}->( event( 'id' => 'stored-pending' ) );
ok $write_args[3] == 0600, 'forwarding state uses owner-only file mode';
$data{'channels'}{'forward'}{'events'}  = {};
$data{'channels'}{'forward'}{'pending'} = {};
$data{'channels'}{'forward'}{'done'}    = {};
@timers                                 = @published = ();
$data{'channels'}{'state'}{'loaded'}    = FALSE;
$code{'channels.state.load'}->();
ok defined $data{'channels'}{'forward'}{'events'}{'stored-pending'},
    'native state restores the source envelope';
ok $data{'channels'}{'forward'}{'done'}{'stored-done'}{'speech'} == 0,
    'destination dedupe survives reload';
ok @timers == 1
    && $timers[0]{'data'}{'id'} eq 'stored-pending'
    && $timers[0]{'after'} > 0,
    'pending event rearms through base.interval.next [ '
    . scalar(@timers) . ' '
    . ( $timers[0]{'data'}{'id'} // 'none' ) . ' '
    . ( $timers[0]{'after'} // 'none' ) . ' ]';
run_all();
ok @published == 1 && $published[0]{'event.id'} eq 'stored-pending',
    'reload does not duplicate a completed destination';

reset_state();
$e = event( 'id' => 'stored-reaction' );
$code{'channels.forward.submit'}->($e);
$code{'channels.react'}
    ->( { 'key' => 'stored-reaction', 'kind' => 'read', 'context' => 'ui' } );
$data{'channels'}{'forward'}{'events'}  = {};
$data{'channels'}{'forward'}{'pending'} = {};
$data{'channels'}{'reactions'}          = {};
@timers                                 = ();
$data{'channels'}{'state'}{'loaded'}    = FALSE;
$code{'channels.state.load'}->();
ok $data{'channels'}{'reactions'}{'stored-reaction'}{'kind'} eq 'read'
    && $data{'channels'}{'reactions'}{'stored-reaction'}{'contexts'}{'ui'}
    {'kind'} eq 'read',
    'reaction revision and owner context survive reload';
$code{'channels.forward.submit'}->($e);
ok !@timers, 'restored reaction suppresses a new forwarding timer';

######################################################################
say '## categorized client reassembly and acknowledgement';
reset_state();
my $watcher;
$code{'strm.local.register'} = sub { $watcher = $ARG[1]; return TRUE };
@sent = ();
$code{'protocol-7.command.send.local'}
    = sub { push @sent, $ARG[0]; return 1 };
my @received;
$code{'test.receive'} = sub { push @received, $ARG[0] };
$e = event( 'channel' => 'notify', 'id' => 'wire-1' );
my $bytes  = $code{'channels.envelope.encode'}->($e);
my $packet = sprintf "L2 notify 1 0/%d\n%s", length($bytes), $bytes;
$reply = $code{'channels.client.strm_open'}->(
    {   'cmd'    => 'STRM',
        'args'   => 'open',
        'sid'    => 42,
        'cmd_id' => 77,
        'params' => { 'category' => 'notify', 'on_event' => 'test.receive' },
    }
);
ok $reply == TRUE && defined $watcher,
    'client registered a real lane consumer';
$watcher->{'watcher'}->( { 'buf' => $packet } );
ok @received == 1 && $received[0]{'event.id'} eq 'wire-1',
    'client reassembled and decoded the event';
ok @sent == 1
    && $sent[0]{'command'} eq 'cube.channels.ack'
    && $sent[0]{'call_args'}{'args'} eq 'notify ' . length($packet),
    'client acknowledged exactly the received packet bytes';
my @ack_args;
$code{'channels.lane.ack'} = sub { push @ack_args, @ARG; return 0 };
$data{'channels'}{'event_subscriptions'}{'42:999:notify'} = {
    'session'  => 42,
    'category' => 'notify',
    'lane'     => {},
};
$call  = { 'session_id' => 42, 'args' => 'notify 123' };
$reply = $code{'channels.cmd.ack'}->();
ok $reply->{'mode'} eq 'true' && $ack_args[1] == 123,
    'ack survives a cube command-id rewrite';

######################################################################
say '## host-a notice reaches an eligible host-b subscriber';
reset_state();
$code{'channels.publish'} = $real_publish;
my @local_lanes;
$code{'channels.lane.open'} = sub {
    my $lane = { 'arg' => $ARG[0], 'events' => [] };
    push @local_lanes, $lane;
    return $lane;
};
$code{'channels.lane.send'} = sub {
    push @{ $ARG[0]{'events'} }, $ARG[1];
    return qw| queued |;
};
@sent                             = ();
$code{'protocol-7.route-send'}    = sub { push @sent, $ARG[0]; return 1 };
$data{'channels'}{'cfg'}{'owner'} = 'owner-a';
$data{'channels'}{'presence'}{'owner-a'}
    = { 'host-b' => { 'state' => 'present', 'ntime' => $ntime } };
$data{'channels'}{'cfg'}{'host_command'}{'host-b'} = 'host-b.channels';
$e = event( 'channel' => 'notify', 'id' => 'remote-notice' );
ok $real_publish->($e) == TRUE, 'host-a retained the notification';
ok @sent == 1 && $sent[0]{'command'} eq 'host-b.channels.publish',
    'existing authenticated channel routing selected host-b';
my $remote_body = $sent[0]{'call_args'}{'data'};

$data{'system'}{'node'}{'name'} = 'host-b';
@sent = ();
my $subscriber = { 'arg' => {}, 'events' => [] };
$data{'channels'}{'event_subscriptions'}{'7:9:notify'} = {
    'session'  => 7,
    'command'  => 9,
    'category' => 'notify',
    'channel'  => 'notify',
    'owner'    => 'owner-a',
    'host'     => 'host-b',
    'present'  => TRUE,
    'lane'     => $subscriber,
};
$call  = { 'data' => $remote_body };
$reply = $code{'channels.cmd.publish'}->();
ok $reply->{'mode'} eq 'true' && $reply->{'data'} eq 'remote-notice',
    'host-b accepted the same event identity';
ok @{ $subscriber->{'events'} } == 1
    && $subscriber->{'events'}[0]{'payload.data'} eq 'visible text',
    'eligible host-b notify lane received the visual event';
ok !@sent, 'remote publication does not ping-pong to its origin';
ok $data{'channels'}{'forward'}{'events'}{'remote-notice'}{'event.id'}
    eq 'remote-notice',
    'host-b evaluates the same generic forwarding rules';

say "\n$checks checks, $failed failed";
exit( $failed ? 1 : 0 );

#,,.,,.,,,.,,,..,,,,.,...,,.,,...,...,,.,,.,,,..,,...,...,...,...,...,,.,,,.,,
#Y4AZLAD6FNOYUVX4NRFWYS2LICEANJ3YGJRXIT3FZGQM5W4ODC752EA74NE45ICYJLB4FUHJT6RSI
#\\\|VSSCBDQZ7KCTOGQU5AJXGB7L5VITAFA7S226SIDYWWB6NPH5FHT \ / AMOS7 \ YOURUM ::
#\[7]ZRDEPKYQPTRTLRDDCD345HKWZ2X4YNIZK4H6HGML5BE26GWOGEDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
