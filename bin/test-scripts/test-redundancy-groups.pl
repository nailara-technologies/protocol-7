#!/usr/bin/perl
use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use constant TRUE  => 5;
use constant FALSE => 0;

## faked index groups, fixed squarified pictures, and drill paths.

use FindBin;
BEGIN { unshift @INC, "$FindBin::RealBin/../../data/lib-path/pm" }
use AMOS7::N7FS                  qw| make_dirs |;
use AMOS7::N7FS::Keys            qw| root_open |;
use AMOS7::N7FS::RedundancyView  qw| redundancy_view |;
use AMOS7::RedundancyMap::Groups qw| build_group_view group_rectangles
    render_treemap format_group_table format_group_overview
    overview_records GROUP_WIDTH GROUP_HEIGHT GROUP_LEGEND |;

require "$FindBin::RealBin/fixtures/n7fs/helpers.pl";

my @pieces = (
    {   qw| id |              => 'A' x 77,
        qw| name |            => qw| large.png |,
        qw| size |            => 10000,
        qw| wanted |          => 2,
        qw| present |         => 1,
        qw| type |            => qw| png |,
        qw| folder |          => qw| /alpha |,
        qw| categories |      => [qw| archive |],
        qw| category_wanted | => { qw| archive | => 2 },
        qw| places |          => [qw| one |],
    },
    {   qw| id |              => 'B' x 77,
        qw| name |            => qw| small.jpg |,
        qw| size |            => 100,
        qw| wanted |          => 1,
        qw| present |         => 2,
        qw| type |            => qw| jpg |,
        qw| folder |          => qw| /beta |,
        qw| categories |      => [qw| scratch |],
        qw| category_wanted | => { qw| scratch | => 1 },
        qw| places |          => [qw| one two |],
    },
    {   qw| id |              => 'C' x 77,
        qw| name |            => qw| balanced.png |,
        qw| size |            => 500,
        qw| wanted |          => 1,
        qw| present |         => 1,
        qw| type |            => qw| png |,
        qw| folder |          => qw| /alpha |,
        qw| categories |      => [qw| archive |],
        qw| category_wanted | => { qw| archive | => 1 },
        qw| places |          => [qw| two |],
    },
);

my $category = build_group_view( qw| pieces | => \@pieces );
ok( $category->{'kind'} eq qw| groups | && $category->{'records'}->@* == 2,
    'category view has the two faked index groups' );
my ($archive)
    = grep { $ARG->{'name'} eq qw| archive | } $category->{'records'}->@*;
my ($scratch)
    = grep { $ARG->{'name'} eq qw| scratch | } $category->{'records'}->@*;
ok( $archive->{'bytes'} == 10500
        && $archive->{'copies_wanted'} == 3
        && $archive->{'copies_present'} == 2
        && $archive->{'missing_bytes'} == 10000
        && $archive->{'surplus_bytes'} == 0
        && $archive->{'state'} eq qw| missing |,
    'large and balanced pieces add bytes, copy targets, and missing bytes'
);
ok( $scratch->{'bytes'} == 200
        && $scratch->{'copies_wanted'} == 1
        && $scratch->{'copies_present'} == 2
        && $scratch->{'surplus_bytes'} == 100
        && $scratch->{'missing_bytes'} == 0
        && $scratch->{'state'} eq qw| surplus |,
    'a small surplus group names the space its extra copy takes'
);
ok( $category->{'records'}[0]{'path'} eq qw| category/archive |,
    'the largest byte group comes first and has a drill path'
);

my $types
    = build_group_view( qw| pieces | => \@pieces, qw| by | => qw| type | );
my ($png) = grep { $ARG->{'name'} eq qw| png | } $types->{'records'}->@*;
my ($jpg) = grep { $ARG->{'name'} eq qw| jpg | } $types->{'records'}->@*;
ok( $png->{'bytes'} == 10500
        && $png->{'missing_bytes'} == 10000
        && $jpg->{'surplus_bytes'} == 100,
    'type groups use index format names without reading content'
);
my $folders
    = build_group_view( qw| pieces | => \@pieces, qw| by | => qw| folder | );
