#!/usr/bin/env perl

## a menu hue set that settings never confirmed stays pending, is sent ##
## before the re-read, and a settings read never overwrites it         ##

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

my $ntime = 100;
my ( @sent, %local );
$code{'base.ntime'}            = sub { return ++$ntime };
$code{'base.logs'}             = sub { return TRUE };
$code{'protocol-7.route-send'} = sub { push @sent, shift; return TRUE };

## local fallback stub : the file store of protocol-7-menu.hue-settings ##
$code{'protocol-7-menu.hue-settings'} = sub {
    my ( $op, @args ) = @ARG;
    return 'taeki'  if $op eq qw| resolve-user |;
    return $args[1] if $op eq qw| normalize |;
    if ( $op eq qw| set | ) {
        $local{ $args[1] } = $args[2];
        return {
            'user'      => 'taeki',
            'hue'       => $local{'hue'} // 0,
            's'         => $local{'s'}   // 0,
            'intensity' => 0
        };
    }
    if ( $op eq qw| apply | ) {
        @local{qw| hue s |} = @args[ 1, 2 ];
        return TRUE;
    }
    return undef;
};
$code{'protocol-7-menu.hue-color'} = sub { return $_[1] };

load_module($ARG)
    for qw| protocol-7-menu.hue-pending protocol-7-menu.cmd.hue-set
    protocol-7-menu.handler.hue-pending-reply protocol-7-menu.style.update
    protocol-7-menu.style.state |;

## settings active, the set call is lost [ settings started on demand ] ##
$data{'protocol-7-menu'}{'style'}{'settings-active'} = TRUE;
$data{'protocol-7-menu'}{'style'}{'values'}          = {
    'user'      => 'taeki',
    'scale'     => 1,
    'hue'       => 60,
    's'         => 0,
    'intensity' => 0
};
local $call = { 'args' => 'hue 77', 'session_id' => 1 };
my $reply = $code{'protocol-7-menu.cmd.hue-set'}->();
is( $reply->{'mode'}, 'true', 'hue-set replies true' );
ok( !defined $local{'hue'}, 'active set leaves the fallback mirror alone' );
is( scalar @sent,        1,              'one settings.set sent' );
is( $sent[0]{'command'}, 'settings.set', 'it is settings.set' );
like( $sent[0]{'call_args'}{'args'}, qr/display\.hue 77/, 'with 77' );
is( $code{'protocol-7-menu.hue-pending'}->('list')->{'values'}{'hue'},
    77, '77 pending, no reply came' );

## restart notice : settings re-read gives 60, the pending 77 wins ##
my $changed = $code{'protocol-7-menu.style.update'}
    ->( { 'user' => 'taeki', 'hue' => 60, 's' => 0, 'scale' => 1 }, TRUE );
is( $code{'protocol-7-menu.hue-pending'}->('list')->{'values'}{'hue'},
    77, 're-read of 60 does not drop the pending 77' );
ok( !defined $local{'hue'}, 'mirror not rewritten by the filtered read' );

## flush before the re-read sends it again, a TRUE reply confirms ##
@sent = ();
is( $code{'protocol-7-menu.hue-pending'}->('flush'), 1, 'flush sends 1' );
my $params = $sent[0]{'reply'}{'params'};
$code{'protocol-7-menu.handler.hue-pending-reply'}
    ->( { 'cmd' => 'FALSE', 'params' => $params } );
ok( exists $code{'protocol-7-menu.hue-pending'}->('list')->{'values'}{'hue'},
    'a refused set stays pending'
);

## a newer set makes the older reply stale ##
local $call = { 'args' => 'hue 80', 'session_id' => 1 };
$code{'protocol-7-menu.cmd.hue-set'}->();
$code{'protocol-7-menu.handler.hue-pending-reply'}
    ->( { 'cmd' => 'TRUE', 'params' => $params } );
is( $code{'protocol-7-menu.hue-pending'}->('list')->{'values'}{'hue'},
    80, 'an older reply never clears a newer pending value' );
$code{'protocol-7-menu.handler.hue-pending-reply'}
    ->( { 'cmd' => 'TRUE', 'params' => $sent[-1]{'reply'}{'params'} } );
ok( !%{ $code{'protocol-7-menu.hue-pending'}->('list')->{'values'} },
    'the matching reply confirms' );

## nothing pending : settings values apply again ##
$code{'protocol-7-menu.style.update'}
    ->( { 'user' => 'taeki', 'hue' => 42, 's' => 0 }, TRUE );
is( $data{'protocol-7-menu'}{'style'}{'values'}{'hue'},
    42, 'settings value applies once nothing is pending' );

## a read equal to the pending value confirms it ##
$code{'protocol-7-menu.hue-pending'}->( 'add', 'taeki', 'hue', 50 );
$code{'protocol-7-menu.style.update'}
    ->( { 'user' => 'taeki', 'hue' => 50 }, TRUE );
ok( !%{ $code{'protocol-7-menu.hue-pending'}->('list')->{'values'} },
    'equal settings value clears pending' );

done_testing();

#,,,,,..,,.,,,,,.,..,,,,.,,,,,.,.,...,,..,,,.,..,,...,...,...,...,,..,,.,,,,,,
#CR3FA7BCSYOX4Z75526PGAWODIBFFQ2ZBTB3FHPJSECXLGDH5E247RQXQR5PYPM3SDSN62IM3DS3Y
#\\\|THEGMQKHLMSWSN3MOIST6A7PSVYPRCMTGWEHLICKLPXNMMIA476 \ / AMOS7 \ YOURUM ::
#\[7]7XJPLVDDBJAEOZXO765JBYJ5LWENGF3KUPEKCSXWFUOXCQICFICQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
