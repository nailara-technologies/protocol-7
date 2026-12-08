#!/usr/bin/env perl
use v5.32;
use strict;
use warnings;
use English;

if ( defined $ENV{'P7_YTDLP_LOG'} ) {
    open my $log, '>>', $ENV{'P7_YTDLP_LOG'} or die $OS_ERROR;
    print {$log} join( "\t", @ARGV ), "\n";
    print {$log} join( "\t",
        'proxy-env',
        map { "$_=" . ( $ENV{$_} // '' ) }
            qw| http_proxy https_proxy HTTP_PROXY HTTPS_PROXY all_proxy ALL_PROXY |
        ),
        "\n";
    close $log;
}
my $address = $ARGV[-1] // '';
if ( $address =~ m{/slow$} ) {
    sleep 30;
    exit 0;
}
if ( $address =~ m{/broken$} ) {
    say '<html>not json</html>';
    exit 0;
}
if ( $address =~ m{/many$} ) {
    say '{"id":"abcdefghi' . $ARG . '","title":"entry"}' foreach 10 .. 40;
    exit 0;
}
if ( $address =~ m{/mixed$} ) {
    say '{"id":"x","title":"no address"}';
    say '{"id":"dQw4w9WgXcQ","title":"good","live_status":"is_live"}';
    exit 1;
}
if ( $address =~ m{/huge$} ) {
    print '{"id":"' . ( 'x' x 1100000 ) . '"}\n';
    exit 0;
}
if ( $address =~ m{/sample$} ) {
    my $fixture = $ENV{'P7_YTDLP_FIXTURE'} // die 'missing fixture';
    open my $fh, '<:raw', $fixture or die $OS_ERROR;
    print while <$fh>;
    close $fh;
    exit 0;
}
if ( $address =~ m{/fail$|aaaaaaaaaaa} ) {
    say STDERR 'deliberate extraction failure';
    print '{"id":"aaaaaaaaaaa","title":"Broken stream","ext":"wav","url":"'
        . ( $ENV{'P7_YTDLP_FAIL_STREAM'} // 'http://127.0.0.1:1/missing.wav' )
        . '","protocol":"http"}' . "\n";
    exit 0;
}
my ($id) = $address =~ m|([A-Za-z0-9_-]{11})|;
$id //= 'dQw4w9WgXcQ';
print '{"id":"'
    . $id
    . '","title":"Fake local video","ext":"wav","url":"'
    . ( $ENV{'P7_YTDLP_STREAM'} // '' )
    . '","protocol":"http"}' . "\n";
exit 0;

#,,,,,,..,.,.,.,,,..,,...,.,,,.,.,...,,..,..,,..,,...,...,,.,,,,.,,,,,,,.,,,.,
#2E7R2KXYSPPBKLYHJ23FLUCUKT3DDPQLSONJPULOWSV2UZUYYNDO2PWKUPJWXUVKOEE72EM66TVVQ
#\\\|76DPVHU2YO4W5NPRMOBJLSQ3QNXIYBSZ2R2IC3L44VYIO4ZAMVS \ / AMOS7 \ YOURUM ::
#\[7]QVHFV4LU72RLDOE357MP6CBCMNZHMPSK3R6EMPFCA532QQNCCWCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
