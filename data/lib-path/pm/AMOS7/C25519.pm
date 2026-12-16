package AMOS7::C25519;

## the checks around curve 25519 that the libraries leave to the caller.
##
##   verify( $message, $public, $signature )   like Crypt::Ed25519::verify,
##                          and FALSE for a public key of small order
##   shared_secret( $secret, $public )         like curve25519_shared_secret,
##                          and undef when the other side's key forces it to zero
##   small_order( $public )                    an ed25519 key of small order

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use constant TRUE  => 5;    ##  TRUE.  ##
use constant FALSE => 0;    ##  false  ##

use vars qw| $VERSION |;

our $VERSION = qw| AMOS7::C25519-VERSION.OXAZISI |;

## points of small order : no private key belongs to them, and made-up      ##
## signatures pass for them. both spellings of 0 and 1, the sign bit is not ##
## looked at                                                                ##
my %SMALL_ORDER = map { pack( 'H64', $ARG ) => TRUE } (
    '00' x 32,
    '01' . '00' x 31,
    '26e8958fc2b227b045c3f489f2ef98f0d5dfac05d3c63339b13802886d53fc05',
    'c7176a703d4dd84fba3c0b760d10670f2a2053fa2c39ccc64ec7fd7792ac037a',
    'ec' . 'ff' x 30 . '7f',
    'ed' . 'ff' x 30 . '7f',
    'ee' . 'ff' x 30 . '7f'
);

sub small_order {
    my $point = shift // '';
    return FALSE if length $point != 32;
    substr( $point, 31, 1 ) &.= "\x7f";
    return $SMALL_ORDER{$point} // FALSE;
}

sub verify {
    my ( $message, $public, $signature ) = @ARG;
    return FALSE if small_order($public);
    require Crypt::Ed25519;
    return Crypt::Ed25519::verify( $message, $public, $signature )
        ? TRUE
        : FALSE;
}

sub shared_secret {
    my ( $secret, $public ) = @ARG;
    require Crypt::Curve25519;
    my $shared
        = Crypt::Curve25519::curve25519_shared_secret( $secret, $public );
    return undef
        if not defined $shared
        or length $shared != 32
        or $shared eq "\0" x 32;
    return $shared;
}

return TRUE;

#,,,,,..,,,,.,,,.,,.,,,..,.,.,,..,,..,,,.,,..,..,,...,...,,.,,..,,,..,.,,,,..,
#FCQGGJHOBHJCSILKSDZGS677O467253KR7SOITLZPQ6WPXZBQQCMLWNGFVYPTTYKV772V353OJP66
#\\\|APZH73NQJIJWF7TS65CQNRZCAA3Y7RI4KRRBK62RT4NVROAOYBT \ / AMOS7 \ YOURUM ::
#\[7]B55YVWHM2ZCAJQ4Q6CILMTUJGGWMJPCDNXC5J3YNFODZUWYAU6BQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
