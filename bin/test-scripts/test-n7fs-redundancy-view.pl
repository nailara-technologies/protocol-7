#!/usr/bin/perl
use v5.32.0;
use strict;
use English;
use warnings;

## n7fs placement records as redundancy maps, command lines and native output.

use FindBin;
BEGIN { unshift @INC, "$FindBin::RealBin/../../data/lib-path/pm" }
use AMOS7::N7FS                 qw| make_dirs read_file |;
use AMOS7::N7FS::Keys           qw| root_open |;
use AMOS7::N7FS::RedundancyView qw| redundancy_view |;
use AMOS7::RedundancyMap        qw| map_from_bytes map_to_bytes cell |;

require "$FindBin::RealBin/fixtures/n7fs/helpers.pl";

my $box  = sandbox();
my $base = $box->{'base'};
my ( $root_dir, $hdir, $src ) = @{$box}{qw| root host src |};
my $root_file = "$base/root.key";

sub cli {
    my ( $lines, @args ) = @ARG;
    my $pf = "$base/pass";
    write_file( $pf, join '', map {"$ARG\n"} @{$lines} );
    my $out = "$base/out";
    my $pid = fork // die "fork : $OS_ERROR";
    if ( $pid == 0 ) {
        open( STDIN,  '<',     $pf )      or exit 98;
        open( STDOUT, '>:raw', $out )     or exit 98;
        open( STDERR, '>&',    \*STDOUT ) or exit 98;
        exec( $EXECUTABLE_NAME, "$FindBin::RealBin/../n7fs",
            '-root', $root_dir, '-host-dir', $hdir, @args, '-pass-fd', 0 )
            or exit 99;
    }
    waitpid $pid, 0;
    my $rc = $CHILD_ERROR >> 8;
    open( my $fh, '<:raw', $out ) or die $OS_ERROR;
    local $INPUT_RECORD_SEPARATOR;
    return ( $rc, scalar <$fh> );
}

my ( $rc, $out ) = cli( [], 'keygen', "$hdir/host.key" );
( $rc, $out ) = cli( [], 'keygen', "$hdir/parent.key" );
( $rc, $out ) = cli( [], 'pubkey', "$hdir/parent.key" );
write_file( "$hdir/trusted-parents", $out );
( $rc, $out ) = cli( [], 'init', '-name', 't', '-intent', 'fixture' );
my ($disk) = grep { !m|^\.| } do {
    opendir( my $dh, $root_dir ) or die $OS_ERROR;
    readdir $dh;
};
( $rc, $out ) = cli( [], 'attach', $disk );
( $rc, $out ) = cli( [], 'category', $disk, 'set', 'double', '-copies', 2 );
( $rc, $out ) = cli( [], 'category', $disk, 'set', 'single', '-copies', 1 );

my %category = (
    qw| missing |  => qw| double |,
    qw| balanced | => qw| double |,
    qw| surplus |  => qw| single |,
);
foreach my $tree ( sort keys %category ) {
    make_dirs("$src/$tree");
    write_file( "$src/$tree/file", "$tree fixture\n" );
    ( $rc, $out ) = cli(
        [],               'assimilate', '-disk', $disk,
        '-keep',          '-tree',      $tree,   '-category',
        $category{$tree}, "$src/$tree"
    );
    ok( $rc == 0, "fixture $tree imported" ) or say $out;
}
( $rc, $out ) = cli(
    [ 'vp', 'vp' ], 'root', 'init',     $root_file,
    '-argon-m',     1024,   '-argon-t', 1,
    '-argon-p',     1
);
ok( $rc == 0, 'fixture sealing root initialized' ) or say $out;

my @holders = map {"$base/holder-$ARG"} qw| a b |;
make_dirs($ARG) foreach @holders;
( $rc, $out ) = cli(
    ['vp'],      'holder',  'add',     'one',
    $holders[0], '-domain', 'place-a', '-root-key',
    $root_file
);
( $rc, $out ) = cli(
    ['vp'],      'holder',  'add',     'two',
    $holders[1], '-domain', 'place-b', '-root-key',
    $root_file
);
ok( $rc == 0, 'two holders registered in two domains' ) or say $out;

foreach my $tree (qw| missing balanced surplus |) {
    ( $rc, $out ) = cli(
        ['vp'],     'seal', $disk,       '-root-key',
        $root_file, '-out', $holders[0], '-tree',
        $tree
    );
    ok( $rc == 0, "$tree sealed on the first holder" ) or say $out;
}
foreach my $tree (qw| balanced surplus |) {
    ( $rc, $out ) = cli(
        ['vp'],     'seal', $disk,       '-root-key',
        $root_file, '-out', $holders[1], '-tree',
        $tree
    );
    ok( $rc == 0, "$tree sealed on the second holder" ) or say $out;
}
foreach my $holder (@holders) {
    ( $rc, $out )
        = cli( ['vp'], 'holder-check', '-full', $holder, '-root-key',
        $root_file );
    ok( $rc == 0, 'holder receipt recorded in the fixture host dir' )
        or say $out;
}

