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

## brief 90a : affine inverse-depth ransac, vanishing pose, ground          ##
## homography and native records. external zenki and timers are stubs.      ##
## python synthetic planes need no onnx model. OLDSAMPLE=<copy> adds a real ##
## model pass                                                               ##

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
import os, sys, time
exec(open(sys.argv[1]).read())
tmp = sys.argv[2]


def say(cond, name):
    print(('ok   - ' if cond else 'FAIL - ') + name)


def synthetic_plane(width=640, height=400, focal=520.0, pitch=34.0, roll=-8.0):
    p, r = math.radians(pitch), math.radians(roll)
    normal = np.asarray([math.sin(r) * math.cos(p),
                         math.cos(r) * math.cos(p), math.sin(p)])
    yy, xx = np.mgrid[0:height, 0:width]
    rays = np.stack(((xx - (width - 1) / 2.0) / focal,
                     (yy - (height - 1) / 2.0) / focal,
                     np.ones((height, width))), axis=-1)
    depth = rays.dot(normal)
    return depth, normal


width, height, focal = 640, 400, 520.0
depth, normal = synthetic_plane(width, height, focal)
rng = np.random.RandomState(90)
depth_scale, depth_shift = 2.7, 0.42
noisy = (depth + rng.normal(0.0, 0.0015, depth.shape) - depth_shift) / depth_scale
cat = [220, 210, 170, 150]
noisy[210:360, 220:390] = (5.0 + rng.rand(150, 170) - depth_shift) / depth_scale
outliers = rng.rand(height, width) < 0.08
noisy[outliers] *= 8.0
image = np.full((height, width, 3), 90, np.uint8)
settings = {'work_width': width, 'ransac_iterations': 256, 'seed': 90}
fit = _ground_from_depth(image, noisy, [cat], settings,
                         os.path.join(tmp, 'synthetic-grid.jpg'), focal=focal,
                         vanishing_normal=normal)
pitch_error = abs(fit['pitch'] - 34.0)
roll_error = abs(fit['roll'] + 8.0)
fov_error = abs(fit['fov'] - math.degrees(2.0 * math.atan(width / (2.0 * focal))))
say(fit['status'] == 'ok',
    'synthetic : affine inverse-depth plane accepted [ scale 2.7 shift 0.42 ]')
say(pitch_error < 0.25 and roll_error < 0.25,
    'synthetic : pitch error %.6f deg roll error %.6f deg' % (pitch_error, roll_error))
say(fov_error < 0.02, 'synthetic : fov error %.6f deg' % fov_error)
say(fit['height'] == 1.0, 'synthetic : camera height is one relative unit')

axis_x = np.cross(np.asarray([0.0, 0.0, 1.0]), normal)
axis_x /= np.linalg.norm(axis_x)
axis_y = np.cross(normal, axis_x)
camera = np.asarray([[focal, 0.0, (width - 1) / 2.0],
                     [0.0, focal, (height - 1) / 2.0], [0.0, 0.0, 1.0]])
true_h = np.vstack((axis_x, axis_y, normal)).dot(np.linalg.inv(camera))
estimated_inverse = np.linalg.inv(np.asarray(fit['homography']))
points = np.asarray([[80, 300, 1], [320, 320, 1], [560, 360, 1],
                     [100, 390, 1], [500, 260, 1]], dtype=float)
ground = points.dot(true_h.T)
ground = ground[:, :2] / ground[:, 2:3]
reprojected = np.column_stack((ground, np.ones(len(ground)))).dot(estimated_inverse.T)
reprojected = reprojected[:, :2] / reprojected[:, 2:3]
errors = np.linalg.norm(reprojected - points[:, :2], axis=1)
say(float(errors.max()) < 2.0,
    'synthetic : homography max reprojection error %.6f px mean %.6f px' %
    (float(errors.max()), float(errors.mean())))
print('# synthetic metrics : pitch %.6f roll %.6f fov %.6f max_px %.6f mean_px %.6f' %
      (pitch_error, roll_error, fov_error, float(errors.max()), float(errors.mean())))

clean = _ground_from_depth(image, depth, [], settings,
                           os.path.join(tmp, 'synthetic-clean.jpg'), focal=focal,
                           vanishing_normal=normal)
scaled = _ground_from_depth(cv2.resize(image, (width * 2, height * 2)),
                            cv2.resize(depth, (width * 2, height * 2)), [], settings,
                            os.path.join(tmp, 'synthetic-scaled.jpg'), focal=focal,
                            vanishing_normal=normal)
