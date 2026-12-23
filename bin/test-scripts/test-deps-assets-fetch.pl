#!/usr/bin/env perl
use v5.32.0;
use strict;
use English;
use warnings;

## fetch and release-tree assets against a temp dir : a fake curl serves ##
## fixture files, checksums decide, a user path resolves through users   ##

use File::Spec;
use File::Temp  qw| tempdir |;
use File::Path  qw| make_path |;
use FindBin     qw| $RealBin |;
use Digest::SHA ();
use POSIX       ();

my $ROOT;

BEGIN {
    my $up_dir = File::Spec->updir;
    $ROOT = File::Spec->catdir( $RealBin, $up_dir, $up_dir );
    unshift @INC, File::Spec->catdir( $ROOT, qw| data lib-path pm | );
}

use AMOS7::deps::assets qw| asset_state install_asset |;

my ( $pass_count, $fail_count ) = ( 0, 0 );

sub check {
    my ( $label, $condition ) = @ARG;
    if   ($condition) { $pass_count++; say "ok   : $label" }
    else              { $fail_count++; say "FAIL : $label" }
    return $condition;
}

sub spew {
    my ( $path, $text, $mode ) = @ARG;
    open( my $fh, '>', $path ) or die "cannot write $path : $OS_ERROR";
    print {$fh} $text;
    close($fh);
    chmod( $mode, $path ) if defined $mode;
    return;
}

sub sum_of {
    return Digest::SHA->new(256)->addfile( shift, 'b' )->hexdigest;
}

my $work  = tempdir( 'CLEANUP' => 1 );
my $serve = "$work/serve";
my $fbin  = "$work/fake-bin";
make_path( $serve, $fbin );

## fake curl : -o <file> <url> copies $serve/<url basename> ##
spew( "$fbin/curl", <<"SH", 0755 );
#!/bin/sh
out='' ; url=''
while [ \$# -gt 0 ] ; do
  case "\$1" in -o) out="\$2" ; shift ;; -*) ;; *) url="\$1" ;; esac
  shift
done
cp "$serve/\$(basename "\$url")" "\$out"
SH
local $ENV{'PATH'} = "$fbin:$ENV{PATH}";

##[ fetch ]###################################################################

spew( "$serve/voice.onnx", "voice-bytes\n" );
my $sum = sum_of("$serve/voice.onnx");
my $dst = "$work/share/piper/voice.onnx";

my $state = asset_state( $ROOT, "fetch $dst https://h/x/voice.onnx $sum" );
check( 'fetch : missing before install', !$state->{'ok'} );
my ($ok) = install_asset($state);
check( 'fetch : installs',         $ok );
check( 'fetch : content verified', sum_of($dst) eq $sum );
check( 'fetch : ok after install',
    asset_state( $ROOT, "fetch $dst https://h/x/voice.onnx $sum" )->{'ok'} );

my $bad = 'f' x 64;
$state = asset_state( $ROOT,
    "fetch $work/other.onnx https://h/x/voice.onnx $bad" );
($ok) = install_asset($state);
check( 'fetch : checksum mismatch refused',
    ( !$ok and $state->{'detail'} =~ m|checksum mismatch| ) );
check( 'fetch : nothing left on mismatch',
    ( !-e "$work/other.onnx" and !glob("$work/other.onnx.p7-deps-new-*") ) );

check(
    'fetch : a missing sha is refused',
    asset_state( $ROOT, "fetch $dst https://h/x/voice.onnx nope" )->{'detail'}
        =~ m|sha256|
);

my $me   = ( CORE::getpwuid($EUID) )[0];
my $home = ( CORE::getpwuid($EUID) )[7];
$state = asset_state(
    $ROOT,
    "fetch ~<k.user>/p7-none/v https://h/x/v $sum",
    { 'users' => { 'k.user' => $me } }
);
check(
    'fetch : user path resolves to the home',
    ( $state->{'path'} // '' ) eq "$home/p7-none/v"
);
check(
    'fetch : unresolved user key reported',
    asset_state( $ROOT, "fetch ~<k.none>/v https://h/x/v $sum", {} )
        ->{'detail'} =~ m|unresolved user|
);

##[ release-tree ]############################################################

my $arch = ( POSIX::uname() )[4];
my $tree = "$work/build/tool_$arch";
make_path("$tree/tool/data");
spew( "$tree/tool/tool", "#!/bin/sh\necho 1.0\n", 0755 );
spew( "$tree/tool/data/x", "x\n" );
system( qw| tar -czf |, "$serve/tool_$arch.tar.gz", qw| -C |, $tree, 'tool' )
    == 0
    or die 'tar failed';
my $tsum  = sum_of("$serve/tool_$arch.tar.gz");
my $entry = "release-tree $work/bin/tool $work/lib/tool-1 "
    . "https://h/r/tool_<arch>.tar.gz $arch=$tsum";

$state = asset_state( $ROOT, $entry );
check( 'release-tree : missing before install', !$state->{'ok'} );
($ok) = install_asset($state);
check( 'release-tree : installs',           $ok );
check( 'release-tree : link to the binary', -l "$work/bin/tool" );
check( 'release-tree : data beside the binary',
    -f "$work/lib/tool-1/data/x" );
check(
    'release-tree : ok after install',
    asset_state( $ROOT, $entry )->{'ok'}
);
check(
    'release-tree : other arch has no pin',
    asset_state( $ROOT,
        "release-tree $work/bin/t2 $work/lib/t2 https://h/t2.tgz none=$tsum" )
        ->{'detail'} =~ m|no pinned release|
);

say "\n$pass_count passed, $fail_count failed";
exit( $fail_count ? 1 : 0 );

#,,,.,,.,,.,,,.,.,,..,.,,,.,.,,,,,,,.,..,,...,..,,...,...,.,,,,,.,,..,...,,,,,
#UAFS4VPU4EJ7WNVKK3WH2Y4LPKFRA4PNYWH2G2GHRR5EJC6ZDOOTU3CQZC4Z2TBVYM7UA7STDOQXG
#\\\|DDUZ2IMVETTOSJVDSRUZMA262W4OKYKBPXPOUV2KB4XVJV3KCQV \ / AMOS7 \ YOURUM ::
#\[7]NZCYNO6YW2NFVDB2K55OSSM5E4EHB2KRBVA6R3YNEA3O5QEKZCBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
