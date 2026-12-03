#!/usr/bin/perl
use v5.32;
use strict;
use warnings;
use English;

use File::Spec;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;
use Test::More;

BEGIN {
    my $up_dir    = File::Spec->updir;
    my $root_path = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir( $RealBin, $up_dir, $up_dir )
        )
    );
    my $local_lib_path
        = File::Spec->catdir( $root_path, qw| data lib-path pm | );
    die "not found : $local_lib_path" if !-d $local_lib_path;
    unshift( @INC, $local_lib_path );
    $main::root_path = $root_path;
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

use constant TRUE    => 5;
use constant FALSE   => 0;
use constant UNKNOWN => 2;

our %data;
our %code;
our $call = {};

sub compile_module {
    my ( $module_name, $prefix ) = @ARG;
    $prefix //= '';
    my $src_path
        = File::Spec->catfile( $main::root_path, 'src', $module_name );
    open( my $fh, '<', $src_path ) or die "cannot read $src_path : $!";
    my $src = join( '', <$fh> );
    close($fh);
    my $translated = p7_syntax__translate($src);
    my $cref       = eval "sub {\n$prefix\n# line 1 "
        . "\"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR"
        if not defined $cref;
    $code{$module_name} = $cref;
    return $cref;
}

my @sent;
my @logged;
my @timers;
my @enqueued;
my @moved_jobs;
my @removed_jobs;
my @interval_calls;
my $rescans = 0;
my $saves   = 0;

