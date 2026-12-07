#!/usr/bin/perl
use v5.24;
use strict;
use English;
use warnings;

## tests for AMOS7::Vault [ data/md/design/VAULT-FORMAT.md ] : round trip,
## wrong secret fails closed, recovery wrap, tamper + rename detection,
## versions, rewrap, generator. runs on a throwaway dir, cheap kdf.
##
## perl bin/test-scripts/test-vault.pl  P7_VAULT_TEST_CRYPT_ARGON2=1 ...
## [ force the Crypt::Argon2 path ]

use FindBin;
use File::Temp qw| tempdir |;
use File::Copy qw| copy |;

##[ global constants ]##
use constant TRUE  => 5;    ##  TRUE.  ##
use constant FALSE => 0;    ##  false  ##

BEGIN { unshift @INC, "$FindBin::RealBin/../../data/lib-path/pm" }

use AMOS7::Vault qw|
    vault_init vault_open vault_unlock vault_rewrap vault_wraps
    entry_save entry_load entry_versions entries_latest vault_verify
    gen_password recovery_code_new recovery_code_normalize
    |;

## force the Crypt::Argon2 fallback : hide CryptX's argon2 ##
if ( $ENV{'P7_VAULT_TEST_CRYPT_ARGON2'} ) {
    require Crypt::KeyDerivation;
    no warnings qw| redefine |;
    undef &Crypt::KeyDerivation::argon2_pbkdf;
}

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $cond, $name ) = @ARG;
    if   ($cond) { $pass++; say "  ok    $name" }
    else         { $fail++; say "  FAIL  $name" }
}

my %kdf = ( t => 1, m => 8192, p => 1 );    ## cheap, test only ##

my $dir      = tempdir( CLEANUP => 1 ) . '/vault';
my $recovery = recovery_code_new();

ok( $recovery =~ m|^([A-Z2-7]{4}-){7}[A-Z2-7]{4}$|, 'recovery code shape' );
ok( recovery_code_normalize( lc $recovery ) eq
        recovery_code_normalize($recovery),
    'recovery code case-insensitive'
);

my $v = vault_init( $dir, "pässphrase one", $recovery, %kdf );
ok( defined $v->{'key'} && length $v->{'key'} == 32, 'init gives a key' );
ok( ( ( CORE::stat $dir )[2] & 0777 ) == 0700,       'vault dir is 0700' );
ok( !eval { vault_init( $dir, 'x', undef, %kdf ); 1 },
    'init refuses an existing vault' );

## entries ##
my $id = entry_save(
    $v, undef,
    {   type     => 'login',
        title    => 'Example',
        url      => 'https://example.org',
        username => 'me',
        password => "s3cret \x{263a} with space",
    }
);
ok( $id =~ m|^[A-Z2-7]{16}$|, 'entry id shape' );

my ($file) = glob "$dir/entries/$id.*.vlt.B32";
ok( ( ( CORE::stat $file )[2] & 0777 ) == 0600, 'entry file is 0600' );
my $raw = do { local ( @ARGV, $RS ) = $file; <> };

