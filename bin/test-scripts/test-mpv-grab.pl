#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use FindBin qw| $RealBin |;

use constant TRUE  => 5;
use constant FALSE => 0;
use constant τ     => 8 * atan2( 1, 1 );

my $root = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );
our %code;
our %data;
our $call;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub translate_code {
    my $source = shift;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>(?=\s*->)|"\$code{$1}"|eg;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>|"\$code{$1}->()"|eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $source =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $source;
}

my $load_count = 0;

sub load_module {
    my $name = shift;
    $load_count++;
    say "# module $load_count $name" if $ENV{'DEBUG_MPV_GRAB'};
    my $path = File::Spec->catfile( $root, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $source = <$fh>;
    close $fh;
    $source =~ s{\n#[^\n]*\z}{\n} while $source =~ m{\n#[,\[\\|:][^\n]*\z};
    my @segments = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $source, -1;

    for ( my $index = 0; $index < @segments; $index += 2 ) {
        $segments[$index] = translate_code( $segments[$index] );
    }
    my $sub = eval "use utf8; use open qw| :encoding(UTF-8) "
        . "|; sub { ${\(join '', @segments)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

## mpv.grab.* with a fake mpv : a small perl script speaking mpv's ipc on ##
## the inherited fd [ --input-ipc-client=fd://N ], writing a fake png per ##
## screenshot-to-file -- spawn, socketpair, fork \ exec run for real,     ##
## timers are driven by hand                                              ##

use File::Temp qw| tempdir |;
use IO::Select;
use JSON::XS;

package Fake::Watcher {

    sub new {
        my ( $class, %a ) = @_;
        return bless { 'active' => 1, %a }, $class;
    }
    sub is_active { return shift->{'active'} }
    sub cancel    { shift->{'active'} = 0; return }
    sub w         { return shift }
    sub data      { return shift->{'data'} }
    sub fd        { return shift->{'fd'} }
}

my $tmp      = tempdir( CLEANUP => 1 );
my $fake_mpv = "$tmp/fake-mpv";
open my $fake_fh, '>', $fake_mpv or die $OS_ERROR;
print {$fake_fh} <<'FAKE';
#!/usr/bin/env perl
use strict; use warnings; use IO::Handle;
my ($fd) = map { m|^--input-ipc-client=fd://(\d+)$| ? $1 : () } @ARGV;
open my $ipc, '+<&=', $fd or die "no fd $fd";
$ipc->autoflush(1);
open my $argv_out, '>', "$ENV{FAKE_DIR}/argv.$$"; print {$argv_out} join( "\n", @ARGV ), "\n"; close $argv_out;
exit 3 if $ENV{FAKE_NOPLAY};
print {$ipc} qq|{"event":"file-loaded"}\n{"event":"playback-restart"}\n|;
my $shots = 0;
while ( my $line = <$ipc> ) {
    my ($id) = $line =~ m|"request_id":(\d+)|;
    if ( $line =~ m|"screenshot-to-file","([^"]+)"| ) {
        my $path = $1;
        if ( $ENV{FAKE_FAIL} ) { print {$ipc} qq|{"request_id":$id,"error":"error running command"}\n|; next }
        open my $png, '>', $path; print {$png} 'x' x ( $ENV{FAKE_SIZE} // 1000 ); close $png;
        print {$ipc} qq|{"data":null,"request_id":$id,"error":"success"}\n|;
        if ( $ENV{FAKE_END} and ++$shots >= $ENV{FAKE_END} ) {
            print {$ipc} qq|{"event":"end-file","reason":"eof"}\n|; exit 0;
        }
    } elsif ( defined $id ) {
        print {$ipc} qq|{"request_id":$id,"error":"success"}\n|;
    }
}
exit 0;
FAKE
close $fake_fh;
chmod 0755, $fake_mpv;
$ENV{'FAKE_DIR'} = $tmp;

my ( @timers, @ios, @replies, @logs );
$code{'base.log'}  = sub { push @logs, [@ARG]; return 1 };
$code{'base.logs'} = sub {
    my $level = $ARG[0] =~ m|^\d$| ? shift : 1;
    my $fmt   = shift;
    push @logs, [ $level, sprintf $fmt, @ARG ];
    return 1;
};
$code{'event.add_timer'} = sub {
    my $t = Fake::Watcher->new( %{ $ARG[0] } );
    push @timers, $t;
    return $t;
};
$code{'event.add_io'} = sub {
    my $w = Fake::Watcher->new( %{ $ARG[0] } );
    push @ios, $w;
    return $w;
};
$code{'base.callback.cmd_reply'}     = sub { push @replies, [@ARG]; return };
$code{'base.zenki.report_child_pid'} = sub {return};
$code{'base.waitpid'}                = sub { return waitpid( $ARG[0], 1 ) };
$code{'base.cnt_s'}                  = sub { return $ARG[0] == 1 ? '' : 's' };
$code{'base.assert.harmony'}         = sub { return 1 };
$code{'file.make_path'} = sub { system 'mkdir', '-p', $ARG[0]; return };
$code{'base.required_bin_path'} = sub { return '/usr/bin/' . $ARG[0] };
my $ntime_seq = 0;
$code{'base.ntime.b32'}     = sub { return sprintf 'NT%05u', ++$ntime_seq };
$code{'mpv.cmd.screenshot'} = sub { return { 'mode' => 'player-shot' } };
$code{'mpv.json.command'}   = sub {
    my $id = shift;
    return JSON::XS->new->encode(
        { 'command' => [@ARG], 'request_id' => $id } ) . "\n";
};

load_module($ARG) for qw| base.interval.next base.interval.rhythm.non-linear
    mpv.grab.parse_args mpv.grab.choose_output mpv.grab.params mpv.grab.spawn
    mpv.grab.send mpv.grab.handler.ipc mpv.grab.video_ready
    mpv.grab.handler.start_timeout mpv.grab.handler.tick mpv.grab.arm_tick
    mpv.grab.request_frame mpv.grab.frame_done mpv.grab.next_round
    mpv.grab.burst.next mpv.grab.moment.note mpv.grab.moment.reply
    mpv.grab.moment.close mpv.grab.moment.handler.write mpv.cmd.grab-moment
    mpv.grab.stop_process
    mpv.grab.start_output mpv.grab.start_xvfb mpv.grab.handler.xvfb_ready
    mpv.grab.finish mpv.cmd.grab-start mpv.cmd.grab-stop mpv.cmd.grab-list
    mpv.cmd.grab-now |;

foreach my $cmd (qw| grab-start grab-stop grab-list grab-now |) {
    my $inner = $code{"mpv.cmd.$cmd"};
    $code{"mpv.cmd.$cmd"} = sub { local $call = shift; $inner->() };
}

sub reset_state {
    %data = (
        'system' => {
            'path'      => { 'zenka-dirs' => { 'var_P7' => "$tmp/var" } },
            'zenka'     => { 'name'       => 'mpv' },
            'kill_list' => [],
        },
        'mpv' => {
            'bin_path' => $fake_mpv,
            'json'     => { 'parser' => JSON::XS->new }
        },
        'base' => {
            'interval' => {
                'cfg' => {
                    'type' => {
                        'mpv-grab' => {
                            'start'      => 13,
                            'factor'     => 1.3,
                            'cap'        => 55,
                            'cap_jitter' => 13
                        },
                        'mpv-grab-start-wait' =>
                            { 'start' => 89, 'cap' => 89 },
                    }
                }
            }
        },
    );
    @timers = @ios = @replies = @logs = ();
    delete @ENV{qw| FAKE_END FAKE_FAIL FAKE_NOPLAY FAKE_SIZE |};
    return;
}

sub sessions { return $data{'mpv'}{'grab'}{'sessions'} // {} }

## feed every readable ipc watcher to its handler until quiet ##
sub pump {
    my $quiet_for = shift // 0.4;
    my $deadline  = time + 5;
    while ( time < $deadline ) {
        my @live = grep { $ARG->is_active and defined $ARG->fd } @ios;
        last if not @live;
        my $sel   = IO::Select->new( map { $ARG->fd } @live );
        my @ready = $sel->can_read($quiet_for);
        last if not @ready;
        foreach my $fh (@ready) {
            my ($w) = grep { $ARG->fd == $fh and $ARG->is_active } @live;
            $code{ $w->{'handler'} }->($w) if $w;
        }
    }
    return;
}

sub fire_tick {
    my ($t) = grep {
        $ARG->is_active and $ARG->{'handler'} eq 'mpv.grab.handler.tick'
        }
        reverse @timers;
    return 0 if not $t;
    $t->cancel;
    $code{ $t->{'handler'} }->($t);
    return 1;
}

sub frames_in { my $d = shift; my @f = glob "$d/*.png"; return scalar @f }

## [ 1 ] argument parsing ##
reset_state();
my $p = $code{'mpv.grab.parse_args'}
    ->('https://x.test/watch?v=a=b every=2m count=7 display=@');
ok( $p->{'source'} eq 'https://x.test/watch?v=a=b',
    'url with = stays whole' );
ok( $p->{'every'} == 120 && $p->{'count'} == 7 && $p->{'display'} eq '@',
    'every \ count \ display parsed' );
ok( defined $code{'mpv.grab.parse_args'}->('a every=0.2')->{'error'},
    'every below a second refused' );
ok( defined $code{'mpv.grab.parse_args'}->('')->{'error'},
    'no source refused' );

## [ 2 ] headless option choice ##
my $o = $code{'mpv.grab.choose_output'}->(undef);
ok( $o->{'vo'} eq 'null' && !$o->{'xvfb'}, 'no display : vo null, headless' );
$o = $code{'mpv.grab.choose_output'}->('@');
ok( $o->{'vo'} eq 'x11' && $o->{'xvfb'}, 'display=@ : own xvfb' );
$o = $code{'mpv.grab.choose_output'}->(':7');
ok( $o->{'display'} eq ':7' && !$o->{'xvfb'}, 'display=:7 : that display' );
my $argv = $code{'mpv.grab.params'}
    ->( { 'vo' => 'null', 'fd' => 9, 'source' => '-x' } );
ok( ( grep { $ARG eq '--demuxer-max-back-bytes=0MiB' } @$argv )
        && ( grep { $ARG eq '--cache-pause=no' } @$argv ),
    'live edge : no back buffer, no cache pause'
);
ok( $argv->[-2] eq '--' && $argv->[-1] eq '-x', 'source after --' );

## [ 3 ] start, first frame on playback, interval, list, stop ##
reset_state();
open my $src, '>', "$tmp/clip.mp4";
close $src;
my $r = $code{'mpv.cmd.grab-start'}
    ->( { 'args' => "$tmp/clip.mp4", 'reply_id' => 1 } );
ok( $r->{'mode'} eq 'true' && $r->{'data'} =~ m|headless|,
    'grab-start replies headless' );
my ($sid) = keys %{ sessions() };
my $s = sessions()->{$sid};
ok( $s->{'pid'} && kill( 0, $s->{'pid'} ), 'own mpv process runs' );
ok( ( grep { $ARG == $s->{'pid'} } $data{'system'}{'kill_list'}->@* ),
    'pid on the kill list' );
pump();
ok( $s->{'state'} eq 'grabbing' && $s->{'frames'} == 1,
    'first frame after playback-restart' );
ok( frames_in( $s->{'dir'} ) == 1, 'frame file in the session dir' );
my @delays = map { $ARG->{'after'} }
    grep { $ARG->{'handler'} eq 'mpv.grab.handler.tick' } @timers;
ok( @delays == 1 && $delays[0] == 13,
    'first round from base.interval.next [ 13 s ]' );
fire_tick();
pump();
fire_tick();
pump();
@delays = map { $ARG->{'after'} }
    grep { $ARG->{'handler'} eq 'mpv.grab.handler.tick' } @timers;
ok( $s->{'frames'} == 3 && $delays[1] > $delays[0] && $delays[2] > $delays[1],
    'interval grows, not linear'
);
my $list = $code{'mpv.cmd.grab-list'}->( {} );
ok( $list->{'data'} =~ m|^\Q$sid\E\tgrabbing\t3/377\t|, 'grab-list row' );

## grab-now : deferred, answered with the path ##
$r = $code{'mpv.cmd.grab-now'}->( { 'args' => $sid, 'reply_id' => 42 } );
ok( $r->{'mode'} eq 'deferred', 'grab-now deferred' );
pump();
ok(
    (   grep {
                   $ARG->[0] == 42
                && $ARG->[1]{'mode'} eq 'true'
                && -f $ARG->[1]{'data'}
        } @replies
    ),
    'grab-now answered with a frame path'
);
ok( $code{'mpv.cmd.grab-now'}->( {} )->{'mode'} eq 'player-shot',
    'grab-now without session : the player screenshot'
);

my $pid = $s->{'pid'};
$r = $code{'mpv.cmd.grab-stop'}->( { 'args' => $sid } );
ok( $r->{'mode'} eq 'true' && !exists sessions()->{$sid},
    'grab-stop ends the session' );
select undef, undef, undef, 0.3;
waitpid $pid, 1;
ok( !kill( 0, $pid ), 'grab mpv gone after stop' );
ok( !( grep { $ARG == $pid } $data{'system'}{'kill_list'}->@* ),
    'pid left the kill list' );

## [ 4 ] cap : count= ##
reset_state();
$code{'mpv.cmd.grab-start'}
    ->( { 'args' => "$tmp/clip.mp4 count=2", 'reply_id' => 1 } );
($sid) = keys %{ sessions() };
pump();
fire_tick();
pump();
ok( !exists sessions()->{$sid}, 'count cap ends the session' );
ok(
    (   grep { $ARG->[0] == 1 && $ARG->[1] =~ m|cap reached \[ 2 frames \]| }
            @logs
    ),
    'cap logged at level 1'
);

## size cap ##
reset_state();
$data{'mpv'}{'grab'}{'max_mib'} = 0.002;    ## ~2 kB ##
$ENV{'FAKE_SIZE'} = 1500;
$code{'mpv.cmd.grab-start'}
    ->( { 'args' => "$tmp/clip.mp4", 'reply_id' => 1 } );
($sid) = keys %{ sessions() };
pump();
fire_tick();
pump();
ok( !exists sessions()->{$sid}
        && ( grep { $ARG->[1] =~ m|cap reached \[ 0.0 MiB \]| } @logs ),
    'size cap ends the session'
);

## [ 5 ] stream end : mpv exits, session ends itself, player state ##
## untouched                                                       ##
reset_state();
$data{'mpv'}{'socket'} = 'player-socket';
$data{'mpv'}{'pid'}    = 4242;
$ENV{'FAKE_END'}       = 2;
$code{'mpv.cmd.grab-start'}
    ->( { 'args' => "$tmp/clip.mp4", 'reply_id' => 1 } );
($sid) = keys %{ sessions() };
pump();
$r = $code{'mpv.cmd.grab-now'}->( { 'args' => $sid, 'reply_id' => 77 } );
pump();
ok( !exists sessions()->{$sid}, 'stream end ends the session' );
ok( ( grep { $ARG->[1] =~ m|grab ended : stream ended| } @logs ),
    'logged as stream ended' );
ok( $data{'mpv'}{'socket'} eq 'player-socket' && $data{'mpv'}{'pid'} == 4242,
    "the user's player state untouched"
);
ok( ( grep { $ARG->[0] == 77 } @replies ),
    'pending grab-now got its answer' );

## [ 5b ] a moment : position, the time after it, one clip ##
reset_state();
{
    my @sent;
    local $code{'mpv.grab.send'}
        = sub { push @sent, [@ARG]; return 100 + @sent };
    ok( $code{'mpv.cmd.grab-moment'}->( {} )->{'mode'} eq 'false',
        'moment : no session, no clip' );
    mkdir "$tmp/moment";
    my $s = $data{'mpv'}{'grab'}{'sessions'}{'mo'} = {
        'sid'     => 'mo',
        'dir'     => "$tmp/moment",
        'state'   => 'grabbing',
        'started' => 1,
        'pending' => {}
    };
    my $answer = sub {
        my ( $ok, $value ) = @ARG;
        my ($id) = keys $s->{'pending'}->%*;
        $code{'mpv.grab.moment.reply'}
            ->( 'mo', delete $s->{'pending'}{$id}, $ok, $value );
    };
    my $noted = $code{'mpv.cmd.grab-moment'}->( { 'args' => '' } );
    ok( $noted->{'mode'} eq 'true' && $sent[0][2] eq 'time-pos',
        'moment : the playing session is asked for its position'
    );
    $answer->( 5, 100 );
    my ($t) = grep { $ARG->{'handler'} =~ m|moment| } @timers;
    ok( $t && $t->{'after'} == 24, 'moment : waits the time after it' );
    $code{'mpv.cmd.grab-moment'}->( { 'args' => 'mo key' } );
    $answer->( 5, 110 );
    ok( $s->{'moment'}{'from'} == 76
            && $s->{'moment'}{'to'} == 134
            && $s->{'moments'} == 1,
        'moment : a second one makes the same clip longer'
    );
    $code{'mpv.cmd.grab-moment'}->( { 'args' => 'mo' } );
    $answer->( 5, 160 );
    ok( $s->{'moment'}{'to'} == 165, 'moment : up to the longest clip' );
    $code{'mpv.grab.moment.handler.write'}->( $s->{'moment'}{'timer'} );
    my $dump = $sent[-1];
    ok( $dump->[1] eq 'dump-cache'
            && $dump->[2] eq '76.000'
            && $dump->[3] eq '165.000',
        'moment : the clip is written from the buffer'
    );
    open my $fh, '>', $dump->[4];
    print {$fh} 'x' x 100;
    close $fh;
    $answer->( 5, undef );
    open $fh, '<', "$tmp/moment/moments.index";
    my $line = readline $fh;
    close $fh;
    ok( $line =~ m|^\S+ cause=asked seconds=89\.0 end=\d+ bytes=100$|
            && !defined $s->{'moment'},
        'moment : listed with its cause, time and length'
    );
    $code{'mpv.cmd.grab-moment'}->( { 'args' => 'mo' } );
    $answer->( 5, 5 );
    ok( $s->{'moment'}{'from'} == 0, 'moment : never before the start' );
    delete sessions()->{'mo'};
}

## pending grab-now answered when the session ends under it ##
reset_state();
$code{'mpv.cmd.grab-start'}
    ->( { 'args' => "$tmp/clip.mp4", 'reply_id' => 1 } );
($sid) = keys %{ sessions() };
pump();
$code{'mpv.cmd.grab-now'}->( { 'args' => $sid, 'reply_id' => 88 } );
$code{'mpv.cmd.grab-stop'}->( { 'args' => $sid } );
ok( ( grep { $ARG->[0] == 88 && $ARG->[1]{'mode'} eq 'false' } @replies ),
    'open grab-now answered false on stop' );

## a write to a dead grab mpv survives [ no SIGPIPE exit ] ##
reset_state();
$code{'mpv.cmd.grab-start'}
    ->( { 'args' => "$tmp/clip.mp4", 'reply_id' => 1 } );
($sid) = keys %{ sessions() };
pump();
$s = sessions()->{$sid};
kill 9, $s->{'pid'};
waitpid $s->{'pid'}, 0;
local $SIG{'PIPE'} = sub { die "sigpipe reached the zenka\n" };
my $id = eval { $code{'mpv.grab.send'}->( $sid, 'get_property', 'pid' ) };
ok( !$EVAL_ERROR && !defined $id,
    'write to a dead mpv returns undef, no SIGPIPE' );
pump();
ok( !exists sessions()->{$sid}, 'eof of a killed mpv ends the session' );

## [ 6 ] never plays : start deadline ##
reset_state();
$ENV{'FAKE_NOPLAY'} = 1;
$code{'mpv.cmd.grab-start'}
    ->( { 'args' => "$tmp/clip.mp4", 'reply_id' => 1 } );
($sid) = keys %{ sessions() };
my ($deadline)
    = grep { $ARG->{'handler'} eq 'mpv.grab.handler.start_timeout' } @timers;
ok( $deadline && $deadline->{'after'} == 89,
    'start deadline from base.interval.next'
);
pump();
ok( !exists sessions()->{$sid}
        && ( grep { $ARG->[1] =~ m|source did not play| } @logs ),
    'mpv gone before video : session ends'
);

## [ 7 ] headless frame fails : xvfb fallback once ##
reset_state();
$ENV{'FAKE_FAIL'} = 1;
my $xvfb_called = 0;
my $real_xvfb   = $code{'mpv.grab.start_xvfb'};
$code{'mpv.grab.start_xvfb'} = sub { $xvfb_called++; return 1 };
$code{'mpv.cmd.grab-start'}
    ->( { 'args' => "$tmp/clip.mp4", 'reply_id' => 1 } );
($sid) = keys %{ sessions() };
pump();
$s = sessions()->{$sid};
ok( $xvfb_called == 1 && $s->{'vo'} eq 'x11' && $s->{'fallback_tried'},
    'failed null frame : falls back to an own xvfb' );
$code{'mpv.grab.start_xvfb'} = $real_xvfb;
$code{'mpv.grab.finish'}->( $sid, 'test end' );

## every= : own interval type, removed at the end ##
reset_state();
$code{'mpv.cmd.grab-start'}
    ->( { 'args' => "$tmp/clip.mp4 every=21", 'reply_id' => 1 } );
($sid) = keys %{ sessions() };
pump();
my ($tick) = grep { $ARG->{'handler'} eq 'mpv.grab.handler.tick' } @timers;
ok( $tick
        && $tick->{'after'} > 19
        && $tick->{'after'} < 23
        && $tick->{'after'} != 21,
    'every=21 : about 21 s, jittered'
);
$code{'mpv.cmd.grab-stop'}->( { 'args' => 'all' } );
ok( !exists $data{'base'}{'interval'}{'cfg'}{'type'}{"mpv-grab-$sid"},
    'session interval type removed' );

## argv as mpv got it ##
my ($argv_file) = glob "$tmp/argv.*";
open my $af, '<', $argv_file;
my @got = map { chomp; $ARG } <$af>;
close $af;
ok( ( grep { $ARG eq '--vo=null' } @got )
        && ( grep {m|^--input-ipc-client=fd://\d+$|} @got ),
    'fake mpv got vo null + ipc fd'
);

## [ live ] MPV_GRAB_LIVE=1 : the same modules with the real mpv + Xvfb ##
if ( $ENV{'MPV_GRAB_LIVE'} ) {
    my $clip = "$tmp/live.mp4";
    system(
        'ffmpeg',
        qw| -loglevel error -y -f lavfi -i testsrc=size=640x360:rate=25 -t 4 |,
        $clip
    );
    foreach my $display ( undef, '@', $ENV{'MPV_GRAB_DISPLAY'} // () ) {
        reset_state();
        $data{'mpv'}{'bin_path'} = '/usr/bin/mpv';
        my $args = $clip . ( defined $display ? " display=$display" : '' );
        my $res  = $code{'mpv.cmd.grab-start'}
            ->( { 'args' => $args, 'reply_id' => 1 } );
        my ($lsid) = keys %{ sessions() };
        my $ls = sessions()->{$lsid};
        my $label
            = !defined $display ? 'headless'
            : $display eq '@'   ? 'xvfb'
            :                     "display $display";
        pump(1.5);
        ok( ( $ls->{'frames'} // 0 ) >= 1,
            "live $label : first real frame [ $res->{'data'} ]" );
        my $xpid = $ls->{'xvfb_pid'};
        fire_tick();
        pump(1.5);
        pump(3);    ## the 4 s clip ends : mpv exits ##
        ok( !exists sessions()->{$lsid},
            "live $label : clip end ends the session" );
        my @png = glob "$ls->{'dir'}/*.png";
        ok( @png >= 1 && ( -s $png[0] ) > 1000,
            "live $label : png on disk [ " . scalar(@png) . ' ]' );

        if ($xpid) {
            select undef, undef, undef, 0.3;
            waitpid $xpid, 1;
            ok( !kill( 0, $xpid ),
                'live xvfb : own Xvfb ended with the session' );
        }
    }
}

say "# $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,.,,..,,,,,,,..,..,,,..,,..,,,.,...,.,.,,..,..,,...,...,.,.,..,,..,,,..,.,,,
#F7KD5ZRC6UCKVYSIB7L2KCS3PIYUWOFJH5J6HDHZ6E6YSVRXC5RTOFEMGAMZAFSU4BKLKDQ4RJGPC
#\\\|3ZKNGIUBR4YOATVQVBWZXKA5XKBXQH37HFVB3FYEK66DE4FFO3N \ / AMOS7 \ YOURUM ::
#\[7]2GGMZHT3VFGKB2HTYN6IGV6YMNULJEN37FIMACPROMH5EOOYY2AA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