$code{'base.gen_id'}   = sub { return '73000000001' };
$code{'base.cfg_bool'} = sub { return FALSE };
$code{'base.logs'}     = sub { push @logged, [@ARG]; return TRUE };
$code{'base.log'}      = sub { push @logged, [@ARG]; return TRUE };
$code{'base.ntime.b32'}              = sub { return 'NOW' };
$code{'base32.encode'}               = sub { return 'UkVTVUxU' };
$code{'task.claim_lease'}            = sub { return 60 };
$code{'task.persist.save'}           = sub { $saves++; return TRUE };
$code{'task.persist.archive'}        = sub { return TRUE };
$code{'base.callback.cmd_reply'}     = sub { return TRUE };
$code{'valued.tree.record_outcome'}  = sub { return TRUE };
$code{'models.task.rescan'}          = sub { $rescans++; return TRUE };
$code{'models.task.remote'}          = sub { return TRUE };
$code{'models.task.fallback-direct'} = sub { return TRUE };
$code{'jobqueue.move_job'}           = sub {
    push @moved_jobs, [@ARG];
    return TRUE;
};
$code{'jobqueue.remove_job'} = sub {
    push @removed_jobs, [@ARG];
    return TRUE;
};
$code{'models.task.enqueue'} = sub {
    push @enqueued, shift;
    return 'JOB100';
};
$code{'models.task.pin-accepted'} = sub {
    return $data{'models'}{'task'}{'local_models'}{'usable'}
        ? TRUE
        : UNKNOWN;
};
$code{'models.task.set-local-models'} = sub {
    my $text = shift // '';
    $data{'models'}{'task'}{'local_models'} = {
        'at'       => time,
        'ids'      => ['TEST:ABCDEFG'],
        'usable'   => $text eq 'usable' ? TRUE : FALSE,
        'backends' => { 'TEST:ABCDEFG' => ['cpu'] },
    };
    return $data{'models'}{'task'}{'local_models'}{'ids'};
};
$code{'models.task.parse-show'} = sub {
    return {
        'status'     => 'pending',
        'model'      => 'local',
        'prompt'     => ":no_tools:\nassess this",
        'target_cmd' => 'coding.ask-reply',
        'model_pin'  => 'TEST:ABCDEFG',
    };
};
$code{'base.interval.next'} = sub {
    my $args = shift // {};
    push @interval_calls, $args->{'type'};
    my $next = ( $args->{'state'}{'calls'} // 0 ) + 1;
    $args->{'state'}{'calls'} = $next;
    $args->{'state'}{'last'}  = $next + 1;
    return $next + 1;
};
$code{'protocol-7.route-send'} = sub {
    my $send = shift // {};
    push @sent, $send;
    return 1;
};
$code{'event.add_timer'} = sub {
    my $params = shift // {};
    my $timer  = bless { %{$params}, 'active' => 1 }, 'TestTimer';
    push @timers, $timer;
    return $timer;
};

sub TestTimer::cancel    { $_[0]->{'active'} = 0; return }
sub TestTimer::is_active { return $_[0]->{'active'} }
sub TestTimer::data      { return $_[0]->{'data'} }
sub TestEvent::w         { return $_[0]->{'w'} }

sub fire_timer {
    my $timer = shift;
    return $code{'models.handler.task-poll-step'}
        ->( bless { 'w' => $timer }, 'TestEvent' );
}

compile_module('base.instance.id');
compile_module('models.task.claim-transition');
compile_module($_)
    for qw| models.task.zenka-of models.task.cmd models.task.claim-record
    models.task.dispatch-id models.task.peek-claim models.task.claim-ok
    models.task.release-claim models.task.drop-claim
    models.handler.task-poll-step models.handler.task-touch
    models.handler.task-touch-reply models.task.execute
    models.handler.task-result base.reply.mode_text |;
compile_module( $_, 'our $call;' )
    for qw| task.cmd.claim task.cmd.touch task.cmd.release |;
compile_module($_) for qw| task.claim_expire task.fail_task |;

sub reset_routes {
    @sent         = ();
    @logged       = ();
    @timers       = ();
    @enqueued     = ();
    @moved_jobs   = ();
    @removed_jobs = ();
    $rescans      = 0;
    return;
}

sub command_count {
    my $command = shift // '';
    return scalar grep { ( $ARG->{'command'} // '' ) eq $command } @sent;
}

sub true_reply {
    my ( $text, $params ) = @ARG;
    return {
        'cmd'       => 'TRUE',
        'call_args' => { 'args' => $text },
        'data'      => '',
        'params'    => $params,
    };
}

## task owner : opaque attempts persist and duplicates are idempotent ##
$data{'task'}{'queue'}{'TASK001'} = {
    'status'       => 'pending',
    'max_attempts' => 5,
};
$saves = 0;
$call  = { 'args' => 'TASK001 models 73000000001:1' };
my $owner_reply = $code{'task.cmd.claim'}->();
my $owner_task  = $data{'task'}{'queue'}{'TASK001'};
ok( $owner_reply->{'mode'} eq 'true'
        && $owner_task->{'claim_attempt'} eq '73000000001:1'
        && $owner_task->{'keep_alive'}
        && $saves == 1,
    'task claim stores its opaque attempt in the persisted queue record'
);
my $claimed_at = $owner_task->{'updated_at'};
$owner_reply = $code{'task.cmd.claim'}->();
ok( $owner_reply->{'mode'} eq 'true'
        && $owner_task->{'updated_at'} eq $claimed_at
        && $saves == 1,
    'same-attempt duplicate claim is idempotent'
);
$call        = { 'args' => 'TASK001 models 73000000001:2' };
$owner_reply = $code{'task.cmd.claim'}->();
ok( $owner_reply->{'mode'} eq 'false'
        && $owner_task->{'claim_attempt'} eq '73000000001:1',
    'a different attempt cannot take an active claim'
);
$call        = { 'args' => 'TASK001 models 73000000001:2' };
$owner_reply = $code{'task.cmd.touch'}->();
ok( $owner_reply->{'mode'} eq 'false',
    'touch from a different attempt is refused'
);
$call        = { 'args' => 'TASK001 models 73000000001:1' };
$owner_reply = $code{'task.cmd.touch'}->();
ok( $owner_reply->{'mode'} eq 'true',
    'touch from the stored attempt succeeds'
);
$call        = { 'args' => 'TASK001 models 73000000001:2 stale release' };
$owner_reply = $code{'task.cmd.release'}->();
ok( $owner_reply->{'mode'} eq 'false' && $owner_task->{'status'} eq 'claimed',
    'stale release cannot reset the active claim'
);
$call        = { 'args' => 'TASK001 models 73000000001:1 owner retry' };
$owner_reply = $code{'task.cmd.release'}->();
ok( $owner_reply->{'mode'} eq 'true'
        && $owner_task->{'status'} eq 'pending'
        && !defined $owner_task->{'claim_attempt'}
        && !$owner_task->{'keep_alive'},
    'matching release resets the task and clears attempt persistence'
);

## models : duplicate notice + poll and an idle-less status stay bounded ##
$data{'models'} = {
    'cfg' => {
        'task_agent'      => 'models',
        'task_max_claims' => 1,
        'task_claim_ttl'  => 1800,
    },
    'task' => { 'coding_instance' => '100' },
};
$data{'base'}{'instance'}{'id'} = '73000000001';
reset_routes();
my $task_id = 'TASK100';
my $zenka   = 'external.pri.task';
my $key     = "$zenka $task_id";

$code{'models.task.dispatch-id'}->( $task_id, $zenka );
$code{'models.task.dispatch-id'}->( $task_id, $zenka );
is( command_count("$zenka.show"),
    1, 'duplicate notice and poll produce only one show request' );
my $claim = $data{'models'}{'task'}{'claimed'}{$key};
is( $claim->{'generation'}, 1, 'first models attempt has generation one' );
my $attempt = $claim->{'attempt'};
my $show    = $sent[0];
$code{'models.handler.task-poll-step'}
    ->( true_reply( 'pending details', $show->{'reply'}{'params'} ) );
is( command_count('coding.inference-status'),
    1, 'unknown model knowledge sends one status request' );
my $status
    = ( grep { $ARG->{'command'} eq 'coding.inference-status' } @sent )[0];
my $before = scalar @sent;
$code{'models.handler.task-poll-step'}
    ->( true_reply( 'no idle', $status->{'reply'}{'params'} ) );
is( scalar @sent, $before,
    'status without idle data causes no immediate second request' );
is( $data{'models'}{'task'}{'claimed'}{$key}{'state'},
    'retry_wait', 'unknown-after-reply enters the explicit retry wait' );
$code{'models.task.dispatch-id'}->( $task_id, $zenka );
is( command_count('coding.inference-status'),
    1, 'duplicate dispatch cannot bypass the status retry wait' );
my $retry_timer = $data{'models'}{'task'}{'peek'}{$key}{'timer'};
ok( $retry_timer && $retry_timer->is_active,
    'the delayed status retry has a one-shot timer'
);
fire_timer($retry_timer);
is( command_count('coding.inference-status'),
    2, 'the timer resends status after its interval delay' );
$status
    = ( grep { $ARG->{'command'} eq 'coding.inference-status' } @sent )[-1];
$code{'models.handler.task-poll-step'}
    ->( true_reply( 'usable', $status->{'reply'}{'params'} ) );
is( command_count("$zenka.claim"),
    1, 'usable status proceeds to one claim request' );
my $claim_send
    = ( grep { $ARG->{'command'} eq "$zenka.claim" } @sent )[0];
like(
    $claim_send->{'call_args'}{'args'},
    qr/^\Q$task_id models $attempt\E$/,
    'claim carries the opaque attempt on the wire'
);
ok( $data{'models'}{'task'}{'claimed'}{$key}{'reserved'},
    'capacity is reserved before the claim reply'
);
$code{'models.task.dispatch-id'}->( $task_id, $zenka );
is( command_count("$zenka.claim"),
    1, 'duplicate notice cannot resend claim_wait' );

my $stale_params
    = { %{ $claim_send->{'reply'}{'params'} }, 'generation' => 0 };
$code{'models.handler.task-poll-step'}
    ->( true_reply( "claimed $task_id lease 60", $stale_params ) );
is( $data{'models'}{'task'}{'claimed'}{$key}{'state'},
    'claim_wait', 'a stale acceptance cannot mutate the live generation' );

$retry_timer = $data{'models'}{'task'}{'peek'}{$key}{'timer'};
fire_timer($retry_timer);
is( command_count("$zenka.claim"),
    2, 'lost acceptance resolves by a same-generation claim retry' );
my $claim_retry = ( grep { $ARG->{'command'} eq "$zenka.claim" } @sent )[-1];
is( $claim_retry->{'call_args'}{'args'},
    $claim_send->{'call_args'}{'args'},
    'claim retry preserves the opaque attempt'
);
$code{'models.handler.task-poll-step'}->(
    true_reply(
        "claimed $task_id lease 60",
        $claim_send->{'reply'}{'params'}
    )
);
$claim = $data{'models'}{'task'}{'claimed'}{$key};
is( $claim->{'state'}, 'queued',
    'matching remote acceptance queues the claim' );
is( scalar @enqueued, 1, 'accepted remote claim enqueues once' );
my $starts = command_count("$zenka.start");
$code{'models.handler.task-poll-step'}->(
    true_reply(
        "claimed $task_id lease 60",
        $claim_retry->{'reply'}{'params'}
    )
);
is( command_count("$zenka.start"),
    $starts, 'duplicate acceptance does not repeat start or enqueue' );

my $job = {
    'job_id' => 'JOB100',
    'params' => {
        'task_id'    => $task_id,
        'model'      => 'local',
        'prompt'     => 'prompt',
        'target_cmd' => 'coding.ask-reply',
        'claim_key'  => $key,
        'generation' => 1,
        'attempt'    => $attempt,
    },
};
$code{'models.task.execute'}->($job);
is( $data{'models'}{'task'}{'claimed'}{$key}{'state'},
    'running', 'queue execution enters running for the same attempt' );
$claim = $data{'models'}{'task'}{'claimed'}{$key};
$claim->{'at'} = time - 4000;
is( $code{'models.task.claim-ok'}->('TEST:ABCDEFG'),
    FALSE, 'capacity gate still reports the live reservation as full' );
ok( exists $data{'models'}{'task'}{'claimed'}{$key},
    'capacity inspection performs no inline old-TTL expiry'
);
$claim->{'touched'} = time - 30;
$code{'models.handler.task-touch'}->();
my $touch = ( grep { $ARG->{'command'} eq "$zenka.touch" } @sent )[0];
ok( defined $touch,
    'owner lease renewal continues beyond the old local ttl' );
like(
    $touch->{'call_args'}{'args'},
    qr/^\Q$task_id models $attempt\E$/,
    'touch carries the same opaque attempt'
);
my $deadline = $claim->{'deadline'};
$code{'models.handler.task-touch-reply'}->(
    {   %{ true_reply( 'lease 60', $touch->{'reply'}{'params'} ) },
        'params' => { %{ $touch->{'reply'}{'params'} }, 'generation' => 0 },
    }
);
is( $claim->{'deadline'}, $deadline,
    'stale touch reply cannot move the acknowledged deadline' );
$code{'models.handler.task-touch-reply'}
    ->( true_reply( 'lease 60', $touch->{'reply'}{'params'} ) );
ok( $claim->{'renewed'} && $claim->{'deadline'} >= $deadline,
    'matching touch renews without shortening the owner lease'
);
is( $code{'models.task.release-claim'}->( $task_id, '', $key ),
    FALSE, 'generation-aware release requires its opaque attempt' );
ok( exists $data{'models'}{'task'}{'claimed'}{$key},
    'missing-attempt release leaves capacity reserved'
);

$before = command_count("$zenka.complete");
$code{'models.handler.task-result'}->(
    true_reply(
        'stale result',
        {   'task_id'    => $task_id,
            'model'      => 'local',
            'job_id'     => 'JOBSTALE',
            'claim_key'  => $key,
            'generation' => 1,
            'attempt'    => '73000000001:999',
        }
    )
);
is( command_count("$zenka.complete"),
    $before, 'stale result cannot complete the owner task' );
ok( exists $data{'models'}{'task'}{'claimed'}{$key},
    'stale result cannot release the live claim'
);
$code{'models.handler.task-result'}->(
    true_reply(
        'done',
        {   'task_id'    => $task_id,
            'model'      => 'local',
            'job_id'     => 'JOB100',
            'claim_key'  => $key,
            'generation' => 1,
            'attempt'    => $attempt,
        }
    )
);
is( command_count("$zenka.complete"),
    $before + 1,
    'matching result completes the owner task once'
);
ok( !exists $data{'models'}{'task'}{'claimed'}{$key},
    'matching result releases its reservation'
);
my $done_rescans = $rescans;
$code{'models.handler.task-result'}->(
    true_reply(
        'done again',
        {   'task_id'    => $task_id,
            'model'      => 'local',
            'job_id'     => 'JOB100',
            'claim_key'  => $key,
            'generation' => 1,
            'attempt'    => $attempt,
        }
    )
);
is( command_count("$zenka.complete"),
    $before + 1,
    'duplicate result cannot complete twice'
);
is( $rescans, $done_rescans, 'duplicate result cannot free capacity twice' );

$code{'models.task.dispatch-id'}->( $task_id, $zenka );
is( $data{'models'}{'task'}{'claimed'}{$key}{'generation'},
    2, 'fresh attempt after a terminal record rotates generation' );
$claim = $data{'models'}{'task'}{'claimed'}{$key};
$claim->{'at'} = time - 4000;
$code{'models.handler.task-touch'}->();
my $release = ( grep { $ARG->{'command'} eq "$zenka.release" } @sent )[-1];
ok( defined $release, 'pre-acceptance ttl expires on the touch tick' );
like( $release->{'call_args'}{'args'},
    qr/73000000001:2/, 'ttl release carries its exact attempt' );
ok( !exists $data{'models'}{'task'}{'claimed'}{$key}
        && exists $data{'models'}{'task'}{'dropped'}{$key},
    'tick expiry frees capacity and fences late results'
);

$code{'models.task.dispatch-id'}->( $task_id, $zenka );
$claim = $data{'models'}{'task'}{'claimed'}{$key};
ok( $code{'models.task.release-claim'}
        ->( $task_id, $claim->{'attempt'}, $key )
        && !exists $data{'models'}{'task'}{'claimed'}{$key},
    'matching release also frees a pre-acceptance reservation state'
);

done_testing();

#,,..,..,,,..,,,,,.,,,,,.,,.,,,,.,.,,,,..,,,.,..,,...,...,...,.,,,.,.,..,,...,
#CG24D5YHWRULDOQWNOWM4OCFM75EMBTMCZ7PLXZOGUWEQYMKQUEGSR4ZT57I4IVVLMTLDJF7LWUWM
#\\\|R2I7UVI5EWHKESCQB675QFYZY3TGBJ6D4LEHM4KHFZAL4LF7P4D \ / AMOS7 \ YOURUM ::
#\[7]3DLUBJCMNVPIYYUKVIOZAJCFSFGV5V26F5VXHBQATCHJ7ZDLB2AQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
