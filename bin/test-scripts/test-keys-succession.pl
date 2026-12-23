#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;

## the production runtime [ bin/Protocol-7 : use utf8 + Encode ] loads the ##
## bytes pragma transitively. mirror that here, as the precedent tests do. ##
use bytes;

## keys.console.succession : an admin looks at the successors of a client ##
## key and decides. the REAL module, the REAL store and the REAL re-pin   ##
## command work in temp directories with throwaway keys. no zenka.        ##

use File::Spec;
use File::Spec::Functions qw| catfile |;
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
use Crypt::Misc               qw| encode_b32r |;

use constant TRUE    => 5;
use constant FALSE   => 0;
use constant UNKNOWN => 2;

our %code;
our %data;
our %keys;

my $fail_count = 0;
my $test_count = 0;

sub ok {
    my ( $cond, $label ) = @ARG;
    $test_count++;
    if ($cond) { say "  ok   : $label"; return 1 }
    $fail_count++;
    say "  FAIL : $label";
    return 0;
}

## mirrored from bin/Protocol-7 [ use open :encoding(UTF-8), File::stat ] : ##
## no bytes : the harness's own 'use bytes' must not leak into the modules  ##
my $runtime_pragmas
    = q{no bytes; use File::stat; use open qw| :encoding(UTF-8) |;};

## $prefix : source prepended inside the compiled sub [ the .cmd. header ] ##
sub compile_module {
    my ( $module_name, $prefix ) = @ARG;
    $prefix //= '';
    my $src_path
        = File::Spec->catfile( $main::root_path, 'src', $module_name );
    open( my $fh, '<', $src_path ) or die "cannot read $src_path : $!";
    my $src = join( '', <$fh> );
    close($fh);
    my $translated = p7_syntax__translate($src);
    my $cref       = eval "$runtime_pragmas sub {\n$prefix\n# "
        . "line 1 \"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR" if not defined $cref;
    $code{$module_name} = $cref;
    return $cref;
}

## --- tempdir : incoming + authorized + user-keys dirs ------------------- ##
my $tmp           = tempdir( CLEANUP => 1 );
my $incoming_dir  = catfile( $tmp, qw| remote-keys incoming  | );
my $auth_base_dir = catfile( $tmp, qw| remote-keys authorized | );
my $key_dir       = catfile( $tmp, qw| user-keys | );

mkdir catfile( $tmp, qw| remote-keys | ) or die;
mkdir $incoming_dir                      or die;
mkdir $auth_base_dir                     or die;
mkdir $key_dir                           or die;

my @logged;
$code{'base.logs'}       = sub { push @logged, [@ARG]; return };
$code{'base.log'}        = sub { push @logged, [@ARG]; return };
$code{'base.str.os_err'} = sub { return "$OS_ERROR" };
$code{'base.exit'}       = sub { die sprintf "EXIT:%s\n", join '', @ARG };
$code{'file.slurp'}      = sub {
    open( my $fh, '<', $ARG[0] ) or return \undef;
    local $INPUT_RECORD_SEPARATOR;
    my $c = readline($fh);
    close($fh);
    return \$c;
};
$code{'crypt.C25519.key_vars'} = sub {
    return {
        incoming_dir => $incoming_dir,
        auth_dir     => $auth_base_dir,
    };
};
## like the real resolver : the only option is holder => root ##
$code{'crypt.C25519.key_path'} = sub {
    return undef if defined $ARG[1];
    my $base = catfile( $key_dir, $ARG[0] );
    return {
        key_dir      => $key_dir,
        key_basepath => $base,
        key_filename => { map { $ARG => "$base.$ARG" } qw| secret public | },
        holder       => 'user',
    };
};

$code{'base.host.config_dir'} = sub { return catfile( $tmp, 'host' ) };
compile_module(qw| keys.console.re-pin |);
compile_module(qw| keys.root_registry_note |);
compile_module(qw| keys.console.succession |);

## --- helpers ------------------------------------------------------------ ##
sub put_pin {
    my ( $username, $b32 ) = @ARG;
    my $pin_file = catfile( $incoming_dir, "$username.public" );
    open( my $fh, '>', $pin_file ) or die;
    print {$fh} $b32, "\n";
    close($fh);
    return $pin_file;
}

sub authorize {
    my ( $zenka, $username, $target ) = @ARG;
    my $zenka_dir = catfile( $auth_base_dir, $zenka );
    mkdir $zenka_dir if not -d $zenka_dir;
    my $link = catfile( $zenka_dir, "$username.public" );
    symlink( $target, $link ) or die;
    return $link;
}

