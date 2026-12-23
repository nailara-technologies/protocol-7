#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## memory guard choices and asynchronous replies [ fake processes only ] ##

use Test::More;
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
}
use constant TRUE  => 5;
use constant FALSE => 0;

my $root_path = $main::root_path;
our %code;
our %data;
my $now = 1000;
my ( @sent, @managed, @raw, @logs, @timers );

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
    my $name = shift;
    my $path = File::Spec->catfile( $root_path, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $src = <$fh>;
    close $fh;
    $src =~ s{\n#[^\n]*\z}{\n} while $src =~ m{\n#[,\[\\|:][^\n]*\z};
    my @seg = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $src, -1;

    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $sub = eval "sub { ${\(join '', @seg)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

load_module($ARG) for qw| base.reply.mode_text system.process.track_rss
    system.process.select_victim system.process.autokill
    system.process.guard_query system.process.guard_reply
    system.process.guard_sweep system.process.log_autokill
    system.process.handler.guard_timeout
    system.process.handler.owner_response
    system.process.handler.working_response
    system.process.handler.lease_response
    system.process.handler.pause_response
    system.process.handler.pid-instance_response
    system.process.handler.collect_table |;

{

    package FakeTimer;
    sub new       { bless { 'active' => 1 }, shift }
    sub cancel    { $_[0]->{'active'} = 0 }
    sub is_active { $_[0]->{'active'} }
}
{

    package FakeEvent;
    sub new  { bless { 'data' => $_[1] }, $_[0] }
    sub w    { $_[0] }
    sub data { $_[0]->{'data'} }
}
{

    package FakeProc;
    our $AUTOLOAD;
    sub new { bless { %{ $_[1] } }, $_[0] }

    sub AUTOLOAD {
        my $field = $AUTOLOAD =~ s{^FakeProc::}{}r;
        return if $field eq 'DESTROY';
        return $_[0]->{$field};
    }
}
{

    package FakePT;
    sub new   { bless { 'table' => $_[1] }, $_[0] }
    sub table { $_[0]->{'table'} }
}
{

    package FakeStats;
    sub new      { bless {}, shift }
    sub get      { $_[0] }
    sub memstats { { 'realfreeper' => 1 } }
}

$code{'base.time'}          = sub {$now};
$code{'base.interval.next'} = sub {13};
$code{'base.log'}           = sub { push @logs, $_[1] };
$code{'base.logs'}          = sub { return TRUE };
$code{'event.add_timer'}    = sub {
    push @timers, $_[0];
    return FakeTimer->new;
};
$code{'protocol-7.route-send'} = sub { push @sent, $_[0]; return TRUE };
$code{'protocol-7.command.send.local'} = sub {
    push @managed, $_[0];
    return TRUE;
};
$code{'system.process.callback.send_kill'} = sub {
    push @raw, $_[0];
    return $code{'system.process.log_autokill'}->(@ARG);
};

sub process {
    my ( $pid, $pct, $growth, $start ) = @ARG;
    return {
        'pid'        => $pid,
        'fname'      => "fake-$pid",
        'pctmem'     => $pct,
        'rss'        => $pct * 1000,
        'rss_growth' => $growth,
        'start'      => $start // 100,
    };
}

sub reset_state {
    %data = (
        'process' => { 'table'    => { 'top' => {} } },
        'system'  => { 'process'  => {} },
        'mem'     => { 'kill_min' => 0, 'guard_protect_ttl' => 13 },
    );
    @sent = @managed = @raw = @logs = @timers = ();
}

sub answer_last {
    my $response = shift;
    my $query    = $sent[-1];
    $response->{'params'} = $query->{'reply'}->{'params'};
    return $code{ $query->{'reply'}->{'handler'} }->($response);
}

reset_state();
my $recent = { 'pid' => 501, 'start' => 990, 'rss' => 100_000_000 };
my $growth = $code{'system.process.track_rss'}->( $recent, $now );
is( int $growth, 10_000_000, 'recent process starts as an rss grower' );
$code{'system.process.rss_taken'} = {};
$data{'system'}{'process'}{'rss_prev'}
    = { 501 => { 'at' => $now, 'start' => 990, 'rss' => 100_000_000 } };
$now += 5;
$recent->{'rss'} = 160_000_000;
$growth = $code{'system.process.track_rss'}->( $recent, $now );
is( int $growth, 12_000_000, 'rss delta is divided by elapsed seconds' );

$data{'process'}{'table'}{'top'} = {
    501 => process( 501, 13, $growth, 990 ),
    502 => process( 502, 60, 0,       100 ),
};
my $choice = $code{'system.process.select_victim'}
    ->( { 'needed_pct' => 5, 'now' => $now } );
is( $choice->{'pid'},    501, 'fast grower wins over the larger process' );
is( $choice->{'reason'}, 'grower', 'the grower reason reaches the log path' );

$code{'system.process.autokill'}->(
    501, 'kill 501', { 'guard' => TRUE, 'start' => 990, 'reason' => 'grower' }
);
$code{'system.process.autokill'}->(
    501,
    'kill 501 again',
    { 'guard' => TRUE, 'start' => 990, 'reason' => 'grower' }
);
is( scalar @sent, 1, 'one pending ownership query per pid' );
$choice = $code{'system.process.select_victim'}
    ->( { 'needed_pct' => 5, 'now' => $now } );
is( $choice->{'pid'}, 502, 'a pending pid is skipped on the next poll' );

answer_last( { 'cmd' => 'TRUE', 'call_args' => { 'args' => '7' } } );
is( $sent[-1]->{'command'},
    'v7-zenki.instance-name',
    'managed victim resolves its owner by instance id' );
answer_last( { 'cmd' => 'TRUE', 'call_args' => { 'args' => 'invoke-web' } } );
is( $sent[-1]->{'command'},
    'invoke-web.working', 'the owning zenka is asked before any kill' );
answer_last( { 'cmd' => 'SIZE', 'data' => \"working : render item 42\n" } );
is( $sent[-1]->{'command'},
    'models.gpu-lease-state',
    'working state is followed by the lease check' );
answer_last( { 'cmd' => 'SIZE', 'data' => \"holder   : none\n" } );
ok( !exists $data{'system'}{'process'}{'pending_kill'}{501},
    'a protected victim leaves the pending set without a kill'
);
is( $data{'system'}{'process'}{'guard'}{'protected'}{501}{'reason'},
    'working', 'active work is cached as protection' );
$choice = $code{'system.process.select_victim'}
    ->( { 'needed_pct' => 5, 'now' => $now } );
is( $choice->{'pid'}, 502, 'the next candidate frees memory instead' );
$data{'process'}{'table'}{'top'}{502}{'pctmem'} = 20;

$choice = $code{'system.process.select_victim'}
    ->( { 'needed_pct' => 50, 'now' => $now } );
is( $choice->{'pid'}, 502,
    'insufficient free candidate still precedes protection' );
$data{'process'}{'table'}{'top'}{101} = process( 101, 60, 500, 100 );
$data{'system'}{'process'}{'guard'}{'protected'}{101}
    = { 'start' => 100, 'at' => $now, 'reason' => 'gpu lease' };
$choice = $code{'system.process.select_victim'}
    ->( { 'needed_pct' => 50, 'now' => $now } );
is( $choice->{'pid'}, 101, 'protected process is available as last resort' );
is( $choice->{'reason'}, 'last resort', 'last resort is explicit' );

@sent = @managed = @logs = ();
$code{'system.process.autokill'}->(
    101,
    'kill 101 once',
    {   'guard'       => TRUE,
        'start'       => 100,
        'reason'      => 'last resort',
        'last_resort' => TRUE,
    }
);
answer_last( { 'cmd' => 'TRUE', 'call_args' => { 'args' => '9' } } );
answer_last( { 'cmd' => 'TRUE', 'call_args' => { 'args' => 'invoke-web' } } );
answer_last( { 'cmd' => 'SIZE', 'data' => \"working : render item 42\n" } );
answer_last( { 'cmd' => 'SIZE', 'data' => \"holder   : invoke-web\n" } );
is( $sent[-1]->{'command'},
    'invoke-web.pause',
    'invoke-web can pause its queue before the managed restart' );
answer_last( { 'cmd' => 'SIZE', 'data' => \"invoke.ai queue paused\n" } );
is( scalar @managed, 1, 'the last-resort action reaches v7-zenki once' );
is( $managed[0]->{'command'},
    'cube.v7-zenki.restart',
    'the existing managed restart path is retained' );
$code{'system.process.log_autokill'}->( 101, 'kill 101 once' );
is( scalar( grep { defined && $_ eq 'kill 101 once' } @logs ),
    1, 'the selected kill is logged only once' );

delete $data{'process'}{'table'}{'top'}{101};
$code{'system.process.guard_sweep'}->();
ok( !exists $data{'system'}{'process'}{'pending_kill'}{101},
    'pending state is dropped when the pid is gone'
);

reset_state();
$data{'process'}{'table'}{'top'} = {
    601 => process( 601, 40, 100, 100 ),
    602 => process( 602, 30, 50,  100 ),
};
$code{'system.process.autokill'}
    ->( 601, 'kill 601', { 'guard' => TRUE, 'start' => 100 } );
$code{'system.process.handler.guard_timeout'}
    ->( FakeEvent->new( $sent[0]->{'reply'}->{'params'} ) );
## no answer : the selected pid is ended directly, not deferred -- ##
## deferring made the guard kill the next grower [ 2026-12-03 ]    ##
is( $raw[-1], 601, 'an unanswered lookup ends the selected pid directly' );
$choice = $code{'system.process.select_victim'}
    ->( { 'needed_pct' => 1, 'now' => $now } );
is( $choice->{'pid'}, 602, 'the pending pid is not selected a second time' );

reset_state();
my @poll_kills;
my @fake_processes = map { FakeProc->new($ARG) } (
    {   'pid'      => 501,
        'start'    => $now - 10,
        'rss'      => 130_000_000,
        'pctmem'   => 13,
        'fname'    => 'perl',
        'cmndline' => 'perl',
    },
    {   'pid'      => 502,
        'start'    => $now - 1000,
        'rss'      => 600_000_000,
        'pctmem'   => 60,
        'fname'    => 'invokeai-web',
        'cmndline' => 'invokeai-web',
    }
);

foreach my $process (@fake_processes) {
    @$process{qw| time pctcpu state ppid uid |} = ( 0, 0, 'S', 1, 1000 );
}
$data{'system'}{'process'}{'pt'}         = FakePT->new( [@fake_processes] );
$data{'system'}{'statistics'}            = FakeStats->new;
$data{'system'}{'blacklist'}{'autokill'} = [];
$data{'process'}{'limits'}               = {};
$data{'process'}{'poll'}                 = { 'interval' => 5 };
$data{'system'}{'process'}{'poll'}{'current_interval'} = 5;
$data{'mem'} = {
    'kill_min'          =>  0,
    'max_used'          => -100,
    'autokill'          =>  1,
    'guard_protect_ttl' =>  13,
};
$code{'base.ntime'}              = sub {$now};
$code{'system.statistics'}       = sub { FakeStats->new };
$code{'system.process.autokill'} = sub { push @poll_kills, [@ARG]; TRUE };
$code{'system.process.handler.collect_table'}->();
is( scalar @poll_kills, 1,   'the poll issues one victim selection' );
is( $poll_kills[0][0],  501, 'the poll itself selects the fast grower' );
is( $poll_kills[0][2]{'reason'},
    'grower', 'the poll passes the grower reason into the kill log' );

done_testing();

#,,,,,...,.,,,...,,.,,,.,,,.,,,,,,.,,,.,,,.,,,..,,...,...,..,,.,.,,,.,.,,,,..,
#DQCG24C4LCEX4HF3WLR6IF73KFC6MOBF2ZZWML7COJRCDZTW2UHKOCDKWVULC5LYCDCS6WLX5REU2
#\\\|IA4QMMJZOMNA64R7S2CDGIYJXQCQCD5IO45DYBCCN4S4EIO3CFN \ / AMOS7 \ YOURUM ::
#\[7]EXPGQWKXIQSRB6JWCD4VHDCAYU6NHKIQPPQLT4C4W3S3QM2P3SDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
