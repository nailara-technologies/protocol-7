#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;

## brief 86 : stream overlays [ logo, clock ] found by themselves, kept out ##
## of crops. python part : synthetic frames through grab_overlay,           ##
## _clear_overlays and grab_select [ rects given, no model ]. perl part :   ##
## option parse, reply parse, index tokens, render safety net, the live     ##
## pass trigger and the mpv.grab-overlay flow with a fake opencv            ##
## [ OLDSAMPLE=<dir> : a real pass over a grab dir, boxes per prefix ]      ##

use constant TRUE  => 5;
use constant FALSE => 0;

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

## python : the source of opencv.init_code, a driver beside it ##
{
    open my $fh, '<:encoding(UTF-8)', "$root/src/opencv.init_code"
        or die $OS_ERROR;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $source = <$fh>;
    close $fh;
    my ($python) = $source =~ m{<<'PYTHON_END';\n(.*?)\nPYTHON_END}s
        or die 'no python source in opencv.init_code';
    open my $out, '>:encoding(UTF-8)', "$tmp/opencv_source.py"
        or die $OS_ERROR;
    print {$out} $python;
    close $out;
    open $fh, '<:encoding(UTF-8)', "$root/src/opencv.grab-overlay.run"
        or die $OS_ERROR;
    my $overlay = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> };
    close $fh;
    my ($crop)
        = $overlay =~ m{<<'PYTHON_CROP_END', 1 \);\n(.*?)\nPYTHON_CROP_END}s
        or die 'no overlay crop source in opencv.grab-overlay.run';
    open $out, '>>:encoding(UTF-8)', "$tmp/opencv_source.py" or die $OS_ERROR;
    print {$out} "\n$crop\n_install_overlay_crop({})\n";
    close $out;
}
open my $driver, '>:encoding(UTF-8)', "$tmp/driver.py" or die $OS_ERROR;
print {$driver} <<'DRIVER_END';
import os, sys
exec(open(sys.argv[1]).read())
tmp = sys.argv[2]

def say(cond, name):
    print(('ok   - ' if cond else 'FAIL - ') + name)

rng = np.random.RandomState(7)

def scene(seed, w=1280, h=720):
    r = np.random.RandomState(seed)
    # scenes far apart in brightness : a camera cut by the 4x4 grid
    level = (30, 200, 90, 170, 60, 220, 120, 250)[seed % 8]
    base = np.full((h, w, 3), level, np.uint8)
    for _ in range(25):
        color = [int(v) for v in np.clip(level + r.randint(-50, 50, 3), 0, 255)]
        cv2.rectangle(base, (int(r.randint(0, w)), int(r.randint(0, h))),
                      (int(r.randint(0, w)), int(r.randint(0, h))), color, -1)
    return cv2.GaussianBlur(base, (31, 31), 0)

