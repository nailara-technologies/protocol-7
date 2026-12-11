#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use Time::HiRes qw| sleep |;

my $pattern = $ARGV[-1];
$OUTPUT_AUTOFLUSH = 1;
say 'duration_us=12000000';
say 'out_time_us=3000000';
if ( $ENV{'P7_FFMPEG_STALL_BEFORE'} ) {
    sleep 30;
}
for my $number ( 0 .. 1 ) {
    ( my $output = $pattern ) =~ s{%05d}{sprintf '%05d', $number}e;
    open my $fh, '>:raw', $output or die "audio output failed\n";
    print {$fh} "RIFF-fake-16khz-mono-$number";
    close $fh;
    say 'out_time_us=' . ( $number + 1 ) * 6_000_000;
    sleep 0.1;
}
if ( $ENV{'P7_FFMPEG_STALL'} ) {
    sleep 30;
}

#,,.,,...,,,.,,,.,.,.,,,.,,.,,,.,,.,.,..,,,,.,.,.,...,...,,,.,,,,,,..,..,,,,.,
#4RZHU7XF4K5KYANJONBFX74KW4SHL3ET5NLDR56ZMX75PFDN2HVE2QOHP462IA3OPJR2CBOJCK3HM
#\\\|T6BL76XV5WEWNCNLK3X52BKKM4J3V4TA5CTTEEYCVZSLA7SQBQL \ / AMOS7 \ YOURUM ::
#\[7]B7ATOZ4M6IX2ZBCLIPK5FGKPZRPJLD7XVK4KN43SZFTEXVVDJSAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
