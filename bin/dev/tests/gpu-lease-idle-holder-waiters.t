#!/usr/bin/env perl

## an idle invoke-web never keeps the gpu from a waiting lm-vision       ##
## [ 2026-12-25 avatar scoring deadlock ] :                              ##
## - lm-vision waits as a coding claim, not only polls the lease state   ##
## - an empty-queue holder gives way to a waiter at once, a manual yield ##
## without a requester releases                                          ##
## - tts renders other zenki while a score waits on the renderer's gpu   ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use FindBin               qw| $RealBin |;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our %data;
our %code;
our $call;

sub load_module {
    my $name = shift;
    my $path = catfile( $root, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    my $cref = eval "sub {\n" . p7_syntax__translate($src) . "\n}";
    die "$name : $EVAL_ERROR" if $EVAL_ERROR or ref $cref ne qw| CODE |;
    $code{$name} = $cref;
}

package FakeTimer {
    sub new       { my ( $c, %a ) = @_; bless { %a, 'active' => 1 }, $c }
    sub is_active { $_[0]->{'active'} }
    sub cancel    { $_[0]->{'active'} = 0 }
}

package main;

my ( @sent, @timers, @logs, @unload, @acquire );
$code{'base.logs'}     = sub { push @logs, sprintf $_[1], @_[ 2 .. $#_ ] };
$code{'base.time'}     = sub {time};
$code{'base.cfg_bool'} = sub { $_[0] ? TRUE : FALSE };
$code{'protocol-7.route-send'} = sub { push @sent, $_[0]; TRUE };
$code{'event.add_timer'}
    = sub { my $t = FakeTimer->new( %{ $_[0] } ); push @timers, $t; $t };
$code{'models.gpu_lease.vram_free'} = sub { { 'ok' => FALSE } };

load_module($ARG) for qw|
    models.cmd.gpu-lease-acquire
    models.cmd.gpu-lease-renew
    models.gpu_lease.renew
    models.gpu_lease.handler.tick
    invoke-web.cmd.gpu-lease-yield
    lm-vision.handler.lease_state_reply
    tts.avatar.next_job
    tts.handler.avatar_score_reply
    |;

## 1 : lm-vision waits as a coding claim ##
$data{'models'}{'cfg'}{'gpu_lease'}{'enabled'} = 'yes';
$code{'models.gpu_lease.acquire'} = sub { push @acquire, [@ARG]; FALSE };
{
    local $call = { 'args' => 'lm-vision lm-vision' };
    $code{'models.cmd.gpu-lease-acquire'}->();
}
is( $acquire[-1][0], 'coding', 'lm-vision waits under the coding name' );
is( $acquire[-1][2], TRUE,     'as a task claim [ kept without a task ]' );
ok( !$acquire[-1][3],         'never idle-only' );
ok( !defined $acquire[-1][1], 'no need sent : coding\'s own need stays' );
{
    local $call = { 'args' => 'invoke-web 4096' };
    $code{'models.cmd.gpu-lease-acquire'}->();
}
is( $acquire[-1][0], 'invoke-web', 'other owners unchanged' );
ok( !$acquire[-1][2], 'and no claim' );

my @checked;
$code{'lm-vision.pending.check'}       = sub { push @checked, 1; 1 };
$code{'lm-vision.poll.schedule'}       = sub {1};
$data{'lm-vision'}{'pending_requests'} = [ { 'reply_id' => 'r1' } ];
@sent                                  = ();
$code{'lm-vision.handler.lease_state_reply'}
    ->( { 'data' => "enabled  : yes\nholder   : invoke-web\n" } );
my ($wait) = grep { $ARG->{'command'} eq 'models.gpu-lease-acquire' } @sent;
ok( $wait, 'held by invoke-web with a waiting request : lease wait sent' );
is( $wait->{'call_args'}{'args'}, 'lm-vision', 'as lm-vision' );
ok( scalar @checked, 'pending check still runs' );

for my $case ( [ 'coding', '' ], [ 'invoke-web', ' [ idle-only ]' ] ) {
    @sent = ();
    $code{'lm-vision.handler.lease_state_reply'}
        ->( { 'data' => "holder   : $case->[0]$case->[1]\n" } );
    ok( !( grep { $ARG->{'command'} eq 'models.gpu-lease-acquire' } @sent ),
        "no lease wait when held by $case->[0]$case->[1]" );
}
$data{'lm-vision'}{'pending_requests'} = [];
@sent = ();
$code{'lm-vision.handler.lease_state_reply'}
    ->( { 'data' => "holder   : invoke-web\n" } );
ok( !@sent, 'no request waiting : no lease wait' );

## 2 : an empty-queue holder gives way at once ##
{
    local $call = { 'args' => 'invoke-web invoke-web empty' };
    $data{'models'}{'gpu_lease'}
        = { 'holder' => 'invoke-web', 'touched' => time };
    $code{'models.cmd.gpu-lease-renew'}->();
    ok( defined $data{'models'}{'gpu_lease'}{'empty'}{'invoke-web'},
        'empty flag recorded' );
    local $call = { 'args' => 'invoke-web invoke-web busy' };
    $code{'models.cmd.gpu-lease-renew'}->();
    ok( !defined $data{'models'}{'gpu_lease'}{'empty'}{'invoke-web'},
        'a renew without empty clears it' );
}

sub tick_case {
    my %o   = @ARG;
    my $now = time;
    $data{'models'}{'gpu_lease'} = {
        'holder'     => 'invoke-web',
        'touched'    => $now,
        'granted_at' => $now - 60,
        'waiting' => { 'coding' => { 'at' => $now - 30, 'claim' => TRUE } },
        'interactive' => { 'invoke-web' => $now },
        'fair_owner'  => 'invoke-web',
        'fair_at'     => $now - 10,
        defined $o{'empty'}
        ? ( 'empty' => { 'invoke-web' => $now - $o{'empty'} } )
        : (),
        defined $o{'busy'}
        ? ( 'busy' => { 'invoke-web' => $now - $o{'busy'} } )
        : (),
    };
    delete $data{'models'}{'gpu_lease'}{'last_tick'};
    $code{'models.gpu_lease.handler.tick'}->();
    return $data{'models'}{'gpu_lease'};
}
my $lease = tick_case( 'empty' => 5 );
ok( !defined $lease->{'holder'},
    'empty holder, interactive ui, fair slice : handed over at once' );
is( ( $lease->{'pending'} // {} )->{'requester'}, 'coding', 'to coding' );
ok( ( $lease->{'pending'} // {} )->{'claim'}, 'the grant keeps the claim' );
$lease = tick_case();
is( $lease->{'holder'}, 'invoke-web', 'no empty flag : the holder keeps it' );
$lease = tick_case( 'empty' => 90 );
is( $lease->{'holder'}, 'invoke-web', 'a stale empty flag : kept' );
$lease = tick_case( 'empty' => 5, 'busy' => 3 );
is( $lease->{'holder'}, 'invoke-web', 'empty but busy : kept' );
$data{'models'}{'gpu_lease'}{'keep'} = { 'invoke-web' => 0 };
{
    my $now = time;
    my $l   = $data{'models'}{'gpu_lease'};
    %{$l} = (
        %{$l},
        'holder'  => 'invoke-web',
        'touched' => $now,
        'empty'   => { 'invoke-web' => $now },
        'busy'    => {},
        'waiting' => { 'coding' => { 'at' => $now } },
    );
    delete $l->{'pending'};
    delete $l->{'last_tick'};
    $code{'models.gpu_lease.handler.tick'}->();
    is( $l->{'holder'}, 'invoke-web', 'empty but kept by the user : kept' );
}

## 1 : a vision-only wait expires unless refreshed, coding's own stays ##
delete $code{'models.gpu_lease.acquire'};
load_module('models.gpu_lease.acquire');
$data{'models'}{'gpu_lease'} = {
    'holder'  => 'invoke-web',
    'touched' => time,
    'keep'    => { 'invoke-web' => 0 }
};
{
    local $call = { 'args' => 'lm-vision lm-vision' };
    $code{'models.cmd.gpu-lease-acquire'}->();
}
my $w = $data{'models'}{'gpu_lease'}{'waiting'}{'coding'};
is( $w->{'via'}, 'lm-vision', 'the vision wait is marked' );
ok( $w->{'claim'}, 'as a claim' );
$w->{'refreshed'} = time - 400;
delete $data{'models'}{'gpu_lease'}{'last_tick'};
$code{'models.gpu_lease.handler.tick'}->();
ok( !exists $data{'models'}{'gpu_lease'}{'waiting'}{'coding'},
    'an unrefreshed vision wait is dropped' );
{
    local $call = { 'args' => 'coding coding 9000' };
    $code{'models.cmd.gpu-lease-acquire'}->();
    local $call = { 'args' => 'lm-vision lm-vision' };
    $code{'models.cmd.gpu-lease-acquire'}->();
}
$w = $data{'models'}{'gpu_lease'}{'waiting'}{'coding'};
ok( !$w->{'via'}, 'coding\'s own wait is never marked' );
is( $w->{'need_mb'}, 9000, 'and keeps its need' );
$w->{'at'} = time - 400;
delete $data{'models'}{'gpu_lease'}{'last_tick'};
$code{'models.gpu_lease.handler.tick'}->();
ok( exists $data{'models'}{'gpu_lease'}{'waiting'}{'coding'},
    'coding\'s own wait survives the tick' );

## 2 : a manual yield without a requester releases ##
$code{'invoke-web.gpu_lease.unload'} = sub { push @unload, [@ARG]; TRUE };
$data{'invoke-web'}{'gpu_lease'}{'holder'} = 'invoke-web';
my $grace = FakeTimer->new;
$data{'invoke-web'}{'gpu_lease'}{'grace_timer'} = $grace;
{
    local $call = { 'args' => '' };
    my $r = $code{'invoke-web.cmd.gpu-lease-yield'}->();
    is( $r->{'mode'}, 'true', 'yield by hand answers true' );
}
is_deeply( $unload[-1], [ '', 'release' ], 'and releases' );
ok( !$grace->is_active, 'the release grace timer is cancelled' );
$data{'invoke-web'}{'gpu_lease'}{'holder'} = undef;
@unload = ();
{
    local $call = { 'args' => '' };
    my $r = $code{'invoke-web.cmd.gpu-lease-yield'}->();
    is( $r->{'data'}, 'not holder', 'not the holder : nothing to release' );
}
ok( !@unload, 'no unload without the lease' );
{
    local $call = { 'args' => 'coding' };
    $code{'invoke-web.cmd.gpu-lease-yield'}->();
}
is_deeply( $unload[-1], [ 'coding', 'handover' ], 'a requester : handover' );

## 2 : new work after an empty renew renews at once ##
{

    package FakeDbh2;
    sub new             { my ( $c, @v ) = @_; bless [@v], $c }
    sub selectrow_array { @{ $_[0] } }
}
my @renewed;
my @dbv = ( 0, 2 );
$code{'invoke-web.queue.db'}                = sub { FakeDbh2->new(@dbv) };
$code{'invoke-web.queue.idle-load'}         = sub {TRUE};
$code{'invoke-web.gpu_lease.request'}       = sub {TRUE};
$code{'invoke-web.gpu_lease.handler.renew'} = sub { push @renewed, 1; TRUE };
load_module('invoke-web.gpu_lease.queue_changed');
$data{'invoke-web'}{'gpu_lease'}{'holder'}      = 'invoke-web';
$data{'invoke-web'}{'gpu_lease'}{'renew_empty'} = TRUE;
$code{'invoke-web.gpu_lease.queue_changed'}->();
is( scalar @renewed, 1, 'a render after an empty renew : renewed at once' );
$data{'invoke-web'}{'gpu_lease'}{'renew_empty'} = FALSE;
$code{'invoke-web.gpu_lease.queue_changed'}->();
is( scalar @renewed, 1, 'no empty renew before : no extra renew' );

## 3 : tts renders other zenki while a score waits on the renderer ##
my $cfg = {
    'criteria'      => [qw| face |],
    'max_tries'     => 4,
    'max_rendering' => 1,
    'crit'          => { 'face' => { 'weight' => 1 } }
};
$code{'tts.avatar.cfg'} = sub {$cfg};
my $rec = sub {
    my $state = shift;
    { 'cand' => { 'c1' => { 'state' => $state, 'a' => {} } } };
};
$data{'tts'}{'avatar'}{'rec'}
    = { 'calc' => $rec->('rendered'), 'cube' => $rec->('queued') };
my $job = $code{'tts.avatar.next_job'}->();
is_deeply( [ @{$job}{qw| kind zenka |} ],
    [qw| score calc |], 'nothing blocked : the active zenka scores first' );

my ( @saved, @retried, @sched );
$code{'tts.avatar.record.load'}
    = sub { $data{'tts'}{'avatar'}{'rec'}{ $_[0] } };
$code{'tts.avatar.record.save'}   = sub { push @saved, $_[0] };
$code{'tts.avatar.rank'}          = sub {1};
$code{'tts.avatar.retry'}         = sub { push @retried, $_[0]; TRUE };
$code{'tts.avatar.schedule'}      = sub { push @sched,   $_[0] };
$code{'tts.avatar.assert_prompt'} = sub {undef};
$code{'tts.avatar.answer'}        = sub { ( 'true', 'ok' ) };
$code{'base.reply.mode_text'}
    = sub { ( $_[0]->{'mode'} // '', $_[0]->{'data'} // '' ) };
$data{'tts'}{'avatar'}{'inflight'} = {
    'kind'  => 'score',
    'zenka' => 'calc',
    'cid'   => 'c1',
    'crit'  => 'face'
};
$code{'tts.handler.avatar_score_reply'}->(
    {   'mode' => 'size',
        'data' => 'unknown : gpu busy [ lease held by invoke-web ]'
    },
    'calc c1 face'
);
ok( !@retried, 'gpu busy : no try counted' );
ok( !defined $data{'tts'}{'avatar'}{'inflight'}, 'inflight cleared' );
is( $data{'tts'}{'avatar'}{'score_blocked'}{'holder'},
    'invoke-web', 'blocked by the renderer noted' );
is(
    (   $data{'tts'}{'avatar'}{'rec'}{'calc'}{'cand'}{'c1'}{'a'}{'face'}
            {'tries'} // 0
    ),
    0,
    'tries untouched'
);
$job = $code{'tts.avatar.next_job'}->();
is_deeply( [ @{$job}{qw| kind zenka |} ],
    [qw| render cube |],
    'a score blocked by the renderer : another zenka renders' );

$data{'tts'}{'avatar'}{'rec'}{'cube'}{'cand'}{'c1'}{'state'} = 'rendering';
$job = $code{'tts.avatar.next_job'}->();
ok( !defined $job, 'its render runs : nothing else meanwhile' );
$data{'tts'}{'avatar'}{'rec'}{'cube'}{'cand'}{'c1'}{'state'} = 'queued';

$data{'tts'}{'avatar'}{'score_blocked'}
    = { 'at' => time, 'holder' => 'coding' };
$job = $code{'tts.avatar.next_job'}->();
is( $job->{'zenka'}, 'calc', 'blocked by another holder : order unchanged' );

$data{'tts'}{'avatar'}{'score_blocked'}
    = { 'at' => time - 900, 'holder' => 'invoke-web' };
$job = $code{'tts.avatar.next_job'}->();
is( $job->{'zenka'}, 'calc', 'an old block ages out' );
ok( !defined $data{'tts'}{'avatar'}{'score_blocked'}, 'and is dropped' );

$data{'tts'}{'avatar'}{'score_blocked'}
    = { 'at' => time, 'holder' => 'invoke-web' };
$code{'tts.handler.avatar_score_reply'}
    ->( { 'mode' => 'size', 'data' => 'TRUE' }, 'calc c1 face' );
ok( !defined $data{'tts'}{'avatar'}{'score_blocked'},
    'a real answer clears the block' );
is( $data{'tts'}{'avatar'}{'rec'}{'calc'}{'cand'}{'c1'}{'a'}{'face'}
        {'answer'},
    'true', 'and records the answer'
);

done_testing();

#,,,,,...,,.,,.,,,,.,,..,,.,.,.,,,..,,.,,,,,,,..,,...,...,.,,,..,,,,.,,.,,..,,
#UHVOXN7NP4SPW7P3J5UIBHL77Z2WR7N642CAUKXO6QGOY2JY7DGKTBDAIJOLMIHLRGKFNQ3GY7QYU
#\\\|VSHELSO6L3ZT5WWQXHNQTL3IF652ZLWE7KTUEEKRSFYZVWQ2QID \ / AMOS7 \ YOURUM ::
#\[7]PWG4YXK4E7BZKT4TSXPIMAV2G4DY3EXMGPCV2BNOOYV56V6PCQBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
