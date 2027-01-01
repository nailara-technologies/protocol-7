#!/usr/bin/env perl
use v5.32;
use strict;
use English;
BEGIN { $| = 1 }
use warnings;

## tts zenka phase 2 : the s2 backend against a stub server. spawn args,    ##
## idle lease acquire \ grant \ renew \ release, urgent-shared admission    ##
## through an asynchronous models.gpu-lease-share ask                       ##
## [ hold while pending ], cold  start holds and timeouts, cpu fallback on  ##
## every failure path, first-audio latency per path.  compiles the real     ##
## src/tts.* modules with the phase 1 translator.  stubbed : routing, event ##
## loop, timers, stream_child, the gpu query, the clock.  no zenka, no      ##
## server started                                                           ##

use File::Spec;
use File::Temp qw| tempdir |;
use File::Find ();
use IO::Select;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;

BEGIN {
    my $root = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir(
                $RealBin, File::Spec->updir, File::Spec->updir
            )
        )
    );
    $main::root_path = $root;
    unshift @INC, "$root/data/lib-path/pm";
}
use Crypt::Misc qw| encode_b32r |;
use Digest::BMW;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root_path = $main::root_path;

our %data;
our %code;
our $call;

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
    my ( $name, $as ) = @ARG;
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
    my $translated = join '', @seg;
    my $sub        = eval "sub { $translated }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{ $as // $name } = $sub;
}

opendir( my $dh, "$root_path/src" ) or die;
my @tts = sort grep {m{\Atts\.}} readdir $dh;
closedir $dh;
load_module($ARG) for @tts;
load_module( 'base.chk-sum.bmw.512.B32', 'chk-sum.bmw.512.B32' );
ok( scalar(@tts) > 90, 'all tts modules compile [ ' . scalar(@tts) . ' ]' );

##[ stubs ]###################################################################

my $NOW = 4200 * 1_000_000;
my ( @LOG, @IDLE, @TIMERS, @CHILDREN, @SENT, @REPLIES, @KEYS, @BACKEND );
my $ROUTE_OK = 1;
my $SPAWN_OK = 1;

