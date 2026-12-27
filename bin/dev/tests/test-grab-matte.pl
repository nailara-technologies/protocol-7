#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;

use Cwd        qw| abs_path |;
use File::Path qw| make_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;

## brief 99b : options, memory, crops, neighbours and alpha adjustments. ##
## python uses a synthetic soft mask. only a live worker exercises onnx  ##

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = abs_path(
    File::Spec->catdir(
        $RealBin, File::Spec->updir, File::Spec->updir, File::Spec->updir
    )
);
our %code;
our %data;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub translate_code {
    my $source = shift;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $source =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $source;
}

sub load_module {
    my $name = shift;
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

my $tmp = tempdir( CLEANUP => 1 );
open my $init, '<:encoding(UTF-8)', "$root/src/opencv.init_code"
    or die $OS_ERROR;
my $source = do { local $INPUT_RECORD_SEPARATOR = undef; <$init> };
close $init;
my ($python) = $source =~ m{<<'PYTHON_END';\n(.*?)\nPYTHON_END}s
    or die 'no python source in opencv.init_code';
open my $py, '>:encoding(UTF-8)', "$tmp/opencv_source.py" or die $OS_ERROR;
print {$py} $python;
close $py;
open my $driver, '>:encoding(UTF-8)', "$tmp/driver.py" or die $OS_ERROR;
print {$driver} <<'DRIVER_END';
import os, sys
exec(open(sys.argv[1]).read())
tmp = sys.argv[2]


def say(cond, name):
    print(('ok   - ' if cond else 'FAIL - ') + name)


image = np.full((400, 400, 3), 120, np.uint8)
frame_path = os.path.join(tmp, 'frame.png')
cv2.imwrite(frame_path, image)
seen = {}


def fake_alpha(crop, rect, model_dir, neighbours=None, target_index=0):
    seen['shape'] = crop.shape
    seen['inset_black'] = bool(np.all(crop[:, :52] == 0))
    seen['neighbours'] = neighbours
    alpha = np.zeros(crop.shape[:2], np.float32)
    alpha[:crop.shape[0] // 2, :crop.shape[1] // 2] = 0.5
    return alpha


_matte_alpha = fake_alpha
request = {
    'path': frame_path, 'frame': 'FRAME01', 'output_dir': tmp,
    'rects': [[40, 40, 160, 160], [300, 300, 20, 20]],
    'insets': [[0, 0, 0.25, 1]], 'cat': 'all', 'bg': 'alpha', 'pad': 1.3
}
result = grab_matte(request, '/unused')
say(len(result) == 1 and result[0]['cat'] == 1,
    'rects : default keeps only a rect of at least 6 percent')
say(result[0]['path'] == os.path.join(tmp, 'FRAME01-1.png') and
    os.path.isfile(result[0]['path']), 'output : frame-cat png name')
say(seen['shape'] == (208, 208, 3), 'crop : model input pads the source rect')
say(result[0]['width'] == result[0]['height'] == 135,
    'crop : output pads the mask bbox')
say(seen['inset_black'], 'insets : masked before the square crop')
written = cv2.imread(result[0]['path'], cv2.IMREAD_UNCHANGED)
say(written.shape[2] == 4 and written[0, 0, 3] == 128 and
    written[-1, -1, 3] == 0 and abs(result[0]['coverage'] - 29.67) < 0.01,
    'alpha : rgba output and soft coverage')
request['cat'] = 2
request['bg'] = [60, 12, 8]
small = grab_matte(request, '/unused')
say(len(small) == 1 and small[0]['cat'] == 2 and
    os.path.isfile(os.path.join(tmp, 'FRAME01-2.png')),
    'rects : explicit small cat selected and numbered from the source list')
say(cv2.imread(small[0]['path'], cv2.IMREAD_UNCHANGED).shape[2] == 3,
    'background : indigo composites to bgr')
request['cat'] = 1
request['bg'] = 'alpha'
request.pop('pad')
default_pad = grab_matte(request, '/unused')
say(default_pad[0]['width'] == 120, 'crop : default mask pad is 1.15')
request['bg'] = [60, 12, 8]
request['pad'] = 0.9
try:
    grab_matte(request, '/unused')
    say(False, 'parsing : pad below one refused')
except RuntimeError as error:
    say('at least 1' in str(error), 'parsing : pad below one refused')

shape_alpha = np.zeros((100, 100), np.float32)
shape_alpha[30:50, 20:60] = 1
say(_mask_square(shape_alpha, 1.15) == [17, 17, 46],
    'crop maths : square centres and pads the mask')
neighbour_alpha = np.ones((30, 30), np.float32)
_suppress_neighbours(neighbour_alpha, [0, 0, 20, 20],
                     [[0, 0, 20, 20], [18, 18, 5, 5], [5, 5, 20, 20]], 0)
say(np.all(neighbour_alpha[18:20, 18:20] == 0) and
    np.all(neighbour_alpha[10:18, 10:18] == 1),
    'neighbours : small overlap zeroed and large overlap kept')

values = np.asarray([0, 0.25, 0.5, 0.75, 1], np.float32)
say(np.array_equal(_adjust_alpha(values, {'soft': 0}),
                   np.asarray([0, 0, 1, 1, 1], np.float32)),
    'soft : zero is a hard threshold')
say(np.array_equal(_adjust_alpha(values, {'soft': 0.5}), values) and
    np.allclose(_adjust_alpha(values, {'soft': 1}), np.sqrt(values)),
    'soft : half unchanged and one widens transparency')
square = np.zeros((9, 9), np.float32)
square[4, 4] = 1
say(_adjust_alpha(square, {'grow': 1}).sum() > 1 and
    _adjust_alpha(square, {'grow': -1}).sum() == 0,
    'grow : dilation and erosion precede feathering')
feathered = _adjust_alpha(square, {'grow': 1, 'feather': 102.4})
say(0 < feathered[4, 5] < 1 and feathered.shape == square.shape,
    'feather : pixels scale relative to a 1024 crop')
colors = np.asarray([[[255, 0, 0], [127, 0, 127], [0, 0, 255]]], np.uint8)
edge_alpha = np.asarray([[0, 0.5, 1]], np.float32)
clean = _decontaminate(colors, edge_alpha)
say(clean[0, 1, 0] < colors[0, 1, 0] and clean[0, 1, 2] > colors[0, 1, 2],
    'decontaminate : edge colour moves towards inner foreground')

generic = dict(request)
generic.update({'frame': 'generic', 'pad': 1.15, 'bg': 'alpha',
                'rects': [[40, 40, 160, 160]], 'insets': [], 'cat': 'all'})
generic.pop('minimum_area', None)
generic_result = image_matte(generic, '/unused')
say(len(generic_result) == 1, 'generic : box produces one output')
salient = dict(generic)
salient['rects'] = [[0, 0, 400, 400]]
say(len(image_matte(salient, '/unused')) == 1,
    'generic : salient uses the whole image')


def fake_yolo(source, model_dir, score, model_override=None, class_name='cat'):
    seen['class'] = class_name
    return ([{'rect': [40, 40, 160, 160]}, {'rect': [300, 300, 20, 20]}],
            'fake', '/unused')


_cats_yolo = fake_yolo
classified = dict(generic)
classified['class'] = 'tv'
say(len(image_matte(classified, '/unused')) == 2 and seen['class'] == 'tv',
    'generic : class produces one output per yolox detection')
DRIVER_END
close $driver;
my $python_out
    = qx{python3 -I "$tmp/driver.py" "$tmp/opencv_source.py" "$tmp" 2>&1};

foreach my $line ( split m|\n|, $python_out ) {
    if    ( $line =~ m{^ok   - (.*)$} ) { ok( TRUE, "python : $1" ) }
    elsif ( $line =~ m{^FAIL - (.*)$} ) { ok( FALSE, "python : $1" ) }
    else                                { say "# $line" }
}
ok( $python_out =~ m{pad below one refused},
    'python : driver ran to its end'
);

my $state = { 'batch' => [] };
$code{'opencv.grab-select.state'} = sub { return $state };
$code{'opencv.grab-select.pump'}  = sub { return TRUE };
$code{'opencv.python.ensure'}     = sub { return TRUE };
$code{'file.make_path'}           = sub { make_path( $ARG[0] ); return TRUE };
my $model_ok = TRUE;
$code{'opencv.model.verify'} = sub { return $model_ok ? '/model' : undef };
my $available    = 12 * 1024;
my $python_calls = 0;
$code{'opencv.memory-available'} = sub { return $available };
$code{'opencv.python.ensure'}    = sub { $python_calls++; return TRUE };
load_module($ARG) for qw|
    opencv.cmd.grab-matte opencv.grab-matte.run opencv.cmd.matte opencv.matte.run
    opencv.matte.idle.arm opencv.matte.idle.tick
    |;

my $answer = $code{'opencv.cmd.grab-matte'}->(
    { 'args' => 's01 FRAME01 cat=2 bg=1,2,3 pad=1.5', 'reply_id' => 'r01' } );
ok( $answer->{'mode'} eq 'deferred'
        && $state->{'batch'}[-1]{'args'} eq ':matte s01 FRAME01 '
        . '2 1,2,3 1.5 0.5 0 0 0',
    'parsing : valid command queued for the worker'
);
my $bad = $code{'opencv.cmd.grab-matte'}
    ->( { 'args' => 's01 FRAME01 bg=999,0,0', 'reply_id' => 'r02' } );
ok( $bad->{'mode'} eq 'false' && $bad->{'data'} =~ m{0\.\.255},
    'parsing : invalid background channel refused'
);
$bad = $code{'opencv.cmd.grab-matte'}
    ->( { 'args' => 's01 FRAME01 pad=0.5', 'reply_id' => 'r03' } );
ok( $bad->{'mode'} eq 'false' && $bad->{'data'} =~ m{at least 1},
    'parsing : invalid pad refused' );
$answer = $code{'opencv.cmd.grab-matte'}->(
    {   'args' => 's01 FRAME01 soft=1 feather=8.5 grow=-2 decontaminate=1',
        'reply_id' => 'r04'
    }
);
ok( $answer->{'mode'} eq 'deferred'
        && $state->{'batch'}[-1]{'args'} =~ m{1\.15 1 8\.5 -2 1$},
    'parsing : softness options forwarded'
);
$bad = $code{'opencv.cmd.grab-matte'}
    ->( { 'args' => 's01 FRAME01 soft=1.1', 'reply_id' => 'r05' } );
ok( $bad->{'mode'} eq 'false' && $bad->{'data'} =~ m{between 0 and 1},
    'parsing : soft outside its range refused' );

my $grab_root   = "$tmp/grabs";
my $session_dir = "$grab_root/s01";
make_path($session_dir);
open my $frame, '>', "$session_dir/FRAME01.png" or die $OS_ERROR;
print {$frame} 'frame';
close $frame;
open my $index, '>:encoding(UTF-8)', "$session_dir/select.index"
    or die $OS_ERROR;
print {$index} "FRAME01 kept rects=40,40,160,160;300,300,20,20 "
    . "size=400x400\n";
close $index;
open my $overlay, '>:encoding(UTF-8)', "$session_dir/select.overlay"
    or die $OS_ERROR;
print {$overlay} "FRAME01 1 found - "
    . "inset=kind:inset,state:black,rect:0,0,0.25,1\n";
close $overlay;
my $before_index = do {
    open my $fh, '<', "$session_dir/select.index" or die $OS_ERROR;
    local $INPUT_RECORD_SEPARATOR = undef;
    <$fh>;
};
my $before_overlay = do {
    open my $fh, '<', "$session_dir/select.overlay" or die $OS_ERROR;
    local $INPUT_RECORD_SEPARATOR = undef;
    <$fh>;
};
$data{'opencv'}{'cfg'}{'grab_root'} = $grab_root;
$data{'opencv'}{'matte_dir'}        = "$tmp/matte";
$data{'opencv'}{'model_dir'}        = "$tmp/models";
my $request;
{
    no warnings qw| once redefine |;
    *Inline::Python::py_call_function = sub {
        return [ 400, 400 ] if $ARG[1] eq qw| image_size |;
        $request = $ARG[2];
        return [
            {   'path'     => "$tmp/matte/s01/FRAME01-1.png",
                'cat'      => 1,
                'width'    => 208,
                'height'   => 208,
                'coverage' => 12.5
            }
        ];
    };
}
$model_ok = FALSE;
$answer   = $code{'opencv.grab-matte.run'}
    ->( 's01', 'FRAME01', 'all', 'indigo', 1.3, 0.5, 0, 0, 0 );
ok( $answer->{'mode'} eq 'false'
        && $answer->{'data'} =~ m{run opencv\.set-up},
    'model : missing segment model names the setup command'
);
$model_ok  = TRUE;
$available = 8 * 1024 + 512;
my $before_python = $python_calls;
$answer = $code{'opencv.grab-matte.run'}
    ->( 's01', 'FRAME01', 'all', 'indigo', 1.3, 0.5, 0, 0, 0 );
ok( $answer->{'mode'} eq 'false'
        && $answer->{'data'} eq 'matte : not enough memory [ '
        . '8 GB available, 9 GB needed ]'
        && $python_calls == $before_python,
    'memory : exact refusal before python or model loading'
);
$available = 12 * 1024;
$answer    = $code{'opencv.grab-matte.run'}
    ->( 's01', 'FRAME01', 'all', 'indigo', 1.3, 0.5, 0, 0, 0 );
ok( $answer->{'mode'} eq 'size'
        && $answer->{'data'}
        =~ m{FRAME01-1\.png : cat 1 208x208 alpha 12\.50%},
    'reply : one output line with name cat size and coverage'
);
ok( @{ $request->{'insets'} } == 1
        && $request->{'insets'}[0][2] == 0.25
        && $request->{'output_dir'} eq "$tmp/matte/s01"
        && $request->{'soft'} == 0.5
        && $request->{'feather'} == 0
        && $request->{'grow'} == 0
        && $request->{'decontaminate'} == 0,
    'request : inset output directory and default softness options'
);
open $index, '<', "$session_dir/select.index" or die $OS_ERROR;
my $after_index = do { local $INPUT_RECORD_SEPARATOR = undef; <$index> };
close $index;
open $overlay, '<', "$session_dir/select.overlay" or die $OS_ERROR;
my $after_overlay = do { local $INPUT_RECORD_SEPARATOR = undef; <$overlay> };
close $overlay;
ok( $before_index eq $after_index
        && $before_overlay eq $after_overlay
        && -f "$session_dir/FRAME01.png",
    'read-only : select.index select.overlay and frame unchanged'
);

my $generic_path = "$tmp/source image.png";
open my $generic, '>', $generic_path or die $OS_ERROR;
print {$generic} 'image';
close $generic;
$answer = $code{'opencv.cmd.matte'}->(
    {   'args' => "$generic_path box=1,2,30,40 soft=0 "
            . "feather=3 grow=2 decontaminate=1",
        'reply_id' => 'r06'
    }
);
my $hex_path = unpack 'H*', $generic_path;
ok( $answer->{'mode'} eq 'deferred'
        && $state->{'batch'}[-1]{'args'} eq
        ":generic-matte $hex_path box=1,2,30,40 alpha 1.15 0 3 2 1",
    'generic parsing : absolute path and options queued'
);
$bad = $code{'opencv.cmd.matte'}
    ->( { 'args' => 'relative.png', 'reply_id' => 'r07' } );
ok( $bad->{'mode'} eq 'false' && $bad->{'data'} =~ m{absolute-image-path},
    'generic parsing : relative image path refused' );
$answer = $code{'opencv.matte.run'}
    ->( $hex_path, 'box=1,2,30,40', 'alpha', 1.15, 0, 3, 2, 1 );
ok( $answer->{'mode'} eq 'size'
        && $request->{'path'} eq $generic_path
        && $request->{'output_dir'} eq "$tmp/matte/files"
        && $request->{'soft'} == 0
        && $request->{'feather'} == 3
        && $request->{'grow'} == 2
        && $request->{'decontaminate'} == 1,
    'generic request : source stays separate and softness reaches python'
);
$answer = $code{'opencv.cmd.matte'}
    ->( { 'args' => "$generic_path class=tv", 'reply_id' => 'r08' } );
ok( $answer->{'mode'} eq 'deferred'
        && $state->{'batch'}[-1]{'args'} =~ m{ class=tv alpha },
    'generic parsing : yolox class selected'
);
$answer = $code{'opencv.matte.run'}
    ->( $hex_path, 'salient', 'alpha', 1.15, 0.5, 0, 0, 0 );
ok( $answer->{'mode'} eq 'size'
        && $request->{'rects'}[0][2] == 400
        && $request->{'rects'}[0][3] == 400,
    'generic request : salient covers the whole decoded image'
);

say "# $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,.,,...,...,.,,,...,..,,,.,,,..,.,.,,,,,,,.,..,,...,...,.,.,,,.,,..,,,,,,..,
#VSC7IGZJDVVUZBKLWL525O55OOMYTDVRRUGY2PQ4L3P36NK6YXC76NJDVCSLKKB2LU4LP7VKQRVWE
#\\\|CKE4PBCKI2QCUBR2KHIGI7ZZGWADOAU73ZTJ5PNQ63RNHKNWSTB \ / AMOS7 \ YOURUM ::
#\[7]FUBYCPADAQU2CWRTQVLVYMW5PTMEX7UA7Z4VVWI2GLH5RKHUS2BA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
