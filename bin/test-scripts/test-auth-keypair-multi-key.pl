#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;

## several public keys per user for auth-keypair : <user>.public and       ##
## <user>.<label>.public in authorized/<zenka>/ all count for <user>, and  ##
## only for <user>. the REAL modules are compiled against File::Temp       ##
## registries : load-authorized-users, plugin.auth.auth-keypair,           ##
## validate-incoming-tofu, cleanup-incoming-keys, cube.cmd.key-succession, ##
## authorization.key_mapping. no zenka, no live key.                       ##

use File::Spec;
use File::Spec::Functions qw| catfile catdir |;
use File::Path            qw| make_path |;
use Cwd                   qw| abs_path |;
use FindBin               qw| $RealBin |;
use File::Temp            qw| tempdir |;

BEGIN {
    my $up_dir    = File::Spec->updir;
    my $root_path = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir( $RealBin, $up_dir, $up_dir )
        )
    );
    my $local_lib_path
        = File::Spec->catdir( $root_path, qw| data lib-path pm | );
    die "not found : $local_lib_path" if !-d $local_lib_path;
    unshift( @INC, $local_lib_path );
    $main::root_path = $root_path;
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use Crypt::Misc;
use Crypt::Ed25519;
use File::stat ();

use constant TRUE    => 5;
use constant FALSE   => 0;
use constant UNKNOWN => 2;

our %code;
our %data;
our %keys;

my $fail_count = 0;
my $pass_count = 0;

sub ok {
    my ( $cond, $label ) = @ARG;
    if ($cond) { $pass_count++; say "  ok   : $label"; return 1 }
    $fail_count++;
    say "  FAIL : $label";
    return 0;
}

my $runtime_pragmas
    = q{no bytes; use File::stat; use open qw| :encoding(UTF-8) |;};

sub compile_module {
    my ( $module_name, $prefix ) = @ARG;
    $prefix //= '';
    my $src_path
        = File::Spec->catfile( $main::root_path, 'src', $module_name );
    open( my $fh, '<', $src_path ) or die "cannot read $src_path : $!";
    my $src = join( '', <$fh> );
    close($fh);
    my $translated = p7_syntax__translate($src);
    my $cref
        = eval "$runtime_pragmas sub {\n$prefix\n# "
        . "line 1 \"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR" if not defined $cref;
    $code{$module_name} = $cref;
    return $cref;
}
my $cmd_header = 'my $call = {}; if ( ref( $ARG[0] ) eq q|HASH| ) { $call '
    . '= $ARG[0] } else { $call->{q|args|} = $ARG[0] }';

package FakeWatcher {
    sub new  { my ( $c, $id ) = @_; return bless { id => $id }, $c }
    sub data { return $_[0]{id} }
    sub w    { return $_[0] }
}

package main;

## registries : user home + host config ##
my $tmp       = tempdir( CLEANUP => 1 );
my $home      = catdir( $tmp,      'home' );
my $rk        = catdir( $home,     qw| .n remote-keys | );
my $auth_dir  = catdir( $rk,       'authorized' );
my $cube_dir  = catdir( $auth_dir, 'cube' );
my $incoming  = catdir( $rk,       'incoming' );
my $host_cfg  = catdir( $tmp,      'host' );
my $host_cube = catdir( $host_cfg, qw| auth remote-keys authorized cube | );
make_path( $cube_dir, $incoming, $host_cube );

my @logged;
$code{'base.logs'}            = sub { push @logged, [@ARG]; return };
$code{'base.log'}             = sub { push @logged, [@ARG]; return };
$code{'base.ntime'}           = sub { return 'NTIME' };
$code{'base.str.eval_error'}  = sub { my $e = "$EVAL_ERROR"; chomp $e; $e };
$code{'base.get_homedir'}     = sub { return $home };
$code{'base.host.config_dir'} = sub { return $host_cfg };
$code{'base.parser.duration'} = sub { return 'long' };
$code{'file.basename'}        = sub { ( my $b = shift ) =~ s|.*/||; $b };
$code{'file.all_files'}       = sub {
    my $dir = shift;
    opendir( my $dh, $dir ) or return [];
    my @f = map { catfile( $dir, $ARG ) } grep { !m|^\.\.?$| } readdir $dh;
    closedir $dh;
    return \@f;
};
$code{'file.slurp'} = sub {
    open( my $fh, '<', $ARG[0] ) or return \undef;
    local $INPUT_RECORD_SEPARATOR;
    my $c = readline($fh);
    close($fh);
    return \$c;
};
$code{'crypt.C25519.key_vars'} = sub {
    return {
        'auth_dir'     => $auth_dir,
        'incoming_dir' => $incoming,
        'usr_home'     => $home,
    };
};
my @notices;
$code{'plugin.auth.auth-keypair.tofu-notification'}
    = sub { push @notices, [@ARG]; return 0 };