ok( join( ',', sort map { $ARG->{'path'} } $folders->{'records'}->@* ) eq
        'folder//alpha,folder//beta',
    'folder paths preserve the indexed folder names'
);

## a deduplicated node lists under every folder that references it
my $dedup      = { %{ $pieces[0] }, 'folders' => [qw| /alpha /beta |] };
my $dedup_view = build_group_view(
    qw| pieces | => [ $dedup, $pieces[1] ],
    qw| by |     => qw| folder |
);
my %dedup_paths = map { $ARG->{'path'} => $ARG } $dedup_view->{'records'}->@*;
ok( $dedup_paths{'folder//alpha'}{'pieces'} == 1
        && $dedup_paths{'folder//beta'}{'pieces'} >= 1
        && $dedup_paths{'folder//alpha'}{'copies_present'}
        == $pieces[0]{'present'},
    'a node in several folders shows under '
        . 'each, copies counted once per group'
);

my $mixed_pieces = [ @pieces[ 0, 1 ] ];
$_->{'folder'} = qw| /mixed | foreach @{$mixed_pieces};
my $mixed = build_group_view(
    qw| pieces | => $mixed_pieces,
    qw| by |     => qw| folder |
)->{'records'}[0];
ok( $mixed->{'state'} eq qw| mixed |
        && $mixed->{'missing_bytes'} == 10000
        && $mixed->{'surplus_bytes'} == 100
        && $mixed->{'count'} < 0,
    'mixed groups keep both byte alarms and use a marked alarm colour'
);

my $places = build_group_view(
    qw| pieces | => \@pieces,
    qw| by |     => qw| place |,
    qw| places | => [qw| empty one two |]
);
ok( $places->{'records'}->@* == 3,
    'place view includes a known empty place' );
my ($one)   = grep { $ARG->{'name'} eq qw| one | } $places->{'records'}->@*;
my ($two)   = grep { $ARG->{'name'} eq qw| two | } $places->{'records'}->@*;
my ($empty) = grep { $ARG->{'name'} eq qw| empty | } $places->{'records'}->@*;
ok( $one->{'bytes'} == 10100
        && $one->{'copies_wanted'} == 4
        && $one->{'copies_present'} == 2
        && $one->{'missing_bytes'} == 10500,
    'one place counts each locally present piece once'
);
ok( $two->{'bytes'} == 600
        && $two->{'copies_present'} == 2
        && $two->{'missing_bytes'} == 20000,
    'another place compares its pieces with the full wanted targets'
);
ok( $empty->{'bytes'} == 0
        && $empty->{'pieces'} == 3
        && $empty->{'copies_present'} == 0
        && $empty->{'missing_bytes'} == 20600
        && $empty->{'state'} eq qw| missing |,
    'an empty known place remains visible with all its copies missing'
);

my $opened = build_group_view(
    qw| pieces | => \@pieces,
    qw| open |   => qw| category/archive |
);
ok( $opened->{'kind'} eq qw| pieces |
        && $opened->{'records'}->@* == 2
        && $opened->{'records'}[0]{'path'} eq 'category/archive/piece/'
        . 'A' x 77,
    'opening a group lists its exact piece parts'
);
my $pure_piece_path = $opened->{'records'}[0]{'path'};
my $cells           = build_group_view(
    qw| pieces | => \@pieces,
    qw| open |   => $pure_piece_path
);
ok( $cells->{'kind'} eq qw| cells |
        && join( ',', map { $ARG->{'address'} } $cells->{'records'}->@* ) eq
        '-,A,AA,AAA',
    'opening a piece reaches the root and three map cell levels'
);
ok( $cells->{'records'}[3]{'missing_bytes'} == 10000
        && $cells->{'records'}[3]{'copies_wanted'} == 2
        && $cells->{'records'}[3]{'copies_present'} == 1,
    'the leaf cell keeps the piece byte and copy accounting'
);
my $leaf = build_group_view(
    qw| pieces | => \@pieces,
    qw| open |   => $cells->{'records'}[3]{'path'}
);
ok( $leaf->{'kind'} eq qw| cell| && $leaf->{'records'}->@* == 1,
    'a map cell is the last drill level' );
