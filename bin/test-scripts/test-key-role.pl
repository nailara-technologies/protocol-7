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
use Crypt::Misc    qw| encode_b32r decode_b32r |;
use AMOS7::KeyRole qw| role_key_name role_table role_set role_rename |;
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
{
    open( my $fh, '>', "$dir/ann.shut.secret" ) or die $OS_ERROR;
    print {$fh} encode_b32r( '.:' . 'y' x 32 ), "\n";
    close $fh;
}
roles("login = ann.shut\n");
ok( $signed_by->() eq 'nothing', 'helper : a key with a passphrase' );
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

## changing the file ##
my $text = sub {
    open( my $fh, '<', "$dir/roles" ) or return;
    local $RS;
    return <$fh>;
};
roles(undef);
ok( role_set( 'login', 'ann.login', $dir )
        && $text->() eq "login = ann.login\n",
    'set : the file is made'
);
ok( ( ( stat "$dir/roles" )[2] & 0777 ) == 0600, 'set : for the owner only' );
roles("# mine\nbackup = b.x # note\nlogin = ann.login\n\n");
ok( role_set( 'backup', 'ann.backup', $dir )
        && $text->() eq "# mine\nbackup = ann.backup\nlogin = ann.login\n\n",
    'set : comments, order and the other role stay'
);
ok( role_set( 'login', undef, $dir )
        && $name->('login') eq 'ann.base'
        && $name->('backup') eq 'ann.backup',
    'set : a role taken out is the base key again'
);
ok( !defined( ( role_set( 'login', '../x', $dir ) )[0] ), 'set : a path' );
roles("logn = x\n");
ok( !defined( ( role_set( 'login', 'ann.login', $dir ) )[0] )
        && $text->() eq "logn = x\n",
    'set : a broken file is not overwritten'
);
roles("login = a.k\nbackup = a.k\n");
ok( "@{[ role_rename( 'a.k', 'a.n', 'ann', $dir ) ]}" eq 'backup login'
        && $name->('login') eq 'a.n'
        && $name->('backup') eq 'a.n',
    'rename : both roles follow'
);
ok( !role_rename( 'other', 'a.z', 'ann', $dir ),
    'rename : no role, nothing' );
roles("login = a.n\n");
ok( "@{[ role_rename( 'ann.base', 'ann.old', 'ann', $dir ) ]}" eq 'backup'
        && $name->('backup') eq 'ann.old',
    'rename : the base key keeps the role it had without a line'
);
ok( !( () = glob "$dir/roles.*" ), 'no temporary file left' );
my $table = role_table( 'ann', $dir );
ok( $table->{'login'}{'named'} && $table->{'login'}{'key'} eq 'a.n',
    'table' );

## the commands, in a child each : they end with an exit code ##
sub module {
    my $module = shift;
    open( my $fh, '<', "$root/src/$module" ) or die $OS_ERROR;
    my $source = join '', <$fh>;
    $source =~ s|^#,[,.].*||ms;
    my $perl = p7_syntax__translate($source);
    $code{$module} = eval "no strict; sub {\n$perl\n}"
        or die "$module : $EVAL_ERROR";
    return;
}
use File::Spec::Functions qw| catfile |;
use List::Util            qw| max uniq |;
$code{'crypt.C25519.key_vars'} = sub {
    my $key = shift // 'ann.base';
    return {
        'key_dir'      => $dir,
        'usr_name'     => 'ann',
        'key_filename' =>
            { map { $ARG => "$dir/$key.$ARG" } qw| secret private public | }
    };
};
$code{'crypt.C25519.key_path'} = sub { return { 'holder' => 'user' } };
$code{'crypt.C25519.key_exists'}
    = sub { return -e "$dir/$ARG[0].secret" ? TRUE : FALSE };
$code{$ARG} = sub { return TRUE }
    for qw| crypt.C25519.validate_keyname crypt.C25519.clear_chksums |;
