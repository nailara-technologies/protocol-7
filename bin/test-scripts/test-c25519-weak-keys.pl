#!/usr/bin/perl

## AMOS7::C25519 : keys of small order verify nothing and share no secret, and
## no module goes around it

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use constant TRUE => 5;

use FindBin;
use lib "$FindBin::RealBin/../../data/lib-path/pm";
use Crypt::Ed25519    ();
use Crypt::Curve25519 ();
use AMOS7::C25519     ();
use AMOS7::N7FS::Sign ();

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $good, $label ) = @ARG;
    $good ? $pass++ : $fail++;
    say $good ? 'ok   - ' : 'FAIL - ', $label;
    return;
}

my @small = (
    '00' x 32,
    '01' . '00' x 31,
    '26e8958fc2b227b045c3f489f2ef98f0d5dfac05d3c63339b13802886d53fc05',
    'c7176a703d4dd84fba3c0b760d10670f2a2053fa2c39ccc64ec7fd7792ac037a',
    'ec' . 'ff' x 30 . '7f',
    'ed' . 'ff' x 30 . '7f',
    'ee' . 'ff' x 30 . '7f'
);
my ( $library, $strict, $sign ) = ( 0, 0, 0 );
foreach my $hex (@small) {
    foreach my $bit ( "\0", "\x80" ) {
        my $key = pack 'H64', $hex;
        substr( $key, 31, 1 ) |.= $bit;
        foreach my $count ( 1 .. 89 ) {
            foreach
                my $made_up ( "\0" x 64, "\1" . "\0" x 63, $key . "\0" x 32 )
            {
                my @check = ( "message $count", $key, $made_up );
                $library++
                    if Crypt::Ed25519::verify( $check[0], $check[1],
                    $check[2] );
                $strict++ if AMOS7::C25519::verify(@check);
                $sign++
                    if AMOS7::N7FS::Sign::verify( $key, $check[0], $made_up );
            }
        }
    }
}
ok( $library > 500, "the library alone lets them pass [ $library ]" );
ok( $strict == 0,   'the strict check lets none pass' );
ok( $sign == 0,     'nor does the n7fs one' );

my ( $good, $altered ) = ( 0, 0 );
foreach my $count ( 1 .. 34 ) {
    my ( $public, $private ) = Crypt::Ed25519::generate_keypair();
    my $signature
        = Crypt::Ed25519::sign( "message $count", $public, $private );
    $good++
        if AMOS7::C25519::verify( "message $count", $public, $signature );
    $altered++
        if AMOS7::C25519::verify( "message $count.", $public, $signature );
}
ok( $good == 34 && !$altered, 'real keys verify as before' );
ok( !eval { AMOS7::C25519::verify( 'm', 'short', "\1" x 64 ) },
    'a key of another length is refused' );

## one signature, one form : the second has the number plus L ##
{
    my ( $public, $signature, $second ) = map { pack 'H*', $ARG } (
        '00e3c56b91ab0a017174b96645eaf928366cdbae1e87fd21bf86661d86f3e7ef',
        '31eada2013a562ef771c512358405afe69ec10ee1e4e47559e5f2f495d9b09d2fe6'
            . '8146c5d812bb28c1dbbfe3bfb2ba25324f89ab814c79b7632511ef449860d',
        '31eada2013a562ef771c512358405afe69ec10ee1e4e47559e5f2f495d9b09d2eb'
            . '3c0ac977e43d0a63bab2a11af50ab75324f89ab814c79b7632511ef449861d'
    );
    my @form  = ( $signature, $second, $signature . 'x', undef );
    my $forms = join ' ', map {
        AMOS7::C25519::verify( 'canonical probe', $public, $ARG ) ? 1 : 0
    } @form;
    ok( $forms eq '1 0 0 0', 'a signature has one form [ verify ]' );
    $forms = join ' ', map {
        AMOS7::N7FS::Sign::verify( $public, 'canonical probe', $ARG ) ? 1 : 0
    } @form;
    ok( $forms eq '1 0 0 0', '  :.. [ n7fs ]' );
}
{
    my @mark = map {
        my ($public) = Crypt::Ed25519::generate_keypair( $ARG x 32 );
        AMOS7::C25519::owner_mark($public)
    } qw| a b a |;
    ok( $mark[0] eq $mark[2] && $mark[0] ne $mark[1],
        'the owner mark tells keys apart' );
    ok( !defined AMOS7::C25519::owner_mark( "\0" x 32 ),
        '  :.. and a weak key has none' );
}

