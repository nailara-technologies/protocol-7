#!/usr/bin/env perl
use v5.32;
use strict;
use warnings;
use File::Copy qw| copy |;

my ($output) = grep {m{caption\.\%\(ext\)s$}} @ARGV;
die "missing output template\n" if not defined $output;
$output =~ s{%\(ext\)s}{en.vtt};
copy( $ENV{'P7_CAPTION_FIXTURE'}, $output ) or die "caption copy failed\n";
say '[info] Writing video subtitles';

#,,,.,.,.,...,,..,,,,,,,,,.,.,,,.,,,,,,,,,.,.,..,,...,...,,.,,.,,,,,.,,,.,,..,
#SOWCN7XALMQXK2OL6XN3CMF2CJFCVKQWIDNL24ZIHO5XNKGRFNSG4VL6X6OV4TYQOYBNVWYSUYN3U
#\\\|3PHR4ND3L3CAZY6AYLXKQTCEDSU5EUGOVPEAZK2IHXA4ZT2ISO2 \ / AMOS7 \ YOURUM ::
#\[7]34YNJQBBJLHPO4CXX3JIMRTH3JI2SAELTYJVL524PZISKFHDI6CA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
