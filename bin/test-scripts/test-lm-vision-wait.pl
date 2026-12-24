#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## lm-vision waiting for the gpu : poll rhythm from base.interval.next,    ##
## quiet poll lines, the gpu lease held by another zenka, expired requests ##
## answered, a vision model load asked from coding when none is loaded.    ##
## compiles the real src/lm-vision.* modules it drives. stubbed : routing, ##
## timers, replies, clock. no zenka started, no model run                  ##
use File::Spec;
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

use constant TRUE  => 5;
use constant FALSE => 0;

my $root_path = $main::root_path;

our %data;
our %code;
our $call;

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    die "ok needs exactly a condition and a name\n" if @ARG != 2;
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
    my ($name) = @ARG;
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
    my $sub        = eval "sub { \$call = \$ARG[0] if ref "
        . "\$ARG[0] eq 'HASH'; $translated }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

my @mods = qw|
    lm-vision.pending.check lm-vision.wait_state lm-vision.poll.schedule
    lm-vision.handler.lease_state_reply lm-vision.handler.vision_load_reply
    lm-vision.handler.update_coding_status
    lm-vision.handler.poll_coding_status lm-vision.select_backend
    lm-vision.handler.deadline
    |;
load_module($ARG) for @mods;
ok( 1, 'lm-vision wait modules compile [ ' . scalar(@mods) . ' ]' );

##[ stubs ]###################################################################

