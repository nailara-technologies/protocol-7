#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use FindBin qw| $RealBin |;

use constant TRUE  => 5;
use constant FALSE => 0;
use constant τ     => 8 * atan2( 1, 1 );

my $root = abs_path(
    File::Spec->catdir(
        $RealBin, File::Spec->updir, File::Spec->updir, File::Spec->updir
    )
);
our %code;
our %data;
our $call;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub translate_code {
    my $source = shift;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>(?=\s*->)|"\$code{$1}"|eg;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>|"\$code{$1}->()"|eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $source =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $source;
}

my $load_count = 0;

sub load_module {
    my $name = shift;
    $load_count++;
    say "# module $load_count $name" if $ENV{'DEBUG_MPV_GRAB_SELECT'};
    my $path = File::Spec->catfile( $root, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $source = <$fh>;
    close $fh;
    $source =~ s{\n#[^\n]*\z}{\n} while $source =~ m{\n#[,\[\\|:][^\n]*\z};
    my @segments = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $source, -1;

    for ( my $index = 0; $index < @segments; $index += 2 ) {
        $segments[$index] = translate_code( $segments[$index] );
    }
    my $sub = eval "use utf8; use open qw| :encoding(UTF-8) "
        . "|; sub { ${\(join '', @segments)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

## brief 79b2 : the computed rank of kept frames. 1. stub cases per term  ##
## and the contradictions of the live findings, 2. a pass over oldsample2 ##
## [ MPV_GRAB_RANK_SAMPLE=<dir> ] copied to a temp dir, skipped when      ##
## missing. with python3 cv2 + yolox the cat rects are detected again     ##
## [ old lines carry none ], else the union crop gives an upper bound     ##

use File::Temp qw| tempdir |;
use File::Copy qw| copy |;

$code{'base.cnt_s'} = sub { return $ARG[0] == 1 ? '' : 's' };
$code{'base.logs'}  = sub { return 1 };
load_module($ARG)
    for qw| mpv.grab.select.read_index mpv.grab.select.session_dir
    mpv.grab.rank.image_size mpv.grab.rank.area mpv.grab.rank.frame
    mpv.grab.rank.session mpv.cmd.grab-best mpv.cmd.grab-rank
    mpv.grab.select.parse_reply |;

my $tmp  = tempdir( CLEANUP => 1 );
my $rank = sub {
    my ( $vision, $share, $sharp, $median ) = @ARG;
    return $code{'mpv.grab.rank.frame'}->(
        { 'sharp' => $sharp // 50, 'vision' => $vision },
        { 'share' => $share // 0.3, 'median' => $median // 50 }
    );
};
my $v = sub {
    my %a = (
        'visible' => 'yes',
        'faces'   => 2,
        'eyes'    => 'open',
        'blur'    => 'none',
        'pose'    => 'sit',
        @ARG
    );
    return join ',', 13,
        map {"$ARG:$a{$ARG}"} qw| visible faces eyes blur pose |;
};

## terms ##
my $best = $rank->( $v->( 'faces' => 3 ), 0.4, 200, 50 );
ok( $best->{'rank'} == 13 && $best->{'by'} eq 'vision',
    "rank : every term full -> 13 [ $best->{'rank'} ]"
);
ok( $rank->( $v->( 'visible' => 'no' ) )->{'by'} eq 'floor'
        && $rank->( $v->( 'visible' => 'no' ) )->{'rank'} <= 1.3,
    'visible:no -> floor'
);
ok( $rank->('13,faces:2,eyes:open,blur:none')->{'by'} eq 'floor',
    'missing visible -> floor' );
my @faces
    = map { $rank->( $v->( 'faces' => $ARG ) )->{'rank'} } qw| - 0 1 2 3 7 |;
ok( $faces[0] == $faces[1]
        && $faces[1] < $faces[2]
        && $faces[2] < $faces[3]
        && $faces[3] < $faces[4]
        && $faces[4] == $faces[5],
    "faces : '-' = 0 < 1 < 2 < 3 = 7 [ @faces ]"
);
my @eyes = map { $rank->( $v->( 'eyes' => $ARG ) )->{'rank'} }
    qw| open mixed closed |;
ok( $eyes[0] > $eyes[1] && $eyes[1] > $eyes[2] && $eyes[2] >= 9,
    "eyes : open > mixed > closed, closed still high [ @eyes ]"
);
my @blur = map { $rank->( $v->( 'blur' => $ARG ) )->{'rank'} }
    qw| none some strong |;
ok( $blur[0] > $blur[1] && $blur[1] > $blur[2] && $blur[2] <= 3.9,
    "blur : none > some > strong, strong near the floor [ @blur ]"
);
my @area = map { $rank->( $v->(), $ARG )->{'rank'} } 0.01, 0.1, 0.35, 0.8;
ok( $area[0] < $area[1] && $area[1] < $area[2] && $area[2] == $area[3],
    "area : rising, saturated above 0.35 [ @area ]" );
my @sharp = map { $rank->( $v->(), 0.3, $ARG, 50 )->{'rank'} } 5, 25, 50,
    100, 200, 2000;
ok( $sharp[0] == $sharp[1] - ( $sharp[1] - $sharp[0] )
        && $sharp[1] < $sharp[2]
        && $sharp[2] < $sharp[3]
        && $sharp[4] == $sharp[5]
        && $sharp[0] < $sharp[1],
    "sharpness : log2 to the median, capped at 4x [ @sharp ]"
);
ok( $rank->( $v->(), 0.3, 500, 500 )->{'rank'}
        == $rank->( $v->(), 0.3, 50, 50 )->{'rank'},
    'sharpness : relative, a 10x camera at its median ranks the same'
);
my $nov = $rank->( undef, 0.3, 100, 50 );
ok( $nov->{'by'} eq 'nov' && $nov->{'rank'} > 0 && $nov->{'rank'} <= 13,
    "no vision answers : area + sharpness only, marked nov [ $nov->{'rank'} ]"
);
ok( $rank->( $v->(), 0.3, 55.55, 50 )->{'rank'} =~ m|^\d+(?:\.\d)?$|,
    'rank : one decimal' );

## contradictions of the live findings ##
my $faceless = $rank->( $v->( 'faces' => '-' ), 0.3 );
ok( $faceless->{'rank'} < $rank->( $v->( 'faces' => 1 ), 0.3 )->{'rank'},
    "faces:- with model score 13 ranks under "
        . "a 1 face frame [ $faceless->{'rank'} ]"
);
my $room  = $rank->( $v->( 'faces' => 2 ), 0.02,                    106, 50 );
my $close = $rank->( $v->( 'faces' => 1, 'eyes' => 'closed' ), 0.3, 45,  50 );
ok( $close->{'rank'} > $room->{'rank'},
    "a sleeping close-up beats a sharp room "
        . "view [ $close->{'rank'} > $room->{'rank'} ]"
);

## image headers ##
open my $pfh, '>:raw', "$tmp/a.png" or die;
print {$pfh} "\x89PNG\r\n\x1a\n", pack( 'N', 13 ), 'IHDR',
    pack( 'NN', 640, 360 ), "\0" x 13;
close $pfh;
open my $jfh, '>:raw', "$tmp/b.jpg" or die;
print {$jfh} "\xff\xd8", "\xff\xe0", pack( 'n', 16 ), "JFIF\0", "\0" x 9,
    "\xff\xc0", pack( 'nCnn', 17, 8, 1080, 1920 ), "\0" x 10;
close $jfh;
my $ps = $code{'mpv.grab.rank.image_size'}->("$tmp/a.png");
my $js = $code{'mpv.grab.rank.image_size'}->("$tmp/b.jpg");
ok( $ps && "@$ps" eq '640 360',   'image size : png header' );
ok( $js && "@$js" eq '1920 1080', 'image size : jpeg start of frame' );
ok( !defined $code{'mpv.grab.rank.image_size'}->("$tmp/none"),
    'image size : no file -> undef' );

## area : union of overlapping rects counts once ##
my $ua = $code{'mpv.grab.rank.area'}->(
    $tmp,
    {   'name'  => 'x',
        'size'  => '100x100',
        'rects' => '0,0,50,50;25,25,' . '50,50'
    }
);
ok( $ua && abs( $ua->{'share'} - 0.4375 ) < 1e-9 && $ua->{'from'} eq 'rects',
    "area : union of 2 overlapping rects [ $ua->{'share'} ]"
);
my $ca = $code{'mpv.grab.rank.area'}
    ->( $tmp, { 'name' => 'b', 'crop' => 'a.png' } );
ok( $ca
        && $ca->{'from'} eq 'crop'
        && $ca->{'share'} > 0.069
        && $ca->{'share'} < 0.071,
    sprintf 'area : old line, crop shrunk by its margin [ %.4f ]',
    $ca->{'share'} // -1
);

## session : sort, write, grab-best \ grab-rank ##
$data{'system'}{'path'}{'zenka-dirs'}{'var_P7'} = "$tmp/var";
$data{'system'}{'zenka'}{'name'} = 'mpv';
my $sdir = "$tmp/var/mpv/grab/33prank0test0abc";
system 'mkdir', '-p', $sdir;
open my $ifh, '>:encoding(UTF-8)', "$sdir/select.index" or die;
print {$ifh} join "\n",
    'R1 kept reason=first cats=1 sharp=40.000 rects=0,0,10,10 size=100x100 '
    . 'vision=13,visible:no,faces:1,eyes:open,blur:none,pose:sit',
    'R2 kept reason=cat-new cats=1 sharp=50.000 rects=0,0,60,60 size=100x100 '
    . 'vision=8,visible:yes,faces:1,eyes:closed,blur:none,pose:sleeping',
    'R3 kept reason=cat-new cats=2 sharp=60.000 rects=0,0,5,5;90,90,5,5 '
    . 'size=100x100 '
    . 'vision=13,visible:yes,faces:2,eyes:open,blur:none,pose:playing',
    'R4 kept reason=cat-new cats=1 sharp=50.000 rects=0,0,40,40 size=100x100',
    'R5 dropped reason=still cats=1 sharp=50.000 rects=0,0,40,40',
    'R6 unscored reason=no answer in time', '';
close $ifh;
my $ino = ( stat "$sdir/select.index" )[1];
$call = { 'args' => '33prank0test0abc 9' };
my @gb = split m|\n|, $code{'mpv.cmd.grab-best'}->()->{'data'};
ok( @gb == 4
        && $gb[0]  =~ m|^R2\trank |
        && $gb[-1] =~ m|^R1\trank [\d.]+ floor\t|,
    'grab-best : close-up first, visible:no last'
) or say join "\n", map {"# $ARG"} @gb;
ok( $gb[0] =~ m|\tarea 0\.360\tsharp 50\.0\t8,visible:yes|,
    'grab-best : rank, area share, sharpness, vision answers'
);
ok( ( grep {m|^R4\trank [\d.]+ nov\t|} @gb ) == 1,
    'grab-best : no vision answers marked nov'
);
$call = { 'args' => '33prank0test0abc' };
my $gr = $code{'mpv.cmd.grab-rank'}->();
ok( scalar $gr->{'data'}
        =~ m|4 kept frames, 2 vision, 1 nov, 1 floor, \d distinct ranks, best [\d.]+ R2$|,
    "grab-rank : summary [ $gr->{'data'} ]"
);
open $ifh, '<:encoding(UTF-8)', "$sdir/select.index" or die;
my @lines = <$ifh>;
close $ifh;
ok( ( grep {m| rank=\d+\.\d|} @lines ) == 4
        && ( grep {m|^R1 .* rank=[\d.]+ rankby=floor$|} @lines )
        && ( grep { m|^R5 | && !m|rank=| } @lines )
        && @lines == 6
        && ( stat "$sdir/select.index" )[1] == $ino,
    'grab-rank : rank= on kept lines only, in place'
);
$code{'mpv.cmd.grab-rank'}->();
open $ifh, '<:encoding(UTF-8)', "$sdir/select.index" or die;
my @again = <$ifh>;
close $ifh;
ok( "@again" eq "@lines", 'grab-rank : a second run changes nothing' );
my $frames = $code{'mpv.grab.select.read_index'}->($sdir);
ok( $frames->[1]{'rank'} =~ m|^\d+\.\d$|
        && $frames->[0]{'rankby'} eq 'floor'
        && $frames->[1]{'score'} == 8,
    'read_index : rank, rankby, the model score still read'
);

## 2 : oldsample2 ##
my $sample = $ENV{'MPV_GRAB_RANK_SAMPLE'}
    // '/var/protocol-7/m' . 'pv/grab/oldsample2';
if ( not -r "$sample/select.index" ) {
    say "# skip : no sample in $sample";
} else {
    my $live_before = do {
        local $/;
        open my $s, '<', "$sample/select.index";
        <$s>;
    };
    my $copy = "$tmp/var/mpv/grab/33prank0sample00";
    mkdir $copy;
    copy( $ARG, $copy ) foreach glob "$sample/*";
    my $model = $ENV{'MPV_GRAB_SELECT_MODEL_DIR'}
        // '/var/protocol-7/opencv/models';
    my $have_cv = system('python3 -c "import cv2, numpy" 2>/dev/null') == 0
        && -f "$model/object_detection_yolox_2022nov.onnx";
    if ( not $have_cv or $ENV{'MPV_GRAB_RANK_NO_DETECT'} ) {
        say '# sample : no rect detection, area '
            . 'from the union crop [ upper bound ]';
    } else {
        ## the cat rects again through the real python pass ##
        open my $src, '<:encoding(UTF-8)', "$root/src/opencv.init_code"
            or die;
        my $py = do { local $INPUT_RECORD_SEPARATOR; <$src> };
        close $src;
        ($py) = $py =~ m|<<'PYTHON_END';\n(.*?)\nPYTHON_END\n|s;
        my $driver = "$tmp/rects.py";
        open my $dfh, '>:encoding(UTF-8)', $driver or die;
        print {$dfh} $py, <<'PY';

for frame in sys.argv[2:]:
    try:
        result = grab_select(frame, sys.argv[1], {'lift': 'auto', 'min_count': 0})
    except Exception:
        print('%s -' % frame)
        continue
    print('%s %dx%d %s' % (frame, result['width'], result['height'],
        ';'.join(','.join(str(int(v + 0.5)) for v in cat['rect']) for cat in result['cats']) or '-'))
PY
        close $dfh;
        my $kept = $code{'mpv.grab.select.read_index'}->($copy);
        my @jpg  = grep {-f} map {"$copy/$ARG->{'name'}.jpg"}
            grep { $ARG->{'verdict'} eq 'kept' } $kept->@*;
        my %found;
        open my $ph, '-|', 'python3', '-I', $driver, $model, @jpg or die;

        while ( my $out = <$ph> ) {
            my ( $path, $size, $rects ) = split m| |, $out =~ s|\s+$||r;
            my ($name) = $path =~ m{([^/]+)\.jpg$};
            $found{$name} = [ $size, $rects ]
                if defined $rects and $rects ne '-';
        }
        close $ph;
        open my $xfh, '+<:encoding(UTF-8)', "$copy/select.index" or die;
        my @x = <$xfh>;
        foreach (@x) {
            my ($name) = m{^(\S+) kept } or next;
            my $f = $found{$name} // next;
            s{\n?$}{ size=$f->[0] rects=$f->[1]\n};
        }
        seek $xfh, 0, 0;
        truncate $xfh, 0;
        print {$xfh} @x;
        close $xfh;
        say sprintf '# sample : rects detected '
            . 'again for %u of %u kept frames',
            scalar keys %found, scalar @jpg;
    }
    my $ranked
        = $code{'mpv.grab.rank.session'}->( $copy, { 'write' => TRUE } );
    my $pos = 0;
    my %at  = map { ( $ARG->{'name'} => ++$pos ) } $ranked->@*;
    say '# sample top 10 : name rank [ area share , sharp , vision ] terms';
    foreach my $f ( $ranked->@[ 0 .. 9 ] ) {
        my $t = $f->{'ranked'}{'terms'};
        say sprintf '# %2u %s %.1f [ %s%s , %.1f , %s ] area '
            . '%.2f faces %s eyes %s blur %s sharp %.2f',
            $at{ $f->{'name'} }, $f->{'name'}, $f->{'ranked'}{'rank'},
            defined $f->{'ranked'}{'share'}
            ? sprintf( '%.3f', $f->{'ranked'}{'share'} )
            : '-',
            ( $f->{'area_from'} // '' ) eq 'crop' ? '~' : '',
            $f->{'sharp'}, $f->{'vision'} // '-', $t->{'area'},
            map( { defined $t->{$ARG} ? sprintf( '%.2f', $t->{$ARG} ) : '-' }
            qw| faces eyes blur | ),
            $t->{'sharp'};
    }
    my $room = 'mpv-shot3129';
    my ($r) = grep { $ARG->{'name'} eq "00240_$room" } $ranked->@*;
    say sprintf '# 00240_%s : place %u of %u, rank %.1f, area %.3f%s',
        $room, $at{"00240_$room"}, scalar $ranked->@*, $r->{'ranked'}{'rank'},
        $r->{'ranked'}{'share'} // -1,
        ( $r->{'area_from'} // '' ) eq 'crop' ? '~' : ''
        if $r;
    my %ranks
        = map { ( $ARG->{'ranked'}{'rank'} => 1 ) } $ranked->@[ 0 .. 19 ];
    my %scores
        = map { ( $ARG->{'score'} // '-' => 1 ) }
        ( sort { ( $b->{'score'} // 0 ) <=> ( $a->{'score'} // 0 ) }
            $ranked->@* )[ 0 .. 19 ];
    say sprintf '# top 20 : %u distinct ranks, %u '
        . 'distinct model scores in the model top 20',
        scalar keys %ranks, scalar keys %scores;
    my %by;
    $by{ $ARG->{'ranked'}{'by'} }++ foreach $ranked->@*;
    say "# by : " . join ' ', map {"$ARG $by{$ARG}"} sort keys %by;
    ok( keys %ranks > 5,
        'sample : the top 20 spread over more than 5 rank values' );
    ok( !grep( { $ARG->{'ranked'}{'by'} eq 'floor' } $ranked->@[ 0 .. 19 ] ),
        'sample : no visible:no frame in the top 20'
    );
    ok( $r && $at{"00240_$room"} > 10,
        'sample : the room view leaves the top 10' );
    my $live_after = do {
        local $/;
        open my $s, '<', "$sample/select.index";
        <$s>;
    };
    ok( !-e "$sample/select.index.x" && $live_after eq $live_before,
        'sample : the live dir is never written' );
}

say "# $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,.,,.,,,,,,,.,,,,.,,,.,,..,,.,.,,..,,.,,,,.,..,,...,...,..,,,..,,.,,...,...,
#GZU2CWKDVV4LB72FR4DZKD4KTZKEQJFJEDWRUM6XW6IMEKNLQ6HEWP5UB7OP6PESWLTZLM6EWOKGK
#\\\|2SFEI6IMYIR2Z5XLE5PYSQO7BIRFRWKRZJGE27RW6XR64HGV2C3 \ / AMOS7 \ YOURUM ::
#\[7]OXE3Q3LOVORGT7UO7MT2O4WVVK2MYRWUXKWFYI675ILW6GCQVCAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
