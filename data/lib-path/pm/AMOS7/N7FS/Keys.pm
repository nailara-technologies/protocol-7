## [:< ##

package AMOS7::N7FS::Keys;    ##############################################

## sealed replica root keys : argon2id file protection and os entropy.

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use Exporter;
use base qw| Exporter |;
use vars qw| @EXPORT_OK $VERSION |;

our $VERSION = qw| AMOS7::N7FS::Keys-VERSION.R6ZRO7Y |;

@EXPORT_OK = qw| root_init root_open root_convert root_passphrase
    vault_note_load vault_note_save |;

use JSON::PP;
use Crypt::KeyDerivation qw| argon2_pbkdf |;
use AMOS7::N7FS          qw| b32 unb32 random_bytes read_file write_new_file
    make_dirs refuse |;
use AMOS7::N7FS::Sign qw| seed_signer |;
use AMOS7::N7FS::Sum  qw| bmw384_bytes |;

my $JSON = AMOS7::N7FS::json_codec();

sub root_passphrase {
    my %opt = @_;
    if ( defined $opt{'pass_fd'} ) {
        open( my $fh, '<&', $opt{'pass_fd'} )
            or refuse( 'cannot read passphrase fd : %s', $OS_ERROR );
        my $pass = <$fh> // '';
        $pass =~ s|\r?\n\z||;
        close $fh;
        return $pass;
    }
    require Term::ReadKey;
    require POSIX;
    POSIX::tcflush( fileno(STDIN), POSIX::TCIFLUSH() ) if -t STDIN;
    ## a terminal gets the AMOS7::TERM prompt [ frame, stars ] like every
    ## other passphrase prompt ; a pipe keeps the plain read below. no input
    ## timeout by default : n7fs runs are long and often started in a tmux
    ## session the owner attaches to later -- nothing proceeds without the
    ## passphrase anyway. N7FS_PASSPHRASE_TIMEOUT=<seconds> sets one
    if ( -t STDIN ) {
        require AMOS7::TERM;
        my $timeout = $ENV{'N7FS_PASSPHRASE_TIMEOUT'} // 0;
        $timeout = 0 if $timeout !~ m|\A\d{1,3}\z|;
        my ( $pass, $aborted )
            = AMOS7::TERM::read_password_single(
            ( $opt{'prompt'} // 'root passphrase' ),
            undef, 0, $timeout );
        refuse('passphrase input aborted') if $aborted or not defined $pass;
        ## close the prompt block in the house style : the next output
        ## [ progress, an ssh error from a holder ] starts on its own ':' line
        ## instead of under the stars
        print { $AMOS7::TERM::TTY_OUTPUT // *STDERR } ":\n";
        return $pass;
    }
    print {*STDERR} ( $opt{'prompt'} // 'root passphrase' ), ' : ';
    Term::ReadKey::ReadMode(qw| noecho |);
    my $pass = <STDIN> // '';
    Term::ReadKey::ReadMode(qw| restore |);
    print STDERR "\n";
    $pass =~ s|\r?\n\z||;
    return $pass;
}

sub _pack {
    my ( $secret, $salt, $params ) = @_;
    my $head = $JSON->encode(
        {   qw| kdf |  => qw| argon2id |,
            qw| t |    => $params->{'t'},
            qw| m |    => $params->{'m'},
            qw| p |    => $params->{'p'},
            qw| salt | => b32($salt),
        }
    );
    return "P7RK\x01" . pack( qw| N/a* |, $head ) . $secret;
}

sub _unpack {
    my $bytes = shift // '';
    refuse('root file : bad magic or suite')
        if substr( $bytes, 0, 5 ) ne "P7RK\x01";
    my $head_len = unpack qw| N |, substr( $bytes, 5, 4 );
    my $head     = eval { $JSON->decode( substr( $bytes, 9, $head_len ) ) };
    refuse('root file : bad parameters') if ref $head ne qw| HASH |;
    my $salt = unb32( $head->{'salt'} // '' );
    refuse('root file : bad salt') if not defined $salt or length $salt != 16;
    refuse('root file : unsupported kdf')
        if ( $head->{'kdf'} // '' ) ne qw| argon2id |
        or ( $head->{'t'} // '' ) !~ m|\A[1-9]\d*\z|
        or ( $head->{'m'} // '' ) !~ m|\A[1-9]\d*\z|
        or ( $head->{'p'} // '' ) !~ m|\A[1-9]\d*\z|;
    return ( $head, $salt, substr( $bytes, 9 + $head_len ) );
}

## a key reference is a passphrase file, or vault:<name> for a p7-vault note
sub _is_vault { return ( shift // '' ) =~ m|\Avault:| ? 1 : 0 }

sub _vault_name {
    my $ref = shift // '';
    my ($name) = $ref =~ m|\Avault:([A-Za-z0-9_.-]{1,64})\z|;
    refuse( 'vault key reference is invalid [ %s ]', $ref )
        if not defined $name;
    return $name;
}

## one unlock per command : the root and the holder registry share it.  the
## key is wiped when the command ends
our %VAULT_OPEN;
END { AMOS7::Vault::vault_lock($ARG) for values %VAULT_OPEN }

sub _vault_open {
    my %opt = @_;
    require AMOS7::Vault;
    my $cache = $opt{'vault_dir'} // $ENV{'P7_VAULT_DIR'} // '';
    return $VAULT_OPEN{$cache}
        if $VAULT_OPEN{$cache} and defined $VAULT_OPEN{$cache}{'key'};
    my $dir = $opt{'vault_dir'} // $ENV{'P7_VAULT_DIR'}
        // sprintf( '%s/.n/vault', $ENV{'HOME'} // '' );
    my ( $vault, $err ) = AMOS7::Vault::vault_open($dir);
    refuse( 'vault : %s', $err // 'cannot open' ) if not $vault;
    ## a typo at a terminal gets two more tries, a pipe or fd has only one ##
    my $tries = -t STDIN && !defined $opt{'pass_fd'} ? 3 : 1;
    my $open;
    while ( $tries-- ) {
        my $pass
            = root_passphrase( %opt, qw| prompt | => 'vault passphrase' );
        $open = AMOS7::Vault::vault_unlock( $vault, $pass );
        AMOS7::Vault::secret_wipe( \$pass );
        last if $open;
        print {*STDERR} ": vault passphrase does not "
            . "unlock the vault, try again\n"
            if $tries;
    }
    refuse('vault passphrase does not unlock the vault') if not $open;
    return $VAULT_OPEN{$cache} = $vault;
}

## a note entry found by its exact title in an unlocked vault
sub _vault_find_title {
    my ( $vault, $title ) = @_;
    my $versions = AMOS7::Vault::entry_versions($vault);
    foreach my $id ( sort keys %{$versions} ) {
        my ($record) = AMOS7::Vault::entry_load( $vault, $id );
        next                    if ref $record ne qw| HASH |;
        return ( $id, $record ) if ( $record->{'title'} // '' ) eq $title;
    }
    return;
}

sub vault_note_load {
    my ( $title, %opt )    = @_;
    my ( $id,    $record ) = _vault_find_title( _vault_open(%opt), $title );
    return $record ? $record->{'body'} : undef;
}

## replaces the note's body ; the vault keeps the earlier versions
sub vault_note_save {
    my ( $title, $body, %opt ) = @_;
    my $vault = _vault_open(%opt);
    my ( $id, $record ) = _vault_find_title( $vault, $title );
    AMOS7::Vault::entry_save(
        $vault, $id,
        {   %{ $record // {} },
            qw| type |  => qw| note |,
            qw| title | => $title,
            qw| body |  => $body,
        }
    );
    return;
}

sub _vault_title { return 'n7fs root ' . _vault_name(shift) }

## the entry id and record of a root stored in an unlocked vault
sub _vault_find {
    my ( $vault, $ref ) = @_;
    my $title    = _vault_title($ref);
    my $versions = AMOS7::Vault::entry_versions($vault);
    foreach my $id ( sort keys %{$versions} ) {
        my ($record) = AMOS7::Vault::entry_load( $vault, $id );
        next                    if ref $record ne qw| HASH |;
        return ( $id, $record ) if ( $record->{'title'} // '' ) eq $title;
    }
    return;
}

sub _vault_store {
    my ( $ref, $secret, %opt ) = @_;
    my $vault = _vault_open(%opt);
    refuse( 'vault already holds a root named %s', _vault_name($ref) )
        if _vault_find( $vault, $ref );
    AMOS7::Vault::entry_save(
        $vault, undef,
        {   qw| type |  => qw| note |,
            qw| title | => _vault_title($ref),
            qw| body |  => b32($secret),
        }
    );
    return;
}

sub _vault_load {
    my ( $ref, %opt ) = @_;
    my $vault = _vault_open(%opt);
    my ( undef, $record ) = _vault_find( $vault, $ref );
    refuse( 'vault holds no root named %s', _vault_name($ref) )
        if not $record;
    my $secret = unb32( $record->{'body'} // '' );
    refuse('vault root entry is invalid')
        if not defined $secret
        or length $secret != 96;
    return $secret;
}

sub _file_store {
    my ( $path, $secret, %opt ) = @_;
    refuse( 'root file %s exists', $path ) if -e $path or -l $path;
    my %params = (
        qw| t | => $opt{'argon_t'} // 3,
        qw| m | => $opt{'argon_m'} // 262144,
        qw| p | => $opt{'argon_p'} // 1,
    );
    refuse('argon parameters must be positive integers')
        if grep { ( $params{$ARG} // '' ) !~ m|\A[1-9]\d*\z| } keys %params;
    my $pass = root_passphrase(%opt);
    refuse('empty root passphrase') if not length $pass;
    my $confirm = root_passphrase(%opt);
    refuse('root passphrases differ') if $pass ne $confirm;
    require AMOS7::N7FS::Seal;
    my $salt    = random_bytes(16);
    my $id      = random_bytes(16);
    my $derived = argon2_pbkdf( qw| argon2id |, $pass, $salt, $params{'t'},
        $params{'m'}, $params{'p'}, 64 );
    my $wrapped = AMOS7::N7FS::Seal::wrap_bytes( $derived, $secret, $id, 0,
        qw| root-file | );
    write_new_file( $path, _pack( $wrapped, $salt, \%params ) );
    chmod 0600, $path or refuse( 'cannot protect root file %s', $path );
    return;
}

sub _file_load {
    my ( $path, %opt ) = @_;
    require AMOS7::N7FS::Seal;
    my @st = CORE::stat $path or refuse( 'no root key file %s', $path );
    refuse('root key file is readable by others [ chmod 600 ]')
        if $st[2] & 0077;
    my $bytes = read_file($path);
    my ( $params, $salt, $wrapped ) = _unpack($bytes);
    my $pass    = root_passphrase(%opt);
    my $derived = argon2_pbkdf( qw| argon2id |, $pass, $salt, $params->{'t'},
        $params->{'m'}, $params->{'p'}, 64 );
    my $secret = AMOS7::N7FS::Seal::unwrap_bytes( $derived, $wrapped,
        qw| root-file | );
    refuse('root secret has the wrong length') if length $secret != 96;
    return $secret;
}

sub _store {
    my ( $ref, $secret, %opt ) = @_;
    return _vault_store( $ref, $secret, %opt ) if _is_vault($ref);
    return _file_store( $ref, $secret, %opt );
}

sub _load {
    my ( $ref, %opt ) = @_;
    return _vault_load( $ref, %opt ) if _is_vault($ref);
    return _file_load( $ref, %opt );
}

sub _root_id {
    my $signer = shift;
    return b32( bmw384_bytes( 'p7 n7fs seal root id v1' . $signer->public ) );
}

## the base of `<base>.state` : a file keeps its state beside it, a vault root
## has no path of its own so it lives under the host directory by root id
sub _state_base {
    my ( $ref, $root_id, %opt ) = @_;
    return $ref if not _is_vault($ref);
    my $dir = $ENV{'N7FS_HOST_DIR'}
        // sprintf( '%s/.n/n7fs', $ENV{'HOME'} // '' );
    make_dirs( "$dir/seal-roots", 0700 );
    return "$dir/seal-roots/$root_id";
}

sub root_init {
    my %opt = @_;
    my $ref = $opt{'path'}
        // refuse('root init needs a file or vault:<name>');
    _vault_name($ref) if _is_vault($ref);
    refuse( 'root file %s exists', $ref )
        if not _is_vault($ref)
        and ( -e $ref or -l $ref );
    require AMOS7::N7FS::Seal;
    my $secret
        = AMOS7::N7FS::Seal::new_keypair() . AMOS7::N7FS::Sign::new_seed();
    _store( $ref, $secret, %opt );
    return { qw| path | => $ref };
}

sub root_open {
    my %opt    = @_;
    my $ref    = $opt{'path'} // refuse('root key file needed');
    my $secret = _load( $ref, %opt );
    my $keys   = substr( $secret, 0, 64 );
    my $signer = seed_signer( substr( $secret, 64, 32 ) );
    my $id     = _root_id($signer);
    return {
        qw| keys |      => $keys,
        qw| signer |    => $signer,
        qw| root_id |   => $id,
        qw| path |      => _state_base( $ref, $id, %opt ),
        qw| key_ref |   => $ref,
        qw| vault_dir | => $opt{'vault_dir'},
        qw| vault |     => _is_vault($ref) ? 1 : 0,
    };
}

## only the wrapping of the root changes : every blob, map and holder stays
## valid. the counter and pins carry over, the writer id deliberately does not
sub root_convert {
    my %opt = @_;
    my ( $from, $to ) = @opt{qw| from to |};
    refuse('root convert : source and target are the same') if $from eq $to;
    _vault_name($to)                                        if _is_vault($to);
    refuse( 'root file %s exists', $to )
        if not _is_vault($to)
        and ( -e $to or -l $to );
    my $secret = _load( $from, %opt );
    my $id     = _root_id( seed_signer( substr( $secret, 64, 32 ) ) );
    _store( $to, $secret, %opt );
    my $old = _state_base( $from, $id, %opt ) . '.state/state';
    my $new = _state_base( $to,   $id, %opt ) . '.state';

    if ( -f $old and not -e "$new/state" ) {
        my $state = $JSON->decode( read_file($old) );
        delete $state->{'writer'};
        make_dirs( $new, 0700 );
        write_new_file( "$new/state", $JSON->encode($state) );
    }
    return { qw| root_id | => $id };
}

1;

#,,,.,,,.,,,,,..,,,.,,...,.,,,...,,.,,,.,,..,,..,,...,.,.,...,,,,,.,,,.,,,..,,
#72WHE7TBLWE2VP6HXVWT3E3ZTRQA35O3NBNFTOQRK266O3Z4FRGRDQZ6HKDC6OSV27VCE6MEGOACA
#\\\|ABUPO6HAPH3AKZY3OWZEDKIIZHL6RIKYWPOJMGRZOQE5G3QSH7N \ / AMOS7 \ YOURUM ::
#\[7]BK5H3CSFFAWKECX7IHXTJ2377ELNEOPGPSAYCSCU6YI7VFVIEEBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
