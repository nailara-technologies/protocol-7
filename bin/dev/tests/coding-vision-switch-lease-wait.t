#!/usr/bin/env perl

## an auto model switch waits for its gpu lease grant instead of falling to ##
## cpu, the grant counts as gpu work while it waits, and spawn_smart never  ##
## kills a running cpu server for a model that cannot fit                   ##
## [ 2026-12-25 vision switch : cpu server killed, grant released ]         ##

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
    sub data      { $_[0]->{'data'} }
}

package FakeEvent {
    sub new { bless { 't' => $_[1] }, $_[0] }
    sub w   { $_[0]->{'t'} }
}

package main;

my ( @sent, @timers, @logs, @done, @fit_args, @spawned, @status );
my $gate = FALSE;
my $fits = FALSE;
$code{'base.logs'}     = sub { push @logs, sprintf $_[1], @_[ 2 .. $#_ ] };
$code{'base.log'}      = sub {1};
$code{'base.time'}     = sub {time};
$code{'base.cfg_bool'} = sub { $_[0] ? TRUE : FALSE };
$code{'protocol-7.route-send'} = sub { push @sent, $_[0]; TRUE };
$code{'event.add_timer'}
    = sub { my $t = FakeTimer->new( %{ $_[0] } ); push @timers, $t; $t };
$code{'base.interval.next'}                   = sub {455};
$code{'coding.gpu_lease.gate'}                = sub {$gate};
$code{'coding.handler.done_stub'}             = sub { push @done, $_[0] };
$code{'coding.helper.resolve_model_checksum'} = sub {
    { 'matched_entry' => { 'size_gb' => 8, 'amos' => 'AAAAAAA:BBBBBBB' } };
};
$code{'coding.helper.check_resource_fit'} = sub {
    push @fit_args, $_[0];
    { 'fits' => $fits, 'free_mb' => 5774, 'required_mb' => 9214 };
};
$code{'coding.model_status.record'} = sub { push @status, $_[0] };
$code{ 'coding.helper.comp' . 'lete_pending_switch' }
    = sub { push @spawned, 'complete'; TRUE };
$code{'coding.gpu_lease.handler.renew'} = sub {TRUE};
$code{ 'coding.async_spawn' . '_inference_servers' }
    = sub { push @spawned, 'default'; TRUE };
$code{'coding.async.backend_dispatch_next'} = sub {TRUE};
$code{'base.waitpid'}                       = sub { waitpid( $_[0], 0 ) };

load_module($ARG) for qw|
    coding.handler.spawn_smart
    coding.helper.switch_lease_wait
    coding.helper.switch_lease_wait_end
    coding.handler.switch_lease_wait_expire
    coding.gpu_lease.has_work
    coding.cmd.gpu-lease-granted
    |;

$data{'models'}{'cfg'}{'gpu_lease'}{'enabled'}   = 'yes';
$data{'inference'}{'backend'}{'gpu'}{'model_id'} = 'AAAAAAA:BBBBBBB';
$data{'inference'}{'backend'}{'cpu'}{'model_id'} = 'AAAAAAA:BBBBBBB';
my $on_done
    = { 'handler' => 'coding.handler.done_stub', 'params' => { 'x' => 1 } };

## lease pending : an auto switch parks, never fails to cpu ##
my $r = $code{'coding.handler.spawn_smart'}->(
    {   'backend'    => 'gpu',
        'force'      => 1,
        'lease_wait' => TRUE,
        'on_done'    => $on_done
    }
);
is( $r, TRUE, 'parked switch answers TRUE' );
ok( !@done, 'no on_done : no cpu fallback while the lease is pending' );
ok( ref $data{'coding'}{'gpu_lease'}{'switch_wait'} eq 'HASH',
    'switch parked' );
is( $code{'coding.gpu_lease.has_work'}->(),
    TRUE, 'a parked switch is gpu work' );

## without lease_wait or with models unreachable : as before ##
@done = ();
$code{'coding.handler.spawn_smart'}
    ->( { 'backend' => 'gpu', 'force' => 1, 'on_done' => $on_done } );
is( $done[-1]{'spawn_result'}, FALSE, 'a plain spawn still fails at once' );
$data{'coding'}{'gpu_lease'}{'unavailable'} = TRUE;
my $parked = $data{'coding'}{'gpu_lease'}{'switch_wait'};
$code{'coding.handler.spawn_smart'}->(
    {   'backend'    => 'gpu',
        'force'      => 1,
        'lease_wait' => TRUE,
        'on_done'    => $on_done
    }
);
is( $data{'coding'}{'gpu_lease'}{'switch_wait'},
    $parked, 'models unreachable : no park, the cpu fallback stays' );
$data{'coding'}{'gpu_lease'}{'unavailable'} = FALSE;

## the grant resumes the parked switch, no second default spawn ##
@done    = ();
@spawned = ();
$gate    = TRUE;
local $call = { 'args' => '45' };
$code{'coding.cmd.gpu-lease-granted'}->();
ok( !( grep {m|without gpu work|} @logs ), 'the grant is not released' );
is( $data{'coding'}{'gpu_lease'}{'holder'},
    'coding', 'coding holds the lease' );
ok( !defined $data{'coding'}{'gpu_lease'}{'switch_wait'}, 'park cleared' );
ok( !$parked->{'timer'}->is_active, 'its expiry timer cancelled' );
is_deeply( \@spawned, ['complete'],
    'the parked spawn ran, no default spawn' );

## expiry : on_done FALSE [ the old fallback ], a stale timer does nothing ##
$gate                                  = FALSE;
$data{'coding'}{'gpu_lease'}{'holder'} = undef;
@done                                  = ();
$code{'coding.handler.spawn_smart'}->(
    {   'backend'    => 'gpu',
        'force'      => 1,
        'lease_wait' => TRUE,
        'on_done'    => $on_done
    }
);
my $p2 = $data{'coding'}{'gpu_lease'}{'switch_wait'};
$code{'coding.handler.switch_lease_wait_expire'}
    ->( FakeEvent->new( FakeTimer->new( 'data' => { 'id' => 'other' } ) ) );
ok( defined $data{'coding'}{'gpu_lease'}{'switch_wait'},
    'a stale timer is ignored' );
$code{'coding.handler.switch_lease_wait_expire'}
    ->( FakeEvent->new( $p2->{'timer'} ) );
ok( defined $data{'coding'}{'gpu_lease'}{'switch_wait'},
    'request still pending in models : the wait goes on'
);
ok( !@done, 'no fallback yet' );
$p2->{'at'} = time - 2000;
$code{'coding.handler.switch_lease_wait_expire'}
    ->( FakeEvent->new( $p2->{'timer'} ) );
ok( !defined $data{'coding'}{'gpu_lease'}{'switch_wait'},
    'expired park cleared' );
is( $done[-1]{'spawn_result'}, FALSE, 'expiry : on_done FALSE' );
is( $done[-1]{'x'},            1,     'with its params' );

## a repeated switch replaces the park silently : no fallback for the old ##
@done = ();
$code{'coding.handler.spawn_smart'}->(
    {   'backend'    => 'gpu',
        'force'      => 1,
        'lease_wait' => TRUE,
        'on_done'    => $on_done
    }
);
$code{'coding.handler.spawn_smart'}->(
    {   'backend'    => 'gpu',
        'force'      => 1,
        'lease_wait' => TRUE,
        'on_done'    => $on_done
    }
);
ok( !@done, 'replaced park : no on_done, no cpu fallback' );
$data{'coding'}{'gpu_lease'}{'unavailable'} = TRUE;
$code{'coding.handler.switch_lease_wait_expire'}->(
    FakeEvent->new( $data{'coding'}{'gpu_lease'}{'switch_wait'}{'timer'} ) );
is( $done[-1]{'spawn_result'},
    FALSE, 'models unreachable at expiry : fallback' );
$data{'coding'}{'gpu_lease'}{'unavailable'} = FALSE;

## cpu : memory checked before the kill, a running server is kept ##
my $child = fork // die;
if ( !$child ) { sleep 30; exit 0 }
$data{'coding'}{'inference_servers'}{'cpu'}
    = { 'pid' => $child, 'status' => 'ready' };
@done     = ();
@fit_args = ();
@spawned  = ();
$fits     = FALSE;
$r        = $code{'coding.handler.spawn_smart'}
    ->( { 'backend' => 'cpu', 'force' => 1, 'on_done' => $on_done } );
is( $r, FALSE, 'cannot fit : spawn refused' );
ok( kill( 0, $child ), 'the running cpu server is alive' );
my $expect = 0;

if ( open my $fh, '<', "/proc/$child/status" ) {
    while (<$fh>) {
        $expect += int( $1 / 1024 ) if m{^Rss(?:Anon|Shmem):\s+(\d+)};
    }
}
is( $fit_args[0]{'reclaim_mb'},
    $expect, 'given back : RssAnon + RssShmem only, never RssFile' );
is( $done[-1]{'spawn_result'}, FALSE,                   'on_done FALSE' );
is( $status[-1]{'status'},     'resource-insufficient', 'status recorded' );
ok( !@spawned, 'no completion started' );

$fits = TRUE;
$code{'coding.handler.spawn_smart'}->( { 'backend' => 'cpu', 'force' => 1 } );
ok( !kill( 0, $child ) || waitpid( $child, 0 ) == $child,
    'fits : the old server is replaced' );
kill 'KILL', $child;

## gpu : a live server is kept when the new model cannot fit ##
my $gchild = fork // die;
if ( !$gchild ) { sleep 30; exit 0 }
$gate     = TRUE;
$fits     = FALSE;
@fit_args = ();
@done     = ();
$data{'coding'}{'inference_servers'}{'gpu'}
    = { 'pid' => $gchild, 'status' => 'ready', 'model' => 'CCCCCCC:DDDDDDD' };
$r = $code{'coding.handler.spawn_smart'}
    ->( { 'backend' => 'gpu', 'force' => 1, 'on_done' => $on_done } );
is( $r, FALSE, 'gpu cannot fit : refused' );
ok( kill( 0, $gchild ), 'the running gpu server is alive' );
is( $fit_args[0]{'reclaim_mb'}, 8192, 'its model size counts as given back' );
kill 'KILL', $gchild;
waitpid $gchild, 0;

## the real auto fallback : a refused cpu spawn restores the labels ##
load_module($ARG) for qw| coding.handler.switch_model_auto_gpu_done
    coding.handler.switch_model_spawn_done |;
my $cchild = fork // die;
if ( !$cchild ) { sleep 30; exit 0 }
$data{'coding'}{'inference_servers'}{'cpu'}
    = { 'pid' => $cchild, 'status' => 'ready' };
$data{'inference'}{'backend'}{'cpu'}{'model_id'} = 'OLDOLDO:LDOLDOL';
$data{'inference'}{'model'} = {
    'path'        => '/old',
    'amos_id'     => 'OLDOLDO:LDOLDOL',
    'mmproj_path' => ''
};
$data{'coding'}{'switch_model_active'} = TRUE;
$fits = FALSE;
$code{ 'coding.handler.switc' . 'h_model_auto_gpu_done' }->(
    {   'spawn_result' => FALSE,
        'checksum'     => 'AAAAAAA:BBBBBBB',
        'model_path'   => '/new',
        'mmproj_path'  => '/new.mmproj'
    }
);
ok( kill( 0, $cchild ), 'auto fallback that cannot fit : cpu server alive' );
is( $data{'inference'}{'backend'}{'cpu'}{'model_id'},
    'OLDOLDO:LDOLDOL', 'cpu label restored' );
is( $data{'inference'}{'model'}{'path'}, '/old', 'model path restored' );
ok( !$data{'coding'}{'switch_model_active'}, 'switch marker cleared' );
kill 'KILL', $cchild;
waitpid $cchild, 0;

## check_resource_fit : reclaim_mb adds to free cpu memory ##
delete $code{'coding.helper.check_resource_fit'};
load_module('coding.helper.check_resource_fit');
my $base = $code{ 'coding.helper.check_resou' . 'rce_fit' }
    ->( { 'backend' => 'cpu', 'size_gb' => 1 } );
my $more = $code{'coding.helper.check_resource_fit'}
    ->( { 'backend' => 'cpu', 'size_gb' => 1, 'reclaim_mb' => 4096 } );
is( $more->{'free_mb'} - $base->{'free_mb'}, 4096, 'reclaim counted' )
    or diag "base $base->{'free_mb'} more $more->{'free_mb'}";

done_testing();

#,,..,,..,.,.,...,...,...,,.,,,.,,,,,,,,.,...,..,,...,...,..,,,,,,,.,,,..,,.,,
#JU5QYYPSXWRL4JUFX6Y5ZA3G773NNLKQT4XNCMDR2UC57X46JJGATTRUBOEGKRYWFTI2ILXB2J6WA
#\\\|LNBH6LKGE3E2ODT7TKKRCWFTVUBBOH5ZTRMK2TOFQRIVUVJYKTP \ / AMOS7 \ YOURUM ::
#\[7]EMIVEVN2KS72VSHLNEJXP3CKFVIWLMXPIVCXRRHTME76PZMXFCCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
