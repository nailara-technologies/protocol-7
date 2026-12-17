package AMOS7::KeyRole;    ## which key a user's role signs with ##
our $VERSION = qw| AMOS7::KeyRole-VERSION.3CJVQZQ |;

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use Exporter qw| import |;
use Fcntl    qw| O_RDONLY O_WRONLY O_CREAT O_EXCL
    O_NOFOLLOW O_NONBLOCK LOCK_EX |;
use IO::Handle;
our @EXPORT_OK = qw| role_key_name role_table role_set role_rename |;

## design : data/md/design/USER-ROOT-KEY.md, step 1. one answer for zenki and
## standalone tools : 'login' \ 'backup' -> the name of a key in
## ~/.n/user-keys. no 'roles' file, or no line for the role : '<user>.base',
## as it always was. the file :
##
## login  = <user>.login  backup = <user>.backup
##
## anything in it that is not understood refuses every role : a typing error
## must not quietly bring the old key back.

use constant FILE     => 'roles';
use constant SIZE_MAX => 4096;

my %role = map { $ARG => 1 } qw| login backup |;

## ( key name ) or ( undef, <why> ) ##
sub role_key_name {
    my ( $role, $user, $key_dir ) = @ARG;
    return ( undef, 'unknown key role' ) if not $role{ $role // '' };
    my ( $all, $why ) = role_table( $user, $key_dir );
    return ( undef, $why ) if not defined $all;
    return $all->{$role}{'key'};
}

## { <role> => { key, named } } or ( undef, <why> ) ; named : by the file ##
sub role_table {
    my ( $user, $key_dir ) = @ARG;
    return ( undef, 'user name not valid' ) if not _name_ok($user);
    my ( $file, $why ) = _file_read($key_dir);
    return ( undef, $why ) if not defined $file;
    my $key = $file->{'key'};
    return {
        map {
            $ARG => {
                'key'   => $key->{$ARG} // "$user.base",
                'named' => exists $key->{$ARG} ? 1 : 0
            }
        } keys %role
    };
}

## names a key for a role, undef takes the line out. comments stay ##
sub role_set {
    my ( $role, $key, $key_dir ) = @ARG;
    return ( undef, 'unknown key role' ) if not $role{ $role // '' };
    return ( undef, 'key name not valid' )
        if defined $key and not _name_ok($key);
    return _file_change( $key_dir, { $role => $key } );
}

## the key has a new name : its roles follow, the ones it had as       ##
## '<user>.base' without a line too. ( changed roles, .. ) or ( undef, ##
## <why> )                                                             ##
sub role_rename {
    my ( $old, $new, $user, $key_dir ) = @ARG;
    return ( undef, 'key name not valid' ) if not _name_ok($new);
    my ( $all, $why ) = role_table( $user, $key_dir );
    return ( undef, $why ) if not defined $all;
    my @role = grep { $all->{$ARG}{'key'} eq $old } sort keys %{$all};
    return if not @role;
    ( my $ok, $why )
        = _file_change( $key_dir, { map { $ARG => $new } @role } );
    return defined $ok ? @role : ( undef, $why );
}

## { line => [ .. ], key => { role => name } }, empty without a file ##
sub _file_read {
    my $key_dir = shift;
    return ( undef, 'no key directory' ) if not length( $key_dir // '' );

    my $path = "$key_dir/" . FILE;
    if ( not sysopen my $fh, $path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK ) {
        return { 'line' => [], 'key' => {} } if $OS_ERROR{'ENOENT'};
        return ( undef, "cannot read $path : $OS_ERROR" );
    } else {
        my ( $line, $why ) = _lines( $fh, $path );
        return ( undef, $why ) if not defined $line;
        return _parse( $line, $path );
    }
}

## checked on what is open, not on what the name may point to by now ##
sub _lines {
    my ( $fh, $path ) = @ARG;
    my @st = CORE::stat $fh
        or return ( undef, "cannot look at $path : $OS_ERROR" );
    return ( undef, "$path is not a regular file" )
        if ( $st[2] & 0170000 ) != 0100000;
    return ( undef, "$path belongs to another user" )
        if $st[4] != $EUID
        and $st[4] != 0
        and $EUID != 0;
    return ( undef, "$path is writable by others" ) if $st[2] & 0022;
    return ( undef, "$path is too large" )          if $st[7] > SIZE_MAX;
    binmode $fh;
    my @line = <$fh>;
    close $fh or return ( undef, "cannot read $path : $OS_ERROR" );
    chomp @line;

    return \@line;
}

sub _parse {
    my ( $line, $path ) = @ARG;
    my %key;
    my $number = 0;
    foreach my $text ( @{$line} ) {
        $number++;
        my ( $name, $value ) = _line($text);
        next if defined $name and not length $name;
        return ( undef, "$path line $number is not valid" )
            if not defined $name
            or not $role{$name}
            or exists $key{$name}
            or not _name_ok($value);
        $key{$name} = $value;
    }
    return { 'line' => $line, 'key' => \%key };
}

## ( role, key ), ( '' ) for an empty line \ a comment, () if neither ##
sub _line {
    my $line = shift;
    return '' if $line =~ m{\A\s*(?:#|\z)};
    return $line =~ m{\A\s*([a-z]+)\s*=\s*(\S+)\s*(?:#.*)?\z}s;
}

## whole, synced, then renamed : a crash leaves the old or the new file ##
sub _file_change {
    my ( $key_dir, $change ) = @ARG;

    ## two at once : the second one reads what the first one wrote ##
    open( my $lock, '<', $key_dir // '' )
        or return ( undef, "cannot open the key directory : $OS_ERROR" );
    flock $lock, LOCK_EX
        or return ( undef, "cannot lock $key_dir : $OS_ERROR" );
    my ( $file, $why ) = _file_read($key_dir);
    return ( undef, $why ) if not defined $file;

    my %open = %{$change};
    my @line;
    foreach my $line ( @{ $file->{'line'} } ) {
        my ($name) = _line($line);
        if ( length $name and exists $change->{$name} ) {
            my $key = delete $open{$name};
            $line = defined $key ? "$name = $key" : undef;
        }
        push @line, $line if defined $line;
    }
    push @line, map {"$ARG = $open{$ARG}"} grep { defined $open{$ARG} }
        sort keys %open;

    my $path  = "$key_dir/" . FILE;
    my $tmp   = "$path.$PID.tmp";
    my @owner = ( CORE::stat $key_dir )[ 4, 5 ];
    return ( undef, "cannot look at $key_dir : $OS_ERROR" ) if not @owner;
    unlink $tmp;
    sysopen( my $fh, $tmp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0600 )
        or return ( undef, "cannot write $tmp : $OS_ERROR" );
    binmode $fh;
    my $ok = print {$fh} map {"$ARG\n"} @line;
    $ok &&= $fh->flush && $fh->sync;
    $ok &&= chown @owner, $fh if $EUID == 0;    ## root for the user ##
    $ok = close($fh) && $ok;

    if ( not $ok or not rename $tmp, $path ) {
        my $error = $OS_ERROR;
        unlink $tmp;
        return ( undef, "cannot write $path : $error" );
    }
    return ( undef, "$path is written, but not synced : $OS_ERROR" )
        if not $lock->sync;
    return 1;
}

sub _name_ok {
    my $name = shift // '';
    return $name =~ m|\A[A-Za-z0-9_][A-Za-z0-9_.-]{0,126}\z|
        && index( $name, '..' ) < 0;
}

return 1;

#,,,.,...,..,,...,,,,,,..,..,,,,,,.,,,.,.,...,..,,...,...,...,,.,,...,...,..,,
#2M7G7TXLFGOMCDZRCIQ5CB5WTJMD4Q3AOUHLUDI4RZU4GA7FDWFAGYKVUIHVNKTVDKFVYYP2GQGUW
#\\\|7OMZ2J3PLK2WWBKXBUCZYLBCX7ZMX6ELO4474MNMGGRSHAWHD6Q \ / AMOS7 \ YOURUM ::
#\[7]YTS5WTTM5GWYLC245UWPLGI2VTTYR7LYVUSV6PV2POI6ZSQC4GBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