my $NOW = 1000;
my ( @LOG, @TIMERS, @SENT, @REPLY, @ANALYZE, @INTERVAL );
my $REACH = 1;
$code{'base.logs'} = sub {
    my ( $lvl, $fmt, @a ) = @ARG;
    push @LOG, [ $lvl, sprintf( $fmt, map { $ARG // '' } @a ) ];
    return TRUE;
};
$code{'base.log'}  = sub { push @LOG, [ $ARG[0], $ARG[1] // '' ]; TRUE };
$code{'base.time'} = sub {$NOW};
$code{'base.interval.next'} = sub {
    push @INTERVAL, { %{ $ARG[0] } };
    return 2.6;
};
$code{'event.add_timer'} = sub { push @TIMERS, shift; return undef };
$code{'protocol-7.command.send.local'} = sub {
    push @SENT, shift;
    return $REACH;
};
$code{'base.callback.cmd_reply'} = sub { push @REPLY, [@ARG]; TRUE };
$code{'lm-vision.cmd.analyze_image'}
    = sub { push @ANALYZE, $ARG[0]; { 'mode' => 'deferred' } };

sub sent_of {
    my $cmd = shift;
    return grep { $ARG->{'command'} eq $cmd } @SENT;
}

sub level1 {
    grep { $ARG->[0] <= 1 } @LOG;
}

sub reset_all {
    @LOG = @TIMERS = @SENT = @REPLY = @ANALYZE = @INTERVAL = ();
}

sub queue {
    my ( $id, $age, $timeout ) = @ARG;
    push @{ $data{'lm-vision'}{'pending_requests'} },
        {
        'image_path' => "/tmp/$id.png",
        'prompt'     => 'is it a kitten',
        'reply_id'   => $id,
        'queued_at'  => $NOW - $age,
        ( defined $timeout ? ( 'timeout' => $timeout ) : () ),
        };
}

##[ poll : both queries, quiet lines, interval from base.interval.next ]######

{
    reset_all();
    $code{'lm-vision.handler.poll_coding_status'}->();
    ok( sent_of('cube.coding.inference-status') == 1
            && sent_of('cube.models.gpu-lease-state') == 1,
        'poll asks coding status and the gpu lease state'
    );
    ok( !level1(), 'poll request line at level 3' );
    $REACH = 0;
    reset_all();
    $code{'lm-vision.handler.poll_coding_status'}->();
    ok( @INTERVAL == 1
            && $INTERVAL[0]{'type'} eq 'lm-vision-poll'
            && @TIMERS == 1
            && $TIMERS[0]{'after'} == 2.6,
        'coding unreachable : retry from base.interval.next'
    );
    ok( scalar( level1() ) == 1
            && scalar grep( { $ARG->[1] =~ m{waiting for coding} } level1() ),
        'one level 1 line on the state change'
    );
    reset_all();
    $code{'lm-vision.handler.poll_coding_status'}->();
    ok( !level1(), 'same state : no new level 1 line' );
    $REACH = 1;
}

##[ gpu lease held by another zenka : wait, no load asked ]###################

{
    reset_all();
    $data{'lm-vision'}{'cached_coding_status'}
        = { 'gpu' => { 'status' => 'unknown', 'pid' => 0 } };
    $code{'lm-vision.handler.lease_state_reply'}->(
        {         'data' => "enabled  : yes\nholder   : "
                . "invoke-web\nage      : 4 s\nwaiting  : \n"
        }
    );
    ok( $data{'lm-vision'}{'lease_holder'} eq 'invoke-web',
        'lease holder cached from models.gpu-lease-state'
    );
    queue( 'r1', 3 );
    $code{'lm-vision.pending.check'}->();
    ok( !sent_of('cube.coding.vision-model'),
        'lease held elsewhere : coding is not asked to load' );
    ok( @{ $data{'lm-vision'}{'pending_requests'} } == 1 && !@REPLY,
        'the request keeps its place' );
    ok( $data{'lm-vision'}{'wait_state'} eq 'gpu busy : held by invoke-web',
        'wait state names the holder' );
    $NOW += 240;
    reset_all();
    $code{'lm-vision.pending.check'}->();
    ok( @REPLY == 1
            && $REPLY[0][0] eq 'r1'
            && $REPLY[0][1]{'data'} =~ m{\Aunknown : gpu busy},
        'older than the caller timeout : unknown : gpu busy at once'
    );
    ok( !@{ $data{'lm-vision'}{'pending_requests'} },
        'answered request leaves the queue'
    );
    ok( scalar grep( { $ARG->[1] =~ m{gave up} } level1() ),
        'gave up logged once at level 1' );
    queue( 'r2', 50, 30 );
    reset_all();
    $code{'lm-vision.pending.check'}->();
    ok( @REPLY == 1 && $REPLY[0][0] eq 'r2',
        'a caller timeout given with the request wins' );
}

##[ no model loaded, lease free : ask coding for its vision model ]###########

{
    reset_all();
    $code{'lm-vision.handler.lease_state_reply'}
        ->( { 'data' => "enabled  : yes\nholder   : none\n" } );
    ok( $data{'lm-vision'}{'lease_holder'} eq '', 'lease free : none' );
    queue( 'r3', 1 );
    reset_all();
    $code{'lm-vision.pending.check'}->();
    my ($load) = sent_of('cube.coding.vision-model');
    ok( $load
            && $load->{'call_args'}{'args'} eq ':switch:'
            && $load->{'reply'}{'handler'} eq
            'lm-vision.handler.vision_load_reply',
        'no model loaded : coding.vision-model :switch: asked'
    );
    reset_all();
    $code{'lm-vision.pending.check'}->();
    ok( !sent_of('cube.coding.vision-model'),
        'one load at a time while it runs'
    );
    $code{'lm-vision.handler.lease_state_reply'}
        ->( { 'data' => "holder   : coding\n" } );
    reset_all();
    $code{'lm-vision.handler.vision_load_reply'}
        ->( { 'mode' => 'true', 'data' => '2HZQLFQ:LOYSD4A' } );
    ok( @TIMERS == 1 && $TIMERS[0]{'after'} < 1 && $INTERVAL[0]{'reset'},
        'load done : poll at once, interval back to start'
    );
    reset_all();
    $code{'lm-vision.handler.update_coding_status'}->(
        {         'data' => "---\ngpu:\n  status: ready\n  pid: 4242\n  "
                . "port: 8000\n  mmproj_path: "
                . "/m/mmproj.gguf\n"
        }
    );
    ok( @ANALYZE == 1
            && $ANALYZE[0]{'reply_id'} eq 'r3'
            && $ANALYZE[0]{'queued_at'} == $NOW - 1,
        'ready with mmproj : queued request sent, keeps its age'
    );
    ok( $data{'lm-vision'}{'wait_state'} eq 'ready', 'wait state ready' );
    ok( @INTERVAL && $INTERVAL[-1]{'reset'} && @TIMERS == 1,
        'server change : poll interval back to start'
    );
    reset_all();
    $code{'lm-vision.handler.update_coding_status'}->(
        {         'data' => "---\ngpu:\n  status: ready\n  pid: 4242\n  "
                . "port: 8000\n  mmproj_path: "
                . "/m/mmproj.gguf\n"
        }
    );
    ok( @INTERVAL && !$INTERVAL[-1]{'reset'},
        'no change : the interval keeps growing'
    );
}

##[ coding has no vision model : fail fast ]##################################

{
    $data{'lm-vision'}{'cached_coding_status'}
        = { 'gpu' => { 'status' => 'unknown', 'pid' => 0 } };
    $data{'lm-vision'}{'lease_holder'} = '';
    queue( 'r4', 1 );
    reset_all();
    $code{'lm-vision.pending.check'}->();
    ok( sent_of('cube.coding.vision-model') == 1, 'load asked again' );
    reset_all();
    $code{'lm-vision.handler.vision_load_reply'}
        ->( { 'mode' => 'false', 'data' => 'no-vision-model' } );
    ok( @REPLY == 1 && $REPLY[0][1]{'data'} eq 'unknown : no vision model',
        'no vision model : unknown : no vision model at once'
    );
    ok( !@{ $data{'lm-vision'}{'pending_requests'} }
            && !$data{'lm-vision'}{'no_vision_model'},
        'queue empty, a later request asks again'
    );
    queue( 'r5', 1 );
    reset_all();
    $code{'lm-vision.handler.vision_load_reply'}
        ->( { 'mode' => 'false', 'data' => 'timeout' } );
    ok( !@REPLY && @TIMERS == 1,
        'switch timeout : request waits, next poll retries' );
    reset_all();
    $code{'lm-vision.pending.check'}->();
    ok( sent_of('cube.coding.vision-model') == 1,
        'retried after the failed load'
    );
}

##[ select_backend : http forced and not ready queues quietly ]###############

{
    reset_all();
    $data{'lm-vision'}{'backend'} = 'http';
    $data{'lm-vision'}{'cached_coding_status'}
        = { 'gpu' => { 'status' => 'unknown', 'pid' => 0 } };
    my ($b) = $code{'lm-vision.select_backend'}->();
    ok( $b eq 'loading' && !level1(),
        'http forced, not ready : loading, line at level 3' );
}

##[ review cases : lease order, idle-only, deadline, replay replies ]#########

{
    $data{'lm-vision'}{'backend'}              = 'http';
    $data{'lm-vision'}{'pending_requests'}     = [];
    $data{'lm-vision'}{'lease_holder'}         = '';
    $data{'lm-vision'}{'vision_load_inflight'} = 0;

    ## coding answers before models : no load from a stale 'free' ##
    reset_all();
    $code{'lm-vision.handler.poll_coding_status'}->();
    ok( !$data{'lm-vision'}{'lease_fresh'},
        'a poll marks the lease answer stale'
    );
    queue( 'q1', 1 );
    $code{'lm-vision.handler.update_coding_status'}
        ->( { 'data' => "---\ngpu:\n  status: unknown\n  pid: 0\n" } );
    ok( !sent_of('cube.coding.vision-model'),
        'coding reply first : no load before the lease answer' );
    $code{'lm-vision.handler.lease_state_reply'}
        ->( { 'data' => "holder   : invoke-web\n" } );
    ok( !sent_of('cube.coding.vision-model'),
        'lease answer : invoke-web holds it, still no load' );
    $code{'lm-vision.handler.lease_state_reply'}
        ->( { 'data' => "holder   : acquire [ idle-only ]\n" } );
    ok( sent_of('cube.coding.vision-model') == 1,
        'an idle-only holder yields : the load is asked'
    );
    $data{'lm-vision'}{'vision_load_inflight'} = 0;

    ## models unreachable \ no holder line : the gpu counts as free ##
    $REACH = 0;
    $code{'lm-vision.handler.poll_coding_status'}->();
    ok( $data{'lm-vision'}{'lease_fresh'}
            && $data{'lm-vision'}{'lease_holder'} eq '',
        'models unreachable : lease free and fresh'
    );
    $REACH = 1;
    $code{'lm-vision.handler.lease_state_reply'}
        ->( { 'data' => 'error : access denied' } );
    ok( $data{'lm-vision'}{'lease_fresh'}
            && $data{'lm-vision'}{'lease_holder'} eq '',
        'an answer without a holder line : lease free'
    );

    ## a stale ready while another zenka holds the lease ##
    $data{'lm-vision'}{'lease_holder'} = 'invoke-web';
    $data{'lm-vision'}{'lease_idle'}   = FALSE;
    $data{'lm-vision'}{'cached_coding_status'}
        = { 'gpu' => { 'status' => 'ready', 'mmproj_path' => '/m/p.gguf' } };
    my ($b) = $code{'lm-vision.select_backend'}->();
    ok( $b eq 'loading',
        'stale ready, lease elsewhere : loading, no http call' );

    ## the deadline answers on time ##
    $data{'lm-vision'}{'pending_requests'} = [];
    queue( 'q2', 100 );
    reset_all();
    $code{'lm-vision.pending.check'}->();
    my ($dl)
        = grep { $ARG->{'handler'} eq 'lm-vision.handler.deadline' } @TIMERS;
    ok( $dl && abs( $dl->{'after'} - 134.13 ) < 0.01,
        'deadline timer armed at the caller timeout [ 234 - 100 s ]' );
    $NOW += 135;
    reset_all();
    $code{'lm-vision.handler.deadline'}->();
    ok( @REPLY == 1
            && $REPLY[0][0] eq 'q2'
            && $REPLY[0][1]{'data'} =~ m{\Aunknown : gpu busy},
        'deadline : unknown : gpu busy, before the tts expiry'
    );

    ## a status error keeps the poll alive ##
    reset_all();
    $code{ 'lm-vision.handler.u' . 'pdate_coding_status' }
        ->( { 'data' => 'error: no' } );
    ok( @TIMERS == 1, 'coding error reply : next poll armed' );
    reset_all();
    $code{ 'lm-vision.handler.u' . 'pdate_coding_status' }
        ->( { 'data' => '- [ x' } );
    ok( @TIMERS == 1, 'unreadable status : next poll armed' );

    ## a replayed request whose backend answers at once ##
    $data{'lm-vision'}{'pending_requests'} = [];
    queue( 'q3', 1 );
    $code{'lm-vision.cmd.analyze_image'} = sub {
        push @ANALYZE, $ARG[0];
        { 'mode' => 'false', 'data' => 'HTTP error: 503' };
    };
    reset_all();
    $code{'lm-vision.handler.update_coding_status'}->(
        {         'data' => "---\ngpu:\n  status: ready\n  "
                . "pid: 7\n  mmproj_path: /m/p.gguf\n"
        }
    );
    ok( @REPLY == 1
            && $REPLY[0][0] eq 'q3'
            && $REPLY[0][1]{'mode'} eq 'false'
            && $REPLY[0][1]{'data'} eq 'HTTP error: 503',
        'replay : an immediate reply reaches the caller'
    );
}

say "\n$pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,.,,..,,.,,,.,.,...,..,,,,.,...,,,,,.,.,.,.,..,,...,..,,..,,.,.,,..,...,,,.,
#2BYRZZQOA524WSDCNWLVDHUKVHCKMA74NS67J5W6YLDK4K4ZGLKINDMKC2DTLH5BGZ5XJARAIJ7RW
#\\\|N4V7TIXFG2FSYXSUOPLA2DY4DGX6OZ4YDODKJTTEGG5DNJF67DO \ / AMOS7 \ YOURUM ::
#\[7]RNKSY76AU2MXQLPJTUAA2NVWXTXSCCBHFDTVZZHYTMQJM75LXYCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
