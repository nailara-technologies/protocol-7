#!/usr/bin/env perl

## invoke-web keeps the gpu lease while an item renders or invoke.ai     ##
## answers late [ cold model load ] : the renew says busy, models blocks ##
## the fair handover for a busy holder and accepts a late renew from the ##
## holder                                                                ##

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

package FakeDbh {
    sub new             { my ( $c, $n ) = @_; bless { 'n' => $n }, $c }
    sub selectrow_array { ( $_[0]->{'n'}, 0 ) }
}

package main;

my ( @sent, @timers, @logs );
my $in_progress = 0;
$code{'base.logs'}     = sub { push @logs, sprintf $_[1], @_[ 2 .. $#_ ] };
$code{'base.time'}     = sub {time};
$code{'base.cfg_bool'} = sub { $_[0] ? TRUE : FALSE };
$code{'protocol-7.route-send'} = sub { push @sent, $_[0]; TRUE };
$code{'event.add_timer'}
    = sub { my $t = FakeTimer->new( %{ $_[0] } ); push @timers, $t; $t };
$code{'invoke-web.recover.lease_state'}   = sub {'live'};
$code{'invoke-web.gpu_lease.interactive'} = sub {FALSE};
$code{'invoke-web.queue.db'}        = sub { FakeDbh->new($in_progress) };
$code{'invoke-web.queue.idle-load'} = sub {TRUE};
$code{'invoke-web.gpu_lease.queue_changed'} = sub {TRUE};
$code{'invoke-web.api_async'}               = sub {TRUE};

load_module($ARG) for qw|
    invoke-web.gpu_lease.handler.renew
    invoke-web.gpu_lease.handler.processor_poll
    invoke-web.gpu_lease.handler.processor_reply
    models.gpu_lease.renew
    models.cmd.gpu-lease-renew
    |;

## invoke-web : renew flags ##
$data{'invoke-web'}{'gpu_lease'}{'holder'} = 'invoke-web';
$code{'invoke-web.gpu_lease.handler.renew'}->();
is( $sent[-1]->{'call_args'}->{'args'},
    'invoke-web empty',
    'idle holder renews empty, without busy'
);

$in_progress = 1;
$code{'invoke-web.gpu_lease.handler.renew'}->();
is( $sent[-1]->{'call_args'}->{'args'},
    'invoke-web busy',
    'an in_progress item renews busy'
);
is( scalar( grep { $ARG->is_active } @timers ), 1, 'one renew chain only' );

$in_progress                                        = 0;
$data{'invoke-web'}{'gpu_lease'}{'status_inflight'} = TRUE;
$data{'invoke-web'}{'gpu_lease'}{'status_sent_at'}  = time;
$code{'invoke-web.gpu_lease.handler.renew'}->();
is( $sent[-1]->{'call_args'}->{'args'},
    'invoke-web empty',
    'a fresh status request on an idle queue is not busy'
);
$data{'invoke-web'}{'gpu_lease'}{'status_sent_at'} = time - 20;
$code{'invoke-web.gpu_lease.handler.renew'}->();
is( $sent[-1]->{'call_args'}->{'args'},
    'invoke-web busy',
    'an unanswered status renews busy'
);
$data{'invoke-web'}{'gpu_lease'}{'status_inflight'} = FALSE;

## a status timeout is busy, never idle ##
$data{'models'}{'cfg'}{'gpu_lease'}{'enabled'} = 'yes';
$data{'invoke-web'}{'status'} = 'running';
delete $data{'invoke-web'}{'gpu_lease'}{'busy_at'};
$code{'invoke-web.gpu_lease.handler.processor_reply'}
    ->( { 'ok' => FALSE, 'data' => '500 read timeout' } );
ok( defined $data{'invoke-web'}{'gpu_lease'}{'busy_at'},
    'a status timeout marks busy' );
$code{'invoke-web.gpu_lease.handler.renew'}->();
is( $sent[-1]->{'call_args'}->{'args'},
    'invoke-web busy',
    'renew after a status timeout says busy'
);

## processor_poll restarts a chain whose timer never fires ##
@logs = ();
$data{'invoke-web'}{'gpu_lease'}{'renew_sent_at'} = time - 120;
my $count = @sent;
$code{'invoke-web.gpu_lease.handler.processor_poll'}->();
ok( ( grep {m|chain lost \[ no renew sent in time \]|} @logs ),
    'a silent renew chain is detected' );
ok(
    (   grep { ( $ARG->{'command'} // '' ) eq 'models.gpu-lease-renew' }
            @sent[ $count .. $#sent ]
    ),
    'and renewed at once'
);

## models : a late renew from the holder still counts ##
$data{'models'}{'gpu_lease'}
    = { 'holder' => 'invoke-web', 'touched' => time - 120 };
local $call = { 'args' => 'invoke-web invoke-web busy' };
my $reply = $code{'models.cmd.gpu-lease-renew'}->();
is( $reply->{'mode'}, 'true', 'a late renew from the holder is accepted' );
ok( time - $data{'models'}{'gpu_lease'}{'touched'} < 5, 'touched moved' );
ok( defined $data{'models'}{'gpu_lease'}{'busy'}{'invoke-web'},
    'busy flag recorded' );

local $call = { 'args' => 'coding coding' };
$reply = $code{'models.cmd.gpu-lease-renew'}->();
is( $reply->{'data'}, 'not holder', 'another zenka is refused' );

## models tick : a busy holder keeps the lease past the fair handover ##
load_module('models.gpu_lease.handler.tick');
$code{'models.gpu_lease.vram_free'} = sub { { 'ok' => FALSE } };

sub tick_case {
    my $busy_age = shift;
    my $now      = time;
    $data{'models'}{'gpu_lease'} = {
        'holder'      => 'invoke-web',
        'touched'     => $now,
        'granted_at'  => $now - 900,
        'waiting'     => { 'coding' => { 'at' => $now - 900 } },
        'fair_notice' => { 'for'    => 'coding', 'at' => $now - 80 },
        defined $busy_age
        ? ( 'busy' => { 'invoke-web' => $now - $busy_age } )
        : (),
    };
    delete $data{'models'}{'gpu_lease'}{'last_tick'};
    @sent = ();
    $code{'models.gpu_lease.handler.tick'}->();
    return $data{'models'}{'gpu_lease'};
}
my $lease = tick_case(3);
is( $lease->{'holder'}, 'invoke-web', 'a fresh busy holder keeps the lease' );
ok( !ref $lease->{'pending'}, 'no handover pending while busy' );
for my $age ( 60, undef ) {
    $lease = tick_case($age);
    ok( !defined $lease->{'holder'},
        sprintf 'busy %s : the fair handover runs',
        $age // 'absent'
    );
    is( ( $lease->{'pending'} // {} )->{'requester'},
        'coding', 'coding is the requester' );
}

done_testing();

#,,,.,,..,.,,,.,,,,.,,,,.,,..,,.,,,,.,,.,,,.,,..,,...,...,.,,,.,.,..,,..,,.,.,
#KEXC5JDH25A3M7XSOYC5AYEGNAX44FJ24P3CWLBT7CJXUXQKECKK5WJPPKVMPTB6LOR6YXWEPYZ4I
#\\\|SOX5LVMFM6S6NUZEBEQVJ7HXVBCG7HRHBSE65VYMKCFKLB45YH2 \ / AMOS7 \ YOURUM ::
#\[7]EJ6SSJH7ZK3KZPQSNCYYCBPDO56TMNR66PLO4VBLLWTCOOPPN4CA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
