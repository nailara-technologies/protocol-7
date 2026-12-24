#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;

## deferred restart vs pending KILL [ 2026-12-24 ]  compiles the real       ##
## v7-zenki.terminate_process + v7-zenki.pressure.defer_restart +           ##
## v7-zenki.handler.process_kill_list + v7-zenki.process_zenka_end and runs ##
## the sequence seen on the WSL host : error path TERM -> deferred restart  ##
## [ critical memory pressure ] -> the KILL timer of the TERM must be       ##
## cancelled, not fired mid-shutdown -- and a processed exit clears the     ##
## tracked pid, so the liveness sweep never recovers an exit that was       ##
## already handled [ the double 'shut down' record ]. signals go to real    ##
## forked sleeper children, timers are doubles recording cancel.  no zenka  ##
## started, restarted or reloaded.                                          ##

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

use constant TRUE  => 5;
use constant FALSE => 0;

our %code;
our %data;

my $fail_count = 0;

sub ok {
    my ( $cond, $label ) = @ARG;
    if ($cond) { say "  ok   : $label"; return }
    $fail_count++;
    say "  FAIL : $label";
    return;
}

sub compile_module {
    my $module_name = shift;
    my $src_path
        = File::Spec->catfile( $main::root_path, 'src', $module_name );
    open( my $fh, '<', $src_path ) or die "cannot read $src_path : $!";
    my $src = join( '', <$fh> );
    close($fh);
    my $translated = p7_syntax__translate($src);
    my $cref       = eval "sub {\n# line 1 \"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR"
        if not defined $cref;
    $code{$module_name} = $cref;
    return $cref;
}

##[ stubs ]###################################################################

my @logged;
$code{'base.logs'}   = sub { push @logged, [@ARG]; return };
$code{'base.log'}    = sub {return};
$code{'base.s_warn'} = sub { push @logged, [ 0, 'warn', @ARG ]; return };
$code{'base.caller'} = sub { return '[ test ]' };
$code{'base.ntime'}  = sub { return '3225760654008' };
$code{'base.time'}   = sub { return 3225760654.008 };
$code{'base.cnt_s'}
    = sub { my ( $n, $one, $many ) = @ARG; return $n == 1 ? $one : $many };
$code{'base.cfg_bool'} = sub { return shift() ? TRUE : FALSE };
$code{'v7-zenki.sub-process.get_children'}   = sub { return [] };
$code{'v7-zenki.sub-process.collect_tree'}   = sub { return [] };
$code{'v7-zenki.sub-process.identity_match'} = sub { return TRUE };

## timer double : records cancel ##
my @armed_timers;
$code{'event.add_timer'} = sub {
    my $timer = TestKillTimer->new( shift() );
    push @armed_timers, $timer;
    return $timer;
};

my @pid_count_calls;
$code{'v7-zenki.instance_pid_count'}
    = sub { push @pid_count_calls, shift; return 0 };
my @restart_timer_calls;
$code{'v7-zenki.init_restart_timer'}
    = sub { push @restart_timer_calls, [@ARG]; return TRUE };
my @status_changes;
$code{'zenka.change_status'}
    = sub { push @status_changes, [@ARG]; return TRUE };
$code{'v7-zenki.stop_heartbeat_timer'} = sub {return};

##[ timer double ]############################################################

package TestKillTimer;
use English;

sub new {
    my ( $class, $params ) = @ARG;
    return bless { qw| params | => $params, qw| cancelled | => 0 }, $class;
}
sub cancel       { my $self = shift; $self->{'cancelled'} = 1; return }
sub is_cancelled { return shift->{'cancelled'} }
sub is_active    { return not shift->{'cancelled'} }

##[ watcher double [ shift->w->data ] ]#######################################

package TestWatcher;
use English;

sub w    { return shift }
sub data { return shift->{'data'} }

##[ helpers ]#################################################################

package main;
use English;

my @sleeper_pids;

sub sleeper_pid {
    my $pid = fork // die "fork failed : $OS_ERROR";
    if ( $pid == 0 ) { sleep 60; exit 0 }
    push @sleeper_pids, $pid;
    return $pid;
}

sub reap_all {
    foreach my $pid (@sleeper_pids) {
        kill( 9, $pid );
        waitpid( $pid, 0 );
    }
    @sleeper_pids = ();
    return;
}

sub reset_state {
    $data{'v7-zenki'}    = { qw| timeout | => { qw| kill_list | => 13 } };
    $data{'buffer'}      = {};
    @logged              = ();
    @armed_timers        = ();
    @pid_count_calls     = ();
    @restart_timer_calls = ();
    @status_changes      = ();
    return;
}

sub add_error_instance {
    my ( $instance_id, $pid ) = @ARG;
    my $instance = {
        qw| zenka_name | => 'powershell',
        qw| status |     => qw| error |,
        qw| process |    => { qw| id | => $pid },
    };
    $data{'v7-zenki'}{'zenka'}{'instance'}{$instance_id} = $instance;
    return $instance;
}

my $real_terminate_process = compile_module('v7-zenki.terminate_process');
compile_module('v7-zenki.pressure.defer_restart');
compile_module('v7-zenki.handler.process_kill_list');
compile_module('v7-zenki.process_zenka_end');

$data{'regex'}{'base'}{'iid'} = qr{^\d+$}o;

say ': error path [ TERM, deferral, no KILL mid-shutdown ]';

reset_state();
my $pid_a      = sleeper_pid();
my $iid_a      = 1073503;
my $instance_a = add_error_instance( $iid_a, $pid_a );
$data{'v7-zenki'}{'child'}{$pid_a} = { qw| instance_id | => $iid_a };

