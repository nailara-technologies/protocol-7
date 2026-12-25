#!/usr/bin/env perl

## a command routed to a stopped on-demand zenka waits in the cube queue   ##
## and replays once the zenka is online : the replay carries the aliased   ##
## arguments [ '<caller> kind:zenka' of source_zenka_kind ] exactly like a ##
## live route, not the pre-alias arguments                                 ##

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
    sub new    { bless {}, shift }
    sub cancel { }
}

package main;

my @start_requests;
$code{'base.log'}                       = sub { };
$code{'base.logs'}                      = sub { };
$code{'base.s_warn'}                    = sub { };
$code{'base.ntime'}                     = sub {1};
$code{'event.add_timer'}                = sub { FakeTimer->new };
$code{'base.zenki.ondemand_registered'} = sub { $_[0] eq 'invoke' ? 1 : 0 };
$code{'protocol-7.command.send.local'}  = sub { push @start_requests, shift };
$code{'base.route.add'} = sub { { 'target' => { 'cmd_id' => 77 } } };

load_module($ARG) for qw|
    base.regex
    base.handler.command.route_to_target
    base.zenki.ondemand.handler.startup_reply
    |;

$data{'regex'}{'base'} = $code{'base.regex'}->();
$data{'zenki'}{'virtual'}
    = { 1 => { 'name' => 'invoke', 'type' => 'ondemand', 'queue' => [] } };
$data{'user'}{'v7-zenki'}{'session'} = { 200 => 1 };
$data{'session'}{100}
    = { 'mode' => 'client', 'buffer' => { 'output' => '' } };
$data{'session'}{300}
    = { 'mode' => 'client', 'buffer' => { 'output' => '' } };

## base.handler.command has applied the alias : call_args holds the prefix ##
my $output = '';
my $rc     = $code{'base.handler.command.route_to_target'}->(
    {   'session'      => $data{'session'}{100},
        'id'           => 100,
        'user'         => 'tts',
        'cmd'          => 'invoke.generate',
        'cmd_id'       => 42,
        'cmd_id_str'   => '(42)',
        'cmd_usr_str'  => 'invoke.generate',
        'call_args'    => { 'args' => 'tts kind:zenka prompt=a cat' },
        'args_orig'    => 'prompt=a cat',
        'command_mode' => 1,
        'output'       => \$output
    }
);
is( $rc, 0, 'queued command completes on the caller side' );
is( scalar @start_requests, 1, 'on-demand start requested once' );
is( $data{'zenki'}{'virtual'}{1}{'queue'}[0]{'cmd_args'},
    'tts kind:zenka prompt=a cat',
    'queue stores the aliased arguments'
);

## invoke comes online : the queue replays to its session ##
$code{'base.zenki.ondemand.handler.startup_reply'}->(
    {   'params'    => { 'v_id' => 1 },
        'cmd'       => 'TRUE',
        'call_args' => { 'args' => q|zenka 'invoke' is online [300]| }
    }
);
is( $data{'session'}{300}{'buffer'}{'output'},
    "(77)generate tts kind:zenka prompt=a cat\n",
    'replayed command carries the cube caller prefix'
);
is( scalar @{ $data{'zenki'}{'virtual'}{1}{'queue'} }, 0, 'queue drained' );

done_testing();

#,,,,,..,,.,.,...,,..,,..,,.,,,..,.,,,,.,,,,,,..,,...,...,...,..,,.,,,,..,...,
#YSKRX3GOW4XBNCCZIRQCNJVXPVDH5EIHHFIDTJUA4OEUH3YY2MUEGZLL6VT3HNUC5VAY7E5OBOQXG
#\\\|2ZOD5JIW33BGEFFQIIIHWMS7VXHVI23X3Q32CKIJQ6TD5L3M66B \ / AMOS7 \ YOURUM ::
#\[7]KIAVHKDJIROEBL3TQM3CHBTYJM2V6FG5DX6L6XL2CXNP4AX3PQAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
