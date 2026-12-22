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

our $VERSION = qw| AMOS7::TERM::Options-VERSION.PIIW6IQ |;

@EXPORT_OK = qw[
    option_list print_option_list option_hint print_option_hint
];

sub option_list {
    my $option_text = shift // '';
    my $tool_name   = shift // '';

    chomp($option_text);
    my @lines = split "\n", $option_text;
    map { $ARG =~ s|(\s?\W+\s?)|$C{B01}$C{0}$1$C{B02}$C{T}|g } @lines;
    map { $ARG = sprintf "$C{B00}$C{0}$ARG$C{R}\n" } @lines;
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

#,,,,,..,,,.,,.,,,,..,..,,.,.,,..,,,.,,,,,,..,..,,...,..,,.,.,.,.,,,.,,,,,...,
#KOBWJIKURODHNPPLJQWCBXBORWP4GL5RJ2DFD6DHB3TXYKTLQB45BF57ZE72DLU2VFE4QDJK3U47K
#\\\|5RJRADPVHDSD2TRMVI6PAGG7DOPODTUA62B5UAWIHEWE7NSRHR5 \ / AMOS7 \ YOURUM ::
#\[7]NHEOALALL5JOLAZAQJVTOQUFSOVU64MPH5YXKK6WJ5BLXZ2Y7OBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