refused(
    sub {
        build_group_view( qw| pieces | => \@pieces, qw| by | => qw| bad | );
    },
    qr|group dimension|,
    'an unknown group dimension is refused'
);
refused(
    sub {
        build_group_view(
            qw| pieces | => \@pieces,
            qw| open |   => qw| category/absent |
        );
    },
    qr|unknown group path|,
    'an unknown drill path is refused'
);

my $empty_view = build_group_view();
ok( $empty_view->{'records'}->@* == 0
        && format_group_table( $empty_view->{'records'} )->[-1] eq
        'no groups',
    'empty index data yields an explicit empty table'
);
ok( group_rectangles( $empty_view->{'records'} )->@* == 0,
    'empty index data has no treemap rectangles'
);
my $zero = build_group_view(
    qw| pieces | => [
        {   qw| id |         => 'D' x 77,
            qw| size |       => 0,
            qw| wanted |     => 1,
            qw| present |    => 0,
            qw| categories | => [qw| empty-file |],
        }
    ]
)->{'records'}[0];
ok( $zero->{'state'} eq qw| missing |
        && $zero->{'missing_bytes'} == 0
        && $zero->{'missing_copies'} == 1
        && $zero->{'count'} < 0,
    'zero-byte pieces still show copy coverage alarms'
);

my $rectangles = group_rectangles( $category->{'records'} );
my $again      = group_rectangles( $category->{'records'} );
ok( join( ';',
        map { join ',', @{$ARG}{qw| x y width height |} } @{$rectangles} ) eq
        join( ';',
        map { join ',', @{$ARG}{qw| x y width height |} } @{$again} ),
    'squarified rectangles are deterministic'
);
my ($large_rect)
    = grep { $ARG->{'record'}{'name'} eq qw| archive | } @{$rectangles};
my ($small_rect)
    = grep { $ARG->{'record'}{'name'} eq qw| scratch | } @{$rectangles};
ok( $large_rect->{'width'} * $large_rect->{'height'}
        > $small_rect->{'width'} * $small_rect->{'height'},
    'treemap area follows bytes for large and small groups'
);

