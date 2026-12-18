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
    ## '-' and '_' inside, never first [ a tool could read an option ], ##
    ## never ':' [ ifupdown aliases like <name>:1 ] or '.'              ##
    die "interface template expected [ exactly one %d or %0Nd, "
        . "lowercase letters, digits, '-' and '_' not first ]\n"
        if not defined $template
        or $template
        !~ m{\A(?:[a-z0-9][a-z0-9_\-]*)?%(?:d|0[1-9][0-9]*)[a-z0-9_\-]*\z};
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

#,,,.,,,,,.,.,,,,,,.,,.,,,,..,..,,.,,,.,.,,,.,..,,...,...,,,,,,,,,.,,,,..,,,.,
#CG7MUJR2HT355RVJCQTWC6N74CNQ3GJPNQR3Z5H6BP2PKYKWOY7ZRDATOPFBRHX2I3VOQRRQK7GO2
#\\\|IOFEZK2AM3XI6GTNRRTDYRMMGDLM7JJETXDVJV5WEDPZ6KKBDXT \ / AMOS7 \ YOURUM ::
#\[7]5DP5JPIV5HGPDHY6M3B2T4JS35CTWW2BQLBAKWFH6ICC2N66H6AY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
