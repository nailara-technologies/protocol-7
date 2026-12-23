#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;
use open qw| :encoding(UTF-8) |;    ## the loader's pragma for every open ##
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;

## categorized channels phase 1 : envelopes, independent lanes, smooth segment
## sizing. the real channels.lane.* \ channels.envelope.* modules, the real
## base.stream.open \ push \ close \ gate, the real  base.interval.next with
## its non-linear rhythm and the real BMW sums run under the loader's pragmas.
## stubs : the cube session
## [ a plain session hash whose output buffer the test drains by hand ], the
## clock [ ntime moved by hand ], logs. what only a live zenka shows : see the
## report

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

## the real modules ##
my @names = (
    qw| base.interval.next base.interval.rhythm.non-linear base.cfg_bool
        base.chk-sum.bmw.512.B32 base.base32.encode
        base.stream.open base.stream.push base.stream.close
        base.stream.gate base.stream.record_emission
        channels.util.yaml_encode channels.util.yaml_decode
        format.yaml.load_str channels.cmd.update channels.publish
        channels.cmd.subscribe-lane channels.cmd.lane-stats
        channels.cmd.lane-wait |
);
{
    opendir( my $dh, File::Spec->catdir( $main::root_path, 'src' ) ) or die;
    push @names, sort grep {m{\Achannels\.(?:lane|envelope)\.}} readdir $dh;
}
foreach my $name (@names) {
    my $src = slurp_src( 'src', $name );
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;
    $code{$name}
        = eval "sub {\n#line 1 $name\n" . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
}

## stubs : what the zenka runtime gives ##
my $ntime = 1_000_000_000_000;    ## fake clock, 4200 per second ##
my ( @logs, @timers, @cmd_replies );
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
$code{'chk-sum.bmw.512.B32'} = $code{'base.chk-sum.bmw.512.B32'};
$code{'base32.encode'}       = $code{'base.base32.encode'};
$code{'event.add_timer'}     = sub {
    my $watcher = bless {}, 'StubTimer';
    $ARG[0]{'watcher'} = $watcher;
    push @timers, $ARG[0];
    return $watcher;
};
$code{'base.callback.cmd_reply'}       = sub { push @cmd_replies, [@ARG] };
$code{'channels.forward.submit'}       = sub {TRUE};
$code{'channels.handler.data_change'}  = sub {0};
$data{'format'}{'yaml'}{'load_str_fn'} = \&YAML::XS::Load;
$data{'format'}{'yaml'}{'backend'}     = 'YAML::XS';
$data{'system'}{'node'}{'name'}        = 'host-a';
$data{'channels'}{'cfg'}{'forward'}    = {};
$data{'channels'}{'cfg'}{'owner'}      = '';

{

    package StubTimer;
    sub cancel { $_[0]{'cancelled'} = 1 }

    package StubTimerEvent;
    sub w    {shift}
    sub data { $_[0]{'data'} }
}

$code{'channels.lane.cfg_defaults'}->();
my $sid = 7;
$data{'session'}{$sid} = { 'buffer' => { 'output' => '' }, 'streams' => {} };

my @categories = qw| input control grants ticker notify speech clipboard
    audio frames recording replay legacy-state |;
my %cmd_id;
@cmd_id{@categories} = ( 101 .. 112 );

sub open_link {
    my $link = shift;
    delete $data{'channels'}{'lanes'}{$link};
    $data{'session'}{$sid}{'buffer'}{'output'} = '';
    $data{'session'}{$sid}{'streams'} = {};
    delete $data{'session'}{$sid}{'stream_cancelled'};
    my %lane;
    foreach my $c (@categories) {
        $lane{$c} = $code{'channels.lane.open'}->(
            {   'link'     => $link,
                'category' => $c,
                'sid'      => $sid,
                'cmd_id'   => $cmd_id{$c},
            }
        );
    }
    $data{'session'}{$sid}{'buffer'}{'output'} = '';    ## open frames ##
    return \%lane;
}

sub env_for {
    my ( $category, $bytes, %more ) = @ARG;
    return $code{'channels.envelope.new'}->(
        {   'channel'  => "test.$category",
            'category' => $category,
            'payload'  => 'x' x $bytes,
            %more
        }
    );
}

## frames on the wire : [ cmd_id, total frame bytes, chunk ] in order ##
my %category_of = reverse %cmd_id;

sub drain {
    my $out    = \$data{'session'}{$sid}{'buffer'}{'output'};
    my @frames = ();
    while ( length $$out ) {
        last if $$out !~ m{\A\((\d+)\)STRM (\d+)\n}s;
        my ( $id, $len ) = ( $1, $2 );
        my $head = length "($id)STRM $len\n";
        push @frames,
            [
            $category_of{$id} // $id,
            $head + $len,
            substr( $$out, $head, $len )
            ];
        substr( $$out, 0, $head + $len, '' );
    }
    return \@frames;
}

sub ack_all {
    my $lanes = shift;
    $code{'channels.lane.ack'}->( $ARG, $ARG->{'inflight'} )
        foreach values $lanes->%*;
}

######################################################################
say '## native envelope round trips';