sub framed {    ## the inline subroutine frame, one entry per file ##
    my ( $text, $title ) = @ARG;
    ## blank line, ' title', ' :', ' : payload' .., ' :.', blank line ##
    return FALSE if $text !~ m|\A\n| or $text !~ m|\n :\.\n\n\z|;
    my @line = split m|\n|, substr $text, 1;
    return FALSE if shift(@line) ne " .:[ $title ]:." or shift(@line) ne ' :';
    return FALSE if pop(@line) ne ' :.'               or not @line;
    return FALSE if grep { !m|^ : [0A-Z2-7]{75}\z| } @line;
    return FALSE if $line[-1] !~ m{^ : 0*[A-Z2-7]+0*\z};
    return FALSE if grep { length > 78 } @line;
    return TRUE;
}
ok( framed( $raw, 'p7-vault entry' ), 'entry file : framed base32 block' );
ok( framed(
        scalar do { local ( @ARGV, $RS ) = "$dir/vault.key.B32"; <> },
        'p7-vault key'
    ),
    'key file : framed base32 block'
);
## the reader takes the older column-0 frame and reindented copies too ##
{
    my $bin  = join '', map { chr( ( $ARG * 37 ) % 256 ) } 0 .. 199;
    my $text = AMOS7::Vault::_b32_file_text( $bin, 'test' );
    ( my $old = $text ) =~ s|^ ||mg;
    $old =~ s|^(:.*\n)(:\.\n)|$1:\n$2|m;    ## old close : ':' then ':.' ##
    ( my $tabbed = $text ) =~ s|^ |\t  |mg;
    ( my $crlf = $text )   =~ s|\n|\r\n|g;
    ok( AMOS7::Vault::_b32_text_decode($old) eq $bin,
        'reader : older column-0 frame' );
    ok( AMOS7::Vault::_b32_text_decode($tabbed) eq $bin,
        'reader : reindented frame' );
    ok( AMOS7::Vault::_b32_text_decode($crlf) eq $bin,
        'reader : crlf frame' );
    ok( $old =~ m|\n:\n:\.\n\n\z|, 'older frame built as before' );
}
ok( index( $raw, 's3cret' ) == -1 && index( $raw, 'Example' ) == -1,
    'no plaintext in the blob' );

## a fresh handle, as a separate process would see it ##
my ( $v2, $err ) = vault_open($dir);
ok( defined $v2,                                            'open' );
ok( join( ',', vault_wraps($v2) ) eq 'passphrase,recovery', 'both wraps' );
ok( !vault_unlock( $v2, 'wrong' ), 'wrong passphrase fails' );
ok( !defined $v2->{'key'},         'still locked after failure' );
ok( !vault_unlock( $v2, 'pässphrase one', 'recovery' ),
    'passphrase does not open the recovery wrap'
);
ok( vault_unlock( $v2, 'pässphrase one' ), 'passphrase unlocks' );

my ( $record, $load_err ) = entry_load( $v2, $id );
ok( defined $record && $record->{'password'} eq "s3cret \x{263a} with space",
    'round trip incl. unicode'
);

my ($v3) = vault_open($dir);
my $typed = lc $recovery;
$typed =~ tr|-| |;
ok( vault_unlock( $v3, $typed, 'recovery' ), 'recovery code unlocks' );

## versions + delete ##
entry_save( $v2, $id, { %{$record}, password => 'second' } );
my $versions = entry_versions($v2)->{$id};
ok( @{$versions} == 2, 'two versions' );
ok( ( entry_load( $v2, $id ) )[0]{'password'} eq 'second', 'latest wins' );
ok( ( entry_load( $v2, $id, $versions->[0] ) )[0]{'password'} =~ m|^s3cret|,
    'old version still readable' );

my $id_b = entry_save( $v2, undef, { type => 'note', title => 'B' } );
entry_save( $v2, $id_b, { type => 'note', title => 'B', deleted => 1 } );
my ($list) = entries_latest($v2);
ok( @{$list} == 1 && $list->[0]{'id'} eq $id, 'deleted entry hidden' );
($list) = entries_latest( $v2, 1 );
ok( @{$list} == 2, 'deleted entry listed on request' );

## the binary content of a stored file, and writing it back ##
sub read_bin { return AMOS7::Vault::_b32_file_read(shift) }

sub write_bin {
    my ( $path, $bin ) = @ARG;
    open my $out, '>', $path or die;
    print {$out} AMOS7::Vault::_b32_file_text( $bin, 'test' );
    close $out;
}

## tamper : flip one ciphertext byte ##
my ($last) = ( sort glob "$dir/entries/$id.*.vlt.B32" )[-1];
my $orig   = read_bin($last);
my $bent   = $orig;
substr( $bent, 90, 1 ) = chr( ord( substr $bent, 90, 1 ) ^ 1 );
write_bin( $last, $bent );
ok( !defined( ( entry_load( $v2, $id ) )[0] ), 'flipped byte fails' );
write_bin( $last, $orig );
ok( defined( ( entry_load( $v2, $id ) )[0] ), 'restored blob loads' );