sub slurp_b32 {
    open( my $fh, '<', shift ) or return '';
    chomp( my $line = readline($fh) );
    return $line;
}

## runs the command with captured stdout, converting base.exit into a code ##
sub run_cmd {
    my ( $arg, $name ) = @ARG;
    $name //= 'succession';
    my $stdout = '';
    local *STDOUT;
    open( STDOUT, '>', \$stdout ) or die;
    my $ok  = eval { $code{"keys.console.$name"}->($arg); 1 };
    my $err = $EVAL_ERROR;
    return { 'out' => $stdout, 'code' => $ok ? undef : $err };
}

use AMOS7::KeySuccession       qw| build_statement statement_id |;
use AMOS7::KeySuccession::Host qw| host_offer host_keys host_directory |;
use AMOS7::N7FS::Sign          qw| seed_signer |;

require Digest::BMW;
my %signer = map { $ARG => seed_signer( $ARG x 32 ) } qw| a b c x |;
my %pub    = map { $ARG => $signer{$ARG}{'pub'} } keys %signer;
my $now    = time;
my $says   = sub {
    my ( $old, $new, $sequence, $previous ) = @ARG;
    return build_statement(
        'old_signer' => $signer{$old},
        'new_signer' => $signer{$new},
        'identity'   => 'user:'
            . encode_b32r( Digest::BMW::bmw_384( $pub{'a'} ) ),
        'key_role'       => 'user.auth',
        'sequence'       => $sequence,
        'previous'       => $previous,
        'valid_from'     => $now - 9,
        'old_auth_until' => $now - 9,
        'issued_at'      => $now - 9,
        'reason'         => 'manual'
    );
};
my %scope = (
    'base'   => catfile( $tmp, qw| remote-keys succession | ),
    'zenka'  => 'cube',
    'user'   => 'guest',
    'pin'    => $pub{'a'},
    'policy' => { 'end' => 'confirm' }
);
my $counts = sub {
    my $rule = host_keys( %scope, 'now' => time, @ARG );
    my %name = reverse %pub;
    return join ' ', map { $name{ $ARG->{'pub'} } } $rule->{'keys'}->@*;
};
my $offer = sub { host_offer( %scope, 'now' => time, 'statement' => shift ) };

my $usage = qr|expected '<zenka>|;
ok( run_cmd($ARG)->{'out'} =~ $usage, "usage : '$ARG'" )
    for '', 'guest', 'cube:guest shout', 'cube:guest confirm',
    'cube:guest follow 1', 'cube:guest confirm 1 2', '../cube:guest';
ok( run_cmd('cube:guest')->{'out'} =~ m|is not authorized|,
    'nobody without a pinned key' );

authorize( 'cube', 'guest', put_pin( 'guest', encode_b32r( $pub{'a'} ) ) );
my $got = run_cmd('cube:guest');
ok( $got->{'out'} =~ m|at 'cube' : none| && !defined $got->{'code'},
    'no successor : said so' );
ok( run_cmd('cube:guest confirm 1')->{'out'} =~ m|not done cleanly|,
    'nothing to confirm' );
ok( !-e $scope{'base'}, 'looking creates nothing' );

my $s1 = $says->( 'a', 'b', 1, 'genesis' );
ok( $offer->($s1)->{'word'} eq 'taken', 'a successor is taken' );
$got = run_cmd('cube:guest');
ok( index( $got->{'out'}, encode_b32r( $pub{'b'} ) ) > 0
        && $got->{'out'} =~ m|confirm 1' leaves only|
        && $got->{'out'} =~ m|an old key logged in last on|,
    'shown with its key and what to do'
);
ok( run_cmd('cube:guest confirm 2')->{'out'} =~ m|not done cleanly|
        && $counts->() eq 'b a',
    'another step is not confirmed'
);
ok( !defined run_cmd('cube:guest confirm 1')->{'code'} && $counts->() eq 'b',
    'confirmed : the new key alone'
);
my ( $s2, $theft )
    = map { $says->( 'b', $ARG, 2, statement_id($s1) ) } qw| c x |;
