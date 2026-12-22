#!/usr/bin/perl
## [:< ##
## standalone opencv page sequence test [ generated frames, no camera ] ##

use v5.32;
use strict;
use warnings;
use English    qw| -no_match_vars |;
use Cwd        qw| abs_path |;
use File::Path qw| make_path |;
use File::Temp qw| tempdir |;
use FindBin    qw| $Bin |;
## loaded at run time : the floor perl check compiles without ##
## Inline::Python                                             ##
my $python_helpers = <<'PYTHON';
import cv2
import numpy as np

def blank_page():
    return np.full([480, 640, 3], 25, np.uint8)

def affine_shift(x):
    return np.asarray([[1, 0, x], [0, 1, 0]], np.float32)

def noisy_page(image, stable):
    noise = np.random.normal(0, 5, image.shape)
    return np.clip(image.astype(np.float32) + noise + stable * 0.25,
                   0, 255).astype(np.uint8)

def make_text_page(number):
    image = blank_page()
    cv2.rectangle(image, [70, 35], [570, 445], [218, 218, 218], -1)
    cv2.putText(image, 'PAGE %d' % number, [105, 185],
                cv2.FONT_HERSHEY_SIMPLEX, 1.7, [20, 20, 20], 4)
    for line in range(8):
        length = 300 - (line % 3) * 35
        cv2.rectangle(image, [125, 230 + line * 20],
                      [125 + length, 234 + line * 20], [65, 65, 65], -1)
    return image

def nested_page():
    image = blank_page()
    cv2.rectangle(image, [35, 20], [605, 460], [218, 218, 218], -1)
    cv2.rectangle(image, [85, 55], [555, 425], [25, 25, 25], -1)
    cv2.rectangle(image, [85, 55], [555, 425], [218, 218, 218], 4)
    return image

def tilted_page():
    image = blank_page()
    points = np.rint(cv2.boxPoints([[320, 240], [300, 300], 25])).astype(np.int32)
    cv2.fillConvexPoly(image, points, [218, 218, 218])
    return image

def skewed_page():
    image = blank_page()
    points = np.asarray([[70, 35], [570, 35], [420, 445], [220, 445]],
                        np.int32)
    cv2.fillConvexPoly(image, points, [218, 218, 218])
    return image

def make_moving_page(number, step):
    image = make_text_page(number)
    image = cv2.warpAffine(image, affine_shift(25 * (5 - step)), [640, 480])
    cv2.ellipse(image, [35 + step * 25, 250], [70, 110], 0, 0, 360,
                [70, 110, 185], -1)
    return cv2.GaussianBlur(image, [13, 13], 0)

def blur_page(image):
    return cv2.GaussianBlur(image, [5, 5], 0)

def glare_page(image):
    cv2.circle(image, [370, 230], 115, [255, 255, 255], -1)
    return image

def resting_hand(image):
    cv2.ellipse(image, [45, 260], [65, 105], 0, 0, 360,
                [70, 110, 185], -1)
    return image

def write_jpeg(path, image):
    return cv2.imwrite(path, image)
PYTHON
require Inline;
Inline->bind(
    'Python'    => $python_helpers,
    'directory' =>
        tempdir( 'p7-opencv-pages-inline-XXXXXX', TMPDIR => 1, CLEANUP => 1 )
);
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data );
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @ARG;
    if   ($condition) { $pass++; print "ok     - $label\n" }
    else              { $fail++; print "NOT OK - $label\n" }
}

sub load_module {
    my ( $name, $source_name ) = @ARG;
    $source_name //= $name;
    open( my $fh, '<', "$root/src/$source_name" ) or die $OS_ERROR;
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    my $cref = eval "sub {\n# line 1 \"$name\"\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
}

load_module( 'format.inline-nested.encode',
    'base.format.inli' . 'ne-nested.encode' );
load_module( 'format.inline-nested.decode',
    'base.format.inli' . 'ne-nested.decode' );
load_module('opencv.pages.run');

open( my $init_fh, '<', "$root/src/opencv.init_code" ) or die $OS_ERROR;
my $init_source = do { local $RS = undef; <$init_fh> };
close $init_fh;
my ($python_source) = $init_source =~ m|<<'PYTHON_END';\n(.*?)\nPYTHON_END|s;
die 'opencv python source not found' if not defined $python_source;
Inline::Python::py_eval( $python_source, 1 );

my $outline_settings = {
    'min_area'         => 0.12,
    'axis_tolerance'   => 12,
    'corner_tolerance' => 18,
};
my $nested = Inline::Python::py_call_function( '__main__', 'nested_page' );
my $outline
    = Inline::Python::py_call_function( '__main__', '_page_outline', $nested,
    $outline_settings );
my $nested_corners
    = Inline::Python::py_call_method( $outline->[0], 'tolist' );
my @xs = map { $ARG->[0] } @$nested_corners;
my @ys = map { $ARG->[1] } @$nested_corners;
ok( !defined $outline->[1], 'nested page rectangle passes grid checks' );
ok( ( sort { $a <=> $b } @xs )[0] > 70 && ( sort { $a <=> $b } @ys )[0] > 40,
    'smallest nested full-page rectangle is selected'
);
my $tilted = Inline::Python::py_call_function( '__main__', 'tilted_page' );
$outline
    = Inline::Python::py_call_function( '__main__', '_page_outline', $tilted,
    $outline_settings );
my $tilt_reason = $outline->[1] // '';
ok( index( $tilt_reason, 'axis deviation' ) == 0,
    'tilted page rejection names its grid deviation'
);
my $skewed = Inline::Python::py_call_function( '__main__', 'skewed_page' );
$outline
    = Inline::Python::py_call_function( '__main__', '_page_outline', $skewed,
    { %$outline_settings, 'axis_tolerance' => 30 } );