write_file( "$base/open-pass", "vp\n" );
open( my $pass, '<:raw', "$base/open-pass" ) or die $OS_ERROR;
my $root = root_open(
    qw| path |    => $root_file,
    qw| pass_fd | => fileno($pass)
);
close $pass;
## the checked index is a cache of its own : there before the comparison ##
redundancy_view(
    qw| host_dir |  => $hdir,
    qw| root |      => $root,
    qw| disk_root | => $root_dir,
    qw| index |     => 5,
);
my $before = snapshot( $root_dir, $hdir, @holders, "$root_file.state" );
my $view   = redundancy_view(
    qw| host_dir |  => $hdir,
    qw| root |      => $root,
    qw| disk_root | => $root_dir,
);
my $double = $view->{'categories'}{'double'};
my $single = $view->{'categories'}{'single'};
ok( $double->{'nodes'} == 2
        && $double->{'missing'} == 1
        && $double->{'surplus'} == 0
        && $double->{'balanced'} == 1,
    'two-copy category reports one missing and one balanced node'
);
ok( $single->{'nodes'} == 1
        && $single->{'missing'} == 0
        && $single->{'surplus'} == 1
        && $single->{'balanced'} == 0,
    'one-copy category reports one surplus node'
);
ok( cell( $view->{'map'}, '' )->{'count'} == 5
        && cell( $double->{'map'}, '' )->{'count'} == 3
        && cell( $single->{'map'}, '' )->{'count'} == 2,
    'merged maps count independent holder domains once per copy'
);
ok( scalar(
        grep { $ARG->{'state'} eq qw| missing | } @{ $double->{'balance'} }
        )
        && scalar(
        grep { $ARG->{'state'} eq qw| surplus | } @{ $single->{'balance'} }
        ),
    'balance records contain the missing and surplus regions'
);

{
    ## every receipt is over age : what it lists is unchecked, not missing
    local $AMOS7::N7FS::Placement::RECEIPT_AGE = -1;
    my $old = redundancy_view(
        qw| host_dir |  => $hdir,
        qw| root |      => $root,
        qw| disk_root | => $root_dir,
        qw| index |     => 5,
        qw| maps |      => 0,
    );
    my %count = map {
        my $key = $ARG;
        $key => $old->{'categories'}{'double'}{$key}
            + $old->{'categories'}{'single'}{$key}
    } qw| nodes missing unchecked balanced surplus |;
    ok( $count{'nodes'} == 3
            && $count{'missing'} == 1
            && $count{'unchecked'} == 2
            && $count{'balanced'} == 0,
        'over-age checks report unchecked '
            . 'nodes, the missing one stays missing'
    );
    ok( $old->{'checks'}{'one'}{'state'} eq 'lapsed'
            && $old->{'checks'}{'one'}{'time'} > 0
            && $view->{'checks'}{'one'}{'state'} eq 'fresh',
        'the view names the state and time of each holder check'
    );
    my ($piece)
        = grep { $ARG->{'folder'} =~ m|/surplus\z| } $old->{'pieces'}->@*;
    ok( $piece->{'present'} == 0 && $piece->{'unchecked'} == 2,
        'index pieces count unchecked places apart from present ones'
    );
    ok( !exists $old->{'map'}
            && !exists $old->{'categories'}{'single'}{'map'},
        'a view without maps leaves them out'
    );
}

( $rc, $out ) = cli( ['vp'], 'redundancy', '-root-key', $root_file );
ok( $rc == 0
        && $out
        =~ m|^: double : nodes 2 : missing 1 : surplus 0 : balanced 1$|m
        && $out
        =~ m|^: single : nodes 1 : missing 0 : surplus 1 : balanced 0$|m
        && $out
        =~ m|^: total : nodes 3 : missing 1 : surplus 1 : balanced 1$|m,
    'command prints one line per category and a total'
) or say $out;

my $map_file = "$base/redundancy.map";
( $rc, $out ) = cli(
    ['vp'],      'redundancy', '-root-key', $root_file,
    '-category', 'single',     '-write',    $map_file
);
ok( $rc == 0
        && $out =~ m|^: single :|m
        && $out !~ m|^: double :|m
        && $out
        =~ m|^: total : nodes 1 : missing 0 : surplus 1 : balanced 0$|m,
    'category selection narrows the command and write output'
) or say $out;
my $bytes = read_file($map_file);
my ( $read, $error ) = map_from_bytes( $bytes, qw| key | => $root->{'keys'} );
ok( defined $read && !defined $error,
    'written native lines parse through map_from_bytes' );
ok( cell( $read, '' )->{'count'} == 2,
    'the selected category map keeps both actual places' );
my $roundtrip = map_to_bytes($read);
ok( $roundtrip eq $bytes, 'written native lines round trip byte for byte' );
ok( snap_equal(
        $before, snapshot( $root_dir, $hdir, @holders, "$root_file.state" )
    ),
    'reader and command leave placement state unchanged'
);

done();

#,,.,,,,.,.,.,..,,..,,.,.,...,.,.,.,,,.,.,.,.,..,,...,...,...,..,,.,,,,,,,...,
#DQRSPSAIIR3YGE3JRSWBW2N3322XHNKY4VNFVIV2RO53C4AK6KEH2UKK6TNLXQVP34XR2BESEMWNK
#\\\|CBFDS62G4LYERMFMUSJRS7ROFMJ6KIUBKG6AWIMJKLK2ATKBJNN \ / AMOS7 \ YOURUM ::
#\[7]AOLQXIQJ5N4XUJDIGWTSJZNYFAMTXWSVDN2WBHDW7RSJS5HO6KCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
