#!/usr/bin/perl
## [:< ##
## synthetic crop circle normalization and asynchronous dispatch tests ##

use v5.32;
use strict;
use warnings;
use English    qw| -no_match_vars |;
use open       qw| :encoding(UTF-8) |;
use Cwd        qw| abs_path |;
use File::Path qw| make_path |;
use File::Temp qw| tempdir |;
use FindBin    qw| $Bin |;
use constant { TRUE => 5, FALSE => 0 };
use lib "$Bin/../../../data/lib-path/pm";

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data );
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @_;
    if ($condition) {
        $pass++;
        print "ok     - $label\n";
    } else {
        $fail++;
        print "NOT OK - $label\n";
    }
}

sub load_module {
    my $name = shift;
    my $path = "$root/src/$name";
    open my $fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR";
    my $source = do { local $RS = undef; <$fh> };
    close $fh;
    $source =~ s{\n#[^\n]*\z}{\n} while $source =~ m{\n#[,\[\\|:][^\n]*\z};
    my @parts = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $source, -1;
    for ( my $index = 0; $index < @parts; $index += 2 ) {
        $parts[$index]
            =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
        $parts[$index]
            =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
        $parts[$index] =~ s{<([a-z][-\w.]*)>}{
            my @keys = split m|\.|, $1;
            chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
        }ge;
    }
    my $cref
        = eval "sub {\n# line 1 \"$name\"\n" . join( '', @parts ) . "\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
}

load_module($_) for qw|
    base.format.inline-nested.encode
    base.format.inline-nested.decode
    base.reply.mode_text
    ref-search.record
    ref-search.crop-circle.answer
    ref-search.crop-circle.normalize
    ref-search.crop-circle.handler.normalize
    ref-search.crop-circle.handler.vision
    ref-search.cmd.crop-normalize
    ref-search.cmd.crop-circles
    ref-search.cmd.crop-groups
    opencv.crop-circle.normalize
    opencv.cmd.crop-normalize
    |;
$code{'format.inline-nested.encode'}
    = $code{ 'base.format.inli' . 'ne-nested.encode' };
$code{'format.inline-nested.decode'}
    = $code{ 'base.format.inli' . 'ne-nested.decode' };

$code{'file.make_path'} = sub {
    my $path = shift;
    make_path($path);
    return $path;
};
$code{'file.write'} = sub {
    my ( $path, $content ) = @_;
    open my $fh, '>:encoding(UTF-8)', $path or return FALSE;
    print {$fh} $content // '';
    return close($fh) ? TRUE : FALSE;
};
$code{'base.log'}  = sub { return TRUE };
$code{'base.logs'} = sub { return TRUE };

my $scratch = tempdir(
    'protocol-7-crop-circle-test-XXXXXX',
    TMPDIR  => 1,
    CLEANUP => 1
);
my $sum = 'A' x 77;
$data{'opencv'}{'crop_circle_pool'}     = $scratch;
$data{'ref-search'}{'crop_circle_pool'} = $scratch;
$data{'system'}{'amos-zenka-user'}      = 'nobody';
open my $source, '>:raw', "$scratch/$sum.img" or die $OS_ERROR;
print {$source} 'synthetic source';
close $source;
$code{'chk-sum.bmw.filesum'}  = sub { return $sum };
$code{'opencv.python.ensure'} = sub { return TRUE };

{

    package Inline::Python;

    sub py_call_function {
        $main::python_calls++;
        my ( undef, undef, undef, $output ) = @_;
        for my $name (qw| normal.png lines.png |) {
            open my $fh, '>:raw', "$output/$name" or die $main::OS_ERROR;
            print {$fh} 'stub png';
            close $fh;
        }
        return {
            'boundary'      => 'fit',
            'center_x'      => 320,
            'center_y'      => 300,
            'axis_major'    => 400,
            'axis_minor'    => 250,
            'angle'         => 23,
            'perspective'   => 'ellipse',
            'fit_error'     => 0.04,
            'line_coverage' => 8.5,
            'spurs_removed' => 4,
            'gaps_bridged'  => 1,
            'stubs_removed' => 1,
            'descriptor'    => {
                'radial'     => [ 0.25, 0.5, 0.25 ],
                'rings'      => 2,
                'arms'       => 6,
                'symmetry'   => 6,
                'handedness' => 'clockwise',
                'spiral'     => -0.2
            },
            'cells' => [ (0) x 160, 13, 26, 27, 40, 52, 1000, 7, 8, 9 ]
        };
    }
}

my $reply = $code{'opencv.cmd.crop-normalize'}->( { 'args' => $sum } );
ok( $reply->{'mode'} eq 'size' && $main::python_calls == 1,
    'the opencv wrapper calls the shared inline python worker'
);
my $record;
open my $record_fh, '<:encoding(UTF-8)', "$scratch/normal/$sum/normal.p7"
    or die $OS_ERROR;
$record = do { local $RS = undef; <$record_fh> };
close $record_fh;
my $pairs  = $code{'base.format.inline-nested.decode'}->($record);
my %values = map { $ARG->[0] => $ARG->[1] } @$pairs;
ok( $values{'status'} eq 'normalized'
        && $values{'boundary'} eq 'fit'
        && $values{'ellipse-major'} == 400
        && $values{'ellipse-minor'} == 250
        && $values{'ellipse-angle'} == 23
        && $values{'perspective'} eq 'ellipse'
        && $values{'fit-error'} == 0.04
        && $values{'line-coverage'} == 8.5
        && $values{'source-checksum'} eq $sum,
    'the native record has boundary ellipse '
        . 'coverage and source checksum fields'
);
require AMOS7::Assert::Truth;
my @stub_cells = ( 13, 26, 27, 40, 52, 1000, 7, 8, 9 );
my $stub_true
    = grep { scalar AMOS7::Assert::Truth::is_true($ARG) } @stub_cells;
my $stub_whole
    = scalar AMOS7::Assert::Truth::is_true( join ' ', (0) x 160, @stub_cells )
    ? 'true'
    : 'false';
ok( $values{'design-radial'} eq '0.25 0.5 0.25'
        && $values{'design-rings'} == 2
        && $values{'design-arms'} == 6
        && $values{'design-symmetry'} == 6
        && $values{'design-handedness'} eq 'clockwise'
        && $values{'spurs-removed'} == 4
        && $values{'gaps-bridged'} == 1
        && $values{'stubs-removed'} == 1,
    'the native record stores the design descriptor and polish counts'
);
ok( $values{'harmonic-grid'} == 13
        && $values{'harmonic-occupied'} == 9
        && $values{'harmonic-true'} == $stub_true
        && $values{'harmonic-whole'} eq $stub_whole
        && $values{'status'} eq 'normalized',
    'harmonic cell truth is stored as an observation, never a filter'
);
ok( -f "$scratch/normal/$sum/normal.png"
        && -f "$scratch/normal/$sum/lines.png",
    'colour and one-channel line outputs have their required names'
);

my @routes;
$code{'protocol-7.route-send'} = sub {
    push @routes, shift;
    return TRUE;
};
ok( $code{'ref-search.crop-circle.normalize'}->($sum)
        && @routes == 1
        && $routes[0]{'command'} eq 'opencv.crop-normalize'
        && $routes[0]{'reply'}{'handler'} eq
        'ref-search.crop-circle.handler.normalize'
        && $main::python_calls == 1,
    'ref-search dispatches asynchronously without entering python'
);
my $queued = $code{'ref-search.cmd.crop-normalize'}->( { 'args' => 'all' } );
ok( $queued->{'mode'} eq 'size' && $queued->{'data'} =~ m|queued : 1|,
    'the all command enumerates accepted pool images' );

my $accept_sum = 'B' x 77;
$code{'chk-sum.bmw.filesum'} = sub { return $accept_sum };
open my $vision_source, '>:raw', "$scratch/incoming.img" or die $OS_ERROR;
print {$vision_source} 'accepted bytes';
close $vision_source;
my $state = {
    'id'           => 'accept-test',
    'vision_queue' => [
        {   'path'     => "$scratch/incoming.img",
            'bmw384'   => $accept_sum,
            'provider' => 'test'
        }
    ],
    'crop_stats' => {},
    'delivered'  => []
};
$data{'ref-search'}{'jobs'}{'accept-test'} = $state;
$code{'ref-search.crop-circle.vision.next'} = sub { return TRUE };
$code{'ref-search.crop-circle.handler.vision'}->(
    {   'cmd'       => 'TRUE',
        'call_args' => { 'args' => 'yes concentric aerial geometry' },
        'params'    => { 'id'   => 'accept-test', 'index' => 0 }
    }
);
ok( @routes == 2
        && $routes[-1]{'call_args'}{'args'} eq $accept_sum
        && $main::python_calls == 1
        && -f "$scratch/$accept_sum.img",
    'acceptance immediately queues normalization and never blocks on python'
);

open my $init_fh, '<:encoding(UTF-8)', "$root/src/opencv.init_code"
    or die $OS_ERROR;
my $init = do { local $RS = undef; <$init_fh> };
close $init_fh;
my ($python)
    = $init
    =~ m|<opencv\.python\.source> = <<'PYTHON_END';\n(.*?)\nPYTHON_END|s;
die 'opencv python source not found' if not defined $python;
my $worker = "$scratch/normalize-test.py";
open my $worker_fh, '>:encoding(UTF-8)', $worker or die $OS_ERROR;
print {$worker_fh} $python . "\n" . <<'PY_TEST';
import sys
import cv2
import numpy as np

out = sys.argv[1]
rng = np.random.RandomState(13)
image = rng.normal(112, 9, (900, 900, 3)).clip(0, 255).astype(np.uint8)
center = (450, 450)
ring_mask = np.zeros((900, 900), dtype=np.uint8)
cv2.circle(ring_mask, center, 250, 255, 9)
for radius in (250, 175, 90):
    cv2.circle(image, center, radius, (225, 225, 205), 9)
for angle in range(0, 360, 45):
    theta = math.radians(angle)
    end = (round(450 + 245 * math.cos(theta)),
           round(450 + 245 * math.sin(theta)))
    cv2.line(image, center, end, (210, 215, 195), 6)
squash = np.asarray([[1.0, 0.0, 0.0], [0.0, 0.58, 189.0]], dtype=np.float32)
image = cv2.warpAffine(image, squash, (900, 900))
rotate = cv2.getRotationMatrix2D(center, 23.0, 1.0)
image = cv2.warpAffine(image, rotate, (900, 900))
image += rng.normal(0, 3, image.shape).astype(np.int16).clip(0, 255).astype(np.uint8)
source = out + '/synthetic.png'
cv2.imwrite(source, image)
result = crop_circle_normalize(source, out + '/fit')
normal = cv2.imread(out + '/fit/normal.png', cv2.IMREAD_COLOR)
lines = cv2.imread(out + '/fit/lines.png', cv2.IMREAD_UNCHANGED)
ring_observed = cv2.warpAffine(ring_mask, squash, (900, 900))
ring_observed = cv2.warpAffine(ring_observed, rotate, (900, 900))
ring_coordinates = cv2.findNonZero(ring_observed).reshape(-1, 2).astype(np.float32)
ring_mapped = cv2.transform(ring_coordinates.reshape(1, -1, 2),
                            np.asarray(result['matrix'], dtype=np.float32))
ring_ellipse = cv2.fitEllipse(ring_mapped.reshape(-1, 1, 2))
ratio = max(ring_ellipse[1]) / min(ring_ellipse[1])
blank = np.full((480, 640, 3), 127, dtype=np.uint8)
cv2.imwrite(out + '/blank.png', blank)
guessed = crop_circle_normalize(out + '/blank.png', out + '/blank')

spiral_mask = np.zeros((900, 900), dtype=np.uint8)
theta = np.linspace(0.0, math.pi * 6.0, 1500)
radius = 18.0 + 18.0 * theta
spiral_points = np.rint(np.column_stack((450 + radius * np.cos(theta),
                                        450 + radius * np.sin(theta)))).astype(np.int32)
cv2.polylines(spiral_mask, [spiral_points], False, 255, 11, cv2.LINE_AA)
for angle in range(0, 360, 60):
    spoke_theta = math.radians(angle)
    start = (round(450 + 25 * math.cos(spoke_theta)),
             round(450 + 25 * math.sin(spoke_theta)))
    end = (round(450 + 350 * math.cos(spoke_theta)),
           round(450 + 350 * math.sin(spoke_theta)))
    cv2.line(spiral_mask, start, end, 255, 7, cv2.LINE_AA)
tram_mask = np.zeros((900, 900), dtype=np.uint8)
for tram_x in (105, 760):
    cv2.line(tram_mask, (tram_x, 0), (tram_x, 899), 255, 3)
texture = rng.normal(105, 12, (900, 900))
texture += np.sin(np.arange(900)[:, np.newaxis] * 0.31) * 13
texture += np.sin(np.arange(900)[np.newaxis, :] * 0.17) * 9
texture += np.linspace(-55.0, 75.0, 900)[np.newaxis, :]
spiral_image = texture.clip(0, 255).astype(np.uint8)
spiral_image = cv2.cvtColor(spiral_image, cv2.COLOR_GRAY2BGR)
spiral_image[spiral_mask > 0] = (232, 232, 213)
spiral_image[tram_mask > 0] = (205, 205, 190)
spiral_squash = np.asarray([[1.0, 0.0, 0.0], [0.0, 0.43, 256.5]],
                           dtype=np.float32)
spiral_rotate = cv2.getRotationMatrix2D(center, 31.0, 1.0)
spiral_observed = cv2.warpAffine(spiral_mask, spiral_squash, (900, 900))
spiral_observed = cv2.warpAffine(spiral_observed, spiral_rotate, (900, 900))
tram_observed = cv2.warpAffine(tram_mask, spiral_squash, (900, 900))
tram_observed = cv2.warpAffine(tram_observed, spiral_rotate, (900, 900))
spiral_image = cv2.warpAffine(spiral_image, spiral_squash, (900, 900))
spiral_image = cv2.warpAffine(spiral_image, spiral_rotate, (900, 900))
noise = rng.normal(0, 4, spiral_image.shape).astype(np.int16)
spiral_image = (spiral_image.astype(np.int16) + noise).clip(0, 255).astype(np.uint8)
spiral_source = out + '/spiral.png'
cv2.imwrite(spiral_source, spiral_image)
spiral_result = crop_circle_normalize(spiral_source, out + '/spiral')
spiral_lines = cv2.imread(out + '/spiral/lines.png', cv2.IMREAD_GRAYSCALE)
spiral_matrix = np.asarray(spiral_result['matrix'], dtype=np.float32)
coordinates = cv2.findNonZero(spiral_observed).reshape(-1, 2).astype(np.float32)
mapped = cv2.transform(coordinates.reshape(1, -1, 2), spiral_matrix).reshape(-1, 2)
spiral_inside = float(np.mean((mapped[:, 0] >= 0) & (mapped[:, 0] <= 1023)
                              & (mapped[:, 1] >= 0) & (mapped[:, 1] <= 1023)))
tram_output = cv2.warpAffine(tram_observed, spiral_matrix, (1024, 1024),
                             flags=cv2.INTER_NEAREST)
tram_left = float(np.mean(spiral_lines[tram_output > 0] == 0))
spiral_core = ((spiral_observed > 128).astype(np.uint8) * 255)
spiral_output = cv2.warpAffine(spiral_core, spiral_matrix, (1024, 1024),
                               flags=cv2.INTER_NEAREST)
spiral_left = float(np.mean(spiral_lines[spiral_output > 0] == 0))
line_ink = (spiral_lines == 0).astype(np.uint8)
near_line = cv2.dilate(line_ink, np.ones((9, 9), dtype=np.uint8))
spiral_recall = float(np.mean(near_line[spiral_output > 0] > 0))
spiral_coverage = float(np.mean(line_ink))
valid_source = np.full(spiral_image.shape[:2], 255, dtype=np.uint8)
valid_output = cv2.warpAffine(valid_source, spiral_matrix, (1024, 1024),
                              flags=cv2.INTER_NEAREST,
                              borderMode=cv2.BORDER_CONSTANT, borderValue=0)
corner_mask = np.zeros((1024, 1024), dtype=bool)
corner_mask[:96, :96] = True
corner_mask[:96, -96:] = True
corner_mask[-96:, :96] = True
corner_mask[-96:, -96:] = True
invalid_corners = corner_mask & (valid_output == 0)
corner_line_fraction = float(np.mean(spiral_lines[invalid_corners] == 0)) \
    if invalid_corners.any() else 1.0
# slice 3 : polish on a hand made skeleton
unit = np.zeros((1024, 1024), np.uint8)
cv2.circle(unit, (512, 512), 400, 255, 1)
cv2.ellipse(unit, (512, 512), (400, 400), 0, 100, 110, 0, 3)
cv2.circle(unit, (512, 512), 250, 255, 1)
cv2.ellipse(unit, (512, 512), (250, 250), 0, 200, 203, 0, 3)
for angle in range(0, 360, 40):
    tick = math.radians(angle)
    cv2.line(unit, (round(512 + 400 * math.cos(tick)), round(512 + 400 * math.sin(tick))),
             (round(512 + 425 * math.cos(tick + 0.03)),
              round(512 + 425 * math.sin(tick + 0.03))), 255, 1)
cv2.line(unit, (512, 620), (512, 700), 255, 1)
unit = _crop_circle_thin(unit)
unit_allowed = np.zeros_like(unit)
cv2.circle(unit_allowed, (512, 512), 470, 255, -1)
binary, counts, crossings = _crop_circle_topology(unit)
print('unit_ends_before=%d' % len(_crop_circle_endpoints(binary, counts, crossings)))
print('unit_junctions_before=%d' % int((crossings >= 3).sum()))
polished, unit_stats = _crop_circle_polish(unit, unit_allowed, 900,
                                           [np.asarray([0.0, 1.0])])
binary, counts, crossings = _crop_circle_topology(polished)
print('unit_ends_after=%d' % len(_crop_circle_endpoints(binary, counts, crossings)))
print('unit_junctions_after=%d' % int((crossings >= 3).sum()))
print('unit_spurs=%d' % unit_stats['spurs'])
print('unit_gaps=%d' % unit_stats['gaps'])
print('unit_stubs=%d' % unit_stats['stubs'])
far = math.radians(105)
far_point = (round(512 + 400 * math.cos(far)), round(512 + 400 * math.sin(far)))
print('unit_far_gap_open=%d' % int(not polished[far_point[1] - 2:far_point[1] + 3,
                                                 far_point[0] - 2:far_point[0] + 3].any()))
print('unit_stub_left=%d' % int(np.count_nonzero(polished[625:696, 509:516])))


# slice 3 : the gradient spiral with spurs, an outer left arc gap and a stub
def spiral_fixture(extra_rotation, polish, name):
    local = np.random.RandomState(13)
    mask = np.zeros((900, 900), np.uint8)
    turn = np.linspace(0.0, math.pi * 6.0, 1500)
    reach = 18.0 + 18.0 * turn
    points = np.rint(np.column_stack((450 + reach * np.cos(turn),
                                      450 + reach * np.sin(turn)))).astype(np.int32)
    cv2.polylines(mask, [points], False, 255, 11, cv2.LINE_AA)
    for angle in range(0, 360, 60):
        spoke = math.radians(angle)
        cv2.line(mask, (round(450 + 25 * math.cos(spoke)), round(450 + 25 * math.sin(spoke))),
                 (round(450 + 350 * math.cos(spoke)), round(450 + 350 * math.sin(spoke))),
                 255, 7, cv2.LINE_AA)
    marks = {'tips': []}
    for index in range(9):
        spot = 2 * math.pi + 0.35 + index * 0.55
        spot_reach = 18 + 18 * spot
        base = np.asarray([450 + spot_reach * math.cos(spot),
                           450 + spot_reach * math.sin(spot)])
        tip = base + (base - 450) / spot_reach * 24
        if polish:
            cv2.line(mask, tuple(np.rint(base).astype(int)),
                     tuple(np.rint(tip).astype(int)), 255, 5)
        marks['tips'].append(tuple(np.rint(tip).astype(int)))
    if polish:
        gap = 4 * math.pi + math.radians(210)
        gap_reach = 18 + 18 * gap
        gap_point = (round(450 + gap_reach * math.cos(gap)),
                     round(450 + gap_reach * math.sin(gap)))
        cv2.circle(mask, gap_point, 22, 0, -1)
        marks['gap'] = gap_point
        cv2.line(mask, (247, 542), (247, 592), 255, 3)
    trams = np.zeros((900, 900), np.uint8)
    for tram_x in (105, 760):
        cv2.line(trams, (tram_x, 0), (tram_x, 899), 255, 3)
    field = local.normal(105, 12, (900, 900))
    field += np.sin(np.arange(900)[:, np.newaxis] * 0.31) * 13
    field += np.sin(np.arange(900)[np.newaxis, :] * 0.17) * 9
    field += np.linspace(-55.0, 75.0, 900)[np.newaxis, :]
    picture = cv2.cvtColor(field.clip(0, 255).astype(np.uint8), cv2.COLOR_GRAY2BGR)
    picture[mask > 0] = (232, 232, 213)
    picture[trams > 0] = (205, 205, 190)
    squash = np.asarray([[1.0, 0.0, 0.0], [0.0, 0.43, 256.5], [0.0, 0.0, 1.0]])
    rotate = np.vstack([cv2.getRotationMatrix2D(center, 31.0 + extra_rotation, 1.0),
                        [0.0, 0.0, 1.0]])
    forward = rotate.dot(squash)[:2]
    picture = cv2.warpAffine(picture, forward.astype(np.float32), (900, 900))
    shake = local.normal(0, 4, picture.shape).astype(np.int16)
    picture = (picture.astype(np.int16) + shake).clip(0, 255).astype(np.uint8)
    cv2.imwrite(out + '/' + name + '.png', picture)
    outcome = crop_circle_normalize(out + '/' + name + '.png', out + '/' + name)
    drawing = cv2.imread(out + '/' + name + '/lines.png', cv2.IMREAD_GRAYSCALE)
    matrix = np.asarray(outcome['matrix'], dtype=np.float64)

    def inked(point, size):
        moved = forward.dot([point[0], point[1], 1.0])
        x, y = np.rint(matrix.dot([moved[0], moved[1], 1.0])).astype(int)
        window = drawing[max(0, y - size):y + size + 1, max(0, x - size):x + size + 1]
        return bool((window == 0).any())
    marks['tips_inked'] = [inked(tip, 3) for tip in marks['tips']]
    if polish:
        marks['gap_inked'] = int(inked(marks['gap'], 3))
        marks['stub_inked'] = sum(int(inked((247, y), 2)) for y in range(546, 590, 4))
    return outcome, marks


polish_result, polish_marks = spiral_fixture(0, True, 'polish')
print('polish_gap_inked=%d' % polish_marks['gap_inked'])
clean_result, clean_marks = spiral_fixture(0, False, 'turn0')
# a tip counts only where the clean spiral has no line of its own [ spokes ]
print('polish_tips_left=%d' % sum(int(one and not two) for one, two in
                                  zip(polish_marks['tips_inked'], clean_marks['tips_inked'])))
print('polish_stub_inked=%d' % polish_marks['stub_inked'])
print('polish_spurs=%d' % polish_result['spurs_removed'])
print('polish_gaps=%d' % polish_result['gaps_bridged'])
print('polish_stubs=%d' % polish_result['stubs_removed'])
designs = [clean_result['descriptor']] + [
    spiral_fixture(turn, False, 'turn%d' % turn)[0]['descriptor'] for turn in (77, 163)]
for name, one in (('turn0', designs[0]), ('turn77', designs[1]), ('turn163', designs[2]),
                  ('polish', polish_result['descriptor']), ('rings', result['descriptor'])):
    print('design_%s=%s|%d|%d|%d|%s' % (name, ' '.join('%.4f' % value for value in one['radial']),
                                       one['rings'], one['arms'], one['symmetry'],
                                       one['handedness']))
radial_l1 = max(float(np.abs(np.asarray(one['radial']) - np.asarray(two['radial'])).sum())
                for one in designs for two in designs)
print('rotation_radial_l1=%.6f' % radial_l1)
print('rotation_rings_same=%d' % int(len({one['rings'] for one in designs}) == 1))
print('rotation_symmetry_same=%d' % int(len({one['symmetry'] for one in designs}) == 1))
print('rotation_handedness_same=%d' % int(len({one['handedness'] for one in designs}) == 1))
print('rotation_arms_spread=%d' % (max(one['arms'] for one in designs)
                                   - min(one['arms'] for one in designs)))
print('rotation_handedness=' + designs[0]['handedness'])
print('rotation_designs=' + ' | '.join(
    '%d %d %d %s %.3f' % (one['rings'], one['arms'], one['symmetry'],
                          one['handedness'], one['spiral']) for one in designs))
print('spiral_invalid_corners=%d' % int(invalid_corners.sum()))
print('spiral_corner_lines=%.6f' % corner_line_fraction)
print('spiral_coverage=%.6f' % spiral_coverage)
print('spiral_recall=%.6f' % spiral_recall)
print('spiral_inside=%.6f' % spiral_inside)
print('spiral_tram_left=%.6f' % tram_left)
print('spiral_curve_left=%.6f' % spiral_left)
print('spiral_perspective=' + spiral_result['perspective'])
print('spiral_fit_error=%.6f' % spiral_result['fit_error'])
print('fit_boundary=' + result['boundary'])
print('fit_perspective=' + result['perspective'])
print('source_fit_error=%.6f' % result['fit_error'])
print('fit_ratio=%.6f' % ratio)
print('fit_shape=%d,%d' % normal.shape[:2])
print('line_channels=%d' % len(lines.shape))
print('line_coverage=%.6f' % result['line_coverage'])
print('blank_boundary=' + guessed['boundary'])
PY_TEST
close $worker_fh;
my $python_bin = -x '/usr/bin/python3' ? '/usr/bin/python3' : 'python3';
my $output     = qx{$python_bin $worker $scratch 2>&1};
my $python_ok  = $CHILD_ERROR == 0;
ok( $python_ok, 'the real opencv python synthetic run completes' );
print $output if not $python_ok;
my %python = map { split m|=|, $ARG, 2 } grep {length} split m|\n|, $output;
ok( $python{'fit_boundary'} eq 'fit'
        && $python{'fit_ratio'} >= 0.9
        && $python{'fit_ratio'} <= 1.1,
    'a noisy rotated ellipse becomes a near circle'
);
ok( $python{'fit_shape'} eq '1024,1024'
        && $python{'line_channels'} == 2
        && $python{'line_coverage'} > 0,
    'real outputs are 1024 square with a one-channel masked line drawing'
);
ok( $python{'spiral_inside'} == 1,
    'the whole synthetic spiral stays inside the normalized crop' );
ok( $python{'spiral_tram_left'} < 0.2,
    'fewer than twenty percent of synthetic tramline pixels remain' );
ok( $python{'spiral_curve_left'} > 0.25,
    'line cleanup retains the curved spiral geometry' );
ok( $python{'spiral_invalid_corners'} > 0
        && $python{'spiral_corner_lines'} == 0,
    'warp-invalid corners contain no line pixels'
);
ok( $python{'spiral_coverage'} < 0.25,
    'gradient spiral line coverage stays below twenty five percent' );
ok( $python{'spiral_recall'} >= 0.8,
    'at least eighty percent of spiral '
        . 'pixels are within four pixels of a line'
);
ok( $python{'unit_ends_after'} <= 2
        && $python{'unit_junctions_after'} == 0
        && $python{'unit_spurs'} >= 9,
    'skeleton spurs are pruned and real line ends stay'
);
ok( $python{'unit_gaps'} == 1 && $python{'unit_far_gap_open'} == 1,
    'a facing small gap is bridged and a wide gap stays open'
);
ok( $python{'unit_stubs'} == 1 && $python{'unit_stub_left'} == 0,
    'an isolated straight stub parallel to the tramlines is removed'
);
ok( $python{'polish_gap_inked'} == 1 && $python{'polish_gaps'} >= 1,
    'the gap in the outer left arc of the synthetic spiral is bridged'
);
ok( $python{'polish_tips_left'} == 0,
    'no synthetic spur tip keeps ink beyond the lines of the clean spiral' );
ok( $python{'polish_stub_inked'} == 0,
    'the thin stub stays out of the drawing [ the boundary pass drops it ]' );
ok( $python{'rotation_rings_same'} == 1
        && $python{'rotation_symmetry_same'} == 1
        && $python{'rotation_handedness_same'} == 1
        && $python{'rotation_arms_spread'} <= 1
        && $python{'rotation_radial_l1'} < 0.15,
    'the design descriptor is stable under rotation'
);
ok( $python{'rotation_handedness'} eq 'clockwise',
    'the clockwise synthetic spiral reads as clockwise'
);
ok( $python{'blank_boundary'} eq 'guess',
    'a blank image falls back to the center with boundary guess' );
my $status = $code{'ref-search.cmd.crop-circles'}->();
my $status_counts
    = index( $status->{'data'}, 'normalized : 1 : guessed : 0 : failed : 0' )
    >= 0;
ok( $status_counts,
    'pool status counts normalized guessed and failed records' );

## design groups : two near spirals join the stub record, a ring stays ##
## single                                                              ##
my %designs = (
    'C' x 77 => [ '0.25 0.5 0.25',  2, 6, 6, 'clockwise' ],
    'D' x 77 => [ '0.27 0.48 0.25', 2, 6, 6, 'clockwise' ],
    'E' x 77 => [ '0.9 0.05 0.05',  5, 0, 1, 'none' ]
);
foreach my $key ( sort keys %designs ) {
    make_path("$scratch/normal/$key");
    my @design = @{ $designs{$key} };
    $code{'file.write'}->(
        "$scratch/normal/$key/normal.p7",
        $code{'base.format.inline-nested.encode'}->(
            [   [ 'status',            'normalized' ],
                [ 'design-radial',     $design[0] ],
                [ 'design-rings',      $design[1] ],
                [ 'design-arms',       $design[2] ],
                [ 'design-symmetry',   $design[3] ],
                [ 'design-handedness', $design[4] ]
            ]
        )
    );
}
my $groups = $code{'ref-search.cmd.crop-groups'}->( { 'args' => '' } );

## real python descriptors : the spiral in all variants groups, rings stay ##
## apart                                                                   ##
my $real_pool = "$scratch/real-groups";
make_path("$real_pool/normal");
my %real_keys = (
    'turn0'   => 'F' x 77,
    'turn77'  => 'G' x 77,
    'turn163' => 'H' x 77,
    'polish'  => 'J' x 77,
    'rings'   => 'K' x 77
);
foreach my $name ( sort keys %real_keys ) {
    my ( $radial, $rings, $arms, $symmetry, $handedness ) = split m{\|},
        $python{"design_$name"} // '';
    my $key = $real_keys{$name};
    make_path("$real_pool/normal/$key");
    $code{'file.write'}->(
        "$real_pool/normal/$key/normal.p7",
        $code{'base.format.inline-nested.encode'}->(
            [   [ 'status',            'normalized' ],
                [ 'design-radial',     $radial     // '' ],
                [ 'design-rings',      $rings      // 0 ],
                [ 'design-arms',       $arms       // 0 ],
                [ 'design-symmetry',   $symmetry   // 1 ],
                [ 'design-handedness', $handedness // 'none' ]
            ]
        )
    );
}
{
    local $data{'ref-search'}{'crop_circle_pool'} = $real_pool;
    my $real = $code{'ref-search.cmd.crop-groups'}->( { 'args' => '' } );
    my ($spiral_group)
        = $real->{'data'} =~ m{(group 1 : .*?)(?:\ngroup |\z)}s;
    $spiral_group //= '';
    ok( scalar(
            grep { index( $spiral_group, $real_keys{$ARG} ) >= 0 }
                qw| turn0 turn77 turn163 polish |
            ) == 4
            && index( $spiral_group, $real_keys{'rings'} ) < 0,
        'real descriptors : rotated and polished '
            . 'spirals group, the ring formation stays apart'
    );
    print $real->{'data'} if index( $spiral_group, $real_keys{'polish'} ) < 0;
}
ok( $groups->{'mode'} eq 'size'
        && $groups->{'data'} =~ m|formations : 4 : groups : 1 : singles : 1 |
        && $groups->{'data'} =~ m|group 1 : members 3 : rings 2 : arms 6|
        && index( $groups->{'data'}, '  ' . 'D' x 77 ) >= 0
        && index( $groups->{'data'}, 'E' x 77 ) < 0,
    'crop-groups lists similar designs as one group in native text'
);
print $groups->{'data'} if $groups->{'data'} !~ m|groups : 1 |;
ok( $code{'ref-search.cmd.crop-groups'}->( { 'args' => 'x' } )->{'mode'} eq
        'false',
    'crop-groups refuses a non-numeric distance'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,,,,,.,,...,,,.,...,.,,,,,.,,..,...,,.,,,,,,..,,...,...,,,,,.,.,,,,,.,,,.,.,
#PF7BD5EAR3FHQO2HVJUOYMWBDSZCPJNNU6UI2C3HQK4UEE3LMT4INA5W54US3A2C5KL3RSWY4RGEI
#\\\|UP5MWOBDFJSWSRDMGF6ESQDFU4HAN4KXXLFAQ5XQ7F4N4337PU6 \ / AMOS7 \ YOURUM ::
#\[7]UJF5QJQYHSA5VU7JOV6ZXYSKH4ANM66CGFBHQ4WXPDA7ZS6NGKDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