original_point = np.asarray([640.0, 640.0, 1.0])
work_point = np.asarray([320.0, 320.0, 1.0])
full_ground = np.asarray(scaled['homography']).dot(original_point)
work_ground = np.asarray(clean['homography']).dot(work_point)
full_ground = full_ground[:2] / full_ground[2]
work_ground = work_ground[:2] / work_ground[2]
scale_error = float(np.linalg.norm(full_ground - work_ground))
say(scale_error < 0.01,
    'homography : original-frame pixels preserved at 2x [ error %.6f ]' % scale_error)

without_mask = _ground_from_depth(image, noisy, [], settings,
                                  os.path.join(tmp, 'synthetic-no-mask.jpg'), focal=focal,
                                  vanishing_normal=normal)
say(fit['samples'] < without_mask['samples'],
    'mask : cat rect samples stay out of the plane fit')
inset_masked = _ground_from_depth(image, noisy, [], settings,
                                 os.path.join(tmp, 'synthetic-inset-mask.jpg'),
                                 focal=focal, vanishing_normal=normal,
                                 insets=[[0.65, 0.55, 0.3, 0.35]])
say(inset_masked['samples'] < without_mask['samples'],
    'mask : inset samples stay out of the plane fit like cats')
say(os.path.getsize(os.path.join(tmp, 'synthetic-grid.jpg')) > 1000,
    'debug : fitted floor grid image written')
fallback = _ground_from_depth(image, noisy, [cat], settings,
                              os.path.join(tmp, 'synthetic-fallback.jpg'), focal=focal)
say(fallback['status'] == 'low-confidence' and abs(fallback['pitch'] - 32.0) < 0.001 and
    abs(fallback['roll'] + 8.0) < 0.25,
    'fallback : affine roll with explicit pitch prior stays low-confidence')
flat = _ground_from_depth(image, np.ones_like(depth), [], settings,
                          os.path.join(tmp, 'synthetic-flat.jpg'), focal=focal,
                          vanishing_normal=normal)
say(flat['status'] == 'unfit' and flat['confidence'] == 0.0 and
    os.path.isfile(os.path.join(tmp, 'synthetic-flat.jpg')),
    'debug : an unfit plane is stored with its own image')

vp_image = np.full((height, width, 3), 30, np.uint8)
turn = math.radians(28.0)
directions = [math.cos(turn) * axis_x + math.sin(turn) * axis_y,
              -math.sin(turn) * axis_x + math.cos(turn) * axis_y]
for direction, offset in zip(directions, (0, 170)):
    vp_point = np.asarray([focal * direction[0] + direction[2] * (width - 1) / 2.0,
                           focal * direction[1] + direction[2] * (height - 1) / 2.0])
    vp_point /= direction[2]
    for index in range(9):
        start = np.asarray([25.0 + index * 72, 55.0 + ((index * 43 + offset) % 300)])
        end = start + (vp_point - start) * 0.4
        cv2.line(vp_image, tuple(start.astype(int)), tuple(end.astype(int)),
                 (230, 230, 230), 2, cv2.LINE_AA)
vp_image = cv2.imdecode(cv2.imencode('.jpg', vp_image)[1], cv2.IMREAD_COLOR)
vp = _vanishing_focal(vp_image, 0.85 * math.hypot(width, height))
vp_error = abs(vp['candidate'] - focal) / focal if vp['candidate'] else 100.0
vp_angle = math.degrees(math.acos(np.clip(np.dot(normal, vp['normal']), -1.0, 1.0))) \
    if vp['normal'] is not None else 100.0
say(vp['source'] == 'vanishing' and vp_error < 0.08 and vp_angle < 1.0,
    'vanishing : focal %.3f against %.3f angle %.3f deg [ pairs %d lines %d ]' %
    (vp['candidate'] or 0.0, focal, vp_angle, vp['pairs'], vp['lines']))

paths = []
for index in range(6):
    level = 45 if index < 3 else 205
    frame = np.full((height, width, 3), level, np.uint8)
    path = os.path.join(tmp, 'segment-%d.jpg' % index)
    cv2.imwrite(path, frame)
    paths.append({'path': path, 'rects': [cat]})
depth_calls = []
def stub_depth(frame, model_dir):
    depth_calls.append(frame.shape)
    return (depth - depth_shift) / depth_scale
def stub_vanishing(frame, initial_focal):
    return {'focal': focal, 'candidate': focal, 'pairs': 9, 'lines': 34,
            'source': 'vanishing', 'normal': normal}
plain_depth = _depth_anything
plain_vanishing = _vanishing_focal
with open(os.path.join(tmp, 'select.overlay'), 'w', encoding='utf-8') as record:
    record.write('segment-1 6 undetermined - '
                 'inset=kind:inset,state:black,rect:0.65,0.55,0.3,0.35\n')
