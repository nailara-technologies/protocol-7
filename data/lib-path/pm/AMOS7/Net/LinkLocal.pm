package AMOS7::Net::LinkLocal;
our $VERSION = qw| AMOS7::Net::LinkLocal-VERSION.57SUB6Y |;

use v5.32.0;
use strict;
use English;
use warnings;

use Exporter;
use base qw| Exporter |;
use vars qw| @EXPORT_OK $VERSION |;

use Digest::BMW;
use AMOS7::Assert::Truth qw| is_true |;

@EXPORT_OK = qw| linklocal_candidates linklocal_address |;

use constant MAX_TRUE_CANDIDATES => 64;

sub normalize_mac {
    my $mac = lc( shift // '' );
    die "valid mac address expected [ six hex pairs ]\n"
        if $mac !~ m|\A[0-9a-f]{2}(?::[0-9a-f]{2}){5}\z|;
    return $mac;
}

sub candidate_address {
    my ( $mac, $n ) = @ARG;
    my $digest = Digest::BMW::bmw_256("p7-linklocal:$mac:$n");
    my ( $third, $fourth ) = unpack qw| CC |, $digest;
    return join '.', qw| 169.254 |, 1 + $third % 254, $fourth;
}

sub linklocal_candidates {
    my ( $mac, $count ) = @ARG;
    $mac = normalize_mac($mac);
    die "candidate count expected [ a non-negative integer ]\n"
        if not defined $count
        or $count !~ m|\A\d+\z|;
    return map { candidate_address( $mac, $ARG ) } 0 .. $count - 1;
}

sub linklocal_address {
    my ( $mac, %opt ) = @ARG;
    $mac = normalize_mac($mac);
    my $taken = $opt{'taken'};
    die "taken option expected [ a code reference ]\n"
        if defined $taken and ref $taken ne qw| CODE |;

    my $true_count = 0;
    my $n          = 0;
    while ( $true_count < MAX_TRUE_CANDIDATES ) {
        my $addr = candidate_address( $mac, $n++ );
        next if not is_true( \$addr, 0 );
        $true_count++;
        next if defined $taken and $taken->($addr);
        return $addr;
    }
    die sprintf "no free true link-local address after %d candidates\n",
        MAX_TRUE_CANDIDATES;
}

return 1;

#,,,,,.,.,,,,,...,,..,.,.,.,,,,.,,,,.,,.,,,.,,..,,...,...,,..,,..,.,.,,,,,.,.,
#TY64ECV2HOHSKTSGZ3SJ4PMLJHTFFGG3PXTAUT2PWNISNALGPSPD7JWA3L76TTHSNSXBIKWPZ7UDQ
#\\\|RKG7NKF2XWKMLOSMDQ7YKW536MKOSSCC3DQKGPG4QQEFPXPECHN \ / AMOS7 \ YOURUM ::
#\[7]CGCMAYGTPMQNFKWY5HQCKV6MRN2IFMHN4GSTLGWRVERCTMISPSCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
