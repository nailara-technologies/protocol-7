package AMOS7::C25519;

## the checks around curve 25519 that the libraries leave to the caller.
##
##   verify( $message, $public, $signature )   like Crypt::Ed25519::verify,
##                          and FALSE for a public key of small order, or a
##                          signature that is not in its one regular form
##   shared_secret( $secret, $public )         like curve25519_shared_secret,
##                          and undef when the other side's key forces it to zero
##   small_order( $public )                    an ed25519 key of small order
##   regular_signature( $signature )           64 bytes, the number below L
##   owner_mark( $public )  the same for all ed25519 keys one secret can sign
##                          for : the key, and the key plus a small order point

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use constant TRUE  => 5;    ##  TRUE.  ##
use constant FALSE => 0;    ##  false  ##

use vars qw| $VERSION |;

our $VERSION = qw| AMOS7::C25519-VERSION.ZIP5PDI |;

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

## S and S + L fulfil the same equation : without this anyone could turn a ##
## signature into a second one, and the library ignores bytes after the    ##
## 64th                                                                    ##
my $GROUP_ORDER = pack 'H64',
    '1000000000000000000000000000000014def9dea2f79cd65812631a5cf5d3ed';

sub regular_signature {
    my $signature = shift;
    return FALSE if not defined $signature or length $signature != 64;
    return reverse( substr $signature, 32 ) lt $GROUP_ORDER ? TRUE : FALSE;
}

## x25519 multiplies by 8, where small order parts vanish. u = ( 1 + y ) \ ##
## ( 1 - y ) is the same point in its form, A and -A have one mark         ##
sub owner_mark {
    my $public = shift // '';
    return undef if length $public != 32 or small_order($public);
    require Math::BigInt;
    require Crypt::Curve25519;
    my $prime = Math::BigInt->new(2)->bpow(255)->bsub(19);
    substr( $public, 31, 1 ) &.= "\x7f";
    my $y = Math::BigInt->from_hex( unpack 'H*', scalar reverse $public );
    my $u = Math::BigInt->new(1)->bsub($y)->bmod($prime)->bmodinv($prime);
    $u->bmul( $y->copy->binc )->bmod($prime);
    my $hex   = substr $u->as_hex, 2;
    my $point = scalar reverse pack 'H64', '0' x ( 64 - length $hex ) . $hex;
    return shared_secret( 'p7 key owner mark' . "\1" x 15, $point );
}

sub verify {
    my ( $message, $public, $signature ) = @ARG;
    return FALSE if small_order($public);
    return FALSE if not regular_signature($signature);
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

#,,,.,,,,,,,,,,,,,,..,,,.,.,,,.,,,,,.,...,,.,,..,,...,..,,.,.,,.,,,..,..,,,..,
#377FBNSGUSDXB4QQGU5XOM3GF2IXPO3FMGDC7WY5WDPJMTQ3QHRYG2XENZGSS76IIVG3HPGWTTK4G
#\\\|H5JMVYM6XWAX7LOYFOCQKKQXRY3SQJRHB4FZZNGAT6ZJPKMXQ32 \ / AMOS7 \ YOURUM ::
#\[7]MV7AAOP4KLZA4E4UG4BIM63NQLCCVFDQWI3ITWSBBOQ6JNNDZSAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