## rename : put entry B's blob under entry A's name ##
my ($b_file) = ( sort glob "$dir/entries/$id_b.*.vlt.B32" )[0];
( my $b_version = $b_file ) =~ s|.*/$id_b\.||;
copy( $b_file, "$dir/entries/$id.$b_version" ) or die;
ok( !defined( ( entry_load( $v2, $id ) )[0] ), 'swapped blob fails' );
unlink "$dir/entries/$id.$b_version";

## rewrap : new passphrase, old one stops working ##
vault_rewrap( $v2, 'passphrase', 'new one' );
my ($v4) = vault_open($dir);
ok( !vault_unlock( $v4, 'pässphrase one' ), 'old passphrase gone' );
ok( vault_unlock( $v4,  'new one' ),        'new passphrase unlocks' );
ok( ( entry_load( $v4, $id ) )[0]{'password'} eq 'second',
    'entries untouched by rewrap' );
ok( !eval {
        vault_rewrap( $v4, 'passphrase', undef );
        vault_rewrap( $v4, 'recovery',   undef );
        1;
    },
    'last wrap cannot be removed'
);

my ( $count, $errors ) = vault_verify($v4);
ok( $count == 4 && !@{$errors}, "verify : $count ok" );

## a damaged newest version : the older one stands in, the error is listed ##
my $newest = entry_versions($v4)->{$id}[-1];
( my $bad_version = $newest ) =~ s|^(\d+)|sprintf q{%014d}, $1 + 4200|e;
write_bin( "$dir/entries/$id.$bad_version.vlt.B32", "P7VE\x01truncated" );
my ( $with_bad, $bad_errors ) = entries_latest($v4);
my ($still) = grep { $ARG->{'id'} eq $id } @{$with_bad};
ok( $still && $still->{'record'}{'password'} eq 'second',
    'damaged newest version : older one stands in'
);
ok( @{$bad_errors} == 1, 'damaged version reported' );
my ( undef, $verify_errors ) = vault_verify($v4);
ok( @{$verify_errors} == 1, 'verify reports the damaged version' );
unlink "$dir/entries/$id.$bad_version.vlt.B32";

## no temp files left behind ##
ok( !grep( {m|\.tmp\.|} glob "$dir/entries/* $dir/*" ),
    'no temp files left' );