$code{$ARG} = sub { return FALSE }
    for qw| crypt.C25519.key_is_virtual crypt.C25519.encrypted_key |;
$code{'keys.list_remote_keys'} = sub { return {} };
$code{'keys.get_keyfiles'}     = sub { return glob "$dir/ann.*" };
$code{'base.sort'}
    = sub { return ref $ARG[0] ? sort keys %{ $ARG[0] } : sort @ARG };
$code{'base.cnt_s'}      = sub { return $ARG[0] == 1 ? '' : 's' };
$code{'base.str.os_err'} = sub { return "$OS_ERROR" };
$code{'base.exit'} = sub { STDOUT->flush; POSIX::_exit( oct "0b$ARG[0]" ) };
require POSIX;
$data{'keys'}{'regex'} = {
    'key_files' => qr{\.(?:secret|private|public)},
    'key_file'  => { 'public' => qr|x|, 'private' => qr|x| }
};
module($ARG)
    for
    qw| keys.roles_of keys.roles_follow keys.console.role keys.console.rename
    keys.console.remove keys.console.remove-type |;

my $run = sub {
    my ( $module, $param ) = @ARG;
    my $pid = open( my $out, '-|' ) // die $OS_ERROR;
    if ( not $pid ) {
        open( STDERR, '>&', \*STDOUT );
        eval { $code{$module}->($param); 1 } or print "died : $EVAL_ERROR";
        STDOUT->flush;
        POSIX::_exit(0);
    }
    my $said = join '', <$out>;
    close $out;
    return ( $CHILD_ERROR >> 8, $said );
};

roles(undef);
my ( $exit, $said ) = $run->( 'keys.console.role', '' );
ok( !$exit && $said =~ m|login\s+ann\.base \[ default, ready \]|,
    'role : shows the defaults' )
    or print $said;
( $exit, $said ) = $run->( 'keys.console.role', 'login ann.login' );
ok( !$exit && $name->('login') eq 'ann.login' && $said =~ m|refuse new|,
    'role : sets the login key, with a word of warning' )
    or print $said;
( $exit, $said ) = $run->( 'keys.console.role', 'login ann.none' );
ok( $exit && $name->('login') eq 'ann.login', 'role : a missing key' );
{
    open( my $fh, '>', "$dir/ann.locked.secret" ) or die $OS_ERROR;
    print {$fh} encode_b32r( '.:' . 'x' x 32 ), "\n";
    close $fh;
}
( $exit, $said ) = $run->( 'keys.console.role', 'backup ann.locked' );
ok( $exit && $said =~ m|passphrase| && $name->('backup') eq 'ann.base',
    'role : a key with a passphrase' );

( $exit, $said ) = $run->( 'keys.console.remove', 'ann.login' );
ok( $exit && -e "$dir/ann.login.secret" && $said =~ m|key for login|,
    'remove : refused while the key has a role' )
    or print $said;
( $exit, $said ) = $run->( 'keys.console.remove-type', 'ann.login secret' );
ok( $exit && -e "$dir/ann.login.secret", 'remove-type : the same' );
( $exit, $said ) = $run->( 'keys.console.rename', 'ann.login ann.new' );
ok( !$exit
        && $name->('login') eq 'ann.new'
        && -e "$dir/ann.new.secret"
        && $said =~ m|login role : now|,
    'rename : the role follows'
) or print $said;
( $exit, $said ) = $run->( 'keys.console.role', 'login -' );
ok( !$exit && $name->('login') eq 'ann.base', 'role : back to the base key' );
( $exit, $said ) = $run->( 'keys.console.remove', 'ann.new' );
ok( !$exit && !-e "$dir/ann.new.secret", 'remove : possible without a role' )
    or print $said;

( $exit, $said ) = $run->( 'keys.console.remove', 'ann.base' );
ok( $exit && -e "$dir/ann.base.secret",
    'remove : the base key while it has a role without a line' );

