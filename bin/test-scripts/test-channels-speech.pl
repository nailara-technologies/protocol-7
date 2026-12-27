#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;
use open qw| :encoding(UTF-8) |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use Cwd        qw| abs_path |;
use List::Util qw| max |;

## categorized channels phase 3 : speech references, presence and the
## listening log. real channels.speech.* \ tts.* modules under the loader's
## syntax, two simulated hosts [ host-a, host-b ] by swapping the per-zenka
## data trees. lanes, routing, players and timers are explicit stubs : audible
## output, real presence notices, file modes after the privilege drop and a
## live two-host handoff need running zenki, as the report records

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

sub compile {
    my ( $name, $as ) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open( my $fh, '<', $path ) or die "cannot read $path";
    local $RS = undef;
    my $src = <$fh>;
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;
    $code{ $as // $name }
        = eval "sub {\n#line 1 $name\n" . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
}

opendir( my $dh, "$main::root_path/src" ) or die;
my @mods = grep {
           m{\Atts\.} and not m{\Atts\.backend\.s2\.}
        or m{\Achannels\.speech\.}
} readdir $dh;
closedir $dh;
compile($ARG) foreach sort @mods;
compile($ARG) foreach qw| tts.backend.s2.idle_schedule |;
compile($ARG) foreach qw|
    channels.cmd.listened channels.cmd.presence channels.cmd.react
    channels.cmd.publish channels.react channels.publish
    channels.presence.current channels.hosts channels.state.save
    channels.state.load channels.forward.cfg_defaults channels.forward.submit
    channels.envelope.new channels.envelope.validate channels.envelope.encode
    channels.envelope.decode channels.lane.cfg_defaults channels.lane.category
    channels.lane.count channels.client.presence_apply |;
compile( 'base.chk-sum.bmw.512.B32', 'chk-sum.bmw.512.B32' );
compile('base.format.multiline_command');
ok( scalar(@mods) > 100, 'real tts and channels.speech modules compile' );

##[ stubs ]###################################################################

my $ntime = 1_000_000_000_000;
my ( @logs, @routed, @lane_sent, @tts_sent, @timers, @children, %files );
$code{'base.logs'} = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
$code{'base.log'}  = $code{'base.logs'};
$code{'base.s_warn'}          = sub { push @logs, $ARG[0] };
$code{'base.ntime'}           = sub {$ntime};
$code{'base.ntime.b32'}       = sub { encode_b32r( sprintf '%d', $ntime ) };
$code{'base.prng.chars-anum'} = sub {
    join '', map { ( 'a' .. 'z' )[ int rand 26 ] } 1 .. $ARG[0];
};
$code{'base.perlmod.load'}     = sub {1};
$code{'base.perlmod.loaded'}   = sub {1};
$code{'base.interval.next'}    = sub {0.5};
$code{'event.add_timer'}       = sub { push @timers, $ARG[0]; {} };
$code{'event.add_idle'}        = sub { {} };
$code{'file.which'}            = sub {undef};
$code{'protocol-7.route-send'} = sub { push @routed, $ARG[0]; 1 };
$code{'channels.lane.send'}    = sub {
    push @lane_sent, [ $data{'system'}{'node'}{'name'}, $ARG[1] ];
    return ( qw| queued |, 1 );
};
$code{'file.zenka_dir.write'} = sub {
    my ( $name, $sref, $mode, $perm ) = @ARG;
    my $key = "$data{'system'}{'node'}{'name'}/$name";
    $files{$key}{'perm'} = $perm;
    if ( $mode eq '>>' ) { $files{$key}{'text'} .= $sref->$* }
    else                 { $files{$key}{'text'} = $sref->$* }
    return 1;
};
$code{'file.zenka_dir.load'} = sub {
    my $key = "$data{'system'}{'node'}{'name'}/$ARG[0]";
    return defined $files{$key} ? \$files{$key}{'text'} : undef;
};
$code{'stream_child.start'} = sub {
    my $h = { %{ $ARG[0] }, 'pid' => 4000 + @children };
    push @children, $h;
    return { 'ok' => TRUE, 'handle' => $h };
};
$code{'stream_child.stop'} = sub {
    my $h = shift;
    return FALSE if $h->{'gone'}++;
    $code{ $h->{'on_gone'} }->( 'gone', $h );
    return TRUE;
};

my $tmp = tempdir( 'channels-speech-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
my %host;

sub new_host {
    my $name = shift;
    my $dir  = tempdir( "$name-XXXXXX", DIR => $tmp );
    mkdir "$dir/$ARG", 0700 foreach qw| cache cache/once state |;
    return {
        'system' => { 'node' => { 'name' => $name } },
        'tts'    => {
            'cfg' => {
                'voice' => {
                    'cpu-female' => {
                        'kind'     => 'built-in',
                        'backend'  => 'stub',
                        'model'    => 'm1',
                        'revision' => 1,
                        'language' => 'en',
                        'rate'     => 22050,
                    }
                },
                'default_voice' => 'cpu-female',
                'voice_select'  => 'claude kimi',
                'cache'         =>
                    { 'budget_bytes' => 10_000_000, 'pin_share' => 0.7 },
                'play' => { 'max' => { 'notification' => 13 } },
            },
            'clock' => sub {$ntime},
            'test'  => {
                'route_send' => sub { push @tts_sent, [ $name, $ARG[0] ]; 1 },
                'cmd_reply'  => sub {1},
                'session_user' => 'cube',
            },
            'path'    => { 'data' => $dir, 'cache' => "$dir/cache" },
            'ref'     => {},
            'play'    => { 'queue' => [] },
            'cache'   => { 'index' => {} },
            'stats'   => {},
            'counter' => { 'seq' => 0 },
        },
        'channels' => {
            'cfg' => { 'owner' => 'amos-user-a', 'hosts' => 'host-a host-b' },
            'presence'  => {},
            'reactions' => {},
            'forward'   => { 'events' => {}, 'pending' => {}, 'done' => {} },
            'state'     => { 'loaded' => TRUE, 'loading' => FALSE },
            'event_subscriptions' => {
                'sub-1' => {
                    'category' => 'speech',
                    'channel'  => 'speech',
                    'host'     => $name,
                    'present'  => TRUE,
                    'lane' => { 'link' => 'sub:1', 'category' => 'speech' },
                }
            },
        },
    };
}

sub on {
    my $name = shift;
    %data = %{ $host{$name} };
    return;
}

sub off {
    my $name = shift;
    $host{$name} = {%data};
    return;
}

sub with {
    my ( $name, $sub ) = @ARG;
    on($name);
    my @r = $sub->();
    off($name);
    return wantarray ? @r : $r[0];
}

$host{$ARG} = new_host($ARG) foreach qw| host-a host-b |;
foreach my $h (qw| host-a host-b |) {
    with(
        $h,
        sub {
            $code{'channels.lane.cfg_defaults'}->();
            $code{'channels.forward.cfg_defaults'}->();
            $code{'channels.speech.cfg_defaults'}->();
        }
    );
}

sub cmd {
    my ( $name, %c ) = @ARG;
    local $call = {%c};
    return $code{$name}->();
}

sub presence {
    my ( $h, $state, $t ) = @ARG;
    foreach my $at (qw| host-a host-b |) {
        with(
            $at,
            sub {
                cmd( 'channels.cmd.presence',
                    'args' => "amos-user-a $h $state $t x" );
            }
        );
    }
}

sub make_ready {    ## a finished render in this host's cache ##
    my $ref = shift;
    my $rec = $data{'tts'}{'ref'}{$ref};
    my $file
        = "$data{'tts'}{'path'}{'cache'}/" . substr( $ref, 4 ) . '.audio';
    open( my $fh, '>:raw', $file ) or die;
    print {$fh} "\0\1" x 64;
    close $fh;
    $rec->{'state'}                      = 'ready';
    $rec->{'file'}                       = $file;
    $data{'tts'}{'cache'}{'index'}{$ref} = {
        'bytes'   => 128,
        'sum'     => $code{'tts.cache.file_sum'}->($file),
        'key'     => substr( $ref, 4 ),
        'format'  => 's16le-22050-1',
        'created' => $ntime,
        'used'    => $ntime,
        'plays'   => 0,
    };
    return TRUE;
}

sub player_end {
    my $e = $data{'tts'}{'play'}{'active'} or return FALSE;
    $e->{'exit'} = 0;
    return $code{'tts.player.gone'}->( 'eof', $e->{'handle'} );
}

sub listened {    ## tts reports on this host go to the local channels ##
    my $h    = shift;
    my @mine = grep {
        $ARG->[0] eq $h and $ARG->[1]{'command'} eq 'channels.listened'
    } @tts_sent;
    @tts_sent = grep {
        not( $ARG->[0] eq $h and $ARG->[1]{'command'} eq 'channels.listened' )
    } @tts_sent;
    my @states;
    foreach my $m (@mine) {
        cmd( 'channels.cmd.listened',
            'args' => $m->[1]{'call_args'}{'args'} );
        push @states, ( split m{ }, $m->[1]{'call_args'}{'args'} )[1];
    }
    return @states;
}

##[ 1 : references, deterministic keys, no text in the envelope payload ]#####

my $text = 'the build on the second host finished';
my ( $spec_a, $spec_b );
with( 'host-a',
    sub { $spec_a = $code{'tts.speech.spec'}->( $text, undef ) } );
with( 'host-b',
    sub { $spec_b = $code{'tts.speech.spec'}->( $text, undef ) } );
ok( $spec_a->{'ok'} && $spec_a->{'ref'} =~ m{\Atts\.[A-Z2-7]+\z},
    'spec gives a tts reference without rendering' );
ok( $spec_a->{'ref'} eq $spec_b->{'ref'},
    'both hosts derive the same reference'
);
my $again;
with( 'host-a',
    sub { $again = $code{'tts.speech.spec'}->( $spec_a->{'text'} ) } );
ok( $again->{'ref'} eq $spec_a->{'ref'},
    'redacted spec sanitizes to itself [ same ref ]' );
ok( !%{ $host{'host-a'}{'tts'}{'ref'} }, 'spec queues no render' );
my $secret;
with(
    'host-a',
    sub {
        $secret = $code{'tts.speech.spec'}->('password = hunter2hunter2 now');
    }
);
ok( !$secret->{'ok'} || $secret->{'text'} !~ m{hunter2},
    'secrets never reach the spec' );

##[ 2 : forwarded inline text becomes a reference event ]#####################

presence( 'host-b', 'present', 10 );
my ( $target_a, $target_b );
with( 'host-a', sub { $target_a = $code{'channels.speech.target'}->() } );
ok( ( $target_a // '' ) eq 'host-b', 'presence selects host-b' );

my $inline = with(
    'host-a',
    sub {
        $code{'channels.envelope.new'}->(
            {   'channel'      => 'speech',
                'category'     => 'speech',
                'event_id'     => 'notify.ev-1',
                'priority'     => 7,
                'payload'      => $text,
                'classes'      => [qw| ordinary |],
                'forward_path' => [qw| notify@host-a speech@host-a |],
            }
        );
    }
);
@routed = ();
my $acc = with( 'host-a', sub { $code{'channels.publish'}->($inline) } );
ok( $acc, 'channels accepts a forwarded inline speech event' );
my ($spec_call) = grep { $ARG->{'command'} eq 'tts.speech-spec' } @routed;
ok( defined $spec_call
        && $spec_call->{'call_args'}{'data'} eq "$text\n"
        && $spec_call->{'call_args'}{'args'} !~ m{build},
    'text goes to the local renderer in the body, never in args'
);
my $wire_warning = '';
my $wire_packet  = do {
    local $SIG{__WARN__} = sub { $wire_warning .= shift };
    $code{'base.format.multiline_command'}
        ->( 7, 'tts.speech-spec', $spec_call->{'call_args'} );
};
ok( defined $wire_packet && length($wire_warning) == 0,
    'speech request passes the real formatter without a linefeed warning' );

@routed = ();
my $inline_lf = {
    %{$inline},
    'event.id'     => 'notify.ev-lf',
    'payload.data' => "$text\n"
};
with( 'host-a', sub { $code{'channels.speech.publish'}->($inline_lf) } );
my ($spec_lf) = grep { $ARG->{'command'} eq 'tts.speech-spec' } @routed;
ok( defined $spec_lf && $spec_lf->{'call_args'}{'data'} eq "$text\n",
    'speech sender preserves an existing request body linefeed'
);
delete $host{'host-a'}{'channels'}{'speech'}{'preparing'}{'notify.ev-lf'};

## the renderer answers through the real command ##
my $reply = with(
    'host-a',
    sub {
        cmd( 'tts.cmd.speech-spec',
            'data' => $spec_call->{'call_args'}{'data'} );
    }
);
ok( $reply->{'mode'} eq 'size', 'tts.speech-spec answers in multiline mode' );
@routed = ();
with(
    'host-a',
    sub {
        $code{'channels.speech.spec_reply'}->(
            { 'cmd' => 'SIZE', 'data' => $reply->{'data'} },
            $spec_call->{'reply'}{'params'}
        );
    }
);
my $rec_a = $host{'host-a'}{'channels'}{'speech'}{'events'}{'notify.ev-1'};
ok( $rec_a
        && $rec_a->{'env'}{'payload.kind'} eq 'reference'
        && $rec_a->{'env'}{'payload.ref'} eq $spec_a->{'ref'},
    'held speech event carries the reference'
);
ok( !defined $rec_a->{'env'}{'payload.data'},
    'no inline payload stays in the speech event'
);
ok( !exists $host{'host-a'}{'channels'}{'forward'}{'events'}{'notify.ev-1'},
    'speech copies stay out of the forwarding source table' );
my ($pub_b) = grep { $ARG->{'command'} eq 'host-b.channels.publish' } @routed;
ok( defined $pub_b, 'holder host-a routes one copy to the target host-b' );
ok( !grep( { $ARG->[0] eq 'host-a' } @lane_sent ),
    'host-a plays nothing [ not the target ]'
);

##[ 3 : host-b receives, cache miss prepares the same reference ]#############

@lane_sent = ();
with(
    'host-b',
    sub {
        cmd( 'channels.cmd.publish',
            'data' => $pub_b->{'call_args'}{'data'} );
    }
);
my @to_b = grep { $ARG->[0] eq 'host-b' } @lane_sent;
ok( @to_b == 1, 'host-b delivers to its local speech subscriber once' );
my $rec_b = $host{'host-b'}{'channels'}{'speech'}{'events'}{'notify.ev-1'};
ok( $rec_b && $rec_b->{'holder'} eq 'host-a',
    'host-b keeps host-a as holder [ no re-route ]'
);

with( 'host-b', sub { $code{'tts.speech.receive'}->( $to_b[0][1] ) } );
my $trec = $host{'host-b'}{'tts'}{'ref'}{ $spec_a->{'ref'} };
ok( $trec && $trec->{'state'} eq 'queued',
    'cache miss prepares the identical reference'
);
ok( ( keys %{ $trec->{'subs'} } )[0] eq 'channels'
        && $trec->{'subs'}{'channels'}{'route'} eq 'none',
    'speech preparation sends no render notice [ no notify loop ]'
);
my @st = with( 'host-b', sub { listened('host-b') } );
ok( "@st" eq 'queued', 'listening log : queued' );

## render finishes, playback starts and completes ##
with( 'host-b',
    sub { make_ready( $spec_a->{'ref'} ); $code{'tts.play.pump'}->() } );
ok( @children == 1, 'one player started on host-b' );
@st = with( 'host-b', sub { listened('host-b') } );
ok( "@st" eq 'started', 'listening log : started' );
$ntime += 4200;
@routed = ();
with( 'host-b', sub { player_end(); listened('host-b') } );
my $hist_b = $files{'host-b/speech-history'};
ok( $hist_b
        && $hist_b->{'text'} =~ m{state=completed}
        && $hist_b->{'text'} =~ m{extent=},
    'listening log : completed with the played extent'
);
ok( $hist_b->{'perm'} == 0600,
    'history written owner-only [ 0600 requested ]' );
ok( $hist_b->{'text'} !~ m{build|second host},
    'history holds no utterance text'
);
my $rx = $host{'host-b'}{'channels'}{'reactions'}{'notify.ev-1'};
ok( $rx && $rx->{'kind'} eq 'heard', 'completed playback records heard' );
ok( grep(
        {          $ARG->{'command'} eq 'host-a.channels.react'
                && $ARG->{'call_args'}{'args'} =~ m{heard} } @routed ),
    'heard propagates to the holder host'
);

foreach
    my $r ( grep { $ARG->{'command'} eq 'host-a.channels.react' } @routed ) {
    with(
        'host-a',
        sub {
            cmd( 'channels.cmd.react', 'args' => $r->{'call_args'}{'args'} );
        }
    );
}
ok( $host{'host-a'}{'channels'}{'speech'}{'events'}{'notify.ev-1'}{'state'}
        eq 'heard',
    'the holder marks the event heard'
);

## a redelivery of the same revision does not play twice ##
my $n = @children;
with( 'host-b', sub { $code{'tts.speech.receive'}->( $to_b[0][1] ) } );
ok( @children == $n, 'same event and revision never plays twice' );

## replay : a new listening entry for the same event, no new render ##
my $refs = keys %{ $host{'host-b'}{'tts'}{'ref'} };
my $rp   = with( 'host-b',
    sub { cmd( 'tts.cmd.speech-replay', 'args' => 'notify.ev-1' ) } );
ok( $rp->{'mode'} eq 'true' && @children == $n + 1,
    'replay plays the cached reference' );
ok( keys %{ $host{'host-b'}{'tts'}{'ref'} } == $refs,
    'replay creates no render' );
with( 'host-b', sub { player_end(); listened('host-b') } );
ok( $files{'host-b/speech-history'}{'text'}
        =~ m{state=replayed.*\n.*state=started[^\n]*replay=}s,
    'replayed entry linked to the original playback'
);

##[ 4 : presence moves : old host stops, holder hands over, no double play ]##

my $ev2 = with(
    'host-a',
    sub {
        my $e = $code{'channels.envelope.new'}->(
            {   'channel'         => 'speech',
                'category'        => 'speech',
                'event_id'        => 'tts.ev-2',
                'priority'        => 4,
                'reference'       => $spec_a->{'ref'},
                'reference_bytes' => $spec_a->{'bytes'},
                'reference_sum'   => $spec_a->{'sum'},
            }
        );
        $e->{'speech.spec'} = $spec_a->{'text'};
        $e;
    }
);
@routed    = ();
@lane_sent = ();
with( 'host-a', sub { $code{'channels.publish'}->($ev2) } );
($pub_b) = grep { $ARG->{'command'} eq 'host-b.channels.publish' } @routed;
with(
    'host-b',
    sub {
        cmd( 'channels.cmd.publish',
            'data' => $pub_b->{'call_args'}{'data'} );
    }
);
@to_b = grep { $ARG->[0] eq 'host-b' } @lane_sent;
with( 'host-b',
    sub { $code{'tts.speech.receive'}->( $to_b[-1][1] ); listened('host-b') }
);
ok( defined $host{'host-b'}{'tts'}{'play'}{'active'},
    'second event playing on host-b' );

## AMOS user session appears newer on host-a : one target, host-b stops ##
@routed    = ();
@lane_sent = ();
presence( 'host-a', 'present', 20 );
my @stop = grep {
    $ARG->[0] eq 'host-b' and ( $ARG->[1]{'speech.control'} // '' ) eq 'stop'
} @lane_sent;
ok( @stop == 1, 'competing session : host-b sends its subscriber one stop' );
with( 'host-b', sub { $code{'tts.speech.receive'}->( $stop[0][1] ) } );
ok( !defined $host{'host-b'}{'tts'}{'play'}{'active'},
    'host-b playback stopped' );
@st = with( 'host-b', sub { listened('host-b') } );
ok( "@st" eq 'interrupted', 'listening log : interrupted on the old host' );
my @to_a
    = grep { $ARG->[0] eq 'host-a' and $ARG->[1]{'event.id'} eq 'tts.ev-2' }
    @lane_sent;
ok( @to_a == 1,
    'holder delivers the unheard event to the new target host-a' );
ok( !grep( { $ARG->[1]{'event.id'} eq 'notify.ev-1' } @lane_sent ),
    'heard events are not offered again' );
ok( !grep( { $ARG->{'command'} =~ m{publish} } @routed ),
    'no copy routed to two hosts' );

## presence gone everywhere : retained, then a later present drains ##
presence( 'host-a', 'gone', 30 );
presence( 'host-b', 'gone', 31 );
with( 'host-a', sub { $target_a = $code{'channels.speech.target'}->() } );
ok( !defined $target_a, 'gone everywhere : no target' );
my $ev3 = { %{$ev2}, 'event.id' => 'tts.ev-3', 'reaction.key' => 'tts.ev-3' };
@lane_sent = ();
with( 'host-a', sub { $code{'channels.publish'}->($ev3) } );
ok( $host{'host-a'}{'channels'}{'speech'}{'events'}{'tts.ev-3'}{'state'} eq
        'held' && !@lane_sent,
    'no presence : event retained, nothing plays'
);
presence( 'host-a', 'present', 40 );
ok( grep( { $ARG->[1]{'event.id'} eq 'tts.ev-3' } @lane_sent ),
    'presence returns : retained event delivered'
);

## renderer-only connection : a speech subscription without presence ##
$host{'host-b'}{'channels'}{'presence'} = {};
with( 'host-b', sub { $target_b = $code{'channels.speech.target'}->() } );
ok( !defined $target_b,
    'a subscriber without AMOS user presence never becomes a target' );

## interaction lease : an explicit read on host-b wins while both present ##
presence( 'host-b', 'present', 41 );
presence( 'host-a', 'present', 50 );
with(
    $ARG,
    sub {
        cmd( 'channels.cmd.react', 'args' => 'tts.ev-9 read ticker host-b' );
    }
) foreach qw| host-a host-b |;
with( 'host-a', sub { $target_a = $code{'channels.speech.target'}->() } );
ok( ( $target_a // '' ) eq 'host-b',
    'read on host-b leases the target to host-b' );
with(
    $ARG,
    sub {
        cmd( 'channels.cmd.react', 'args' => 'tts.ev-8 heard speech host-a' );
    }
) foreach qw| host-a host-b |;
with( 'host-a', sub { $target_a = $code{'channels.speech.target'}->() } );
ok( ( $target_a // '' ) eq 'host-b',
    'heard never renews or moves the lease' );

##[ 5 : reactions, mute, expiry, pruned references ]##########################

## a read before playback withdraws the queued copy ##
my $ev4 = { %{$ev2}, 'event.id' => 'tts.ev-4', 'reaction.key' => 'tts.ev-4' };
@lane_sent = ();
with( 'host-b', sub { $code{'channels.publish'}->($ev4) } );
@to_b = grep { $ARG->[1]{'event.id'} eq 'tts.ev-4' } @lane_sent;
with(
    'host-b',
    sub {
        $data{'tts'}{'play'}{'active'} = {
            'id'       => 'play-busy',
            'ref'      => 'x',
            'priority' => 'user-blocking'
        };
        $code{'tts.speech.receive'}->( $to_b[0][1] );
        listened('host-b');
    }
);
@lane_sent = ();
with(
    'host-b',
    sub {
        $code{'channels.react'}
            ->( { 'key' => 'tts.ev-4', 'kind' => 'read' } );
    }
);
my ($cancel)
    = grep { ( $ARG->[1]{'event.state'} // '' ) eq 'cancelled' } @lane_sent;
ok( defined $cancel,
    'read after delivery sends a withdrawal to the subscriber' );
with( 'host-b', sub { $code{'tts.speech.receive'}->( $cancel->[1] ) } );
ok( !grep( { ( $ARG->{'speech'}{'event'} // '' ) eq 'tts.ev-4' }
        @{ $host{'host-b'}{'tts'}{'play'}{'queue'} } ),
    'withdrawn speech leaves the play queue'
);
@st = with( 'host-b',
    sub { $data{'tts'}{'play'}{'active'} = undef; listened('host-b') } );
ok( "@st" eq 'cancelled', 'listening log : cancelled' );

## mute gates playback, not history ##
my $ev5 = { %{$ev2}, 'event.id' => 'tts.ev-5', 'reaction.key' => 'tts.ev-5' };
@lane_sent = ();
with( 'host-b', sub { $code{'channels.publish'}->($ev5) } );
@to_b = grep { $ARG->[1]{'event.id'} eq 'tts.ev-5' } @lane_sent;
@st   = with(
    'host-b',
    sub {
        $data{'tts'}{'muted'} = TRUE;
        $code{'tts.speech.receive'}->( $to_b[0][1] );
        $data{'tts'}{'muted'} = FALSE;
        listened('host-b');
    }
);
ok( "@st" eq 'muted', 'listening log : muted' );

## expiry before delivery ##
my $ev6 = {
    %{$ev2},
    'event.id'       => 'tts.ev-6',
    'reaction.key'   => 'tts.ev-6',
    'deadline.ntime' => $ntime + 10
};
$ntime += 100;
with( 'host-b', sub { $code{'channels.publish'}->($ev6) } );
ok( $host{'host-b'}{'channels'}{'speech'}{'events'}{'tts.ev-6'}{'state'} eq
        'expired'
        && $files{'host-b/speech-history'}{'text'}
        =~ m{event=tts\.ev-6 \S+ state=expired},
    'listening log : expired, never delivered'
);

## pruned reference without a spec fails clearly ##
my $ev7 = {
    %{$ev2},
    'event.id'     => 'tts.ev-7',
    'reaction.key' => 'tts.ev-7',
    'payload.ref'  => 'tts.ZZZZ'
};
delete $ev7->{'speech.spec'};
@lane_sent = ();
with( 'host-b', sub { $code{'channels.publish'}->($ev7) } );
@to_b = grep { $ARG->[1]{'event.id'} eq 'tts.ev-7' } @lane_sent;
@st   = with( 'host-b',
    sub { $code{'tts.speech.receive'}->( $to_b[0][1] ); listened('host-b') }
);
ok( "@st" eq 'failed'
        && $files{'host-b/speech-history'}{'text'}
        =~ m{reason=reference-unavailable},
    'pruned reference without spec fails with a clear reason'
);

## pruned reference with spec prepares again ##
with(
    'host-b',
    sub {
        delete $data{'tts'}{'ref'}{ $spec_a->{'ref'} };
        delete $data{'tts'}{'cache'}{'index'}{ $spec_a->{'ref'} };
    }
);
my $ev8
    = { %{$ev2}, 'event.id' => 'tts.ev-10', 'reaction.key' => 'tts.ev-10' };
@lane_sent = ();
with( 'host-b', sub { $code{'channels.publish'}->($ev8) } );
@to_b = grep { $ARG->[1]{'event.id'} eq 'tts.ev-10' } @lane_sent;
with( 'host-b',
    sub { $code{'tts.speech.receive'}->( $to_b[0][1] ); listened('host-b') }
);
ok( ( $host{'host-b'}{'tts'}{'ref'}{ $spec_a->{'ref'} }{'state'} // '' ) eq
        'queued',
    'pruned reference prepares again from the canonical spec'
);

##[ 6 : persistence and log hygiene ]#########################################

$host{'host-a'}{'channels'}{'speech'}{'loaded'} = TRUE;
with( 'host-a', sub { $code{'channels.speech.state_save'}->() } );
ok( $files{'host-a/speech-state'}{'perm'} == 0600,
    'speech state saved owner-only' );
my $saved = $host{'host-a'}{'channels'}{'speech'}{'events'};
with(
    'host-a',
    sub {
        $data{'channels'}{'speech'} = {};
        $code{'channels.speech.state_load'}->();
    }
);
ok( keys %{ $host{'host-a'}{'channels'}{'speech'}{'events'} } ==
        keys %{$saved},
    'held speech events survive an on-demand exit'
);
my $all = join '',
    map { $files{$ARG}{'text'} } grep {m{speech-history}} keys %files;
ok( $all !~ m{build|second host|redacted|hunter},
    'no history record carries text' );
ok( !grep( {m{build}} @logs ), 'no log line carries utterance text' );
my $bad = with( 'host-b',
    sub { cmd( 'channels.cmd.listened', 'args' => 'tts.ev-1 offered' ) } );
ok( $bad->{'mode'} eq 'false', 'subscribers cannot forge offered records' );

say "$checks checks, $failed failed";
exit( $failed ? 1 : 0 );

#,,.,,.,,,,,.,.,.,...,,.,,..,,,.,,...,.,.,.,.,..,,...,...,..,,...,.,.,,,.,..,,
#TXINWQ6IEH53S7GCYKPFGCPG2OARPQQJWA3KKAG5T6HTL4XYOIFBROCMJZ5SZWKB756TAAZGA6QXI
#\\\|SQWTUIONOH5PIFBBHEGY275XDKZCGQ3IRV7QVDWXCEIT3XORG7C \ / AMOS7 \ YOURUM ::
#\[7]RUFCXYQZYLKFXDNURPEHUEAV4JPCTE6I4FGYAYOGBOZ4HLRRIIAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