## the TERM [ error path terminates first ] ##
$code{'v7-zenki.terminate_process'}->($pid_a);
ok( scalar(@armed_timers) == 1, 'TERM armed exactly one KILL timer' );
ok( exists $data{'v7-zenki'}{'terminating'}{'pid'}{$pid_a},
    'TERM marked the pid as terminating' );
ok( exists $data{'v7-zenki'}{'kill_list_timer'}{$pid_a},
    'KILL timer recorded per pid for a later cancel'
);
ok( $data{'v7-zenki'}{'kill_list_timer'}{$pid_a}[1] == $iid_a,
    'KILL timer record carries the instance id' );

## the deferral [ critical memory pressure ] ##
$data{'v7-zenki'}{'pressure'}{'level'} = qw| critical |;
$data{'v7-zenki'}{'cfg'}{'pressure'}{'restart_gate'}{'enabled'}  = TRUE;
$data{'v7-zenki'}{'cfg'}{'pressure'}{'restart_gate'}{'max_wait'} = 300;
my $deferred = $code{'v7-zenki.pressure.defer_restart'}->($iid_a);
ok( $deferred, 'restart deferred under critical pressure' );
ok( defined $instance_a->{'pressure_deferred_restart'},
    'deferral recorded on the instance' );
ok( $armed_timers[0]->is_cancelled,
    'deferral cancelled the pending KILL timer' );
ok( !exists $data{'v7-zenki'}{'kill_list_timer'},
    'KILL timer records dropped with the cancel'
);
ok( !exists $data{'v7-zenki'}{'terminating'}{'pid'}{$pid_a},
    'terminating mark dropped [ a later terminate re-TERMs ]'
);
my @defer_logs = map { $ARG->[1] // '' } @logged;
ok( scalar( grep {m{pending KILL cancelled}o} @defer_logs ) == 1
        && scalar( grep {m{restart deferred}o} @defer_logs ) == 1,
    'cancel and deferral both logged [ TERM log precedes them ]'
);

## the zenka now shuts down cleanly : the processed exit clears the pid ##
my $saved_terminate = $code{'v7-zenki.terminate_process'};
$code{'v7-zenki.terminate_process'} = sub {return};    ## ended already
$code{'v7-zenki.process_zenka_end'}->( $iid_a, $pid_a, 9, 0 );
ok( !defined $instance_a->{'process'}->{'id'},
    'processed exit cleared the tracked pid [ liveness never sees it ]' );
ok( !exists $data{'v7-zenki'}{'child'}{$pid_a},
    'processed exit removed the child entry [ one exit record per pid ]' );
ok( scalar(@restart_timer_calls) == 1 && $restart_timer_calls[0][0] == $iid_a,
    'error status routed to init_restart_timer [ still deferred there ]'
);

say ': deferral without a pending KILL leaves nothing behind';

reset_state();
$data{'v7-zenki'}{'pressure'}{'level'} = qw| critical |;
$data{'v7-zenki'}{'cfg'}{'pressure'}{'restart_gate'}{'enabled'} = TRUE;
my $pid_b      = sleeper_pid();
my $iid_b      = 1073504;
my $instance_b = add_error_instance( $iid_b, $pid_b );
my $deferred_b = $code{'v7-zenki.pressure.defer_restart'}->($iid_b);
ok( $deferred_b, 'deferred [ no terminate ran before ]' );
ok( !@armed_timers && !exists $data{'v7-zenki'}{'kill_list_timer'},
    'no KILL timer to cancel, none recorded' );
ok( scalar(@logged) == 1 && $logged[0][1] =~ m{restart deferred}o,
    'only the deferral itself is logged' );

say ': a KILL timer that does run drops its own records';

reset_state();
my $pid_c = sleeper_pid();
my $iid_c = 1073505;
add_error_instance( $iid_c, $pid_c );
$data{'v7-zenki'}{'child'}{$pid_c} = { qw| instance_id | => $iid_c };
$real_terminate_process->($pid_c);
ok( exists $data{'v7-zenki'}{'kill_list_timer'}{$pid_c},
    'setup : KILL timer recorded' );
my $watcher = bless { qw| data | => $armed_timers[0]->{'params'}->{'data'} },
    'TestWatcher';
$code{'v7-zenki.handler.process_kill_list'}->($watcher);
ok( !exists $data{'v7-zenki'}{'kill_list_timer'},
    'process_kill_list dropped the recorded handles'
);
ok( !exists $data{'v7-zenki'}{'terminating'}{'pid'}{$pid_c},
    'process_kill_list cleared the terminating mark'
);

reap_all();

say '';
if ($fail_count) {
    say "FAILED : $fail_count check[s]";
    exit 1;
}
say 'all checks passed';
exit 0;

#,,.,,,..,...,,..,,,.,,.,,...,.,.,,,,,.,.,,,.,..,,...,...,.,.,,,.,.,.,.,,,..,,
#T23O5ZCDXZE2HDKLQTUGFQHOUMYT7745PSPCMLFTBRBQMXHR4LQ2VGN3OB3O53A2XN7AC5QJXQ4D2
#\\\|BAHWGCD4Q5Q7UWCLI2WNQKZQYTRJSJOZSTTQFYVOKQJJNBOLU6U \ / AMOS7 \ YOURUM ::
#\[7]EYWKTFWA5KGX5CQL5YHYDSWNL3DVOGJPBKT4EOS2KVQIAJJAYWCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