{
    local $ENV{'NO_COLOR'} = 1;
    my $picture = render_treemap( $category->{'records'} );
    ok( $picture->@* == GROUP_HEIGHT + 1
            && length( $picture->[0] ) == GROUP_WIDTH
            && $picture->[-1] eq GROUP_LEGEND,
        'plain treemap keeps the fixed scale and mixed-state legend'
    );
    ok( ( grep {m|\e|} @{$picture} ) == 0,
        'plain group pictures contain no colour escapes' );
}
{
    local $AMOS7::TERM::Frame::color_override = TRUE;
    my $picture = render_treemap( $category->{'records'} );
    ok( $picture->[0]        =~ m|\e\[38;2;|
            && $picture->[0] =~ m|\e\[48;2;|
            && $picture->[0] =~ m|\x{2580}|,
        'colour treemaps reuse half blocks and the fixed palette'
    );
}

## folders open level by level, a chain of single folders at once
my $number = 0;
my $file   = sub {
    my ( $folder, $size, %more ) = @ARG;
    return {
        qw| id |      => sprintf( '%s%s', 'E' x 74, 'AA' . chr 65 + $number ),
        qw| name |    => 'file-' . $number++,
        qw| size |    => $size,
        qw| folder |  => $folder,
        qw| wanted |  => 2,
        qw| present | => 2,
        %more,
    };
};
my @tree = (
    $file->( qw| /top/only/one |,      10 ),
    $file->( qw| /top/only/one/deep |, 20, qw| present 0 unchecked 2 | ),
    $file->( qw| /top/only/two |,      40, qw| present 0 unchecked 1 | ),
    $file->( qw| /top/only/onework |,  5 ),
);
my $level = build_group_view(
    qw| pieces | => \@tree,
    qw| by |     => qw| folder |
);
my %area = map { $ARG->{'name'} => $ARG } $level->{'records'}->@*;
ok( join( ' ', sort keys %area ) eq
        '/top/only/one/. /top/only/one/deep /top/only/onework /top/only/two',
    'folder areas split until they show, a folder keeps its own files apart'
) or say join ' ', sort keys %area;
ok( $area{'/top/only/one/deep'}{'state'} eq qw| unchecked |
        && $area{'/top/only/one/deep'}{'unchecked_bytes'} == 40
        && $area{'/top/only/one/deep'}{'missing_bytes'} == 0,
    'copies seen by an over-age check are unchecked, not missing'
);
ok( $area{'/top/only/two'}{'state'} eq qw| missing |
        && $area{'/top/only/two'}{'unchecked_bytes'} == 40
        && $area{'/top/only/two'}{'missing_bytes'} == 40,
    'a copy no check ever saw stays missing beside an unchecked one'
);
my $inside = build_group_view(
    qw| pieces | => \@tree,
    qw| by |     => qw| folder |,
    qw| open |   => qw| folder//top/only/one |
);
ok( $inside->{'kind'} eq qw| groups | && $inside->{'records'}->@* == 2,
    'an opened folder shows its own level, not its name neighbours'
);
my $files = build_group_view(
    qw| pieces | => \@tree,
    qw| by |     => qw| folder |,
    qw| open |   => qw| folder//top/only/one/. |
);
ok( $files->{'kind'} eq qw| pieces |
        && $files->{'records'}->@* == 1
        && build_group_view(
        qw| pieces | => \@tree,
        qw| by |     => qw| folder |,
        qw| open |   => $files->{'records'}[0]{'path'}
        )->{'kind'} eq qw| cells |,
    'the files of a folder open to pieces and their cells'
);
my $many = overview_records(
    [   map {
            {
                qw| name |       => "n$ARG",
                    qw| path |   => "p$ARG",
                    qw| extent | => $ARG,
                    qw| pieces | => 1
            }
        } 1 .. 40
    ]
);
ok( $many->@* == 25
        && $many->[0]{'key'} eq qw| a |
        && $many->[-1]{'name'} eq '16 more'
        && $many->[-1]{'extent'} == 136
        && format_group_overview($many)->@* == 26,
    'the overview keeps the largest records and sums up the others'
);
my $table = format_group_table( $category->{'records'} );
ok( $table->[0]        =~ m|copies wanted|
        && $table->[0] =~ m|copies present|
        && $table->[0] =~ m|surplus bytes|
        && $table->[0] =~ m|missing bytes|,
    'the plain table names every requested byte and copy figure'
);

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
my %fixture = (
    qw| missing |  => [ qw| large.png |,    'm' x 10000 ],
    qw| balanced | => [ qw| balanced.png |, 'b' x 500 ],
    qw| surplus |  => [ qw| small.jpg |,    's' x 100 ],
);
foreach my $tree ( sort keys %category ) {
    make_dirs("$src/$tree");
    my ( $name, $content ) = $fixture{$tree}->@*;
    write_file( "$src/$tree/$name", $content );
    ( $rc, $out ) = cli(
        [],               'assimilate', '-disk', $disk,
        '-keep',          '-tree',      $tree,   '-category',
        $category{$tree}, "$src/$tree"
    );
    ok( $rc == 0, "group fixture $tree imported" ) or say $out;
}
( $rc, $out ) = cli(
    [ 'vp', 'vp' ], 'root', 'init',     $root_file,
    '-argon-m',     1024,   '-argon-t', 1,
    '-argon-p',     1
);
ok( $rc == 0, 'group fixture sealing root initialized' ) or say $out;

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
ok( $rc == 0, 'group fixture has two independent places' ) or say $out;

foreach my $tree (qw| missing balanced surplus |) {
    ( $rc, $out ) = cli(
        ['vp'],     'seal', $disk,       '-root-key',
        $root_file, '-out', $holders[0], '-tree',
        $tree
    );
    ok( $rc == 0, "group fixture $tree sealed on the first place" )
        or say $out;
}
foreach my $tree (qw| balanced surplus |) {
    ( $rc, $out ) = cli(
        ['vp'],     'seal', $disk,       '-root-key',
        $root_file, '-out', $holders[1], '-tree',
        $tree
    );
    ok( $rc == 0, "group fixture $tree sealed on the second place" )
        or say $out;
}
foreach my $holder (@holders) {
    ( $rc, $out )
        = cli( ['vp'], 'holder-check', '-full', $holder, '-root-key',
        $root_file );
    ok( $rc == 0, 'group fixture holder receipt recorded' ) or say $out;
}

write_file( "$base/open-pass", "vp\n" );
open( my $pass, '<:raw', "$base/open-pass" ) or die $OS_ERROR;
my $root = root_open(
    qw| path |    => $root_file,
    qw| pass_fd | => fileno($pass)
);
close $pass;
## the checked index is a cache beside the placement state : made first ##
my @index = (
    qw| host_dir |     => $hdir,
    qw| root |         => $root_dir,
    qw| disk |         => $disk,
    qw| index_file |   => "$hdir/index/$disk.meta",
    qw| index_secret | => $root->{'keys'},
);
my $index = sub {
    my ( $entries, $checked )
        = AMOS7::N7FS::Store::meta_index( @index, @ARG );
    return (
        join(
            "\n",
            sort map {
                join ' ', map { $ARG // '' } @{$ARG}{ sort keys %{$ARG} }
            } @{$entries}
        ),
        $checked
    );
};
my $direct = join "\n", sort map {
    my $meta = $ARG;
    join ' ', map { $meta->{$ARG} // '' }
        sort qw| address name source format size import_ntime |
} AMOS7::N7FS::Store::meta_entries( @index[ 0 .. 5 ] );
my ( $text_1, $checked_1 ) = $index->();
my ( $text_2, $checked_2 ) = $index->();
ok( $checked_1 > 2  && $text_1 eq $direct, 'the first index is checked' );
ok( $checked_2 == 0 && $text_2 eq $direct,
    'the second one takes what was checked, with the same result' );
my ($meta_file) = glob "$root_dir/$disk/*/*/*/meta/*.meta";
utime 1, 1, $meta_file;
ok( ( $index->() )[1] == 1, 'a changed meta file is checked again' );
ok( ( $index->( qw| index_secret | => 'other' ) )[1] == $checked_1,
    'an index under another secret is not believed' );
$index->();
{
    open( my $fh, '+<:raw', "$hdir/index/$disk.meta" ) or die $OS_ERROR;
    seek $fh, -3, 2;
    print {$fh} 'x';
    close $fh;
    ok( ( $index->() )[1] == $checked_1, 'nor is an altered one' );
}

my $before = snapshot( $root_dir, $hdir, @holders, "$root_file.state" );
my $view   = redundancy_view(
    qw| host_dir |  => $hdir,
    qw| root |      => $root,
    qw| disk_root | => $root_dir,
    qw| index |     => TRUE,
);
ok( $view->{'pieces'}->@* == 3
        && join( ',', sort map { $ARG->{'name'} } $view->{'pieces'}->@* ) eq
        'balanced.png,large.png,small.jpg',
    'reader projects exact index names for all live pieces'
);
my ($large_piece)
    = grep { $ARG->{'name'} eq qw| large.png | } $view->{'pieces'}->@*;
ok( $large_piece->{'size'} == 10000
        && $large_piece->{'type'} eq qw| png |
        && $large_piece->{'folder'} eq "$src/missing"
        && $large_piece->{'wanted'} == 2
        && $large_piece->{'present'} == 1,
    'reader uses index size, format, folder, target, and covered places'
);

( $rc, my $text )
    = cli( ['vp'], 'redundancy', '-root-key', $root_file,
    '-groups', '-text', '-disk', $disk );
ok( $rc == 0
        && $text =~ m|^: groups by category : groups$|m
        && $text =~ m|^: path\s+name\s+present bytes\s+copies wanted|m
        && $text
        =~ m|^: category/double\s+double\s+11000\s+4\s+3\s+0\s+10000\s+missing$|m
        && $text
        =~ m|^: category/single\s+single\s+200\s+1\s+2\s+100\s+0\s+surplus$|m
        && $text =~ m|n7fs reclaim \Q$disk\E -dry-run|
        && $text =~ m|n7fs holder-prune HOLDER -root-key ROOT_KEY -dry-run|,
    'group text command reports exact figures and owner dry-run commands'
) or say $text;
ok( $text !~ m|\e| && $text !~ m|\Q@{[GROUP_LEGEND]}\E|,
    'text mode omits picture colours and its legend'
);

( $rc, my $picture )
    = cli( ['vp'], 'redundancy', '-root-key', $root_file, '-groups' );
ok( $rc == 0
        && $picture =~ m|^: \Q@{[GROUP_LEGEND]}\E$|m
        && $picture =~ m|^:\s+space\s+files\s+missing\s+unchecked|m
        && $picture =~ m|^: a\s+21\.0 KB\s+2\s+10\.0 KB\s+-\s+-\s+double$|m
        && $picture =~ m|^: holder one : checked \d{4}-\d\d-\d\d : 0 days|m
        && $picture =~ m|^: [-+.*?ab ]{60}$|m,
    'default group command prints checks, picture and largest areas'
) or say $picture;

( $rc, my $type_out )
    = cli( ['vp'], 'redundancy', '-root-key', $root_file,
    '-groups', '-by', 'type', '-text' );
ok( $rc == 0
        && $type_out
        =~ m|^: type/png\s+png\s+11000\s+4\s+3\s+0\s+10000\s+missing$|m
        && $type_out
        =~ m|^: type/jpg\s+jpg\s+200\s+1\s+2\s+100\s+0\s+surplus$|m,
    'type groups come from recorded formats'
) or say $type_out;

( $rc, my $folder_out )
    = cli( ['vp'], 'redundancy', '-root-key', $root_file,
    '-groups', '-by', 'folder', '-text' );
ok( $rc == 0
        && $folder_out
        =~ m|^: folder/\Q$src/missing\E\s+\Q$src/missing\E\s+10000\s+2\s+1\s+0\s+10000\s+missing$|m
        && $folder_out
        =~ m|^: folder/\Q$src/surplus\E\s+\Q$src/surplus\E\s+200\s+1\s+2\s+100\s+0\s+surplus$|m,
    'folder groups preserve source folder names and byte states'
) or say $folder_out;

( $rc, my $place_out )
    = cli( ['vp'], 'redundancy', '-root-key', $root_file,
    '-groups', '-by', 'place', '-text' );
ok( $rc == 0
        && $place_out
        =~ m|^: place/place-a\s+place-a\s+10600\s+5\s+3\s+0\s+10500\s+missing$|m
        && $place_out
        =~ m|^: place/place-b\s+place-b\s+600\s+5\s+2\s+0\s+20500\s+missing$|m,
    'place groups compare local bytes with full category targets'
) or say $place_out;

my $fixture_piece_path = 'category/double/piece/' . $large_piece->{'id'};
( $rc, my $open_group )
    = cli( ['vp'], 'redundancy', '-root-key', $root_file,
    '-groups', '-text', '-open', 'category/double' );
ok( $rc == 0
        && $open_group =~ m|^: category/double : pieces$|m
        && $open_group =~ m|large\.png|
        && $open_group
        =~ m|\Q$fixture_piece_path\E\s+large\.png\s+10000\s+2\s+1\s+0\s+10000\s+missing|,
    'command opens a category into exact piece paths'
) or say $open_group;
( $rc, my $open_piece )
    = cli( ['vp'], 'redundancy', '-root-key', $root_file,
    '-groups', '-text', '-open', $fixture_piece_path );
my $leaf_path
    = $fixture_piece_path . '/cell/' . substr( $large_piece->{'id'}, 0, 3 );
ok( $rc == 0
        && $open_piece =~ m|^: \Q$fixture_piece_path\E : cells$|m
        && $open_piece =~ m|\Q$fixture_piece_path/cell/-\E|
        && $open_piece
        =~ m|\Q$leaf_path\E\s+\w+\s+10000\s+2\s+1\s+0\s+10000\s+missing|,
    'command opens a piece into root, prefix, and leaf map cells'
) or say $open_piece;
( $rc, my $open_leaf )
    = cli( ['vp'], 'redundancy', '-root-key', $root_file,
    '-groups', '-text', '-open', $leaf_path );
ok( $rc == 0 && $open_leaf =~ m|^: \Q$leaf_path\E : cell$|m,
    'command recognizes a leaf cell as the last path level'
) or say $open_leaf;

( $rc, my $selected )
    = cli( ['vp'], 'redundancy', '-root-key', $root_file,
    '-groups', '-text', '-category', 'single' );
ok( $rc == 0
        && $selected =~ m|category/single|
        && $selected !~ m|category/double|,
    'category selection also narrows the group index'
) or say $selected;
( $rc, my $bad_open )
    = cli( ['vp'], 'redundancy', '-root-key', $root_file,
    '-groups', '-text', '-open', 'category/absent' );
ok( $rc != 0 && $bad_open =~ m|unknown group path|,
    'command refuses an unknown group path'
) or say $bad_open;
( $rc, my $browsed ) = cli( [ 'vp', 'a', 'zz', '..', '..', '' ],
    'redundancy', '-root-key', $root_file, '-groups', '-browse' );
ok( $rc == 0
        && $browsed =~ m|category/double : pieces|
        && $browsed =~ m|no area 'zz'|
        && ( () = $browsed =~ m|groups by category : groups|g ) == 2,
    'browsing opens an area by its letter and goes back'
) or say $browsed;

( $rc, my $bad_mix )
    = cli( ['vp'], 'redundancy', '-root-key', $root_file, '-groups', '-map' );
ok( $rc != 0 && $bad_mix =~ m|cannot combine|,
    'group view refuses incompatible map output options'
) or say $bad_mix;
ok( snap_equal(
        $before, snapshot( $root_dir, $hdir, @holders, "$root_file.state" )
    ),
    'index groups and all drill commands leave placement state unchanged'
);

done();

#,,.,,...,...,.,.,...,,,,,...,...,..,,,.,,.,.,..,,...,...,...,,.,,...,,.,,.,,,
#YKN3JIKZIQQLZ3M6STNEI6WBGAPFPKCQGCGJE73RZOJNBQGGC5ZU7QH6RB2UE6YXAD7WYOTEZSLVM
#\\\|UOE4IWFKATIRHCWC4IQ6FRK43GKFJ5FKL73RZPS4AYHJK7TNS5E \ / AMOS7 \ YOURUM ::
#\[7]ZPGVN2ZFZ5ORMRYSOHJJXSKVNBCARQVF5Z2E2O2EIU3CFTAGV6AY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
