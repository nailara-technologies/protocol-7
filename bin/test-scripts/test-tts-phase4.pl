#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## tts phase 4 : audio presence, session and host leases, contender slots,  ##
## guarded remote handover, redacted routing and deterministic re-prepare.  ##
## real tts modules and bmw references, fake clock and event loop. no zenka ##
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

my $tmp = tempdir( 'tts-phase4-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
my %RENDER_SPEC;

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
                },
                'default_voice'      => 'cpu-female',
                'allow'              => { 'claude' => 'user-command' },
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
                    'enabled'        => 1,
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

sub submit_target {
    my ( $ref, $session, $host, %arg ) = @ARG;
    return $code{'tts.target.submit'}->(
        {   'ref'            => $ref,
            'priority'       => $arg{'priority'}  // 'notification',
            'requester'      => $arg{'requester'} // 'cube',
            'requester_info' => $arg{'who'},
            'target_session' => $session,
            'target_host'    => $host,
            'spec'           => $arg{'spec'} // $RENDER_SPEC{$ref},
            'deadline'       => $arg{'deadline'},
        }
    );
}

sub lease       { return $data{'tts'}{'target'}{'lease'} }
sub requests    { return $data{'tts'}{'target'}{'requests'}   // {} }
sub contenders  { return $data{'tts'}{'target'}{'contenders'} // [] }
sub target_host { return defined lease() ? lease()->{'host'} : '' }

##[ presence snapshots, duplicate registration and reconnect ]################
{
    fresh('host-a');
    my $r = presence( 'session-a', 'host-a' );
    ok( $r->{'ok'} && $r->{'state'} eq 'present',
        'present audio registration' );
    $r = presence( 'session-a', 'host-a' );
    ok( $r->{'state'} eq 'duplicate', 'duplicate registration is harmless' );
    $r = presence(
        'session-u', 'host-u',
        'state' => 'unknown',
        'audio' => 0
    );
    ok( $r->{'ok'}, 'unknown snapshot accepted as unknown' );
    ok( !interact( 'session-u', 'host-u' )->{'ok'},
        'unknown presence cannot acquire a target'
    );
    ok( !presence( 'session-r', 'host-r', 'class' => 'renderer' )->{'ok'},
        'tts-only renderer presence is refused' );
    $r = presence( 'session-a', 'host-a', 'state' => 'gone', 'audio' => 0 );
    ok( $r->{'state'} eq 'gone', 'gone snapshot applied' );
    $r = presence( 'session-a', 'host-a' );
    ok( $r->{'reconnect'} == 1, 'reconnect creates fresh eligible presence' );
    my $stale = presence(
        'session-a', 'host-a',
        'state' => 'gone',
        'audio' => 0,
        'now'   => $NOW - 4200
    );
    ok( $stale->{'state'} eq 'stale'
            && $data{'tts'}{'target'}{'presence'}{'session-a'}{'audio'},
        'an older subscription snapshot cannot undo reconnect'
    );
}

##[ first interaction, renewal and stable fast-chat context ]#################
{
    fresh('host-a');
    presence( 'session-a', 'host-a' );
    presence( 'session-b', 'host-b' );
    my $ref = ready_ref('ambiguous presence waits');
    my $p   = submit_target( $ref, '', 'host-a' );
    ok( $p->{'ok'}
            && $p->{'state'} eq 'waiting'
            && !defined $data{'tts'}{'play'}{'active'},
        'ambiguous initial presence holds playback'
    );
    my $a = interact( 'session-a', 'host-a' );
    ok( $a->{'state'} eq 'acquired' && target_host() eq 'host-a',
        'first eligible interaction acquires the target'
    );
    ok( defined $data{'tts'}{'play'}{'active'},
        'held request plays after the first interaction'
    );
    my $id      = $a->{'lease'};
    my $context = $a->{'context'};
    my $until   = lease()->{'until'};
    $NOW += 1000;
    my $before = grep { $ARG eq 'tts-target-lease' } @INTERVAL;
    my $again  = interact( 'session-a', 'host-a' );
    my $after  = grep { $ARG eq 'tts-target-lease' } @INTERVAL;
    ok( $again->{'state'} eq 'renewed'
            && $again->{'lease'} eq $id
            && $again->{'context'} eq $context
            && lease()->{'until'} > $until,
        'repeated interaction renews one stable conversational context'
    );
    ok( $after == $before + 1,
        'renewal asks base.interval.next exactly once' );
    my $b = interact( 'session-b', 'host-b' );
    ok( $b->{'state'} eq 'waiting' && target_host() eq 'host-a',
        'another interaction cannot steal an active lease'
    );
    my $status = $code{'tts.target.status'}->();
    ok( $status        =~ m|host=host-a|
            && $status =~ m|session=interactive|
            && $status !~ m|session-a|,
        'status exposes generic host and safe session class only'
    );
    ok( @TIMERS >= 2 && ( grep { $ARG->{'after'} == 2.5 } @TIMERS ) >= 2,
        'lease timers use the delay returned by base.interval.next'
    );
}

##[ contender order and acknowledged host transfer ]##########################
{
    fresh('host-a');
    presence( 'session-a', 'host-a' );
    presence( 'session-b', 'host-b' );
    presence( 'session-c', 'host-c' );
    interact( 'session-a', 'host-a' );
    my $ra = ready_ref('request from alpha');
    my $rb = ready_ref('request from beta');
    my $rc = ready_ref('request from gamma');
    submit_target( $ra, 'session-a', 'host-a' );
    submit_target( $rb, 'session-b', 'host-b' );
    submit_target( $rc, 'session-c', 'host-c' );
    submit_target( $rb, 'session-b', 'host-b' );
    ok( scalar @{ contenders() } == 2
            && contenders()->[0]{'session'} eq 'session-b'
            && contenders()->[1]{'session'} eq 'session-c',
        'competing requests join once in first-come order'
    );
    ok( defined $data{'tts'}{'play'}{'active'} && scalar(
            grep { $ARG->{'command'} =~ m|^host-[bc]\.tts\.target-receive| }
                @SENT
        ) == 0,
        'contenders never steal or play beside the current host'
    );
    $NOW = lease()->{'until'};
    $code{'tts.target.pump'}->();
    ok( target_host() eq 'host-b',
        'first contender receives the lapsed slot' );
    ok( !defined $data{'tts'}{'play'}{'active'},
        'old local audio stops at lease lapse'
    );
    my @beta = grep {
               $ARG->{'command'} =~ m|^host-b\.tts\.target-receive|
            && $ARG->{'call_args'}{'args'} !~ m|op=stop|
    } @SENT;
    ok( @beta == 2
            && scalar( grep { $ARG->{'command'} =~ m|^host-c\.| } @SENT )
            == 0,
        'only the new leaseholder receives its eligible requests'
    );
    $NOW = lease()->{'until'};
    $code{'tts.target.pump'}->();
    ok( target_host() eq 'host-c', 'next contender slot is established' );
    ok( defined $data{'tts'}{'target'}{'stopping'}
            && scalar( grep { $ARG->{'command'} =~ m|^host-c\.| } @SENT )
            == 0,
        'new host waits for the old host stop acknowledgement'
    );
    my ($stop) = grep {
               $ARG->{'command'} =~ m|^host-b\.tts\.target-receive|
            && $ARG->{'call_args'}{'args'} =~ m|op=stop|
    } @SENT;
    ok( defined $stop,
        'handover sends an old-host stop with a reply handler' );
    $code{'tts.target.stop_reply'}
        ->( { 'cmd' => 'TRUE', 'params' => $stop->{'reply'}{'params'} } );
    ok( !defined $data{'tts'}{'target'}{'stopping'} && scalar(
            grep { $ARG->{'command'} =~ m|^host-c\.tts\.target-receive| }
                @SENT
        ) > 0,
        'stop acknowledgement releases only the next target slot'
    );
}

##[ presence loss, retained work and reconnect ]##############################
{
    fresh('host-a');
    presence( 'session-a', 'host-a' );
    presence( 'session-b', 'host-b' );
    interact( 'session-a', 'host-a' );
    my $ref = ready_ref('retained AMOS user notification');
    my $p   = submit_target( $ref, 'session-a', 'host-a' );
    submit_target( $ref, 'session-b', 'host-b' );
    ok( $p->{'state'} eq 'started',
        'current target starts before presence loss' );
    presence( 'session-a', 'host-a', 'state' => 'gone', 'audio' => 0 );
    ok( target_host() eq 'host-b' && !defined $data{'tts'}{'play'}{'active'},
        'presence loss ends the lease and stops local audio immediately'
    );
    ok( scalar(
            grep { $ARG->{'command'} =~ m|^host-b\.tts\.target-receive| }
                @SENT
        ) > 0,
        'eligible retained requests move to the next leaseholder'
    );
    presence( 'session-a', 'host-a' );
    my $waiting = interact( 'session-a', 'host-a' );
    ok( $waiting->{'state'} eq 'waiting' && target_host() eq 'host-b',
        'reconnect alone cannot steal the new lease' );
}

##[ route authorization and redacted remote fields ]##########################
{
    fresh('host-a');
    ok( !presence( 'session-x', 'host-x', 'route' => 'elsewhere.tts' )
            ->{'ok'},
        'unauthorized registered host route is refused'
    );
    fresh( 'host-a', 'routes' => { 'host-b' => 'host-b.tts' } );
    presence( 'session-a', 'host-a' );
    presence( 'session-b', 'host-b' );
    interact( 'session-b', 'host-b' );
    my $secret = 'token=abcd1234efgh5678ijkl9012mnop3456';
    my $ref    = ready_ref("routing redaction $secret");
    my $p      = submit_target( $ref, 'session-b', 'host-b' );
    ok( $p->{'ok'} && $p->{'state'} eq 'waiting', 'remote request accepted' );
    my ($send)
        = grep { $ARG->{'command'} eq 'host-b.tts.target-receive' } @SENT;
    my $body = defined $send ? $send->{'call_args'}{'data'} : '';
    ok( defined $send
            && $body !~ m|\Q$secret\E|
            && $body =~ m|redacted value|,
        'routed request body contains redacted text only'
    );
    ok( join( ' ', @LOG ) !~ m|\Q$secret\E|,
        'remote routing logs contain no utterance text' );
}

##[ remote cache miss, requester notice and reference lifetime ]##############
{
    fresh('host-a');
    presence( 'session-b', 'host-b' );
    interact( 'session-b', 'host-b' );
    my $ref = ready_ref('deterministic remote preparation');
    my $p   = submit_target(
        $ref,
        'session-b',
        'host-b',
        'who' => {
            'id'          => 'claude',
            'route'       => 'mcp',
            'correlation' => 'corr-7'
        },
    );
    my ($send)
        = grep { $ARG->{'command'} eq 'host-b.tts.target-receive' } @SENT;
    my $origin_lease = { %{ lease() } };
    my %args         = map { split m|=|, $ARG, 2 }
        split m|\s+|, $send->{'call_args'}{'args'};
    my $spec = $send->{'call_args'}{'data'};

    fresh('host-b');
    presence( 'session-b', 'host-b' );
    my $sync = $code{'tts.target.sync'}->(
        {   'op'      => 'lease',
            'session' => 'session-b',
            'host'    => 'host-b',
            'id'      => $origin_lease->{'id'},
            'context' => $origin_lease->{'context'},
            'until'   => $origin_lease->{'until'},
            'epoch'   => $origin_lease->{'epoch'},
            'delay'   => 2.5,
        }
    );
    ok( $sync->{'ok'} && lease()->{'id'} eq $origin_lease->{'id'},
        'peer lease sync preserves target and context identity'
    );
    $args{'spec'} = $spec;
    my $r = $code{'tts.target.receive'}->( \%args );
    ok( $r->{'ok'} && $r->{'state'} eq 'waiting',
        'selected host accepts a cache miss and attaches playback' );
    ok( defined $data{'tts'}{'ref'}{$ref}
            && $data{'tts'}{'ref'}{$ref}{'state'} eq 'queued'
            && $data{'tts'}{'ref'}{$ref}{'subs'}{'claude'}{'correlation'} eq
            'corr-7',
        'cache miss re-prepares the same reference with original subscription'
    );
    run_idle();
    ok( $data{'tts'}{'ref'}{$ref}{'state'} eq 'ready'
            && defined $data{'tts'}{'play'}{'active'},
        'deterministic remote render completes into local playback'
    );
    ok( scalar(
            grep {
                       $ARG->{'command'} eq 'mcp.tts-render-ready'
                    && $ARG->{'call_args'}{'args'} =~ m|\Q$ref\E|
            } @SENT
        ) > 0,
        'requester receives its ready notice on the selected host'
    );
    ok( @BACKEND == 1 && $BACKEND[0] eq $spec,
        'only the redacted canonical specification reaches the renderer' );
    player_end();
    presence( 'session-b', 'host-b', 'state' => 'gone', 'audio' => 0 );
    ok( $data{'tts'}{'ref'}{$ref}{'state'} eq 'ready',
        'originating session teardown does not remove the reference' );
    my $again = $code{'tts.play.submit'}->(
        {   'ref'          => $ref,
            'priority'     => 'notification',
            'requester'    => 'claude',
            'target_local' => TRUE,
        }
    );
    ok( $again->{'ok'} && $again->{'state'} eq 'started',
        'prepared reference remains playable after session teardown'
    );
}

##[ trusted command registration and renderer refusal ]#######################
{
    fresh('host-a');
    local $call
        = { 'args' => 'audio', 'session_id' => 'direct-amos-user-session' };
    $data{'tts'}{'test'}{'session_user'} = 'cube';
    my $r = $code{'tts.cmd.target-register'}->();
    ok( $r->{'mode'} eq 'true'
            && $data{'tts'}{'target'}{'presence'}{'direct-amos-user-session'}
            {'audio'},
        'command registration uses the trusted transport session'
    );
    $data{'session'}{'id'} = 'renderer-session';
    local $call = { 'args' => 'audio', 'session_id' => 'renderer-session' };
    $r = $code{'tts.cmd.target-register'}->();
    ok( $r->{'mode'} eq 'false',
        'the tts connection itself cannot register' );
}

##[ speech target from the caller user and session ]##########################
{
    fresh('host-a');
    $data{'tts'}{'test'}{'session_user'} = 'cube';
    local $call = {
        'args'       => 'taeki kind:user sid:desk-77 audio',
        'session_id' => 'cube',
    };
    my $r   = $code{'tts.cmd.target-register'}->();
    my $rec = $data{'tts'}{'target'}{'presence'}{'desk-77'} // {};
    ok( $r->{'mode'} eq 'true' && ( $rec->{'user'} // '' ) eq 'taeki',
        'aliased registration keeps the caller user on the presence'
    );

    my $ref = ready_ref('speak to the desktop');
    my $who = {
        'id'           => 'cube',
        'session_user' => 'cube',
        'route'        => 'cube',
        'source'       => 'taeki'
    };
    my $one = sub {
        $who->{'sid'} = shift;
        return { 'session_id' => 'cube' };
    };
    my $out = $code{'tts.play.command'}
        ->( $one->('p7c-901'), $ref, 'notification', $who, {} );
    my ($req) = grep { $ARG->{'ref'} eq $ref } values %{ requests() };
    ok( $out->{'mode'} ne 'false'
            && defined $req
            && $req->{'session'} eq 'desk-77',
        'a one-shot call speaks at the user own present audio session'
    );

    %{ requests() } = ();
    $out = $code{'tts.play.command'}
        ->( $one->('desk-77'), $ref, 'notification', $who, {} );
    ($req) = grep { $ARG->{'ref'} eq $ref } values %{ requests() };
    ok( defined $req && $req->{'session'} eq 'desk-77',
        'a present registered sending session is used directly'
    );

    my $other     = { %{$who}, 'source' => 'guest' };
    my $one_other = sub {
        $other->{'sid'} = shift;
        return { 'session_id' => 'cube' };
    };
    $out = $code{'tts.play.command'}
        ->( $one_other->('p7c-902'), $ref, 'notification', $other, {} );
    ok( $out->{'mode'} eq 'false'
            && $out->{'data'} =~ m|no present audio session for guest|,
        'another user without a session is refused with the reason'
    );

    $data{'tts'}{'cfg'}{'amos_user'} = 'guest';
    my $queued = scalar @{ $data{'tts'}{'play'}{'queue'} };
    $out = $code{'tts.play.command'}
        ->( $one_other->('p7c-903'), $ref, 'notification', $other, {} );
    ok( $out->{'mode'} ne 'false',
        'an AMOS user here without a session plays locally' );

    presence( 'desk-77', 'host-a', 'state' => 'gone', 'audio' => 0 );
    delete $data{'tts'}{'cfg'}{'amos_user'};
    $out = $code{'tts.play.command'}
        ->( $one->('p7c-904'), $ref, 'notification', $who, {} );
    ok( $out->{'mode'} eq 'false', 'a gone desktop session is not chosen' );
}

##[ a caller-sent param route_source_sid never picks a session ]##############
{
    fresh('host-a');
    $data{'tts'}{'test'}{'session_user'} = 'cube';
    presence( 'spoof-9', 'host-a' );
    $data{'tts'}{'target'}{'session_user'}{'spoof-9'} = 'guest';
    local $call = {
        'args'       => 'taeki kind:user sid:desk-77 audio',
        'session_id' => 'cube',
    };
    $code{'tts.cmd.target-register'}->();

    my $ref   = ready_ref('spoofed route source');
    my $spoof = { 'route_source_sid' => 'spoof-9' };
    my $who   = {
        'id'           => 'cube',
        'session_user' => 'cube',
        'route'        => 'cube',
        'source'       => 'taeki',
        'sid'          => 'desk-77',
    };
    %{ requests() } = ();
    my $out = $code{'tts.play.command'}->(
        { 'session_id' => 'cube', 'param' => $spoof },
        $ref, 'notification', $who, {}
    );
    my ($req) = grep { $ARG->{'ref'} eq $ref } values %{ requests() };
    ok( defined $req && $req->{'session'} eq 'desk-77',
        'alias sid wins over a spoofed param route_source_sid'
    );

    ## local direct caller : no alias sid, the spoof must not route it ##
    $data{'tts'}{'cfg'}{'amos_user'} = 'taeki';
    my $local_who = {
        'id'           => 'taeki',
        'session_user' => 'taeki',
        'route'        => 'taeki',
        'source'       => 'taeki',
    };
    %{ requests() } = ();
    $out = $code{'tts.play.command'}->(
        { 'session_id' => 'direct-1', 'param' => $spoof },
        $ref, 'notification', $local_who, {}
    );
    ok( $out->{'mode'} ne 'false'
            && !
            grep( { ( $ARG->{'session'} // '' ) eq 'spoof-9' }
            values %{ requests() } ),
        'empty sid stays local, a spoofed route_source_sid is ignored'
    );
    delete $data{'tts'}{'cfg'}{'amos_user'};

    ## target.caller : a direct registration with a spoofed param ##
    local $call = {
        'args'       => 'audio',
        'session_id' => 'direct-amos-user-session',
        'param'      => { 'route_source_sid' => 'spoof-7' },
    };
    my $r = $code{'tts.cmd.target-register'}->();
    ok( $r->{'mode'} eq 'true'
            && $data{'tts'}{'target'}{'presence'}{'direct-amos-user-session'}
            && !$data{'tts'}{'target'}{'presence'}{'spoof-7'},
        'target registration ignores a spoofed param route_source_sid'
    );
}

##[ liveness of a gone cube session and the bounded target wait ]#############
{
    fresh('host-a');
    $data{'tts'}{'target'}{'session_user'}
        = { '4711' => 'taeki', '4712' => 'taeki', '5000' => 'taeki' };
    presence( '4711', 'host-a' );
    presence( '4712', 'host-a' );
    presence( '5000', 'host-b', 'sync' => 1 );
    ok( scalar(
            grep { ( $ARG->{'handler'} // '' ) eq 'tts.target.liveness' }
                @TIMERS
        ) == 1,
        'a local presence starts one liveness rhythm'
    );
    ok( !scalar( grep { ( $ARG->{'command'} // '' ) eq 'list' } @SENT ),
        'registration alone sends no session query' );

    my $ref = ready_ref('speak to a gone session');
    $data{'tts'}{'cfg'}{'amos_user'} = 'taeki';
    my $who = {
        'id'           => 'cube',
        'session_user' => 'cube',
        'route'        => 'cube',
        'source'       => 'taeki',
        'sid'          => '9999',
    };
    my $out = $code{'tts.play.command'}->(
        { 'session_id' => 'cube', 'reply_id' => 'r-live-1' },
        $ref, 'notification', $who, {}
    );
    ok( $out->{'mode'} eq 'deferred',
        'speak before the liveness reply waits on the chosen presence' );
    my ($query) = grep { ( $ARG->{'command'} // '' ) eq 'list' } @SENT;
    my $args = defined $query ? $query->{'call_args'}{'args'} : '';
    ok( $args =~ m{4711} && $args =~ m{4712} && $args !~ m{5000},
        'one cube query for the local presences only'
    );
    my ($req) = grep { $ARG->{'ref'} eq $ref } values %{ requests() };
    ok( defined $req
            && $req->{'session'} eq '4711'
            && defined $req->{'wait_until'},
        'the waiting request carries a wait bound'
    );

    ## a failed query decides nothing ##
    $code{'tts.target.liveness_reply'}->(
        {   'cmd'    => 'FALSE',
            'data'   => 'denied',
            'params' => $query->{'reply'}{'params'}
        }
    );
    ok( $data{'tts'}{'target'}{'presence'}{'4711'}{'state'} eq 'present',
        'a refused query never marks a session gone' );

    ## 4711 gone, 4712 of the same user still connected ##
    my $table
        = " : usid :.  : protocol :.  : type :. "
        . " : mode :.  : uname :.    : since :.\n"
        . ( '-' x 40 )
        . "\n  4712    protocol-7      unix "
        . "     client      taeki       1h\n";
    $code{'tts.target.liveness_reply'}->(
        {   'cmd'    => 'SIZE',
            'data'   => $table,
            'params' => $query->{'reply'}{'params'}
        }
    );
    my $p = $data{'tts'}{'target'}{'presence'};
    ok( $p->{'4711'}{'state'} eq 'gone' && $p->{'4712'}{'state'} eq 'present',
        'a closed session is gone while the same user stays present elsewhere'
    );
    ok( $p->{'5000'}{'state'} eq 'present',
        'a presence of another host is left alone'
    );
    ok( $req->{'state'} eq 'expired' && defined $req->{'moved'},
        'the AMOS user request of the gone session plays here instead'
    );
    ok( !scalar(
            grep { $ARG->{'session'} eq '4711' }
                @{ $data{'tts'}{'target'}{'contenders'} // [] }
        ),
        'the gone session leaves the contender queue'
    );

    ## a reused sid of another user is gone too ##
    $data{'tts'}{'target'}{'session_user'}{'4713'} = 'taeki';
    presence( '4713', 'host-a' );
    $code{'tts.target.liveness_reply'}->(
        {   'cmd'  => 'SIZE',
            'data' => $table
                . "  4713    protocol-7      unix  "
                . "    client      guest       1h\n",
            'params' => { 'sids' => ['4713'] }
        }
    );
    ok( $p->{'4713'}{'state'} eq 'gone',
        'a sid reused by another user is gone'
    );

    ## a live presence that never interacts : the bound answers ##
    delete $data{'tts'}{'cfg'}{'amos_user'};
    @REPLIES = ();
    my $ref2 = ready_ref('nobody takes this');
    $out = $code{'tts.play.command'}->(
        { 'session_id' => 'cube', 'reply_id' => 'r-live-2' },
        $ref2, 'notification', { %{$who}, 'sid' => '4712' }, {}
    );
    ok( $out->{'mode'} eq 'deferred',
        'a live presence without a lease waits' );
    my ($req2) = grep { $ARG->{'ref'} eq $ref2 } values %{ requests() };
    $NOW = $req2->{'wait_until'} + 1;
    $code{'tts.target.unreachable_sweep'}->( bless {}, 'Event::Watcher' );
    ok( $req2->{'state'} eq 'failed'
            && scalar(
            grep {
                       $ARG->[0] eq 'r-live-2'
                    && $ARG->[1]{'mode'} eq 'false'
                    && $ARG->[1]{'data'} =~ m{no target lease}
            } @REPLIES
            ),
        'past the bound a non-AMOS user hears the reason, nothing hangs'
    );
    ## another session holds the lease : the caller past the bound hears ##
    ## 'waiting', the request keeps its place with a new bound           ##
    $data{'tts'}{'target'}{'session_user'}{'4714'} = 'taeki';
    presence( '4714', 'host-a' );
    interact( '4712', 'host-a' );
    ok( defined $data{'tts'}{'target'}{'lease'}
            && $data{'tts'}{'target'}{'lease'}{'session'} eq '4712',
        'fixture : 4712 holds the lease'
    );
    @REPLIES = ();
    my $ref3 = ready_ref('wait behind the holder');
    $out = $code{'tts.play.command'}->(
        { 'session_id' => 'cube', 'reply_id' => 'r-live-3' },
        $ref3, 'notification', { %{$who}, 'sid' => '4714' }, {}
    );
    my ($req3) = grep { $ARG->{'ref'} eq $ref3 } values %{ requests() };
    ok( defined $req3 && $req3->{'state'} eq 'queued',
        'a request of a live non-holder waits behind the lease'
    );
    my $first_bound = $req3->{'wait_until'};
    $NOW = $first_bound + 1;
    $code{'tts.target.unreachable_sweep'}->( bless {}, 'Event::Watcher' );
    ok(        $req3->{'state'} eq 'queued'
            && $req3->{'wait_until'} > $first_bound
            && scalar(
            grep {
                       $ARG->[0] eq 'r-live-3'
                    && $ARG->[1]{'mode'} eq 'true'
                    && $ARG->[1]{'data'} =~ m{^waiting }
            } @REPLIES
            ),
        'past the bound behind a held lease the '
            . 'caller hears waiting, a new bound follows'
    );
}

say "\npassed $pass failed $fail";
say '# live only : two real hosts, cube '
    . 'session propagation and route grants,';
say '# real presence loss, audible output only at the current leaseholder,';
say '# real timer event ordering and remote stop acknowledgement timing';
exit( $fail ? 1 : 0 );

#,,,.,.,,,,,.,,,,,..,,,,,,,.,,.,.,,.,,.,.,,.,,..,,...,...,...,.,.,.,.,,..,.,,,
#VIXPQEKL7IPDKB5GUAT665NJE2LE255N4UJRQ5323KCYVD74OVSC3ZRUY3RESJS2MCXWEVXAXHLVE
#\\\|EZ2MISKBVGJPEQZWMEIJH7CPFIESVCFYI3VR5XNMJCCZTWMSKLE \ / AMOS7 \ YOURUM ::
#\[7]2RFXKM6WUOMGWGGIXOPV4XQVAUWUZXZEPK23OEWVXP7SWTGIQYBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
