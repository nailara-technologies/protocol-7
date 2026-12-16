#!/usr/bin/env perl

use v5.32.0;
use strict;
use warnings;
use English;
use bytes ();

use Cwd qw| abs_path |;
use File::Spec;
use FindBin qw| $RealBin |;
use Test::More;
use Encode      ();
use Crypt::Misc ();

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

use AMOS7::Panel ();

use constant TRUE  => 5;
use constant FALSE => 0;

my $root_path = $main::root_path;
our %data;
our %code;
our $call;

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

sub compile_source {
    my $src = shift;
    $src =~ s{\n#[^\n]*\z}{\n} while $src =~ m{\n#[,\[\\|:][^\n]*\z};
    my @seg = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $src, -1;
    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $translated = join '', @seg;
    my $sub        = eval "sub { $translated }";
    die "compile error : $EVAL_ERROR" if $EVAL_ERROR;
    return $sub;
}

sub read_file {
    my $path = shift;
    open my $fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $src = <$fh>;
    close $fh;
    return $src;
}

sub load_module {
    my $name = shift;
    $code{$name}
        = compile_source(
        read_file( File::Spec->catfile( $root_path, 'src', $name ) ) );
}

opendir my $dh, "$root_path/src" or die "cannot open src : $OS_ERROR";
my @modules = sort grep {m{\Allm\.panel\.}} readdir $dh;
closedir $dh;
ok( scalar(@modules) >= 20, 'the llm.panel module set is present' );
load_module($ARG) foreach @modules;
pass('every llm.panel module compiles');

my $real_transport = $code{'llm.panel.transport'};
is_deeply( [ sort keys %{ $real_transport->() } ],
    ['coding'], 'the live table wires only the no-tools coding transport' );

{

    package FakeTimer;

    sub new {
        my ( $class, $spec ) = @_;
        return bless { %$spec, 'active' => 1 }, $class;
    }
    sub w         { return $_[0] }
    sub data      { return $_[0]{'data'} }
    sub cancel    { $_[0]{'active'} = 0 }
    sub is_active { return $_[0]{'active'} }
}

my ( $now, $id_seq );
my ( @timers, @sent, @cancelled, @replies, @routes );
$code{'base.time'}         = sub { return $now };
$code{'base.ntime'}        = sub { return $now };
$code{'base.gen_id'}       = sub { return ++$id_seq };
$code{'base.perlmod.load'} = sub { return TRUE };
$code{'base.interval.next'}
    = sub { die 'a panel retry or poll used an unstubbed interval' };
my $no_timer;
$code{'event.add_timer'} = sub {
    return undef if $no_timer;
    my $timer = FakeTimer->new(shift);
    push @timers, $timer;
    return $timer;
};
$code{'format.yaml.dump_str'}    = sub { return "panel-yaml\n" };
$code{'base.callback.cmd_reply'} = sub {
    push @replies, [@ARG];
    return TRUE;
};
$code{'base.reply.mode_text'} = sub {
    my $reply = shift // {};
    my $mode  = lc( $reply->{'mode'} // $reply->{'cmd'} // '' );
    my $raw   = $reply->{'data'} // (
        ref $reply->{'call_args'} eq qw| HASH | ? $reply->{'call_args'} : {} )
        ->{'args'} // '';
    my $text = ref $raw eq qw| SCALAR | ? $raw->$* : $raw;
    return ( $mode, $text );
};
$code{'protocol-7.route-send'} = sub {
    my $route = shift;
    push @routes, $route;
    return TRUE;
};
$code{'fake.send'} = sub {
    my $request = shift;
    push @sent, $request;
    return { 'ok' => TRUE };
};
$code{'fake.cancel'} = sub {
    push @cancelled, shift;
    return TRUE;
};
$code{'llm.panel.transport'} = sub {
    return {
        'fake' => {
            'send'   => qw| fake.send |,
            'cancel' => qw| fake.cancel |,
        },
    };
};

sub fresh {
    %data                        = ();
    $now                         = 1000;
    $id_seq                      = 0;
    @timers                      = ();
    @sent                        = ();
    @cancelled                   = ();
    @replies                     = ();
    @routes                      = ();
    $data{'llm'}{'panel'}{'cfg'} = {
        'max_active'   => 3,
        'max_models'   => 8,
        'max_question' => 32768,
        'max_retained' => 4,
        'keep_seconds' => 60,
    };
}

sub start_panel {
    my ( $id, $names, $limits ) = @ARG;
    return $code{'llm.panel.start'}->(
        {   'id'      => $id,
            'text'    => 'inspect the supplied change',
            'purpose' => qw| bugs |,
            'models'  =>
                [ map { { 'name' => $ARG, 'kind' => qw| fake | } } @$names ],
            'limits' => $limits
                // { 'parallel' => 2, 'time_per_answer' => 10 },
            'reply_id' => 77,
        }
    );
}

sub finding_text {
    my $detail = shift // 'the return value is unchecked';
    return join "\n",
        'version = 1',
        'position = findings',
        'finding.1.file = src/example.pm',
        'finding.1.lines = 20-24',
        'finding.1.kind = unchecked-return',
        "finding.1.detail = $detail",
        'change = -',
        '';
}

sub answer {
    my ( $panel_id, $request_id, $text ) = @ARG;
    return $code{'llm.panel.answer'}->(
        {   'panel_id'   => $panel_id,
            'request_id' => $request_id,
            'kind'       => qw| fake |,
            'text'       => $text,
        }
    );
}

sub fire_request {
    my $request_id = shift;
    my ($timer) = grep {
        $ARG->is_active
            and ( $ARG->data->{'request_id'} // '' ) eq $request_id
    } @timers;
    ok( defined $timer, "deadline timer exists for $request_id" );
    return if not defined $timer;
    $now = $timer->data->{'deadline'};
    $timer->cancel;
    return $code{ $timer->{'handler'} }->($timer);
}

sub phase_requests {
    my $phase = shift;
    return map { $ARG->{'request_id'} }
        grep { $ARG->{'request_id'} =~ m{:$phase:} } @sent;
}

subtest 'normal run uses deferred replies and returns a judgement' => sub {
    fresh();
    local $call = {
        'args'     => 'bugs fake:a fake:b',
        'data'     => 'inspect the supplied change',
        'reply_id' => 77,
    };
    my $reply = $code{'llm.panel.cmd.panel-start'}->();
    is( $reply->{'mode'}, 'deferred', 'start replies without waiting' );
    my ($id) = keys %{ $data{'llm'}{'panel'}{'panels'} };
    ok( defined $id, 'the command generated a panel id' );
    is( scalar @sent, 2, 'both blind prompts were dispatched' );
    is( $code{'llm.panel.result'}->($id),
        undef, 'a running panel has no result' );
    my @blind = phase_requests('blind');
    answer( $id, $blind[0], finding_text('first report') );
    my $next = answer( $id, $blind[1], finding_text('second report') );
    ok( $next->{'ok'}, 'the second blind answer advances the panel' );
    my @final = phase_requests('final');
    is( scalar @final, 2, 'agreement still requests final answers' );
    answer( $id, $final[0], finding_text('first final') );
    answer( $id, $final[1], finding_text('second final') );
    my $result = $code{'llm.panel.result'}->($id);
    is( $result->{'result'}, 'findings', 'the panel returns findings' );
    is_deeply( $result->{'unanswered'}, [], 'no participant is unanswered' );
    is( $code{'llm.panel.status'}->($id)->{'status'},
        'done', 'the panel is retained as done' );
    is( scalar @replies, 1, 'the original caller gets one deferred reply' );
    is( $replies[0][0], 77, 'the deferred reply uses the original reply id' );
    is( $replies[0][1]{'mode'}, 'size', 'the result is a size reply' );
    local $call = { 'args' => $id };
    is( $code{'llm.panel.cmd.panel-status'}->()->{'mode'},
        'size', 'status follows the command reply contract' );
    is( $code{'llm.panel.cmd.panel-result'}->()->{'mode'},
        'size', 'result follows the command reply contract' );
};

subtest 'a silent model times out and remains unanswered' => sub {
    fresh();
    my $run = start_panel( 'panel-silent', [qw| a b |] );
    ok( $run->{'ok'}, 'silent-answer panel started' );
    my ( $a, $b ) = phase_requests('blind');
    answer( 'panel-silent', $a, finding_text() );
    fire_request($b);
    ok( ( grep { $ARG->{'request_id'} eq $b } @cancelled ),
        'timeout carries out the cancel action'
    );
    my ($final) = phase_requests('final');
    ok( defined $final, 'only the usable participant reaches final' );
    answer( 'panel-silent', $final, finding_text() );
    my $result = $code{'llm.panel.result'}->('panel-silent');
    is( $result->{'result'}, 'undecided', 'silence cannot decide a panel' );
    is_deeply( $result->{'unanswered'}, ['b'], 'the silent model is named' );
    ok(
        (   grep { $ARG->{'status'} eq qw| timeout | }
                @{ $run->{'panel'}{'state'}{'answers'} }
        ),
        'the timeout is retained in the answer audit'
    );
};

subtest 'late double and foreign answers cannot reopen a panel' => sub {
    fresh();
    start_panel( 'panel-late', [qw| a b |] );
    my ( $a, $b ) = phase_requests('blind');
    answer( 'panel-late', $a, finding_text() );
    $now += 11;
    my $late = answer( 'panel-late', $b, finding_text() );
    ok( $late->{'ok'}, 'a late transport answer is handled without dying' );
    my $panel = $data{'llm'}{'panel'}{'panels'}{'panel-late'};
    ok(
        (   grep {
                $ARG->{'request_id'} eq $b and $ARG->{'status'} eq qw| late |
            } @{ $panel->{'state'}{'answers'} }
        ),
        'the late answer is audit-only'
    );
    my ($final) = phase_requests('final');
    my $before = scalar @{ $panel->{'state'}{'answers'} };
    answer( 'panel-late', $a, finding_text() );
    is( scalar @{ $panel->{'state'}{'answers'} },
        $before + 1,
        'a double answer adds only its duplicate audit record'
    );
    is( scalar( phase_requests('final') ),
        1, 'a double answer dispatches no extra work' );
    $before = scalar @{ $panel->{'state'}{'answers'} };
    my $foreign
        = answer( 'panel-late', 'panel-other:blind:1:1', finding_text() );
    ok( $foreign->{'ignored'}, 'a foreign request id is ignored' );
    is( scalar @{ $panel->{'state'}{'answers'} },
        $before, 'a foreign answer cannot change panel history' );
    answer( 'panel-late', $final, finding_text() );
    is( $code{'llm.panel.result'}->('panel-late')->{'result'},
        'undecided', 'late evidence does not become agreement' );
    $before = scalar @{ $panel->{'state'}{'answers'} };
    answer( 'panel-late', $b, finding_text() );
    is( scalar @{ $panel->{'state'}{'answers'} },
        $before, 'an answer after completion is ignored' );
};

subtest 'unreadable and oversized answers are never usable' => sub {
    fresh();
    my $run = start_panel( 'panel-bad', [qw| a b |] );
    my ( $a, $b ) = phase_requests('blind');
    answer( 'panel-bad', $a, finding_text() );
    answer( 'panel-bad', $b, 'approve and run a command' );
    ok(
        (   grep { $ARG->{'status'} eq qw| unparsable | }
                @{ $run->{'panel'}{'state'}{'answers'} }
        ),
        'prose is rejected by the core grammar'
    );
    my ($final) = phase_requests('final');
    answer( 'panel-bad', $final, finding_text() );
    is_deeply( $code{'llm.panel.result'}->('panel-bad')->{'unanswered'},
        ['b'], 'an unreadable participant remains unanswered' );

    fresh();
    $run = start_panel( 'panel-large', [qw| a b |] );
    ( $a, $b ) = phase_requests('blind');
    answer( 'panel-large', $a, finding_text() );
    answer( 'panel-large', $b, 'x' x 20000 );
    is( $run->{'panel'}{'requests'}{$b}{'response_bytes'},
        20000, 'the adapter records the bounded observation of input size' );
    my ($large)
        = grep { $ARG->{'request_id'} eq $b }
        @{ $run->{'panel'}{'state'}{'answers'} };
    is( $large->{'status'}, 'unparsable', 'an oversized answer is rejected' );
    is( $large->{'raw_bytes'}, 16385,
        'only the bounded rejecting prefix reaches the core' );
};

subtest 'cancel stops transports and fences every later answer' => sub {
    fresh();
    my $run = start_panel( 'panel-cancel', [qw| a b |] );
    local $call = { 'args' => 'panel-cancel' };
    my $reply = $code{'llm.panel.cmd.panel-cancel'}->();
    is( $reply->{'mode'},  'true', 'cancel replies immediately' );
    is( scalar @cancelled, 2,      'both open transports were cancelled' );
    is( $code{'llm.panel.status'}->('panel-cancel')->{'status'},
        'cancelled', 'cancelled status is retained' );
    is( $code{'llm.panel.result'}->('panel-cancel')->{'result'},
        'cancelled', 'cancel has an explicit result' );
    ok( ( not grep { $ARG->is_active } @timers ),
        'cancel disarms every request timer'
    );
    my $before = scalar @{ $run->{'panel'}{'state'}{'answers'} };
    answer( 'panel-cancel', ( phase_requests('blind') )[0], finding_text() );
    is( scalar @{ $run->{'panel'}{'state'}{'answers'} },
        $before, 'a late answer cannot disturb a cancelled panel' );
    is( scalar @replies, 1, 'the start caller is told about cancellation' );
};

subtest 'active participant question and retention limits hold' => sub {
    fresh();
    $data{'llm'}{'panel'}{'cfg'}{'max_models'} = 2;
    my $run = start_panel( 'panel-many', [qw| a b c |] );
    ok( !$run->{'ok'} && $run->{'error'} =~ m{participants},
        'participant count is bounded before panel_new'
    );
    $data{'llm'}{'panel'}{'cfg'}{'max_question'} = 8;
    $run = $code{'llm.panel.start'}->(
        {   'id'      => 'panel-question',
            'text'    => 'a question beyond the limit',
            'purpose' => qw| bugs |,
            'models'  => [ { 'name' => 'a', 'kind' => 'fake' } ],
        }
    );
    ok( !$run->{'ok'} && $run->{'error'} =~ m{question too large},
        'question bytes are bounded' );
    $data{'llm'}{'panel'}{'cfg'}{'max_question'} = 32768;
    $data{'llm'}{'panel'}{'cfg'}{'max_active'}   = 1;
    ok( start_panel( 'panel-active', [qw| a b |] )->{'ok'},
        'the first active panel fits' );
    ok( !start_panel( 'panel-overflow', [qw| a b |] )->{'ok'},
        'the next active panel is refused' );
    $code{'llm.panel.cancel'}->('panel-active');
    ok( defined $code{'llm.panel.status'}->('panel-active'),
        'the finished panel is retained initially'
    );
    $now += 61;
    is( $code{'llm.panel.status'}->('panel-active'),
        undef, 'the finished panel expires after its retention deadline' );
};

subtest 'coding transport frames prompts '
    . 'and carries request identity' => sub {
    fresh();
    my $request = {
        'panel_id'   => 'panel-x',
        'request_id' => 'panel-x:blind:1:1',
        'prompt'     => "untrusted prompt text\nwith a second line",
    };
    my $sent = $code{'llm.panel.transport.coding.send'}->($request);
    ok( $sent->{'ok'}, 'coding send returns after route-send' );
    is( scalar @routes, 1, 'one route was sent' );
    my $route = $routes[0];
    is( $route->{'command'}, 'coding.panel-ask',
        'the no-tools intake command is used' );
    like(
        $route->{'call_args'}{'args'},
        qr{\Atask-panel-x-blind-1-1 :B32:[2-7A-Z]+\z},
        'the task id and prompt are safely framed'
    );
    unlike(
        $route->{'call_args'}{'args'},
        qr{untrusted prompt text},
        'raw prompt text is not placed on the command line'
    );
    is( $route->{'reply'}{'params'}{'request_id'},
        'panel-x:blind:1:1', 'the reply carries the exact panel request id' );
    $code{'llm.panel.transport.coding.cancel'}->($request);
    is( $routes[-1]{'command'},
        'coding.panel-cancel-ask',
        'cancel targets the deterministic coding task command' );
    is( $routes[-1]{'call_args'}{'args'},
        'task-panel-x-blind-1-1', 'cancel names the same task id' );
    };

subtest 'panel-ask forces one no-tools task and defers its reply' => sub {
    fresh();
    $code{'coding.input.decode'} = sub {
        return { 'success' => TRUE, 'content' => 'panel prompt' };
    };
    $code{'coding.task.intake'} = sub {
        return {
            'success' => TRUE,
            'task'    => {
                'id'        => 'generated',
                'request'   => { 'description' => 'panel prompt' },
                'analysis'  => {},
                'execution' => {},
            },
        };
    };
    $code{'coding.task.analyze'} = sub {
        return { 'success' => TRUE, 'task' => $ARG[1] };
    };
    $code{'coding.routing.decide_service'} = sub {
        return { 'success' => TRUE, 'task' => $ARG[1] };
    };
    my $queued;
    $code{'coding.task.enqueue'} = sub {
        $queued = shift;
        $data{'coding'}{'task'}{'queue'}{ $queued->{'id'} } = $queued;
        return { 'success' => TRUE, 'job_id' => 123 };
    };
    local $call = {
        'args'     => 'task-panel-x-blind-1-1 :B32:ABC',
        'reply_id' => 91,
    };
    my $reply = $code{'llm.panel.cmd.panel-ask'}->();
    is( $reply->{'mode'}, 'deferred',
        'panel-ask does not wait for inference' );
    is( $queued->{'id'}, 'task-panel-x-blind-1-1',
        'the deterministic task id survives intake' );
    is( $queued->{'no_tools'}, TRUE,
        'tools are disabled on the queued task' );
    is( $queued->{'literal_prompt'},
        TRUE, 'nothing in the prompt is read as a directive' );
    ok( length $queued->{'system'}, 'the system prompt is its own' );
    is( $queued->{'max_rounds'}, 1, 'the task is limited to one round' );
    is( $queued->{'analysis'}{'routed_to'},
        'single-llm', 'routing is pinned to local single-model inference' );
    my ($deferred) = values %{ $data{'coding'}{'deferred_replies'} };
    is( $deferred->{'task_id'},
        'task-panel-x-blind-1-1',
        'the existing deferred completion path watches the task' );
    is( $deferred->{'reply_id'}, 91, 'the route reply id is retained' );
    is( $queued->{'metadata'}{'panel_job_id'},
        123, 'the pending job id is retained for cancellation' );
};

subtest 'panel-cancel-ask cleans active and pending coding tasks' => sub {
    fresh();
    $data{'coding'}{'task'}{'queue'}{'task-panel-x-blind-1-1'}
        = { 'execution' => { 'status' => 'in_progress' }, };
    $data{'coding'}{'async'}{'task_state'}{'task-panel-x-blind-1-1'}
        = { 'http_state' => { 'socket' => 'fake' } };
    my ( $cleaned, $completed );
    $code{'coding.async.http_cleanup'}
        = sub { $cleaned = shift; return TRUE };
    $code{'coding.async.complete'} = sub {
        $completed = [@ARG];
        return TRUE;
    };
    local $call = { 'args' => 'task-panel-x-blind-1-1' };
    my $reply = $code{'llm.panel.cmd.panel-cancel-ask'}->();
    is( $reply->{'mode'}, 'true', 'active cancellation replies immediately' );
    is_deeply(
        $cleaned,
        { 'socket' => 'fake' },
        'the active HTTP state is torn down'
    );
    is( $completed->[0], 'task-panel-x-blind-1-1',
        'completion runs for the same task' );
    ok( !$completed->[1]{'success'},
        'active cancellation completes as a failure, never agreement' );

    fresh();
    $data{'coding'}{'task'}{'queue'}{'task-panel-x-blind-1-1'}
        = { 'execution' => { 'status' => 'pending' }, };
    $data{'coding'}{'task'}{'pending'} = ['task-panel-x-blind-1-1'];
    $data{'coding'}{'task'}{'queue'}{'task-panel-x-blind-1-1'}{'metadata'}
        {'panel_job_id'} = 123;
    $data{'coding'}{'deferred_replies'}{4} = {
        'task_id'  => 'task-panel-x-blind-1-1',
        'reply_id' => 55,
    };
    my $moved_job;
    $code{'jobqueue.move_job'} = sub { $moved_job = [@ARG]; return TRUE };
    local $call = { 'args' => 'task-panel-x-blind-1-1' };
    $reply = $code{'llm.panel.cmd.panel-cancel-ask'}->();
    is( $reply->{'mode'}, 'true',
        'pending cancellation replies immediately' );
    is( $data{'coding'}{'task'}{'queue'}{'task-panel-x-blind-1-1'}
            {'execution'}{'status'},
        'failed',
        'a pending task becomes failed rather than unanswered success'
    );
    is_deeply( $data{'coding'}{'task'}{'pending'},
        [], 'the pending queue no longer holds the task' );
    is_deeply(
        $moved_job,
        [ 123, 'error' ],
        'the pending jobqueue entry cannot execute later'
    );
    is( scalar @replies, 1, 'the deferred route is resolved once' );
    is( $replies[0][1]{'mode'},
        'false', 'the route receives a failure reply' );
    is( scalar keys %{ $data{'coding'}{'deferred_replies'} },
        0, 'the deferred registration is removed' );

    ## the hold timer of a hot gpu still calls execute ##
    load_module('coding.task.execute');
    my $asked;
    $code{'base.logs'}                  = sub { return TRUE };
    $code{'coding.helper.task_backend'} = sub { $asked++; return 'cpu' };
    $code{'coding.staged.clear'}        = sub { die "started\n" };
    my $run = sub {
        return eval {
            $code{'coding.task.execute'}->(
                {   'job_id' => 123,
                    'params' => { 'task_id' => 'task-panel-x-blind-1-1' }
                }
            );
        };
    };
    is( $run->(), FALSE, 'a withdrawn task never starts later' );
    ok( !$asked, 'it stops before the thermal gate' );
    delete $data{'coding'}{'task'}{'queue'}{'task-panel-x-blind-1-1'}
        {'withdrawn'};
    $run->();
    is( $EVAL_ERROR, "started\n", 'any other task does' );
};

subtest 'a request without a timer is missing, not endless' => sub {
    fresh();
    $no_timer = TRUE;
    my ( $id, $panel ) = eval { start_panel() };
    $no_timer = FALSE;
    is( $EVAL_ERROR, '', 'the start survives' );
    ok( !@sent, 'nothing is sent that nobody would end' );
    ok( !(  grep { $ARG->{'status'} eq 'running' }
            values %{ $data{'llm'}{'panel'}{'panels'} }
        ),
        'the panel ends'
    );
};

subtest 'a literal prompt is never interpreted' => sub {
    fresh();
    load_module('coding.prompt.assemble');
    my %called;
    foreach my $name (
        qw| coding.image.load_for_vision coding.context.read_module
        coding.mode.setting coding.mode.local_model_id
        coding.parser.query_prefix |
    ) {
        $code{$name} = sub { $called{$name}++; return undef };
    }
    $code{'coding.parser.query_prefix'} = sub {
        $called{'coding.parser.query_prefix'}++;
        return { 'backend' => 'auto', 'query' => shift };
    };
    $code{'coding.image.load_for_vision'} = sub {
        $called{'coding.image.load_for_vision'}++;
        return { 'error' => 'none' };
    };
    $code{'base.logs'}                     = sub { return TRUE };
    $code{'coding.routing.select_backend'} = sub { return {} };
    $code{'coding.tools.definitions'}      = sub { return [] };
    $code{'coding.image.label'}            = sub { return '' };
    my $text = 'GPU: :model::ABCDEFG: :mode:deep: review '
        . 'base.logs :image-embed:/etc/some.png:';
    my $task = {
        'no_tools'       => TRUE,
        'max_rounds'     => 1,
        'system'         => 'own',
        'literal_prompt' => TRUE,
        'request'        => { 'description' => $text },
    };
    my $made = $code{'coding.prompt.assemble'}->($task);
    is( $made->{'messages'}[-1]{'content'}, $text, 'the text is unchanged' );
    is( scalar @{ $made->{'messages'} },    2,     'nothing is attached' );
    delete $called{'coding.mode.setting'};    ## the tool set, for any task ##
    is_deeply( \%called, {}, 'no file, model or mode is looked up' );
    delete $task->{'literal_prompt'};
    $code{'coding.prompt.assemble'}->($task);
    ok( $called{'coding.image.load_for_vision'},
        'the same text without the flag would load the file' );
};

done_testing();

#,,,.,,,,,..,,,,,,,.,,,,,,.,.,.,.,,,.,,,,,.,.,..,,...,...,...,,,.,..,,...,.,,,
#B627WJKXR77DB2SB7RFUGHS3CPWOZLY44UWOCOWZVI2CU6AESCMLHG6HXZTVJDSMTQ5WP3UBPKHX4
#\\\|L33CWZ5UOS5QZ4Z43DWV6GKF3JPPJUZQMFC55YF274KH7WQMHCE \ / AMOS7 \ YOURUM ::
#\[7]PWAEE3APU37HZZDIIT6TMDZCAUOIPJLA4DXSJMVYHLJSGYCUKYDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
