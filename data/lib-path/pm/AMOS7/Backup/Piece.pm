## [:< ##

package AMOS7::Backup::Piece;    ############################################

## one sealed backup piece : anybody with the public recovery key can seal,
## only its private half opens. format : data/md/design/AUTO-BACKUP.md
##
## a fresh curve25519 key per piece gives the 64 key bytes of the n7fs content
## suite [ twofish-ctr inside, chacha20-poly1305 outside, in chunks ]. its
## chunk nonces are fixed per index : they are safe only because no two pieces
## share a key. the whole head goes into the key derivation, so a changed head
## opens nothing. the ed25519 signature says which machine made the piece :
## sealing alone proves no origin

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use constant TRUE  => 5;
use constant FALSE => 0;

use Exporter;
use base qw| Exporter |;
use vars qw| @EXPORT_OK $VERSION |;

our $VERSION = qw| AMOS7::Backup::Piece-VERSION.KRCVDCA |;

@EXPORT_OK = qw| recovery_keypair piece_seal piece_check piece_open
    piece_id |;

use Crypt::Curve25519 ();
use AMOS7::N7FS       qw| random_bytes refuse ntime_now |;
use AMOS7::N7FS::Seal qw| seal_bytes open_sealed_bytes |;
use AMOS7::N7FS::Sign qw| verify |;
use AMOS7::N7FS::Sum  qw| bmw384_bytes bmw_b32 |;

use constant MAGIC       => "P7BK\x01";
use constant LABEL       => 'p7 backup piece:0001';
use constant CHUNK_SIZE  => 1024 * 1024;
use constant MAX_CONTENT => 64 * 1024 * 1024;         ## larger : by range ##
use constant TAG_SIZE    => 16;
use constant MAX_FIELDS  => 64 * 1024;

## head [ longest set name ], fields, content, a tag per chunk, signature ##
use constant MAX_PIECE => 149 + 4 + MAX_FIELDS + MAX_CONTENT + 64
    + TAG_SIZE * ( 2 + ( MAX_FIELDS + MAX_CONTENT ) / CHUNK_SIZE );

my $SET_RE = qr{\A[a-z][a-z0-9-]{0,31}\z};
my %KIND   = map { $ARG => TRUE } qw| whole range gone |;
my %FIELD
    = map { $ARG => TRUE } qw| kind path source offset mode mtime pack |;

## overwrites the buffer itself. copies perl or a library made are out of ##
## reach : a long-running process seals in a short-lived child            ##
sub _wipe {
    foreach my $ref (@ARG) {
        substr( $ref->$*, 0 ) = "\0" x length $ref->$* if defined $ref->$*;
    }
    return;
}

sub _public { return Crypt::Curve25519::curve25519_public_key(shift) }

sub recovery_keypair {
    my $secret = Crypt::Curve25519::curve25519_secret_key( random_bytes(32) );
    return ( $secret, _public($secret) );
}

## which recovery key a piece was sealed to, without naming the key itself ##
sub _key_mark {
    return
        substr( bmw384_bytes( "p7 backup recovery key v1\0" . shift ), 0,
        16 );
}

sub _piece_keys {
    my ( $secret, $peer, $public, $head ) = @ARG;
    my $shared
        = Crypt::Curve25519::curve25519_shared_secret( $secret, $peer );
    refuse('backup piece : weak public key')
        if not defined $shared
        or length $shared != 32
        or $shared eq "\0" x 32;
    ## fixed lengths first, the head last : no two inputs read the same ##
    my $keys = join '', map {
        substr(
            bmw384_bytes(
                "p7 backup piece $ARG key v1\0" . $shared . $public . $head
            ),
            0, 32
        )
    } qw| inner outer |;
    _wipe( \$shared );
    return $keys;
}

sub _fields_pack {
    my $fields = shift;
    my $out    = pack qw| n |, scalar keys %{$fields};
    foreach my $name ( sort keys %{$fields} ) {
        my $value = $fields->{$name};
        refuse( 'backup piece : unknown field [ %s ]', $name )
            if not $FIELD{$name};
        refuse( 'backup piece : field %s is not plain bytes', $name )
            if not defined $value
            or ref $value
            or not utf8::downgrade( $value, TRUE )
            or length $value > 65535;
        $out .= pack 'n/a* n/a*', $name, $value;
    }
    return $out;
}

