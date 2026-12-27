#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## held tts player : a real fake player reads the pipe, real non-blocking ##
## stream_child writes, real pcm files and timers fired by hand. no zenka ##
use File::Spec;
use File::Temp qw| tempdir |;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;
use Fcntl;
use POSIX            qw| WNOHANG |;
use IO::Socket::UNIX ();
use Socket           ();
use JSON::XS         ();

BEGIN {
    my $root = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir(
                $RealBin, File::Spec->updir, File::Spec->updir
            )
        )
    );
    $main::root_path = $root;
}

use constant TRUE  => 5;
use constant FALSE => 0;

my $root_path = $main::root_path;
our %data;
our %code;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $cond, $name ) = @ARG;
    if   ($cond) { $pass++; say "ok   - $name" }
    else         { $fail++; say "FAIL - $name" }
}

sub translate_code {
    my $code = shift;
    $code =~ s|<\[(\$[A-Za-z]\w*)\]>(?=\s*->)|"\$code{$1}"|eg;
    $code =~ s|<\[(\$[A-Za-z]\w*)\]>|"\$code{$1}->()"|eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $code =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $code;
}

sub load_module {
    my $name = shift;
    open my $fh, '<', File::Spec->catfile( $root_path, 'src', $name )
        or die "cannot read $name : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $src = <$fh>;
    close $fh;
    $src =~ s{\n#[^\n]*\z}{\n} while $src =~ m{\n#[,\[\\|:][^\n]*\z};
    my @seg = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $src, -1;
    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $sub = eval 'sub { ' . join( '', @seg ) . ' }';
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

load_module($ARG) for qw|
    tts.now tts.play.reply tts.play.submit tts.play.pump
    tts.player.profile tts.player.started tts.player.noise
    tts.player.disarm tts.player.stream_arm tts.player.stream_tick
    tts.player.hold_arm tts.player.hold tts.player.held_start
    tts.player.held_feed tts.player.held_gone tts.player.start
    tts.player.pos_arm tts.player.pos_tick tts.player.ipc_position
    tts.player.stop tts.player.gone tts.player.note tts.stats.latency
    tts.status.all format.json.decode
    stream_child.start stream_child.write stream_child.flush
    stream_child.note stream_child.close_in stream_child.stop
    stream_child.step stream_child.arm stream_child.disarm
    stream_child.signal stream_child.gone
    |;
ok( TRUE, 'held player and stream child modules compile' );

my $tmp  = tempdir( 'tts-held-player-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
my $fake = "$tmp/fake-player";
open my $fake_fh, '>:raw', $fake or die "fake player : $OS_ERROR";
print {$fake_fh} <<'FAKE';
#!/usr/bin/env perl
use strict;
use warnings;
binmode STDIN;
my $out;
open $out, '>:raw', $ENV{'FAKE_PLAYER_CAPTURE'} or die "capture : $!";
my $last = $ARGV[-1] // '';
if ( $last ne '-' ) {
    open my $in, '<:raw', $last or die "input : $!";
    while ( sysread( $in, my $buf, 4096 ) ) {
        syswrite $out, $buf;
    }
    close $in;
    close $out;
    exit 0;
}
while ( length $ENV{'FAKE_PLAYER_RELEASE'} // ''
    and not -e $ENV{'FAKE_PLAYER_RELEASE'} ) {
    select undef, undef, undef, 0.01;
}
while ( sysread( STDIN, my $buf, 4096 ) ) {
    syswrite $out, $buf;
}
close $out;
FAKE
close $fake_fh;
chmod 0700, $fake or die "fake player mode : $OS_ERROR";

my $NOW = 4200 * 1_000_000;
my ( @TIMERS, @CHILDREN, @INTERVAL, @LOG, @MARKS, @REPLIES );
my ( $CAPTURE, $RELEASE, $SEQ );

{

    package FakeTimer;
    sub cancel { $_[0]->{'cancelled'} = 1 }
}

$code{'base.time.steady'} = sub { require Time::HiRes; Time::HiRes::time() };
$code{'base.logs'}        = sub {
    my ( $lvl, $fmt, @args ) = @ARG;
    push @LOG, sprintf( $fmt, map { $ARG // '' } @args );
    return TRUE;
};
$code{'base.ntime'}         = sub {$NOW};
$code{'base.interval.next'} = sub {
    my $arg = shift;
    push @INTERVAL, $arg->{'type'};
    return 780  if $arg->{'type'} eq 'tts-player-hold';
    return 0.05 if $arg->{'type'} eq 'tts-player-stream';
    return 0.05;
};
$code{'base.zenki.report_child_pid'} = sub {TRUE};
$code{'base.perlmod.load'}           = sub {TRUE};
$code{'event.add_io'}                = sub {undef};
$code{'event.add_timer'}             = sub {
    my $arg   = shift;
    my $timer = bless {%$arg}, 'FakeTimer';
    push @TIMERS, $timer;
    return $timer;
};
$code{'stream_child.reap'}  = sub {TRUE};
$code{'stream_child.alive'} = sub {FALSE};
my $real_start = $code{'stream_child.start'};
$code{'stream_child.start'} = sub {
    my $in = shift;
    $in->{'report'} = FALSE;
    my $started = $real_start->($in);
    if ( $started->{'ok'} ) {
        my $h = $started->{'handle'};
        $h->{'test_capture'} = $CAPTURE;
        push @CHILDREN, $h;
    }
    return $started;
};

$code{'tts.cache.verify'} = sub {TRUE};
$code{'tts.cache.path'}   = sub { $data{'tts'}{'ref'}{ $ARG[0] }{'file'} };
$code{'tts.player.audio_device'} = sub {undef};
$code{'tts.player.env'}          = sub {
    return {
        'FAKE_PLAYER_CAPTURE' => $CAPTURE,
        'FAKE_PLAYER_RELEASE' => $RELEASE // ''
    };
};
$code{'tts.speech.note'}        = sub {TRUE};
$code{'tts.avatar.show'}        = sub {TRUE};
$code{'tts.target.player_note'} = sub {TRUE};
$code{'tts.keepalive'}          = sub {TRUE};
$code{'tts.cache.once_done'}    = sub {TRUE};
$code{'tts.voice.default'}      = sub {qw| test |};
$code{'tts.prerender.summary'}  = sub {qw| idle |};
$code{'tts.target.status'}      = sub {qw| idle |};
$code{'tts.backend.s2.status'}  = sub {qw| idle |};
$code{'tts.quiet.allows'}       = sub {TRUE};
$code{'tts.quiet.wake'}         = sub {TRUE};
$code{'tts.notice.overflow'}    = sub {TRUE};
$code{'tts.rank'}               = sub {
    return { 'user-blocking' => 1, 'notification' => 3 }->{ $ARG[0] } // 3;
};
$code{'tts.seq'}        = sub { ++$SEQ };
$code{'tts.event.mark'} = sub { push @MARKS, [ $_[0], $_[1] ]; TRUE };
$code{'tts.play.drop'}  = sub {
    my $entry = shift;
    @{ $data{'tts'}{'play'}{'queue'} }
        = grep { $ARG != $entry } @{ $data{'tts'}{'play'}{'queue'} };
    $entry->{'dropped'} = TRUE;
    return TRUE;
};
$data{'tts'}{'test'}{'cmd_reply'} = sub { push @REPLIES, [@ARG]; TRUE };

sub capture_path {
    $CAPTURE = "$tmp/capture-" . ( scalar(@CHILDREN) + 1 ) . '.pcm';
    return $CAPTURE;
}

sub put_pcm {
    my ( $name, $pcm ) = @ARG;
    my $path = "$tmp/$name.pcm";
    open my $fh, '>:raw', $path or die "pcm : $OS_ERROR";
    print {$fh} $pcm;
    close $fh;
    return $path;
}

sub fresh {
    for my $h (@CHILDREN) {
        next if ( $h->{'pid'} // 0 ) < 2;
        kill 'KILL', -$h->{'pid'};
        waitpid( $h->{'pid'}, WNOHANG );
        close $h->{'in'} if defined $h->{'in'};
        $h->{'in'} = undef;
    }
    @TIMERS  = @CHILDREN = @INTERVAL = @LOG = @MARKS = @REPLIES = ();
    $NOW     = 4200 * 1_000_000;
    $SEQ     = 0;
    $RELEASE = undef;
    my %refs;
    for my $n ( 1 .. 3 ) {
        my $pcm = pack( 's<*', ( $n * 1000 ) x 800 );
        $refs{"r$n"} = {
            'state'          => 'ready',
            'file'           => put_pcm( "r$n", $pcm ),
            'render_profile' => {
                'format'   => 's16le',
                'rate'     => 8000,
                'channels' => 1
            }
        };
    }
    %data = (
        'tts' => {
            'cfg' => {
                'player' => {
                    'held'            => 1,
                    'lead_ms'         => 50,
                    'noise'           => 40,
                    'hold_minutes'    => 13,
                    'latency_ms'      => 20,
                    'output_delay_ms' => 20
                },
                'play' => { 'max' => { 'notification' => 13 } }
            },
            'clock' => sub {$NOW},
            'test'  => { 'cmd_reply' => $data{'tts'}{'test'}{'cmd_reply'} },
            'path'  => {
                'mpv'             => $fake,
                'held_mpv_socket' => "$tmp/held-mpv-dead.sock"
            },
            'ref'   => \%refs,
            'play'  => { 'queue' => [] },
            'cache' => { 'index' => {} },
            'stats' => {}
        }
    );
    capture_path();
    return \%refs;
}

sub play {
    my ( $ref, $priority ) = @ARG;
    return $code{'tts.play.submit'}->(
        {   'ref'      => $ref,
            'priority' => $priority // 'notification',
            'reply_id' => "reply-$ref-" . ++$SEQ
        }
    );
}

sub latest_timer {
    my $handler = shift;
    my ($timer) = grep {
                ( $ARG->{'handler'} // '' ) eq $handler
            and not $ARG->{'cancelled'}
            and not $ARG->{'fired'}
    } reverse @TIMERS;
    return $timer;
}

{

    package FakeEvent;
    sub w    { return $_[0] }
    sub data { return $_[0]->{'data'} }
}

sub fire_timer {
    my $timer = shift // return FALSE;
    $timer->{'fired'} = TRUE;
    ## the real event hands the handler a watcher event : ->w->data ##
    my $event = bless { 'data' => $timer->{'data'} }, 'FakeEvent';
    $code{ $timer->{'handler'} }->($event);
    return TRUE;
}

sub stream_step {
    my $timer = latest_timer('tts.player.stream_tick') // return FALSE;
    $NOW += int( $timer->{'after'} * 4200 );
    return fire_timer($timer);
}

sub finish_active {
    for ( 1 .. 40 ) {
        my $entry = $data{'tts'}{'play'}{'active'} // return TRUE;
        if ( defined $entry->{'play_end'} ) {
            $NOW = $entry->{'play_end'};
            if ( my $timer = latest_timer('tts.player.pos_tick') ) {
                fire_timer($timer);
                return TRUE if not defined $data{'tts'}{'play'}{'active'};
            }
            my $timer = latest_timer('tts.player.stream_tick')
                // return FALSE;
            fire_timer($timer);
        } else {
            stream_step() or return FALSE;
        }
    }
    return FALSE;
}

sub capture {
    my $h = shift;
    return ''
        if not defined $h->{'test_capture'}
        or not -f $h->{'test_capture'};
    open my $fh, '<:raw', $h->{'test_capture'} or return '';
    local $INPUT_RECORD_SEPARATOR = undef;
    my $bytes = <$fh>;
    close $fh;
    return $bytes // '';
}

sub wait_capture {
    my ( $h, $bytes ) = @ARG;
    for ( 1 .. 300 ) {
        return TRUE if length capture($h) >= $bytes;
        select undef, undef, undef, 0.01;
    }
    return FALSE;
}

sub wait_exit {
    my $h = shift;
    for ( 1 .. 300 ) {
        return TRUE if waitpid( $h->{'pid'}, WNOHANG ) == $h->{'pid'};
        select undef, undef, undef, 0.01;
    }
    return FALSE;
}

sub kill_held {
    my $h = shift;
    ## direct pid : the open3 shim may not have made its process group yet ##
    kill 'KILL', $h->{'pid'};
    waitpid( $h->{'pid'}, 0 );
    $code{'stream_child.gone'}->( $h, 'test death' );
    return TRUE;
}

##[ ordered phrases, actual pipe bytes, idle noise and progress marks ]#######
{
    my $refs = fresh();
    my $r    = play('r1');
    my $h1   = $data{'tts'}{'play'}{'active'}{'handle'};
    ok( $r->{'ok'} && $r->{'state'} eq 'started', 'first phrase starts' );
    ok( @CHILDREN == 1 && $h1->{'cmd'}[-1] eq '-',
        'one fake player reads raw audio from stdin'
    );
    ok( !defined $data{'tts'}{'play'}{'active'}{'lead_file'},
        'held playback makes no per-phrase padding copy'
    );
    ok( finish_active(),
        'first phrase finishes on write progress and latency' );
    my $noise_at = length capture($h1);
    stream_step();
    ok( wait_capture( $h1, $noise_at + 1 ),
        'idle tick writes noise into the same pipe'
    );
    play('r2');
    play('r3');
    ok( @{ $data{'tts'}{'play'}{'queue'} } == 1,
        'another phrase waits behind the active phrase'
    );
    ok( finish_active() && finish_active(), 'queued phrases finish in turn' );
    my $h2 = $data{'tts'}{'player'}{'held'}{'handle'};
    ok( @CHILDREN == 1 && $h1 == $h2, 'all phrases reuse one open player' );
    my $bytes = capture($h1);
    my $p1    = index( $bytes, pack( 's<*', (1000) x 800 ) );
    my $p2    = index( $bytes, pack( 's<*', (2000) x 800 ) );
    my $p3    = index( $bytes, pack( 's<*', (3000) x 800 ) );
    ok( $p1 >= 0 && $p2 > $p1 && $p3 > $p2,
        'fake player received all phrase bodies in order' );
    ok( $p2 > $p1 + 1600, 'noise separates the first and second phrase' );
    ok( scalar( grep { $ARG->[1] eq 'spoken' } @MARKS ) == 3,
        'spoken event marks still fire for every phrase'
    );
    ok( scalar( grep { $ARG->[1]{'mode'} eq 'true' } @REPLIES ) == 3,
        'playing replies still fire for every phrase' );
    ok( ( grep { $ARG eq 'tts-player-stream' } @INTERVAL ) >= 3,
        'stream ticks use the typed interval helper'
    );
}

##[ known stream lead is included in the estimated end ]######################
{
    fresh();
    play('r1');
    finish_active();
    my $held = $data{'tts'}{'player'}{'held'};
    $held->{'fed'}    = 16000 * 3;
    $held->{'opened'} = $code{'base.time.steady'}->() - 2.25;
    play('r2');
    my $entry = $data{'tts'}{'play'}{'active'};
    ok( abs( $entry->{'stream_offset'} - 0.75 ) < 0.001,
        'estimate lead comes from fed bytes ahead of the steady clock' );
    my $first_write = $NOW;

    while ( not defined $entry->{'play_end'} ) {
        stream_step();
    }
    my $expected
        = $first_write + ( $entry->{'stream_offset'} + 0.1 + 0.020 ) * 4200;
    ok( abs( $entry->{'play_end'} - $expected ) < 1,
        'estimated end includes the known lead and measured output delay' );
    finish_active();
}

##[ a pending lead plus phrase flush is counted only once ]###################
{
    fresh();
    play('r1');
    my $entry = $data{'tts'}{'play'}{'active'};
    my $held  = $data{'tts'}{'player'}{'held'};
    delete $entry->{'play_end'};
    $entry->{'written'}       = 0;
    $entry->{'start_pending'} = 800;
    $entry->{'start_position'}
        = ( $entry->{'start_fed'} + 800 ) / $held->{'byte_rate'};
    $entry->{'end_position'} = $entry->{'start_position'}
        + $entry->{'pcm_bytes'} / $held->{'byte_rate'};
    $held->{'fed'}      = $entry->{'start_fed'};
    $held->{'chapters'} = [];
    $code{'tts.player.note'}
        ->( qw| stdin_write |, { 'bytes' => 1200 }, $entry->{'handle'} );
    ok( $entry->{'written'} == 400 && !defined $entry->{'play_end'},
        'a mixed flush subtracts its pending lead prefix'
    );
    $code{'tts.player.note'}
        ->( qw| stdin_write |, { 'bytes' => 1200 }, $entry->{'handle'} );
    my $expected = ( $entry->{'start_fed'} + 2400 ) / $held->{'byte_rate'};
    ok( $entry->{'written'} == $entry->{'pcm_bytes'}
            && $held->{'fed'} == $entry->{'start_fed'} + 2400
            && abs( $entry->{'end_position'} - $expected ) < 0.000001,
        'pending and flushed bytes enter the stream ledger once'
    );
}

##[ fake ipc position finishes exactly at the phrase byte offset ]############
{
    fresh();
    play('r1');
    my $entry = $data{'tts'}{'play'}{'active'};
    while ( not defined $entry->{'play_end'} ) {
        stream_step();
    }
    my $held   = $data{'tts'}{'player'}{'held'};
    my $target = $held->{'fed'} / $held->{'byte_rate'};
    ok( abs( $entry->{'end_position'} - $target ) < 0.000001,
        'phrase end position is its exact accepted stream byte offset'
    );
    my $real_ipc = $code{'tts.player.ipc_position'};
    $code{'tts.player.ipc_position'} = sub {$target};
    my $timer = latest_timer('tts.player.pos_tick');
    fire_timer($timer);
    ok( !defined $data{'tts'}{'play'}{'active'}
            && $data{'tts'}{'stats'}{'play_end'}{'mpv'} == 1,
        'fake watcher event ends the play through mpv at the target offset'
    );
    $code{'tts.player.ipc_position'} = $real_ipc;
}

##[ stream and estimate deadlines yield to advancing mpv positions ]##########
{
    fresh();
    play('r1');
    my $entry = $data{'tts'}{'play'}{'active'};
    while ( not defined $entry->{'play_end'} ) {
        stream_step();
    }
    my $real_ipc = $code{'tts.player.ipc_position'};
    my $pos      = $entry->{'end_position'} / 3;
    $code{'tts.player.ipc_position'} = sub {$pos};
    fire_timer( latest_timer('tts.player.pos_tick') );
    $NOW = $entry->{'play_end'} + 42;
    my $held    = $data{'tts'}{'player'}{'held'};
    my $fed     = $held->{'fed'};
    my $pending = length $entry->{'handle'}{'pend_in'};
    fire_timer( latest_timer('tts.player.stream_tick') );
    ok(
        (   $held->{'fed'} > $fed
                or length( $entry->{'handle'}{'pend_in'} ) > $pending
        ),
        'observer wait feeds trailing noise through the phrase offset'
    );
    ok( defined $data{'tts'}{'play'}{'active'}
            && !( $data{'tts'}{'stats'}{'play_end'}{'estimate'} // 0 ),
        'stream deadline does not end a phrase with an active observer'
    );
    $pos += $entry->{'end_position'} / 3;
    fire_timer( latest_timer('tts.player.pos_tick') );
    ok( defined $data{'tts'}{'play'}{'active'}
            && !( $data{'tts'}{'stats'}{'play_end'}{'estimate'} // 0 ),
        'advancing mpv position continues beyond the estimated deadline'
    );
    $pos = $entry->{'end_position'};
    fire_timer( latest_timer('tts.player.pos_tick') );
    ok( !defined $data{'tts'}{'play'}{'active'}
            && $data{'tts'}{'stats'}{'play_end'}{'mpv'} == 1,
        'the later mpv observation completes the same phrase'
    );
    $code{'tts.player.ipc_position'} = $real_ipc;
}

##[ a stopped mpv position retains the estimated fallback ]###################
{
    fresh();
    play('r1');
    my $entry = $data{'tts'}{'play'}{'active'};
    while ( not defined $entry->{'play_end'} ) {
        stream_step();
    }
    my $real_ipc = $code{'tts.player.ipc_position'};
    my $pos      = $entry->{'end_position'} / 2;
    $code{'tts.player.ipc_position'} = sub {$pos};
    fire_timer( latest_timer('tts.player.pos_tick') );
    $NOW = $entry->{'play_end'};
    fire_timer( latest_timer('tts.player.pos_tick') );
    ok( !defined $data{'tts'}{'play'}{'active'}
            && $data{'tts'}{'stats'}{'play_end'}{'estimate'} == 1,
        'unchanged mpv position uses the estimate after its deadline'
    );
    $code{'tts.player.ipc_position'} = $real_ipc;
}

##[ mpv observe_property supplies push positions ]############################
{
    fresh();
    play('r1');
    my $entry = $data{'tts'}{'play'}{'active'};
    while ( not defined $entry->{'play_end'} ) {
        stream_step();
    }
    my $held = $data{'tts'}{'player'}{'held'};
    my $path = "$tmp/held-mpv-observe.sock";
    $data{'tts'}{'path'}{'held_mpv_socket'} = $path;
    my $server = IO::Socket::UNIX->new(
        qw| Type |   => Socket::SOCK_STREAM(),
        qw| Local |  => $path,
        qw| Listen | => 1
    ) or die "ipc listener : $OS_ERROR";
    my $pending = $code{'tts.player.ipc_position'}->($held);
    ok( $pending == -1, 'observer waits for its first pushed position' );
    my $peer = $server->accept() or die "ipc accept : $OS_ERROR";
    $peer->autoflush(1);
    my $request = '';
    sysread $peer, $request, 4096;
    ok( $request =~ m{"command":\["observe_property",96,"playback-time"\]},
        'ipc subscribes instead of polling get_property' );
    my $target = $entry->{'end_position'};
    print {$peer} qq|{"request_id":96,"error":"success"}\n|;
    print {$peer}
        qq|{"event":"property-change","id":96,"name":"playback-time","data":$target}\n|;
    my $pos = $code{'tts.player.ipc_position'}->($held);
    ok( defined $pos && abs( $pos - $target ) < 0.000001,
        'property-change events update the held stream position'
    );
    close $peer;
    close $server;
}

##[ dead ipc socket falls back for one phrase, then retries ]#################
{
    fresh();
    play('r1');
    my $entry = $data{'tts'}{'play'}{'active'};
    while ( not defined $entry->{'play_end'} ) {
        stream_step();
    }
    my $timer = latest_timer('tts.player.pos_tick');
    fire_timer($timer);
    my $logs = grep { $ARG =~ m{position unavailable} } @LOG;
    ok( $entry->{'ipc_fallback'}
            && !$data{'tts'}{'player'}{'held'}{'ipc_fallback'}
            && $logs == 1,
        'dead socket selects the estimate for this phrase only'
    );
    ok( finish_active() && $data{'tts'}{'stats'}{'play_end'}{'estimate'} == 1,
        'dead socket phrase finishes at the estimated deadline'
    );
    play('r2');
    $entry = $data{'tts'}{'play'}{'active'};

    while ( not defined $entry->{'play_end'} ) {
        stream_step();
    }
    my $real_ipc = $code{'tts.player.ipc_position'};
    $code{'tts.player.ipc_position'} = sub { $entry->{'end_position'} };
    $timer = latest_timer('tts.player.pos_tick');
    fire_timer($timer);
    ok( !defined $data{'tts'}{'play'}{'active'}
            && $data{'tts'}{'stats'}{'play_end'}{'mpv'} == 1,
        'the next phrase retries ipc and can finish through mpv'
    );
    $code{'tts.player.ipc_position'} = $real_ipc;
}

##[ chapters keep the last thirteen phrase stream ranges ]####################
{
    fresh();
    for my $n ( 1 .. 14 ) {
        play( 'r' . ( ( $n - 1 ) % 3 + 1 ) );
        finish_active() or last;
    }
    my $chapters = $data{'tts'}{'player'}{'held'}{'chapters'};
    ok( @{$chapters} == 13
            && $chapters->[0]{'ref'} eq qw| r2 |
            && $chapters->[-1]{'ref'} eq qw| r2 |,
        'chapter history drops the oldest phrase beyond thirteen'
    );
    my $ranges = 1;
    for my $n ( 0 .. $#{$chapters} ) {
        my $chapter = $chapters->[$n];
        $ranges = 0 if $chapter->{'end'} <= $chapter->{'start'};
        $ranges = 0
            if $n > 0
            and $chapter->{'start'} < $chapters->[ $n - 1 ]{'end'};
    }
    ok( $ranges, 'chapter start and end offsets are ordered stream time' );
    my $status = $code{'tts.status.all'}->();
    ok( $status =~ m{chapters : 13}
            && $status =~ m|chapter : ref=r2 start=\d+\.\d{3} end=\d+\.\d{3}|,
        'tts status shows phrase references and stream ranges'
    );
}

##[ stop drops unwritten phrase bytes and keeps the stream ]##################
{
    my $refs = fresh();
    my $pcm  = pack( 's<*', (1400) x 32_000 );
    $refs->{'r1'}{'file'}                   = put_pcm( 'long', $pcm );
    $refs->{'r1'}{'render_profile'}{'rate'} = 8000;
    $RELEASE                                = "$tmp/release-player";
    play('r1');
    my $entry = $data{'tts'}{'play'}{'active'};
    my $h     = $entry->{'handle'};

    for ( 1 .. 100 ) {
        last
            if $entry->{'sent'} >= $entry->{'pcm_bytes'}
            and length $h->{'pend_in'};
        stream_step();
    }
    ok( length $h->{'pend_in'} > 0,
        'gated fake player leaves phrase bytes queued' );
    my $written = $entry->{'written'};
    $code{'tts.player.stop'}->('stopped');
    ok( !defined $data{'tts'}{'play'}{'active'}
            && !length $h->{'pend_in'}
            && $data{'tts'}{'player'}{'held'}{'handle'} == $h,
        'stop drops the rest without closing the held player'
    );
    open my $release, '>:raw', $RELEASE or die "release : $OS_ERROR";
    close $release;
    ok( wait_capture( $h, $written + 800 ),
        'fake player drained only bytes written before stop' );
    ok( index( capture($h), $pcm ) < 0,
        'the complete stopped phrase never reaches the player' );
    my $before = length capture($h);
    ## time passed : the lead over the wall clock is gone, noise tops it up ##
    $data{'tts'}{'player'}{'held'}{'opened'} -= 13;
    stream_step();
    ok( wait_capture( $h, $before + 1 ) && @CHILDREN == 1,
        'the same stream accepts noise after stop'
    );
}

##[ idle hold closes the player ]#############################################
{
    fresh();
    play('r1');
    my $h = $data{'tts'}{'play'}{'active'}{'handle'};
    finish_active();
    my $hold = latest_timer('tts.player.hold');
    ok( defined $hold && $hold->{'after'} == 780,
        'idle close uses the 13 minute tts-player-hold rhythm' );
    fire_timer($hold);
    ok( !defined $data{'tts'}{'player'}{'held'} && !defined $h->{'in'},
        'hold expiry closes the player input' );
    ok( wait_exit($h), 'fake player exits after the idle hold' );
}

##[ format change restarts with the new raw profile ]#########################
{
    my $refs = fresh();
    play('r1');
    my $h1 = $data{'tts'}{'play'}{'active'}{'handle'};
    finish_active();
    capture_path();
    $refs->{'r2'}{'render_profile'}{'rate'}     = 16000;
    $refs->{'r2'}{'render_profile'}{'channels'} = 2;
    play('r2');
    my $h2 = $data{'tts'}{'play'}{'active'}{'handle'};
    ok( @CHILDREN == 2 && $h1 != $h2 && !defined $h1->{'in'},
        'format change closes the old player and starts a new one'
    );
    my $cmd = join ' ', @{ $h2->{'cmd'} };
    ok( $cmd =~ m{rawaudio-rate=16000} && $cmd =~ m{rawaudio-channels=2},
        'new player carries the changed rate and channel count'
    );
    finish_active();
    wait_exit($h1);
}

##[ one held restart, then per-phrase fallback ]##############################
{
    fresh();
    play('r1');
    my $h1 = $data{'tts'}{'play'}{'active'}{'handle'};
    capture_path();
    kill_held($h1);
    my $entry = $data{'tts'}{'play'}{'active'};
    my $h2    = $entry->{'handle'};
    ok( @CHILDREN == 2 && $entry->{'held'} && $h1 != $h2,
        'first child death requeues the phrase into one held restart'
    );
    capture_path();
    kill_held($h2);
    $entry = $data{'tts'}{'play'}{'active'};
    ok( @CHILDREN == 3
            && !$entry->{'held'}
            && $data{'tts'}{'player'}{'held_disabled'},
        'second child death switches to the per-phrase fallback'
    );
    ok( $entry->{'handle'}{'cmd'}[-1] ne '-',
        'fallback player reads its own phrase file'
    );
    $code{'tts.player.note'}->( 'exit', { 'exit' => 0 }, $entry->{'handle'} );
    $code{'stream_child.gone'}->( $entry->{'handle'}, 'eof' );
    ok( !defined $data{'tts'}{'play'}{'active'},
        'fallback phrase completes through the old gone path' );
}

##[ held off selects the old path directly ]##################################
{
    my $refs = fresh();
    $data{'tts'}{'cfg'}{'player'}{'held'} = 0;
    play('r1');
    my $entry = $data{'tts'}{'play'}{'active'};
    ok( !$entry->{'held'} && @CHILDREN == 1,
        'held zero selects per-phrase playback'
    );
    ok( defined $entry->{'lead_file'} && -f $entry->{'lead_file'},
        'legacy padding remains on the per-phrase path'
    );
    $code{'stream_child.gone'}->( $entry->{'handle'}, 'eof' );
    ok( !defined $entry->{'lead_file'},
        'legacy padding copy is removed with its player' );
}

for my $h (@CHILDREN) {
    next if ( $h->{'pid'} // 0 ) < 2;
    kill 'KILL', -$h->{'pid'};
    waitpid( $h->{'pid'}, WNOHANG );
    close $h->{'in'} if defined $h->{'in'};
}

say "\npassed $pass failed $fail";
say '# live only : real mpv and device latency, audible first syllable,';
say '# immediate audible cut, root before drop_privs and real file modes,';
say '# CORE::stat cache checks, event watcher ordering and child reaping';
exit( $fail ? 1 : 0 );

#,,,,,,,,,..,,..,,,,,,.,,,,,,,.,.,,.,,,,,,,,,,..,,...,...,..,,,.,,,,.,,..,..,,
#6ZVJPKKIYZNODH6YWKDQZU3UZCYKHUAP5QJW2DZJH522GLFYPVMUEIBTOACETKSTP44WB777JYKE2
#\\\|HFSZQFEMXRONC5R5UNLZICIH73TYRMI4RBXRZHEMSMQTPVSDTDL \ / AMOS7 \ YOURUM ::
#\[7]7SH7F57L5DH67MQDNPJZYNRUJUWTPNVZQRSRJCRRSBOR6MLNUSBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
