#!/usr/bin/env perl
use v5.32;
use strict;
use warnings;

my $output = $ARGV[-1];
open my $fh, '>:raw', $output or die "audio output failed\n";
print {$fh} 'RIFF-fake-16khz-mono';
close $fh;

#,,..,,.,,...,...,..,,.,.,,..,.,.,.,.,,.,,.,,,..,,...,..,,,,,,..,,,,,,...,,,,,
#QFMCAONR374XUQQLPZQ2NA5MTI636DBXF6YISRYC3LOVOTZIPAFIMSQ6SC2PXQWHNL6CYGYQMIBCG
#\\\|EH6G3IMPEOITVYKB3HFYWSW7FPTHR3Q7VN5OQXKVQOGO3ADTIQF \ / AMOS7 \ YOURUM ::
#\[7]RMN3TXI2FS3KNHTYKW74FZP5UB6KH463RFMGO75TYVKTF422ISAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