$offer->($s2);
$offer->($theft);
ok( $counts->() eq 'b', 'two successors : the key before them' );
$got = run_cmd('cube:guest');
ok( $got->{'out'} =~ m|TWO SUCCESSORS|
        && index( $got->{'out'}, statement_id($s2) ) > 0
        && index( $got->{'out'}, statement_id($theft) ) > 0,
    'both are shown'
);
run_cmd( 'cube:guest use-key ' . statement_id($s2) );
ok( $counts->() eq 'c', 'the chosen one alone' );
run_cmd('cube:guest pin-only');
ok( $counts->() eq 'a', 'pin-only' );
run_cmd('cube:guest follow');
ok( $counts->() eq 'c', 'and back' );

## by hand to a new key, and by hand back to the retired one ##
run_cmd( 'cube:guest ' . encode_b32r( $pub{'x'} ), 're-pin' );
ok( $counts->( 'pin' => $pub{'x'} ) eq 'x', 're-pinned : a fresh start' );
sleep 1;    ## the name of the kept pin has seconds ##
$got = run_cmd( 'cube:guest ' . encode_b32r( $pub{'a'} ), 're-pin' );
ok( $counts->() eq 'a' && !defined $got->{'code'},
    're-pinned to a retired key : the admin has the last word'
);

my ($store) = glob host_directory(%scope) . '/*.witness';
open( my $fh, '>', $store ) or die;
close($fh);
$got = run_cmd('cube:guest');
ok( $got->{'out'} =~ m|are refused until| && defined $got->{'code'},
    'damaged : said so, with what it means' );
ok( !eval { $counts->(); TRUE }, 'damaged : nobody' );
ok( !defined run_cmd('cube:guest forget')->{'code'} && $counts->() eq 'a',
    'forgotten : the pinned key again' );
ok( ( () = glob host_directory(%scope) . '.*.old' ) == 1, 'and kept aside' );

## a retired key whose store cannot be settled does not become the pin ##
$offer->($s1);
sleep 1;
run_cmd( 'cube:guest ' . encode_b32r( $pub{'x'} ), 're-pin' );
{
    no warnings 'once';
    local $AMOS7::KeySuccession::Witness::BEFORE_WRITE
        = sub { die "no space\n" };
    sleep 1;
    $got = run_cmd( 'cube:guest ' . encode_b32r( $pub{'a'} ), 're-pin' );
    ok( defined $got->{'code'}
            && slurp_b32( catfile( $incoming_dir, 'guest.public' ) ) eq
            encode_b32r( $pub{'x'} ),
        're-pin : not settled, not pinned'
    );
}
ok( $counts->() eq 'b a', 'and the store is as it was' );

## the history is checked once, a stranger cannot make it be read again ##
{
    no warnings 'redefine';
    my $reads = 0;
    my $load  = \&AMOS7::KeySuccession::Host::witness_load;
    local *AMOS7::KeySuccession::Host::witness_load
        = sub { $reads++; $load->(@ARG) };
    $counts->() for 1 .. 5;
    ok( $reads == 0, 'an unchanged store is not read again' );
    AMOS7::KeySuccession::Host::host_decide(
        %scope,
        'now'      => time,
        'action'   => 'confirm',
        'sequence' => 1
    );
    $reads = 0;
    ok( $counts->() eq 'b' && $reads == 1, 'a changed one is, once' );
}

## nobody stands still for a lock ##
open( my $lock, '+<', "$scope{'base'}-known/lock" ) or die;
flock( $lock, 2 )                                   or die;
$s2 = $says->( 'b', 'c', 2, statement_id($s1) );
my $began = time;
ok( !eval {
        host_offer( %scope, 'now' => time, 'wait' => 0, 'statement' => $s2 );
        TRUE;
    }
        && $EVAL_ERROR =~ m|busy|
        && time - $began <= 1
        && $counts->() eq 'b',
    'a held lock : busy at once, logins go on'
);
close($lock);

## others must not be able to exchange the store ##
foreach my $path ( $scope{'base'}, host_directory(%scope),
    glob host_directory(%scope) . '/*.witness' ) {
    my $mode = ( CORE::stat $path )[2] & 07777;
    chmod 0777, $path;
    ok( !eval { $counts->(); TRUE } && $EVAL_ERROR =~ m|writable for others|,
        'writable for others : refused'
    );
    chmod $mode, $path;
}
rename "$scope{'base'}/cube", "$scope{'base'}/elsewhere" or die;
symlink "$scope{'base'}/elsewhere", "$scope{'base'}/cube";
ok( !eval { $counts->(); TRUE }, 'a link on the way : refused' );
unlink "$scope{'base'}/cube";
rename "$scope{'base'}/elsewhere", "$scope{'base'}/cube";
ok( $counts->() eq 'b', 'and all is well again' );