def stamp(image, corner, tick):
    # a logo word and a ticking clock under it, white with a dark outline
    h, w = image.shape[:2]
    x = w - 185 if corner == 'br' else 12
    for text, y, size in (('kittenz', h - 70, 1.6), ('12:%02d:%02d' % (tick // 60, tick % 60), h - 20, 1.0)):
        cv2.putText(image, text, (x, y), cv2.FONT_HERSHEY_SIMPLEX, size, (0, 0, 0), 9)
        cv2.putText(image, text, (x, y), cv2.FONT_HERSHEY_SIMPLEX, size, (255, 255, 255), 4)
    return image

def frames(name, plan):
    paths = []
    for index, (seed, corner) in enumerate(plan):
        image = scene(seed) + rng.randint(0, 6, (720, 1280, 3)).astype(np.uint8)
        if corner:
            stamp(image, corner, index * 7)
        path = os.path.join(tmp, '%s_%03d.jpg' % (name, index))
        cv2.imwrite(path, image)
        paths.append(path)
    return paths

def inside(box, x0, y0, x1, y1):
    # the found box [ fractions ] holds the drawn text area [ fractions ]
    return box[0] <= x0 and box[1] <= y0 and box[0] + box[2] >= x1 and box[1] + box[3] >= y1

# a fixed logo + ticking clock over changing scenes [ 3 cuts ]
paths = frames('fixed', [(seed, 'br') for seed in (1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3)])
result = grab_overlay(paths, {})
segments = result['segments']
say(len(segments) == 3, 'fixed : three camera scenes [ %d ]' % len(segments))
say(all(s['state'] == 'found' for s in segments), 'fixed : every scene finds the overlay')
text = ((1280 - 185) / 1280.0, (720 - 110) / 720.0, (1280 - 185 + 160) / 1280.0, (720 - 14) / 720.0)
say(all(any(inside(b, *text) for b in s['boxes']) for s in segments),
    'fixed : the box holds logo and clock %s' % segments[0]['boxes'])
say(all(b[0] > 0.6 and b[1] > 0.7 for s in segments for b in s['boxes']),
    'fixed : no box outside the bottom right corner')
say(sum(s['count'] for s in segments) == len(paths) and segments[0]['first'] == 0,
    'fixed : segments cover the list in places')

# one steady scene : furniture and text look alike, no verdict
paths = frames('steady', [(4, 'br')] * 8)
result = grab_overlay(paths, {})
say(all(s['state'] == 'undetermined' and not s['boxes'] for s in result['segments']),
    'steady : one scene is undetermined, no boxes')

# a camera cut where the logo moves from bottom right to bottom left
paths = frames('moved', [(5, 'br')] * 4 + [(6, 'br')] * 4 + [(7, 'bl')] * 4 + [(8, 'bl')] * 4)
result = grab_overlay(paths, {})
segments = result['segments']
say(len(segments) == 4, 'moved : four camera scenes [ %d ]' % len(segments))
early = [b for s in segments[:2] for b in s['boxes']]
late = [b for s in segments[2:] for b in s['boxes']]
say(early and all(b[0] > 0.6 for b in early), 'moved : the first scenes take the bottom right box')
say(late and all(b[0] < 0.4 for b in late), 'moved : the scenes after the move take the bottom left box')

# what the live pass sends after a cut : the rolling list spans both scenes
paths = frames('live', [(12, 'br')] * 5 + [(13, 'br')] * 3)
result = grab_overlay(paths, {})
say([s['state'] for s in result['segments']] == ['found', 'found'],
    'live list across a cut : both scenes find the overlay')
# one camera only : no window crosses a cut
paths = frames('single', [(14, 'br')] * 5)
say(all(s['state'] == 'undetermined' for s in grab_overlay(paths, {})['segments']),
    'one camera scene : undetermined')
# a scene without the overlay while others have it : never 'none'
paths = frames('nomatch', [(15, 'br')] * 4 + [(16, 'br')] * 4 + [(17, None)] * 4)
states = [s['state'] for s in grab_overlay(paths, {})['segments']]
say(states[:2] == ['found', 'found'] and states[2] == 'undetermined',
    'a scene matching no found box : undetermined, not none %s' % states)

# an unreadable frame keeps the list places
paths = frames('gap', [(9, 'br')] * 4 + [(10, 'br')] * 4)
paths.insert(3, os.path.join(tmp, 'missing.jpg'))
result = grab_overlay(paths, {})
say(result['unread'] == 1 and sum(s['count'] for s in result['segments']) == len(paths),
    'gap : an unread frame stays inside its segment')

# crops : a cut away from the box, a cat under it skipped, texture inpainted
image = np.full((600, 1000, 3), 100, np.uint8)
cv2.putText(image, 'kittenz', (810, 570), cv2.FONT_HERSHEY_SIMPLEX, 1.4, (255, 255, 255), 3)
overlay = [[0.8, 0.85, 0.2, 0.15]]
cleared = _clear_overlays(image, [600, 300, 400, 300], [[650, 350, 120, 120]], overlay, 2.0)
x, y, w, h = cleared['rect']
say(cleared['clear'] == 'cut' and (x + w <= 800 or y + h <= 510),
    'crop : a cat away from the logo -> the crop is cut clear %s' % cleared['rect'])
say(x <= 650 and y <= 350 and x + w >= 770 and y + h >= 470, 'crop : the cut keeps the whole cat')
cleared = _clear_overlays(image, [700, 400, 300, 200], [[820, 520, 150, 70]], overlay, 2.0)
say(cleared['clear'] == 'skip' and cleared['part'].size == 0,
    'crop : a cat under the logo -> the crop is skipped')
cleared = _clear_overlays(image, [500, 200, 500, 400], [[560, 260, 260, 270]], overlay, 2.0)
say(cleared['clear'] in ('paint', 'cut') and cleared['part'].size > 0,
    'crop : a logo clipping a cat box edge [ < cat_overlap ] -> painted, not skipped [ %s ]' % cleared['clear'])
say(int(image[520:580, 810:990].max()) == 255, 'crop : the frame itself stays untouched')
texture = rng.randint(20, 220, (600, 1000, 3)).astype(np.uint8)
middle = [[0.45, 0.85, 0.1, 0.15]]
inpaint_calls = []
plain_inpaint = cv2.inpaint
def checked_inpaint(*args):
    inpaint_calls.append(args[3])
    return plain_inpaint(*args)
cv2.inpaint = checked_inpaint
cleared = _clear_overlays(texture, [300, 300, 400, 300], [[320, 450, 120, 140], [560, 450, 120, 140]], middle, 2.0)
cv2.inpaint = plain_inpaint
part = cleared['part']
say(inpaint_calls == [cv2.INPAINT_TELEA], 'crop : cv2.inpaint uses TELEA')
say(cleared['clear'] == 'paint', 'crop : cats on both sides of the box -> inpainted')
say(part is not None and len(np.unique(part[210:300, 150:250].reshape(-1, 3), axis=0)) > 10,
    'crop : inpaint keeps varying pixels, never a flat fill')
small = _clear_overlays(image, [600, 300, 400, 300], [[650, 350, 120, 120]], overlay, 2.0)
_install_overlay_crop({'crop_min_width': 500, 'crop_min_height': 500})
small = _clear_overlays(image, [600, 300, 400, 300], [[650, 350, 120, 120]], overlay, 2.0)
say(small['clear'] == 'paint', 'crop : a cut below the configured usable size is refused')
_install_overlay_crop({})
cleared = _clear_overlays(image, [100, 100, 300, 200], [[150, 150, 100, 100]], overlay, 2.0)
say(cleared['clear'] == 'none' and cleared['part'] is None, 'crop : no box in the crop -> none')

# grab_select with rects given : no model, overlay kept out of crop + sharpness
frame = scene(11)
stamp(frame, 'br', 3)
path = os.path.join(tmp, 'select.jpg')
cv2.imwrite(path, frame)
fractions = [[0.74, 0.82, 0.26, 0.18]]
rect = [[900.0, 500.0, 300.0, 200.0]]
plain = grab_select(path, '/nonexistent', {'rects': rect, 'crop_path': os.path.join(tmp, 'plain.png')})
masked = grab_select(path, '/nonexistent', {'rects': rect, 'overlay': fractions,
                                           'crop_path': os.path.join(tmp, 'masked.png')})
say(plain['detector'] == 'given' and len(plain['cats']) == 1, 'select : rects given skip the detection')
say(masked['clear'] == 'skip' and masked['crop'] is None and plain['clear'] == 'none',
    'select : cat overlap skips the crop [ %s ]' % masked['clear'])
say(masked['sharpness'] < plain['sharpness'],
    'select : the overlay leaves the sharpness mask [ %.1f < %.1f ]' % (masked['sharpness'], plain['sharpness']))
say(len(masked['scene']) == 16, 'select : a 4x4 scene grid')
hand = grab_select(path, '/nonexistent', {'rects': rect, 'overlay': [[0.0, 0.0, 0.1, 0.1]],
                                         'mask': fractions, 'crop_path': os.path.join(tmp, 'hand.png')})
say(abs(hand['sharpness'] - masked['sharpness']) < 1e-6, 'select : a hand mask wins over found boxes')

sample = os.environ.get('OLDSAMPLE')
if sample and os.path.isfile(os.path.join(sample, 'select.index')):
    names = [line.split()[0] for line in open(os.path.join(sample, 'select.index'))
             if line.split()[1:2] == ['kept']]
    found = []
    for name in names:
        for suffix in ('png', 'jpg'):
            if os.path.isfile(os.path.join(sample, name + '.' + suffix)):
                found.append(os.path.join(sample, name + '.' + suffix))
                break
    import time
    started = time.time()
    result = grab_overlay(found, {})
    print('# oldsample : %d frames, %d segments, %.1f s' % (len(found), len(result['segments']), time.time() - started))
    eras = {}
    for s in result['segments']:
        for place in range(s['first'], s['first'] + s['count']):
            era = os.path.basename(found[place]).split('_')[0]
            key = ' '.join(','.join('%.2f' % v for v in b) for b in s['boxes']) or s['state']
            eras.setdefault(era, {}).setdefault(key, 0)
            eras[era][key] += 1
    for era in sorted(eras):
        print('# era %s : %s' % (era, ' .:. '.join('%s x%d' % (k, n) for k, n in sorted(eras[era].items(), key=lambda i: -i[1]))))
DRIVER_END
close $driver;

my $python_out
    = qx{python3 -I "$tmp/driver.py" "$tmp/opencv_source.py" "$tmp" 2>&1};
foreach my $line ( split m|\n|, $python_out ) {
    if    ( $line =~ m{^ok   - (.*)$} ) { ok( TRUE, "python : $1" ) }
    elsif ( $line =~ m{^FAIL - (.*)$} ) { ok( FALSE, "python : $1" ) }
    else                                { say "# $line" }
}
ok( $python_out =~ m{ok   - select : a hand mask},
    'python : the driver ran to its end'
);

## perl : stubs ##
my ( @sent, @replies, @timers, @logs );
$code{'base.cnt_s'} = sub { return ( $ARG[0] // 0 ) == 1 ? '' : 's' };
$code{'base.logs'}
    = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ]; return 1 };
$code{'protocol-7.route-send'} = sub { push @sent, shift; return TRUE };
$code{'base.interval.next'}    = sub { return 144 };
{

    package Fake::Timer;
    sub cancel { $_[0]->{'cancelled'} = 1 }
    sub w      { return $_[0] }
    sub data   { return $_[0]->{'data'} }
}
$code{'event.add_timer'} = sub {
    my $t = bless { %{ shift() } }, 'Fake::Timer';
    push @timers, $t;
    return $t;
};
$code{'base.callback.cmd_reply'} = sub { push @replies, [@ARG] };
$code{'base.reply.mode_text'}
    = sub { return ( $ARG[0]->{'mode'}, $ARG[0]->{'data'} ) };
load_module($ARG) for qw| opencv.grab-select.parse mpv.grab.select.parse_reply
    mpv.grab.select.read_index mpv.grab.select.session_dir
    mpv.grab.select.index_tokens mpv.grab.rank.image_size mpv.grab.rank.area
    mpv.grab.rank.frame mpv.grab.rank.session mpv.grab.render.pick
    mpv.grab.overlay.scene_cut mpv.grab.overlay.track mpv.grab.overlay.request
    mpv.grab.overlay.parse mpv.grab.overlay.finish mpv.grab.overlay.recrop
    mpv.grab.overlay.frame_path mpv.grab.overlay.crop_clear
    mpv.grab.overlay.handler.reply mpv.grab.overlay.handler.recrop
    mpv.grab.overlay.handler.timeout mpv.cmd.grab-overlay mpv.grab.overlay.avoided |;

## opencv.grab-select.parse : overlay= and rects= ##
my $frame  = "$tmp/select.jpg";
my $parsed = $code{'opencv.grab-select.parse'}
    ->("$frame overlay=0.8,0.85,0.2,0.15;0,0.9,0.1,0.1 rects=10,20,30.5,40");
ok( !$parsed->{'error'}
        && $parsed->{'settings'}{'overlay'}[1][3] == 0.1
        && $parsed->{'settings'}{'rects'}[0][2] == 30.5,
    'parse : overlay boxes and rects'
);
$parsed = $code{'opencv.grab-select.parse'}->("$frame overlay=-");
ok( ref $parsed->{'settings'}{'overlay'} eq 'ARRAY'
        && !@{ $parsed->{'settings'}{'overlay'} },
    'parse : overlay=- is checked, none'
);
ok( $code{'opencv.grab-select.parse'}
        ->( "$frame " . "overlay=0.5,0.5,1.5," . "0.1" )->{'error'},
    'parse : a box past the frame is refused'
);
ok( $code{'opencv.grab-select.parse'}->("$frame rects=1,2,3")->{'error'},
    'parse : a rect needs four numbers' );

## parse_reply : clear + scene ##
my $reply
    = $code{'mpv.grab.select.parse_reply'}
    ->(   "size 1280 720\nplain 1\nlift 0\nsharpness "
        . "12.000\ncrop /x/a.cats.png 1,2,3,4\nclear paint\nscene "
        . join( ',', 1 .. 16 )
        . "\ncat 1,2,3,4 0.9 plain\n" );
ok( $reply->{'clear'} eq 'paint' && $reply->{'scene'}[15] == 16,
    'parse_reply : clear and scene lines' );

## overlay.parse ##
my $overlay_text
    = "frames 5 unread 0\nsegment 0 3 found "
    . "0.8000,0.8000,0.2000,0.2000 scene="
    . join( ',', (50) x 16 )
    . "\nsegment 3 2 none - scene="
    . join( ',', (120) x 16 ) . "\n";
my $op = $code{'mpv.grab.overlay.parse'}->($overlay_text);
ok( $op->{'frames'} == 5
        && @{ $op->{'segments'} } == 2
        && $op->{'segments'}[1]{'boxes'} eq '-',
    'overlay.parse : segments with boxes and none'
);
ok( !defined $code{'mpv.grab.overlay.parse'}->('error x'),
    'overlay.parse : junk = undef' );

## scene_cut ##
ok( $code{'mpv.grab.overlay.scene_cut'}->( [ (50) x 16 ], [ (120) x 16 ] ),
    'scene_cut : a large move is a cut' );
ok( !$code{'mpv.grab.overlay.scene_cut'}->( [ (50) x 16 ], [ (60) x 16 ] ),
    'scene_cut : light change is no cut' );

## crop_clear : the safety net ##
my $dir = "$tmp/ovtestone1";
mkdir $dir or die $OS_ERROR;
my %frame = ( 'size' => '1000x600', 'croprect' => '600,300,400,300' );
ok( $code{'mpv.grab.overlay.crop_clear'}->( $dir, {%frame} ),
    'crop_clear : no select.overlay, no token -> allowed'
);
ok( !$code{'mpv.grab.overlay.crop_clear'}
        ->( $dir, { %frame, 'overlay' => '0.8,0.85,0.2,0.15' } ),
    'crop_clear : a crop over the box is refused'
);
ok( $code{'mpv.grab.overlay.crop_clear'}->(
        $dir,
        {   %frame,
            'overlay' => '0.8,0.85,' . '0.2,0.15',
            'clear'   => 'paint'
        }
    ),
    'crop_clear : a painted crop passes'
);
ok( $code{'mpv.grab.overlay.crop_clear'}->(
        $dir,
        {   %frame,
            'croprect' => '600,300,200,300',
            'overlay'  => '0.8,0.85,0.2,0.15'
        }
    ),
    'crop_clear : a crop cut clear passes'
);
ok( $code{'mpv.grab.overlay.crop_clear'}
        ->( $dir, { %frame, 'overlay' => '-' } ),
    'crop_clear : overlay=- passes'
);
open my $touch, '>', "$dir/select.overlay" or die $OS_ERROR;
close $touch;
ok( !$code{'mpv.grab.overlay.crop_clear'}->( $dir, {%frame} ),
    'crop_clear : a dir with boxes and an unchecked frame -> refused'
);

## the mpv.grab-overlay flow : detect, select.overlay, re-crop, index ##
my $sid = 'ovtestone1';
$data{'system'}{'path'}{'zenka-dirs'}{'var_P7'} = $tmp;
$data{'system'}{'zenka'}{'name'}                = '';
$data{'mpv'}{'grab'}{'sessions'}{$sid} = { 'dir' => $dir, 'select' => {} };
my @names = qw| a_1 a_2 a_3 b_1 b_2 |;
open my $index, '>:encoding(UTF-8)', "$dir/select.index" or die $OS_ERROR;
foreach my $name (@names) {
    open my $fh, '>', "$dir/$name.jpg" or die $OS_ERROR;
    close $fh;
    open $fh, '>', "$dir/$name.cats.png" or die $OS_ERROR;
    close $fh;
    print {$index} "$name kept reason=first cats=1 "
        . "sharp=50 crop=$name.cats.png "
        . "vision=9,visible:yes,faces:1,eyes:open,blur:none,pose:sitting "
        . "rects=600,300,200,150 size=1000x600\n";
}
print {$index} "c_1 dropped reason=still cats=1 sharp=40\n";
close $index;
$call = { 'args' => "$sid", 'reply_id' => 'r1' };
my $answer = $code{'mpv.cmd.grab-overlay'}->();
ok( $answer->{'mode'} eq 'deferred'
        && $sent[-1]{'command'} eq 'opencv.grab-overlay',
    'cmd : kept frames go to opencv.grab-overlay'
);
open my $list_fh, '<', "$dir/overlay.list" or die $OS_ERROR;
my @listed = map { chomp; $ARG } <$list_fh>;
close $list_fh;
ok( @listed == 5 && $listed[0] eq "$dir/a_1.jpg",
    'cmd : the list holds the kept jpg frames in order'
);
## a vision token arrives between detection and re-crop : it must stay ##
$code{'mpv.grab.select.index_tokens'}
    ->( $dir, { 'b_2' => { 'vision' => '13,new' } } );
$code{'mpv.grab.overlay.handler.reply'}->(
    {   'mode'   => 'size',
        'data'   => $overlay_text,
        'params' => $sent[-1]{'reply'}{'params'}
    }
);
ok( -s "$dir/select.overlay", 'reply : select.overlay written' );
ok( $data{'mpv'}{'grab'}{'sessions'}{$sid}{'select'}{'overlay'} eq '-',
    'reply : the live session takes the newest scene [ none ]'
);
my $batch = $sent[-1];
ok( $batch->{'command'} eq 'opencv.grab-select-batch',
    'reply : the re-crop goes to grab-select-batch'
);
open $list_fh, '<', "$dir/overlay-recrop.list" or die $OS_ERROR;
my @recrop = <$list_fh>;
close $list_fh;
ok( @recrop == 5
        && $recrop[0]
        =~ m{^\Q$dir\E/a_1\.jpg rects=600,300,200,150 overlay=0\.8000,0\.8000,0\.2000,0\.2000 crop=\Q$dir\E/a_1\.cats\.png lift=0$}
        && $recrop[4] =~ m{ overlay=- },
    'reply : re-crop lines carry rects, boxes, crop path'
);
my $block = sub {
    my ( $name, $clear, $rect ) = @ARG;
    return
          "frame $dir/$name.jpg\nsize 1000 600\nplain 1\nlift 0\nsharpness "
        . "33.000\ncrop $dir/$name.cats.png $rect\nclear $clear\ncat "
        . "600,300,200,150 0.0 plain\n";
};
$code{'mpv.grab.overlay.handler.recrop'}->(
    {   'mode' => 'size',
        'data' => join( "\n",
            $block->( 'a_1', 'cut',   '574,274,226,226' ),
            $block->( 'a_2', 'paint', '574,274,426,326' ),
            $block->( 'a_3', 'cut',   '574,274,226,226' ),
            $block->( 'b_1', 'none',  '574,274,252,202' ),
            "frame $dir/b_2.jpg\nerror cv2 could not decode image\n" ),
        'params' => $batch->{'reply'}{'params'}
    }
);
my $frames = $code{'mpv.grab.select.read_index'}->($dir);
my %by     = map { $ARG->{'name'} => $ARG } @{$frames};
ok( $by{'a_1'}{'clear'} eq 'cut'
        && $by{'a_1'}{'croprect'} eq '574,274,' . '226,226'
        && $by{'a_1'}{'overlay'} eq '0.8000,0.8000,0.2000,0.2000'
        && $by{'a_1'}{'sharp'} eq '33.000',
    'recrop : index tokens crop croprect clear overlay sharp'
);
ok( $by{'b_2'}{'vision'} eq '13,new' && !defined $by{'b_2'}{'croprect'},
    'recrop : a token written in between stays, a failed frame keeps its line'
);
ok( $by{'c_1'}{'verdict'} eq 'dropped', 'recrop : dropped lines untouched' );
my $done = $replies[-1];
ok( $done->[0] eq 'r1'
        && $done->[1]{'mode'} eq 'size'
        && $done->[1]{'data'}
        =~ m{re-crop : 5 frames : clear 1 cut 2 paint 1 skip 0 error 1},
    'cmd : the answer counts the re-crops'
);
ok( $done->[1]{'data'} =~ m{segment a_1 : 3 frames : found : 0\.8000},
    'cmd : the answer lists the segments' );
my @refused;
my $best   = $code{'mpv.grab.rank.session'}->($dir);
my @picked = $code{'mpv.grab.render.pick'}->( $dir, $best, 13, \@refused );
my %picked = map { $ARG->{'name'} => 1 } @picked;
ok( $picked{'a_1'} && $picked{'a_2'} && $picked{'b_1'} && !$picked{'b_2'},
    'render.pick : cut, painted and checked-none crops pass'
);
ok( ( grep { $ARG eq 'b_2' } @refused ),
    'render.pick : the unchecked crop is refused'
);
## the same pass again : nothing left to re-crop ##
@sent = ();
$code{'mpv.cmd.grab-overlay'}->();
$code{'mpv.grab.overlay.handler.reply'}->(
    {   'mode'   => 'size',
        'data'   => $overlay_text,
        'params' => $sent[-1]{'reply'}{'params'}
    }
);
open $list_fh, '<', "$dir/overlay-recrop.list" or die $OS_ERROR;
@recrop = <$list_fh>;
close $list_fh;
ok( $sent[-1]{'command'} eq 'opencv.grab-select-batch'
        && @recrop == 1
        && $recrop[0] =~ m{/b_2\.jpg },
    'cmd : a second pass re-crops only the frame still unchecked'
);
$code{'mpv.grab.overlay.handler.recrop'}->(
    {   'mode'   => 'size',
        'data'   => $block->( 'b_2', 'none', '574,274,252,202' ),
        'params' => $sent[-1]{'reply'}{'params'}
    }
);
ok( $replies[-1][1]{'data'}
        =~ m{re-crop : 1 frame : clear 1 cut 0 paint 0 skip 0 error 0},
    'cmd : the second answer counts one re-crop'
);
@sent = ();
$code{'mpv.cmd.grab-overlay'}->();
$code{'mpv.grab.overlay.handler.reply'}->(
    {   'mode'   => 'size',
        'data'   => $overlay_text,
        'params' => $sent[-1]{'reply'}{'params'}
    }
);
ok( !grep( { $ARG->{'command'} eq 'opencv.grab-select-batch' } @sent )
        && $replies[-1][1]{'data'} =~ m{re-crop : 0 frames\n},
    'cmd : a third pass finds nothing to re-crop'
);
## a timeout answers the command ##
@sent = ();
$code{'mpv.cmd.grab-overlay'}->();
my $timer = $timers[-1];
$code{'mpv.grab.overlay.handler.timeout'}->($timer);
ok( $replies[-1][1]{'mode'} eq 'false'
        && $replies[-1][1]{'data'} =~ m{no opencv answer in time},
    'timeout : the command fails'
);

## live : the pass runs at 5 kept frames, a camera cut starts again ##
@sent = ();
my $live = 'livetest1';
mkdir "$tmp/$live" or die $OS_ERROR;
$data{'mpv'}{'grab'}{'sessions'}{$live}
    = { 'dir' => "$tmp/$live", 'select' => {} };
my $grid = [ (60) x 16 ];
foreach my $index ( 1 .. 4 ) {
    $code{'mpv.grab.overlay.track'}
        ->( $live, { 'scene' => $grid }, "$tmp/$live/f$index.png" );
}
ok( !@sent, 'live : no pass before 5 kept frames' );
$code{'mpv.grab.overlay.track'}
    ->( $live, { 'scene' => $grid }, "$tmp/$live/f5.png" );
ok( @sent == 1 && $sent[0]{'command'} eq 'opencv.grab-overlay',
    'live : the pass at 5 kept frames' );
$code{'mpv.grab.overlay.track'}
    ->( $live, { 'scene' => $grid }, "$tmp/$live/f6.png" )
    for 1 .. 9;
ok( @sent == 1, 'live : no second pass while one runs' );
my $pass_state
    = $data{'mpv'}{'grab'}{'sessions'}{$live}{'select'}{'overlay_pass'};
delete $pass_state->{'busy'};
my $other = [ (160) x 16 ];
$code{'mpv.grab.overlay.track'}->( $live, { 'scene' => $other }, undef );
ok( !$pass_state->{'cuts'}, 'live : one moved grab is no cut yet' );
$code{'mpv.grab.overlay.track'}->( $live, { 'scene' => $other }, undef );
ok( $pass_state->{'cuts'} == 1 && @{ $pass_state->{'paths'} } == 14,
    'live : two moved grabs = a camera cut, the list keeps rolling'
);
@sent = ();
$code{'mpv.grab.overlay.track'}
    ->( $live, { 'scene' => $other }, "$tmp/$live/g$ARG.png" )
    for 1 .. 3;
ok( @sent == 1, 'live : a new pass after 3 kept frames of the new scene' );
open $list_fh, '<', "$tmp/$live/overlay.list" or die $OS_ERROR;
@listed = map { chomp; $ARG } <$list_fh>;
close $list_fh;
ok( @listed == 17
        && $listed[0]  =~ m{/f1\.png$}
        && $listed[-1] =~ m{/g3\.png$},
    'live : the pass after a cut spans both '
        . 'scenes [ the window crosses the cut ]'
);

## a hand mask : the re-crop keeps it, the token records mask + boxes ##
my $masked = 'masktest1';
my $mdir   = "$tmp/$masked";
mkdir $mdir or die $OS_ERROR;
$data{'mpv'}{'grab'}{'sessions'}{$masked}
    = { 'dir' => $mdir, 'select' => { 'mask' => '0,0.78,0.22,0.22' } };
open $index, '>:encoding(UTF-8)', "$mdir/select.index" or die $OS_ERROR;
foreach my $name (qw| m_1 m_2 m_3 |) {
    open my $fh, '>', "$mdir/$name.png" or die $OS_ERROR;
    close $fh;
    print {$index} "$name kept reason=first cats=1 sharp=50 "
        . "crop=$name.cats.png rects=600,300,200,150 "
        . "size=1000x600\n";
}
close $index;
@sent = ();
$call = { 'args' => $masked, 'reply_id' => 'r9' };
$code{'mpv.cmd.grab-overlay'}->();
$code{'mpv.grab.overlay.handler.reply'}->(
    {   'mode' => 'size',
        'data' => "frames 3 unread 0\nsegment 0 3 found "
            . "0.8000,0.8000,0.2000,0.2000 scene="
            . join( ',', (50) x 16 ) . "\n",
        'params' => $sent[-1]{'reply'}{'params'}
    }
);
open $list_fh, '<', "$mdir/overlay-recrop.list" or die $OS_ERROR;
@recrop = <$list_fh>;
close $list_fh;
ok( @recrop == 3
        && $recrop[0]
        =~ m{ overlay=0\.8000,0\.8000,0\.2000,0\.2000 mask=0,0\.78,0\.22,0\.22 },
    'mask : the re-crop keeps the hand mask'
);
$code{'mpv.grab.overlay.handler.recrop'}->(
    {   'mode' => 'size',
        'data' => "frame $mdir/m_1.png\nsize 1000 600\nplain 1\nlift "
            . "0\nsharpness 9.000\ncrop $mdir/m_1.cats.png "
            . "300,200,400,300\nclear cut\ncat 600,300,200,150 0.0 "
            . "plain\n\nframe $mdir/m_2.png\nsize 1000 600\nplain "
            . "1\nlift 0\nsharpness 9.000\nclear skip\ncat "
            . "600,300,200,150 0.0 plain\n",
        'params' => $sent[-1]{'reply'}{'params'}
    }
);
my ($m1)
    = grep { $ARG->{'name'} eq 'm_1' }
    @{ $code{'mpv.grab.select.read_index'}->($mdir) };
ok( $m1->{'overlay'} eq '0,0.78,0.22,0.22;0.8000,0.8000,0.2000,0.2000',
    'mask : the overlay token records the mask and the found boxes'
);
my ($m2)
    = grep { $ARG->{'name'} eq 'm_2' }
    @{ $code{'mpv.grab.select.read_index'}->($mdir) };
ok( $m2->{'reason'} eq 'overlay-cat' && $m2->{'clear'} eq 'skip',
    'recrop : cat overlap leaves the frame out of kept crops [ '
        . join( ',',
        map { "$ARG=" . ( $m2->{$ARG} // '-' ) }
            qw| verdict reason clear crop croprect | )
        . ' ]'
);
ok( $code{'mpv.grab.overlay.avoided'}->( '0,0.8,0.2,' . '0.2', '-' ) eq
        '0,0.8,0.2,0.2'
        && $code{'mpv.grab.overlay.avoided'}->( undef, '-' ) eq '-'
        && !defined $code{'mpv.grab.overlay.avoided'}->( undef, undef ),
    'avoided : mask alone, checked none, nothing'
);

say "# $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,,.,,.,,.,.,...,.,,,,..,.,.,,,.,.,.,.,.,.,.,..,,...,...,,..,..,,.,,,,.,,..,,
#DWNZUTLUBKLZG3ZLDNA2F6WOFKCA3X4M647QG5SIPBGJ6JX57KYP65SEJKVQ6ORWGINN362M66OTS
#\\\|7N5HQ3IVL6KXNA4SEOKOF7KZGWO5VDW6UADIQSMIH35RPESBV6Q \ / AMOS7 \ YOURUM ::
#\[7]VPQ372HWN25SOFBXKCI7P23GZDKXWOFQ64EPNCQB67RUJRMXHWBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