my $corner_reason = $outline->[1] // '';
ok( index( $corner_reason, 'corner deviation' ) == 0,
    'nonrectangular page rejection names its corner deviation'
);

$code{'opencv.python.ensure'} = sub { return TRUE };
our $ticks = 0;
$code{'base.time.steady'} = sub { return 100 + $ticks++ };
$code{'base.logs'}        = sub { return TRUE };
$code{'file.make_path'}   = sub { make_path( $_[0] ); return $_[0] };
$code{'file.read'}        = sub {
    open( my $fh, '<:raw', $_[0] ) or return undef;
    my $content = do { local $RS = undef; <$fh> };
    close $fh;
    return $content;
};
$code{'file.put_bin'} = sub {
    open( my $fh, '>:raw', $_[0] ) or return FALSE;
    print {$fh} $_[1];
    return close($fh) ? TRUE : FALSE;
};
$code{'file.write'} = sub {
    open( my $fh, '>', $_[0] ) or return FALSE;
    print {$fh} $_[1];
    return close($fh) ? TRUE : FALSE;
};

my $scratch = tempdir(
    'protocol-7-opencv-pages-test-XXXXXX',
    TMPDIR  => 1,
    CLEANUP => 1
);
my $sequence = "$scratch/sequence";
make_path($sequence);
my $frame = 0;
my $ntime = 8_000_000_000;
my @arrivals;
my %rejected;

sub save_frame {
    my ( $image, $bad ) = @ARG;
    $frame++;
    $ntime += 420;
    push @arrivals, [ "frame.$frame.file", sprintf '%06d.jpg', $frame ],
        [ "frame.$frame.arrival", $ntime ];
    my $name = sprintf '%06d.jpg', $frame;
    write_jpeg( "$sequence/$name", $image );
    $rejected{$name} = TRUE if defined $bad;
}

sub text_page {
    my ($number) = @ARG;
    return make_text_page($number);
}

sub moving_page {
    my ( $from, $to, $step ) = @ARG;
    return make_moving_page( $to, $step );
}

my $page_number     = 0;
my $sequence_number = 0;
foreach my $round ( 0 .. 5 ) {
    $page_number = $round == 5 ? 1 : $round + 1;
    $sequence_number++;
    foreach my $step ( 0 .. 4 ) {
        save_frame( moving_page( $page_number - 1, $page_number, $step ) );
    }
    foreach my $stable ( 0 .. 7 ) {
        my $image = text_page($page_number);
        if ( $stable == 2 ) {
            $image = blur_page($image);
            save_frame( $image, 'blur' );
            next;
        }
        if ( $stable == 3 ) {
            save_frame( glare_page($image), 'glare' );
            next;
        }
        if ( $round == 4 and $stable >= 4 ) {
            $image = resting_hand($image);
        }
        $image = noisy_page( $image, $stable );
        save_frame($image);
    }
}
$code{'file.write'}->(
    "$sequence/index.p7",
    $code{'format.inline-nested.encode'}
        ->( [ [ 'format', 'protocol-7 table-cam sequence v1' ], @arrivals ] )
);
my $result = $code{'opencv.pages.run'}->($sequence);
ok( $result->{'mode'} eq 'true', 'page extraction completes' );
ok( ( $result->{'data'}{'pages'} // -1 ) == 5,
    'exactly five pages are saved' );
ok( ( $result->{'data'}{'repeats'} // -1 ) == 1,
    'turning back is one repeat' );
my @pages = sort glob("$sequence/pages/*.jpg");
ok( @pages == 5, 'five unchanged jpeg copies exist' );
my $record = $code{'file.read'}->("$sequence/pages/pages.p7");
my $pairs  = $code{'format.inline-nested.decode'}->($record);
my %values = map { $ARG->[0] => $ARG->[1] } @$pairs;
my @order  = map { $values{"page.$_.frame"} } 1 .. 5;
ok( join( ' ', @order )
        =~ m|^\d{6}\.jpg \d{6}\.jpg \d{6}\.jpg \d{6}\.jpg \d{6}\.jpg$|,
    'native record contains page frames in sequence order'
);
my $bad_pick = 0;

foreach my $name (@order) {
    $bad_pick++ if $rejected{$name};
}
ok( $bad_pick == 0, 'neither blurred nor glare frames are selected' );
ok( $values{'repeat.1.page'} == 1, 'repeat names the earlier matching page' );
ok( $values{'page.1.corners'} =~ m|^[0-9., -]+$|,
    'native record contains outline corners'
);
my $identical = TRUE;
foreach my $number ( 1 .. 5 ) {
    my $original = $code{'file.read'}
        ->( $sequence . '/' . $values{"page.$number.frame"} );
    my $copied = $code{'file.read'}
        ->( sprintf '%s/pages/%04d.jpg', $sequence, $number );
    $identical = FALSE if $original ne $copied;
}
ok( $identical, 'every output jpeg is a byte-identical original copy' );

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,,,,,.,,,,.,,..,.,.,,..,,..,.,,,.,,,..,,.,,,..,,...,.,.,,,.,...,.,.,.,.,..,,
#XAFPSZJ225CPGEOQVMJNSJEYQFQOCLVGE355VURCNBFDMFWH6I25NEEV5MWPFWCNK6MEXCAYA4IXK
#\\\|4MCDT6NAWBX4DHAC34KATLDMLVDU7CGISQ4KUEGCTE36ZYOWTWX \ / AMOS7 \ YOURUM ::
#\[7]7SDF7YX6YD3PLTBIO2GVIJWIHCMIVJ2GTPFYXKISK3TULESXPCAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
