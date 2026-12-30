#!/usr/bin/perl
use v5.32.0;
use strict;
use English;
use warnings;

## directories a tool makes again : left out of an import, named in the ##
## report and the manifest, no error, everything else restored          ##

use FindBin;
BEGIN { unshift @INC, "$FindBin::RealBin/../../data/lib-path/pm" }
use AMOS7::N7FS qw| make_dirs |;

require "$FindBin::RealBin/fixtures/n7fs/helpers.pl";

my $box = sandbox();
my ( $base, $root, $hdir, $src ) = @{$box}{qw| base root host src |};

sub cli {
    my @args = @ARG;
    my $out  = "$base/out";
    my $pid  = fork // die "fork : $OS_ERROR";
    if ( $pid == 0 ) {
        open( STDOUT, '>:raw', $out )     or exit 98;
        open( STDERR, '>&',    \*STDOUT ) or exit 98;
        exec( $EXECUTABLE_NAME, "$FindBin::RealBin/../n7fs",
            '-root', $root, '-host-dir', $hdir, @args )
            or exit 99;
    }
    waitpid $pid, 0;
    my $rc = $CHILD_ERROR >> 8;
    open( my $fh, '<:raw', $out ) or die $OS_ERROR;
    local $INPUT_RECORD_SEPARATOR;
    return ( $rc, scalar <$fh> );
}

my ( $rc, $out ) = cli( 'keygen', "$hdir/host.key" );
( $rc, $out ) = cli( 'keygen', "$hdir/parent.key" );
( $rc, $out ) = cli( 'pubkey', "$hdir/parent.key" );
write_file( "$hdir/trusted-parents", $out );
( $rc, $out ) = cli( 'init', '-name', 't', '-intent', 'fixture' );
my ($disk) = grep { !m|^\.| } do {
    opendir( my $dh, $root ) or die $OS_ERROR;
    readdir $dh;
};
( $rc, $out ) = cli( 'attach', $disk );

my $tag = "Signature: 8a477f597d28d172789f06886806bc55\n";
my $top = "$src/work";
make_dirs("$top/$ARG")
    foreach qw| code env/lib cache tagless node_modules/a own/big |;
write_file( "$top/code/main",            "main\n" );
write_file( "$top/env/pyvenv.cfg",       "home = /usr/bin\n" );
write_file( "$top/env/lib/module",       "module\n" );
write_file( "$top/cache/CACHEDIR.TAG",   $tag );
write_file( "$top/cache/blob",           "blob\n" );
write_file( "$top/tagless/CACHEDIR.TAG", "not the signature\n" );
write_file( "$top/tagless/kept",         "kept\n" );
write_file( "$top/node_modules/a/index", "index\n" );
write_file( "$top/own/big/data",         "data\n" );
write_file( "$top/node_modules-notes",   "a file\n" );

( $rc, $out ) = cli(
    'assimilate', '-disk', $disk, '-keep', '-tree', 'one',
    '-skip',      '*/big', $top
);
ok( $rc == 0, 'an import with left out directories is no failure' )
    or say $out;
ok( $out        =~ m|skipped \Q$top\E/env \[ left out : python environment \]|
        && $out =~ m|/cache \[ left out : cache directory tag \]|
        && $out =~ m|/node_modules \[ left out : made again by its tool \]|
        && $out =~ m|/own/big \[ left out : -skip \*/big \]|,
    'the report names each directory and why'
) or say $out;
ok( $out !~ m{module\b|/blob|index} && $out !~ m|source errors|,
    'nothing below them is read and it counts as no error'
) or say $out;

( $rc, $out ) = cli( 'restore', $disk, 'one', "$base/back" );
ok( $rc == 0, 'the tree restores' ) or say $out;
ok( -e "$base/back/code/main"
        && -e "$base/back/tagless/kept"
        && -e "$base/back/node_modules-notes"
        && !-e "$base/back/env"
        && !-e "$base/back/cache"
        && !-e "$base/back/own/big",
    'with all but the left out directories'
);

( $rc, $out )
    = cli( 'assimilate', '-disk', $disk, '-keep', '-tree', 'whole',
    '-whole', $top );
( $rc, my $restored ) = cli( 'restore', $disk, 'whole', "$base/all" );
ok( $rc == 0
        && -e "$base/all/env/lib/module"
        && -e "$base/all/cache/blob"
        && -e "$base/all/node_modules/a/index",
    '-whole takes everything'
) or say $out, $restored;

( $rc, $out )
    = cli( 'assimilate', '-disk', $disk, '-keep', '-tree', 'env',
    "$top/env" );
ok( $rc == 0 && $out =~ m|/env/lib/module|,
    'a directory named itself is imported'
) or say $out;
( $rc, $out )
    = cli( 'assimilate', '-disk', $disk, '-whole', '-skip', 'x', $top );
ok( $rc != 0 && $out =~ m|exclude each other|, '-whole refuses -skip' );

done();

#,,,.,,.,,,.,,.,,,.,,,,..,,,.,,,,,..,,.,.,,,.,..,,...,...,,.,,.,,,.,.,,,.,.,.,
#AT5R57R7JH57M35XI5YRYEAEQUAW3OZL57P53YKEGHATONQEFQPT2X6WT5SSHLV3VJINEKMICTGKK
#\\\|ON7N5C54G5YL7AUKZUHPYANCALDF4W6DJSR6RIBS7424II7KV32 \ / AMOS7 \ YOURUM ::
#\[7]D2XRQBCYR7QSLKR54QPBFGZVTGKVYHVVFDGAENDPGMKNOWBBS6AY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