$data{'system'}{'zenka'}{'name'} = 'cube';

$code{'base.regex'} = undef;
compile_module('base.regex');
$data{'regex'}{'base'} = $code{'base.regex'}->();

compile_module('auth.binding.message');
compile_module('base.cfg_bool');
compile_module('plugin.auth.auth-keypair.validate-incoming-tofu');
my $load   = compile_module('plugin.auth.auth-keypair.load-authorized-users');
my $plugin = compile_module('plugin.auth.auth-keypair');

my $b32 = sub { Crypt::Misc::encode_b32r(shift) };
my %key;
for my $n (qw| a1 a2 a3 b1 c1 |) {
    my $seed = substr( "$n" x 32, 0, 32 );
    @{ $key{$n} }{qw| pub priv |} = Crypt::Ed25519::generate_keypair($seed);
}

sub put_key {
    my ( $dir, $name, $k ) = @ARG;
    my $path = catfile( $dir, $name );
    unlink $path;
    open( my $fh, '>', $path ) or die "$path : $!";
    print {$fh} $b32->( $key{$k}{'pub'} ), "\n";
    close $fh;
    return $path;
}

sub logged_text {
    no warnings;
    return
        map { sprintf( $ARG->[1] // '', @{$ARG}[ 2 .. $ARG->$#* ] ) } @logged;
}

######################################################################
say ':: load-authorized-users : <user>.public + <user>.<label>.public';

put_key( $cube_dir, 'alice.public',        'a1' );
put_key( $cube_dir, 'alice.laptop.public', 'a2' );
put_key( $cube_dir, 'bob.work.public',     'b1' );
put_key( $cube_dir, 'carol.public',        'c1' );
my @malformed = (
    'alice.Laptop.public',               'alice.lap_top.public',
    'alice..public',                     'alice.a.b.public',
    'alice.' . ( 'x' x 33 ) . '.public', "alice.nl\n.public",
    '.public',                           'al ice.public',
);
put_key( $cube_dir, $ARG, 'b1' ) for @malformed;

@logged = ();
my $count = $load->();
my $t     = $keys{'authorized-remote'};
ok( $count == 4, "4 key files loaded [ $count ]" );
ok( join( ',', sort keys $t->%* ) eq 'alice,bob,carol',
    'users : alice bob carol, nothing else'
);
ok( join( ',', sort keys $t->{'alice'}{'keys'}->%* ) eq ',laptop',
    'alice : main + laptop' );
ok( $t->{'alice'}{'keys'}{'laptop'}{'public'} eq $key{'a2'}{'pub'},
    '  :.. laptop = a2' );
ok( $t->{'alice'}{'public'} eq $key{'a1'}{'pub'}
        && $t->{'alice'}{'label'} eq '',
    '  :.. top level = the main key'
);
ok( $t->{'bob'}{'public'} eq $key{'b1'}{'pub'}
        && $t->{'bob'}{'label'} eq 'work',
    'bob, labelled only : top level = work'
);
ok( length( $t->{'alice'}{'keys'}{'laptop'}{'fingerprint'} // '' ) == 77,
    'fingerprint : 77 char key id' );
my $warned = grep {m|key file name not valid|} logged_text();
ok( $warned == 7, "malformed names warned [ $warned of 7 ] .public skipped" );
ok( !grep( { $ARG->[0] eq '0' } @logged ), 'no level 0 line' );
ok( !grep( { index( $ARG, $b32->( $key{'b1'}{'pub'} ) ) >= 0 }
        logged_text() ),
    'no key material in the log'
);

## the host registry wins for the same label, as for <user>.public ##
put_key( $host_cube, 'alice.laptop.public', 'a3' );
$count = $load->();
$t     = $keys{'authorized-remote'};
ok( $count == 4, "same label in both registries : counted once [ $count ]" );
ok( $t->{'alice'}{'keys'}{'laptop'}{'public'} eq $key{'a3'}{'pub'},
    '  :.. host registry wins' );
unlink catfile( $host_cube, 'alice.laptop.public' );
$load->();

## no user name pattern : nobody, never a guessed split ##
{
    local $data{'regex'}{'base'} = undef;
    my $r = $load->();
    ok( !defined $r && !keys $keys{'authorized-remote'}->%*,
        'no regex.base : nobody authorized' );
}
$load->();

######################################################################
say ':: plugin.auth.auth-keypair [ unix link ]';

my ( $s_pub, $s_priv ) = Crypt::Ed25519::generate_keypair( "\x02" x 32 );
my $session_pub = "\x22" x 32;
my $next_id     = 100;

sub session {
    my $tcp = shift;
    my $id  = $next_id++;
    $data{'session'}{$id} = {
        'handle' => "FH$id",
        'buffer' => { 'input' => '', 'output' => '' },
        'auth'   => {
            'method'          => 'auth-keypair',
            'server_nonce'    => "\x11" x 32,
            'server_pub'      => $s_pub,
            'server_key_name' => 'srv.base',
        },
    };
    $data{'handle'}{"FH$id"}
        = $tcp
        ? { 'link' => 'ip.tcp', 'peerhost' => '127.0.0.1', 'peerport' => 42 }
        : { 'link' => 'unix' };
    return $id;
}

sub login {
    my ( $user, $k, $tcp ) = @ARG;
    my $id  = session($tcp);
    my $msg = $code{'auth.binding.message'}->(
        qw| auth |,
        {   server_nonce => "\x11" x 32,
            server_pub   => $s_pub,
            session_pub  => $session_pub,
            username     => $user,
        }
    );
    my $sig = Crypt::Ed25519::sign( $msg, $key{$k}{'pub'}, $key{$k}{'priv'} );
    $data{'session'}{$id}{'buffer'}{'input'} = sprintf "auth %s %s %s\n",
        $user, $b32->($session_pub), $b32->($sig);
    my ( $rc, $who ) = $plugin->( FakeWatcher->new($id) );
    return ( $rc, $who, $id );
}

my ( $rc, $who, $id ) = login( 'alice', 'a1' );
ok( $rc == 0 && $who eq 'alice', 'alice with alice.public : in' );
ok( $data{'session'}{$id}{'auth'}{'client_pub'} eq $key{'a1'}{'pub'},
    '  :.. bound to a1' );
@logged = ();
( $rc, $who, $id ) = login( 'alice', 'a2' );
ok( $rc == 0 && $who eq 'alice', 'alice with alice.laptop.public : in' );
ok( $data{'session'}{$id}{'auth'}{'client_pub'} eq $key{'a2'}{'pub'},
    '  :.. bound to a2' );
ok( grep( {m|user 'alice' session authorized \[ key 'laptop' [A-Z2-7]{13} \]|}
        logged_text() ),
    '  :.. label + fingerprint logged'
);
ok( $data{'session'}{$id}{'buffer'}{'output'} eq "AUTH_TRUE =)\n",
    '  :.. the client sees no label' );
( $rc, $who ) = login( 'bob', 'b1' );
ok( $rc == 0 && $who eq 'bob', 'bob with bob.work.public : in' );
( $rc, $who ) = login( 'carol', 'c1' );
ok( $rc == 0 && $who eq 'carol', 'carol, single old file : in' );

( $rc, $who ) = login( 'alice', 'b1' );
ok( $rc == 2, 'bob.work key claiming alice : refused' );
( $rc, $who ) = login( 'bob', 'a2' );
ok( $rc == 2, 'alice.laptop key claiming bob : refused' );
( $rc, $who ) = login( 'mallory', 'a1' );
ok( $rc == 2, 'unknown user : refused' );

## a one key table without 'keys' [ older callers \ tests ] still works ##
{
    local $keys{'authorized-remote'}{'dave'} = {
        'public'     => $key{'c1'}{'pub'},
        'public_b32' => $b32->( $key{'c1'}{'pub'} )
    };
    ( $rc, $who ) = login( 'dave', 'c1' );
    ok( $rc == 0 && $who eq 'dave', 'table without keys : still in' );
}

## revocation per key ##
unlink catfile( $cube_dir, 'alice.laptop.public' );
$load->();
( $rc, $who ) = login( 'alice', 'a2' );
ok( $rc == 2, 'alice.laptop.public removed : a2 refused' );
( $rc, $who ) = login( 'alice', 'a1' );
ok( $rc == 0, '  :.. a1 still in' );
put_key( $cube_dir, 'alice.laptop.public', 'a2' );
$load->();

######################################################################
say ':: succession hook per pin';
{
    local $data{'plugin'}{'auth'}{'auth-keypair'}{'succession_enabled'}
        = 'yes';
    my @asked;
    local $code{'plugin.auth.auth-keypair.succession-scope'} = sub {return};
    local $code{'plugin.auth.auth-keypair.accepted-keys'}    = sub {
        my ( $sid, $user, $pin ) = @ARG;
        push @asked, $pin;
        die "store broken\n" if $pin eq $key{'a1'}{'pub'};
        return [$pin];
    };
    ( $rc, $who, $id ) = login( 'alice', 'a2' );
    ok( $rc == 0, 'one pin store unreadable : the other key still in' );
    ok( $data{'session'}{$id}{'key_login'}{'pin'} eq $key{'a2'}{'pub'},
        '  :.. key_login pin = the matching pin' );
    ( $rc, $who ) = login( 'alice', 'a1' );
    ok( $rc == 2, '  :.. the key of the broken store : refused' );
    ok( scalar( grep { $ARG eq $key{'a1'}{'pub'} } @asked ) >= 1,
        '  :.. each pin asked on its own' );
}

######################################################################
say ':: validate-incoming-tofu [ tcp ] : each key its own pin + link';

## alice.public : a symlink to its pin, as the convention wants ##
my $a1_pin = put_key( $incoming, 'alice.public', 'a1' );
unlink catfile( $cube_dir, 'alice.public' );
symlink $a1_pin, catfile( $cube_dir, 'alice.public' ) or die;
## alice.laptop.public : plain file first [ loads, not authorized ] ##
$load->();
@notices = ();
( $rc, $who ) = login( 'alice', 'a1', 1 );
ok( $rc == 0, 'tcp : a1 with its pin + link : in' );
( $rc, $who ) = login( 'alice', 'a2', 1 );
ok( $rc == 2, 'tcp : a2, first sight : refused [ pinned, waits ]' );
ok( -f catfile( $incoming, 'alice.laptop.public' ),
    '  :.. pinned as incoming/alice.laptop.public'
);
ok( @notices == 1
        && $notices[0][0] eq 'alice'
        && ( $notices[0][4] // '' )
        =~ m|key 'alice\.laptop' awaiting authorization \[ p7-keys authorize cube:alice\.laptop \]|,
    '  :.. the notice names the key, not only the user'
);
ok( grep( {m|TOFU: pinned incoming client 'alice\.laptop'|} logged_text() ),
    '  :.. the tofu log names the key' );
ok( !-f catfile( $incoming, 'alice.public' ) || do {
        my $c = $code{'file.slurp'}->( catfile( $incoming, 'alice.public' ) )
            ->$*;
        chomp $c;
        $c eq $b32->( $key{'a1'}{'pub'} );
    },
    '  :.. the pin of a1 untouched'
);
( $rc, $who ) = login( 'alice', 'a2', 1 );
ok( $rc == 2, 'tcp : a2 pinned, only alice.public linked : refused' );
my $a2_pin = catfile( $incoming, 'alice.laptop.public' );
unlink catfile( $cube_dir, 'alice.laptop.public' );
symlink $a2_pin, catfile( $cube_dir, 'alice.laptop.public' ) or die;
$load->();
( $rc, $who ) = login( 'alice', 'a2', 1 );
ok( $rc == 0, 'tcp : a2 with its own link : in' );
( $rc, $who ) = login( 'alice', 'a1', 1 );
ok( $rc == 0, 'tcp : a1 still in' );
## bob.work never borrows alice's pins ##
( $rc, $who ) = login( 'alice', 'b1', 1 );
ok( $rc == 2, 'tcp : bob key claiming alice : refused' );
## a bad label to the tofu check itself ##
ok( $code{'plugin.auth.auth-keypair.validate-incoming-tofu'}->(
        1,           'cube', 'alice', $b32->( $key{'a2'}{'pub'} ),
        '127.0.0.1', 42,     '../x'
    ) == 4,
    'tofu : a label outside [a-z0-9-] : error'
);

######################################################################
say ':: cleanup-incoming-keys keeps a labelled pin with its link';
{
    my $cleanup = compile_module(
        'plugin.auth.auth-keypai' . 'r.cleanup-incoming-keys' );
    ## erin has no link at all : her pins go, alice's linked ones stay ##
    put_key( $incoming, 'erin.old.public', 'a3' );
    put_key( $incoming, 'erin.public',     'a3' );
    my $past = time - 200000;
    utime $past, $past, $a2_pin, $a1_pin,
        map { catfile( $incoming, $ARG ) } qw| erin.old.public erin.public |;
    ## bob, labelled only : a host restricted pin of bob.work ##
    my $bob_pin = put_key( $incoming, 'bob.work.public',              'b1' );
    my $bob_res = put_key( $incoming, 'bob.work.127.0.0.1_42.public', 'b1' );
    unlink catfile( $cube_dir, 'bob.work.public' );
    symlink $bob_pin, catfile( $cube_dir, 'bob.work.public' ) or die;
    utime $past, $past, $bob_pin, $bob_res;
    my $n = $cleanup->();
    ok( -f $bob_res, 'host restricted pin of bob.work : kept' );
    ok( -f $a2_pin,  'linked alice.laptop pin : kept' );
    ok( -f $a1_pin,  'linked alice pin : kept' );
    ok( !-f catfile( $incoming, 'erin.old.public' )
            && !-f catfile( $incoming, 'erin.public' )
            && $n == 2,
        "unlinked old pins : removed [ $n ]"
    );
}

######################################################################
say ':: cube.cmd.key-succession : a labelled pin still counts';
{
    my $ks = compile_module( 'cube.cmd.key-succession', $cmd_header );
    local $data{'plugin'}{'auth'}{'auth-keypair'}{'succession_enabled'}
        = 'yes';
    local $code{'plugin.auth.auth-keypair.succession-scope'}
        = sub { return {} };
    local $code{'plugin.auth.auth-keypair.accepted-keys'}
        = sub { return [ $ARG[2] ] };
    my $sid = $next_id++;
    $data{'session'}{$sid} = {
        'user'         => 'alice',
        'link_binding' => 'done',
        'key_login'    => {
            'username' => 'alice',
            'pin'      => $key{'a2'}{'pub'},
            'key'      => $key{'a2'}{'pub'}
        },
    };
    my $r = $ks->( { 'session_id' => $sid, 'args' => 'not base32 !' } );
    ok( $r->{'data'} =~ m|expected one statement|,
        'labelled pin still loaded : passes the still-counts check' );
    unlink catfile( $cube_dir, 'alice.laptop.public' );
    $load->();
    $data{'session'}{$sid}{'key_login'}{'offers'} = 0;
    $r = $ks->( { 'session_id' => $sid, 'args' => 'not base32 !' } );
    ok( $r->{'data'} =~ m|does not count any more|,
        'labelled pin removed : refused' );
}

######################################################################
say ':: authorization.key_mapping refuses a dotted user';
{
    my $km = compile_module('authorization.key_mapping');
    my ( $okm, $why )
        = $km->( 'alice.x', 'cube', $b32->( $key{'b1'}{'pub'} ) );
    ok( !$okm && $why =~ m|holds a '\.'|, "alice.x refused [ $why ]" );
    ok( !-e catfile(
            $host_cfg, qw| auth remote-keys incoming alice.x.public |
        ),
        '  :.. nothing written'
    );
}

######################################################################
say ':: keystore.role_link \\ keys.list_incoming_keys';
{
    local $code{'keystore.owner_dir'} = sub { return TRUE };
    my $link = compile_module('keystore.role_link');
    my $list = compile_module('keys.list_incoming_keys');
    ## frank : only a labelled pin waits -- 'authorize frank' must not take ##
    ## it                                                                   ##
    my $f_pin = put_key( $incoming, 'frank.phone.public', 'c1' );
    my $out   = '';
    {
        local *STDOUT;
        open( STDOUT, '>', \$out ) or die;
        ok( !$link->( 'cube', 'frank' ), 'authorize frank : refused' );
    }
    ok( !-e catfile( $cube_dir, 'frank.public' ),
        '  :.. no frank.public -> frank.phone pin'
    );
    {
        local *STDOUT;
        open( STDOUT, '>', \$out ) or die;
        ok( $link->( 'cube', 'frank.phone' ),
            'authorize frank.phone : done' );
    }
    ok( readlink( catfile( $cube_dir, 'frank.phone.public' ) ) eq $f_pin,
        '  :.. its own link to its own pin' );
    ## a host restricted pin is still found for the bare user ##
    my $g_res = put_key( $incoming, 'gina.127.0.0.1_42.public', 'c1' );
    {
        local *STDOUT;
        open( STDOUT, '>', \$out ) or die;
        ok( $link->( 'cube', 'gina' ), 'authorize gina : host pin found' );
    }
    ok( readlink( catfile( $cube_dir, 'gina.public' ) ) eq $g_res,
        '  :.. linked to it' );

    ## the address right after the name : a labelled key's host pin is not ##
    ## the bare user's [ ipv4, ipv6 '_' forms ]                            ##
    for my $case (
        [ 'hana',      'hana.127.0.0.1_42.public',      1 ],
        [ 'ivan',      'ivan.__1_42.public',            1 ],
        [ 'jake',      'jake.__ffff_1.2.3.4_42.public', 1 ],
        [ 'kate',      'kate.work.127.0.0.1_42.public', 0 ],
        [ 'liam',      'liam.work.__1_42.public',       0 ],
        [ 'kate.work', 'kate.work.127.0.0.1_42.public', 1 ],
        [ 'liam.work', 'liam.work.__1_42.public',       1 ],
    ) {
        my ( $who, $file, $want ) = @$case;
        my $pin = put_key( $incoming, $file, 'c1' );
        my $got;
        {
            local *STDOUT;
            open( STDOUT, '>', \$out ) or die;
            $got = $link->( 'cube', $who ) ? 1 : 0;
        }
        ok( $got == $want && ( !$want
                || readlink( catfile( $cube_dir, "$who.public" ) ) eq $pin ),
            "authorize $who with only $file : "
                . ( $want ? 'linked' : 'refused' )
        );
    }
    my $lk = $list->();
    ok( exists $lk->{'kate.work@127.0.0.1:42'},
        'list : kate.work host pin under kate.work'
    );

    ## alice.public linked, a waiting alice.wait pin is shown waiting ##
    put_key( $incoming, 'alice.wait.public', 'a3' );
    my $l = $list->();
    ok( exists $l->{'alice.wait'}
            && !defined $l->{'alice.wait'}{'authorized_zenka'}
            && !$l->{'alice.wait'}{'restricted'},
        'list : alice.wait shown as its own key, waiting'
    );
    ok( ( $l->{'frank.phone'}{'authorized_zenka'} // '' ) eq 'cube',
        'list : frank.phone authorized for cube' );
}

say '';
say "passed $pass_count, failed $fail_count";
exit( $fail_count ? 1 : 0 );

#,,..,.,,,,.,,.,,,,,,,.,.,,,,,...,.,,,,..,,.,,..,,...,...,,,.,,,,,,,.,,,,,,,,,
#NB7G4TX733PHOWKBKEDJZFYHR6XEBM3XDWGDDPDOC2QB7FJRZZGSN3WHP7FSRAHYVA72AI2BICMO2
#\\\|PPZEQPBXV77L65C3HOXMIKLRPZ3NTYH3NCFLS4NKARR7PVAKQFM \ / AMOS7 \ YOURUM ::
#\[7]AUGIMSJ4SUMU2IT427MSWRB5CX4W24AXTNCND7EB4BU6UWVHW4AA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
