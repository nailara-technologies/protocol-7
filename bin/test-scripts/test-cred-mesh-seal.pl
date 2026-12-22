#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use Cwd        qw| abs_path |;
use Socket     qw| AF_UNIX SOCK_STREAM PF_UNSPEC |;
use IO::Handle;
use POSIX qw| WNOHANG |;

## cred-mesh C4 : one holder with authenticated sealing. the real key holder
## child runs forked over a real socketpair [ start_child \ child \ parent ],
## SEAL \ OPEN \ CHECK in it, store.local and the migration on a temp dir

use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up = File::Spec->updir;
    $main::root_path = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    unshift @INC,
        File::Spec->catdir( $main::root_path, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use AMOS7::B32                ();
use AMOS7::13                 ();
use AMOS7::Twofish            ();
use Crypt::Misc               ();
use Crypt::Curve25519         ();
use Crypt::Ed25519            ();
use Crypt::PRNG::Fortuna      ();
use IO::AIO                   ();

*main::encode_b32r = \&AMOS7::B32::encode_b32r;
*main::decode_b32r = *main::decode_b32r = \&AMOS7::B32::decode_b32r;

our ( %data, %code, $ARG, @ARG, $call );
my ( $checks, $failed ) = ( 0, 0 );

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $checks++;
    $failed++ if not $cond;
    say $cond ? "ok   : $label" : "FAIL : $label";
}

sub slurp {
    my $path = File::Spec->catfile( $main::root_path, @ARG );
    open( my $fh, '<:encoding(UTF-8)', $path ) or die "cannot read $path";
    local $RS = undef;
    return scalar <$fh>;
}

foreach my $name (
    qw| cred-mesh.key_holder.child cred-mesh.key_holder.parent
    cred-mesh.util.key_holder.start_child cred-mesh.util.key_holder.subkeys
    cred-mesh.util.key_holder.seal cred-mesh.util.key_holder.open
    cred-mesh.util.key_holder.check cred-mesh.util.key_holder.encrypt
    cred-mesh.util.key_holder.decrypt cred-mesh.util.key_holder.sign
    cred-mesh.encrypt cred-mesh.decrypt cred-mesh.store.local
    cred-mesh.store.migrate_sealed cred-mesh.cmd.migrate-sealed |
) {
    my $src = slurp( 'src', $name );
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;    ## signature block off ##
    $code{$name} = eval 'sub { ' . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
}

## stubs : what the zenka runtime gives ##
my $dir = tempdir( CLEANUP => 1 );
my ( @logs, @warns, $corrupt_write, $die_write );
my $fortuna = Crypt::PRNG::Fortuna->new;
my $nt      = 0;