## cascade : twofish-gcm inside chacha20-poly1305 ##
{
    my $file_c = ( sort glob "$dir/entries/$id.*.vlt.B32" )[-1];
    my $bin_c  = read_bin($file_c);
    my $e      = AMOS7::Vault::_entry_parse($bin_c);
    my ( $salt_c, $nonce_c, $ct_c, $tag_c ) = @{$e}{qw| salt nonce ct tag |};
    my $ad    = join ' ', 'p7-vault-entry 1', @{$e}{qw| vault id version |};
    my $label = 'p7-vault-entry 1';

    my ( $tf_key, $tf_nonce, $cc_key )
        = AMOS7::Vault::_layer_keys( $v4->{'key'}, $salt_c, $label );
    ok( $tf_key ne $cc_key && length $tf_key == 32 && length $tf_nonce == 12,
        'cascade : independent layer keys'
    );

    ## peel the outer layer only : still ciphertext ##
    require Crypt::AuthEnc::ChaCha20Poly1305;
    my $inner
        = Crypt::AuthEnc::ChaCha20Poly1305::chacha20poly1305_decrypt_verify(
        $cc_key, $nonce_c, $ad, $ct_c, $tag_c );
    ok( defined $inner
            && index( $inner, '"type"' ) == -1
            && index( $inner, 'second' ) == -1,
        'cascade : outer layer alone reveals nothing'
    );

    ## a broken chacha20 : the attacker re-seals a tampered inner layer -- ##
    ## twofish-gcm's own tag must still refuse it                          ##
    substr( $inner, 5, 1 ) = chr( ord( substr $inner, 5, 1 ) ^ 1 );
    my ( $ct_t, $tag_t )
        = Crypt::AuthEnc::ChaCha20Poly1305::chacha20poly1305_encrypt_authenticate(
        $cc_key, $nonce_c, $ad, $inner );
    ok( !defined AMOS7::Vault::_cascade_decrypt(
            $v4->{'key'}, $salt_c, $label, $ad, $nonce_c, $ct_t, $tag_t
        ),
        'cascade : inner layer authenticates on its own'
    );

    ## an unknown format is refused with a clear reason ##
    my $f1_dir = tempdir( CLEANUP => 1 );
    write_bin( "$f1_dir/vault.key.B32",
        pack( 'a4 C', 'P7VK', 9 ) . "\0" x 40 );
    my ( undef, $f1_err ) = vault_open($f1_dir);
    ok( ( $f1_err // '' ) =~ m|format 9 not supported|,
        'unknown vault format refused' );

    my $v1_name = "$dir/entries/$id.00000000000001.AAAAAAAA.vlt.B32";
    my $bin_9   = $bin_c;
    substr( $bin_9, 4, 1 ) = chr 9;
    write_bin( $v1_name, $bin_9 );
    my ( undef, $e1_err ) = entry_load( $v4, $id, '00000000000001.AAAAAAAA' );
    ok( ( $e1_err // '' ) =~ m|entry format 9 not supported|,
        'unknown entry format refused' );
    unlink $v1_name;
}

## archive : one file for untrusted copies ##
{
    ## the wrap test above removed the passphrase wrap : put it back. the
    ## refused second removal must have left the recovery wrap in place
    ok( join( ',', vault_wraps($v4) ) eq 'recovery',
        'refused wrap removal leaves the handle intact'
    );
    vault_rewrap( $v4, 'passphrase', 'new one' );

    my $adir    = tempdir( CLEANUP => 1 );
    my $archive = "$adir/vault.archive.B32";
    my $total   = 0;
    $total += @{$ARG} foreach values %{ entry_versions($v4) };

    my ( $count, $size ) = AMOS7::Vault::archive_write( $v4, $archive );
    ok( $count == $total, "archive : all $total versions" );
    ok( framed(
            scalar do { local ( @ARGV, $RS ) = $archive; <> },
            'p7-vault archive'
        ),
        'archive : framed base32 block'
    );

    ## only the archive survives : restore, unlock both ways, verify ##
    my $rdir = "$adir/restored";
    my ($a1) = AMOS7::Vault::archive_open($archive);
    ok( join( ',', vault_wraps( $a1->{'vault'} ) ) eq 'recovery',
        'archive : by default only the recovery code'
    );
    ok( !vault_unlock( $a1->{'vault'}, 'new one' ),
        'archive : the plain passphrase does not open it'
    );
    ok( vault_unlock( $a1->{'vault'}, $recovery, 'recovery' ),
        'archive : the recovery code opens it' );
    my $report = AMOS7::Vault::archive_restore( $a1, $rdir );
    ok( $report->{'added'} == $total && $report->{'key'} eq 'created',
        'archive : restored into an empty directory' );
    my ($r1) = vault_open($rdir);
    ok( vault_unlock( $r1, $recovery, 'recovery' ),
        'restored vault : opens' );
    my ( $r_ok, $r_err ) = vault_verify($r1);
    ok( $r_ok == $total && !@{$r_err}, 'restored vault : every version' );
    my ($r2) = vault_open($rdir);
    ok( vault_unlock( $r2, $recovery, 'recovery' ),
        'restored vault : recovery code' );

    ## the same vault again : nothing replaced, a missing version added ##
    my ($gone) = glob "$rdir/entries/*.vlt.B32";
    unlink $gone;
    my ($a2) = AMOS7::Vault::archive_open($archive);
    vault_unlock( $a2->{'vault'}, $recovery, 'recovery' );
    $report = AMOS7::Vault::archive_restore( $a2, $rdir );
    ok( $report->{'added'} == 1
            && $report->{'same'} == $total - 1
            && $report->{'key'} eq 'kept',
        'archive : merge adds the missing version only'
    );

    ## check : compares, writes nothing ##
    {
        my $check = sub {
            my ($ac) = AMOS7::Vault::archive_open($archive);
            vault_unlock( $ac->{'vault'}, $recovery, 'recovery' );
            return AMOS7::Vault::archive_check( $ac, shift );
        };
        my $bytes = sub {
            join '', map {
                open( my $fh, '<:raw', $ARG ) or die $OS_ERROR;
                local $RS;
                "$ARG\0" . <$fh>;
            } sort glob "$rdir/*.B32 $rdir/entries/*";
        };
        my $before = $bytes->();
        my $c      = $check->($rdir);
        ok( $c->{'vault'} eq 'same'
                && $c->{'ok'} == $total
                && $c->{'same'} == $total
                && !
                grep( { @{ $c->{$ARG} } }
                qw| errors vault_only archive_only conflict | ),
            'check : the same versions'
        );
        ok( $bytes->() eq $before, 'check : nothing written' );

        $c = $check->("$adir/no-vault");
        ok( $c->{'vault'} eq 'none'
                && $c->{'ok'} == $total
                && !-e "$adir/no-vault",
            'check : without a vault, every version decrypted'
        );
        my $odir = "$adir/check-other";
        vault_init( $odir, 'x', undef, %kdf );
        ok( $check->($odir)->{'vault'} eq 'other',
            'check : a different vault is told'
        );

        ## one missing, one bent, one newer ##
        my @names = sort glob "$rdir/entries/*.vlt.B32";
        my %kept  = map { $ARG => read_bin($ARG) } @names[ 0, 1 ];
        unlink $names[0];
        my $bent = $kept{ $names[1] };
        substr( $bent, -1, 1 ) ^= "\1";
        write_bin( $names[1], $bent );
        my ($new_id)
            = entry_save( $r1, undef, { type => 'note', title => 'newer' } );
        $c = $check->($rdir);
        ok( $c->{'same'} == $total - 2
                && @{ $c->{'archive_only'} } == 1
                && @{ $c->{'conflict'} } == 1
                && @{ $c->{'vault_only'} } == 1,
            'check : missing, different and newer versions told apart'
        );
        unlink glob "$rdir/entries/$new_id.*";
        write_bin( $ARG, $kept{$ARG} ) foreach keys %kept;

        ## an entry that does not decrypt, inside an authentic archive ##
        my $e_name = ( split m|/|, $names[1] )[-1];
        my $e_load
            = pack( 'a4 N', 'P7VP', 1 ) . pack( 'C/a N/a', $e_name, $bent );
        my ($ab) = AMOS7::Vault::archive_open($archive);
        vault_unlock( $ab->{'vault'}, $recovery, 'recovery' );
        $ab->{'salt'} = "\2" x 16;
        @{$ab}{qw| nonce ct tag |} = AMOS7::Vault::_cascade_encrypt(
            $v4->{'key'}, $ab->{'salt'},
            'p7-vault-archive 1',
            "p7-vault-archive 1 $v4->{'id'}", $e_load
        );
        $c = AMOS7::Vault::archive_check( $ab, "$adir/no-vault" );
        ok( $c->{'ok'} == 0 && @{ $c->{'errors'} } == 1,
            'check : an unreadable entry is an error'
        );
    }

    ## passphrase + key file : any file, here this test script ##
    my $key_file = $PROGRAM_NAME;
    my $other    = "$FindBin::RealBin/test-ntime.pl";
    my $fsecret  = AMOS7::Vault::file_secret( 'archive phrase', $key_file );
    my ( undef, undef, $fwraps )
        = AMOS7::Vault::archive_write( $v4,
        "$adir/file.B32", { file_secret => $fsecret } );
    ok( join( ',', @{$fwraps} ) eq 'passphrase-file,recovery',
        'key file archive : recovery + passphrase-file wraps'
    );
    my ($af) = AMOS7::Vault::archive_open("$adir/file.B32");
    ok( !vault_unlock(
            $af->{'vault'},
            AMOS7::Vault::file_secret( 'archive phrase', $other ),
            'passphrase-file'
        ),
        'key file archive : another file does not open it'
    );
    ok( !vault_unlock( $af->{'vault'}, 'archive phrase', 'passphrase-file' ),
        'key file archive : the passphrase alone does not open it'
    );
    ok( vault_unlock( $af->{'vault'}, $fsecret, 'passphrase-file' ),
        'key file archive : passphrase + the file open it'
    );
    ok( AMOS7::Vault::git_blob_id($key_file) =~ m|^[A-Z2-7]{32}$|,
        'key file : git blob id for the notes' );

    ## quiet : nothing but random bytes, restored from the file alone ##
    {
        local %AMOS7::Vault::QUIET_KDF = %kdf;
        my $quiet = "$adir/quiet";
        ok( !eval {
                AMOS7::Vault::archive_write( $v4, $quiet, { quiet => 1 } );
                1;
            }
                && !-e $quiet,
            'quiet : refused without a key file, nothing written'
        );
        my ($q_count)
            = AMOS7::Vault::archive_write( $v4, $quiet,
            { quiet => 1, file_secret => $fsecret } );
        ok( $q_count == $total, 'quiet : all versions' );
        my $slurp = sub {
            open( my $fh, '<:raw', shift ) or die $OS_ERROR;
            local $RS;
            return scalar <$fh>;
        };
        my $text  = $slurp->($quiet);
        my @lines = split m|\n|, $text;
        ok( $text =~ m|\A[A-Z2-7\n]+\n\z|
                && !grep( { length $ARG != 76 } @lines[ 0 .. $#lines - 1 ] )
                && length $lines[-1] <= 76,
            'quiet : plain base32 lines of 76 columns'
        );
        my $q_bin = qx|base32 -d $quiet|;
        ok( $CHILD_ERROR == 0
                && length $q_bin == 40960
                && $q_bin eq AMOS7::Vault::_quiet_bytes($quiet),
            'quiet : the base32 command decodes it'
        );
        my $plain = read_bin("$adir/file.B32");
        my $vid   = AMOS7::Vault::_unb32( $v4->{'id'} );
        ok( index( $plain, 'P7VA' ) == 0 && index( $plain, $vid ) > 0,
            'quiet : the ordinary archive does show the marks'
        );
        ok( !grep( { index( $q_bin, $ARG ) >= 0 } $vid,
                qw| P7VA P7VK P7VP passphrase recovery | ),
            'quiet : no magic, vault id or wrap name'
        );
        AMOS7::Vault::archive_write( $v4, "$quiet.2",
            { quiet => 1, file_secret => $fsecret } );
        my $q_two  = AMOS7::Vault::_quiet_bytes("$quiet.2");
        my $common = ( $q_bin ^ $q_two ) =~ tr|\0||;
        ok( $common < 400, 'quiet : two archives share no bytes but chance' );

        ## one refusal for everything that does not open ##
        my %bad = (
            'another file' => [
                $quiet, AMOS7::Vault::file_secret( 'archive phrase', $other )
            ],
            'another passphrase' =>
                [ $quiet, AMOS7::Vault::file_secret( 'no', $key_file ) ],
            'the passphrase alone' => [ $quiet, 'archive phrase' ],
        );
        my %content = (
            'random bytes' => AMOS7::Vault::_random_bytes(40960),
            'cut short'    => substr( $q_bin, 0, 20000 ),
            'a tiny file'  => substr( $q_bin, 0, 20 ),
            'a bent byte'  => $q_bin ^ ( "\0" x 30000 . "\1" ),
        );
        foreach my $name ( sort keys %content ) {
            ( my $bad_file = "$adir/q-$name" ) =~ tr| |_|;
            open( my $fh, '>:raw', $bad_file ) or die $OS_ERROR;
            print {$fh} AMOS7::Vault::_b32( $content{$name} ) . "\n";
            close $fh;
            $bad{$name} = [ $bad_file, $fsecret ];
        }
        foreach my $name ( sort keys %bad ) {
            my ( $none, $q_err )
                = AMOS7::Vault::archive_open_quiet( @{ $bad{$name} } );
            ok( !defined $none && $q_err eq 'does not open',
                "quiet : $name : the one refusal"
            );
        }
        ok( !AMOS7::Vault::archive_quiet($archive)
                && AMOS7::Vault::archive_quiet($quiet),
            'quiet : told apart from the framed form'
        );

        my ($aq)     = AMOS7::Vault::archive_open_quiet( $quiet, $fsecret );
        my $qdir     = "$adir/quiet-restored";
        my $q_report = AMOS7::Vault::archive_restore( $aq, $qdir );
        my ($rq)     = vault_open($qdir);
        ok( $q_report->{'added'} == $total
                && vault_unlock( $rq, $fsecret, 'passphrase-file' ),
            'quiet : restored into an empty directory, opens'
        );
        my ( $q_ok, $q_errors ) = vault_verify($rq);
        ok( $q_ok == $total && !@{$q_errors},
            'quiet : every version decrypts'
        );
    }
    ok( $AMOS7::Vault::QUIET_KDF{'t'} == 3
            && $AMOS7::Vault::QUIET_KDF{'m'} == 262144
            && $AMOS7::Vault::QUIET_KDF{'p'} == 1,
        'quiet : the fixed argon2id cost is part of the format'
    );

    ## keeping the plain passphrase : on request ##
    AMOS7::Vault::archive_write( $v4, "$adir/plain.B32",
        { keep_passphrase => 1 } );
    my ($ap) = AMOS7::Vault::archive_open("$adir/plain.B32");
    ok( vault_unlock( $ap->{'vault'}, 'new one' ),
        'archive with -p : the passphrase opens it'
    );

    ## tampering ##
    my $a_bin = read_bin($archive);
    substr( $a_bin, -40, 1 ) = chr( ord( substr $a_bin, -40, 1 ) ^ 1 );
    write_bin( "$adir/bent.B32", $a_bin );
    my ($a3) = AMOS7::Vault::archive_open("$adir/bent.B32");
    vault_unlock( $a3->{'vault'}, $recovery, 'recovery' );
    ok( !defined( ( AMOS7::Vault::archive_records($a3) )[0] ),
        'archive : flipped byte fails' );

    ## a crafted archive naming '../' : authenticated, still refused ##
    my $payload
        = pack( 'a4 N', 'P7VP', 1 ) . pack( 'C/a N/a', '../evil', 'x' );
    $payload .= "\0" x ( 13312 - length $payload );
    my $salt_e = "\1" x 16;
    my ( $n_e, $c_e, $t_e ) = AMOS7::Vault::_cascade_encrypt(
        $v4->{'key'}, $salt_e,
        'p7-vault-archive 1',
        "p7-vault-archive 1 $v4->{'id'}", $payload
    );
    write_bin(
        "$adir/evil.B32",
        pack(
            'a4 C N/a a16 a12 a16',
            'P7VA',  1,    read_bin("$dir/vault.key.B32"),
            $salt_e, $n_e, $t_e
            )
            . $c_e
    );
    my ($a4) = AMOS7::Vault::archive_open("$adir/evil.B32");
    vault_unlock( $a4->{'vault'}, $recovery, 'recovery' );
    ok( !eval {
            AMOS7::Vault::archive_restore( $a4, "$adir/evil-target" );
            1;
        }
            && !-e "$adir/evil-target"
            && !-e "$adir/evil",
        'archive : a path name is refused, nothing written'
    );

    ## size classes : 1 and 15 entries look alike, past the class x3 ##
    my %sizes;
    foreach my $n ( 1, 15, 30 ) {
        my $sdir = "$adir/size-$n";
        my $sv   = vault_init( $sdir, 'size', undef, %kdf );
        entry_save( $sv, undef, { type => 'note', title => "n$ARG" } )
            foreach 1 .. $n;
        my $sfile = "$adir/size-$n.B32";
        AMOS7::Vault::archive_write( $sv, $sfile, { keep_passphrase => 1 } );
        $sizes{$n} = length read_bin($sfile);

        ## a different vault : refused ##
        if ( $n == 1 ) {
            my ($a5) = AMOS7::Vault::archive_open($archive);
            vault_unlock( $a5->{'vault'}, $recovery, 'recovery' );
            ok( !eval { AMOS7::Vault::archive_restore( $a5, $sdir ); 1 }
                    && $EVAL_ERROR =~ m|different vault|,
                'archive : a different vault is refused'
            );
        }
    }
    ok( $sizes{1} == $sizes{15}, 'archive : 1 and 15 entries, same size' );
    ok( $sizes{30} > 2 * $sizes{15}, 'archive : past the class, x3' );
}

## network time ##
my $now_ntime = AMOS7::Vault::ntime_now();
ok( abs(AMOS7::Vault::ntime_b32_to_unix(
            AMOS7::Vault::ntime_b32($now_ntime)
        ) - time
    ) < 2,
    'ntime b32 round trip'
);
my $latest = entry_versions($v4)->{$id}[-1];
ok( abs( AMOS7::Vault::version_to_unix($latest) - time ) < 60,
    'version name carries ntime' );
my ($rec_now) = entry_load( $v4, $id );
ok( abs( AMOS7::Vault::ntime_b32_to_unix( $rec_now->{'updated'} ) - time )
        < 60,
    'updated is ntime b32'
);
my $created = unpack( 'x15 Q>', read_bin("$dir/vault.key.B32") );
ok( abs( AMOS7::NTIME::ntime_to_unix($created) - time ) < 60,
    'created is ntime' );

## harmony : what people see and what names files is_true ##
{
    require AMOS7::Assert::Truth;
    my $true = sub { AMOS7::Assert::Truth::is_true(shift) ? 1 : 0 };

    my @codes = map { recovery_code_new() } 1 .. 20;
    ok( !grep( { !$true->($ARG) || !$true->( recovery_code_normalize($ARG) ) }
            @codes ),
        'harmony : recovery codes, grouped and plain'
    );
    ok( !grep( { !$true->($ARG) } map { gen_password(20) } 1 .. 20 ),
        'harmony : generated passwords' );
    ok( $true->( $v4->{'id'} ), 'harmony : vault id' );

    my $all = entry_versions($v4);
    ok( !grep( { !$true->($ARG) } keys %{$all} ), 'harmony : entry ids' );
    ok( !grep( { !$true->( ( split m|\.|, $ARG )[1] ) }
            map {@$ARG} values %{$all} ),
        'harmony : version tails'
    );
}

## generator ##
my $gen = gen_password(24);
ok( length $gen == 24, 'generator length' );
ok( $gen        =~ m|[a-z]|
        && $gen =~ m|[A-Z]|
        && $gen =~ m|\d|
        && $gen =~ m|[^a-zA-Z0-9]|,
    'generator uses every class'
);
ok( gen_password( 16, 'a9' ) =~ m|^[a-z0-9]{16}$|, 'generator classes' );

say '';
say "  $pass passed, $fail failed  [ perl $^V ]";
exit( $fail ? 1 : 0 );

#,,,,,,..,...,,..,,..,.,.,..,,.,.,,.,,.,,,.,,,..,,...,...,.,.,.,,,.,.,,.,,,,.,
#IPTCXSQTR7XHPWAWLOVL6UD543U25MKH2D7YN3YMVAPBR7C2IJMWX4YJJJKIWHACHO4W6U56L7EXI
#\\\|BJBKBBW64ESHIH3E4ZHKUEMZXQQJKMUSC6WS7YP5CR4AIUTHM6Z \ / AMOS7 \ YOURUM ::
#\[7]KM5USHZBIX6XTZ337TJMRL5Q5DJXTUYIW53JTYM26OCS5S5PEKAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
