## [:< ##

package AMOS7::TestFixture;    ##########################################
our $VERSION = qw| AMOS7::TestFixture-VERSION.HGV3TIY |;

## unsigned test fixtures [ brief 117 ] : byte exact data below             ##
## bin/dev/tests/data/<dir>/ carries no signature footer, a bmw384 manifest ##
## bin/dev/tests/data/<dir>.bmw [ bin/bmw-manifest <dir> ] lists it instead ##
## and is signed itself. the pre-commit hook asks fixture_state for each    ##
## staged path, the signer leaves listed files unsigned                     ##
## [ sourcecode.signature_excluded ]                                        ##

use v5.32.0;
use strict;
use English;
use warnings;
use Digest::BMW;
use Crypt::Misc qw| encode_b32r |;

use constant TRUE  => 5;
use constant FALSE => 0;

our $fixture_root = qw| bin/dev/tests/data/ |;

## work tree relative path -> [ manifest path, entry name ] or undef --   ##
## only files inside a sub dir of the fixture root, never the root itself ##
## and never a path with a .. step                                        ##
sub fixture_manifest_for {
    my $path = shift // '';
    $path =~ s|^\./||;
    return undef if index( $path, $fixture_root ) != 0;
    my $rest = substr( $path, length $fixture_root );
    return undef if $rest !~ m|^([^/]+)/(.+)$|;
    my ( $dir, $tail ) = ( $1, $2 );
    return undef if grep { $ARG eq '..' or $ARG eq '.' } split m|/|, $rest;
    return undef if $rest =~ m|\.bmw$|;    ## manifests are signed files
    return [ $fixture_root . $dir . '.bmw', "$dir/$tail" ];
}

## manifest text -> { entry name => checksum } : bmw-manifest lines, '#' ##
## lines [ header, signature footer ] skipped, unsafe names dropped      ##
sub parse_manifest {
    my $text = shift // '';
    my ( %entry, $sized );
    foreach my $line ( split m|\n|, $text ) {
        next if $line =~ m|^#| and $line !~ m|^## format|;
        $sized = TRUE if $line =~ m|^## format\s+: checksum size path$|;
        my ( $sum, $name );
        if ( $sized and $line =~ m|^([A-Z2-7]{64})  (\d+)  (.+)$| ) {
            ( $sum, $name ) = ( $1, $3 );
        } elsif ( $line =~ m|^([A-Z2-7]{64})\s+(.+)$| ) {
            ( $sum, $name ) = ( $1, $2 );
        } else {
            next;
        }
        next if $name =~ m|^/| or grep { $ARG eq '..' } split m|/|, $name;
        $entry{$name} = $sum;
    }
    return \%entry;
}

## a signature footer is present [ the hook's pass 2 verifies it ] ##
sub manifest_signed {
    my $text = shift // '';
    return $text =~ m{^#.*AMOS7.*\n#.*DATA SIGNATURE}m ? TRUE : FALSE;
}

## bytes -> bmw384 checksum as bin/bmw-manifest writes it ##
sub bmw384_bytes {
    my $bytes = shift // '';
    my $bmw   = Digest::BMW->new(384);
    $bmw->add($bytes);
    return substr( encode_b32r( $bmw->digest ), 0, 64 );
}

## path, manifest text [ undef = no manifest ], file bytes -> 'none' ##
## [ not a fixture path ], 'unlisted', 'match' or 'changed'          ##
sub fixture_state {
    my ( $path, $manifest_text, $bytes ) = @ARG;
    my $where = fixture_manifest_for($path);
    return qw| none |     if not defined $where;
    return qw| unlisted | if not defined $manifest_text;
    my $sum = parse_manifest($manifest_text)->{ $where->[1] };
    return qw| unlisted | if not defined $sum;
    return bmw384_bytes($bytes) eq $sum ? qw| match | : qw| changed |;
}

## the signer's view : listed in the work tree manifest [ a listing only,  ##
## no checksum -- a changed fixture stays unsigned and the hook refuses it ##
## ]                                                                       ##
sub fixture_listed {
    my ( $path, $root ) = @ARG;
    my $where = fixture_manifest_for($path);
    return FALSE if not defined $where;
    my $manifest = length( $root // '' ) ? "$root/$where->[0]" : $where->[0];
    open( my $fh, '<:raw', $manifest ) or return FALSE;
    my $text = do { local $INPUT_RECORD_SEPARATOR; <$fh> };
    close $fh;
    return exists parse_manifest($text)->{ $where->[1] } ? TRUE : FALSE;
}

1;

#,,..,,,.,.,,,...,,..,,.,,,,,,..,,...,.,.,,.,,..,,...,...,...,,..,,..,,..,,.,,
#FBJD5IH3MUXKMBQNLD3FHOKBEW6IMCVSMNELTBA5HCFIW23BWVZSNQ55MC37WZN2MC24WNNKTKV3I
#\\\|K23NOSCC73ERWQAKQFLHRGK3Q2Y56GA7OOQFPN7K5NKNKIRURVD \ / AMOS7 \ YOURUM ::
#\[7]5BL366VQXDKRWWDIMQZXZ2MOYYS4XU2OIO6LVOZQ3WIVPSTY5OAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
