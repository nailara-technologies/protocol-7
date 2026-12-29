#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;

## the production runtime [ bin/Protocol-7 : use utf8 + Encode ] loads the ##
## bytes pragma transitively. mirror that here, as the precedent tests do. ##
use bytes;

## on-demand start \ manually stopped list \ single instance :              ##
## - brief 113 : an on-demand start [ a work call ] of a zenka stopped by a ##
## plain terminate starts it and clears the mark, an implicit start         ##
## [ heartbeat restart ] stays refused, a hold refuses every start but a    ##
## deliberate one and is not ended by refused ones                          ##
## - a dependency on hold refuses the on-demand start                       ##
## - 'v7-zenki.start' of an on-demand zenka without max_concurrency that is ##
## online, starting or queued answers 'already running' ; a stopping        ##
## instance, another subname, a handover, max_concurrency > 1 pass          ##
## - start_once :wait-down: \ notify_online :start: answer a refusal and    ##
## leave no waiter behind                                                   ##
## - cube's base.handler.ondemand_startup passes a 'blocked :' reason on to ##
## the queued callers, a failure stays 'client not present' REAL modules,   ##
## stubs only for what they call                                            ##

use File::Spec;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;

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

our %code;
our %data;

my $fail_count = 0;
my $test_count = 0;

sub ok ($;$) {
    my ( $cond, $label ) = @ARG;
    $test_count++;
    if ($cond) { say "  ok   : $label"; return 1 }
    $fail_count++;
    say "  FAIL : $label";
    return 0;
}

my $runtime_pragmas
    = q{no bytes; use File::stat; use open qw| :encoding(UTF-8) |;};

sub compile_module {
    my ( $module_name, $prefix ) = @ARG;
    my $src_path
        = File::Spec->catfile( $main::root_path, 'src', $module_name );
    open( my $fh, '<', $src_path ) or die "cannot read $src_path : $!";
    my $src = join( '', <$fh> );
    close($fh);
    my $translated = p7_syntax__translate($src);
    my $cref       = eval "$runtime_pragmas sub {\n$prefix\n# "
        . "line 1 \"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR" if not defined $cref;
    $code{$module_name} = $cref;
    return $cref;
}

