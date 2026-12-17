package AMOS7::INLINE::src::SteadyClock;    ################################

## target namespace : AMOS7::SteadyClock ##

use v5.24;
use strict;
use English;
use warnings;

use Exporter;
use base qw| Exporter |;

use vars qw| @EXPORT $VERSION |;

$VERSION = qw| AMOS7::INLINE::src::SteadyClock-VERSION.IRXO63A |;

@EXPORT = qw| $VERSION |;

##[ CLOCK OF THE EVENT LOOP ]#################################################

## registers a clock that nobody sets as the time source of 'Event' : it    ##
## starts at the wall clock and counts on through suspend                   ##
## [ CLOCK_BOOTTIME ] -- a set back wall clock stopped every timer until it ##
## had caught up.  stays registered : each 'use Event' of a later module    ##
## reads it again.  Event::cache_time_api() makes it effective. returns 1,  ##
## or 0 : not changed                                                       ##
sub steady_event_clock {

    my $source = <<~'EOC';

    #include <time.h>

    static NV steady_offset = 0;

    static NV steady_now(void) {
        struct timespec now;
        clock_gettime( CLOCK_BOOTTIME, &now );
        return steady_offset + (NV) now.tv_sec + (NV) now.tv_nsec / 1e9;
    }

    int steady_event_clock() {
        struct timespec wall, boot;
        SV **hook = hv_fetch( PL_modglobal, "Time::NVtime", 12, 0 );
        if ( !hook || !SvIOK( *hook ) )
            return 0;
        if ( steady_offset != 0 )
            return 1;
        if ( clock_gettime( CLOCK_BOOTTIME, &boot )
            || clock_gettime( CLOCK_REALTIME, &wall ) )
            return 0;
        steady_offset = (NV) ( wall.tv_sec - boot.tv_sec )
            + (NV) ( wall.tv_nsec - boot.tv_nsec ) / 1e9;
        sv_setiv( *hook, PTR2IV(steady_now) );
        return 1;
    }

    EOC

    ## no compiled routine : the loop keeps the wall clock ##
    my $fallback_sub = sub { return 0 };

    return {
        qw|  source  | => $source,
        qw| fallback | => $fallback_sub,

        qw| package | => qw| AMOS7::SteadyClock |    ## steady_event_clock ##
    };
}

return 5;                                            ## true ##

#,,.,,.,.,...,,,,,,,.,,.,,,,.,,.,,,..,.,.,,..,..,,...,...,...,.,,,,.,,,,.,..,,
#AOXRIHWQVXSXY7EZZ3KIEYW3LRZ4WS7EEJMLL2OETTYAXO4QBXMEVLW5CO2GAVSVWR2BQOUGX5J2C
#\\\|OJQDZO32YLYIOX2LVOC6IXWPZ5TBMIXCWAZAVBLVOWUTV3ZPZ3P \ / AMOS7 \ YOURUM ::
#\[7]RIRVPHO54CYGS4Y5MKYND6SWE5GNKFK4FECGI3KT3SLZATI4QQBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