records = _ground_inset_records(tmp, paths)
say(len(records) == 1 and records[0]['kind'] == 'inset' and
    records[0]['state'] == 'black' and records[0]['first'] == 1,
    'ground record : per-scene inset kind state rect and list place read')
_depth_anything = stub_depth
_vanishing_focal = stub_vanishing
segmented = grab_ground(paths, '/unused', {'output_dir': tmp, 'work_width': width,
                                           'ransac_iterations': 96})
_depth_anything = plain_depth
_vanishing_focal = plain_vanishing
say(len(segmented['segments']) == 2 and len(depth_calls) == 2,
    'segments : one depth calibration per scene cut, not per frame')
say(all(item['status'] == 'ok' and os.path.isfile(item['debug'])
        for item in segmented['segments']),
    'segments : every camera segment has a pose and debug image')

sample = os.environ.get('OLDSAMPLE')
model_dir = os.environ.get('DEPTH_MODEL_DIR')
if sample and model_dir:
    frames = []
    for line in open(os.path.join(sample, 'ground.list')):
        path, rect_text = line.strip().split(' rects=', 1)
        rects = [] if rect_text == '-' else [
            [float(value) for value in rect.split(',')] for rect in rect_text.split(';')]
        frames.append({'path': path, 'rects': rects})
    started = time.time()
    real = grab_ground(frames, model_dir, {'output_dir': sample, 'work_width': 480})
    print('# oldsample : %d segments in %.1f s' % (len(real['segments']), time.time() - started))
    for item in real['segments']:
        print('# real segment %d %d %s %s conf=%.4f pitch=%s roll=%s fov=%s vp=%s pairs=%d inliers=%d samples=%d rms=%s debug=%s reason=%s' %
              (item['first'], item['count'], item['status'], item['frame'], item['confidence'],
               item['pitch'], item['roll'], item['fov'], item['focal_source'], item['vp_pairs'],
               item['inliers'], item['samples'], item['residual'], item['debug'], item['reason']))
DRIVER_END
close $driver;
my $python_out
    = qx{python3 -I "$tmp/driver.py" "$tmp/opencv_source.py" "$tmp" 2>&1};
foreach my $line ( split m|\n|, $python_out ) {
    if    ( $line =~ m{^ok   - (.*)$} ) { ok( TRUE, "python : $1" ) }
    elsif ( $line =~ m{^FAIL - (.*)$} ) { ok( FALSE, "python : $1" ) }
    else                                { say "# $line" }
}
ok( $python_out =~ m{segments : every camera segment},
    'python : the synthetic driver ran to its end'
);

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
    my $timer = bless { %{ shift() } }, 'Fake::Timer';
    push @timers, $timer;
    return $timer;
};
$code{'base.callback.cmd_reply'} = sub { push @replies, [@ARG] };
$code{'base.reply.mode_text'}
    = sub { return ( $ARG[0]->{'mode'}, $ARG[0]->{'data'} ) };
$code{'chk-sum.bmw.L13-str'} = sub {
    my $sum = 0;
    $sum = ( 33 * $sum + $ARG ) % 10000019 foreach unpack 'C*', $ARG[0] // '';
    return "BMW$sum";
};
load_module($ARG) for qw| base.format.inline-nested.encode
    base.format.inline-nested.decode mpv.grab.select.read_index
    mpv.grab.overlay.frame_path mpv.grab.select.session_dir
    mpv.grab.ground.parse mpv.grab.ground.record
    mpv.grab.ground.handler.reply mpv.grab.ground.handler.timeout
    mpv.cmd.grab-ground |;
$code{'format.inline-nested.encode'}
    = $code{'base.format.inline-nested.encode'};
$code{'format.inline-nested.decode'}
    = $code{'base.format.inline-nested.decode'};

