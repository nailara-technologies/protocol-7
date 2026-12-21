#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;

## v7-zenki leaves no unregistered children behind                          ##
## [ brief  data/scratchpad/kimi-brief-v7-zenki-orphans.md ] : compiles the ##
## real modules and drives them with stubs. all processes signalled are     ##
## ones this test started [ fork \ double fork ]. covers :  . collect_tree  ##
## : grandchild found, setsid-detached excluded . terminate_process :       ##
## unregistered tree of a fake instance ends . a reused pid with another    ##
## start time is never signalled . a kept child [ restart.keep_children ]   ##
## survives  . orphan_pids : younger than 13 minutes left, older ended .    ##
## register_child from a 'starting' instance accepted                       ##

use File::Spec;
use Cwd         qw| abs_path |;
use FindBin     qw| $RealBin |;
use File::Temp  qw| tempdir  |;
use Time::HiRes qw| sleep    |;

## test processes never hold the caller's pipes open ##
sub quiet_child {
    open STDOUT, '>', '/dev/null';
    open STDERR, '>', '/dev/null';
    open STDIN,  '<', '/dev/null';
}

BEGIN {
    my $root_path = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir(
                $RealBin, File::Spec->updir, File::Spec->updir
            )
        )
    );
    $main::root_path = $root_path;
}

use constant { TRUE => 5, FALSE => 0, UNKNOWN => 2 };

my $root_path = $main::root_path;

## state ##

our %data;
our %code;
our $call;

my @log_lines;    ## rendered base.logs output [ level, line ] ##

$code{'base.logs'} = sub {
    my $level = shift;
    if ( $level !~ m|^\d+$| ) {    ## base.log style : fmt first ##
        unshift @ARG, $level;
        $level = 1;
    }
    my $fmt = shift;
    push @log_lines, [ $level, sprintf $fmt, @ARG ];
    return 1;
};
$code{'base.log'} = $code{'base.logs'};

$code{'base.ntime'} = sub { return Time::HiRes::time() };
$code{'base.time'}  = sub { return Time::HiRes::time() };
$code{'base.cnt_s'} = sub {
    my ( $count, $plural, $singular ) = @ARG;
    $plural   //= 's';
    $singular //= '';
    return $count eq 1 ? $singular : $plural;
};
$code{'base.cfg_bool'} = sub {
    my $value = shift // FALSE;
    return FALSE
        if not length $value
        or $value =~ m{^(0|\-1|no?|false|off)$}i;
    return TRUE if $value =~ m{^(y(es)?|1|5|true|on)$}i;
    return undef;
};

## captured timers [ event.add_timer ] : data payloads kept for manual fire ##

my @added_timers;
$code{'event.add_timer'} = sub {
    my $args = shift;
    push @added_timers, $args;
    return bless { 'data' => $args->{'data'}, 'cancelled' => 0 },
        'P7TestTimer';
};
sub P7TestTimer::data      { return shift->{'data'} }
sub P7TestTimer::cancel    { shift->{'cancelled'} = 1 }
sub P7TestTimer::is_active { return not shift->{'cancelled'} }
sub P7TestTimer::w         { return shift }

$code{'base.interval.next'} = sub {
    my $args = shift;
    die 'base.interval.next without type' if not defined $args->{'type'};
    return 0.1;
};

## registry stubs : the fake instances never register their children ##

$code{'v7-zenki.instance_ids'} = sub {
    return () if not defined $data{'v7-zenki'}{'zenka'}{'instance'};
    return sort { $a <=> $b }
        keys $data{'v7-zenki'}{'zenka'}{'instance'}->%*;
};
$code{'v7-zenki.instance_child_pids'} = sub {
    my $iid = shift;
    return () if not defined $data{'v7-zenki'}{'zenka'}{'instance'}{$iid};
    return
        keys $data{'v7-zenki'}{'zenka'}{'instance'}{$iid}{'process'}{'child'}
        ->%*;
};
$code{'v7-zenki.sub-process.get_children'} = sub { return [] };

## module loader : translate p7 syntax, compile as anonymous sub ##

sub translate_code {
    my $code = shift;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->\()}{chr(36).qq|code{'$1'}|}eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $code =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $code;
}

