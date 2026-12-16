#!/usr/bin/env perl

use v5.32.0;
use strict;
use English;
use warnings;

## AMOS7::Backup::Piece : seal to the public recovery key, open with the
## private one, refuse every changed byte. touches no file.

use FindBin qw| $RealBin |;
use lib "$RealBin/../../data/lib-path/pm";
use AMOS7::N7FS::Sign    qw| seed_signer new_seed |;
use AMOS7::N7FS          qw| signed_record_pack |;
use AMOS7::Backup::Piece qw| recovery_keypair piece_seal piece_check
    piece_open piece_id |;

my ( $pass, $fail ) = ( 0, 0 );

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $cond ? $pass++ : $fail++;
    say $cond ? 'ok   - ' : 'FAIL - ', $label;
}

sub refused (&$$) {
    my ( $code, $re, $label ) = @ARG;
    my $lived = eval { $code->(); 1 };
    ok( !$lived && $EVAL_ERROR =~ $re, $label );
    say "       $EVAL_ERROR" if not $lived and $EVAL_ERROR !~ $re;
}

my ( $secret, $public ) = recovery_keypair();
my $signer = seed_signer( new_seed() );
my $path   = "/home/x/.n/private-notes/host-\xc3\xa4 name.md";
my %base   = (
    'set'    => 'memory',
    'fields' => {
        'kind'   => 'whole',
        'path'   => $path,
        'source' => 'test-host',
        'mode'   => '0600',
        'mtime'  => '1765000000'
    },
    'content'         => "some note\n\0binary\xff",
    'recovery_public' => $public,
    'signer'          => $signer,
);
my %open = ( 'secret' => $secret, 'signers' => [ $signer->public ] );

my $piece  = piece_seal(%base);
my $record = piece_open( $piece, %open, 'set' => 'memory' );
ok( $record->{'content'} eq $base{'content'}, 'content comes back' );
ok( join( '|',
        map {"$ARG=$record->{'fields'}{$ARG}"}
        sort keys %{ $record->{'fields'} } ) eq join( '|',
        map {"$ARG=$base{'fields'}{$ARG}"} sort keys %{ $base{'fields'} } ),
    'fields come back'
);
ok( $record->{'set'} eq 'memory' && $record->{'ntime'} =~ m|^\d{13,14}$|,
    'set and ntime' );
ok( $record->{'id'} eq piece_id($piece), 'the id needs no key' );
ok( index( $piece, 'host-' ) < 0
        && index( $piece, 'private-notes' ) < 0
        && index( $piece, 'some note' ) < 0
        && index( $piece, 'test-host' ) < 0,
    'neither path, host nor content is readable'
);
{
    my @once = map {
        piece_check(
            piece_seal( %base, 'ntime' => 1 ),
            'signers' => [ $signer->public ]
        )->{'once'}
    } 1 .. 2;
    ok( $once[0] ne $once[1], 'a new key for every piece' );
}

## sizes around the chunk border [ the field block comes first ] ##
my $mib = 1024 * 1024;
my $overhead;
{
    my $empty = piece_open( piece_seal( %base, 'content' => '' ), %open );
    ok( $empty->{'content'} eq '', 'an empty file' );
    my $bare = length( piece_seal( %base, 'content' => '' ) );
    $overhead = $bare - 5 - ( 2 + 20 ) - ( 2 + 6 ) - 88 - 16 - 64;
}
foreach my $size (
    $mib - $overhead - 1,
    $mib - $overhead,
    $mib - $overhead + 1,
    2 * $mib - $overhead,
    3 * $mib + 7
) {
    my $content
        = substr( join( '', 'a' .. 'zz' ) x ( $size / 1000 + 1 ), 0, $size );
    my $back = eval {
        piece_open( piece_seal( %base, 'content' => $content ), %open );
    };
    ok( defined $back && $back->{'content'} eq $content, "$size bytes" );
}