my $sid = 'ground01';
my $dir = "$tmp/$sid";
mkdir $dir or die $OS_ERROR;
$data{'system'}{'path'}{'zenka-dirs'}{'var_P7'} = $tmp;
$data{'system'}{'zenka'}{'name'}                = '';
$data{'mpv'}{'grab'}{'sessions'}{$sid}          = { 'dir' => $dir };
open my $index, '>:encoding(UTF-8)', "$dir/select.index" or die $OS_ERROR;
foreach my $name (qw| one two |) {
    open my $frame, '>', "$dir/$name.jpg" or die $OS_ERROR;
    close $frame;
    print {$index} "$name kept reason=first rects=10,20,30,40 size=640x400\n";
}
close $index;
$call = { 'args' => $sid, 'reply_id' => 'reply-ground' };
my $answer = $code{'mpv.cmd.grab-ground'}->();
ok( $answer->{'mode'} eq 'deferred'
        && $sent[-1]{'command'} eq 'opencv.grab-ground',
    'command : kept frames go to opencv.grab-ground'
);
open my $list, '<', "$dir/ground.list" or die $OS_ERROR;
my @listed = <$list>;
close $list;
ok( @listed == 2 && $listed[0] =~ m{rects=10,20,30,40},
    'command : list preserves frames and cat rects'
);
my $reply_text = <<'REPLY_END';
frames 2 unread 0
segment 0 1 status=ok confidence=0.813200 pitch=34.000000 roll=-8.000000 fov=63.200000 height=1 homography=1e-3,0,0,0,1,0,0,0,1 vp_focal=520 vp_pairs=8 inliers=900 samples=1200 residual=0.012 focal_source=vanishing debug=/tmp/one.jpg frame=one.jpg reason=-
segment 1 1 status=low-confidence confidence=0.220000 pitch=20.000000 roll=1.000000 fov=65.000000 height=1 homography=1,0,0,0,1,0,0,0,1 vp_focal=- vp_pairs=0 inliers=100 samples=1200 residual=0.090 focal_source=default debug=/tmp/two.jpg frame=two.jpg reason=weak_floor_support
REPLY_END
my $parsed = $code{'mpv.grab.ground.parse'}->($reply_text);
ok( @{ $parsed->{'segments'} } == 2
        && $parsed->{'segments'}[0]{'homography'}[0] == 0.001
        && $parsed->{'segments'}[0]{'homography'}[8] == 1
        && $parsed->{'segments'}[1]{'reason'} eq 'weak floor support',
    'parse : pose matrix and explicit low confidence'
);
$code{'mpv.grab.ground.handler.reply'}->(
    {   'mode'   => 'size',
        'data'   => $reply_text,
        'params' => $sent[-1]{'reply'}{'params'}
    }
);
ok( -s "$dir/ground.p7", 'record : native ground.p7 written' );
open my $record_fh, '<:encoding(UTF-8)', "$dir/ground.p7" or die $OS_ERROR;
my $record_text = do { local $INPUT_RECORD_SEPARATOR = undef; <$record_fh> };
close $record_fh;
ok( $record_text        =~ m{state\.bmw}
        && $record_text =~ m{segment\.000000\.pitch}
        && $record_text !~ m{[\{\}]},
    'record : inline-nested fields and BMW integrity entry'
);
my $loaded = $code{'mpv.grab.ground.record'}->( $dir, qw| load | );
ok( @$loaded == 2
        && $loaded->[0]{'roll'} == -8
        && $loaded->[1]{'status'} eq 'low-confidence',
    'record : round trip keeps numeric pose and low-confidence state'
);
ok( $replies[-1][1]{'data'} =~ m{segment one : 1 frames : ok}
        && $replies[-1][1]{'data'}
        =~ m{segment two : 1 frames : low-confidence},
    'command : one output line per segment, low confidence visible'
);
$record_text =~ s{(segment\.000000\.pitch\s+:\s+)\S+}{$1 . 35}e;
open $record_fh, '>:encoding(UTF-8)', "$dir/ground.p7" or die $OS_ERROR;
print {$record_fh} $record_text;
close $record_fh;
my $tampered = $code{'mpv.grab.ground.record'}->( $dir, qw| load | );
ok( @$tampered == 0, 'record : checksum mismatch refuses the calibration' );

@sent = ();
$code{'mpv.cmd.grab-ground'}->();
$code{'mpv.grab.ground.handler.timeout'}->( $timers[-1] );
ok( $replies[-1][1]{'mode'} eq 'false'
        && $replies[-1][1]{'data'} =~ m{no opencv answer in time},
    'timeout : waiting command receives a failure'
);
ok( !defined $code{'mpv.grab.ground.parse'}->('not a ground reply'),
    'parse : malformed answer refused' );

say "# $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,,,,.,,,.,,,...,,,.,,,.,...,...,,..,.,.,,,.,..,,...,...,,,,,,..,...,,.,,,..,
#6CFXZMNBWM72SUGUT6CUP2FDCLOTNQU3Q6JZ5OKFUZ5VX65WD6EEEXPYTSNBKCZ43WIEBEEA34P7Y
#\\\|YVEEXDOUM2MVRAX7ZDSFCIVYDA6VOLHHLAO542HIB2I4KGTNO7F \ / AMOS7 \ YOURUM ::
#\[7]3O2E5Q5BNW2ZHD55E7X5SPPFZUJEIOQCJ5FQZ7VUMQS7MFAT4IDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
