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

## categorized channels phase 5 : remote desktop categories under load.  the
## real channels.desktop.* \ channels.lane.* \ channels.envelope.* modules,
## the real base.stream.open \ push \ close \ gate, the real
## base.interval.next and BMW sums run under the loader's pragmas.  stubs :
## the cube sessions [ plain session hashes, the test drains their output
## buffer at a fixed byte rate per 1 ms tick ], the clock
## [ ntime moved by hand ], logs. what only a live zenka shows : see the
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
        format.yaml.load_str channels.cmd.update |
);
{
    opendir( my $dh, File::Spec->catdir( $main::root_path, 'src' ) ) or die;
    push @names,
        sort grep {m{\Achannels\.(?:lane|envelope|desktop)\.}} readdir $dh;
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
my ( @logs, @timers );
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
$code{'event.add_timer'}     = sub { push @timers, $ARG[0]; return {} };
$code{'channels.handler.data_change'}  = sub {0};
$data{'format'}{'yaml'}{'load_str_fn'} = \&YAML::XS::Load;
$data{'format'}{'yaml'}{'backend'}     = 'YAML::XS';
$data{'system'}{'node'}{'name'}        = 'host-a';

$code{'channels.lane.cfg_defaults'}->();
$code{'channels.desktop.cfg_defaults'}->();

my $tick = 4.2;    ## one millisecond in ntime ##
my %cmd_id;
my @desk = qw| frames input clipboard audio control grants |;
@cmd_id{@desk} = ( 201 .. 206 );
my %category_of = reverse %cmd_id;

sub new_sid {
    my $sid = shift;
    $data{'session'}{$sid}
        = { 'buffer' => { 'output' => '' }, 'streams' => {} };
}

## open one desktop session : categories on the sids given ##
## [ one connection or two ], open frames cleared          ##
sub open_desk {
    my ( $name, %sid_of ) = @ARG;
    $code{'channels.desktop.close'}->($name);
    my %seen;
    new_sid($ARG) foreach grep { not $seen{$ARG}++ } values %sid_of;
    my %lane;
    foreach my $c (@desk) {
        $lane{$c} = $code{'channels.desktop.open'}->(
            {   'session'  => $name,
                'category' => $c,
                'sid'      => $sid_of{$c},
                'cmd_id'   => $cmd_id{$c},
                'now'      => $ntime,
            }
        );
    }
    $data{'session'}{$ARG}{'buffer'}{'output'} = '' foreach keys %seen;
    return \%lane;
}

sub grant {
    my ( $name, $c, $on, $reason ) = @ARG;
    return $code{'channels.desktop.grant'}->(
        {   'session'  => $name,
            'category' => $c,
            'grant'    => $on,
            'reason'   => $reason,
            'now'      => $ntime
        }
    );
}

sub send_rec {
    my ( $name, $c, $kind, $fields, %more ) = @ARG;
    return $code{'channels.desktop.send'}->(
        {   'session'  => $name,
            'category' => $c,
            'kind'     => $kind,
            'fields'   => $fields // {},
            'now'      => $ntime,
            %more
        }
    );
}

## the relay model : the session buffer empties at once into the cube      ##
## [ unix socket ], the cube's queue toward the peer drains at the link    ##
## rate. a STRM frame counts as delivered when its last byte has left that ##
## queue, acks follow only then                                            ##
my ( %wire, %relay );

sub drain_bytes {
    my ( $sid, $n ) = @ARG;
    my $out = \$data{'session'}{$sid}{'buffer'}{'output'};
    $relay{$sid} .= $$out;
    $$out = '';
    my $take
        = defined $n && $n < length $relay{$sid} ? $n : length $relay{$sid};
    $wire{$sid} .= substr( $relay{$sid}, 0, $take, '' );
    my @done;
    while (1) {
        ##  stream open \ close markers carry no lane data  ##
        next if $wire{$sid} =~ s{\A\(\d+\)STRM (?:open|close)\n}{}s;
        last if $wire{$sid} !~ m{\A\((\d+)\)STRM (\d+)\n}s;
        my ( $id, $len ) = ( $1, $2 );
        my $head = length "($id)STRM $len\n";
        last if length $wire{$sid} < $head + $len;
        push @done,
            [
            $category_of{$id} // $id,
            $len,
            substr( $wire{$sid}, $head, $len )
            ];
        substr( $wire{$sid}, 0, $head + $len, '' );
    }
    return @done;
}

######################################################################
say '## categories, grants and epochs';

my $lanes = open_desk( 'd1', map { $ARG => 7 } @desk );
ok( ( grep { defined $lanes->{$ARG} } @desk ) == 6,
    'six desktop categories open as separate lanes'
);
ok $lanes->{'input'}{'contract'}{'reserved'}
    && $lanes->{'grants'}{'contract'}{'reserved'}
    && $lanes->{'control'}{'contract'}{'reserved'}
    && !$lanes->{'frames'}{'contract'}{'reserved'},
    'input \ grants \ control reserved, media not';
my %pol = map { $ARG => $lanes->{$ARG}{'contract'}{'policy'} } @desk;
ok $pol{'input'} eq 'fence'
    && $pol{'grants'} eq 'fence'
    && $pol{'frames'} eq 'supersede'
    && $pol{'audio'} eq 'supersede'
    && $pol{'clipboard'} eq 'backpressure'
    && $pol{'control'} eq 'reliable',
    'each category keeps its own overflow rule';
my ($st) = send_rec( 'd1', 'frames', 'tile', { 'region' => 'r1' } );
ok $st eq 'refused', 'frames refused without a frames grant [ default none ]';
($st) = send_rec( 'd1', 'input', 'key', { 'code' => 38, 'pressed' => 1 } );
ok $st eq 'refused', 'input refused without an input grant';
($st) = send_rec( 'd1', 'control', 'enter', {} );
ok $st eq 'queued', 'control needs no grant';
my ( $gs, $ge ) = grant( 'd1', 'frames', 1 );
ok $gs eq 'granted' && $ge == 2, 'frames granted, its epoch moves';
($st) = send_rec( 'd1', 'input', 'key', { 'code' => 38, 'pressed' => 1 } );
ok $st eq 'refused', 'a frames grant does not grant input';
ok( ( grant( 'd1', 'control', 1 ) )[0] eq 'refused',
    'control is not a grantable category'
);

######################################################################
say '## frames supersede by region revision';

$lanes = open_desk( 'd2', map { $ARG => 7 } @desk );
grant( 'd2', 'frames', 1 );
send_rec(
    'd2', 'frames', 'tile',
    { 'region' => 'r1', 'rev' => $ARG },
    'revision' => $ARG
) foreach 1 .. 5;
send_rec( 'd2', 'frames', 'tile', { 'region' => 'r2' }, 'revision' => 1 );
## the first r1 revision went out at once, later ones superseded each other ##
my @r1 = grep { $ARG->{'event_id'} =~ m{:r1\z} and not $ARG->{'offset'} }
    $lanes->{'frames'}{'queue'}->@*;
ok scalar(@r1) <= 1 && ( !@r1 || $r1[0]{'revision'} == 5 ),
    'one unsent revision per region stays queued, the newest';
($st)
    = send_rec( 'd2', 'frames', 'tile', { 'region' => 'r1' },
    'revision' => 3 );
ok $st eq 'superseded' || $st eq 'queued',
    'an older revision never replaces a newer queued one';
my %rx    = ();
my $env_r = sub {
    my ( $rev, $region ) = @ARG;
    return $code{'channels.envelope.new'}->(
        {   'channel'  => 'desktop.d2.frames',
            'category' => 'frames',
            'epoch'    => 2,
            'event_id' => "frame:d2:0:$region",
            'revision' => $rev,
            'payload'  => $code{'channels.desktop.payload_encode'}
                ->( 'tile', { 'region' => $region } ),
        }
    );
};
my ($a1) = $code{'channels.desktop.receive'}->( \%rx, $env_r->( 4, 'r1' ) );
my ($a2) = $code{'channels.desktop.receive'}->( \%rx, $env_r->( 2, 'r1' ) );
my ($a3) = $code{'channels.desktop.receive'}->( \%rx, $env_r->( 1, 'r9' ) );
ok $a1 eq 'apply' && $a2 eq 'superseded' && $a3 eq 'apply',
    'receiver applies only newer revisions per region, late join fills';
ok !defined $rx{'input_alive'}, 'frames never refresh input liveness';

######################################################################
say '## clipboard bounds and secret approval';

$lanes = open_desk( 'd3', map { $ARG => 7 } @desk );
grant( 'd3', 'clipboard', 1 );
($st)
    = send_rec( 'd3', 'clipboard', 'offer',
    { 'generation' => 1, 'types' => 'text' x 400 } );
ok $st eq 'refused', 'oversized offer refused';
($st)
    = send_rec( 'd3', 'clipboard', 'offer',
    { 'generation' => 1, 'types' => 'text/plain', 'bytes' => 12 } );
ok $st eq 'queued', 'small offer queued';
my ( $cs, $cd )
    = send_rec( 'd3', 'clipboard', 'value',
    { 'generation' => 1, 'value' => 'x' x 300000 } );
ok $cs eq 'refused' && $cd eq 'value too large', 'unbounded value refused';
( $cs, $cd )
    = send_rec( 'd3', 'clipboard', 'value',
    { 'generation' => 2, 'value' => 'pw', 'secret' => 1 } );
ok $cs eq 'refused' && $cd =~ m{not approved},
    'secret source value refused without approval';
ok $code{'channels.desktop.clipboard_approve'}->( 'd3', 2 ), 'approve gen 2';
($cs)
    = send_rec( 'd3', 'clipboard', 'value',
    { 'generation' => 2, 'value' => 'pw', 'secret' => 1 } );
ok $cs eq 'queued', 'approved generation goes';
( $cs, $cd )
    = send_rec( 'd3', 'clipboard', 'value',
    { 'generation' => 3, 'value' => 'pw2', 'secret' => 1 } );
ok $cs eq 'refused',       'approval does not carry over to a new generation';
ok !grep( {m{pw}} @logs ), 'no clipboard value in any log line';

######################################################################
say '## pick order : a starved media head never goes ahead of input';

{
    $lanes = open_desk( 'd4', map { $ARG => 7 } @desk );
    grant( 'd4', $ARG, 1 ) foreach qw| frames input |;
    $data{'session'}{7}{'buffer'}{'output'} = '';
    ## queued without a schedule pass : the frames head waits ##
    $code{'channels.lane.enqueue'}->(
        $lanes->{'frames'},
        $code{'channels.envelope.new'}->(
            {   'channel'  => 'x',
                'category' => 'frames',
                'epoch'    => 2,
                'event_id' => "f$ARG",
                'payload'  => "kind = tile\n"
            }
        ),
        $ntime
    ) foreach 1 .. 3;
    $ARG->{'inflight'} = 0 foreach values $lanes->%*;
    $ntime += 4200 * 5;    ## frames head now far past its starve age ##
    $code{'channels.lane.enqueue'}->(
        $lanes->{'input'},
        $code{'channels.envelope.new'}->(
            {   'channel'  => 'x',
                'category' => 'input',
                'epoch'    => 2,
                'payload'  => "kind = key\n"
            }
        ),
        $ntime
    );
    my $lane_set = $data{'channels'}{'lanes'}{ $lanes->{'input'}{'link'} };
    my $pick     = sub {
        return $ARG[0]->(
            $lane_set, { 'now' => $ntime, 'room' => 1e6, 'reserve' => 32768 }
        );
    };
    my $new = $pick->( $code{'channels.lane.pick'} );
    ok $new && $new->{'category'} eq 'input', 'new pick : input first';
    ## negative control : the phase 1 order [ 7a8f04cf33 ]           ##
    my $old_src
        = `git -C $main::root_path show 7a8f04cf33:src/channels.lane.pick`;
    $old_src =~ s|\n#[,.]{70,}.*\z|\n|s;
    my $old_pick = eval "sub {\n" . p7_syntax__translate($old_src) . "\n }";
    if ($old_pick) {
        my $old = $pick->($old_pick);
        ok $old && $old->{'category'} eq 'frames',
              ( $old ? "[ $old->{'category'} ] " : '' )
            . 'negative control : the old order sent a '
            . 'starved frames packet ahead of ready input';
    } else {
        say "skip : committed pick not readable [ $EVAL_ERROR ]";
    }
}

######################################################################
say '## saturated media under a rate limited link';

## run one session for <secs> at <rate> bytes per second. media lanes are ##
## topped up every tick, input keys every 20 ms. returns measurements     ##
sub run_load {
    my (%o)    = @ARG;
    my $name   = $o{'name'};
    my $two    = $o{'two'};
    my %sid_of = map { $ARG => 7 } @desk;
    if ($two) { $sid_of{$ARG} = 8 foreach qw| frames audio clipboard | }
    my $l = open_desk( $name, %sid_of );
    grant( $name, $ARG, 1 ) foreach qw| frames input clipboard audio |;
    $data{'channels'}{'desktop'}{'sessions'}{$name}{'rate'} = $o{'rate'};
    $code{'channels.desktop.bound'}
        ->( $data{'channels'}{'desktop'}{'sessions'}{$name} );

    if ( $o{'nobound'} ) {
        foreach my $lane ( values $l->%* ) {
            delete $data{'channels'}{'link_opts'}{ $lane->{'link'} };
            next if not $lane->{'contract_base'};
            $lane->{'contract'}{$ARG} = $lane->{'contract_base'}{$ARG}
                foreach keys $lane->{'contract_base'}->%*;
        }
    }
    %wire  = ();
    %relay = ();
    my %seen_sid;
    my @sids     = grep { not $seen_sid{$ARG}++ } values %sid_of;
    my $per_tick = $o{'rate'} / 1000;
    my ( %sent_at, @lat, %got, %rxs, @stale, $max_lat );
    my ( $frame_rev, $gen, $pressed ) = ( 0, 0, 0 );
    my %links  = map { $ARG->{'link'} => 1 } values $l->%*;
    my $credit = 0;

    foreach my $t ( 1 .. $o{'secs'} * 1000 ) {
        $ntime += $tick;
        $o{'at'}{$t}->( $l, \%got ) if $o{'at'} and $o{'at'}{$t};
        ##  media stays saturated  ##
        while ( scalar $l->{'frames'}{'queue'}->@* < 8 ) {
            $frame_rev++;
            my ($s) = send_rec(
                $name, 'frames', 'tile',
                {   'region' => 'r' . ( $frame_rev % 16 ),
                    'pix'    => 'p' x 30000
                },
                'revision' => $frame_rev
            );
            last if $s !~ m{\A(?:queued|superseded)\z};
        }
        ## worst case : audio and clipboard refilled every tick. realistic ##
        ## : audio at 32 KB\s, one 60 KB clipboard value every 500 ms      ##
        if ( $o{'real'} ) {
            send_rec( $name, 'audio', 'chunk', { 'pcm' => 'a' x 3000 } )
                if $t % 94 == 0;
        } else {
            while ( scalar $l->{'audio'}{'queue'}->@* < 4 ) {
                my ($s)
                    = send_rec( $name, 'audio', 'chunk',
                    { 'pcm' => 'a' x 3000 } );
                last if $s !~ m{\A(?:queued|superseded)\z};
            }
        }
        if (  $o{'real'}
            ? $t % 500 == 0
            : scalar $l->{'clipboard'}{'queue'}->@* < 2
        ) {
            $gen++;
            send_rec( $name, 'clipboard', 'value',
                { 'generation' => $gen, 'value' => 'c' x 60000 } );
        }
        if ( $t % 20 == 0 and not $o{'no_input'} ) {
            $pressed = $pressed ? 0 : 1;
            my $seq
                = (
                $data{'channels'}{'desktop'}{'sessions'}{$name}{'sequence'}
                    {'input'} // 0 )
                + 1;
            my ($s)
                = send_rec( $name, 'input', 'key',
                { 'code' => 38, 'pressed' => $pressed } );
            $sent_at{$seq} = $ntime if $s eq 'queued';
        }
        $code{'channels.lane.schedule'}->( $ARG, { 'now' => $ntime } )
            foreach keys %links;
        ##  the wire : each sid its own connection at the full rate  ##
        foreach my $sid (@sids) {
            foreach my $f ( drain_bytes( $sid, int $per_tick ) ) {
                my ( $c, $len, $packet ) = @$f;
                $code{'channels.desktop.ack'}
                    ->( $name, $c, $len, undef, $ntime )
                    if not $o{'lose_ack'}
                    or $c ne $o{'lose_ack'};
                $got{"bytes_$c"} += $len;
                if ( $c eq 'frames' ) {
                    my $gap = ( $ntime - ( $got{'frames_last'} // $ntime ) )
                        / 4.2;
                    $got{'frames_gap'} = $gap
                        if $gap > ( $got{'frames_gap'} // 0 );
                    $got{'frames_last'} = $ntime;
                }
                my $env = $code{'channels.lane.receive'}
                    ->( $rxs{'re'}{$sid} //= {}, $packet );
                next if not $env;
                my ($act)
                    = $code{'channels.desktop.receive'}
                    ->( $rxs{'st'} //= {}, $env, $ntime );
                $got{"$c:$act"}++;
                if ( $c eq 'input'
                    and defined $sent_at{ $env->{'sequence'} } ) {
                    my $ms
                        = ( $ntime - $sent_at{ $env->{'sequence'} } ) / 4.2;
                    push @lat, $ms;
                    $max_lat = $ms if $ms > ( $max_lat // 0 );
                }
                push @stale, $env if $act eq 'stale';
                $o{'on_env'}->( $env, $act, \%got ) if $o{'on_env'};
            }
        }
    }
    return {
        'max'   => $max_lat // 0,
        'n'     => scalar @lat,
        'sent'  => scalar keys %sent_at,
        'got'   => \%got,
        'stale' => \@stale,
        'lanes' => $l,
        'rx'    => $rxs{'st'},
    };
}

my $budget_ms = $data{'channels'}{'cfg'}{'lane'}{'input'}{'latency'} * 1000;
foreach my $case ( map { [ $ARG, 0 ], [ $ARG, 1 ] } 2, 5, 10, 100 ) {
    my ( $mbit, $real ) = @$case;
    my $what = $real ? 'realistic audio \ clipboard' : 'worst case';
    my $r    = run_load(
        'name' => "one$mbit$real",
        'rate' => $mbit * 125000,
        'secs' => 3,
        'real' => $real
    );
    ok $r->{'n'} >= $r->{'sent'} - 3 && $r->{'n'} > 100,
        "one connection $mbit Mbit\\s $what : input "
        . "delivered [ $r->{'n'} of $r->{'sent'} ]";
    my ($opt)
        = map { $data{'channels'}{'link_opts'}{ $ARG->{'link'} } }
        $r->{'lanes'}{'input'};
    if ( $opt->{'holds'} ) {
        ok $r->{'max'} <= $budget_ms,
            sprintf 'one connection %d Mbit\s %s : input max %.1f ms '
            . 'within its %d ms budget, frames saturated for 3 s',
            $mbit, $what, $r->{'max'}, $budget_ms;
    } else {
        ## below the floor : three media packets at their minimum size ##
        ## outlast the budget, the bound says so instead of pretending ##
        ok( ( grep {m{one$mbit$real.*cannot hold}} @logs ),
            sprintf 'one connection %d Mbit\s %s : below the floor the '
                . 'bound logs "cannot hold" [ input max %.1f ms ]',
            $mbit,
            $what,
            $r->{'max'}
        );
    }
    ok $r->{'got'}{'audio:apply'}, sprintf 'audio progresses [ %d chunks ]',
        $r->{'got'}{'audio:apply'} // 0;
    ok( ( $r->{'got'}{'frames_gap'} // 1e9 ) <= 2100,
        sprintf 'frames packets keep flowing [ longest gap %.0f ms ]',
        $r->{'got'}{'frames_gap'} // -1
    );
    next if not $real;    ## worst case : tiles may lag, input may not ##
    ok $r->{'got'}{'frames:apply'} && $r->{'got'}{'audio:apply'},
        sprintf 'frames [ %d ] and audio [ %d ] still progress',
        $r->{'got'}{'frames:apply'} // 0, $r->{'got'}{'audio:apply'} // 0;
}
{
    my $r = run_load(
        'name' => 'two2',
        'rate' => 2 * 125000,
        'secs' => 3,
        'two'  => 1
    );
    ok $r->{'max'} <= 13,
        sprintf 'separate connection 2 Mbit\s [ not reachable '
        . 'through the cube today ] : input max %.1f ms',
        $r->{'max'};
    ok !grep( {m{\Adesk:two2:}} keys %{ $data{'channels'}{'link_opts'} } ),
        'separate connections keep the shared link values [ no mixed link ]';
}
{
    my $r = run_load(
        'name'    => 'neg',
        'rate'    => 2 * 125000,
        'secs'    => 3,
        'nobound' => 1
    );
    ok $r->{'max'} > $budget_ms,
        sprintf 'negative control : without the desktop '
        . 'bound input waits %.1f ms at 2 Mbit\s', $r->{'max'};
}

######################################################################
say '## revocation under load ends the epoch';

{
    my ( $revoked_at, $grants_seen, $old_epoch_after, $release_seen );
    my $r = run_load(
        'name' => 'rev',
        'rate' => 10 * 125000,
        'secs' => 2,
        'real' => 1,
        'at'   => {
            1300 => sub {
                $revoked_at = $ntime;
                grant( 'rev', 'input', 0, 'local-take-back' );
            },
            1301 => sub {
                my ( $s, $d )
                    = send_rec( 'rev', 'input', 'key',
                    { 'code' => 40, 'pressed' => 1 } );
                ok $s eq 'refused' && $d eq 'no grant',
                    'input after revocation refused at the producer';
            },
        },
        'on_env' => sub {
            my ( $env, $act ) = @ARG;
            return if not defined $revoked_at;
            if (    $env->{'channel.category'} eq 'grants'
                and not defined $grants_seen
                and $env->{'payload.data'} =~ m{kind = revoke}
                and $env->{'payload.data'} =~ m{category = input} ) {
                $grants_seen = ( $ntime - $revoked_at ) / 4.2;
            }
            ## input pushed before the revocation may still arrive ahead of ##
            ## the record, after the record nothing may apply               ##
            return if not defined $grants_seen;
            $release_seen = 1
                if $env->{'channel.category'} eq 'input'
                and $act eq 'release';
            $old_epoch_after = 1
                if $env->{'channel.category'} eq 'input'
                and $act eq 'apply';
        },
    );
    ok defined $grants_seen && $grants_seen <= $budget_ms,
        sprintf 'revocation record delivered %.1f ms after '
        . 'revoke under saturated media', $grants_seen // -1;
    ok $release_seen,     'receiver released held keys on revocation';
    ok !$old_epoch_after, 'no input applied after the revocation';
    ok $r->{'got'}{'frames:apply'}, 'frames continue, view grant independent';
}

######################################################################
say '## lost acknowledgements fence input into release-all';

{
    my $r = run_load(
        'name'     => 'lost',
        'rate'     => 10 * 125000,
        'secs'     => 6,
        'lose_ack' => 'input'
    );
    my $l = $r->{'lanes'}{'input'};
    ok $l->{'stats'}{'epoch_fences'} >= 1,
        "stuck input lane ended its epoch [ $l->{'stats'}{'epoch_fences'} "
        . 'fences ] instead of stalling silently';
    ok scalar( $l->{'queue'}->@* ) <= $l->{'contract'}{'queue_items'},
        'input queue stays bounded';
    ok( ( $r->{'got'}{'input:release'} // 0 ) >= 1,
        "release-all of the new epoch reached the receiver "
            . "despite lost acks [ $r->{'got'}{'input:release'} ]"
    );
    ok $data{'channels'}{'desktop'}{'sessions'}{'lost'}{'grants'}{'input'}
        {'epoch'} > 2, 'input epoch moved on';
}

######################################################################
say '## receiver safety : 777 ms input '
    . 'silence releases, a picture does not help';

{
    my %st;
    my $in = sub {
        my ( $kind, %f ) = @ARG;
        return $code{'channels.envelope.new'}->(
            {   'channel'  => 'desktop.s.input',
                'category' => 'input',
                'epoch'    => 2,
                'payload'  =>
                    $code{'channels.desktop.payload_encode'}->( $kind, \%f ),
            }
        );
    };
    $code{'channels.desktop.receive'}->(
        \%st,
        $in->(
            'key',
            'code'    => 38,
            'pressed' => 1
        ),
        $ntime
    );
    $code{'channels.desktop.receive'}->(
        \%st,
        $in->(
            'button',
            'code'    => 1,
            'pressed' => 1
        ),
        $ntime
    );
    foreach my $ms ( 1 .. 700 ) {
        $ntime += $tick;
        $code{'channels.desktop.receive'}
            ->( \%st, $env_r->( 100 + $ms, 'r1' ), $ntime )
            if $ms % 16 == 0;
    }
    my @early = $code{'channels.desktop.safety'}->( \%st, $ntime );
    ok !@early, 'nothing released before the safety time';
    $ntime += 90 * $tick;
    my @rel = $code{'channels.desktop.safety'}->( \%st, $ntime );
    ok join( ',', @rel ) eq 'button:1,key:38',
        'after 777 ms of input silence every held '
        . 'key and button released, frames kept arriving';
    my ($stale) = $code{'channels.desktop.receive'}->(
        \%st,
        do {
            my $e = $in->( 'key', 'code' => 9, 'pressed' => 1 );
            $e->{'epoch'} = 1;
            $e;
        }
    );
    ok $stale eq 'stale', 'input of an older epoch is stale at the receiver';
}

######################################################################
say '## grants and control volume never fence';

{
    my $r = run_load(
        'name'     => 'vol',
        'rate'     => 10 * 125000,
        'secs'     => 2,
        'no_input' => 1,
        'at'       => {
            map {
                my $t = $ARG;
                (   $t => sub {
                        grant( 'vol', 'audio', $t % 2 );
                        send_rec( 'vol', 'control', 'focus',
                            { 'window' => $t } );
                    }
                )
            } grep { $ARG % 3 == 0 } 1 .. 1800
        },
    );
    my $l = $r->{'lanes'};
    ok !$l->{'grants'}{'fenced'} && !$l->{'control'}{'fenced'},
        'about 600 grant changes and 600 control records, no fence';
    ## a grants record older than an epoch the receiver already saw from ##
    ## audio data is stale, which is right : newer state wins            ##
    my $delivered = ( $r->{'got'}{'grants:apply'} // 0 )
        + ( $r->{'got'}{'grants:stale'} // 0 );
    ok $delivered > 500, "grants records delivered [ $delivered ]";
    my $final
        = $data{'channels'}{'desktop'}{'sessions'}{'vol'}{'grants'}{'audio'};
    ok( ( $r->{'rx'}{'granted'}{'audio'} ? 1 : 0 )
            == ( $final->{'granted'} ? 1 : 0 )
            && $r->{'rx'}{'epoch'}{'audio'} == $final->{'epoch'},
        'receiver ends on the sender\'s final audio grant and epoch'
    );
}

######################################################################
say '## late join snapshot, repeated revocation, grants fence recovery';

{
    my $l = open_desk( 'snap', map { $ARG => 7 } @desk );
    grant( 'snap', 'frames', 1 );
    $data{'session'}{7}{'buffer'}{'output'} = '';
    ## the grants lane opens again : a late receiver ##
    $code{'channels.desktop.open'}->(
        {   'session'  => 'snap',
            'category' => 'grants',
            'sid'      => 7,
            'cmd_id'   => 206,
            'now'      => $ntime
        }
    );
    my %re;
    my %st;
    %wire  = ();
    %relay = ();
    foreach my $f ( drain_bytes( 7, undef ) ) {
        my $env = $code{'channels.lane.receive'}->( \%re, $f->[2] ) or next;
        $code{'channels.desktop.receive'}->( \%st, $env, $ntime );
    }
    ok $st{'granted'}{'frames'}
        && defined $st{'granted'}{'input'}
        && !$st{'granted'}{'input'},
        'late receiver learns frames granted, input not, from the snapshot';
    my ($s1) = grant( 'snap', 'input', 0, 'owner-revoke' );
    my $q
        = $data{'channels'}{'desktop'}{'sessions'}{'snap'}{'lanes'}{'input'};
    ok $s1 eq 'revoked',
        'revoking a never granted category still sends its record';
    my $lg
        = $data{'channels'}{'desktop'}{'sessions'}{'snap'}{'lanes'}{'grants'};
    $lg->{'fenced'} = TRUE;
    my ($s2) = grant( 'snap', 'frames', 0, 'take-back' );
    ok $s2 eq 'revoked' && !$lg->{'fenced'} && scalar $lg->{'queue'}->@*
        + $lg->{'stats'}{'packets'} > 0,
        'a fenced grants lane is reset and gets a snapshot';
}

######################################################################
say '## producer command : param only, grants refused';

{
    open_desk( 'cmd', map { $ARG => 7 } @desk );
    grant( 'cmd', 'audio', 1 );
    foreach my $n (qw| channels.cmd.desktop-publish |) {
        my $src = slurp_src( 'src', $n );
        $src =~ s|\n#[,.]{70,}.*\z|\n|s;
        $code{$n} = eval "sub {\n" . p7_syntax__translate($src) . "\n }"
            or die "$n : $EVAL_ERROR";
    }
    local $call = {
        'param' => {
            'desk_session'  => 'cmd',
            'desk_category' => 'control',
            'desk_kind'     => 'focus',
            'window'        => 'w1'
        }
    };
    my $rep = $code{'channels.cmd.desktop-publish'}->();
    ok $rep->{'mode'} eq 'true',
        "control record from param [ $rep->{'data'} ]";
    $call = {
        'param' => {
            'desk_session'  => 'cmd',
            'desk_category' => 'grants',
            'desk_kind'     => 'grant',
            'category'      => 'input',
            'epoch'         => 99
        }
    };
    ok $code{'channels.cmd.desktop-publish'}->()->{'mode'} eq 'false',
        'a producer cannot forge a grants record';
    $call = {
        'param' => {
            'desk_session'  => 'cmd',
            'desk_category' => 'audio',
            'desk_kind'     => 'chunk'
        },
        'data' => "bin\x00ary\n"
    };
    ok $code{'channels.cmd.desktop-publish'}->()->{'mode'} eq 'true',
        'audio data travels as the body';
}

######################################################################
say '## close';

ok $code{'channels.desktop.close'}->('rev'),         'session closes';
ok !$data{'channels'}{'desktop'}{'sessions'}{'rev'}, 'session record gone';

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,.,,,,,,,,,,,.,,.,,,,,.,,,.,,,,,,,.,,,,,,,.,..,,...,...,.,.,...,,.,,...,..,,
#HU2CPGMNEQMIJVFPZB7VQAOZVHMKBOMXNZQTPRQW5BMTEWAVEYY3J7JWMSR3D4TKWO3J2CAWF7CJQ
#\\\|AJGVJDJSMXIBS5W3PSQR53NVJGN34FIDFVTNU4A53P4EWZC6BM4 \ / AMOS7 \ YOURUM ::
#\[7]HKFTKEXJLHBYWT3FV4MB6QUZKFCJGNSNVEZQ3NBADEQGIVQCFWAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