$code{'base.logs'} = sub {
    my ( $lvl, $fmt, @a ) = @ARG;
    push @LOG, sprintf( $fmt, map { $ARG // '' } @a );
    return TRUE;
};
$code{'base.log'}                = sub { push @LOG, $ARG[1] // ''; TRUE };
$code{'base.s_warn'}             = sub { push @LOG, $ARG[0] // ''; TRUE };
$code{'base.ntime'}              = sub {$NOW};
$code{'base.interval.next'}      = sub {1.3};
$code{'file.which'}              = sub {undef};
$code{'pulse.wsl.select_server'} = sub { return { 'native' => TRUE } };
$code{'event.add_idle'} = sub { push @IDLE, shift; return { 'idle' => 1 } };
$code{'event.add_timer'}
    = sub { push @TIMERS, shift; return { 'timer' => 1 } };
$code{'event.add_io'}       = sub { return undef };
$code{'stream_child.start'} = sub {
    my $in = shift;
    return { 'error' => 'spawn refused' } if not $SPAWN_OK;
    my $h = { %{$in}, 'stdin' => '', 'pid' => 4000 + @CHILDREN };
    push @CHILDREN, $h;
    return { 'ok' => TRUE, 'handle' => $h };
};
$code{'stream_child.write'}    = sub { $ARG[0]{'stdin'} .= $ARG[1]; TRUE };
$code{'stream_child.close_in'} = sub { $ARG[0]{'closed_in'} = TRUE; TRUE };
$code{'stream_child.gone'}     = sub {
    my ( $h, $reason ) = @ARG;
    return FALSE                              if $h->{'gone'}++;
    $code{ $h->{'on_gone'} }->( $reason, $h ) if defined $h->{'on_gone'};
    return TRUE;
};
$code{'stream_child.stop'} = sub {
    my $h = shift;
    $h->{'stopped'} = TRUE;
    return $code{'stream_child.gone'}->( $h, 'gone' );
};

$data{'tts'}{'clock'} = sub {$NOW};
$data{'tts'}{'test'}{'route_send'} = sub {
    my $p = shift;
    push @SENT, $p;
    return $ROUTE_OK;
};
$data{'tts'}{'test'}{'cmd_reply'} = sub { push @REPLIES, [@ARG]; TRUE };
$data{'tts'}{'test'}{'host_busy'} = FALSE;

## record every cache key input and every backend text ##
my $real_key = $code{'tts.cache.key'};
$code{'tts.cache.key'} = sub { push @KEYS, $ARG[0]; $real_key->(@ARG) };
my $real_stub = $code{'tts.backend.stub.start'};
$code{'tts.backend.stub.start'} = sub {
    push @BACKEND, $ARG[1];
    $real_stub->(@ARG);
};

sub run_idle {
    my $limit = shift // 100000;
    while ( @IDLE and $limit-- > 0 ) {
        my $w = shift @IDLE;
        $code{ $w->{'handler'} }->( $w->{'params'} );
    }
}

sub player_end {    ## the active player child exits ##
    my $exit = shift // 0;
    my $e    = $data{'tts'}{'play'}{'active'} or return FALSE;
    my $h    = $e->{'handle'};
    $code{'tts.player.note'}->( 'exit', { 'exit' => $exit }, $h );
    return $code{'stream_child.gone'}->( $h, 'eof' );
}

##[ environment ]#############################################################

my $tmp = tempdir( 'tts-phase2-XXXXXX', TMPDIR => 1, CLEANUP => 1 );

sub fresh {
    my %cfg = @ARG;
    my $dir = tempdir( 'run-XXXXXX', DIR => $tmp );
    CORE::chmod( 0700, $dir );
    for (qw| cache cache/once state |) { mkdir "$dir/$ARG", 0700 }
    my $test  = $data{'tts'}{'test'};
    my $clock = $data{'tts'}{'clock'};
    my $cfg   = {
        'voice' => {
            'cpu-female' => {
                'kind'     => 'built-in',
                'backend'  => 'stub',
                'model'    => 'm1',
                'revision' => 1,
                'traits'   => 'female elf-like light'
            },
            'cpu-male' => {
                'kind'     => 'built-in',
                'backend'  => 'stub',
                'model'    => 'm2',
                'revision' => 1,
                'traits'   => 'male'
            },
            'ref-voice' => {
                'kind'    => 'reference',
                'backend' => 'stub',
                'model'   => 'm1',
                'consent' => 'AMOS user recorded consent 2026-12-22',
                'ref_sum' => 'A' x 103
            },
            'ref-noconsent' => {
                'kind'    => 'reference',
                'backend' => 'stub',
                'model'   => 'm1',
                'ref_sum' => 'A' x 103
            }
        },
        'default_voice' => 'cpu-female',
        'allow'         => {
            'coding' => 'user-blocking user-command',
            'claude' => 'user-command',
            'kimi'   => 'user-command',
            'menu'   => 'user-blocking'
        },
        'voice_select' => 'claude kimi',
        'pattern'      => {
            '0130' => {
                'match' => 'signing job %job:id% ready with %n:count% files',
                'say'   => 'a signing job ready with %n% files'
            },
            '0260' => {
                'match' => 'commit %c:commit% ready',
                'say'   => 'commit ready'
            },
            '0390' => {
                'match' => '%n:count% files changed in %p:path%',
                'say'   => '%n% files changed'
            },
            '0520' => {
                'match'    => 'job %j:id% finished at %t:id%',
                'say'      => 'a job finished a moment ago',
                'relative' => 1
            }
        },
        'cache' => {
            'budget_bytes' => 10_000_000,
            'pin_share'    => 0.7,
            'band'         => {
                '1' => {
                    'name'      => 'small',
                    'max_bytes' => 2000,
                    'hours'     => 2184
                },
                '2' => {
                    'name'      => 'medium',
                    'max_bytes' => 20000,
                    'hours'     => 312
                },
                '3'        => { 'name'  => 'large', 'hours' => 26 },
                'relative' => { 'hours' => 1 }
            }
        },
        'play' => {
            'max' => {
                'elf'           => 2,
                'user-command'  => 2,
                'user-blocking' => 2,
                'notification'  => 2
            }
        },
        %cfg
    };
    %data = (
        'tts' => {
            'cfg'     => $cfg,
            'test'    => $test,
            'clock'   => $clock,
            'path'    => { 'data' => $dir, 'cache' => "$dir/cache" },
            'ref'     => {},
            'play'    => { 'queue' => [] },
            'cache'   => { 'index' => {} },
            'stats'   => {},
            'counter' => { 'seq' => 0 }
        }
    );
    @LOG = @IDLE = @TIMERS = @CHILDREN = @SENT = @REPLIES = @KEYS = @BACKEND
        = ();
    $ROUTE_OK = 1;
    $SPAWN_OK = 1;
    return $dir;
}

my $who = sub {
    my ( $id, $route, %o ) = @ARG;
    return { 'id' => $id, 'route' => $route // 'cube', %o };
};
my $submit = sub {
    my ( $text, $id, %o ) = @ARG;
    return $code{'tts.request.submit'}->(
        {   'text'      => $text,
            'priority'  => $o{'priority'} // 'notification',
            'requester' => $who->( $id, $o{'route'}, %{ $o{'who'} // {} } ),
            map { exists $o{$ARG} ? ( $ARG => $o{$ARG} ) : () }
                qw| voice cache pinned sensitive |
        }
    );
};
my $rec  = sub { $data{'tts'}{'ref'}{ shift() } };
my $play = sub {
    my ( $ref, $prio, %o ) = @ARG;
    return $code{'tts.play.submit'}
        ->( { 'ref' => $ref, 'priority' => $prio // 'notification', %o } );
};
my $san = sub { $code{'tts.text.sanitize'}->(@ARG) };

##[ phase 2 stubs ]###########################################################

my $AVAILABLE = 1;
my $VRAM      = { 'ok' => 1, 'total_mb' => 24000, 'free_mb' => 20000 };
my $S2BIN     = '/opt/s2/bin/sgl-omni';
$code{'stream_child.alive'} = sub { $ARG[0]{'alive'} ? TRUE : FALSE };
$code{'stream_child.reap'}  = sub {TRUE};
## the real reader : route-send replies carry cmd + call_args.args ##
load_module('base.reply.mode_text');

sub s2fresh {
    my %o   = @ARG;
    my $dir = fresh();
    my $t   = $data{'tts'};
    $t->{'cfg'}{'voice'}{'cpu-female'}{'rate'} = 22050;
    $t->{'cfg'}{'voice'}{'s2-female'} = {
        'kind'     => 'built-in',
        'backend'  => 's2',
        'model'    => 's2-pro',
        'revision' => 1,
        'rate'     => 44100,
        'traits'   => 'female elf-like'
    };
    $t->{'cfg'}{'default_voice'}   = 's2-female';
    $t->{'cfg'}{'allow'}{'coding'} = 'user-blocking user-command';
    $t->{'cfg'}{'backend'}{'s2'}   = {
        'peak_mb'              => 8000,
        'margin_mb'            => 1000,
        'port'                 => 8041,
        'fallback_voice'       => 'cpu-female',
        'urgent_start_seconds' => 13,
        'start_max_seconds'    => 260,
        %{ $o{'s2'} // {} }
    };
    $t->{'path'}{'s2_bin'}       = $S2BIN;
    $t->{'path'}{'s2_model'}     = "$dir/model";
    $t->{'path'}{'curl'}         = '/usr/bin/curl';
    $t->{'test'}{'s2_available'} = sub { $AVAILABLE ? TRUE : FALSE };
    $t->{'test'}{'vram'}         = sub {$VRAM};
    $AVAILABLE                   = 1;
    $VRAM = { 'ok' => 1, 'total_mb' => 24000, 'free_mb' => 20000 };
    return $dir;
}

my $models = sub {
    grep { ( $ARG->{'command'} // '' ) =~ m{\Amodels\.} } @SENT;
};
my $kids = sub {
    my $re = shift;
    grep { join( ' ', @{ $ARG->{'cmd'} } ) =~ $re } @CHILDREN;
};
my $server_kids  = sub { $kids->(qr{\A\Q$S2BIN\E}) };
my $probe_kids   = sub { $kids->(qr{/health\z}) };
my $request_kids = sub { $kids->(qr{/v1/audio/speech\z}) };
my $timer        = sub {
    my $h = shift;
    my ($t) = grep { $ARG->{'handler'} eq $h } reverse @TIMERS;
    return $t;
};
my $fire = sub {    ## run the newest timer with this handler ##
    my $h = shift;
    my $t = $timer->($h) or return FALSE;
    @TIMERS = grep { $ARG != $t } @TIMERS;
    $code{$h}->();
    return TRUE;
};
my $reply = sub {    ## answer the newest models message of this command ##
    my ( $cmd, $mode ) = @ARG;
    my ($m) = grep { $ARG->{'command'} eq $cmd } reverse @SENT;
    return FALSE if not $m or not $m->{'reply'};
    $code{ $m->{'reply'}{'handler'} }->( { 'mode' => $mode } );
    return TRUE;
};
my $shares = sub {    ## the shared reservation asks sent to models ##
    grep {
        ref $ARG eq 'HASH'
            and ( $ARG->{'command'} // '' ) eq 'models.gpu-lease-share'
    } @SENT;
};
my $releases = sub {
    grep {
        ref $ARG eq 'HASH'
            and ( $ARG->{'command'} // '' ) eq 'models.gpu-lease-release'
    } @SENT;
};
my $make_ready = sub {    ## the probe answers 200 ##
    $fire->('tts.backend.s2.poll');
    my ($p) = reverse $probe_kids->() or return FALSE;
    $code{'tts.backend.s2.probe_note'}->( 'exit', { 'exit' => 0 }, $p );
    $code{'stream_child.gone'}->( $p, 'eof' );
    return ( $data{'tts'}{'s2'}{'server'} // {} )->{'state'} eq 'ready';
};
my $respond = sub {    ## the stub server streams one answer ##
    my %o = @ARG;
    my ($h) = reverse $request_kids->() or return FALSE;
    return FALSE if $h->{'gone'};
    my $active = $data{'tts'}{'render'}{'active'};
    $code{'tts.backend.s2.stderr'}
        ->( 'HTTP/1.1 ' . ( $o{'status'} // 200 ) . " OK\r\n", $h );
    $code{'tts.backend.s2.stderr'}
        ->( 'X-Sample-Rate: ' . ( $o{'rate'} // 44100 ) . "\r\n", $h )
        if not $o{'no_rate'};
    return TRUE if $h->{'gone'};
    $NOW += 4200 * ( $o{'delay'} // 0.5 );
    $code{'tts.backend.s2.chunk'}->( $active, "\x01\x02" x 300 )
        if not $o{'no_data'};

    if ( $o{'late_exit'} ) {    ## eof first, the exit by the reap timer ##
        $code{'stream_child.gone'}->( $h, 'eof' );
        return TRUE if $o{'no_exit'};
        $code{'tts.backend.s2.note'}
            ->( 'exit', { 'exit' => $o{'exit'} // 0 }, $h );
        return TRUE;
    }
    $code{'tts.backend.s2.note'}
        ->( 'exit', { 'exit' => $o{'exit'} // 0 }, $h );
    $code{'stream_child.gone'}->( $h, 'eof' );
    return TRUE;
};
my $say = sub {
    my ( $text, $who, $prio, %o ) = @ARG;
    return $submit->(
        $text, $who,
        'priority' => $prio // 'user-command',
        'voice'    => 's2-female',
        %o
    );
};
my $player_rate = sub {
    my ($p) = grep { $ARG->{'cmd'}[0] =~ m{mpv} } reverse @CHILDREN
        or return '';
    my ($r) = map {m{rate=(\d+)}} grep {m{rawaudio-rate}} @{ $p->{'cmd'} };
    return $r // '';
};

##[ 1 : weights absent -> unavailable, phase 1 behaviour ]####################

s2fresh();
{
    $AVAILABLE = 0;
    my $r = $say->( 'the build finished', 'claude' );
    run_idle();
    my $rec = $rec->( $r->{'reference'} );
    ok( $r->{'ok'} && $rec->{'state'} eq 'ready',
        'unavailable : the render completes'
    );
    ok( !$server_kids->() && !$models->(),
        'unavailable : no spawn, no lease traffic'
    );
    ok( $rec->{'render_profile'}{'backend'} eq 'stub',
        'unavailable : rendered on the cpu fallback voice'
    );
    my $e = $data{'tts'}{'cache'}{'index'}{ $r->{'reference'} };
    ok( $e->{'format'} eq 's16le-22050-1'
            && $e->{'fallback'}
            && $e->{'band_relative'},
        'fallback entry : cpu rate in the index, short band, marked'
    );
    $data{'tts'}{'path'}{'mpv'} = '/usr/bin/mpv';
    $play->( $r->{'reference'} );
    ok( $player_rate->() eq '22050', 'fallback audio plays at the cpu rate' );
    ok( $code{'tts.backend.s2.status'}->() =~ m{s2 : },
        'status has an s2 line' );
}

##[ 2 : ordinary : idle-only lease, spawn args, readiness, stream ]###########

my $ref_ok;
s2fresh();
{
    my $r1 = $say->( 'first ordinary phrase', 'claude' );
    run_idle();
    my @m = $models->();
    ok( @m == 1
            && $m[0]{'command'} eq 'models.gpu-lease-acquire'
            && $m[0]{'call_args'}{'args'} eq 'tts 8000 idle',
        'ordinary cold : one idle-only acquire with the measured peak'
    );
    ok( !grep( { $ARG->{'command'} =~ m{yield} } @SENT ),
        'no yield or handover request' );
    run_idle();
    ok( $rec->( $r1->{'reference'} )->{'state'} eq 'ready'
            && $rec->( $r1->{'reference'} )->{'render_profile'}{'backend'} eq
            'stub',
        'ordinary cold : cpu voice now, no waiting'
    );
    $reply->( 'models.gpu-lease-acquire', 'true' );
    my ($srv) = $server_kids->();
    ok( defined $srv, 'lease granted : server spawned' );
    my @argv = @{ $srv->{'cmd'} // [] };
    my %at;
    @at{@argv} = 0 .. $#argv;
    ok( join( ' ', @argv ) eq "$S2BIN serve --model-path "
            . "$data{'tts'}{'path'}{'s2_model'} --host "
            . "127.0.0.1 --port 8041",
        'spawn : full argv, the empty config slot drops its flag'
    );
    ok( defined $at{'--host'} && $argv[ $at{'--host'} + 1 ] eq '127.0.0.1',
        'spawn : loopback host' );
    ok( defined $at{'--port'} && $argv[ $at{'--port'} + 1 ] eq '8041',
        'spawn : port from cfg' );
    ok( defined $at{'--model-path'}
            && $argv[ $at{'--model-path'} + 1 ] =~ m{/model\z},
        'spawn : model path from cfg'
    );
    ok( $srv->{'group'} && $srv->{'env'}{'HF_HUB_OFFLINE'},
        'spawn : own group, offline hub' );
    ok( -f "$data{'tts'}{'path'}{'data'}" . "/state/s2.$PROCESS_ID.pid",
        'spawn : instance pid file' );
    ok( defined $timer->('tts.backend.s2.renew'), 'lease renew armed' );
    $data{'tts'}{'cmd_granted_again'}
        = $code{'tts.cmd.gpu-lease-granted'}->();
    ok( scalar( $server_kids->() ) == 1,
        'second grant : single-spawn guard' );
    ok( ( $data{'tts'}{'s2'}{'server'}{'state'} ) eq 'starting',
        'not ready before the probe' );
    my $r2 = $say->( 'second ordinary phrase', 'claude' );
    run_idle();
    ok( !$request_kids->()
            && $rec->( $r2->{'reference'} )->{'state'} eq 'ready',
        'starting exclusive server : ordinary uses cpu, never waits'
    );
    ok( $make_ready->(), 'probe 200 : ready' );
    my $sent_at = $NOW;
    my $r3      = $say->( 'third ordinary phrase on s2', 'claude' );
    run_idle();
    my ($q) = $request_kids->();
    ok( defined $q, 'ready : request child for the s2 stream' );
    ok( $q->{'stdin'}        =~ m{"input":"third ordinary phrase on s2"}
            && $q->{'stdin'} =~ m{"stream":true}
            && $q->{'stdin'} =~ m{"response_format":"pcm"},
        'request body : text, pcm, streaming'
    );
    ok( !grep( {m{third ordinary}} @{ $q->{'cmd'} } ), 'text never in argv' );
    ok( grep( { $ARG eq 'http://127.0.0.1:8' . '041/v1/audio/speech' }
            @{ $q->{'cmd'} } ),
        'request : loopback url'
    );
    $respond->( 'delay' => 0.25 );
    run_idle();
    my $rec3 = $rec->( $r3->{'reference'} );
    ok( $rec3->{'state'} eq 'ready' && $rec3->{'backend'} eq 's2',
        's2 render ready' );
    ok( $data{'tts'}{'cache'}{'index'}{ $r3->{'reference'} }{'format'} eq
            's16le-44100-1'
            && !$data{'tts'}{'cache'}{'index'}{ $r3->{'reference'} }
            {'fallback'},
        's2 entry : s2 rate, not fallback'
    );
    my $fa = $data{'tts'}{'stats'}{'first_audio'}{'s2-exclusive'} // [];
    ok( @{$fa} == 1 && abs( $fa->[0] - 0.25 ) < 0.001,
        'first-audio latency in ntime : s2-exclusive'
    );
    ok( defined $rec3->{'stamps'}{'lease_granted'}
            && defined $rec3->{'stamps'}{'first_response_byte'},
        'stamps : lease_granted, first_response_byte'
    );
    ok( scalar @{ $data{'tts'}{'stats'}{'first_audio'}{'stub-fallback'}
                // [] } >= 2,
        'cpu fallback latency kept apart'
    );
    ## renew : true keeps it, false is a lost lease ##
    @SENT = ();
    $fire->('tts.backend.s2.renew');
    ok( ( grep { $ARG->{'command'} eq 'models.gpu-lease-renew' } @SENT ) == 1,
        'renew sent'
    );
    $reply->( 'models.gpu-lease-renew', 'true' );
    ok( $data{'tts'}{'s2'}{'lease'} eq 'held', 'renew true : still held' );
    ## idle release : no work -> stop, then release ##
    @SENT = ();
    my $srv_h = $data{'tts'}{'s2'}{'server'}{'handle'};
    my $gone_first;
    my $orig = $data{'tts'}{'test'}{'route_send'};
    local $data{'tts'}{'test'}{'route_send'} = sub {
        $gone_first = $srv_h->{'gone'}
            if $ARG[0]{'command'} eq 'models.gpu-lease-release';
        return $orig->(@ARG);
    };
    $code{'tts.backend.s2.idle_check'}->();
    ok( $srv_h->{'stopped'} && $gone_first,
        'idle : server stopped and gone before the release' );
    ok(
        (   grep {
                       $ARG->{'command'} eq 'models.gpu-lease-release'
                    && $ARG->{'call_args'}{'args'} eq 'tts'
            } @SENT
        ) == 1,
        'idle : one models.gpu-lease-release tts'
    );
    ok( !-f "$data{'tts'}{'path'}{'data'}" . "/state/s2.$PROCESS_ID.pid",
        'idle : pid file removed' );
    ok( !defined $data{'tts'}{'s2'}{'server'}
            && !defined $data{'tts'}{'s2'}{'lease'},
        'idle : state cleared'
    );
}

##[ 3 : idle check keeps a busy server ]######################################

s2fresh();
{
    $say->( 'warm up', 'claude' );
    run_idle();
    $reply->( 'models.gpu-lease-acquire', 'true' );
    $make_ready->();
    run_idle();
    $say->( 'busy phrase', 'claude' );
    $code{'tts.render.pump'}->();
    ok( defined $data{'tts'}{'render'}{'active'}
            && $data{'tts'}{'render'}{'active'}{'backend'} eq 's2',
        'an s2 render is active'
    );
    $code{'tts.backend.s2.idle_check'}->();
    ok( defined $data{'tts'}{'s2'}{'server'},
        'idle check with active s2 work : kept'
    );
}

##[ 4 : refusal, retry interval, late grant ]#################################

s2fresh();
{
    $say->( 'refused phrase', 'claude' );
    run_idle();
    $reply->( 'models.gpu-lease-acquire', 'false' );
    ok( !$server_kids->() && !defined $data{'tts'}{'s2'}{'lease'},
        'refused : no spawn' );
    @SENT = ();
    $say->( 'another refused phrase', 'claude' );
    run_idle();
    ok( !$models->(),
        'refused : no new acquire before the typed retry interval' );
    $code{'tts.cmd.gpu-lease-granted'}->();
    ok( !$server_kids->()
            && ( grep { $ARG->{'command'} eq 'models.gpu-lease-release' }
            @SENT ) == 1,
        'a grant after giving up is released at once'
    );
    $NOW += 4200 * 60;
    @SENT = ();
    $say->( 'later phrase', 'claude' );
    run_idle();
    ok( scalar( $models->() ) == 1, 'after the interval : asked again' );
}

##[ 5 : renew loss ]##########################################################

s2fresh();
{
    $say->( 'warm', 'claude' );
    run_idle();
    $reply->( 'models.gpu-lease-acquire', 'true' );
    $make_ready->();
    @SENT = ();
    $fire->('tts.backend.s2.renew');
    $reply->( 'models.gpu-lease-renew', 'false' );
    ok( !defined $data{'tts'}{'s2'}{'server'},
        'renew false : server torn down'
    );
    ok( !grep( { $ARG->{'command'} =~ m{release} } @SENT ),
        'lost lease : nothing released for us' );
}

##[ 6 : urgent-shared admission ]#############################################

s2fresh();
{
    my $r = $say->( 'urgent words now', 'coding', 'user-blocking' );
    run_idle();
    my @asks = $models->();
    ok( @asks == 1
            && $asks[0]{'command'} eq 'models.gpu-lease-share'
            && $asks[0]{'call_args'}{'args'} eq 'tts 8000'
            && $asks[0]{'reply'}{'handler'} eq 'tts.backend.s2.share_reply',
        'urgent : one share ask [ no acquire, yield, unload ]'
    );
    ok( !$server_kids->()
            && $rec->( $r->{'reference'} )->{'s2_hold'}
            && $rec->( $r->{'reference'} )->{'state'} eq 'queued'
            && $timer->('tts.backend.s2.share_timeout'),
        'share pending : render held, no server yet, timeout armed'
    );
    ok( $reply->( 'models.gpu-lease-share', 'true' ), 'models admits' );
    my ($srv) = $server_kids->();
    ok( defined $srv && $data{'tts'}{'s2'}{'server'}{'mode'} eq 'shared',
        'admit : shared server started' );
    ok( !defined $data{'tts'}{'s2'}{'share'}
            && !$timer->('tts.backend.s2.share_timeout')
            || !defined $data{'tts'}{'s2'}{'share'},
        'admit : pending state cleared'
    );
    ok( $data{'tts'}{'s2'}{'reserved_mb'} == 8000,
        'reservation of the full peak kept'
    );
    run_idle();
    ok( $rec->( $r->{'reference'} )->{'state'} eq 'queued'
            && $rec->( $r->{'reference'} )->{'s2_hold'},
        'cold shared start : held within the deadline'
    );
    my $o = $say->( 'ordinary beside it', 'claude' );
    run_idle();
    ok( $rec->( $o->{'reference'} )->{'state'} eq 'ready'
            && $rec->( $o->{'reference'} )->{'render_profile'}{'backend'} eq
            'stub',
        'ordinary work never uses the shared server'
    );
    ok( $make_ready->(), 'shared server ready' );
    run_idle();
    $respond->( 'delay' => 0.13 );
    run_idle();
    ok( $rec->( $r->{'reference'} )->{'state'} eq 'ready'
            && $rec->( $r->{'reference'} )->{'backend'} eq 's2',
        'urgent rendered on s2'
    );
    ok( scalar @{ $data{'tts'}{'stats'}{'first_audio'}{'s2-shared'} // [] }
            == 1,
        'first-audio latency : s2-shared path'
    );
    ok( !grep(
            { $ARG->{'command'}
                    =~ m{\Amodels\.gpu-lease-(?:acquire|yield|release)\z}
                    && $ARG->{'call_args'}{'args'} !~ m{\Atts} } @SENT ),
        'nothing sent on behalf of the other holder'
    );
    ok( $timer->('tts.backend.s2.idle_check'),
        'shared : short release armed'
    );
    $code{'tts.backend.s2.idle_check'}->();
    ok( !defined $data{'tts'}{'s2'}{'server'}
            && !defined $data{'tts'}{'s2'}{'reserved_mb'},
        'shared idle : server gone, reservation cleared'
    );
    ok( scalar( $releases->() ) == 1
            && ( $releases->() )[0]{'call_args'}{'args'} eq 'tts',
        'shared release : the reservation released exactly once'
    );
}

##[ 7 : urgent refused : models says no, no peak, ask not sent ]##############

for my $case ( [ 'models refuses', {} ],
    [ 'no measured peak', { 'peak_mb' => undef } ] ) {
    s2fresh( 's2' => $case->[1] );
    delete $data{'tts'}{'cfg'}{'backend'}{'s2'}{'peak_mb'}
        if exists $case->[1]{'peak_mb'};
    my $r = $say->( 'urgent refused words', 'coding', 'user-blocking' );
    run_idle();
    if ( $case->[0] eq 'models refuses' ) {
        ok( scalar( $shares->() ) == 1
                && $rec->( $r->{'reference'} )->{'s2_hold'},
            'refusal case : held while the ask is pending'
        );
        $reply->( 'models.gpu-lease-share', 'false' );
        run_idle();
    }
    ok( !$server_kids->()
            && !$releases->()
            && !defined $data{'tts'}{'s2'}{'share'}
            && !defined $data{'tts'}{'s2'}{'reserved_mb'}
            && $rec->( $r->{'reference'} )->{'state'} eq 'ready'
            && $rec->( $r->{'reference'} )->{'render_profile'}{'backend'} eq
            'stub',
        "urgent, $case->[0] : cpu fallback, no spawn, nothing to release"
    );
    ok( $case->[0] ne 'models refuses' ? !$models->()
        : ( $data{'tts'}{'s2'}{'spawn_next_at'} // 0 ) > $NOW,
        "urgent, $case->[0] : "
            . (
            $case->[0] ne 'models refuses' ? 'no models message'
            : 'typed backoff before the next ask'
            )
    );
}

##[ 8 : slow cold shared start -> cpu ]#######################################

s2fresh();
{
    my $r = $say->( 'urgent but slow', 'coding', 'user-blocking' );
    run_idle();
    $reply->( 'models.gpu-lease-share', 'true' );
    ok( $rec->( $r->{'reference'} )->{'s2_hold'}, 'held' );
    $NOW += 4200 * 14;
    $fire->('tts.backend.s2.poll');
    run_idle();
    ok( $rec->( $r->{'reference'} )->{'state'} eq 'ready'
            && $rec->( $r->{'reference'} )->{'render_profile'}{'backend'} eq
            'stub',
        'deadline passed : cpu fallback'
    );
    my ($p) = reverse $probe_kids->();
    $code{'tts.backend.s2.probe_note'}->( 'exit', { 'exit' => 7 }, $p );
    $code{'stream_child.gone'}->( $p, 'eof' );
    $NOW += 4200 * 300;
    $fire->('tts.backend.s2.poll');
    ok( !defined $data{'tts'}{'s2'}{'server'},
        'start timeout : server released'
    );
    ok( scalar( $releases->() ) == 1,
        'start timeout : the reservation released exactly once' );
}

##[ 9 : stream failures -> cpu, one transition, one notice ]##################

for my $case (
    [ { 'exit'      => 22, 'status' => 500 }, 'http error' ],
    [ { 'rate'      => 24000 },               'rate mismatch' ],
    [ { 'no_rate'   => 1 },                   'no format header' ],
    [ { 'exit'      => 18 },                  'cut stream' ],
    [ { 'late_exit' => 1, 'exit' => 22 },     'http error, exit after eof' ],
) {
    s2fresh();
    $say->( 'warm', 'claude' );
    run_idle();
    $reply->( 'models.gpu-lease-acquire', 'true' );
    $make_ready->();
    run_idle();
    @SENT = ();
    my $r = $say->( "failing stream phrase", 'zenka-a', 'notification' );
    run_idle();
    $respond->( %{ $case->[0] } );
    run_idle();
    my $rr = $rec->( $r->{'reference'} );
    my @notices
        = grep { ( $ARG->{'command'} // '' ) =~ m{tts-render-ready} } @SENT;
    ok( $rr->{'state'} eq 'ready'
            && $rr->{'render_profile'}{'backend'} eq 'stub'
            && !defined $rr->{'failure'},
        "$case->[1] : re-rendered on the cpu voice, never failed"
    );
    ok( @notices == 1 && $notices[0]{'call_args'}{'args'} =~ m{ready},
        "$case->[1] : one ready notice" );
    ok( $data{'tts'}{'cache'}{'index'}{ $r->{'reference'} }{'format'} eq
            's16le-22050-1',
        "$case->[1] : no mixed rates in the file"
    );
}

##[ 10 : yield mid-render ]###################################################

s2fresh();
{
    $say->( 'warm', 'claude' );
    run_idle();
    $reply->( 'models.gpu-lease-acquire', 'true' );
    $make_ready->();
    run_idle();
    my $r = $say->( 'yield during this phrase', 'claude' );
    $code{'tts.render.pump'}->();
    my $srv_h = $data{'tts'}{'s2'}{'server'}{'handle'};
    @SENT = ();
    local $call = { 'args' => 'coding' };
    my $y = $code{'tts.cmd.gpu-lease-yield'}->();
    run_idle();
    ok( $srv_h->{'stopped'}, 'yield : server stopped' );
    my @rel = grep { $ARG->{'command'} eq 'models.gpu-lease-released' } @SENT;
    ok( @rel == 1 && $rel[0]{'call_args'}{'args'} eq 'tts coding',
        'yield : released to the requester after teardown'
    );
    ok( $rec->( $r->{'reference'} )->{'state'} eq 'ready'
            && $rec->( $r->{'reference'} )->{'render_profile'}{'backend'} eq
            'stub',
        'yield : the active render finished on the cpu voice'
    );
}

##[ 11 : crash, background, retry, orphans, shutdown ]########################

s2fresh();
{
    $say->( 'warm', 'claude' );
    run_idle();
    $reply->( 'models.gpu-lease-acquire', 'true' );
    $make_ready->();
    run_idle();
    @SENT = ();
    my $h = $data{'tts'}{'s2'}{'server'}{'handle'};
    $code{'stream_child.gone'}->( $h, 'eof' );
    ok( !defined $data{'tts'}{'s2'}{'server'}
            && $data{'tts'}{'stats'}{'s2_crashes'} == 1,
        'crash : noticed'
    );
    ok( ( grep { $ARG->{'command'} eq 'models.gpu-lease-release' } @SENT )
            == 1,
        'crash : lease released'
    );
}
s2fresh();
{
    my $r = $code{'tts.request.submit'}->(
        {   'text'      => 'background phrase',
            'priority'  => 'background',
            'voice'     => 's2-female',
            'requester' => { 'id' => 'tts', 'route' => 'none' }
        }
    );
    run_idle();
    ok( !$models->()
            && !$server_kids->()
            && $rec->( $r->{'reference'} )->{'render_profile'}{'backend'} eq
            'stub',
        'background : cpu voice, never a gpu request'
    );
}
s2fresh();
{
    my $dir = $data{'tts'}{'path'}{'data'};
    open my $fh, '>', "$dir/state/s2.999999.pid" or die;
    print {$fh} "999999 $S2BIN\n";
    close $fh;
    $say->( 'warm', 'claude' );
    run_idle();
    $reply->( 'models.gpu-lease-acquire', 'true' );
    ok( !-e "$dir/state/s2.999999.pid",
        'orphan pid file swept before a spawn'
    );
    @SENT = ();
    my $h = $data{'tts'}{'s2'}{'server'}{'handle'};
    $h->{'pid'} = 0;
    $code{'tts.end_code'}->();
    ok( !defined $data{'tts'}{'s2'}{'server'}
            && ( grep { $ARG->{'command'} eq 'models.gpu-lease-release' }
            @SENT ) == 1,
        'shutdown : lease released'
    );
}
s2fresh();
{
    $data{'tts'}{'cfg'}{'backend'}{'s2'}{'fallback_voice'} = 'nope';
    $AVAILABLE = 0;
    my $r = $say->( 'no fallback here', 'claude' );
    run_idle();
    ok( $rec->( $r->{'reference'} )->{'state'} eq 'failed',
        'no backend and no fallback : failed' );
    $data{'tts'}{'cfg'}{'backend'}{'s2'}{'fallback_voice'} = 'cpu-female';
    local $call = { 'args' => $r->{'reference'} };
    $code{'tts.cmd.retry'}->();
    run_idle();
    ok( $rec->( $r->{'reference'} )->{'state'} eq 'ready',
        'retry keeps the reference and renders'
    );
}

##[ 12 : review cases ]#######################################################

s2fresh();
{    ## exit status after the eof : still a success ##
    $say->( 'warm', 'claude' );
    run_idle();
    $reply->( 'models.gpu-lease-acquire', 'true' );
    $make_ready->();
    run_idle();
    my $r = $say->( 'late exit phrase', 'claude' );
    run_idle();
    my ($h) = reverse $request_kids->();
    $respond->( 'late_exit' => 1, 'no_exit' => 1 );
    ok( $rec->( $r->{'reference'} )->{'state'} eq 'rendering',
        'eof without exit : no verdict yet' );
    $code{'tts.backend.s2.note'}->( 'exit', { 'exit' => 0 }, $h );
    run_idle();
    ok( $rec->( $r->{'reference'} )->{'state'} eq 'ready'
            && $rec->( $r->{'reference'} )->{'backend'} eq 's2',
        'exit 0 after the eof : s2 render ready'
    );
    ## asynchronous teardown : no release before the process is gone ##
    my $srv_h = $data{'tts'}{'s2'}{'server'}{'handle'};
    $srv_h->{'alive'} = 1;
    @SENT = ();
    $code{'tts.backend.s2.idle_check'}->();
    ok( $data{'tts'}{'s2'}{'server'}{'state'} eq 'stopping'
            && !grep( { $ARG->{'command'} =~ m{release} } @SENT ),
        'stopping : no release while the group lives'
    );
    my $u = $say->( 'urgent while stopping', 'coding', 'user-blocking' );
    run_idle();
    ok( scalar( $server_kids->() ) == 1
            && $rec->( $u->{'reference'} )->{'render_profile'}{'backend'} eq
            'stub',
        'stopping : new urgent work goes to cpu, no second server'
    );
    $srv_h->{'alive'} = 0;
    $fire->('tts.backend.s2.server_wait');
    ok( ( grep { $ARG->{'command'} eq 'models.gpu-lease-release' } @SENT )
            == 1 && !defined $data{'tts'}{'s2'}{'server'},
        'group gone : lease released'
    );
}
s2fresh();
{    ## crash while an urgent render is held : cpu, one spawn ##
    my $r = $say->( 'urgent then crash', 'coding', 'user-blocking' );
    run_idle();
    $reply->( 'models.gpu-lease-share', 'true' );
    $code{'stream_child.gone'}
        ->( $data{'tts'}{'s2'}{'server'}{'handle'}, 'eof' );
    run_idle();
    ok( scalar( $server_kids->() ) == 1
            && $rec->( $r->{'reference'} )->{'state'} eq 'ready'
            && $rec->( $r->{'reference'} )->{'render_profile'}{'backend'} eq
            'stub'
            && scalar( $releases->() ) == 1,
        'crash during a held urgent start : cpu, one spawn, one release'
    );
    my $r2 = $say->( 'urgent right after', 'coding', 'user-blocking' );
    run_idle();
    ok( scalar( $server_kids->() ) == 1,
        'crash backoff : no immediate respawn'
    );
}
s2fresh();
{    ## spawn failure after a grant releases the lease ##
    $say->( 'warm', 'claude' );
    run_idle();
    $SPAWN_OK = 0;
    $reply->( 'models.gpu-lease-acquire', 'true' );
    ok( ( grep { $ARG->{'command'} eq 'models.gpu-lease-release' } @SENT )
            == 1 && !defined $data{'tts'}{'s2'}{'lease'},
        'spawn failure after a grant : lease released'
    );
    $SPAWN_OK = 1;
}
s2fresh();
{    ## s2 fails and the cpu voice cannot start : one failure ##
    $say->( 'warm', 'claude' );
    run_idle();
    $reply->( 'models.gpu-lease-acquire', 'true' );
    $make_ready->();
    run_idle();
    $data{'tts'}{'cfg'}{'voice'}{'cpu-female'}{'backend'} = 'cpu';
    @SENT = ();
    my $failed_before = $data{'tts'}{'stats'}{'failed'} // 0;
    my $r = $say->( 'double failure phrase', 'zenka-a', 'notification' );
    run_idle();
    $respond->( 'exit' => 22, 'status' => 500 );
    run_idle();
    my @notices
        = grep { ( $ARG->{'command'} // '' ) =~ m{tts-render-ready} } @SENT;
    ok( $rec->( $r->{'reference'} )->{'state'} eq 'failed'
            && ( $data{'tts'}{'stats'}{'failed'} // 0 ) - $failed_before == 1
            && @notices == 1,
        's2 and cpu both fail : one failed transition, one notice'
    );
}
s2fresh();
{    ## the real availability check ##
    delete $data{'tts'}{'test'}{'s2_available'};
    $data{'tts'}{'path'}{'s2_bin'}
        = "$data{'tts'}{'path'}{'data'}" . "/missing-bin";
    ok( !$code{'tts.backend.s2.available'}->()
            && $code{'tts.backend.s2.status'}->()
            =~ m{unavailable \[ no server binary \]},
        'available : missing binary named in status'
    );
    my $bin = "$data{'tts'}{'path'}{'data'}/sgl-omni";
    open my $fh, '>', $bin or die;
    close $fh;
    chmod 0700, $bin;
    $data{'tts'}{'path'}{'s2_bin'} = $bin;
    ok( !$code{'tts.backend.s2.available'}->()
            && $code{'tts.backend.s2.status'}->() =~ m{no model dir},
        'available : missing model dir'
    );
    mkdir $data{'tts'}{'path'}{'s2_model'}, 0700;
    $data{'tts'}{'path'}{'curl'} = $bin;
    ok( $code{'tts.backend.s2.available'}->(),
        'available : bin, model dir and curl present'
    );
}

##[ 10 : share wiring : pending, timeout, every end path releases once ]######

s2fresh();
{    ## timeout : release once, cpu, a late grant changes nothing ##
    my $r = $say->( 'urgent no answer', 'coding', 'user-blocking' );
    run_idle();
    ok( $rec->( $r->{'reference'} )->{'s2_hold'}
            && !$releases->()
            && !$server_kids->(),
        'timeout case : held while the answer is pending'
    );
    $NOW += 4200 * 2;
    $fire->('tts.backend.s2.share_timeout');
    ok( $timer->('tts.backend.s2.share_timeout') ? 0 : 1, 'timer consumed' );
    run_idle();
    ok( scalar( $releases->() ) == 1
            && $rec->( $r->{'reference'} )->{'state'} eq 'ready'
            && $rec->( $r->{'reference'} )->{'render_profile'}{'backend'} eq
            'stub'
            && !defined $data{'tts'}{'s2'}{'share'}
            && !$server_kids->(),
        'timeout : released once, cpu fallback, no server'
    );
    ok( ( $data{'tts'}{'s2'}{'spawn_next_at'} // 0 ) > $NOW,
        'timeout : typed backoff before another ask'
    );
    $reply->( 'models.gpu-lease-share', 'true' );
    ok( scalar( $releases->() ) == 1 && !$server_kids->(),
        'late grant after the timeout : ignored, no second release, no spawn'
    );
    my $r2 = $say->( 'urgent again', 'coding', 'user-blocking' );
    run_idle();
    ok( scalar( $shares->() ) == 1,
        'backoff : no new ask right after a timeout' );
}
s2fresh();
{    ## the timeout seen by select itself [ no timer fired ] ##
    my $r = $say->( 'urgent select timeout', 'coding', 'user-blocking' );
    run_idle();
    $NOW += 4200 * 20;
    my $other = $say->( 'urgent second', 'coding', 'user-blocking' );
    run_idle();
    ok( scalar( $releases->() ) == 1
            && $rec->( $other->{'reference'} )->{'state'} eq 'ready',
        'select past the share deadline : timeout path, one release'
    );
}
s2fresh();
{    ## ask not sent : cpu at once, nothing pending ##
    $ROUTE_OK = 0;
    my $r = $say->( 'urgent unroutable', 'coding', 'user-blocking' );
    run_idle();
    $ROUTE_OK = 1;
    ok( !defined $data{'tts'}{'s2'}{'share'}
            && $rec->( $r->{'reference'} )->{'state'} eq 'ready'
            && !$server_kids->(),
        'ask not sent : cpu at once, no pending state'
    );
}
s2fresh();
{    ## admitted, then the spawn fails : release once, cpu ##
    my $r = $say->( 'urgent spawn fails', 'coding', 'user-blocking' );
    run_idle();
    $SPAWN_OK = 0;
    $reply->( 'models.gpu-lease-share', 'true' );
    run_idle();
    $SPAWN_OK = 1;
    ok( scalar( $releases->() ) == 1
            && !defined $data{'tts'}{'s2'}{'reserved_mb'}
            && $rec->( $r->{'reference'} )->{'state'} eq 'ready'
            && $rec->( $r->{'reference'} )->{'render_profile'}{'backend'} eq
            'stub',
        'admit then spawn failure : released once, cpu fallback'
    );
}
s2fresh();
{    ## shutdown while the answer is pending : one release ##
    $say->( 'urgent then shutdown', 'coding', 'user-blocking' );
    run_idle();
    $code{'tts.end_code'}->();
    ok( scalar( $releases->() ) == 1 && !defined $data{'tts'}{'s2'}{'share'},
        'shutdown with a pending ask : released once'
    );
}
s2fresh();
{    ## shutdown with a shared server : one release ##
    $say->( 'urgent then shutdown 2', 'coding', 'user-blocking' );
    run_idle();
    $reply->( 'models.gpu-lease-share', 'true' );
    $make_ready->();
    $code{'tts.end_code'}->();
    ok( scalar( $releases->() ) == 1,
        'shutdown with a shared server : released once' );
}
s2fresh();
{    ## a shared server that ends by itself [ crash ] : one release ##
    $say->( 'urgent crash after ready', 'coding', 'user-blocking' );
    run_idle();
    $reply->( 'models.gpu-lease-share', 'true' );
    $make_ready->();
    $code{'stream_child.gone'}
        ->( $data{'tts'}{'s2'}{'server'}{'handle'}, 'eof' );
    run_idle();
    ok( scalar( $releases->() ) == 1
            && !defined $data{'tts'}{'s2'}{'reserved_mb'},
        'shared server crash : released once'
    );
}
s2fresh();
{    ## exclusive lease path unchanged : one release, share untouched ##
    $say->( 'warm', 'claude' );
    run_idle();
    $reply->( 'models.gpu-lease-acquire', 'true' );
    $make_ready->();
    $code{'tts.backend.s2.release'}->(qw| idle |);
    $fire->('tts.backend.s2.server_wait');
    ok( scalar( $releases->() ) == 1 && !$shares->(),
        'exclusive lease : one release, no share ask'
    );
}

say '';
say '# live only : real sgl-omni argv and /health, X-Sample-Rate of s2-pro,';
say '# curl -D /dev/stderr ordering, models '
    . 'lease with AMOS user tts, vram peak,';
say '# group teardown and actual vram release, pid file modes after the drop';
say '';
say "passed $pass failed $fail";
exit( $fail ? 1 : 0 );

#,,,.,.,,,,,,,.,,,.,.,,..,.,,,,,.,.,,,.,.,.,,,..,,...,...,...,,,,,,,,,,..,,..,
#M4OR3BBWMRIZI4ERI56E3LXHZCUZAC22A7F6ENZHCVMGT3YLZF5LCALVZU7LRXO4GPXBTSHGVNMIE
#\\\|WNZIYOQBIO7F5FCOKWFCIMM3E2SUQKZPYDY6ORTBCO6FS72EBM7 \ / AMOS7 \ YOURUM ::
#\[7]7PSIVLSO4SK3FCPNYHRWSG76BC6VQRKQHVZAG7CPE6DITHJJRGDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