## every byte counts : with the signature, and without its protection ##
my $bad = 0;
foreach my $at ( 0 .. length($piece) - 1 ) {
    my $changed = $piece;
    substr( $changed, $at, 1 ) ^.= "\x01";
    $bad++ if eval { piece_open( $changed, %open ); 1 };
}
ok( $bad == 0, 'each changed byte is refused' );

sub signed_again {
    my $body = shift;
    return $body
        . $signer->sign(
        "p7 backup piece:0001\0" . AMOS7::N7FS::Sum::bmw384_bytes($body) );
}
ok( defined
        eval { piece_open( signed_again( substr $piece, 0, -64 ), %open ); },
    'signing again by hand works [ the next check means something ]'
);
$bad = 0;
foreach my $at ( 0 .. length($piece) - 65 ) {
    my $body = substr $piece, 0, -64;
    substr( $body, $at, 1 ) ^.= "\x01";
    $bad++ if eval { piece_open( signed_again($body), %open ); 1 };
}
ok( $bad == 0, 'a changed and newly signed piece is refused by the seal' );

my $long = piece_seal( %base, 'content' => 'x' x ( 2 * $mib ) );
my $head = length($long) - 64 - ( 2 * $mib + $overhead ) - 3 * 16;
my $step = $mib + 16;
my $cut  = signed_again( substr $long, 0, $head + 2 * $step );
refused { piece_open( $cut, %open ) } qr{authentication},
    'a piece without its last chunk is refused';
my $swapped = substr $long, 0, -64;
substr( $swapped, $head, 2 * $step )
    = substr( $swapped, $head + $step, $step )
    . substr( $swapped, $head,         $step );
refused { piece_open( signed_again($swapped), %open ) } qr{authentication},
    'swapped chunks are refused';
$bad = 0;

foreach my $length ( 0 .. length($piece) - 1 ) {
    $bad++ if eval { piece_open( substr( $piece, 0, $length ), %open ); 1 };
}
ok( $bad == 0, 'each shortened piece is refused' );
refused { piece_open( $piece . 'x', %open ) } qr{signature},
    'an appended byte is refused';

