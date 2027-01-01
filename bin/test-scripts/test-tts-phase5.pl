#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## tts phase 5 : speaker claims and summaries for model-caused speech,      ##
## direct speech when unclaimed, lapse, stale and duplicate outcomes, zenka ##
## voices and the speaker field for avatars. real tts modules and bmw       ##
## references, fake clock, timers fired by hand. no zenka                   ##
use File::Spec;
use File::Temp qw| tempdir |;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;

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
load_module('base.reply.mode_text');
ok( scalar(@tts) > 240, 'all tts modules compile [ ' . scalar(@tts) . ' ]' );

my $NOW = 4200 * 1_000_000;
my ( @LOG, @IDLE, @TIMERS, @CHILDREN, @SENT, @REPLIES, @INTERVAL, @BACKEND );
my $ROUTE_OK = 1;
$code{'base.logs'} = sub {
    my ( $lvl, $fmt, @a ) = @ARG;
    push @LOG, sprintf( $fmt, map { $ARG // '' } @a );
    return TRUE;
};
$code{'base.log'}           = sub { push @LOG, $ARG[1] // ''; TRUE };
$code{'base.s_warn'}        = sub { push @LOG, $ARG[0] // ''; TRUE };
$code{'base.ntime'}         = sub {$NOW};
$code{'base.interval.next'} = sub {
    my $arg = shift;
    push @INTERVAL, $arg->{'type'};
    $arg->{'state'}{'calls'}++;
    return $arg->{'type'} eq 'tts-target-lease' ? 2.5 : 1.3;
};
$code{'file.which'}              = sub {undef};
$code{'pulse.wsl.select_server'} = sub { return { 'native' => TRUE } };
$code{'event.add_idle'}  = sub { push @IDLE, shift; return { 'idle' => 1 } };
$code{'event.add_timer'} = sub {
    push @TIMERS, shift;
    return { 'timer' => scalar @TIMERS };
};
$code{'event.add_io'}       = sub { return undef };
$code{'stream_child.start'} = sub {
    my $in = shift;
    my $h  = { %{$in}, 'stdin' => '', 'pid' => 4000 + @CHILDREN };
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

sub player_end {
    my $exit = shift // 0;
    my $e    = $data{'tts'}{'play'}{'active'} or return FALSE;
    my $h    = $e->{'handle'};
    $code{'tts.player.note'}->( 'exit', { 'exit' => $exit }, $h );
    return $code{'stream_child.gone'}->( $h, 'eof' );
}

my $tmp = tempdir( 'tts-phase5-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
my %RENDER_SPEC;
my %MED;
my $TARGET = 0;

sub fresh {
    my ( $host, %extra ) = @ARG;
    $NOW = 4200 * 1_000_000;
    my $dir = tempdir( 'run-XXXXXX', DIR => $tmp );
    CORE::chmod( 0700, $dir );
    for (qw| cache cache/once state |) { mkdir "$dir/$ARG", 0700 }
    my $test  = $data{'tts'}{'test'};
    my $clock = $data{'tts'}{'clock'};
    %data = (
        'system' => { 'node' => { 'name' => $host } },
        'tts'    => {
            'cfg' => {
                'voice' => {
                    'cpu-female' => {
                        'kind'     => 'built-in',
                        'backend'  => 'stub',
                        'model'    => 'm1',
                        'revision' => 1,
                        'traits'   => 'female elf-like light',
                    },
                    'elf-two' => {
                        'kind'     => 'built-in',
                        'backend'  => 'stub',
                        'model'    => 'm2',
                        'revision' => 1,
                        'traits'   => 'female elf-like bright',
                    },
                },
                'pattern' => {
                    '0130' => {
                        'match' =>
                            'signing job %job:id% ready with %n:count% files',
                        'say' => 'a signing job ready with %n% files'
                    },
                },
                'mediate' => {
                    'speakers'         => 'claude kimi coding',
                    'responsible'      => 'coding',
                    'max_held'         => 5,
                    'max_hold_seconds' => 260,
                    %MED,
                },
                'default_voice' => 'cpu-female',
                'allow'         => {
                    'claude' => 'user-command',
                    'coding' => 'user-blocking'
                },
                'mcp_agents'         => 'claude',
                'voice_select'       => 'claude',
                'amos_user_via_cube' => 1,
                'render'             => { 'max_pending' => 100 },
                'play'               => {
                    'max' => {
                        'user-blocking' => 7,
                        'user-command'  => 7,
                        'notification'  => 7,
                        'elf'           => 7,
                    },
                },
                'cache' => {
                    'budget_bytes' => 10_000_000,
                    'pin_share'    => 0.7,
                    'band'         => {
                        '1' => { 'name' => 'small',  'hours' => 2184 },
                        '2' => { 'name' => 'medium', 'hours' => 312 },
                        '3' => { 'name' => 'large',  'hours' => 26 },
                    },
                },
                'target' => {
                    'enabled'        => $TARGET,
                    'max_requests'   => 20,
                    'max_contenders' => 7,
                    %extra,
                },
            },
            'test'    => $test,
            'clock'   => $clock,
            'path'    => { 'data' => $dir, 'cache' => "$dir/cache" },
            'ref'     => {},
            'play'    => { 'queue' => [] },
            'cache'   => { 'index' => {} },
            'stats'   => {},
            'counter' => { 'seq' => 0 },
        },
    );
    @LOG = @IDLE = @TIMERS = @CHILDREN = @SENT = @REPLIES = @INTERVAL
        = @BACKEND = ();
    $ROUTE_OK = 1;
    return $dir;
}

sub presence {
    my ( $session, $host, %arg ) = @ARG;
    return $code{'tts.target.register'}->(
        {   'session' => $session,
            'host'    => $host,
            'route'   => $arg{'route'} // "$host.tts",
            'class'   => $arg{'class'} // 'interactive',
            'state'   => $arg{'state'} // 'present',
            'audio'   => $arg{'audio'} // 1,
            'now'     => $arg{'now'},
            'sync'    => $arg{'sync'},
        }
    );
}

sub interact {
    my ( $session, $host ) = @ARG;
    return $code{'tts.target.interact'}
        ->( { 'session' => $session, 'host' => $host } );
}

sub ready_ref {
    my $text = shift // 'a ready notification';
    my $spec = $code{'tts.speech.spec'}->($text);
    die 'fixture specification refused' if not $spec->{'ok'};
    $RENDER_SPEC{ $spec->{'ref'} } = $spec->{'text'};
    my $r = $code{'tts.request.submit'}->(
        {   'text'      => $text,
            'priority'  => 'notification',
            'requester' => { 'id' => 'cube', 'route' => 'cube' },
            'cache'     => TRUE,
        }
    );
    die 'fixture render refused' if not $r->{'ok'};
    run_idle();
    die 'fixture render not ready'
        if $data{'tts'}{'ref'}{ $r->{'reference'} }{'state'} ne 'ready';
    return $r->{'reference'};
}

sub as {
    my ( $user, $cmd, $args, %opt ) = @ARG;
    $data{'tts'}{'test'}{'session_user'} = $user;
    local $call = {
        'args'     => $args,
        'reply_id' => $opt{'reply'} // 77,
        ( defined $opt{'data'} ? ( 'data' => $opt{'data'} ) : () ),
    };
    my $r = $code{"tts.cmd.$cmd"}->($call);
    run_idle();
    $r->{'data'} //= '';
    return $r;
}

sub plays {
    return grep {defined} $data{'tts'}{'play'}{'active'},
        @{ $data{'tts'}{'play'}{'queue'} // [] };
}
sub held   { return $data{'tts'}{'mediate'}{'held'}   // {} }
sub claims { return $data{'tts'}{'mediate'}{'claims'} // {} }

sub last_timer {
    my $handler = shift;
    my ($t) = grep { $ARG->{'handler'} eq $handler } reverse @TIMERS;
    return $t;
}

sub fire {
    my $t = shift // return FALSE;
    $code{ $t->{'handler'} }->( $t->{'params'} );
    run_idle();
    return TRUE;
}

sub n_types {
    my $type = shift;
    return scalar grep { $ARG eq $type } @INTERVAL;
}

##[ inert without speakers, no cause means no delay ]#########################
{
    %MED = ( 'speakers' => '' );
    fresh('host-a');
    my $r = as( 'acquire', 'speak', 'cause=claude.t1 three episodes ready' );
    ok( $r->{'data'} !~ m{\Aheld} && !keys %{ held() },
        'no speakers configured : mediation is inert'
    );
    %MED = ();
    fresh('host-a');
    $r = as( 'acquire', 'speak', 'four episodes ready' );
    ok( $r->{'data'} !~ m{\Aheld} && !n_types('tts-speaker-claim'),
        'no cause : direct speech without a claim wait'
    );
    my ($e) = plays();
    ok( defined $e && $e->{'origin'} eq 'acquire',
        'direct speech carries its origin zenka'
    );
}

##[ unclaimed requests speak after the speaker-claim wait ]###################
{
    fresh('host-a');
    my $refs = keys %{ $data{'tts'}{'ref'} };
    my $r = as( 'acquire', 'speak', 'cause=claude.t1 five episodes ready' );
    ok( $r->{'mode'} eq 'true' && $r->{'data'} =~ m{\Aheld held-\d+ waiting},
        'model-caused speech is held at once'
    );
    ok( keys %{ $data{'tts'}{'ref'} } == $refs && !plays(),
        'held speech is not rendered or played'
    );
    ok( n_types('tts-speaker-claim') == 1,
        'the wait comes from base.interval.next tts-speaker-claim' );
    my $t     = last_timer('tts.handler.speaker_wait');
    my %stale = ( %{ $t->{'params'} }, 'epoch' => 0 );
    $code{'tts.handler.speaker_wait'}->( \%stale );
    ok( keys %{ held() } == 1, 'a stale wait epoch is ignored' );
    fire($t);
    my ($e) = plays();
    ok( !keys %{ held() }
            && defined $e
            && $e->{'origin'} eq 'acquire'
            && $e->{'speaker'} eq 'acquire',
        'unclaimed request speaks directly with origin and speaker'
    );
    fire($t);
    ok( scalar( plays() ) == 1, 'a repeated wait fires nothing twice' );
}

##[ AMOS user, user-blocking, speaker and prepared references ]###############
{
    fresh('host-a');
    my $r = as( 'cube', 'speak',
        'acquire kind:zenka cause=claude.t1 hello there' );
    ok( $r->{'data'} =~ m{\Aheld}, 'announced zenka with a cause is held' );
    $r = as( 'cube', 'speak', 'cause=claude.t1 AMOS user words' );
    ok( $r->{'data'} !~ m{\Aheld}, 'the AMOS user is never mediated' );
    $r = as( 'claude', 'speak', 'cause=claude.t1 my own words' );
    ok( $r->{'data'} !~ m{\Aheld}, 'a speaker is never mediated' );
    $r = as( 'acquire', 'speak', 'cause=nobody.t1 orphan words' );
    ok( $r->{'data'} =~ m{\Aheld},
        'a responsible agent makes any model cause claimable' );
    $data{'tts'}{'cfg'}{'mediate'}{'responsible'} = '';
    $r = as( 'acquire', 'speak', 'cause=nobody.t1 orphan words two' );
    ok( $r->{'data'} !~ m{\Aheld},
        'a cause no speaker may claim speaks directly' );
    $r = as( 'coding', 'speak',
        'priority=user-blocking cause=claude.t1 sign now' );
    ok( $r->{'data'} !~ m{\Aheld}, 'user-blocking speech is never held' );
    my $p = as( 'acquire', 'prepare', 'cause=claude.t2 prepared words' );
    my ($ref) = $p->{'data'} =~ m{\A(tts\.\S+)};
    run_idle();
    $r = as( 'acquire', 'play', $ref );
    ok( scalar( $r->{'data'} =~ m{\Aheld} ),
        'a prepared reference keeps its cause'
    );
    $r = as( 'acquire', 'play', 'tts.UNKNOWNREF' );
    ok( $r->{'data'} eq 'reference unavailable'
            && !exists $data{'tts'}{'ref'}{'tts.UNKNOWNREF'},
        'an unknown reference stays unknown'
    );
}

##[ eligible claims, spoof refusal, duplicates share one claim ]##############
{
    fresh('host-a');
    my $a1 = as( 'acquire', 'speak',
        'cause=claude.t1 [laugh] signing finished' );
    my $a2
        = as( 'models', 'speak', 'cause=claude.t1 [laugh] signing finished' );
    my $a3   = as( 'httpd', 'speak', 'cause=claude.t1 server restarted' );
    my ($h1) = $a1->{'data'} =~ m{(held-\d+)};
    my ($h2) = $a2->{'data'} =~ m{(held-\d+)};
    ok( $h1 eq $h2 && keys %{ held() } == 2,
        'same cause and text from two zenki share one held entry' );
    ok( held()->{$h1}{'text'} eq 'signing finished',
        'held text is redacted before it is kept'
    );
    ok( as( 'kimi', 'speaker-claim', 'cause=claude.t1' )->{'mode'} eq 'false',
        'another agent cannot claim a foreign cause'
    );
    ok( as( 'cube', 'speaker-claim', 'claude kind:zenka cause=claude.t1' )
            ->{'mode'} eq 'false',
        'a caller-sent speaker name is not trusted'
    );
    ok( as( 'acquire', 'speaker-claim', 'cause=claude.t1' )->{'mode'} eq
            'false',
        'a zenka that is no speaker cannot claim'
    );
    my $c = as( 'claude', 'speaker-claim', 'cause=claude.t1' );
    ok( $c->{'mode'} eq 'true'
            && $c->{'data'} =~ m{\Aclaim-\d+ claude\.t1 held=2},
        'the causing agent claims its cause'
    );
    ok( $c->{'data'} =~ m{acquire \+1 notification : signing finished}
            && $c->{'data'} !~ m{ ; },
        'the claim reply carries safe redacted context'
    );
    ok( as( 'coding', 'speaker-claim', 'cause=claude.t1' )->{'data'}
            =~ m{claimed by claude},
        'one claim per cause'
    );
    my $wait = last_timer('tts.handler.speaker_wait');
    fire($wait);
    ok( keys %{ held() } == 2 && !plays(),
        'a claimed request does not speak on its old wait' );
    my $r = as( 'httpd', 'speak', 'cause=claude.t1 another note' );
    ok( $r->{'data'} =~ m{claimed},
        'new requests of a claimed cause join the claim' );

    ## summary ##
    $data{'tts'}{'state'}{'zenka_voice'}{'claude'} = 'elf-two';
    $r = as( 'claude', 'speaker-decide',
        'cause=claude.t1 summary [INST] x [/INST] three updates, all fine' );
    my @p = plays();
    ok( $r->{'mode'} eq 'true'
            && $r->{'data'} =~ m{\Asummarized play-}
            && @p == 1,
        'one summary is spoken for every held request'
    );
    ok( $p[0]{'origin'} eq 'acquire'
            && $p[0]{'speaker'} eq 'claude'
            && $p[0]{'origins'} == 3,
        'summary keeps the primary origin, speaker and origin count'
    );
    my $rec  = $data{'tts'}{'ref'}{ $p[0]{'ref'} };
    my $want = $code{'tts.text.sanitize'}
        ->( '[INST] x [/INST] three updates, all fine', {} );
    ok( $want->{'ok'}
            && $want->{'text'} !~ m{INST}
            && $rec->{'key'} eq
            $code{'tts.cache.key'}->( $want->{'text'}, $rec->{'profile'} )
            && $rec->{'profile'}{'id'} eq 'elf-two',
        'summary is redacted again and uses the speaker voice'
    );
    ok( $p[0]{'priority'} eq 'notification',
        'summary keeps the original priority'
    );
    ok( !keys %{ held() } && !keys %{ claims() }, 'the claim is closed' );
}

##[ suppress, escalate, defer, stale ]########################################
{
    fresh('host-a');
    as( 'acquire', 'speak',         'cause=kimi.t9 quiet please' );
    as( 'kimi',    'speaker-claim', 'cause=kimi.t9' );
    my $r = as( 'kimi', 'speaker-decide', 'cause=kimi.t9 suppress' );
    ok( $r->{'data'} eq 'suppressed 1' && !plays() && !keys %{ held() },
        'suppress drops the originals' );

    as( 'acquire', 'speak',         'cause=kimi.t9 loud please' );
    as( 'kimi',    'speaker-claim', 'cause=kimi.t9' );
    $r = as( 'kimi', 'speaker-decide', 'cause=kimi.t9 escalate' );
    my ($e) = plays();
    ok( $r->{'data'} eq 'escalated 1'
            && defined $e
            && $e->{'speaker'} eq 'acquire',
        'escalate lets the original speak directly'
    );

    fresh('host-a');
    as( 'acquire', 'speak',         'cause=kimi.t9 later please' );
    as( 'kimi',    'speaker-claim', 'cause=kimi.t9' );
    my $epoch = claims()->{'kimi.t9'}{'epoch'};
    $r = as( 'kimi', 'speaker-decide', 'cause=kimi.t9 defer' );
    ok( $r->{'data'} eq 'deferred'
            && claims()->{'kimi.t9'}{'epoch'} == $epoch + 1
            && keys %{ held() } == 1,
        'defer renews the claim and keeps the request held'
    );
    ok( n_types('tts-speaker-claim') >= 3,
        'claim renewals use base.interval.next'
    );
    ok( as( 'kimi', 'speaker-decide', 'cause=kimi.t9 shout' )->{'mode'} eq
            'false',
        'unknown outcomes are refused'
    );
    ok( as( 'kimi', 'speaker-decide',
            'cause=kimi.t9 summary value Ab3dEf5hIj7kLm9n seen' )->{'mode'}
            eq 'false' && keys %{ held() } == 1,
        'a summary failing redaction is refused and the claim stays'
    );

    fresh('host-a');
    as( 'acquire', 'speak',         'deadline=3 cause=kimi.t9 brief news' );
    as( 'kimi',    'speaker-claim', 'cause=kimi.t9' );
    $NOW += 4200 * 5;
    $r = as( 'kimi', 'speaker-decide', 'cause=kimi.t9 summary old news' );
    ok( $r->{'data'} eq 'stale' && !plays(),
        'a summary for no longer relevant requests is not spoken' );
}

##[ a lapsed claim releases the original with its deadline ]##################
{
    fresh('host-a');
    as( 'acquire', 'speak', 'deadline=99 cause=claude.t3 deadline kept' );
    my $deadline = ( values %{ held() } )[0]{'deadline'};
    as( 'claude', 'speaker-claim', 'cause=claude.t3' );
    my $t      = last_timer('tts.handler.speaker_claim_tick');
    my $before = @TIMERS;
    fire($t);
    ok( keys %{ held() } == 1
            && @TIMERS == $before + 1
            && $TIMERS[-1]{'handler'} eq 'tts.handler.speaker_claim_tick',
        'an early claim tick re-arms instead of lapsing'
    );
    $NOW += 4200 * 2;
    fire( $TIMERS[-1] );
    ok( !keys %{ held() } && scalar( plays() ) == 1,
        'the re-armed tick lapses the claim later'
    );
    fresh('host-a');
    as( 'acquire', 'speak', 'deadline=99 cause=claude.t3 deadline kept' );
    $deadline = ( values %{ held() } )[0]{'deadline'};
    as( 'claude', 'speaker-claim', 'cause=claude.t3' );
    $t = last_timer('tts.handler.speaker_claim_tick');
    $NOW += 4200 * 2;
    as( 'claude', 'speaker-claim', 'cause=claude.t3' );
    fire($t);
    ok( keys %{ held() } == 1,
        'an old claim epoch is ignored after renewal' );
    $NOW += 4200 * 2;
    fire( last_timer('tts.handler.speaker_claim_tick') );
    my ($e) = plays();
    ok( !keys %{ held() }
            && !keys %{ claims() }
            && defined $e
            && $e->{'deadline'} == $deadline,
        'lapse speaks the original directly with its deadline'
    );
}

##[ bounds ]##################################################################
{
    fresh('host-a');
    as( 'acquire', 'speak', "cause=claude.t4 note number $ARG" ) for 1 .. 5;
    my $r = as( 'acquire', 'speak', 'cause=claude.t4 one too many' );
    ok( $r->{'mode'} eq 'false' && $r->{'data'} eq 'speaker queue full',
        'held requests are bounded' );
    as( 'claude', 'speaker-claim', 'cause=claude.t4' );
    $NOW += 4200 * 270;
    $r = as( 'claude', 'speaker-decide', 'cause=claude.t4 defer' );
    ok( scalar( plays() ) == 5 && !keys %{ held() },
        'past the hold limit renewals release '
            . 'the originals to direct speech once'
    );
}

##[ zenka voices ]############################################################
{
    my $dir = fresh('host-a');
    as( 'acquire', 'speak', 'default voice words' );
    my ($e) = plays();
    my $v0 = $data{'tts'}{'ref'}{ $e->{'ref'} }{'profile'}{'id'};
    ok( $v0 eq 'cpu-female', 'unmapped zenka uses the elf default' );
    ok( as( 'acquire', 'zenka-voice', 'acquire elf-two' )->{'mode'} eq
            'false',
        'a zenka cannot pick its own voice'
    );
    ok( as( 'cube', 'zenka-voice', 'acquire nope' )->{'mode'} eq 'false',
        'an unknown voice is refused' );
    ok( as( 'cube', 'zenka-voice', 'acquire elf-two' )->{'data'} eq
            'acquire : elf-two',
        'AMOS user maps a distinct voice to a zenka'
    );
    as( 'acquire', 'speak', 'nocache mapped voice words' );
    my ($m) = grep { $ARG->{'ref'} ne $e->{'ref'} } plays();
    ok( $data{'tts'}{'ref'}{ $m->{'ref'} }{'profile'}{'id'} eq 'elf-two',
        'mapped zenka renders with its voice' );
    my $k1 = $code{'tts.cache.key'}->(
        'same words', $code{'tts.voice.resolve'}->( undef, FALSE, 'acquire' )
    );
    my $k2 = $code{'tts.cache.key'}->(
        'same words', $code{'tts.voice.resolve'}->( undef, FALSE, 'models' )
    );
    ok( $k1 ne $k2, 'voice cache keys stay separate per voice' );
    ok( as( 'cube', 'voice', 'elf-two' )->{'mode'} eq 'true'
            && $code{'tts.voice.resolve'}->( undef, FALSE, 'acquire.child' )
            ->{'id'} eq 'elf-two',
        'a default swap leaves the mapping, children share it'
    );
    as( 'cube', 'voice', 'cpu-female' );
    $code{'tts.state.save'}->();
    delete $data{'tts'}{'state'}{'zenka_voice'};
    $code{'tts.state.load'}->();
    ok( ( $data{'tts'}{'state'}{'zenka_voice'}{'acquire'} // '' ) eq
            'elf-two',
        'the mapping survives a reload [ native state line ]'
    );
    ok( as( 'cube', 'zenka-voice', '' )->{'data'}
            =~ m{:\. acquire elf-two \.:},
        'mappings are listed'
    );
    as( 'cube', 'zenka-voice', 'acquire default' );
    ok( !defined $code{'tts.voice.for_zenka'}->('acquire'),
        'AMOS user clears a mapping' );
    $data{'tts'}{'cfg'}{'zenka_voice'}{'models'} = 'gone-voice';
    ok( $code{'tts.voice.resolve'}->( undef, FALSE, 'models' )->{'id'} eq
            'cpu-female',
        'an unusable mapping falls back to the default'
    );
    ok( $code{'tts.voice.resolve'}->( 'elf-two', TRUE, 'models' )->{'id'} eq
            'elf-two',
        'an authorized explicit voice wins'
    );
}

##[ speaker field through the target path and avatars ]#######################
{
    $TARGET = 1;
    fresh('host-a');
    $TARGET = 0;
    presence( 'session-a', 'host-a' );
    interact( 'session-a', 'host-a' );
    my $ref = ready_ref('target words');
    my $p   = $code{'tts.target.play_submit'}->(
        {   'ref'       => $ref,
            'priority'  => 'notification',
            'requester' => 'claude',
            'origin'    => 'acquire',
            'speaker'   => 'claude',
            'origins'   => 2,
        }
    );
    my ($e) = plays();
    ok( $p->{'ok'}
            && defined $e
            && $e->{'origin'} eq 'acquire'
            && $e->{'speaker'} eq 'claude'
            && $e->{'origins'} == 2,
        'local target playback keeps origin zenka, speaker and count'
    );
    my $lease = {
        'id'      => 'target-x',
        'session' => 'session-b',
        'host'    => 'host-b'
    };
    $data{'tts'}{'target'}{'presence'}{'session-b'} = {
        'state' => 'present',
        'audio' => 1,
        'host'  => 'host-b',
        'route' => 'host-b.tts'
    };
    $data{'tts'}{'cfg'}{'target'}{'peers'}            = 'host-b';
    $data{'tts'}{'cfg'}{'target'}{'routes'}{'host-b'} = 'host-b.tts';
    @SENT                                             = ();
    $code{'tts.target.deliver'}->(
        {   'id'        => 'play-9',
            'ref'       => $ref,
            'voice'     => 'cpu-female',
            'priority'  => 'notification',
            'origin'    => 'host-a',
            'origin_id' => 'acquire',
            'speaker'   => 'claude',
            'origins'   => 2,
            'requester' => { 'id' => 'claude' },
            'spec'      => 'target words'
        },
        $lease
    );
    my $args = @SENT ? $SENT[-1]{'call_args'}{'args'} : '';
    ok( $args        =~ m{origin=host-a}
            && $args =~ m{origin_zenka=acquire}
            && $args =~ m{speaker=claude}
            && $args =~ m{origins=2},
        'remote delivery carries origin zenka and speaker apart from the host'
    );

    my $sum = 'A' x 52;
    mkdir "$data{'tts'}{'path'}{'data'}/avatars", 0700;
    $data{'tts'}{'avatar'}{'rec'}{'acquire'}
        = { 'selected' => 'c1', 'cand' => { 'c1' => { 'sum' => $sum } } };
    for my $kind (qw| small large |) {
        my $path = $code{'tts.avatar.path'}->( 'acquire', $sum, $kind );
        open my $fh, '>', $path or die;
        close $fh;
    }
    my $av = $code{'tts.avatar.for_play'}->(
        { 'origin' => 'acquire', 'speaker' => 'claude', 'origins' => 3 } );
    ok( $av
            && $av->{'origin'} eq 'acquire'
            && $av->{'speaker'} eq 'claude'
            && $av->{'more'} == 2,
        'avatar keeps the origin kitten, speaker indicator and extra count'
    );
    $av = $code{'tts.avatar.for_play'}
        ->( { 'origin' => 'acquire', 'speaker' => 'acquire' } );
    ok( $av && !defined $av->{'speaker'} && !defined $av->{'more'},
        'direct speech shows no speaker indicator' );
}

##[ priority rules, refused plays, aliased callers, per requester causes ]####
{
    fresh('host-a');
    my $r = as( 'acquire', 'speak',
        'priority=user-command cause=claude.t6 loud' );
    ok( $r->{'mode'} eq 'false'
            && $r->{'data'} eq 'priority not allowed'
            && !keys %{ held() },
        'a held request keeps the priority rules of direct speech'
    );
    as( 'acquire', 'speak',         'cause=claude.t6 muted summary' );
    as( 'claude',  'speaker-claim', 'cause=claude.t6' );
    $data{'tts'}{'muted'} = TRUE;
    $r = as( 'claude', 'speaker-decide',
        'cause=claude.t6 summary all quiet' );
    ok( $r->{'mode'} eq 'false'
            && keys %{ claims() } == 1
            && keys %{ held() } == 1,
        'a refused summary play keeps the claim and its requests'
    );
    $data{'tts'}{'muted'} = FALSE;
    ok( as( 'claude', 'speaker-claim', 'claude.t6' )->{'data'} eq
            'expected cause=<cause>',
        'a bare cause word is refused'
    );

    $data{'tts'}{'cfg'}{'mediate'}{'aliased'} = 1;
    $r = as( 'cube', 'speaker-decide',
        'claude kind:zenka cause=claude.t6 summary all quiet now' );
    ok( $r->{'mode'} eq 'true' && $r->{'data'} =~ m{\Asummarized},
        'aliased : the cube-announced speaker decides'
    );
    as( 'acquire', 'speak', 'cause=claude.t7 another' );
    $r = as( 'cube', 'speaker-claim', 'kimi kind:zenka cause=claude.t7' );
    ok( $r->{'mode'} eq 'false',
        'aliased : the announced name still needs the cause' );
    $r = as( 'cube', 'speaker-claim', 'claude kind:zenka claude' );
    ok( $r->{'mode'} eq 'false',
        'aliased : a bare name never becomes the cause' );
    $data{'tts'}{'cfg'}{'mediate'}{'aliased'} = 0;

    ## held speech targets the cube-announced sending session ##
    fresh('host-a');
    $r = as( 'cube', 'speak',
        'acquire kind:zenka sid:sess-41 cause=claude.t9 routed words' );
    my ($held_sid) = map { $ARG->{'session'} } values %{ held() };
    ok( scalar( $r->{'data'} =~ m{\Aheld} )
            && ( $held_sid // '' ) eq 'sess-41',
        'a held request keeps the cube alias session as its target'
    );
    fresh('host-a');
    $data{'tts'}{'test'}{'session_user'} = 'acquire';
    {
        local $call = {
            'args'     => 'cause=claude.t9 direct words',
            'reply_id' => 77,
            'param'    => { 'route_source_sid' => 'spoofed' }
        };
        $r = $code{'tts.cmd.speak'}->($call);
        run_idle();
    }
    ($held_sid) = map { $ARG->{'session'} } values %{ held() };
    ok( scalar( ( $r->{'data'} // '' ) =~ m{\Aheld} )
            && ( $held_sid // '' ) eq '',
        'a direct caller holds with no target '
            . 'session, param route_source_sid is ignored'
    );

    fresh('host-a');
    my $p = as( 'acquire', 'prepare', 'cause=claude.t8 shared words' );
    my ($ref) = $p->{'data'} =~ m{\A(tts\.\S+)};
    as( 'models', 'prepare', 'shared words' );
    $r = as( 'models', 'play', $ref );
    ok( $r->{'data'} !~ m{\Aheld}, 'a cause belongs to its requester only' );
    $r = as( 'acquire', 'play', $ref );
    ok( scalar( $r->{'data'} =~ m{\Aheld} ),
        'the preparing requester stays held'
    );
    ok( as( 'cube', 'zenka-voice', 'tts elf-two' )->{'mode'} eq 'false',
        'tts itself keeps the default voice' );
}

##[ status and logs ]#########################################################
{
    fresh('host-a');
    as( 'acquire', 'speak', 'cause=claude.t5 secret plan words' );
    my $st = $code{'tts.status.all'}->();
    ok( $st =~ m{speakers : held=1 claims=0}, 'status counts held requests' );
    ok( !grep( {m{secret plan}} @LOG ) && $st !~ m{secret plan},
        'held text never enters logs or status' );
}

say "\npassed $pass failed $fail";
say '# live only : cube alias of speaker-claim '
    . '\ speaker-decide [ caller name ],';
say '# claude \ kimi \ coding reacting '
    . 'through real routes, real timer ordering,';
say '# audible summary once for several zenki, '
    . 'held requests across an on-demand exit';
exit( $fail ? 1 : 0 );

#,,,.,.,.,,.,,,,.,,,.,..,,,,,,,..,,,.,,,.,,.,,..,,...,...,...,,.,,,,.,,,,,,.,,
#74ULYDQJWTPH52JZIV4ICCHTMMHZ6MDGOZ6FHIVJ6KCRTULHLF3AWUU3CKU45FQBCVSOXYCNP4ZO2
#\\\|DYOPVWDP6XRHAOBDYLAUMYE64CFQBPLLM27Y5MVNDIWPQQGPBUK \ / AMOS7 \ YOURUM ::
#\[7]3QD5XLKTSHVIP5CGCKBP6B6575OJR2FGRUI3W3HHG4HPTPOTYGDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
