#!/usr/bin/perl
use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use constant TRUE  => 5;
use constant FALSE => 0;

## fixed redundancy colours, terminal marks, and the two-place n7fs fixture.

use FindBin;
BEGIN { unshift @INC, "$FindBin::RealBin/../../data/lib-path/pm" }
use AMOS7::N7FS                 qw| make_dirs |;
use AMOS7::N7FS::Keys           qw| root_open |;
use AMOS7::N7FS::RedundancyView qw| redundancy_view |;
use AMOS7::RedundancyMap::Picture
    qw| render_picture colour_table cell_colour grid_size LEGEND |;

require "$FindBin::RealBin/fixtures/n7fs/helpers.pl";

sub rgb {
    return join ',', @{ shift() };
}

my $table = colour_table();
my %rgb   = map { $ARG->{'value'} => $ARG->{'rgb'} } @{$table};
ok( $rgb{0}[2] > $rgb{0}[0] && $rgb{0}[2] > $rgb{0}[1],
    'zero is a quiet blue' );
ok( $rgb{-1}[2] > $rgb{-1}[0]
        && $rgb{-2}[2] >= $rgb{-2}[1]
        && $rgb{-3}[0] > $rgb{-3}[2]
        && $rgb{-4}[0] > $rgb{-4}[2],
    'negative steps move over violet and magenta to red'
);
ok( $rgb{1}[2] > $rgb{1}[0]
        && $rgb{2}[1] > $rgb{2}[0]
        && $rgb{3}[1] > $rgb{3}[2]
        && $rgb{4}[0] > $rgb{4}[2]
        && $rgb{4}[1] > $rgb{4}[2],
    'positive steps move over cyan and green to yellow'
);
ok( ( grep { $ARG->[0] == $ARG->[1] && $ARG->[1] == $ARG->[2] } values %rgb )
        == 0,
    'no table cell is grey'
);
ok(
    (   grep { $ARG->[0] + $ARG->[1] + $ARG->[2] <= 176 }
            @rgb{ -4 .. -1, 1 .. 4 }
    ) == 0,
    'every alarm is brighter than the blue field'
);
ok( rgb( cell_colour(-99) ) eq rgb( $rgb{-4} )
        && rgb( cell_colour(99) ) eq rgb( $rgb{4} ),
    'the fixed table clamps large values without stretching'
);
ok( rgb( cell_colour( 0, 1 ) ) eq '7,12,33'
        && rgb( cell_colour( 0, 0.5 ) ) eq '15,26,72',
    'age dims blue by the fixed age curve'
);
ok( rgb( cell_colour( -4, 1 ) ) eq rgb( $rgb{-4} )
        && rgb( cell_colour( 4, 1 ) ) eq rgb( $rgb{4} ),
    'age never dims an alarm'
);
ok( rgb( cell_colour( { 'empty' => 1 } ) ) eq '4,8,32'
        && rgb( cell_colour( { 'empty' => 1 } ) ) ne rgb( $rgb{0} ),
    'empty is very dark blue and distinct from balanced'
);
my @cells = map { { 'address' => "cell-$ARG", 'count' => 0 } } 0 .. 3;
my $first = render_picture( \@cells, 'legend' => FALSE );
my $again = render_picture( \@cells, 'legend' => FALSE );
ok( join( "\n", @{$first} ) eq join( "\n", @{$again} ),
    'the same map gives identical fixed-grid lines'
);
$cells[2]{'count'} = -1;
my $changed     = render_picture( \@cells, 'legend' => FALSE );
my @before      = split //, join '', @{$first};
my @after       = split //, join '', @{$changed};
my $differences = grep { $before[$ARG] ne $after[$ARG] } 0 .. $#before;
ok( $differences == 1 && $changed->[1] eq '-.',
    'changing one cell changes only that cell character'
);
my ( $columns, $rows ) = grid_size( scalar @cells );
ok( $columns == 2 && $rows == 2, 'four cells use a two by two grid' );
( $columns, $rows ) = grid_size(5);
ok( $columns == 3 && $rows == 2, 'five cells use a near-square grid' );
ok( $first->[0] eq '..' && $first->[1] eq '..',
    'plain marks use dots for balanced cells'
);
ok( LEGEND =~ m|- too few| && LEGEND =~ m|\+ too many|,
    'the legend names both alarm shapes' );

