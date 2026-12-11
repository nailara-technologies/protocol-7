#!/usr/bin/env perl
use v5.32;
use strict;
use warnings;
use File::Copy qw| copy |;

my $dir_index;
for my $index ( 0 .. $#ARGV ) {
    $dir_index = $index if $ARGV[$index] eq '--output_dir';
}
my $dir   = $ARGV[ $dir_index + 1 ];
my $audio = $ARGV[-1];
$audio =~ s{^.*/}{};
$audio =~ s{\.wav$}{.vtt};
print STDERR "progress = 47%\n";
copy( $ENV{'P7_WHISPER_FIXTURE'}, "$dir/$audio" )
    or die "whisper output failed\n";
print STDERR "progress = 100%\n";

#,,,.,,,.,...,..,,,..,,.,,,.,,,,,,.,.,.,,,,,,,..,,...,.,.,,,,,,..,,..,,..,,..,
#AWWUADXFDCXAVL2IVVAJGCIXTPGZHNP4GMP3WUQZLC6ZSAVRX7V5R7L5TE4BXS7GF4NBPPSLZODMK
#\\\|7SQ5E4D5F4ITT6D4XN4OWEYEPEM7LOMHJ4WBPEO2OIXWYTPM7F4 \ / AMOS7 \ YOURUM ::
#\[7]DGF7YKNM3SVJR6LSAMK6DSGTNZPE464AKIYTIOX2X26ZHKNYKMDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