## the identity is named after the first key ##
{
    my $foreign = build_statement(
        'old_signer'     => $signer{'c'},
        'new_signer'     => $signer{'x'},
        'identity'       => 'user:' . 'A' x 77,
        'key_role'       => 'user.auth',
        'sequence'       => 1,
        'previous'       => 'genesis',
        'valid_from'     => $now,
        'old_auth_until' => $now,
        'issued_at'      => $now,
        'reason'         => 'manual'
    );
    my $done = host_offer(
        %scope,
        'pin'       => $pub{'c'},
        'now'       => time,
        'statement' => $foreign
    );
    ok( $done->{'word'} eq 'identity', 'another identity : refused' );
}

## a labelled key <user>.<label> : its own pin, the store of the bare user ##
## [ where the login looks : succession-scope gets the claimed user name ] ##
{
    my %more   = map { $ARG => seed_signer( $ARG x 32 ) } qw| d e |;
    my %lscope = ( %scope, 'pin' => $more{'d'}{'pub'} );
    my %lname  = (
        $more{'d'}{'pub'} => 'd',
        $more{'e'}{'pub'} => 'e',
        $pub{'x'}         => 'x'
    );
    my $lcounts = sub {
        my $rule = host_keys( %lscope, 'now' => time, @ARG );
        return join ' ', map { $lname{ $ARG->{'pub'} } } $rule->{'keys'}->@*;
    };
    my $main_before = $counts->();
    authorize( 'cube', 'guest.laptop',
        put_pin( 'guest.laptop', encode_b32r( $more{'d'}{'pub'} ) ) );
    my $ls1 = build_statement(
        'old_signer' => $more{'d'},
        'new_signer' => $more{'e'},
        'identity'   => 'user:'
            . encode_b32r( Digest::BMW::bmw_384( $more{'d'}{'pub'} ) ),
        'key_role'       => 'user.auth',
        'sequence'       => 1,
        'previous'       => 'genesis',
        'valid_from'     => $now - 9,
        'old_auth_until' => $now - 9,
        'issued_at'      => $now - 9,
        'reason'         => 'manual'
    );
    ok( host_offer( %lscope, 'now' => time, 'statement' => $ls1 )->{'word'}
            eq 'taken',
        'labelled key : a successor is taken in the bare user store'
    );
    $got = run_cmd('cube:guest.laptop');
    ok( index( $got->{'out'}, encode_b32r( $more{'e'}{'pub'} ) ) > 0,
        'console cube:guest.laptop : shows that store' );
    ok( !defined run_cmd('cube:guest.laptop confirm 1')->{'code'}
            && $lcounts->() eq 'e',
        '  :.. confirm : the labelled pin follows its successor alone'
    );
    ok( $counts->() eq $main_before,
        '  :.. the main key of guest untouched' );
    ok( run_cmd('cube:guest.Bad')->{'out'}
            =~ m|expected <user> or <user>\.<label>|,
        'a malformed label : refused'
    );
    sleep 1;
    $got = run_cmd( 'cube:guest.laptop ' . encode_b32r( $pub{'x'} ),
        're-pin' );
    ok( !defined $got->{'code'}
            && slurp_b32( catfile( $incoming_dir, 'guest.laptop.public' ) )
            eq encode_b32r( $pub{'x'} )
            && $lcounts->( 'pin' => $pub{'x'} ) eq 'x'
            && $counts->() eq $main_before,
        're-pin guest.laptop : its own pin, the main key untouched'
    );
}

say '';
say ":: $test_count checks, $fail_count failed";
exit( $fail_count ? 1 : 0 );

#,,.,,,,.,,..,...,,..,,,.,.,.,,,,,,.,,..,,..,,..,,...,...,.,,,,,.,,..,.,.,,.,,
#DRHQY5H7XBJVBIKI3663O3EEXWQOYIPRV2QVH5IRBETBHCVC2WSEG27TIHPQ7LXQSIWGY3JV6JJIM
#\\\|CDNTGKMHM2SWQXYZU7QQEMSMQ6CA4K6TVJML23Z6CIMBB7ZP23D \ / AMOS7 \ YOURUM ::
#\[7]AFQZUCYAVBKAZIGDXM4ICY4OHOMX4Q2VFFGC2AYLYSTEPSZSHUBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