{
    local $AMOS7::TERM::Frame::color_override = TRUE;
    my $coloured = render_picture( [ { 'count' => -1 }, { 'count' => 1 } ],
        'legend' => FALSE );
    ok( $coloured->[0]        =~ m|\e\[38;2;145;64;235m|
            && $coloured->[0] =~ m|\e\[48;2;4;8;32m|
            && $coloured->[0] =~ m|\x{2580}|,
        'half blocks use upper foreground and lower background truecolour'
    );
    my $marks = render_picture(
        [ { 'count' => -1 }, { 'count' => 1 } ],
        'marks'  => TRUE,
        'legend' => FALSE
    );
    my $plain_marks = $marks->[0];
    $plain_marks =~ s|\e\[[0-9;]*m||g;
    ok( $marks->[0] =~ m|\e\[38;2;| && $plain_marks eq '-+',
        'marks mode keeps the same colours on a terminal'
    );
}

{
    local $ENV{'NO_COLOR'} = 1;
    my $plain = render_picture( [ { 'count' => -1 }, { 'count' => 1 } ],
        'legend' => TRUE );
    ok( ( grep {m|\e|} @{$plain} ) == 0,
        'NO_COLOR forces marks without escape sequences' );
    ok( $plain->[0] eq '-+' && $plain->[-1] eq LEGEND,
        'NO_COLOR output includes the plain legend'
    );
}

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
my $before = snapshot( $root_dir, $hdir, @holders, "$root_file.state" );
my $view   = redundancy_view(
    qw| host_dir |  => $hdir,
    qw| root |      => $root,
    qw| disk_root | => $root_dir,
);
my $double = $view->{'categories'}{'double'};
ok( join( ',', sort keys %{ $double->{'place_maps'} } ) eq 'place-a,place-b',
    'the view names per-place maps by their domain labels'
);
ok( join( ',', sort keys %{ $double->{'place_balance'} } ) eq 'place-a,'
        . 'place-b',
    'the view hands out matching per-place balance records'
);

( $rc, my $map_out )
    = cli( ['vp'], 'redundancy', '-root-key', $root_file, '-map' );
ok( $rc == 0
        && $map_out =~ m|^: category double$|m
        && $map_out =~ m|^: category single$|m
        && $map_out =~ m|^: [-+. ]+$|m
        && $map_out =~ m|^: \Q@{[LEGEND]}\E$|m,
    'the command draws category pictures and legends as plain marks'
) or say $map_out;
ok( $map_out !~ m|\e|,
    'captured command output contains no terminal escapes' );

( $rc, my $places_out )
    = cli( ['vp'], 'redundancy', '-root-key', $root_file,
    '-map', '-places', '-category', 'double' );
ok( $rc == 0
        && $places_out =~ m|^: category double : places$|m
        && $places_out =~ m|place-a\s+place-b|
        && $places_out =~ m|^: category double : combined$|m,
    'the places option prints both place titles before the combined picture'
) or say $places_out;
ok( snap_equal(
        $before, snapshot( $root_dir, $hdir, @holders, "$root_file.state" )
    ),
    'pictures leave all fixture placement state unchanged'
);

if ( $ENV{'P7_REDUNDANCY_PICTURE_SAMPLE'} ) {
    say "sample picture from the fixture :";
    say $places_out;
}

done();

#,,,,,,.,,,..,,,.,,,.,,.,,..,,.,,,..,,,.,,,..,..,,...,..,,...,..,,.,.,,..,..,,
#SIH24MB5HT3R34GUUTROOCWKJBNQ7TXKEMWJ4PMXX32O3HXPSTZGRJVPHF3JNNZHPOOL4XHTG3UIO
#\\\|T5NVTG762FQRJGFBL5LUXRNF57IPZKN4OSW6CNQPCQERTBM2U3J \ / AMOS7 \ YOURUM ::
#\[7]UTAXYS45HFHZPWLY6W7HOT22GXHXQ7HFMFQB52EV6EZJIG65VWDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