sub load_module {
    my $name = shift;
    my $path = File::Spec->catfile( $root_path, 'src', $name );
    open my $fh, '<', $path or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $src = <$fh>;
    close $fh;

    ## drop signature block [ last 4 lines starting with # ] ##
    $src =~ s{\n#[^\n]*\z}{\n} while $src =~ m{\n#[,\[\\|:][^\n]*\z};

    ## split out strings and comments, translate code segments only ##
    my @seg = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $src, -1;
    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $translated = join '', @seg;
    warn qq|===== $name =====\n$translated\n| if $ENV{'P7_DEBUG'};

    ## errors name the module ##
    my $sub = eval "sub {\n# line 1 \"$name\"\n$translated }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
    return $sub;
}

load_module($_) for qw|
    v7-zenki.sub-process.proc_stat
    v7-zenki.sub-process.proc_identity
    v7-zenki.sub-process.identity_match
    v7-zenki.sub-process.collect_tree
    v7-zenki.sub-process.orphan_pids
    v7-zenki.handler.orphan_kill
    v7-zenki.terminate_process
    v7-zenki.handler.process_kill_list
    v7-zenki.zenka.cmd.register_child
    |;

## a timer event as the event layer hands it over : ->w->data ##
{

    package P7TestTimerEvent;
    sub w { return shift }

    sub data {
        my $self = shift;
        return $self->{'data'} // $self->{'w'}->{'data'};
    }
}

## assertion helpers ##

my $pass_count = 0;
my $fail_count = 0;

sub check {
    my ( $label, $cond ) = @_;
    if ($cond) {
        $pass_count++;
        printf "ok   : %s\n", $label;
    } else {
        $fail_count++;
        printf "FAIL : %s\n", $label;
    }
    return $cond;
}

## process helpers [ only processes this test started are ever signalled ] ##

my %test_pids;    ## everything the test started, for the END sweep ##

sub spawn_sleeper {
    my $pid = fork // die "fork failed : $OS_ERROR";
    if ( $pid == 0 ) {
        quiet_child();
        $OUTPUT_AUTOFLUSH = 1;
        sleep 9999 while 1;
        exit 0;
    }
    $test_pids{$pid} = 1;
    return $pid;
}

sub proc_gone_or_zombie {
    my $pid = shift;
    return TRUE if not -d "/proc/$pid";
    open my $fh, '<', "/proc/$pid/stat" or return TRUE;
    my $line = <$fh>;
    close $fh;
    return FALSE if not defined $line;
    my $state = ( split m| |, substr( $line, rindex( $line, ')' ) + 2 ) )[0];
    return $state eq 'Z' ? TRUE : FALSE;
}

sub wait_for_gone {    ## poll until gone \ zombie [ max ~3 s ] ##
    my $pid = shift;
    foreach ( 1 .. 30 ) {
        return TRUE if proc_gone_or_zombie($pid);
        sleep(0.1);
    }
    return FALSE;
}

sub alive {
    my $pid = shift;
    return -d "/proc/$pid" && not proc_gone_or_zombie($pid);
}

sub reap {    ## reap own ended children [ non-blocking ] ##
    while ( ( my $pid = waitpid( -1, 1 ) ) > 0 ) { delete $test_pids{$pid} }
}

END {
    ## sweep : end whatever this test started and left over ##
    local $CHILD_ERROR;    ## waitpid below must not change the exit code ##
    kill 9, keys %test_pids if keys %test_pids;
    sleep(0.2);
    while ( waitpid( -1, 1 ) > 0 ) { }
}

## temp tree for the fork \ grandchild \ setsid scenario ##

my $temp_dir = tempdir( 'p7-orphans-test-XXXX', TMPDIR => 1, CLEANUP => 1 );

## --- collect_tree : grandchild in, setsid-detached out ----------------- ##

my $coord_file = File::Spec->catfile( $temp_dir, 'tree.coords' );
my $zenka_pid  = fork // die "fork failed : $OS_ERROR";
if ( $zenka_pid == 0 ) {
    quiet_child();
    ## one fork after the other : the grandchild must not fork again ##
    my $grandchild = fork // exit 1;
    if ( $grandchild == 0 ) {
        quiet_child();
        sleep 9999 while 1;
        exit 0;
    }
    my $detached = fork // exit 1;
    if ( $detached == 0 ) {
        quiet_child();
        require POSIX;
        POSIX::setsid();
        sleep 9999 while 1;
        exit 0;
    }
    open my $fh, '>', $coord_file or exit 1;
    print {$fh} "grandchild=$grandchild detached=$detached\n";
    close $fh;
    sleep 9999 while 1;
    exit 0;
}
$test_pids{$zenka_pid} = 1;

my ( $grandchild_pid, $detached_pid );
foreach ( 1 .. 30 ) {
    if ( -s $coord_file ) {
        open my $fh, '<', $coord_file;
        my $line = <$fh>;
        close $fh;
        ( $grandchild_pid, $detached_pid )
            = $line =~ m|grandchild=(\d+) detached=(\d+)|;
        last if defined $grandchild_pid;
    }
    sleep(0.1);
}
die 'tree scenario setup failed'
    if not defined $grandchild_pid or not defined $detached_pid;
$test_pids{$ARG} = 1 for $grandchild_pid, $detached_pid;    ## END sweep ##
$test_pids{$grandchild_pid} = 1;
$test_pids{$detached_pid}   = 1;

$data{'v7-zenki'}{'child'}{$zenka_pid} = { 'instance_id' => 1 };
$data{'v7-zenki'}{'zenka'}{'instance'}{1}
    = { 'process' => { 'id' => $zenka_pid }, 'zenka_name' => 'fake' };

my $tree     = $code{'v7-zenki.sub-process.collect_tree'}->($zenka_pid);
my %tree_pid = map { $ARG->{'pid'} => 1 } $tree->@*;

check( 'collect_tree finds the unregistered grandchild',
    ( $tree_pid{$grandchild_pid} ) );
check( 'collect_tree excludes the setsid-detached process',
    ( not $tree_pid{$detached_pid} ) );
check(
    'collect_tree excludes the root itself and this process',
    ( not $tree_pid{$zenka_pid} and not $tree_pid{$PID} )
);

## --- terminate_process : no process of the tree left ------------------- ##

@log_lines = ();
$code{'v7-zenki.terminate_process'}->($zenka_pid);

my ($kill_timer)
    = grep { $ARG->{'handler'} eq 'v7-zenki.handler.process_kill_list' }
    @added_timers;
check( 'terminate_process armed the kill list timer',
    ( defined $kill_timer ) );

## run the kill list handler as the timer would ##
$code{'v7-zenki.handler.process_kill_list'}->(
    bless { 'w' => { 'data' => $kill_timer->{'data'} } },
    'P7TestTimerEvent'
) if $kill_timer;

check( 'zenka process ended', ( wait_for_gone($zenka_pid) ) );
check( 'unregistered grandchild ended with the instance',
    ( wait_for_gone($grandchild_pid) ) );
check( 'setsid-detached process survived the sweep',
    ( alive($detached_pid) ) );

check(
    'tree TERM log line emitted',
    (   scalar( grep { $ARG->[1] =~ m|<TERM> tree process| } @log_lines )
            >= 1
    )
);

kill 9, $detached_pid;
delete $test_pids{$detached_pid};
reap();

## --- a reused pid with another start time is never signalled ----------- ##

my $reuse_pid = spawn_sleeper();
check(
    'identity_match refuses a mismatched start time',
    (   not $code{'v7-zenki.sub-process.identity_match'}
            ->( $reuse_pid, '999999999', '' )
    )
);

$data{'v7-zenki'}{'terminating'}{'identity'}{$reuse_pid}
    = [ '999999999', 'not-the-real-cmdline' ];
@log_lines = ();
$code{'v7-zenki.handler.process_kill_list'}
    ->( bless { 'w' => { 'data' => [$reuse_pid] } }, 'P7TestTimerEvent' );
check( 'kill list never signals a reused pid', ( alive($reuse_pid) ) );
check(
    'identity mismatch is logged',
    ( scalar( grep { $ARG->[1] =~ m|identity mismatch| } @log_lines ) >= 1 )
);

kill 9, $reuse_pid;
delete $test_pids{$reuse_pid};
reap();

## --- a kept child survives --------------------------------------------- ##

my $kept_parent = spawn_sleeper();
my $coord_k     = File::Spec->catfile( $temp_dir, 'kept.coords' );
my $kept_child  = fork // die "fork failed : $OS_ERROR";
if ( $kept_child == 0 ) {
    quiet_child();
    open my $fh, '>', $coord_k or exit 1;
    print {$fh} "$$\n";
    close $fh;
    sleep 9999 while 1;
    exit 0;
}
$test_pids{$kept_child} = 1;

## the kept child hangs off the kept parent : reparent it in the fake tree ##
## by making it a descendant -- fork it from the parent instead            ##
## [ simpler : mark it kept and verify collect_tree skips it anywhere ]    ##
$data{'v7-zenki'}{'kept_children'}{'fake'}{$kept_child} = {
    'instance_id'     => 1,
    'name'            => 'kept-one',
    'proc_start_time' => '1',
    'proc_cmdline'    => '',
};

my $kept_tree = $code{'v7-zenki.sub-process.collect_tree'}->($kept_parent);
check(
    'kept child is not part of a collect_tree result',
    ( not grep { $ARG->{'pid'} == $kept_child } $kept_tree->@* )
);

## stronger : kept grandchild of a live parent is excluded with its tree  ##
my $coord_k2 = File::Spec->catfile( $temp_dir, 'kept2.coords' );
my $parent2  = fork // die "fork failed : $OS_ERROR";
if ( $parent2 == 0 ) {
    quiet_child();
    my $child2 = fork // exit 1;
    if ( $child2 == 0 ) {
        quiet_child();
        sleep 9999 while 1;
        exit 0;
    }
    open my $fh, '>', $coord_k2 or exit 1;
    print {$fh} "$child2\n";
    close $fh;
    sleep 9999 while 1;
    exit 0;
}
$test_pids{$parent2} = 1;
my $kept_grandchild;
foreach ( 1 .. 30 ) {
    if ( -s $coord_k2 ) {
        open my $fh, '<', $coord_k2;
        $kept_grandchild = <$fh>;
        close $fh;
        chomp $kept_grandchild;
        last if $kept_grandchild =~ m|^\d+$|;
    }
    sleep(0.1);
}
die 'kept scenario setup failed' if $kept_grandchild !~ m|^\d+$|;
$test_pids{$kept_grandchild} = 1;
$data{'v7-zenki'}{'kept_children'}{'fake'}{$kept_grandchild}
    = { 'instance_id' => 1, 'name' => 'kept-two' };

my $tree2 = $code{'v7-zenki.sub-process.collect_tree'}->($parent2);
check( 'kept grandchild excluded from its parent tree',
    ( not grep { $ARG->{'pid'} == $kept_grandchild } $tree2->@* ) );

kill 9, $kept_parent, $kept_child, $parent2, $kept_grandchild;
delete @test_pids{ $kept_parent, $kept_child, $parent2, $kept_grandchild };
reap();

## --- orphan younger than 13 min left, an older one ended --------------- ##

sub spawn_orphan {    ## double fork : the grandchild is reparented away ##
    my $coord = shift;
    my $pid   = fork // die "fork failed : $OS_ERROR";
    if ( $pid == 0 ) {
        quiet_child();
        my $grandchild = fork // exit 1;
        if ( $grandchild == 0 ) {
            quiet_child();
            open my $fh, '>', $coord or exit 1;
            print {$fh} "$$\n";
            close $fh;
            sleep 9999 while 1;
            exit 0;
        }
        require POSIX;    ## no END blocks in a child : they would sweep ##
        POSIX::_exit(0);  ## the test's own processes. grandchild reparents ##
    }
    $test_pids{$pid} = 1;
    my $orphan_pid;
    foreach ( 1 .. 30 ) {
        if ( -s $coord ) {
            open my $fh, '<', $coord;
            $orphan_pid = <$fh>;
            close $fh;
            chomp $orphan_pid;
            last if $orphan_pid =~ m|^\d+$|;
        }
        sleep(0.1);
    }
    die 'orphan setup failed' if $orphan_pid !~ m|^\d+$|;
    $test_pids{$orphan_pid} = 1;
    reap();
    return $orphan_pid;
}

$data{'v7-zenki'}{'cfg'}{'orphan'}{'whitelist'} = '/usr/bin/dbus-launch';
$data{'v7-zenki'}{'cfg'}{'orphan'}{'minutes'}   = 13;
## orphans of this test are adopted by the session's reaper, not init ##
my $orphan_new = spawn_orphan( File::Spec->catfile( $temp_dir, 'o0.coord' ) );
$data{'v7-zenki'}{'cfg'}{'orphan'}{'reaper_pids'}
    = $code{'v7-zenki.sub-process.proc_stat'}->($orphan_new)->{'ppid'};

my $orphan_old = spawn_orphan( File::Spec->catfile( $temp_dir, 'o1.coord' ) );
my $orphan_young
    = spawn_orphan( File::Spec->catfile( $temp_dir, 'o2.coord' ) );

## inject first-seen times : old one seen 15 minutes ago, young one now ##
my $orphan_start = sub {
    my $stat = $code{'v7-zenki.sub-process.proc_stat'}->(shift);
    return defined $stat ? $stat->{'start'} : -2;
};
my $orphan_reused
    = spawn_orphan( File::Spec->catfile( $temp_dir, 'o3.coord' ) );
$data{'v7-zenki'}{'process'}{'orphans_seen'} = {
    $orphan_old => {
        'time'  => Time::HiRes::time() - 900,
        'start' => $orphan_start->($orphan_old)
    },
    $orphan_young => {
        'time'  => Time::HiRes::time(),
        'start' => $orphan_start->($orphan_young)
    },
    ## seen long ago, but as another process : the wait starts again ##
    $orphan_reused => { 'time' => Time::HiRes::time() - 900, 'start' => -1 },
};

@log_lines    = ();
@added_timers = ();
$code{'v7-zenki.sub-process.orphan_pids'}->();

check(
    'orphan older than 13 minutes got TERM',
    (   scalar(
            grep { $ARG->[1] =~ m|<TERM> orphan process id \[$orphan_old\]| }
                @log_lines
        ) == 1
    )
);
check(
    'orphan younger than 13 minutes left alone',
    (   not(scalar grep {
                $ARG->[1] =~ m|<TERM> orphan process id \[$orphan_young\]|
            } @log_lines
            )
            and alive($orphan_young)
    )
);
check(
    'orphan seen for the first time : observation line only',
    (
        (   scalar grep {
                $ARG->[1]
                    =~ m|orphan process id \[$orphan_new\].*left running|
            } @log_lines
        )
            and not(
            scalar
            grep { $ARG->[1] =~ m|<TERM> orphan process id \[$orphan_new\]| }
            @log_lines )
            and alive($orphan_new)
    )
);

my ($orphan_timer)
    = grep { $ARG->{'handler'} eq 'v7-zenki.handler.orphan_kill' }
    @added_timers;
check( 'orphan-kill timer armed from base.interval.next',
    ( defined $orphan_timer ) );

## fire the kill timer as the event layer would ##
my $fired = $code{'v7-zenki.handler.orphan_kill'}
    ->( bless( { 'data' => $orphan_timer->{'data'} }, 'P7TestTimerEvent' ) );
check(
    'old orphan ended after the kill timer',
    ( wait_for_gone($orphan_old) )
);
check( 'young orphan still alive', ( alive($orphan_young) ) );
check(
    'orphan KILL log line emitted',
    (   scalar(
            grep { $ARG->[1] =~ m|<KILL> orphan process id| } @log_lines
        ) >= 1
    )
);

check(
    'reused orphan pid starts the wait again, no TERM',
    (   not scalar grep {
            $ARG->[1] =~ m|<TERM> orphan process id \[$orphan_reused\]|
        } @log_lines
    )
);
check( 'reused orphan pid still alive', ( alive($orphan_reused) ) );
kill 9, $orphan_young, $orphan_reused, $orphan_new;
delete $test_pids{$orphan_young};
reap();

## --- registration from a starting instance accepted -------------------- ##

my $starting_zenka = spawn_sleeper();
my $starting_child = spawn_sleeper();

$data{'v7-zenki'}{'zenka'}{'instance'}{7} = {
    'process'    => { 'id' => $starting_zenka },
    'zenka_name' => 'fake-start',
    'status'     => 'starting'
};

## v7-zenki.child.add records every zenka pid at spawn ##
$data{'v7-zenki'}{'child'}{$starting_zenka}
    = { 'instance_id' => 7, 'start_time' => Time::HiRes::time() };
$call = { 'args' => "$starting_child $starting_zenka early-one" };
my $reg_result = $code{'v7-zenki.zenka.cmd.register_child'}->();

check(
    "registration from a 'starting' instance accepted",
    (           ref $reg_result eq 'HASH'
            and $reg_result->{'mode'} eq qw| true |
            and $reg_result->{'data'} eq qw| registered |
    )
);
check(
    'starting child recorded with identity anchor',
    (   defined $data{'v7-zenki'}{'child'}{$starting_child}{'proc_start_time'}
    )
);
check(
    'starting child in the instance child registry',
    (   $data{'v7-zenki'}{'zenka'}{'instance'}{7}{'process'}{'child'}
            {$starting_child}
    )
);

kill 9, $starting_zenka, $starting_child;
delete @test_pids{ $starting_zenka, $starting_child };
reap();

say "passed : $pass_count  failed : $fail_count";
exit( $fail_count ? 1 : 0 );

#,,,.,..,,.,.,,,.,,..,,,.,.,,,,,,,,,.,,,.,...,.,.,...,...,.,.,,.,,,,.,...,.,,,
#BF7J2BGJDI4VUIYUDYETJ7D4KZJQ7BG3BL4S642V2MJBKLVUN6ANUGYP577MHQ6NIEWSE2UUQTRTW
#\\\|55YJRZ4J3V3G3MUQ6ZJYJPZISNY2QZHQSKCUP7O6JNYHL4R4QUS \ / AMOS7 \ YOURUM ::
#\[7]LPS354LV6G4WMHBYP4LNLDX6ZGHV2ZPCLD4MSQKBFI7ZKKIX3GBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
