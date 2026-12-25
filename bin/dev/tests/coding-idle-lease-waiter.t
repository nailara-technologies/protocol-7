#!/usr/bin/env perl

## coding renews its gpu lease empty after a short grace without gpu work : ##
## models hands it to a waiter at once, nobody waiting keeps the server     ##
## warm until the 13 minute idle release, a burst grows the grace instead   ##
## of handing the gpu back and forth                                        ##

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

my ( @sent, @logs, @graces );
my $now      = 1000000;
my $has_work = FALSE;
my $released = 0;
$code{'base.logs'}     = sub { push @logs, sprintf $_[1], @_[ 2 .. $#_ ] };
$code{'base.ntime'}    = sub {$now};
$code{'base.time'}     = sub {time};
$code{'base.cfg_bool'} = sub { $_[0] ? TRUE : FALSE };
$code{'base.ntime.delta_seconds'}      = sub { $now - $_[0] };
$code{'protocol-7.route-send'}         = sub { push @sent, $_[0]; TRUE };
$code{'event.add_timer'}               = sub { FakeTimer->new( %{ $_[0] } ) };
$code{'coding.gpu_lease.has_work'}     = sub {$has_work};
$code{'coding.gpu_lease.idle_release'} = sub { $released++; TRUE };
$code{'base.interval.next'}            = sub {
    my $a = shift;
    push @graces, $a;
    my $s = $a->{'state'};
    $s->{'last'}
        = ( $a->{'reset'} or not $s->{'last'} ) ? 34 : $s->{'last'} * 1.6;
    return $s->{'last'};
};

load_module($ARG) for qw|
    coding.gpu_lease.handler.renew
    models.gpu_lease.renew
    models.cmd.gpu-lease-renew
    |;

my $lease = $data{'coding'}{'gpu_lease'} = { 'holder' => 'coding' };

sub renew_args {
    $code{'coding.gpu_lease.handler.renew'}->();
    return $sent[-1]->{'call_args'}->{'args'};
}

## gpu work queued : a plain renew, no grace ##
$has_work = TRUE;
is( renew_args(), 'coding', 'gpu work renews without a flag' );
ok( !@graces, 'no grace asked while gpu work exists' );

## idle inside the grace : still plain ##
$has_work = FALSE;
is( renew_args(),          'coding', 'first idle renew is plain' );
is( $graces[-1]->{'type'}, 'coding-gpu-lease-grace', 'grace type asked' );
ok( $graces[-1]->{'reset'}, 'first stretch starts the grace short' );
$now += 20;
is( renew_args(),   'coding', 'inside the grace still plain' );
is( scalar @graces, 1,        'one grace per idle stretch' );

## grace passed : empty ##
$now += 20;
is( renew_args(), 'coding empty', 'after the grace the renew says empty' );
ok( !$released, 'no release : the server stays warm without a waiter' );

## new work clears the stretch, the next one inside the calm window grows ##
$has_work = TRUE;
is( renew_args(), 'coding', 'new gpu work drops the empty flag' );
$has_work = FALSE;
$now += 30;
renew_args();
ok( !$graces[-1]->{'reset'}, 'a stretch soon after an empty renew grows' );
$now += 40;
is( renew_args(), 'coding', 'grown grace [ 54 s ] still holds at 40 s' );
$now += 20;
is( renew_args(), 'coding empty', 'and gives way after it' );

## after a calm stretch the grace starts short again ##
$has_work = TRUE;
renew_args();
$now += 14 * 60;
$has_work = FALSE;
renew_args();
ok( $graces[-1]->{'reset'}, 'a calm stretch resets the grace' );

## the 13 minute idle release stays ##
$now += 13 * 60;
renew_args();
is( $released, 1, 'idle release after 13 minutes' );

## models records the empty flag from coding ##
$data{'models'}{'gpu_lease'} = { 'holder' => 'coding', 'touched' => $now };
local $call = { 'args' => 'coding coding empty' };
is( $code{'models.cmd.gpu-lease-renew'}->()->{'mode'}, 'true',
    'renew taken' );
ok( defined $data{'models'}{'gpu_lease'}{'empty'}{'coding'},
    'empty recorded' );
local $call = { 'args' => 'coding coding' };
$code{'models.cmd.gpu-lease-renew'}->();
ok( !defined $data{'models'}{'gpu_lease'}{'empty'}{'coding'},
    'a plain renew clears it' );

## models tick : coding came in by a fair handover, its slice blocks the ##
## priority invoke-web -- only an empty renew gives way [ 2026-12-25 ]   ##
load_module('models.gpu_lease.handler.tick');
$data{'models'}{'cfg'}{'gpu_lease'}{'enabled'} = 'yes';
$code{'models.gpu_lease.vram_free'}            = sub { { 'ok' => FALSE } };
$code{'base.time'}                             = sub {time};
for my $empty ( TRUE, FALSE ) {
    my $t = time;
    $data{'models'}{'gpu_lease'} = {
        'holder'     => 'coding',
        'touched'    => $t,
        'granted_at' => $t - 60,
        'fair_owner' => 'coding',
        'fair_at'    => $t - 60,
        'waiting'    => { 'invoke-web' => { 'at' => $t - 20 } },
        $empty ? ( 'empty' => { 'coding' => $t } ) : (),
    };
    @sent = ();
    $code{'models.gpu_lease.handler.tick'}->();
    my $l = $data{'models'}{'gpu_lease'};
    if ($empty) {
        is( ( $l->{'pending'} // {} )->{'requester'},
            'invoke-web', 'an empty coding gives way to the waiter at once' );
    } else {
        is( $l->{'holder'}, 'coding',
            'a coding with work keeps its fair slice' );
    }
}

done_testing();

#,,,.,.,.,,,,,,,,,,.,,.,.,.,.,,..,.,.,,,.,,.,,..,,...,...,.,.,.,.,...,,..,,..,
#YNKBGMASH4ZULXNEHPMI6UPSBIGWIGSWG57UNQDSRY5TGIFTO56UJKIB23RWAUW4IQJ4MPC2V3Q6K
#\\\|ZAVMDGUSI2NZ3H4VHWB4PE6V5BHP2EABX2P6BBRZU6QKLHMXCKT \ / AMOS7 \ YOURUM ::
#\[7]TXOV32HOOC3P2TMQ37CCFRQWSU2XRIG6HUINIOZD7TZPYMUIZEAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
