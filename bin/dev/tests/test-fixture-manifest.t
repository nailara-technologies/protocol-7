#!/usr/bin/env perl

## unsigned test fixtures [ brief 117 ] : AMOS7::TestFixture decides, the ##
## pre-commit hook runs in a throwaway git tree with a stub verifier : a  ##
## listed fixture passes, a changed one, an unlisted one, one outside     ##
## bin/dev/tests/data/<dir>/ and one behind an unsigned or unstaged       ##
## manifest are refused                                                   ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile catdir |;
use File::Path            qw| make_path |;
use File::Temp            qw| tempdir |;
use File::Copy            qw| copy |;
use FindBin               qw| $RealBin |;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::TestFixture;

my $hook = $ENV{'P7_HOOK_UNDER_TEST'}
    // catfile( $root, qw| bin dev git-hooks pre-commit | );

my $footer = "#,,,.,,\n#\\\\\\|X \\ / AMOS7 \\ YOURUM "
    . "::\n#\\[7]X 7  DATA SIGNATURE ::\n#:::::\n";

##[ module ]##################################################################

my $where = AMOS7::TestFixture::fixture_manifest_for(
    'bin/dev/tests/data/render-graph/fixture.zenka.log');
is_deeply(
    $where,
    [   'bin/dev/tests/dat' . 'a/render-graph.bmw',
        'render-graph/fixture.zenka.log'
    ],
    'fixture path maps to its dir manifest'
);
is( AMOS7::TestFixture::fixture_manifest_for($ARG),
    undef, "not a fixture : $ARG" )
    for qw|
    bin/dev/tests/data/loose.log
    bin/dev/tests/other/fixture.log
    bin/dev/tests/data/render-graph.bmw
    bin/dev/tests/data/a/../../x.log
    src/base.log
    |;

my $bytes = "line one\nline two\n";
my $sum   = AMOS7::TestFixture::bmw384_bytes($bytes);
like( $sum, qr|^[A-Z2-7]{64}$|, 'bmw384 checksum shape' );
my $manifest
    = "## bmw384 manifest : d\n## format          : checksum size "
    . "path\n##\n$sum  18  d/f.log\n$sum  18  ../escape.log\n$footer";

my $path = 'bin/dev/tests/data/d/f.log';
is( AMOS7::TestFixture::fixture_state( $path, $manifest, $bytes ),
    'match', 'listed fixture with its bytes : match' );
is( AMOS7::TestFixture::fixture_state( $path, $manifest, "$bytes!" ),
    'changed', 'changed fixture : changed' );
is( AMOS7::TestFixture::fixture_state(
        'bin/dev/tests/data/d/g.log', $manifest, $bytes
    ),
    'unlisted',
    'fixture without an entry : unlisted'
);
is( AMOS7::TestFixture::fixture_state( $path, undef, $bytes ),
    'unlisted', 'fixture without a manifest : unlisted' );
is( AMOS7::TestFixture::fixture_state(
        'bin/dev/tests/escape.log', $manifest, $bytes
    ),
    'none',
    'outside the fixture dir : none'
);
ok( !exists AMOS7::TestFixture::parse_manifest($manifest)->{'../escape.log'},
    'a .. entry is dropped'
);
ok( AMOS7::TestFixture::manifest_signed($manifest) == TRUE,
    'footer seen as signed' );
ok( AMOS7::TestFixture::manifest_signed("$sum  18  d/f.log\n") == FALSE,
    'no footer : unsigned' );

## the real fixture and its manifest in this tree ##
{
    my $fixture = 'bin/dev/tests/data/render-graph/fixture.zenka.log';
    my $bmw     = 'bin/dev/tests/data/render-graph.bmw';
    if ( -f "$root/$fixture" and -f "$root/$bmw" ) {
        my $read = sub {
            open( my $fh, '<:raw', "$root/$ARG[0]" ) or die "$ARG[0] : $!";
            local $INPUT_RECORD_SEPARATOR;
            return scalar <$fh>;
        };
        is( AMOS7::TestFixture::fixture_state(
                $fixture, $read->($bmw), $read->($fixture)
            ),
            'match',
            'render-graph fixture matches its manifest'
        );
        ok( AMOS7::TestFixture::fixture_listed( $fixture, $root ) == TRUE,
            'render-graph fixture listed for the signer' );
    }
}

