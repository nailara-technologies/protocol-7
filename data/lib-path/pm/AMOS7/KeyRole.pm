package AMOS7::KeyRole;    ## which key a user's role signs with ##
our $VERSION = qw| AMOS7::KeyRole-VERSION.LUUQ4UY |;

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use Exporter qw| import |;
our @EXPORT_OK = qw| role_key_name |;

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
    return ( undef, 'unknown key role' )    if not $role{ $role // '' };
    return ( undef, 'user name not valid' ) if not _name_ok($user);
    return ( undef, 'no key directory' )    if not length( $key_dir // '' );

    my $base = "$user.base";
    my $path = "$key_dir/" . FILE;
    my @st   = CORE::lstat $path;
    if ( not @st ) {
        return $base if $OS_ERROR{'ENOENT'};
        return ( undef, "cannot look at $path : $OS_ERROR" );
    }
    return ( undef, "$path is not a regular file" )
        if ( $st[2] & 0170000 ) != 0100000;
    return ( undef, "$path belongs to another user" )
        if $st[4] != $EUID and $st[4] != 0;
    return ( undef, "$path is writable by others" ) if $st[2] & 0022;
    return ( undef, "$path is too large" )          if $st[7] > SIZE_MAX;

    open( my $fh, '<:raw', $path )
        or return ( undef, "cannot read $path : $OS_ERROR" );
    my @line = <$fh>;
    close $fh or return ( undef, "cannot read $path : $OS_ERROR" );

    my %key;
    my $number = 0;
    foreach my $line (@line) {
        $number++;
        next if $line =~ m{\A\s*(?:#|\z)};
        my ( $name, $value )
            = $line =~ m{\A\s*([a-z]+)\s*=\s*(\S+)\s*(?:#.*)?\z}s;
        return ( undef, "$path line $number is not valid" )
            if not defined $name
            or not $role{$name}
            or exists $key{$name}
            or not _name_ok($value);
        $key{$name} = $value;
    }
    return $key{$role} // $base;
}

sub _name_ok {
    my $name = shift // '';
    return $name =~ m|\A[A-Za-z0-9_][A-Za-z0-9_.-]{0,126}\z|
        && index( $name, '..' ) < 0;
}

return 1;

#,,.,,,,,,,,,,...,.,.,,..,...,...,,,,,.,.,,.,,..,,...,...,,,.,.,,,.,.,,,,,,.,,
#YXYTID6LQMWYVH6K2TX6J5W2CKAMUPQF6KUGN4GZVTULKTDDNYV2U2JQOU5V5LWTGTHO7D25JWQXG
#\\\|TJ5WZTZYPW26AQRQIO5UTL6KOIHIBUNWQMVSDX4PLQK2BXOQXPL \ / AMOS7 \ YOURUM ::
#\[7]YDZE3PRARNQWI5FG3VGUA6WOV45CWXIU32CB4C3BJTDMKJG67KBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