my $env = $code{'channels.envelope.new'}->(
    {   'channel'        => 'ticker',
        'category'       => 'ticker',
        'payload'        => "zwei, [drei]\nvier % ünd fünf\r",
        'classes'        => [ qw| ordinary plug |, 'a,b' ],
        'forward_path'   => [qw| notify@host-a ticker@host-b |],
        'epoch'          => 13,
        'sequence'       => 4,
        'priority'       => 7,
        'deadline'       => $ntime + 4200 * 60,
        'origin_context' => 'session-a',
    }
);
ok defined $env, 'envelope built';
my $bytes = $code{'channels.envelope.encode'}->($env);
ok defined $bytes
    && $bytes =~ m{\Aenvelope\.version = 1\n.*\nsum = [A-Z0-9]+\n\z}s,
    'encoded as native lines with a BMW sum';
ok $bytes !~ m{\{|":}, 'no json in the record';
my $back = $code{'channels.envelope.decode'}->($bytes);
ok defined $back, 'decoded';
ok join(
    '|',
    map {
        "$ARG="
            . (
            ref $env->{$ARG} ? join( ',', $env->{$ARG}->@* ) : $env->{$ARG} )
    } sort keys $env->%*
) eq join(
    '|',
    map {
        "$ARG="
            . (
            ref $back->{$ARG}
            ? join( ',', $back->{$ARG}->@* )
            : $back->{$ARG}
            )
    } sort keys $back->%*
    ),
    'every field round trips';
ok $back->{'content.classes'}[2] eq 'a,b'
    && scalar $back->{'content.classes'}->@* == 3,
    'ordered class list keeps separators';
ok $back->{'payload.data'} eq $env->{'payload.data'},
    'payload text with escapes and utf8';
ok $back->{'epoch'} == 13 && $back->{'event.id'} eq $env->{'event.id'},
    'epoch and event identity preserved';
my $tampered = $bytes;
$tampered =~ s|priority = 7|priority = 9|;
ok !defined $code{'channels.envelope.decode'}->($tampered),
    'tampered record refused';

my $ref_env = $code{'channels.envelope.new'}->(
    {   'channel'         => 'speech',
        'category'        => 'speech',
        'reference'       => 'speech-render:voice-a:ABC',
        'reference_bytes' => 48213,
        'reference_sum'   => 'QWERTY234',
        'classes'         => [qw| ordinary |],
    }
);
my $ref_back = $code{'channels.envelope.decode'}
    ->( $code{'channels.envelope.encode'}->($ref_env) );
ok $ref_back
    && $ref_back->{'payload.kind'} eq 'reference'
    && $ref_back->{'payload.ref'} eq 'speech-render:voice-a:ABC'
    && $ref_back->{'payload.bytes'} == 48213, 'typed reference round trips';
ok !
    defined $code{'channels.envelope.new'}
    ->( { 'channel' => 'x', 'category' => 'no-such' } ),
    'unknown category refused';
ok !
    defined $code{'channels.envelope.new'}
    ->( { 'channel' => 'x', 'category' => 'speech', 'reference' => 'r' } ),
    'reference without byte count \ sum refused';

## through a lane : chunked, reassembled ##
my $lanes = open_link('round');
my $big   = env_for( 'ticker', 30000, 'classes' => [qw| ordinary ad |] );
$code{'channels.lane.enqueue'}->( $lanes->{'ticker'}, $big );
$code{'channels.lane.schedule'}->( 'round', { 'now' => $ntime } );
my $frames = drain();
ok scalar(@$frames) > 1, 'large ticker event went as several packets';
my ( %rx, $got );

foreach my $f (@$frames) {
    my $e = $code{'channels.lane.receive'}->( \%rx, $f->[2] );
    $got = $e if $e;
}
ok $got
    && $got->{'event.id'} eq $big->{'event.id'}
    && $got->{'content.classes'}[1] eq 'ad', 'receiver reassembles the event';

######################################################################
say '## legacy whole-value updates';

my $legacy_value
    = { 'state' => 'on', 'list' => [ 1, 2, 3 ], 'name' => 'grün' };
my $legacy
    = $code{'channels.envelope.legacy'}->( 'status.host-a', $legacy_value );
ok $legacy && $legacy->{'channel.category'} eq 'legacy-state',
    'legacy adapter assigns legacy-state';
my $legacy_back
    = $code{'channels.envelope.legacy_value'}
    ->( $code{'channels.envelope.decode'}
        ->( $code{'channels.envelope.encode'}->($legacy) ) );
ok $legacy_back
    && $legacy_back->{'name'} eq 'grün'
    && join( ',', $legacy_back->{'list'}->@* ) eq '1,2,3'
    && scalar keys $legacy_back->%* == 3, 'whole value survives the envelope';

$data{'channels'}{$ARG} = {}
    foreach qw| data subscriptions timestamps all_channels |;
delete $data{'channels'}{'lanes'}{'local'};
foreach my $round ( 1 .. 3 ) {
    $ntime += 4200;
    local $call = { 'args' => "status.host-a { state: s$round, n: $round }" };
    my $reply = $code{'channels.cmd.update'}->();
    ok $reply->{'mode'} eq 'true', "update $round replies true as before";
}
ok $data{'channels'}{'data'}{'status.host-a'}{'state'} eq 's3',
    'channel data holds the whole latest value';
my $legacy_lane = $data{'channels'}{'lanes'}{'local'}{'legacy-state'};
ok $legacy_lane && scalar $legacy_lane->{'queue'}->@* == 1,
    'legacy lane keeps one superseding item per channel';
{
    local $call = { 'args' => 'bad|path x: 1' };
    ok $code{'channels.cmd.update'}->()->{'mode'} eq 'false',
        'invalid path still refused';
}

######################################################################
say '## saturated bulk lanes do not delay interactive lanes';

$lanes = open_link('sat');
my %bulk_status;
foreach my $c (qw| frames recording replay |) {
    foreach my $i ( 1 .. 400 ) {
        my ($status) = $code{'channels.lane.enqueue'}->(
            $lanes->{$c}, env_for( $c, 50000, 'event_id' => "$c-$i" ), $ntime
        );
        $bulk_status{$c}{$status}++;
    }
}
ok $bulk_status{'recording'}{'refused'} && $bulk_status{'replay'}{'refused'},
    'recording \ replay queues refuse when full [ backpressure ]';
ok $bulk_status{'frames'}{'queued'} == 400
    && $lanes->{'frames'}{'stats'}{'dropped'} > 0,
    'frames queue yields old work to new [ supersede ]';
foreach my $c (qw| frames recording replay |) {
    my $l = $lanes->{$c};
    ok scalar( $l->{'queue'}->@* ) <= $l->{'contract'}{'queue_items'}
        && $l->{'queue_bytes'} <= $l->{'contract'}{'queue_bytes'},
        "$c queue bounded";
}
## bulk fills the link first, nothing drains : the buffer stays full ##
$code{'channels.lane.schedule'}->( 'sat', { 'now' => $ntime } );
my $shared_part = $data{'channels'}{'cfg'}{'link'}{'unsent_cap'}
    - $data{'channels'}{'cfg'}{'link'}{'reserve'};
my $queued_bulk = length $data{'session'}{$sid}{'buffer'}{'output'};
ok $queued_bulk > 0 && $queued_bulk <= $shared_part,
    "bulk holds only the shared part of the link [ $queued_bulk bytes ]";
$ntime += 420;
my @urgent = qw| input control grants ticker notify speech |;
$code{'channels.lane.send'}->( $lanes->{$ARG}, env_for( $ARG, 200 ), $ntime )
    foreach @urgent;
$frames = drain();
my ( %pos, %ahead );
my $run = 0;

foreach my $i ( 0 .. $#$frames ) {
    $pos{ $frames->[$i][0] }   //= $i;
    $ahead{ $frames->[$i][0] } //= $run;
    $run += $frames->[$i][1];
}
foreach my $c (qw| input control grants |) {
    ok defined $ahead{$c} && $ahead{$c} <= $shared_part,
        "$c goes into the full buffer at once, behind "
        . "$ahead{$c} bytes of bulk [ <= $shared_part, undrained ]";
}
## the link drains once : shared interactive lanes go in that round ##
$code{'channels.lane.schedule'}->( 'sat', { 'now' => $ntime } );
my $second = drain();
foreach my $c (qw| ticker notify speech |) {
    my ($i) = grep { $second->[$ARG][0] eq $c } 0 .. $#$second;
    my $before = 0;
    $before += $second->[$ARG][1] foreach 0 .. ( $i // 0 ) - 1;
    ok( ( defined $pos{$c} or defined $i ),
        "$c delivered within one drain with bulk saturated" );
    ok( ( defined $pos{$c} or $before <= 62464 ),
        "$c behind at most one capped bulk "
            . "packet after the drain [ $before bytes ]"
    );
}

## aged bulk : the starvation guard sends one packet ahead, never more ##
$lanes = open_link('aged');
foreach my $c (qw| frames recording replay audio clipboard |) {
    $code{'channels.lane.enqueue'}
        ->( $lanes->{$c}, env_for( $c, 40000 ), $ntime )
        foreach 1 .. 4;
}
$ntime += 4200 * 5;
$code{'channels.lane.enqueue'}
    ->( $lanes->{'input'}, env_for( 'input', 80 ), $ntime );
$code{'channels.lane.schedule'}->( 'aged', { 'now' => $ntime } );
$frames = drain();
my $aged_ahead = 0;
foreach my $f (@$frames) {
    last if $f->[0] eq 'input';
    $aged_ahead += $f->[1];
}
ok $aged_ahead <= 62464, "after 5 s of backlog input waits behind at most "
    . "one starved packet [ $aged_ahead bytes ]";

######################################################################
say '## packet caps, slow consumers, stalls';

$lanes = open_link('caps');
my %max_frame;
foreach my $c (@categories) {
    ## the largest segment the controller may choose : packets near the cap ##
    $lanes->{$c}{'ctl'}{'size'} = $lanes->{$c}{'contract'}{'seg_max'};
    foreach my $size ( 1, 777, 5000, 70000 ) {
        $code{'channels.lane.enqueue'}
            ->( $lanes->{$c}, env_for( $c, $size ), $ntime );
    }
}
foreach ( 1 .. 60 ) {
    $code{'channels.lane.schedule'}->( 'caps', { 'now' => $ntime } );
    foreach my $f ( @{ drain() } ) {
        $max_frame{ $f->[0] } = $f->[1]
            if $f->[1] > ( $max_frame{ $f->[0] } // 0 );
    }
    ack_all($lanes);
}
foreach my $f ( @{ drain() } ) {
    $max_frame{ $f->[0] } = $f->[1]
        if $f->[1] > ( $max_frame{ $f->[0] } // 0 );
}
foreach my $c (@categories) {
    my $cap = $lanes->{$c}{'contract'}{'cap'};
    ok( ( $max_frame{$c} // 0 ) > 0 && $max_frame{$c} <= $cap,
        "$c : largest frame $max_frame{$c} "
            . "<= cap $cap [ STRM header included ]"
    );
    ok !scalar $lanes->{$c}{'queue'}->@*, "$c : everything delivered";
}

## a cap below the segment size : the cap wins, header included ##
$lanes                                = open_link('edge');
$lanes->{'ticker'}{'contract'}{'cap'} = 600;
$lanes->{'ticker'}{'ctl'}{'size'}     = 8192;
$code{'channels.lane.enqueue'}
    ->( $lanes->{'ticker'}, env_for( 'ticker', 9000 ), $ntime );
$code{'channels.lane.schedule'}->( 'edge', { 'now' => $ntime } );
my @edge = @{ drain() };
ok @edge > 10 && !( grep { $ARG->[1] > 600 } @edge ),
      'cap below the segment size bounds every frame [ '
    . scalar(@edge)
    . ' frames ]';
$lanes->{'ticker'}{'contract'}{'cap'} = 40;
my ($edge_status)
    = $code{'channels.lane.enqueue'}
    ->( $lanes->{'ticker'}, env_for( 'ticker', 10 ), $ntime );
ok $edge_status eq 'refused',
    'a cap too small for any header refuses, never exceeds';

## slow frames consumer : never acks ##
$lanes = open_link('slow');
foreach my $i ( 1 .. 300 ) {
    $code{'channels.lane.enqueue'}->(
        $lanes->{'frames'}, env_for( 'frames', 30000, 'event_id' => "f$i" ),
        $ntime
    );
}
my %delivered;
foreach my $round ( 1 .. 40 ) {
    $ntime += 42;
    $code{'channels.lane.enqueue'}
        ->( $lanes->{'input'}, env_for( 'input', 64 ), $ntime );
    $code{'channels.lane.enqueue'}
        ->( $lanes->{'ticker'}, env_for( 'ticker', 300 ), $ntime );
    $code{'channels.lane.schedule'}->( 'slow', { 'now' => $ntime } );
    ## count whole events : the last part of each sequence ##
    $delivered{ $ARG->[0] }++ foreach grep {
                $ARG->[2] =~ m{\AL2 \S+ \d+ (\d+)/(\d+)\n}
            and $1 + length( $ARG->[2] ) - length($&) == $2
    } @{ drain() };
    $code{'channels.lane.ack'}->( $lanes->{$ARG}, $lanes->{$ARG}{'inflight'} )
        foreach qw| input ticker |;
}
ok $delivered{'input'} == 40 && $delivered{'ticker'} == 40,
    "input and ticker flow every round [ input "
    . "$delivered{'input'} ticker $delivered{'ticker'} ]";
ok $lanes->{'frames'}{'inflight'}
    <= $lanes->{'frames'}{'contract'}{'inflight'},
    'frames stops at its own in-flight budget';
ok scalar( $lanes->{'frames'}{'queue'}->@* )
    <= $lanes->{'frames'}{'contract'}{'queue_items'},
    'frames queue stays bounded';

## gated frames stream : terminal for that stream, only that lane detaches ##
$lanes = open_link('gate');
$data{'session'}{$sid}{'stream_cancelled'}{ $cmd_id{'frames'} } = 1;
$code{'channels.lane.enqueue'}
    ->( $lanes->{'frames'}, env_for( 'frames', 9000 ), $ntime );
$code{'channels.lane.enqueue'}
    ->( $lanes->{'notify'}, env_for( 'notify', 300 ), $ntime );
@timers = ();
$code{'channels.lane.schedule'}->( 'gate', { 'now' => $ntime } );
$frames = drain();
ok( ( grep { $ARG->[0] eq 'notify' } @$frames )
        && !( grep { $ARG->[0] eq 'frames' } @$frames ),
    'notify delivered while frames stream is gated'
);
ok $lanes->{'frames'}{'detached'} && !defined $lanes->{'frames'}{'handle'},
    'frames lane detached, no retry against a dead stream';
ok !$lanes->{'notify'}{'detached'}, 'notify still attached';
ok !@timers,                        'no timer for a detached lane';
$code{'channels.lane.enqueue'}
    ->( $lanes->{'notify'}, env_for( 'notify', 300 ), $ntime );
$code{'channels.lane.schedule'}->( 'gate', { 'now' => $ntime } );
ok( ( grep { $ARG->[0] eq 'notify' } @{ drain() } ),
    'notify keeps flowing afterwards' );

## the session goes away : no ghost session appears ##
my $gone_sid = 8;
$data{'session'}{$gone_sid}
    = { 'buffer' => { 'output' => '' }, 'streams' => {} };
my $gl = $code{'channels.lane.open'}->(
    {   'link'     => 'gone',
        'category' => 'ticker',
        'sid'      => $gone_sid,
        'cmd_id'   => 5
    }
);
delete $data{'session'}{$gone_sid};
$code{'channels.lane.enqueue'}->( $gl, env_for( 'ticker', 100 ), $ntime );
$code{'channels.lane.schedule'}->( 'gone', { 'now' => $ntime } );
ok !exists $data{'session'}{$gone_sid} && $gl->{'detached'},
    'a vanished session detaches the lane, no ghost session';

## a full link buffer arms one drain timer on its own short rhythm ##
$lanes = open_link('full');
$data{'session'}{$sid}{'buffer'}{'output'} = 'z' x 98304;
delete $data{'channels'}{'lane_drive'}{'full'};
@timers = ();
$code{'channels.lane.enqueue'}
    ->( $lanes->{'ticker'}, env_for( 'ticker', 300 ), $ntime );
$code{'channels.lane.schedule'}->( 'full', { 'now' => $ntime } );
ok scalar(@timers) == 1 && $timers[0]{'after'} > 0 && $timers[0]{'after'} < 1,
    'one drain timer, short base.interval.next delay [ '
    . ( $timers[0]{'after'} // '-' ) . ' s ]';
$data{'session'}{$sid}{'buffer'}{'output'} = '';
@timers = ();
$code{'channels.lane.enqueue'}
    ->( $lanes->{'frames'}, env_for( 'frames', 300 ), $ntime );
$lanes->{'frames'}{'inflight'} = $lanes->{'frames'}{'contract'}{'inflight'};
$data{'channels'}{'lane_drive'}{'full'}{'watcher'} = undef;
$code{'channels.lane.schedule'}->( 'full', { 'now' => $ntime } );
drain();
ok !@timers, 'a lane waiting for acks arms no timer [ ack drives it ]';

## input overflow fences instead of dropping ##
$lanes = open_link('fence');
my %st;
foreach ( 1 .. 300 ) {
    my ($s)
        = $code{'channels.lane.enqueue'}
        ->( $lanes->{'input'}, env_for( 'input', 100 ), $ntime );
    $st{$s}++;
}
ok $st{'fenced'}
    && $lanes->{'input'}{'fenced'}
    && $lanes->{'input'}{'stats'}{'dropped'} == 0,
    'input backlog beyond budget fences the lane, nothing silently dropped';
ok !$lanes->{'control'}{'fenced'}, 'a fenced input lane leaves control alone';

######################################################################
say '## smooth segment sizing';

my $sm = $code{'channels.lane.open'}
    ->( { 'link' => 'ctl', 'category' => 'frames', 'now' => $ntime } );
my $c = $sm->{'contract'};
ok $sm->{'ctl'}{'size'} == $c->{'seg_initial'}, 'starts at the initial size';
my @sizes = ( $c->{'seg_initial'} );
my @plan  = (
    ( map { { 'throughput' => 2_000_000, 'rtt' => 0.02 } } 1 .. 40 ),
    (   map { { 'throughput' => 2_000_000, 'rtt' => 0.02, 'jitter' => 0.4 } }
            1 .. 15
    ),
    (   map { { 'throughput' => 2_000_000, 'rtt' => 0.02, 'ack_age' => 3 } }
            1 .. 10
    ),
    ( map { { 'throughput' => 200_000, 'rtt' => 0.05 } } 1 .. 20 ),
    (   map { { 'throughput' => 2_000_000, 'rtt' => 0.02, 'loss' => 0.2 } }
            1 .. 15
    ),
    ( map { { 'throughput' => 9_000_000, 'rtt' => 0.01 } } 1 .. 60 ),
);

foreach my $sample (@plan) {
    $ntime += 4200;
    push @sizes,
        $code{'channels.lane.segment.adapt'}->( $sm, $sample, $ntime );
}
my ( $max_up, $max_down, $out_of_bounds ) = ( 0, 0, 0 );
foreach my $i ( 1 .. $#sizes ) {
    my $ratio = $sizes[$i] / $sizes[ $i - 1 ];
    $max_up   = $ratio if $ratio > $max_up;
    $max_down = $ratio if 1 / $ratio > 1 / ( $max_down || 1 ) or !$max_down;
    $out_of_bounds++
        if $sizes[$i] < $c->{'seg_min'}
        or $sizes[$i] > $c->{'seg_max'};
}
ok !$out_of_bounds, 'sizes stay inside category bounds';
ok $max_up <= 1 + $c->{'step_up'} + 0.001,
    sprintf 'largest step up x%.3f', $max_up;
ok $max_down >= 1 - $c->{'step_down'} - 0.001,
    sprintf 'largest step down x%.3f', $max_down;
my ($peak) = sort { $b <=> $a } @sizes[ 1 .. 40 ];
ok $peak > $c->{'seg_initial'}, "grew with headroom [ $peak ]";
ok $sizes[55] < $sizes[40],
    "shrank under jitter [ $sizes[40] -> $sizes[55] ]";
ok $sizes[-1] == $c->{'seg_max'}, "[ @sizes[-5..-1] ] reached the max with "
    . "sustained headroom, never beyond";
ok $sizes[1] == $c->{'seg_initial'}, 'no growth before sustained headroom';

## the hysteresis boundary : alternating samples never oscillate ##
my $hy = $code{'channels.lane.open'}
    ->( { 'link' => 'ctl', 'category' => 'ticker', 'now' => $ntime } );
my $hc    = $hy->{'contract'};
my $s0    = $hy->{'ctl'}{'size'};
my $tp_at = sub { $_[0] * 4 / $hc->{'latency'} };
my @hs;
foreach my $i ( 1 .. 80 ) {
    $ntime += 4200;
    my $f
        = $i % 2 ? 1 + $hc->{'deadband'} * 1.3 : 1 - $hc->{'deadband'} * 0.7;
    push @hs,
        $code{'channels.lane.segment.adapt'}->(
        $hy, { 'throughput' => $tp_at->( $s0 * $f ), 'rtt' => 0.01 }, $ntime
        );
}
my $reversals = 0;
my $dir       = 0;
foreach my $i ( 1 .. $#hs ) {
    my $d = $hs[$i] <=> $hs[ $i - 1 ];
    next         if !$d;
    $reversals++ if $dir and $d != $dir;
    $dir = $d;
}
ok $reversals == 0, "no oscillation at the hysteresis edge [ "
    . "reversals $reversals, sizes $hs[0]..$hs[-1] ]";

## reset : initial size, growth held for a base.interval.next delay ##
$code{'channels.lane.segment.adapt'}->( $sm, { 'reset' => 'epoch' }, $ntime );
ok $sm->{'ctl'}{'size'} == $c->{'seg_initial'},
    'epoch reset returns to the initial size';
ok $sm->{'ctl'}{'hold_until'} > $ntime, 'growth held after the reset';
my $held = $sm->{'ctl'}{'hold_until'};
my @after;
foreach ( 1 .. 8 ) {
    $ntime += 420;
    push @after,
        $code{'channels.lane.segment.adapt'}
        ->( $sm, { 'throughput' => 9_000_000, 'rtt' => 0.01 }, $ntime )
        if $ntime < $held;
}
ok !( grep { $ARG != $c->{'seg_initial'} } @after ),
    'no congested or grown size copied into the new epoch';

## the wire follows the controller, also inside one queued item ##
$lanes = open_link('wire');
my $wl = $lanes->{'frames'};
$wl->{'ctl'}{'size'} = $wl->{'contract'}{'seg_max'};
$code{'channels.lane.enqueue'}
    ->( $wl, env_for( 'frames', 200000, 'event_id' => 'w1' ), $ntime );
$code{'channels.lane.schedule'}
    ->( 'wire', { 'now' => $ntime, 'max_packets' => 1 } );
my $big_part = length( drain()->[0][2] );
## the controller shrinks ##
$wl->{'ctl'}{'size'} = $wl->{'contract'}{'seg_min'};
my %wire_rx;
my $wire_env;

foreach ( 1 .. 80 ) {
    $code{'channels.lane.schedule'}->( 'wire', { 'now' => $ntime } );
    my $f = drain();
    last if not @$f;
    foreach my $p (@$f) {
        $big_part = length $p->[2] if not defined $big_part;
        push @{ $wire_rx{'sizes'} }, length $p->[2];
    }
    $code{'channels.lane.ack'}
        ->( $wl, $wl->{'inflight'}, undef, $ntime, TRUE );
}
my ($later) = sort { $b <=> $a } @{ $wire_rx{'sizes'} // [0] };
ok $big_part > 60000 && $later <= $wl->{'contract'}{'seg_min'} + 64,
    "a queued item is cut with the current "
    . "size : first part $big_part, then <= $later";
ok !scalar $wl->{'queue'}->@*, 'the shrunk item completed';

## receiver : a reopened lane restarts its sequence, a stale partial is ##
## dropped                                                              ##
$lanes = open_link('reopen');
my $rl = $lanes->{'ticker'};
my %rx2;
$code{'channels.lane.enqueue'}
    ->( $rl, env_for( 'ticker', 20000, 'event_id' => 'old' ), $ntime );
$code{'channels.lane.schedule'}
    ->( 'reopen', { 'now' => $ntime, 'max_packets' => 2 } );
$code{'channels.lane.receive'}->( \%rx2, $ARG->[2] ) foreach @{ drain() };
ok exists $rx2{'ticker'}, 'partial event held by the receiver';
$lanes = open_link('reopen');
$rl    = $lanes->{'ticker'};
$code{'channels.lane.enqueue'}
    ->( $rl, env_for( 'ticker', 5000, 'event_id' => 'new' ), $ntime );
$code{'channels.lane.schedule'}->( 'reopen', { 'now' => $ntime } );
my $new_env;

foreach my $f ( @{ drain() } ) {
    my $e = $code{'channels.lane.receive'}->( \%rx2, $f->[2] );
    $new_env = $e if $e;
}
ok $new_env && $new_env->{'event.id'} eq 'new' && !exists $rx2{'ticker'},
    'reopened lane : the new event arrives whole, nothing left over';
ok !
    defined $code{'channels.lane.receive'}
    ->( \%rx2, "L2 ticker 9 50/100\nxx" ) && !exists $rx2{'ticker'},
    'a part without its start is dropped';

## the lane measures itself when the caller has no sample ##
$lanes = open_link('measure');
my $ml = $lanes->{'speech'};
foreach my $round ( 1 .. 12 ) {
    $code{'channels.lane.enqueue'}
        ->( $ml, env_for( 'speech', 3000 ), $ntime );
    $code{'channels.lane.schedule'}->( 'measure', { 'now' => $ntime } );
    drain();
    $ntime += 84 + 21 * ( $round % 3 );    ## 20 .. 30 ms later ##
    $code{'channels.lane.ack'}
        ->( $ml, $ml->{'inflight'}, undef, $ntime, TRUE );
}
ok defined $ml->{'ctl'}{'avg_rtt'}
    && $ml->{'ctl'}{'avg_rtt'} > 0.015
    && $ml->{'ctl'}{'avg_rtt'} < 0.035,
    sprintf( 'own rtt from the push log [ %.3f s ]',
    $ml->{'ctl'}{'avg_rtt'} // -1 );
ok defined $ml->{'ctl'}{'avg_throughput'} && $ml->{'ctl'}{'avg_jitter'} > 0,
    sprintf(
    'own throughput %.0f B/s and jitter %.4f s',
    $ml->{'ctl'}{'avg_throughput'} // -1,
    $ml->{'ctl'}{'avg_jitter'}     // -1
    );
ok !scalar $ml->{'push_log'}->@*, 'push log empties with the acks';

######################################################################
say '## fairness, starvation, reserved latency';

sub run_fair {
    my ( $link, $lift ) = @ARG;
    my $fl = open_link($link);
    if ($lift) {
        $fl->{$ARG}{'contract'}{'inflight'} = 1 << 30
            foreach qw| ticker frames recording |;
    }
    my %sent;
    my $worst = 0;
    foreach my $round ( 1 .. 120 ) {
        $ntime += 2100;    ## half a second per round ##
        foreach my $cat (qw| ticker frames recording |) {
            foreach ( 1 .. 20 ) {    ## keep every lane backlogged ##
                last if scalar $fl->{$cat}{'queue'}->@* >= 8;
                $code{'channels.lane.enqueue'}
                    ->( $fl->{$cat}, env_for( $cat, 20000 ), $ntime );
            }
        }
        ## continuous input load, the buffer still holds what acks pushed ##
        $code{'channels.lane.enqueue'}
            ->( $fl->{'input'}, env_for( 'input', 80 ), $ntime )
            foreach 1 .. 5;
        $code{'channels.lane.schedule'}->( $link, { 'now' => $ntime } );
        my $ahead      = 0;
        my $seen_input = 0;
        foreach my $f ( @{ drain() } ) {
            $sent{ $f->[0] } += $f->[1];
            if    ( $f->[0] eq 'input' ) { $seen_input = 1 }
            elsif ( !$seen_input )       { $ahead += $f->[1] }
        }
        $worst = $ahead if $ahead > $worst;
        ack_all($fl);    ## acks drive the link : bulk refills the buffer ##
    }
    return ( \%sent, $worst );
}
my ( $sent, $worst_input ) = run_fair( 'fair', TRUE );
ok $sent->{'recording'} > 0,
    "recording not starved [ $sent->{'recording'} bytes ]";
ok $sent->{'ticker'} > $sent->{'frames'}
    && $sent->{'frames'} > $sent->{'recording'},
    "weighted shares with lifted in-flight budgets : ticker "
    . "$sent->{'ticker'} > frames $sent->{'frames'} > recording "
    . "$sent->{'recording'}";
ok $worst_input <= $shared_part,
    "input behind at most the shared part, "
    . "undrained buffer [ worst $worst_input bytes ]";
my ( $sent_d, $worst_d ) = run_fair( 'fair-defaults', FALSE );
say sprintf 'info : default in-flight budgets : ticker %d '
    . 'frames %d recording %d bytes, input worst %d',
    map { $ARG // 0 } $sent_d->@{qw| ticker frames recording |}, $worst_d;
ok $sent_d->{'recording'} > 0 && $worst_d <= $shared_part,
    'default budgets : no starvation, input bound holds';

## tight link : recovery \ background yield first ##
$lanes = open_link('tight');
$code{'channels.lane.enqueue'}
    ->( $lanes->{'frames'}, env_for( 'frames', 40000 ), $ntime );
$code{'channels.lane.enqueue'}
    ->( $lanes->{'audio'}, env_for( 'audio', 4000 ), $ntime );
## a busy buffer ##
$data{'session'}{$sid}{'buffer'}{'output'} = 'z' x 20000;
$code{'channels.lane.schedule'}
    ->( 'tight', { 'now' => $ntime, 'max_packets' => 1 } );
substr( $data{'session'}{$sid}{'buffer'}{'output'}, 0, 20000, '' );
$frames = drain();
ok( ( $frames->[0] // [''] )->[0] eq 'audio',
    'tight link : audio before frames although frames would fit' );

######################################################################
say '## persistent lane counters and one-shot normal replies';

$data{'channels'}{$ARG} = {}
    foreach qw| lane_stats lane_waiters event_subscriptions |;
delete $data{'channels'}{'lanes'}{'local'};
$data{'session'}{$sid} = { 'buffer' => { 'output' => '' }, 'streams' => {} };
my $sub_reply;
{
    local $call = {
        'args'       => 'ticker * owner-a',
        'session_id' => $sid,
        'command_id' => 901,
    };
    $sub_reply = $code{'channels.cmd.subscribe-lane'}->();
}
my $sub_id   = "$sid:901:ticker";
my $sub_lane = $data{'channels'}{'event_subscriptions'}{$sub_id}{'lane'};
ok $sub_reply->{'mode'} eq 'deferred'
    && $sub_lane->{'subscriber'} eq $sub_id,
    'subscription names the subscriber on its lane';

@timers      = ();
@cmd_replies = ();
my $wait_reply;
{
    local $call = { 'args' => 'ticker 2.5', 'reply_id' => 8101 };
    $wait_reply = $code{'channels.cmd.lane-wait'}->();
}
ok $wait_reply->{'mode'} eq 'deferred'
    && @timers == 1
    && $timers[0]{'after'} == 2.5
    && $data{'channels'}{'lane_waiters'}{8101}{'timer'}
    == $timers[0]{'watcher'},
    'lane wait arms its requested deadline through base.interval.next';
$ntime += 42;
my $counted_env = env_for( 'ticker', 80, 'event_id' => 'counter-event' );
ok $code{'channels.publish'}->($counted_env) == TRUE,
    'publication accepted with a subscriber waiting';
ok @cmd_replies == 1
    && $cmd_replies[0][0] == 8101
    && $cmd_replies[0][1]{'mode'} eq 'true'
    && $cmd_replies[0][1]{'data'} =~ m{lane=ticker .*event=counter-event}
    && $cmd_replies[0][1]{'data'} =~ m{kind=inline published_ntime=$ntime},
    'next envelope returns as a normal summary reply';
ok !keys $data{'channels'}{'lane_waiters'}->%*,
    'the one-shot waiter is removed';
ok $timers[0]{'watcher'}{'cancelled'}, 'the one-shot timer is cancelled';
my $counted_stats = $data{'channels'}{'lane_stats'}{'ticker'};
ok $counted_stats->{'published'} == 1
    && $counted_stats->{'delivered'}{$sub_id} == 1
    && $counted_stats->{'dropped'} == 0
    && $counted_stats->{'last_ntime'} == $ntime,
    'publication and complete subscriber delivery counted once';
{
    local $call = { 'args' => 'ticker' };
    my $stats_reply = $code{'channels.cmd.lane-stats'}->();
    ok $stats_reply->{'mode'} eq 'true'
        && $stats_reply->{'data'}
        =~ m{lane=ticker published=1 dropped=0 last_ntime=$ntime}
        && $stats_reply->{'data'}
        =~ m{lane=ticker subscriber=\Q$sub_id\E delivered=1},
        'lane stats exposes published delivered dropped and last ntime';
}
$code{'channels.publish'}
    ->( env_for( 'ticker', 80, 'event_id' => 'counter-event-2' ) );
ok @cmd_replies == 1, 'a consumed waiter receives no second publication';

$sub_lane->{'inflight'} = $sub_lane->{'contract'}{'inflight'};
$sub_lane->{'contract'}
    = { $sub_lane->{'contract'}->%*, 'queue_items' => 1 };
$code{'channels.publish'}
    ->( env_for( 'ticker', 80, 'event_id' => 'drop-event-a' ) );
$code{'channels.publish'}
    ->( env_for( 'ticker', 80, 'event_id' => 'drop-event-b' ) );
ok $data{'channels'}{'lane_stats'}{'ticker'}{'dropped'} == 1
    && $data{'channels'}{'lane_stats'}{'ticker'}{'delivered'}{$sub_id} == 2,
    "queue loss is persistent and is not counted as delivery [ dropped "
    . $data{'channels'}{'lane_stats'}{'ticker'}{'dropped'}
    . ' delivered '
    . $data{'channels'}{'lane_stats'}{'ticker'}{'delivered'}{$sub_id} . ' ]';

@timers = ();
{
    local $call = { 'args' => 'notify 1.25', 'reply_id' => 8102 };
    $wait_reply = $code{'channels.cmd.lane-wait'}->();
}
$code{'channels.lane.handler.wait_timeout'}
    ->( bless( { 'data' => 8102 }, 'StubTimerEvent' ) );
ok $cmd_replies[-1][0] == 8102
    && $cmd_replies[-1][1]{'mode'} eq 'false'
    && $cmd_replies[-1][1]{'data'} eq 'lane wait timed out'
    && !exists $data{'channels'}{'lane_waiters'}{8102},
    'timeout completes the deferred command with a normal false reply';
{
    local $call = { 'args' => 'ticker nope', 'reply_id' => 8103 };
    ok $code{'channels.cmd.lane-wait'}->()->{'mode'} eq 'false',
        'invalid wait duration is refused';
}

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,.,,..,,,..,.,,,...,,..,,,,,..,,,,,,,,,,,,.,..,,...,...,.,.,.,,,..,,,..,,.,,
#AZZK6P4KP3I4USSSVNZKLPNH7L5HSJMIYGZLGLDQJLIMVPGSMG5W5KD2OSO24W5RPZSM57P2XWXBE
#\\\|6RI2Q7OX3IDI4DQDV4KIR7RXNLYEPF4TS2NZJYQU6NQNO7GAFD7 \ / AMOS7 \ YOURUM ::
#\[7]BN3HZIZHCUQILVEXQKAIBIBME6EDQPFAP7C3OP46WVREKSEVYQBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