## made by an accepted machine, but malformed : refused in plain words ##
my $crafted = sub {
    my $plain = shift;
    my ( $once, $once_public ) = recovery_keypair();
    my $head = substr( $piece, 0, $head - 32 ) . $once_public;
    my $keys
        = AMOS7::Backup::Piece::_piece_keys( $once, $public, $public, $head );
    my $last = int( ( length($plain) - 1 ) / $mib );
    return signed_again(
        join '',
        $head,
        map {
            AMOS7::N7FS::Seal::seal_bytes( $keys,
                substr( $plain, $ARG * $mib, $mib ),
                'content', '', 0, $ARG, $ARG == $last )
        } 0 .. $last
    );
};
my $pair       = sub { return pack 'n/a* n/a*', @ARG };
my $good       = $pair->( 'kind', 'whole' ) . $pair->( 'path', '/x' );
my $with_block = sub {
    return $crafted->( pack( 'N/a*', shift ) . ( shift // 'content' ) );
};
ok( piece_open( $with_block->( pack( 'n', 2 ) . $good ), %open )->{'content'}
        eq 'content',
    'a piece built by hand opens [ the next ones count ]'
);
my $bad_fields = qr{bad fields};
refused {
    piece_open( $with_block->( pack( 'n', 2 ) . $good . "\0" ), %open )
}
$bad_fields, 'a byte after the fields';
refused {
    piece_open(
        $with_block->( pack( 'n', 3 ) . $good . $pair->( 'kind', 'whole' ) ),
        %open
    )
}
$bad_fields, 'a field given twice';
refused { piece_open( $with_block->( pack( 'n', 3 ) . $good ), %open ) }
$bad_fields, 'a wrong field count';
refused { piece_open( $crafted->( pack( 'N', 2**32 - 1 ) . 'x' ), %open ) }
$bad_fields, 'a field size beyond the piece';
my $limit = 64 * $mib;
refused {
    piece_open( $with_block->( pack( 'n', 2 ) . $good, 'x' x ( $limit + 1 ) ),
        %open )
}
qr{too large}, 'one byte over 64 MiB is refused when opening';
refused { piece_seal( %base, 'content' => 'x' x ( $limit + 1 ) ) }
qr{too large}, 'and when sealing';
ok( length(
        piece_open( piece_seal( %base, 'content' => 'x' x $limit ), %open )
            ->{'content'}
    ) == $limit,
    'exactly 64 MiB works'
);
refused { piece_check( 'P7BK' . "\x01" x ( $limit + 2 * $mib ) ) }
qr{too large}, 'an oversized piece is refused before it is read';
{
    my $verified = 0;
    no warnings qw| redefine |;
    local *AMOS7::Backup::Piece::verify = sub { $verified++; return 5 };
    eval { piece_check( $piece, 'signers' => [] ) };
    ok( $verified == 0, 'the signer list comes before the signature check' );
}

## the signature of one kind is none of the other ##
ok( !AMOS7::N7FS::Sign::verify(
        $signer->public,
        substr( $piece, 0, -64 ),
        substr( $piece, -64 )
    ),
    'the signature is bound to its label, not to the bare bytes'
);

## keys, signers, sets ##
my ($other) = recovery_keypair();
refused { piece_open( $piece, %open, 'secret' => $other ) }
qr{another recovery key}, 'another private key is refused';
my $stranger = seed_signer( new_seed() );
refused { piece_open( piece_seal( %base, 'signer' => $stranger ), %open ) }
qr{signer is not accepted}, 'a piece of an unknown machine is refused';
refused { piece_open( $piece, 'secret' => $secret ) }
qr{signer is not accepted}, 'without a list no signer is accepted';
refused { piece_open( $piece, %open, 'set' => 'logins' ) }
qr{expected logins}, 'a piece of another set is refused';
ok( piece_check( $piece, 'signers' => [ $signer->public ] )->{'set'} eq
        'memory',
    'a check works without the private key'
);
refused { piece_seal( %base, 'recovery_public' => "\0" x 32 ) } qr{weak},
    'a weak public key is refused';
my $n7fs = signed_record_pack( 'meta', { 'a' => 1 }, $signer, 3 );
refused { piece_check( $n7fs, 'signers' => [ $signer->public ] ) } qr{magic},
    'an n7fs record is no backup piece';
refused { AMOS7::N7FS::signed_record_parse( 'meta', $piece ) } qr{magic},
    'a backup piece is no n7fs record';

## input ##
my $with = sub {
    return piece_seal( %base, 'fields' => { %{ $base{'fields'} }, @ARG } );
};
refused { $with->( 'path' => 'notes.md' ) } qr{absolute}, 'a relative path';
refused { $with->( 'path' => '/a/../b' ) } qr{parent},    'a path with ..';
refused { $with->( 'kind' => 'range' ) } qr{offset}, 'a range without offset';
refused { $with->( 'color' => 'x' ) } qr{unknown field}, 'an unknown field';
refused { $with->( 'path'  => "/\x{2192}" ) } qr{plain bytes},
    'wide characters';
refused { piece_seal( %base, 'set' => 'a/b' ) } qr{set name},
    'a bad set name';
refused { piece_seal( %base, 'signer' => undef ) } qr{no signer},
    'no piece without a signer';
ok( piece_open( $with->( 'kind' => 'range', 'offset' => 4096 ), %open )
        ->{'fields'}{'offset'} == 4096,
    'a range keeps its offset'
);

say "backup piece tests : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,,..,.,.,,,.,,..,...,,,,,,,.,,.,,,,.,...,..,,...,...,.,,,,,.,,..,.,,,.,,,
#IPIL5CJOANWA3P2EZCNL72TKWM3EWYFUDYZT3VBBYC6FVLGPJYHT4YDXEFBVZ4XYZ4GW4N4F5HWHS
#\\\|ZT4LBTXXKBR43VWNKSXO2KNLAEOOMIZX7JI2AVPWWLD3YIIW7YT \ / AMOS7 \ YOURUM ::
#\[7]WBNXVGQDPGI4CVAWA6B726VFQVUL6RBKCBSJGL6FA5B3ZLAV2ECY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
