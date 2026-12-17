#!/usr/bin/env perl
use v5.32.0;
use strict;
use English;
use warnings;
## AMOS7::KeyRole and its users : crypt.C25519.role_key, the login helper,
## p7-backup. throwaway keys in a temporary home

use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;
use File::Path qw| make_path |;
use lib "$RealBin/../../data/lib-path/pm";
use Crypt::Ed25519;
use Crypt::Misc               qw| encode_b32r decode_b32r |;
use AMOS7::KeyRole            qw| role_key_name |;
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

use constant TRUE  => 5;
use constant FALSE => 0;

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $cond, $name ) = @ARG;
    if   ($cond) { $pass++; say "  ok    $name" }
    else         { $fail++; say "  FAIL  $name" }
    return $cond;
}

my $root = "$RealBin/../..";
my $home = tempdir( 'key-role-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
my $dir  = "$home/.n/user-keys";
make_path( $dir, { mode => 0700 } );

sub roles {
    my ( $text, $mode ) = @ARG;
    unlink "$dir/roles";
    return if not defined $text;
    open( my $fh, '>', "$dir/roles" ) or die $OS_ERROR;
    print {$fh} $text;
    close $fh;
    chmod $mode // 0600, "$dir/roles";
    return;
}

## the name ##
my $name = sub { ( role_key_name( shift, 'ann', $dir ) )[0] };
roles(undef);
ok( $name->('login') eq 'ann.base',  'no file : login is the base key' );
ok( $name->('backup') eq 'ann.base', 'no file : backup is the base key' );
ok( !defined $name->('logn'),        'an unknown role is refused' );
roles('');
ok( $name->('login') eq 'ann.base', 'an empty file changes nothing' );
roles("# roles\n\n  login = ann.login  # new\n");
ok( $name->('login') eq 'ann.login', 'a named role' );
ok( $name->('backup') eq 'ann.base', 'the other one stays' );
roles("login = ann.login");
ok( $name->('login') eq 'ann.login', 'no newline at the end' );

my %bad = (
    'typing error'       => "logn = ann.login\n",
    'no value'           => "login =\n",
    'two values'         => "login = a b\n",
    'the same one twice' => "login = a\nlogin = b\n",
    'a path'             => "login = ../x\n",
    'dots inside'        => "login = a..b\n",
    'leading dot'        => "login = .a\n",
);

foreach my $what ( sort keys %bad ) {
    roles( $bad{$what} );
    ok( !defined $name->('login') && !defined $name->('backup'),
        "$what : every role refused" );
}
roles( "login = ann.login\n", 0620 );
ok( !defined $name->('login'), 'writable by others : refused' );
roles(undef);
symlink "$home/nothing", "$dir/roles" or die $OS_ERROR;
ok( !defined $name->('login'), 'a link is refused' );
roles(undef);
ok( !defined( ( role_key_name( 'login', '../x', $dir ) )[0] ),
    'user name with a path' );

## two keys on disk ##
my %public;
foreach my $key (qw| ann.base ann.login |) {
    my $seed = substr( $key x 8, 0, 32 );
    ( $public{$key} ) = Crypt::Ed25519::generate_keypair($seed);
    open( my $fh, '>', "$dir/$key.secret" ) or die $OS_ERROR;
    print {$fh} encode_b32r( 'U:' . $seed ), "\n";
    close $fh;
    chmod 0600, "$dir/$key.secret";
}

## the login helper signs with the key of the role ##
my @argv      = map { encode_b32r( $ARG x 32 ) } qw| n s |;
my $signed_by = sub {
    local $ENV{'HOME'} = $home;
    open( my $out, '-|', $EXECUTABLE_NAME,
        "$root/bin/p7-auth-keypair-helper.pl",
        'gen-auth', 'ann', @argv )
        or die $OS_ERROR;
    chomp( my @line = <$out> );
    close $out;
    return 'nothing' if @line != 2;
    my $helper = do {
        open( my $fh, '<', "$root/bin/p7-auth-keypair-helper.pl" )
            or die $OS_ERROR;
        local $RS;
        <$fh>;
    };
    my ($code) = $helper =~ m{^(sub auth_message \{.+?^\})}ms;
    my $bytes
        = eval "no warnings; package Helper; $code; "
        . 'auth_message( "n" x 32, "s" x 32, '
        . 'Crypt::Misc::decode_b32r($line[0]), "ann" )';
    die $EVAL_ERROR if not defined $bytes;
    my ($who) = grep {
        Crypt::Ed25519::verify( $bytes, $public{$ARG},
            decode_b32r( $line[1] ) )
    } sort keys %public;
    return $who // 'nobody';
};
open( my $stderr, '>&', \*STDERR ) or die $OS_ERROR;
ok( $signed_by->() eq 'ann.base', 'helper, no file : base signs' );
roles("login = ann.login\n");
ok( $signed_by->() eq 'ann.login', 'helper : the login key signs' );
open( STDERR, '>', '/dev/null' ) or die $OS_ERROR;
roles("login = ann.missing\n");
ok( $signed_by->() eq 'nothing', 'helper : a missing key is no base key' );
roles("logn = ann.login\n");
ok( $signed_by->() eq 'nothing', 'helper : a typing error signs nothing' );
open( STDERR, '>&', $stderr ) or die $OS_ERROR;

## the zenka side ##
our ( %code, %data, %keys );
my @log;
my @load;
my $loadable = TRUE;
$code{'base.logs'}                 = sub { push @log, "@ARG"; return };
$code{'crypt.C25519.key_vars'}     = sub { return { 'key_dir' => $dir } };
$code{'crypt.C25519.load_keypair'} = sub {
    push @load, $ARG[0];
    $keys{'C25519'}{ $ARG[0] } = { 'private' => 'x', 'public' => 'y' }
        if $loadable;
    return;
};
{
    open( my $fh, '<', "$root/src/crypt.C25519.role_key" ) or die $OS_ERROR;
    my $source = join '', <$fh>;
    $source = $source =~ s|^#,[,.].*||msr;
    my $perl = p7_syntax__translate($source);
    $code{'role_key'} = eval "no strict; sub {\n$perl\n}" or die $EVAL_ERROR;
}
local $ENV{'USER'} = 'ann';
roles(undef);
$keys{'C25519'}{'ann.base'} = { 'private' => 'x', 'public' => 'y' };
ok( $code{'role_key'}->('login') eq 'ann.base' && !@load,
    'zenka, no file : the loaded base key' );
roles("login = ann.login\n");
ok( $code{'role_key'}->('login') eq 'ann.login' && "@load" eq 'ann.login',
    'zenka : the login key is loaded' );
ok( $code{'role_key'}->('login') eq 'ann.login' && @load == 1,
    'zenka : loaded once' );
roles("login = ann.other\n");
$loadable = FALSE;
ok( !defined $code{'role_key'}->('login')
        && !exists $keys{'C25519'}{'ann.other'},
    'zenka : not loadable is refused, nothing left behind'
);
ok( $log[-1] =~ m|not loadable|, 'zenka : and it says so' );
roles("what\n");
ok( !defined $code{'role_key'}->('login'), 'zenka : a broken file' );

## p7-backup ##
my $signer = sub {
    no warnings qw| redefine |;
    open( my $fh, '<', "$root/bin/p7-backup" ) or die $OS_ERROR;
    my $source = join '', <$fh>;
    close $fh;
    my ($code) = $source =~ m{^(sub sign_key_file \{.+?^\})}ms;
    my $path
        = eval 'package Backup; use English; our $key_file; '
        . 'my ( $user, $key_dir ) = ( "ann", $dir ); '
        . '*role_key_name = \&AMOS7::KeyRole::role_key_name; '
        . 'sub refuse { die "@_" } '
        . "$code sign_key_file()";
    return $path // 'refused';
};
roles(undef);
ok( $signer->() eq "$dir/ann.base.secret", 'backup, no file : base key' );
roles("backup = ann.backup\n");
ok( $signer->() eq "$dir/ann.backup.secret", 'backup : its own key' );

say sprintf "\npassed : %d  failed : %d", $pass, $fail;
exit( $fail ? 1 : 0 );

#,,,,,,,,,,.,,,..,,..,,,,,...,,..,...,,..,...,..,,...,.,.,..,,,,,,,.,,...,.,.,
#5LG4QGO55VVPIX2Z7GPNJCMVSQGI7UPMGZH4FXRJT2D3LR4CL47IMZGICLJVD7SL6TQH5WSUWJGUM
#\\\|WWGLR4RROVTF2DHNRWZS6CAM2KFCFY43VF4UFT7BYT5TMRXGNQT \ / AMOS7 \ YOURUM ::
#\[7]SGLBOSCXHYHT5FQQXOSDDKQGKRX7DJ5LTKNQSNPF7CWV6VCRZMBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