##[ hook in a throwaway tree ]################################################

sub write_file {
    my ( $file, $content, $mode ) = @ARG;
    ( my $dir = $file ) =~ s|/[^/]+$||;
    make_path($dir);
    open( my $fh, '>:raw', $file ) or die "$file : $!";
    print $fh $content;
    close $fh;
    chmod( $mode, $file ) if defined $mode;
}

sub tree {
    my $t = tempdir( CLEANUP => 1 );
    system( qw| git init -q |, $t ) == 0 or die 'git init';
    make_path("$t/bin/dev/git-hooks");
    copy( $hook, "$t/bin/dev/git-hooks/pre-commit" ) or die "hook : $!";
    make_path("$t/data/lib-path");
    symlink( "$root/data/lib-path/pm", "$t/data/lib-path/pm" ) or die $!;
    write_file( "$t/bin/admin/restore-permissions",
        "#!/bin/sh\nexit 0\n", 0755 );
    write_file( "$t/cfg/protocol-7.src-ver", "000000-0000.0\n" );

    ## stub verifier : every :inlist: file needs a footer ##
    write_file( "$t/bin/Protocol-7", <<'EOS', 0755 );
#!/bin/sh
shift 2
[ "$1" = ":inlist:" ] && shift
rc=0
for f in "$@"; do
    grep -q 'DATA SIGNATURE' "$f" || { echo ":E: no signature present :: $f"; rc=1; }
done
exit $rc
EOS
    return $t;
}

sub run_hook {
    my ( $t, @stage ) = @ARG;
    system( qw| git -C |, $t, qw| add -f -- |, @stage ) == 0 or die 'add';
    my $out
        = qx{cd '$t' && AMEND=1 $EXECUTABLE_NAME bin/dev/git-hooks/pre-commit 2>&1};
    return ( $CHILD_ERROR >> 8, $out );
}

my $d             = 'bin/dev/tests/data/rg';
my $fx            = "$d/fixture.log";
my $bmw           = 'bin/dev/tests/data/rg.bmw';
my $fixture_bytes = "AAAA 1001 0 . startup\n## not a signature\n";
my $listing       = sub {
    my $content = shift;
    return
          "## bmw384 manifest : rg\n## format "
        . "         : checksum size path\n##\n"
        . AMOS7::TestFixture::bmw384_bytes($content) . "  "
        . length($content)
        . "  rg/fixture.log\n";
};

{
    my $t = tree();
    write_file( "$t/$fx",  $fixture_bytes );
    write_file( "$t/$bmw", $listing->($fixture_bytes) . $footer );
    my ( $rc, $out ) = run_hook( $t, $fx, $bmw );
    is( $rc, 0, 'listed fixture with signed manifest : accepted' )
        or diag $out;
}
{
    my $t = tree();
    write_file( "$t/$fx",  "$fixture_bytes changed\n" );
    write_file( "$t/$bmw", $listing->($fixture_bytes) . $footer );
    my ( $rc, $out ) = run_hook( $t, $fx, $bmw );
    isnt( $rc, 0, 'changed fixture : refused' );
    like( $out, qr|checksum differs|, 'changed fixture : reason named' );
}
{
    my $t = tree();
    write_file( "$t/$fx", $fixture_bytes );
    my ( $rc, $out ) = run_hook( $t, $fx );
    isnt( $rc, 0, 'fixture without a manifest : refused' );
}
{
    my $t = tree();
    write_file( "$t/$fx",  $fixture_bytes );
    write_file( "$t/$bmw", $listing->($fixture_bytes) );
    my ( $rc, $out ) = run_hook( $t, $fx, $bmw );
    isnt( $rc, 0, 'unsigned manifest : refused' );
    like( $out, qr|unsigned|, 'unsigned manifest : reason named' );
}
{
    my $t = tree();
    write_file( "$t/$fx",  $fixture_bytes );
    write_file( "$t/$bmw", $listing->($fixture_bytes) . $footer );
    my ( $rc, $out ) = run_hook( $t, $fx );
    isnt( $rc, 0, 'manifest only in the work tree : refused' );
    like( $out, qr|not staged|, 'unstaged manifest : reason named' );
}
{
    my $t      = tree();
    my $out_fx = 'bin/dev/tests/rg/fixture.log';
    write_file( "$t/$out_fx", $fixture_bytes );
    write_file( "$t/bin/dev/tests/rg.bmw",
        $listing->($fixture_bytes) . $footer );
    my ( $rc, $out ) = run_hook( $t, $out_fx, 'bin/dev/tests/rg.bmw' );
    isnt( $rc, 0, 'fixture outside bin/dev/tests/data : refused' );
}
{
    my $t     = tree();
    my $loose = 'bin/dev/tests/data/loose.log';
    write_file( "$t/$loose", $fixture_bytes );
    write_file( "$t/bin/dev/tests/data.bmw",
        $listing->($fixture_bytes) . $footer );
    my ( $rc, $out ) = run_hook( $t, $loose );
    isnt( $rc, 0, 'file directly in bin/dev/tests/data : refused' );
}