## the other side of a key exchange : the low order points of curve 25519 ##
my $mine = Crypt::Curve25519::curve25519_secret_key( 'x' x 32 );
my $zero
    = grep { defined AMOS7::C25519::shared_secret( $mine, pack 'H64', $ARG ) }
    (
    '00' x 32,
    '01' . '00' x 31,
    'e0eb7a7c3b41b8ae1656e3faf19fc46ada098deb9c32b1fd866205165f49b800',
    '5f9c95bca3508c24b1d0b1559c83ef5b04445cc4581c8e86d8224eddd09f1157',
    'ec' . 'ff' x 30 . '7f',
    'ed' . 'ff' x 30 . '7f',
    'ee' . 'ff' x 30 . '7f'
    );
ok( !$zero, 'no key of the other side forces a known secret' );
my $theirs = Crypt::Curve25519::curve25519_secret_key( 'y' x 32 );
my $one    = AMOS7::C25519::shared_secret( $mine,
    Crypt::Curve25519::curve25519_public_key($theirs) );
my $two = AMOS7::C25519::shared_secret( $theirs,
    Crypt::Curve25519::curve25519_public_key($mine) );
ok( defined $one && $one eq $two, 'two real sides share one secret' );

## nobody goes around it : src, the programs, the libraries. tests and ##
## trial programs may, they compare with the library                   ##
my @around;
my $top     = "$FindBin::RealBin/../..";
my %checked = map { $ARG => TRUE } qw| C25519.pm Sign.pm |;
my @paths   = ( glob("$top/src/*"), glob("$top/bin/*") );
my @folders = ("$top/data/lib-path/pm/AMOS7");
while ( my $folder = shift @folders ) {
    foreach my $path ( glob "$folder/*" ) {
        push @{ -d $path ? \@folders : \@paths }, $path;
    }
}
foreach my $path (@paths) {
    next if not -f $path;
    my $name = $path =~ s|.*/||r;
    next if $checked{$name} or $name =~ m{^(?:test-|verify-link-upgrade-)};
    open my $fh, '<:raw', $path or next;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $text = <$fh> // '';
    push @around, $name
        if $text =~ m{Crypt::Ed25519::verify\b|curve25519_shared_secret
            |Crypt::Curve25519::shared_secret|Crypt::PK::Ed25519->new
            [^;]*;[^;]*;[^;]*verify_message}x;
    push @around, $name
        if index( $text, 'AMOS7::C25519::' ) >= 0
        and $text !~ m{(?:require|use)\ AMOS7::C25519\b}x;
}
ok( @paths > 5000 && !@around,
    "every place uses the strict check [ @around ]" );

say "weak key tests : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,,,,.,.,..,,,,.,,,,,,,.,,,.,,..,.,,,,,,,,,,,..,,...,...,,.,,,..,,..,,,.,..,,
#BYN6COPHXXD2IKKU64L4IA2ORFRTYPAQIGPAN5G3NFT2XV7ILK3MH6ZD3Q7WJPRAEES2ZAC4FXSXW
#\\\|AFCVLLGLMSMWEBMVKWEJROE23POPU2BS5JDWW24FQ7DJBJXKRAU \ / AMOS7 \ YOURUM ::
#\[7]JSG6KD7SFAHZ4J3PRAWHY7A5OJOXYB7XY7BZE6XLPRJRTDQ33QBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