## the same in the user-edit form ##
my @opened;
$code{'editor.control.prompt.cancel'} = sub {return};
$code{'editor.control.prompt.open'}   = sub { push @opened, $ARG[1]; return };
$code{'crypt.C25519.keyfiles'}        = sub { return glob "$dir/*.secret" };
$code{'crypt.C25519.get_keyname'}
    = sub { return $ARG[0] =~ m|([^/]+)\.secret$| ? $1 : undef };
module($ARG) for qw| form.key_actions.submit_delete_name
    form.key_actions.submit_rename_to |;
$data{'crypt'}{'C25519'}{'base_key_name'} = 'ann.other';
{
    open( my $fh, '>', "$dir/ann.form.secret" ) or die $OS_ERROR;
    close $fh;
}
my $result = sub { return $data{'form'}{'key_actions'}{'last_result'} // '' };
roles("login = ann.form\n");
$code{'form.key_actions.submit_delete_name'}->( {}, 'ann.form' );
ok( !@opened && $result->() =~ m|key for login|,
    'form : delete refused while the key has a role'
) or print $result->();
$code{'form.key_actions.submit_rename_to'}
    ->( {}, 'ann.form2', { 'data' => { 'name' => 'ann.form' } } );
ok( $name->('login') eq 'ann.form2'
        && -e "$dir/ann.form2.secret"
        && $result->() =~ m|\[ login \]|,
    'form : rename, the role follows'
) or print $result->();
roles(undef);
$code{'form.key_actions.submit_delete_name'}->( {}, 'ann.form2' );
ok( @opened == 1, 'form : without a role the confirmation opens' );

## given a role while the prompt is open ##
module('form.key_actions.submit_delete_confirm');
$code{'crypt.C25519.unload_key'} = sub {return};
roles("login = ann.form2\n");
$code{'form.key_actions.submit_delete_confirm'}
    ->( {}, 'delete key', { 'data' => { 'name' => 'ann.form2' } } );
ok( -e "$dir/ann.form2.secret", 'form : the role is checked once more' );
roles("what\n");
$code{'form.key_actions.submit_rename_to'}
    ->( {}, 'ann.form3', { 'data' => { 'name' => 'ann.form2' } } );
ok( -e "$dir/ann.form2.secret" && !-e "$dir/ann.form3.secret",
    'form : no rename below a broken roles file' );
( $exit, $said ) = $run->( 'keys.console.rename', 'ann.form2 ann.form3' );
ok( $exit && -e "$dir/ann.form2.secret", 'rename : the same' ) or print $said;

## many at once : none is lost ##
my $lost = 0;
foreach ( 1 .. 20 ) {
    roles(undef);
    my @pid;
    foreach my $role (qw| login backup |) {
        my $pid = fork // die $OS_ERROR;
        if ( not $pid ) {
            my $ok = role_set( $role, "ann.$role", $dir );
            POSIX::_exit( $ok ? 0 : 1 );
        }
        push @pid, $pid;
    }
    waitpid $ARG, 0 for @pid;
    $lost++
        if $name->('login') ne 'ann.login'
        or $name->('backup') ne 'ann.backup';
}
ok( !$lost, 'two changes at once, 20 times : both stay' );
roles(undef);

say sprintf "\npassed : %d  failed : %d", $pass, $fail;
exit( $fail ? 1 : 0 );

#,,..,...,,..,..,,,,,,,.,,,..,...,...,.,.,,..,..,,...,...,.,.,...,,,,,,,.,.,.,
#ZAGXIKIB4EW5G7MSRRZEXR5TVXNUEKTESTPVUNXIAG7SBFJ5O6X3DDRDX62B6QZWJYKTUDUKPUPIC
#\\\|7Y6XVQE7Y4LVGU73K5MSYLM2AR5BIPXM2Y2PKCKBH3OHKJHM7K5 \ / AMOS7 \ YOURUM ::
#\[7]N4KCQ4LQS4VCPAONDCNZY3G2VARKDJKV3MW4RQRQ23SZI32PYODQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
