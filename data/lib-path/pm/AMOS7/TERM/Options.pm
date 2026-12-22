## [:< ##

package AMOS7::TERM::Options;    #############################################

## shared command line option tables and short usage hints ##

use v5.32;
use utf8;
use strict;
use English;
use warnings;

use AMOS7 qw| %C |;

use Exporter;
use base qw| Exporter |;
use vars qw| $VERSION @EXPORT_OK |;

our $VERSION = qw| AMOS7::TERM::Options-VERSION.CEOIOKI |;

@EXPORT_OK = qw[
    option_list print_option_list option_hint print_option_hint
];

sub option_list {
    my $option_text = shift // '';
    my $tool_name   = shift // '';
    my $palette     = shift // 'background';

    chomp($option_text);
    my @lines = split "\n", $option_text;
    if ( $palette eq 'foreground' ) {
        map { $ARG =~ s|(\s?\W+\s?)|$C{0}$1$C{T}|g } @lines;
        map { $ARG = sprintf "$C{T}$ARG$C{R}\n" } @lines;
    } else {
        map { $ARG =~ s|(\s?\W+\s?)|$C{B01}$C{0}$1$C{B02}$C{T}|g } @lines;
        map { $ARG = sprintf "$C{B00}$C{0}$ARG$C{R}\n" } @lines;
    }
    return join( '', @lines ) . "\n";
}

sub print_option_list {
    print option_list(@ARG);
}

sub option_hint {
    my $tool_name = shift // '';
    return "$C{B00}$C{0}$tool_name [ -options ]$C{R}";
}

sub print_option_hint {
    say option_hint(@ARG);
}

1;

#,,.,,,.,,.,.,,,.,,..,,,.,..,,..,,.,.,,.,,,,,,..,,...,...,..,,...,,,.,,..,,,.,
#P7R27TZWLGYF2ISEWOBZI3BGGIGFF6T7DEIZ5GOWKC6OUEIOYJ2XO5Y3QHV2Z4S5IQSP5TUFFXA4Y
#\\\|BL6UC4VP75PO6SPIF5YNOELG4GKJHZ3O3LSSPQCVHKEYLPZWUYO \ / AMOS7 \ YOURUM ::
#\[7]HOHIJJVIR7KYAN2KJQNR7EA3ZKKL4JR2IUJ2TX7PZ3FKPO7POIDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