## --- stubs ------------------------------------------------------------- ##
my @logged;
my @jobs;     ## [ name ] per queued start job ##
my %insts;    ## instance id -> instance ##
my $deps = '';
$code{'base.logs'}     = sub { push @logged, [@ARG]; return };
$code{'base.log'}      = sub { push @logged, [@ARG]; return };
$code{'base.s_warn'}   = sub {return};
$code{'base.time'}     = sub { return time };
$code{'base.ntime'}    = sub { return 7 };
$code{'base.cfg_bool'} = sub {
    return ( $_[0] // '' ) =~ m{^(?:1|5|yes|true|on)$}i ? TRUE : FALSE;
};
$code{'v7-zenki.instance_ids'}  = sub { return sort keys %insts };
$code{'zenka.instance.get_ids'} = sub { return [] };
$code{'zenka.is_enabled'}       = sub { return TRUE };
$code{'zenka.profile_refusal'}  = sub { return undef };
$code{'zenka.get_dependencies'} = sub { return $deps };
$code{'zenka.get_id'}           = sub { return 1 };
$code{'zenka.get_object_id'}    = sub { return 1 };
$code{'dependency.ok_resolve'}  = sub { return TRUE };
## real-shaped job queue : jobqueue.add_job files a 'zenka.start' job ##
$code{'jobqueue.add_job'} = sub {
    my $p  = shift;
    my $id = 100 + scalar @jobs;
    push @jobs, $p->{'callback_params'};
    $data{'jobqueue'}{'joblist'}{'by_id'}{$id} = {
        'name'            => $p->{'job_callback'},
        'callback_params' => $p->{'callback_params'}
    };
    push $data{'jobqueue'}{'joblist'}{ $p->{'target_queue'} }{'by_timestamp'}
        ->@*, $id;
    return $id;
};

sub queue_job {    ## a start job already waiting ##
    $code{'jobqueue.add_job'}->(
        {   'job_callback'    => 'zenka.start',
            'callback_params' => shift,
            'target_queue'    => shift // 'queued'
        }
    );
    @jobs = ();
    return;
}

## the compiled-in .cmd. header of bin/Protocol-7 : $call is $ARG[0], @ARG ##
## is NOT shifted                                                          ##
my $cmd_header = q{my $call = {}; if ( ref( $ARG[0] ) eq 'HASH' ) }
    . q{{ $call = $ARG[0] } else { $call->{'args'} = $ARG[0] }};
compile_module( 'v7-zenki.zenka.cmd.start', $cmd_header );
$code{'zenka.cmd.start'} = $code{'v7-zenki.zenka.cmd.start'};
compile_module( 'v7-zenki.zenka.cmd.start_once', $cmd_header );
$code{'zenka.cmd.start_once'} = $code{'v7-zenki.zenka.cmd.start_once'};
compile_module( 'v7-zenki.zenka.cmd.notify_online', $cmd_header );
$code{'zenka.cmd.notify_online'} = $code{'v7-zenki.zenka.cmd.notify_online'};
compile_module( 'v7-zenki.zenka.cmd.clear-manual', $cmd_header );
$code{'zenka.cmd.clear-manual'} = $code{'v7-zenki.zenka.cmd.clear-manual'};
compile_module( 'base.handler.ondemand_startup', '' );
compile_module( 'v7-zenki.start_count',          '' );
compile_module( 'v7-zenki.instance_count',       '' );

$data{'regex'}{'base'}{'iid'}     = qr|^\d+$|;
$data{'regex'}{'base'}{'subname'} = qr|[\w.:-]|;

sub reset_state {
    @logged = ();
    @jobs   = ();
    %insts  = ();
    $deps   = '';
    my $cfg = $data{'v7-zenki'}{'start_setup'}{'zenki'}{'config'} = {};
    $cfg->{'settings'} = { 'start' => { 'on-demand' => 1 } };
    $cfg->{'multi'}
        = { 'start' => { 'on-demand' => 1 }, 'max_concurrency' => 3 };
    $cfg->{'single'} = { 'max_concurrency' => 1 };
    $cfg->{'plain'}  = {};    ## not on-demand, no max : unchanged ##
    $cfg->{'od-one'}
        = { 'start' => { 'on-demand' => 1 }, 'max_concurrency' => 1 };
    $cfg->{'dep-z'} = {};
    $cfg->{'late'}  = { 'start' => { 'on-demand' => 'yes' } };
    $cfg->{'subs'}  = {
        'start'                   => { 'on-demand' => 1 },
        'max_subname_concurrency' => 2
    };
    $data{'v7-zenki'}{'zenka'}{'setup'} = {
        1 => { 'name' => 'settings' },
        2 => { 'name' => 'multi' },
        3 => { 'name' => 'single' },
        4 => { 'name' => 'plain' },
        5 => { 'name' => 'dep-z' },
        6 => { 'name' => 'late' },
        7 => { 'name' => 'subs' },
        8 => { 'name' => 'od-one' },
    };
    $data{'v7-zenki'}{'zenka'}{'instance'}         = \%insts;
    $data{'v7-zenki'}{'zenka'}{'manually_stopped'} = {};
    $data{'v7-zenki'}{'zenka'}{'hold'}             = {};
    $data{'v7-zenki'}{'zenka'}{'notify_offline'}   = {};
    $data{'v7-zenki'}{'zenka'}{'notify_online'}    = {};
    $data{'v7-zenki'}{'ondemand_zenki'}            = [qw| settings multi |];
    $data{'jobqueue'}{'joblist'}                   = {
        'by_id'     => {},
        'queued'    => { 'by_timestamp' => [] },
        'depending' => { 'by_timestamp' => [] }
    };
    $code{'zenka.profile_refusal'} = sub { return undef };
    return;
}

## cube's on-demand call : start_once over the network [ session_id set ] ##
sub ondemand {
    return $code{'zenka.cmd.start_once'}
        ->( { 'args' => $_[0], 'session_id' => 11, 'reply_id' => 3 } );
}
## 'v7-zenki.start <name>' typed by a user : a session, no once ##
sub by_hand {
    return $code{'zenka.cmd.start'}
        ->( { 'args' => $_[0], 'session_id' => 12 } );
}
my $stopped = sub { $data{'v7-zenki'}{'zenka'}{'manually_stopped'} };

say ':: manually stopped \ on-demand';

reset_state();
$stopped->()->{'settings'} = 7;
my $reply = ondemand('settings');
ok( $reply->{'mode'} eq 'true' && @jobs == 1,
    'work call after a plain terminate : on-demand start starts' );
ok( !exists $stopped->()->{'settings'}, '  :.. and clears the mark' );

reset_state();
$stopped->()->{'settings'} = 7;
$reply = $code{'zenka.cmd.start'}
    ->( { 'args' => 'settings', 'mode' => 'implicit' } );
ok( $reply->{'mode'} eq 'false'
        && $reply->{'data'}
        =~ m{^blocked : zenka 'settings' was stopped by hand},
    'heartbeat restart [ implicit ] after a plain terminate : refused'
);
ok( $reply->{'data'} =~ m{'v7-zenki.start settings'},
    '  :.. the reply names v7-zenki.start'
);
ok( exists $stopped->()->{'settings'}, '  :.. the mark stays' );
ok( !@jobs,                            '  :.. no start job queued' );
ok( $reply->{'data'} !~ m{ ; }, '  :.. no semicolon separator in the reply' );

reset_state();
$stopped->()->{'settings'}                     = 7;
$data{'v7-zenki'}{'zenka'}{'hold'}{'settings'} = { 'at' => 1, 'until' => 0 };
$reply                                         = $code{'zenka.cmd.start'}
    ->( { 'args' => 'settings', 'mode' => 'implicit' } );
ok( $reply->{'mode'} eq 'false' && $reply->{'data'} =~ m{on hold},
    'implicit restart during a hold : refused as on hold'
);
ok( exists $data{'v7-zenki'}{'zenka'}{'hold'}{'settings'},
    '  :.. the hold stays' );
$reply = ondemand('settings');
ok( $reply->{'mode'} eq 'false' && $reply->{'data'} =~ m{on hold} && !@jobs,
    '  :.. a work call after it : still refused' );
$reply = $code{'zenka.cmd.notify_online'}->(
    { 'args' => ':start: settings', 'reply_id' => 6, 'session_id' => 11 } );
ok( $reply->{'mode'} eq 'false' && $reply->{'data'} =~ m{on hold},
    '  :.. a routed notify_online :start: : refused'
);
$reply = by_hand('settings');
ok( $reply->{'mode'} eq 'true'
        && !exists $data{'v7-zenki'}{'zenka'}{'hold'}{'settings'}
        && !exists $stopped->()->{'settings'},
    '  :.. v7-zenki.start ends the hold and the mark'
);

$reply = $code{'zenka.cmd.start_once'}->( { 'args' => 'settings' } );
ok( $reply->{'mode'} eq 'true' && @jobs == 1,
    'internal start_once [ no session ] : manual, starts' );

reset_state();
$stopped->()->{'settings'} = 7;
$reply = by_hand('settings');
ok( $reply->{'mode'} eq 'true' && !exists $stopped->()->{'settings'},
    'v7-zenki.start : starts and clears the mark' );
@jobs = ();    ## that instance ended again : an empty queue ##
$data{'jobqueue'}{'joblist'}{$ARG}{'by_timestamp'} = []
    for qw| queued depending |;
$reply = ondemand('settings');
ok( $reply->{'mode'} eq 'true' && @jobs == 1,
    '  :.. the next on-demand start works'
);

reset_state();
$stopped->()->{'settings'} = 7;
$data{'v7-zenki'}{'zenka'}{'hold'}{'settings'}
    = { 'at' => 1, 'until' => time - 5 };
$reply = ondemand('settings');
ok( $reply->{'mode'} eq 'true' && !exists $stopped->()->{'settings'},
    'an expired timed hold : on-demand start works, mark gone'
);

reset_state();
$stopped->()->{'settings'}                     = 7;
$data{'v7-zenki'}{'zenka'}{'hold'}{'settings'} = { 'at' => 1, 'until' => 0 };
$reply                                         = ondemand('settings');
ok( $reply->{'mode'} eq 'false' && $reply->{'data'} =~ m{on hold},
    'a hold until released : on-demand still refused as on hold'
);

reset_state();
$stopped->()->{'dep-z'} = 7;
$deps                   = 'dep-z';
$reply                  = ondemand('settings');
ok( $reply->{'mode'} eq 'true' && !exists $stopped->()->{'dep-z'},
    'a dependency stopped by plain terminate : work call starts, mark gone'
);

reset_state();
$stopped->()->{'dep-z'}                     = 7;
$data{'v7-zenki'}{'zenka'}{'hold'}{'dep-z'} = { 'at' => 1, 'until' => 0 };
$deps                                       = 'dep-z';
$reply                                      = ondemand('settings');
ok( $reply->{'mode'} eq 'false'
        && $reply->{'data'} =~ m{^blocked : dependency 'dep-z' .*on hold},
    'a dependency on hold : on-demand start refused'
);
ok( exists $stopped->()->{'dep-z'}
        && exists $data{'v7-zenki'}{'zenka'}{'hold'}{'dep-z'}
        && !@jobs,
    '  :.. the dependency keeps hold and mark, nothing queued'
);

say ':: holds end only by expiry or v7-zenki.start [ brief 115 ]';

my $hold_on = sub {
    my ( $name, $until ) = @ARG;
    $stopped->()->{$name} = 7;
    $data{'v7-zenki'}{'zenka'}{'hold'}{$name}
        = { 'at' => 1, 'until' => $until // 0 };
};
my $is_held = sub { exists $data{'v7-zenki'}{'zenka'}{'hold'}{ $_[0] } };

reset_state();
$hold_on->('settings');
$reply = ondemand('settings');
ok( $reply->{'data'}
        =~ m{^blocked : zenka 'settings' is on hold \[ until released \\ 'v7-zenki\.start settings' ends it \]$},
    'hold refusal names the end : until released \ v7-zenki.start'
);
$reply = $code{'zenka.cmd.start_once'}->( { 'args' => 'settings' } );
ok( $reply->{'mode'} eq 'false'
        && $reply->{'data'} =~ m{on hold}
        && $is_held->('settings')
        && exists $stopped->()->{'settings'}
        && !@jobs,
    'internal start_once without session : refused, hold and mark stay'
);
$reply = $code{'zenka.cmd.start_once'}
    ->( { 'args' => 'settings', 'recursion' => 1 } );
ok( $reply->{'mode'} eq 'false' && $is_held->('settings') && !@jobs,
    'dependency start [ recursion ] : refused, hold stays'
);
$reply = $code{'zenka.cmd.start'}->( { 'args' => 'settings' } );
ok( $reply->{'mode'} eq 'false' && $is_held->('settings') && !@jobs,
    'internal zenka.cmd.start without '
        . 'session [ parent start_via_v7 ] : refused'
);
$reply = $code{'zenka.cmd.start'}
    ->( { 'args' => 'settings', 'mode' => 'implicit', 'session_id' => 12 } );
ok( $reply->{'mode'} eq 'false' && $is_held->('settings'),
    'a start with a mode [ restart ] : refused even from a session'
);

## clear-manual : plain marks go, held zenki keep hold and mark ##
$stopped->()->{'plain'} = 7;
$reply = $code{'zenka.cmd.clear-manual'}->( { 'args' => '' } );
ok( $reply->{'mode'} eq 'true'
        && !exists $stopped->()->{'plain'}
        && exists $stopped->()->{'settings'}
        && $is_held->('settings'),
    'clear-manual [ all ] : the plain mark '
        . 'cleared, the hold and its mark stay'
);
ok( $reply->{'data'} =~ m{on hold, kept : settings}
        && $reply->{'data'} !~ m{ ; },
    '  :.. its reply names the kept hold'
);
$reply = $code{'zenka.cmd.clear-manual'}->( { 'args' => 'settings' } );
ok( $is_held->('settings')
        && exists $stopped->()->{'settings'}
        && $reply->{'data'}
        =~ m{cleared \[ 0 zenki \] : on hold, kept : settings},
    'clear-manual settings : hold stays, said in the reply'
);
$reply = ondemand('settings');
ok( $reply->{'mode'} eq 'false' && !@jobs,
    '  :.. a work call after clear-manual : still refused' );

$reply = by_hand('settings');
ok( $reply->{'mode'} eq 'true'
        && @jobs == 1
        && !$is_held->('settings')
        && !exists $stopped->()->{'settings'},
    'v7-zenki.start [ session, no once ] : starts, hold and mark gone'
);

reset_state();
$hold_on->( 'settings', time - 1 );
$reply = $code{'zenka.cmd.clear-manual'}->( { 'args' => 'settings' } );
ok( !$is_held->('settings')
        && !exists $stopped->()->{'settings'}
        && $reply->{'data'} !~ m{kept},
    'clear-manual on an expired hold : cleared like a plain mark'
);
reset_state();
$hold_on->( 'settings', time - 1 );
$reply = $code{'zenka.cmd.start_once'}->( { 'args' => 'settings' } );
ok( $reply->{'mode'} eq 'true' && !$is_held->('settings'),
    'an expired hold : an internal start_once starts'
);
reset_state();
$hold_on->( 'settings', time + 100 );
$reply = ondemand('settings');
ok( $reply->{'data'} =~ m{on hold \[ for \d+ s \\ },
    'a timed hold : refusal says for how long'
);

## a held dependency refuses every start of its parent, also by hand ##
reset_state();
$deps = 'dep-z';
$hold_on->('dep-z');
$reply = by_hand('settings');
ok( $reply->{'mode'} eq 'false'
        && $reply->{'data'}
        =~ m{^blocked : dependency 'dep-z' of zenka 'settings' is on hold}
        && $is_held->('dep-z')
        && exists $stopped->()->{'dep-z'}
        && !@jobs,
    'v7-zenki.start of a parent whose dependency is held : refused, hold kept'
);
$reply = $code{'zenka.cmd.start_once'}->( { 'args' => 'settings' } );
ok( $reply->{'mode'} eq 'false' && $is_held->('dep-z') && !@jobs,
    'internal start_once of that parent : refused too'
);

## a deeper held dependency : its blocked reply is the parent's answer ##
reset_state();
$code{'zenka.get_dependencies'} = sub {
    return $_[0] eq 'settings' ? 'plain' : $_[0] eq 'plain' ? 'dep-z' : '';
};
$code{'zenka.is_enabled'} = sub { return $_[0] eq 'plain' ? FALSE : TRUE };
$hold_on->('dep-z');
$reply = by_hand('settings');
ok( $reply->{'mode'} eq 'false'
        && $reply->{'data'}
        =~ m{dependency 'dep-z' of zenka 'plain' is on hold}
        && $is_held->('dep-z'),
    'a held dependency two levels down : refusal passed up'
);
$code{'zenka.get_dependencies'} = sub { return $deps };
$code{'zenka.is_enabled'}       = sub { return TRUE };

## caller downgrade : notify_online without :start: never starts ##
reset_state();
$reply = $code{'zenka.cmd.notify_online'}
    ->( { 'args' => 'settings', 'reply_id' => 8, 'session_id' => 11 } );
ok( !@jobs, 'notify_online without :start: [ a read ] : nothing started' );

say ':: single instance';

reset_state();
$insts{9} = { 'zenka_name' => 'settings', 'status' => 'online' };
$reply = by_hand('settings');
ok( $reply->{'mode'} eq 'false'
        && $reply->{'data'} =~ m{^zenka 'settings' already running},
    'v7-zenki.start while online : already running'
);
ok( !@jobs, '  :.. no second start job' );

reset_state();
queue_job('settings');
$reply = by_hand('settings');
ok( $reply->{'mode'} eq 'false' && $reply->{'data'} =~ m{already running},
    'v7-zenki.start while a start job is queued : already running'
);

reset_state();
$insts{9} = { 'zenka_name' => 'settings', 'status' => 'starting' };
$reply = by_hand('settings');
ok( $reply->{'mode'} eq 'false' && $reply->{'data'} =~ m{already running},
    'v7-zenki.start while starting : already running' );

reset_state();
$insts{9} = {
    'zenka_name' => 'settings',
    'status'     => 'online',
    'stopping'   => 1
};
$reply = by_hand('settings');
ok( $reply->{'mode'} eq 'true',
    'v7-zenki.start beside a stopping one : starts' );

reset_state();
$insts{9} = {
    'zenka_name' => 'settings',
    'subname'    => 'a',
    'status'     => 'online'
};
$reply = by_hand('settings[b]');
ok( $reply->{'mode'} eq 'true', 'another subname : starts' );
$reply = by_hand('settings[a]');
ok( $reply->{'mode'} eq 'false'
        && $reply->{'data'} =~ m{'settings\[a\]' already},
    'the same subname : already running'
);

reset_state();
$insts{9} = { 'zenka_name' => 'settings', 'status' => 'online' };
$reply = $code{'zenka.cmd.start'}
    ->( { 'args' => 'settings', 'mode' => 'concurrent-handover' } );
ok( $reply->{'mode'} eq 'true', 'concurrent handover : starts' );

reset_state();
$insts{9} = { 'zenka_name' => 'multi', 'status' => 'online' };
$reply = by_hand('multi');
ok( $reply->{'mode'} eq 'true',
    'max_concurrency 3 with one online : starts' );

reset_state();
$insts{9} = { 'zenka_name' => 'plain', 'status' => 'online' };
$reply = by_hand('plain');
ok( $reply->{'mode'} eq 'true',
    'not on-demand, no max_concurrency : unchanged, starts' );

reset_state();
$insts{9} = { 'zenka_name' => 'single', 'status' => 'online' };
$reply = by_hand('single');
ok( $reply->{'mode'} eq 'false'
        && $reply->{'data'} =~ m{already running}
        && $reply->{'data'} =~ m{concurrency},
    'max_concurrency 1 : already running [ keeps the concurrency word ]'
);

reset_state();
$insts{9} = { 'zenka_name' => 'settings', 'status' => 'online' };
$reply = ondemand('settings');
ok( $reply->{'mode'} eq 'true' && $reply->{'data'} =~ m{start-once},
    'on-demand start while online : start-once reply as before'
);

reset_state();
queue_job( 'settings :env:FOO=1:', 'depending' );
$reply = by_hand('settings');
ok( $reply->{'mode'} eq 'false' && $reply->{'data'} =~ m{already running},
    'a depending start job with an env tag : already running'
);

reset_state();
$insts{9} = {
    'zenka_name' => 'settings',
    'subname'    => 'audio',
    'status'     => 'online'
};
$reply = by_hand('settings');
ok( $reply->{'mode'} eq 'true',
    'a bare start beside a subname instance : starts' );

reset_state();
$insts{9} = { 'zenka_name' => 'settings', 'status' => 'error' };
queue_job('settings');
$reply = by_hand('settings');
ok( $reply->{'mode'} eq 'false' && $reply->{'data'} =~ m{already running},
    'an error instance does not cancel a queued job : already running'
);

reset_state();
$insts{9} = { 'zenka_name' => 'settings', 'status' => 'error' };
$reply = by_hand('settings');
ok( $reply->{'mode'} eq 'true', 'only an abandoned error instance : starts' );

reset_state();
$insts{9} = {
    'zenka_name'      => 'settings',
    'status'          => 'error',
    'restart_pending' => 1
};
$reply = by_hand('settings');
ok( $reply->{'mode'} eq 'false',
    'an error instance with a restart pending : counted' );

reset_state();
$insts{9} = { 'zenka_name' => 'late', 'status' => 'online' };
$reply = by_hand('late');
ok( $reply->{'mode'} eq 'false' && $reply->{'data'} =~ m{already running},
    'start.on-demand set, not in the runtime list : already running'
);
$stopped->()->{'late'} = 7;
%insts                 = ();
$reply                 = ondemand('late');
ok( $reply->{'mode'} eq 'true' && !exists $stopped->()->{'late'},
    '  :.. and its on-demand start is a work start'
);

reset_state();
$insts{9}
    = { 'zenka_name' => 'subs', 'subname' => 'a', 'status' => 'online' };
$reply = by_hand('subs[a]');
ok( $reply->{'mode'} eq 'true',
    'max_subname_concurrency 2 : its own rule, starts' );

say ':: shutdown window \ dependency hold';

reset_state();
$stopped->()->{'settings'} = 7;
$insts{9}
    = { 'zenka_name' => 'settings', 'status' => 'online', 'stopping' => 1 };
$reply = ondemand('settings');
ok( $reply->{'mode'} eq 'true'
        && $reply->{'data'} =~ m{job queued}
        && !exists $stopped->()->{'settings'},
    'work call while the stopped zenka shuts down '
        . ': a new start is queued, not start-once TRUE'
);

reset_state();
$stopped->()->{'dep-z'} = 7;
$data{'v7-zenki'}{'zenka'}{'hold'}{'dep-z'}
    = { 'at' => 1, 'until' => time - 5 };
$deps  = 'dep-z';
$reply = ondemand('settings');
ok( $reply->{'mode'} eq 'true'
        && !exists $stopped->()->{'dep-z'}
        && !exists $data{'v7-zenki'}{'zenka'}{'hold'}{'dep-z'},
    'a dependency whose timed hold ran out : mark gone, on-demand start works'
);

reset_state();
$insts{9}
    = { 'zenka_name' => 'od-one', 'status' => 'online', 'stopping' => 1 };
$reply = ondemand('od-one');
ok( $reply->{'mode'} eq 'true' && @jobs == 1,
    'work call while a max_concurrency 1 zenka shuts down : start queued' );

reset_state();
$data{'v7-zenki'}{'zenka'}{'hold'}{'plain'} = { 'at' => 1, 'until' => 0 };
$stopped->()->{'plain'}                     = 7;
$reply                                      = $code{'zenka.cmd.notify_online'}
    ->( { 'args' => ':start: plain', 'reply_id' => 6, 'session_id' => 11 } );
ok( $reply->{'mode'} eq 'false'
        && $reply->{'data'} =~ m{on hold}
        && exists $data{'v7-zenki'}{'zenka'}{'hold'}{'plain'},
    'routed :start: of a held zenka that '
        . 'is not on-demand : refused, hold kept'
);

reset_state();
$data{'v7-zenki'}{'zenka'}{'hold'}{'dep-z'} = { 'at' => 1, 'until' => 0 };
$stopped->()->{'dep-z'}                     = 7;
$deps                                       = 'dep-z';
$reply                                      = $code{'zenka.cmd.start_once'}
    ->( { 'args' => 'plain', 'session_id' => 11, 'reply_id' => 3 } );
ok( $reply->{'mode'} eq 'false'
        && $reply->{'data'} =~ m{dependency 'dep-z' .*on hold}
        && exists $data{'v7-zenki'}{'zenka'}{'hold'}{'dep-z'},
    'session start of a parent that is not '
        . 'on-demand, held dependency : refused'
);

say ':: waiters on a refused start';

reset_state();
$stopped->()->{'settings'}                     = 7;
$data{'v7-zenki'}{'zenka'}{'hold'}{'settings'} = { 'at' => 1, 'until' => 0 };
$reply = $code{'zenka.cmd.start_once'}->(
    {   'args'       => ':wait-down: settings',
        'session_id' => 11,
        'reply_id'   => 5
    }
);
ok( $reply->{'mode'} eq 'false' && $reply->{'data'} =~ m{on hold},
    'start_once :wait-down: refused : answers the refusal'
);
ok( !exists $data{'v7-zenki'}{'zenka'}{'notify_offline'}{'settings'},
    '  :.. no waiter left' );

reset_state();
$insts{9} = {
    'zenka_name' => 'settings',
    'status'     => 'online',
    'cube_sid'   => 4
};
$reply = $code{'zenka.cmd.notify_online'}
    ->( { 'args' => ':start: settings[x]', 'reply_id' => 6 } );
## settings[x] not online : start_once [ internal, manual ] starts it ##
ok( $reply->{'mode'} eq 'deferred',
    'notify_online :start: that starts : deferred' );

reset_state();
$insts{9} = {
    'zenka_name' => 'settings',
    'status'     => 'starting'
};
$reply = $code{'zenka.cmd.notify_online'}
    ->( { 'args' => ':start: settings', 'reply_id' => 6 } );
ok( $reply->{'mode'} eq 'deferred',
    'notify_online :start: while starting : start-once TRUE, waits' );

reset_state();
$code{'zenka.profile_refusal'} = sub { return 'refused here' };
$reply = $code{'zenka.cmd.notify_online'}
    ->( { 'args' => ':start: settings', 'reply_id' => 6 } );
ok( $reply->{'mode'} eq 'false' && $reply->{'data'} =~ m{refused here},
    'notify_online :start: refused : answers the refusal'
);
ok( !exists $data{'v7-zenki'}{'zenka'}{'notify_online'}{'settings'},
    '  :.. no waiter left' );
$code{'zenka.profile_refusal'} = sub { return undef };

reset_state();
$stopped->()->{'settings'} = 7;
$reply = $code{'zenka.cmd.notify_online'}->(
    {   'args'       => ':start: settings',
        'reply_id'   => 6,
        'session_id' => 11
    }
);
ok( $reply->{'mode'} eq 'deferred' && !exists $stopped->()->{'settings'},
    'routed notify_online :start: of a '
        . 'stopped zenka : a work start, mark cleared'
);

reset_state();
$stopped->()->{'settings'} = 7;
$reply = $code{'zenka.cmd.start_once'}->(
    {   'args'       => ':wait-up: settings',
        'reply_id'   => 6,
        'session_id' => 11
    }
);
ok( $reply->{'mode'} eq 'deferred',
    'routed start_once :wait-up: of a stopped zenka : starts, waits' );

reset_state();
$stopped->()->{'settings'} = 7;
$reply = $code{'zenka.cmd.notify_online'}
    ->( { 'args' => 'settings', 'reply_id' => 6, 'session_id' => 11 } );
ok( $reply->{'mode'} eq 'deferred'
        && !@jobs
        && exists $stopped->()->{'settings'},
    'read call [ notify_online without :start: ] after '
        . 'a plain terminate : waits, never starts, mark kept'
);

reset_state();
$stopped->()->{'settings'} = 7;
$reply = $code{'zenka.cmd.notify_online'}
    ->( { 'args' => ':start: settings', 'reply_id' => 6 } );
ok( $reply->{'mode'} eq 'deferred' && !exists $stopped->()->{'settings'},
    'internal notify_online :start: [ no session ] : manual, starts'
);

reset_state();
$insts{9} = {
    'zenka_name' => 'settings',
    'status'     => 'online',
    'cube_sid'   => 4,
    'stopping'   => 1
};
$reply = $code{'zenka.cmd.notify_online'}
    ->( { 'args' => 'settings', 'reply_id' => 6, 'session_id' => 11 } );
ok( $reply->{'mode'} eq 'deferred'
        && !@jobs
        && $data{'v7-zenki'}{'zenka'}{'notify_online'}{'settings'},
    'menu case : settings terminated and still stopping, the '
        . 'menu read waits [ no already online, nothing started ]'
);
$insts{9} = {
    'zenka_name' => 'settings',
    'status'     => 'online',
    'cube_sid'   => 5
};
$reply = $code{'zenka.cmd.notify_online'}
    ->( { 'args' => 'settings', 'reply_id' => 7, 'session_id' => 11 } );
ok( $reply->{'mode'} eq 'true' && $reply->{'data'} =~ m{already online},
    '  :.. settings back by a work call : the menu read sees it online'
);

say ':: cube ondemand_startup reply';

$code{'base.sprint_t'} = sub {
    my ( $key, @arg ) = @ARG;
    die "unexpected template $key" if $key ne 'IRW7V6A';
    return sprintf "%sFALSE client not present\n", @arg;
};

sub cube_case {
    my ($reason) = @ARG;
    $data{'session'} = { 21 => { 'buffer' => { 'output' => '' } } };
    $data{'zenki'}{'virtual'}{1} = {
        'starting' => 5,
        'queue'    => [ { 'source_id' => 21, 'src_cmd_id' => 44 } ]
    };
    $code{'base.handler.ondemand_startup'}->(
        {   'cmd'       => 'FALSE',
            'call_args' => { 'args' => $reason },
            'params'    => { 'v_id' => 1 }
        }
    );
    return $data{'session'}{21}{'buffer'}{'output'};
}
my $out = cube_case( "blocked : zenka 'settings' was stopped by hand "
        . "[ 'v7-zenki.start settings' starts it again ]" );
ok( $out eq "(44)FALSE zenka 'settings' was stopped by hand "
        . "[ 'v7-zenki.start settings' starts it again ]\n",
    'blocked reason reaches the queued caller'
);
ok( !@{ $data{'zenki'}{'virtual'}{1}{'queue'} }, '  :.. queue drained' );
$out = cube_case('startup failed');
ok( $out eq "(44)FALSE client not present\n",
    'a failure stays client not present'
);

say '';
say sprintf ':: %d tests, %d failed', $test_count, $fail_count;
exit( $fail_count ? 1 : 0 );

#,,,,,,,.,,..,.,,,,,.,...,..,,,..,.,,,,,.,.,,,..,,...,...,,..,...,,,,,,,,,.,.,
#3P2SNQ37TWANLLIZLPLGO3LOIJGO7Q6TLTRYE3MHQIKVZ5FVZVWCHNTXJCAUVPDCDPYF5SD5JSKGI
#\\\|V2QE422L45KHPCEQZM2BIPWRHDUN53ZUMOJBZ7KYRCPNGC6TYEH \ / AMOS7 \ YOURUM ::
#\[7]IE3DNOSWDW3OENQ7AAP45MU5YYT4GYXEETQLT6BGWNBW3OKIG4AA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
