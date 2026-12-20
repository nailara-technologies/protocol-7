#!/usr/bin/perl

## base.ssl.write : text with wide characters goes out as utf-8 bytes, and ##
## flagged binary data keeps its bytes [ a file handle stands in for tls ] ##

use v5.32.0;
use strict;
use warnings;
use English;
use FindBin;
use IO::Socket::SSL;

my $src = do {
    open my $fh, '<:raw', "$FindBin::RealBin/../../src/base.ssl.write"
        or die "cannot read base.ssl.write : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    readline $fh;
};
$src =~ s|\n#,,.*\z||s;
our %data;
my $write = eval "sub { $src }" or die $EVAL_ERROR;

my $failed = 0;
my $count  = 0;

sub sent {
    my $string = shift;
    my $length = do { use bytes; bytes::length($string) };
    open my $fh, '+>', undef or die $OS_ERROR;
    my $ok = eval { $write->( $fh, \$string, $length ) } // 'died';
    seek $fh, 0, 0;
    local $INPUT_RECORD_SEPARATOR = undef;
    return ( $ok, readline($fh) // '' );
}

sub check {
    my ( $name, $string, $expected ) = @ARG;
    my ( $ok, $got ) = sent($string);
    my $pass = $ok eq length($expected) && $got eq $expected;
    $count++;
    $failed++ if not $pass;
    say $pass ? 'ok   : ' : 'FAIL : ', $name;
}

my $flagged_binary = "\x{89}PNG\x{ff}\x{00}";
utf8::upgrade($flagged_binary);

check( 'ascii text',              'plain',            'plain' );
check( 'wide characters encoded', "a \x{2014} b",     "a \xe2\x80\x94 b" );
check( 'raw utf-8 bytes kept',    "a \xe2\x80\x94 b", "a \xe2\x80\x94 b" );
check( 'flagged binary kept',     $flagged_binary, "\x{89}PNG\x{ff}\x{00}" );

say "\n: $count checks, $failed failed";
exit( $failed ? 1 : 0 );

#,,,,,,,.,.,.,,,,,..,,..,,,.,,,,.,,,,,..,,,,,,..,,...,...,...,...,,,,,..,,,,.,
#7HK6L2SYAJ2DOPP4ERFKJVOKBD5J4UN6RY4XXQI336I4AROBGEGZAARSVX6AQH2JIY6TSXNLGTHBQ
#\\\|FVIBJQVO3CYAJA3D6RKAGI7LUKJRYOFDVBSVCUQDJVDUCC3HC6Y \ / AMOS7 \ YOURUM ::
#\[7]5BBTIBOAKQEKWA74BOA63KKRVH2EREVLM5DZDDGEVSNLUCAXYKDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