$code{'base.logs'} = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
$code{'base.s_warn'}
    = sub { push @warns, sprintf $ARG[0], @ARG[ 1 .. $#ARG ] };
$code{'base.ntime.b32'}      = sub { 'NT' . ++$nt };
$code{'base.time'}           = sub { Time::HiRes::time() };
$code{'base.perlmod.load'}   = sub { eval "require $ARG[0]; 1" };
$code{'base.perlmod.loaded'} = sub {
    ( my $f = "$ARG[0].pm" ) =~ s|::|/|g;
    exists $INC{$f};
};
$code{'base.prng.bytes'} = sub { $fortuna->bytes( $ARG[0] ) };
$code{'base.fork'}       = sub {
    my $pid = fork;
    $fortuna = Crypt::PRNG::Fortuna->new if defined $pid and $pid == 0;
    return $pid;
};
$code{'base.exists.sub-process'} = sub { waitpid( $ARG[0], WNOHANG ) == 0 };

## a real BMW-512 digest, shown as hex : the L13 harmonizer is not the subject
## here
$code{'chk-sum.bmw.calculate_L13_sum'} = sub { unpack 'H*', $ARG[0] };

$code{'file.zenka_dir.data_path'} = sub {$dir};
$code{'file.zenka_dir.load'}      = sub {
    my $p = "$dir/$ARG[0]";
    return undef if not -f $p;
    open( my $fh, '<:raw', $p ) or return undef;
    local $RS = undef;
    my $c = <$fh>;
    return \$c;
};
$code{'file.zenka_dir.write'} = sub {
    my ( $rel, $sref, $mode, $perm ) = @ARG;
    my $p = "$dir/$rel";
    ( my $d = $p ) =~ s|/[^/]+$||;
    mkdir $d if not -d $d;
    my $content = $sref->$*;
    die "injected die\n" if defined $die_write and $rel =~ $die_write;
    if ( defined $corrupt_write and $rel =~ $corrupt_write ) {
        substr( $content, -1, 1 ) ^.= "\x01";
    }
    open( my $fh, ( $mode eq '>>' ? '>>:raw' : '>:raw' ), $p )
        or return undef;
    print {$fh} $content;
    close $fh or return undef;
    chmod $perm // 0600, $p;
    return TRUE;
};
$code{'file.zenka_dir.unlink_file'} = sub { unlink "$dir/$ARG[0]" };

$data{'system'}{'zenka'}{'name'} = 'cred-mesh';

## a known holder secret, so the legacy store can be made the old way ##
my $secret = Crypt::Misc::random_bytes(32);
{
    my $b32 = encode_b32r( 'U:' . $secret );
    $code{'file.zenka_dir.write'}->( 'fabric.secret', \"$b32\n", '>', 0600 );
}

my $parent = $code{'cred-mesh.key_holder.parent'};
ok( $parent->('start'), 'key holder child forked over a socketpair' );

## round trip ##
my $value  = "secret-value \x00\xff binary";
my $sealed = $parent->( 'SEAL', 'slot.a', $value );
ok( defined $sealed && substr( $sealed, 0, 4 ) eq 'CMS1',
    'SEAL : CMS1 blob' );
ok( defined $sealed && index( $sealed, 'secret-value' ) == -1,
    'SEAL : the value is not in the blob' );
ok( ( $parent->( 'OPEN', 'slot.a', $sealed ) // '' ) eq $value,
    'OPEN : round trip' );

## moved slot fails ##
my $r = $parent->( 'OPEN', 'slot.b', $sealed );
ok( !defined $r, 'OPEN : a value moved to another slot fails' );
ok( ( $data{'cred-mesh'}{'key_holder'}{'last_error'} // '' )
        =~ m|authentication failed|,
    'OPEN : clear reason in last_error'
);
ok( !grep( { index( $ARG, 'secret-value' ) != -1 } @warns, @logs ),
    'no value in a warning or log' );

## flipped byte fails, every region ##
foreach my $pos ( 0, 4, 16, 32, length($sealed) - 1 ) {
    my $bad = $sealed;
    substr( $bad, $pos, 1 ) ^.= "\x80";
    ok( !defined $parent->( 'OPEN', 'slot.a', $bad ),
        "OPEN : flipped byte at $pos fails"
    );
}
ok( !defined $parent->( 'OPEN', 'slot.a', 'short' ),
    'OPEN : short input fails' );
ok( $parent->( 'OPEN', 'slot.a', $sealed ) eq $value,
    'child still answers after failures [ no crash ]'
);

## nonce uniqueness ##
my %nonce;
my $seals = 500;
for ( 1 .. $seals ) {
    my $b = $parent->( 'SEAL', 'slot.a', 'same' );
    $nonce{ substr( $b, 4, 12 ) }++ if defined $b;
}
ok( scalar( keys %nonce ) == $seals, "nonce unique over $seals seals" );

## CHECK : keyed, slot bound, stable ##
my $c1 = $parent->( 'CHECK', 'slot.a', 'data' );
ok( defined $c1 && $c1 eq $parent->( 'CHECK', 'slot.a', 'data' ),
    'CHECK : stable' );
ok( $c1 ne ( $parent->( 'CHECK', 'slot.b', 'data' ) // '' ),
    'CHECK : slot bound' );
ok( !defined $parent->( 'ENCRYPT', 'slot.a', 'x' ), 'ENCRYPT op is gone' );

## subkeys separate ##
my $sk = $code{'cred-mesh.util.key_holder.subkeys'}->($secret);
ok( $sk && $sk->{'seal'} ne $sk->{'check'} && $sk->{'seal'} ne $secret,
    'hkdf subkeys : seal, check and holder key all differ'
);

## store.local : write seals, read opens ##
ok( $code{'cred-mesh.store.local'}->( 'write', 'slot.s', 'v1' ),
    'store write' );
ok( -f "$dir/store/slot.s.sealed", 'store write : .sealed file' );
ok( ( $code{'cred-mesh.store.local'}->( 'read', 'slot.s' ) // '' ) eq 'v1',
    'store read : opens' );
rename "$dir/store/slot.s.sealed", "$dir/store/slot.t.sealed";
ok( !defined $code{'cred-mesh.store.local'}->( 'read', 'slot.t' ),
    'store read : a file moved to another slot name fails'
);
ok( ( $data{'cred-mesh'}{'store'}{'last_error'} // '' ) =~ m|authentication|,
    'store read : reason kept'
);
unlink "$dir/store/slot.t.sealed";

## legacy store, the old way ##
my $legacy = sub {
    my ( $slot, $v ) = @ARG;
    my $enc = $code{ 'cred-mesh.util.k' . 'ey_holder.encrypt' }
        ->( $secret, $slot, $v );
    $code{'file.zenka_dir.write'}->( "store/$slot.enc", \$enc, '>', 0600 );
};
my %old = ( 'leg.one' => 'value-one', 'leg.two' => 'value-two-longer' );
$legacy->( $ARG, $old{$ARG} ) foreach sort keys %old;
ok( ( $code{'cred-mesh.store.local'}->( 'read', 'leg.one' ) // '' ) eq
        'value-one',
    'store read : legacy .enc fallback'
);

my $snapshot = sub {
    opendir( my $dh, "$dir/store" ) or return '';
    my @f = sort grep { !m|^\.| } readdir $dh;
    return join ',', map {
        open( my $fh, '<:raw', "$dir/store/$ARG" );
        local $RS = undef;
        my $c = <$fh>;
        "$ARG:" . unpack( 'H*', $c // '' );
    } @f;
};

## dry run changes nothing ##
my $before = $snapshot->();
local $call = { 'args' => '' };
$r = $code{'cred-mesh.cmd.migrate-sealed'}->();
ok( $r->{'mode'} eq 'size', 'dry run : size reply' );
ok( $r->{'data'} =~ m|dry run : 2 legacy : 2 to seal|, 'dry run : report' );
ok( $snapshot->() eq $before,                 'dry run : store unchanged' );
ok( !-e "$dir/store/sealed.manifest",         'dry run : no manifest' );
ok( !glob("$dir/store-backup.*"),             'dry run : no backup dir' );
ok( index( $r->{'data'}, 'value-one' ) == -1, 'dry run : no value in reply' );

$call = { 'args' => '-bogus' };
ok( $code{'cred-mesh.cmd.migrate-sealed'}->()->{'mode'} eq 'false',
    'unknown argument refused' );

## a failed verify keeps the old store ##
$corrupt_write = qr|^store/leg\.two\.sealed$|;
$call          = { 'args' => '-apply' };
$r             = $code{'cred-mesh.cmd.migrate-sealed'}->();
$corrupt_write = undef;
ok( $r->{'mode'} eq 'false',           'failed verify : false' );
ok( index( $r->{'data'}, "\n" ) == -1, 'failed verify : one line reply' );
ok( $r->{'data'} =~ m|verify of leg\.two failed|,
    'failed verify : reported' );
ok( -f "$dir/store/leg.one.enc" && -f "$dir/store/leg.two.enc",
    'failed verify : old store kept' );
ok( !-e "$dir/store/leg.one.sealed" && !-e "$dir/store/leg.two.sealed",
    'failed verify : new sealed files removed' );
ok( ( $code{'cred-mesh.store.local'}->( 'read', 'leg.two' ) // '' ) eq
        'value-two-longer',
    'failed verify : values still readable'
);

## a die between write and verify removes the new files ##
$die_write = qr|^store/leg\.two\.sealed$|;
$r         = $code{'cred-mesh.cmd.migrate-sealed'}->();
$die_write = undef;
ok( $r->{'mode'} eq 'false' && $r->{'data'} =~ m|aborted|,
    'die in write : false, aborted' );
ok( !-e "$dir/store/leg.one.sealed" && -f "$dir/store/leg.one.enc",
    'die in write : new files removed, old store kept'
);

## a broken legacy file refuses apply, writes nothing ##
{
    ## too short : the legacy format has no mac, random 48 bytes can pass ##
    ## its padding check                                                  ##
    my $bad = 'x' x 20;
    $code{'file.zenka_dir.write'}->( 'store/leg.bad.enc', \$bad, '>', 0600 );
    my $pre = $snapshot->();
    my @bk  = glob "$dir/store-backup.*";
    $r = $code{'cred-mesh.cmd.migrate-sealed'}->();
    ok( $r->{'mode'} eq 'false' && $r->{'data'} =~ m|apply refused|,
        'broken legacy file : apply refused' );
    ok( $snapshot->() eq $pre, 'broken legacy file : store unchanged' );
    my @bk2 = glob "$dir/store-backup.*";
    ok( @bk2 == @bk, 'broken legacy file : no new backup' );
    unlink "$dir/store/leg.bad.enc";
}

## apply verified ##
$r = $code{'cred-mesh.cmd.migrate-sealed'}->();
ok( $r->{'mode'} eq 'size',                            'apply : size reply' );
ok( $r->{'data'} =~ m|verified, legacy files removed|, 'apply : verified' );
ok( !-e "$dir/store/leg.one.enc" && !-e "$dir/store/leg.two.enc",
    'apply : legacy files removed after verify' );
foreach my $slot ( sort keys %old ) {
    ok( ( $code{'cred-mesh.store.local'}->( 'read', $slot ) // '' ) eq
            $old{$slot},
        "apply : $slot opens to the old value"
    );
}
my @backups = sort glob "$dir/store-backup.*";
ok( @backups
        && -f "$backups[-1]/leg.one.enc"
        && -f "$backups[-1]/leg.two.enc",
    'apply : backup of the old store kept'
);
my $mf = $code{'file.zenka_dir.load'}->('store/sealed.manifest');
ok( $mf && $$mf =~ m|^leg\.one = [0-9a-f]{128}$|m,
    'apply : keyed BMW manifest' );
ok( !grep( {m{value-(?:one|two)}} @logs, @warns ),
    'apply : no value in a log' );

$r = $code{'cred-mesh.cmd.migrate-sealed'}->();
ok( $r->{'data'} =~ m|nothing to migrate|,
    'second apply : nothing to migrate'
);

## the access list and the load-early list name the new command ##
my $v7 = slurp(qw| cfg zenki cred-mesh zenka.v7 |);
ok( $v7 =~ m|^\s+migrate-sealed \\$|m,
    'zenka.v7 : migrate-sealed in access list'
);
my $early = slurp(qw| cfg zenki cred-mesh subroutines.load-early |);
ok( $early =~ m|cred-mesh\.util\.key_holder\.seal|,
    'load-early lists the seal module' );

kill 'TERM', $data{'cred-mesh'}{'key_holder'}{'pid'};
waitpid( $data{'cred-mesh'}{'key_holder'}{'pid'}, 0 );

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,,.,.,.,,..,.,.,.,,,,..,...,.,,,,.,,,..,,,.,..,,...,...,...,..,,.,,,.,.,.,.,
#EFWKAE4G7GP77KHKLEB7TYW3JZVDM7NV26U2N7QWTT3XOUIQCCHZPE2L5NDOKRZKC2H5OTXPW5XAG
#\\\|2L4EMLMXENZSWJKEUPQBEEV53JDCU5KTEPWYMMMK7UKVA6RAFJ2 \ / AMOS7 \ YOURUM ::
#\[7]4AZTC7HMRSYYVUVMMPNYS46SLRBPKYCLCC45TEM4CN2JO3K2PMBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
