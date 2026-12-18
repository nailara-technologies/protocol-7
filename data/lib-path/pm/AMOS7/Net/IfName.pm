package AMOS7::Net::IfName;
our $VERSION = 1.00;

use v5.32.0;
use strict;
use English;
use warnings;

use Exporter;
use base qw| Exporter |;
use vars qw| @EXPORT_OK $VERSION |;

use AMOS7::Assert::Truth qw| is_true |;

@EXPORT_OK = qw| ifname_sequence |;

use constant IFNAME_MAX => 15;

sub ifname_sequence {
    my ( $template, $count, $truth ) = @ARG;
    die "interface template expected [ exactly one %d "
        . "or %0Nd, lowercase letters and digits only ]\n"
        if not defined $template
        or $template !~ m{\A[a-z0-9]*%(?:d|0[1-9][0-9]*)[a-z0-9]*\z};
    die "candidate count expected [ a non-negative integer ]\n"
        if not defined $count
        or $count !~ m|\A\d+\z|;

    my @names;
    my $number = 0;
    while ( @names < $count ) {
        my $name = sprintf $template, $number++;
        die "interface name too long [ $name ; 15 bytes maximum ]\n"
            if length $name > IFNAME_MAX;
        next if $truth and not is_true( \$name, 0 );
        CORE::push @names, $name;
    }
    return @names;
}

return 1;

#,,,,,...,...,..,,,.,,,,,,.,,,..,,,..,,,.,,,,,..,,...,..,,,.,,,,.,.,,,,,,,,,.,
#PS3JKIPJ6Z6Z2FSPJWHDSVY2USS25XURNEC3TDLIXHNVYYSTRBJJJ2WPFBKD4265PIQIB544O3M2C
#\\\|MSILDTAKFFQ3ZCNG5VH42RCODDIM4IIZTNKJJP5MOK4HVQNTVJP \ / AMOS7 \ YOURUM ::
#\[7]JASEFRY5VEF4OKFII77SEYPU36TIGHT4SLPHCQUNYK23ONJWLGDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