sub _fields_check {
    my $fields = shift;
    refuse('backup piece : unknown kind')
        if not $KIND{ $fields->{'kind'} // '' };
    refuse('backup piece : no absolute path')
        if ( $fields->{'path'} // '' ) !~ m{\A/[^\0]*\z};
    refuse('backup piece : parent directory in the path')
        if $fields->{'path'} =~ m{(?:\A|/)\.\.(?:/|\z)};
    foreach my $name (qw| offset mtime |) {
        refuse( 'backup piece : %s is not a number', $name )
            if exists $fields->{$name}
            and $fields->{$name} !~ m|\A\d{1,18}\z|;
    }
    refuse('backup piece : bad mode')
        if exists $fields->{'mode'}
        and $fields->{'mode'} !~ m|\A[0-7]{4}\z|;
    refuse('backup piece : unknown packing')
        if exists $fields->{'pack'}
        and $fields->{'pack'} ne qw| zlib |;
    refuse('backup piece : a range needs its offset')
        if $fields->{'kind'} eq qw| range |
        and not exists $fields->{'offset'};
    return $fields;
}

## { set, fields => { kind, path, source, .. }, content, recovery_public, ##
## signer [ AMOS7::N7FS::Sign ], ntime }  ->  the piece                   ##
sub piece_seal {
    my %opt     = @ARG;
    my $set     = $opt{'set'}             // '';
    my $public  = $opt{'recovery_public'} // '';
    my $content = $opt{'content'}         // '';
    my $signer  = $opt{'signer'} // refuse('backup piece : no signer');
    my $ntime   = $opt{'ntime'}  // int ntime_now();
    refuse('backup piece : bad set name') if $set   !~ $SET_RE;
    refuse('backup piece : bad ntime')    if $ntime !~ m|\A\d{1,17}\z|;
    refuse('backup piece : recovery key is not 32 bytes')
        if length $public != 32;
    refuse('backup piece : content is not bytes')
        if not utf8::downgrade( $content, TRUE );
    refuse('backup piece : content too large, send it by range')
        if length $content > MAX_CONTENT;

    my $fields = _fields_pack( _fields_check( $opt{'fields'} // {} ) );
    refuse('backup piece : fields too large') if length $fields > MAX_FIELDS;
    my $plain = pack( 'N/a*', $fields ) . $content;

    my ( $once, $once_public ) = recovery_keypair();
    my $head = MAGIC . pack 'n/a* n/a* Q> a16 a32 a32', LABEL, $set, $ntime,
        _key_mark($public), $signer->public, $once_public;
    my $keys = _piece_keys( $once, $public, $public, $head );
    _wipe( \$once );

    my $piece = $head;
    my $last  = int( ( length($plain) - 1 ) / CHUNK_SIZE );
    foreach my $chunk ( 0 .. $last ) {
        $piece
            .= seal_bytes( $keys,
            substr( $plain, $chunk * CHUNK_SIZE, CHUNK_SIZE ),
            qw| content |, '', 0, $chunk, $chunk == $last );
    }
    _wipe( \$keys );
    my $signature = $signer->sign( _signed($piece) );
    refuse('backup piece : no signature')
        if length( $signature // '' ) != 64;
    return $piece . $signature;
}

sub _signed { return LABEL . "\0" . bmw384_bytes(shift) }

## the BMW of the whole piece : a holder confirms with it, without a key ##
sub piece_id { return bmw_b32( bmw384_bytes(shift) ) }

## head and signature, needs no secret. signers : the accepted public keys ##
sub piece_check {
    my ( $piece, %opt ) = @ARG;
    $piece //= '';
    refuse('backup piece : too large') if length $piece > MAX_PIECE;
    refuse('backup piece : bad magic or format')
        if substr( $piece, 0, length MAGIC ) ne MAGIC;
    my $at   = length MAGIC;
    my $text = sub {
        refuse('backup piece : truncated') if length $piece < $at + 2;
        my $length = unpack qw| n |, substr( $piece, $at, 2 );
        refuse('backup piece : truncated')
            if length $piece < $at + 2 + $length;
        my $value = substr $piece, $at + 2, $length;
        $at += 2 + $length;
        return $value;
    };
    refuse('backup piece : wrong label') if $text->() ne LABEL;
    my $set = $text->();
    refuse('backup piece : bad set name') if $set !~ $SET_RE;
    my $fixed = 8 + 16 + 32 + 32;
    refuse('backup piece : truncated')
        if length $piece < $at + $fixed + TAG_SIZE + 1 + 64;
    my ( $ntime, $key_mark, $signer, $once ) = unpack 'Q> a16 a32 a32',
        substr( $piece, $at, $fixed );
    $at += $fixed;

    ## the list first : a stranger's piece costs no hashing ##
    refuse('backup piece : signer is not accepted')
        if not grep { $ARG eq $signer } @{ $opt{'signers'} // [] };

    my $signed = substr $piece, 0, -64;
    refuse('backup piece : signature does not match')
        if not verify( $signer, _signed($signed), substr( $piece, -64 ) );
    refuse( 'backup piece : of set %s, expected %s', $set, $opt{'set'} )
        if defined $opt{'set'}
        and $set ne $opt{'set'};

    return {
        'set'      => $set,
        'ntime'    => $ntime,
        'key_mark' => $key_mark,
        'signer'   => $signer,
        'once'     => $once,
        'head'     => substr( $piece,  0, $at ),
        'sealed'   => substr( $signed, $at ),
        'id'       => piece_id($piece)
    };
}

## ( piece, secret => .., signers => [ .. ], set => .. ) -> the check's ##
## record with fields and content                                       ##
sub piece_open {
    my ( $piece, %opt ) = @ARG;
    my $record = piece_check( $piece, %opt );
    my $secret = $opt{'secret'} // '';
    refuse('backup piece : recovery secret is not 32 bytes')
        if length $secret != 32;
    my $public = _public($secret);
    refuse('backup piece : sealed to another recovery key')
        if $record->{'key_mark'} ne _key_mark($public);

    my $keys = _piece_keys( $secret, $record->{'once'}, $public,
        $record->{'head'} );
    my $sealed = delete $record->{'sealed'};
    my $step   = CHUNK_SIZE + TAG_SIZE;
    my $last   = int( ( length($sealed) - 1 ) / $step );
    my $plain  = '';
    my $opened = eval {
        foreach my $chunk ( 0 .. $last ) {
            $plain
                .= open_sealed_bytes( $keys,
                substr( $sealed, $chunk * $step, $step ),
                qw| content |, '', 0, $chunk, $chunk == $last );
        }
        TRUE;
    };
    my $error = $EVAL_ERROR;
    _wipe( \$keys );
    die $error if not $opened;
    delete @{$record}{qw| head once |};

    refuse('backup piece : bad fields') if length $plain < 4;
    my $size = unpack qw| N |, substr( $plain, 0, 4 );
    refuse('backup piece : bad fields')
        if $size > MAX_FIELDS
        or length $plain < 4 + $size;
    refuse('backup piece : content too large')
        if length($plain) - 4 - $size > MAX_CONTENT;
    my ( $count, @pairs )
        = eval { unpack 'n (n/a* n/a*)*', substr( $plain, 4, $size ) };
    my %fields = @pairs;
    refuse('backup piece : bad fields')
        if @pairs != 2 * ( $count // -1 )
        or _fields_pack( \%fields ) ne substr( $plain, 4, $size );

    $record->{'fields'}  = _fields_check( \%fields );
    $record->{'content'} = substr $plain, 4 + $size;
    return $record;
}

1;

#,,..,.,,,.,,,.,,,..,,..,,..,,...,,.,,.,.,,..,..,,...,...,,.,,,.,,,,,,,,,,,,,,
#RFE4A7LHKGYELNNB4HTAB4IO6JGA2OMXWD45LHD6VV72D3R5O534QRTNYP2YCCO37JEE5F3PV3PAA
#\\\|3CZGPMFYHLVKEF7I26QXDMZJY7MX42RPMJLZZKZHSR54WG574VM \ / AMOS7 \ YOURUM ::
#\[7]AEVX5ZZUY6OOVW67PSTJ7AJ7RIUFEEF45G74COKXYUKIDTHPP2BY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