##[ -dry-check : work tree files, nothing staged [ brief 119 ] ]##############

sub run_dry {
    my ( $t, @args ) = @ARG;
    my $quoted = join ' ', map {"'$ARG'"} @args;
    my $out
        = qx{cd '$t' && $EXECUTABLE_NAME bin/dev/git-hooks/pre-commit -dry-check $quoted 2>&1};
    my $rc     = $CHILD_ERROR >> 8;
    my $staged = qx{git -C '$t' diff --cached --name-only};
    return ( $rc, $out, $staged );
}
{
    my $t = tree();
    write_file( "$t/$fx",  $fixture_bytes );
    write_file( "$t/$bmw", $listing->($fixture_bytes) . $footer );
    my ( $rc, $out, $staged ) = run_dry( $t, $fx, $bmw );
    is( $rc, 0, 'dry : fixture + signed manifest passed : accepted' )
        or diag $out;
    is( $staged, '', 'dry : nothing staged' );
}
{
    my $t = tree();
    write_file( "$t/$fx",  $fixture_bytes );
    write_file( "$t/$bmw", $listing->($fixture_bytes) );
    my ( $rc, $out, $staged ) = run_dry( $t, '-signed', $bmw, $fx );
    is( $rc, 0, 'dry : manifest signed by the same run : accepted' )
        or diag $out;
}
{
    my $t = tree();
    write_file( "$t/$fx",  $fixture_bytes );
    write_file( "$t/$bmw", $listing->($fixture_bytes) . $footer );
    my ( $rc, $out, $staged ) = run_dry( $t, $fx );
    isnt( $rc, 0, 'dry : manifest changed and not passed : refused' );
    like( $out, qr|\Q$fx\E : .*not staged|, 'dry : the fixture is named' );
    is( $staged, '', 'dry : nothing staged on the refusal' );
}
{
    my $t = tree();
    write_file( "$t/src/plain.module", "my \$x = 1;\n" );
    my ( $rc, $out, $staged ) = run_dry( $t, 'src/plain.module' );
    isnt( $rc, 0, 'dry : unsigned source : refused' );
    like( $out, qr|-\s+\S*src/plain\.module|, 'dry : the file is named' );
    is( $staged, '', 'dry : nothing staged' );
}

done_testing();

#,,.,,,,.,,,,,,,,,.,.,,,.,,.,,..,,,,,,,.,,,..,..,,...,...,..,,..,,,..,,..,,,,,
#JSPXAVXQVV2WB4DHFTN6KZIV7PFI3OVELQSNYQQWJQ24SQYJGVHKAYA7FKDHXCOWXHE35SEKOD2UC
#\\\|DW7EVXL5V3PAKG7VNTIY25VJC33GOGFKKDGKJOKH2WLVWZPVE4F \ / AMOS7 \ YOURUM ::
#\[7]HVDIDBGOKK7HDIJ63RV4NWWHXR4FSK44XJ2EXDRYLQ5DS3UHMADQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
