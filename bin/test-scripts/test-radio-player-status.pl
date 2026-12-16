#!/usr/bin/env perl

use v5.32.0;
use strict;
use English;
use warnings;
use bytes;

## radio.audio on the zenka status feed : REAL init, player_status, _online
## and _offline modules, routes and timers are stand-ins. plays nothing.

use FindBin qw| $RealBin |;
use lib "$RealBin/../../data/lib-path/pm";
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

use constant TRUE  => 5;
use constant FALSE => 0;

our ( %code, %data );
my ( $pass, $fail ) = ( 0, 0 );

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $cond ? $pass++ : $fail++;
    say $cond ? 'ok   - ' : 'FAIL - ', $label;
}

foreach my $name ( 'radio.audio.init',
    map {"radio.audio.handler.player_$ARG"} qw| status online offline | ) {
    open( my $fh, '<', "$RealBin/../../src/$name" )
        or die "$name : $OS_ERROR";
    my $source = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> };
    $source = p7_syntax__translate($source);
    $code{$name} = eval "no bytes; sub {\n$source\n}" or die $EVAL_ERROR;
}

{

    package Timer;
    sub cancel { $_[0]->{'cancelled'} = 1 }
}
my ( @routes, @timers, @watches );
$code{'base.logs'}               = sub { };
$code{'base.zenki.watch_status'} = sub { push @watches, $ARG[0] };
$code{'protocol-7.route-send'}   = sub { push @routes,  $ARG[0]{'command'} };
$code{'event.add_timer'}
    = sub { push @timers, bless( $ARG[0], 'Timer' ); $timers[-1] };

sub status {
    my ( $old, $new ) = @ARG;
    $code{ $watches[0]{'handler'} }->(
        {   'zenka'    => 'mpv[audio-0]',
            'old'      => $old,
            'new'      => $new,
            'instance' => 7
        }
    );
}
my $restarts = sub {
    scalar grep { ( $ARG->{'handler'} // '' ) eq 'radio.audio.init' } @timers;
};
my $plays = sub {
    scalar grep { $ARG eq 'mpv[audio-0].play' } @routes;
};

$code{'radio.audio.init'}->();
ok( @watches == 1 && "@routes" eq 'v7-zenki.start_once',
    'one watch and one start request' );
status( '-', 'offline' );
ok( !$restarts->(), 'the first offline status does not start it again' );
status( 'offline',  'starting' );
status( 'starting', 'online' );
ok( $plays->() == 1 && $data{'radio'}{'audio'}{'active'}, 'online : plays' );
status( 'online', 'restart' );
ok( !$data{'radio'}{'audio'}{'active'} && !$restarts->(),
    'a restart stops the watchdog, v7-zenki brings it back'
);
status( 'restart',  'starting' );
status( 'starting', 'online' );
ok( $plays->() == 2, 'online again : plays again, without rearming' );
status( 'online', 'error' );
ok( !$restarts->(), 'an error leaves the delay to v7-zenki' );
status( 'error', 'shutdown' );
ok( $restarts->() == 1, 'the final end starts it again' );
status( 'restart', 'shutdown' );
ok( $restarts->() == 1, 'one new start is pending at most' );
$code{'radio.audio.init'}->();
status( 'restart', 'offline' );
ok( $restarts->() == 2, 'an end during a restart is noticed' );
status( '-', 'online' );
ok( $plays->() == 3, 'a player already online at the start of the watch' );

say "radio player status tests : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,.,,.,,,,..,,,,,..,,,,.,..,,,..,,,.,,..,.,,,..,,...,.,.,...,.,,,..,,..,,,,.,
#YW2MPXQO5TFQ7BJ7PIDI2Q4M63JPPDQSYO2ULY7GX4RLAMWGXOID3MTYMXUR3FO3RYBIF53I7JE6G
#\\\|2THRXPASAWHTZ7KWTCED7MA7CRGIZUWHE63LOUWKIPCX6A7YI3P \ / AMOS7 \ YOURUM ::
#\[7]BSRQEXBJOZWSQJ7GGSO5VE2YXJLNH4WQY4V4BNHEITN3S2QWKYDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
