#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use File::Temp;
use FindBin qw| $RealBin |;
use Imager;
use PDL;
use PDL::FFT;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );

my $load_module = sub {
    my $name = shift;
    my $path = File::Spec->catfile( $root, 'src', $name );
    open my $module_fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $source = <$module_fh>;
    close $module_fh;
    $source =~ s{\n#[^\n]*\z}{\n} while $source =~ m{\n#[,\[\\|:][^\n]*\z};
    ## <audio.cfg.x> data paths as the loader converts them [ unset here ] ##
    $source =~ s{<(audio\.cfg\.[\w-]+)>}{undef}g;
    my $code = eval "sub {\n$source\n}";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    return $code;
};

my $analyze = $load_module->('audio.analyze.calls');
my $render  = $load_module->('audio.render_call_rings.v1');

my $sample_rate = 22050;
my $duration    = 4.5;
my @pcm         = (0) x int( $sample_rate * $duration );
my $pi2         = 8 * atan2( 1, 1 );

my $add_tone = sub {
    my ( $start, $end, $frequency, $amplitude ) = @ARG;
    my $first = int( $start * $sample_rate );
    my $last  = int( $end * $sample_rate );
    foreach my $sample ( $first .. $last - 1 ) {
        $pcm[$sample]
            += $amplitude * sin( $pi2 * $frequency * $sample / $sample_rate );
    }
};

$add_tone->( 0.40, 0.85, 1000, 0.5 );
$add_tone->( 2.00, 2.45, 1200, 0.7 );
$add_tone->( 3.50, 3.95, 900,  0.9 );

my ( $ok, $analysis ) = $analyze->( \@pcm, $sample_rate );
ok( $ok, 'synthetic three-call analysis succeeds' );
diag $analysis;
my @call_lines = $analysis =~ m|^call \d+ =|mg;
is( scalar @call_lines, 3, 'three calls are detected' );

my $temp_dir   = File::Temp->newdir;
my $pcm_path   = File::Spec->catfile( $temp_dir, 'three-calls.f32' );
my $audio_path = File::Spec->catfile( $temp_dir, 'three-calls.wav' );
open my $pcm_fh, '>', $pcm_path or die "cannot write pcm : $OS_ERROR";
binmode $pcm_fh;
print {$pcm_fh} pack( 'f<*', @pcm );
close $pcm_fh;
system(
    'ffmpeg', '-nostdin', '-v',      'error',      '-y',
    '-f',     'f32le',    '-ar',     $sample_rate, '-ac',
    1,        '-i',       $pcm_path, $audio_path
);
is( $CHILD_ERROR, 0, 'synthetic source audio is written' );

my $out_path = File::Spec->catfile( $temp_dir, 'three-calls.mp4' );
my ( $render_ok, $result, $stats )
    = $render->( $analysis, $duration, $audio_path, $out_path );
ok( $render_ok, 'three-call animation renders' );
diag $result if not $render_ok;
ok( -f $out_path && -s $out_path, 'animated output file exists' );
is( $stats->{'frame_count'}, 113, 'duration produces 113 frames at 25 fps' );

my @expected_births = map { int( 0.5 + ( $_ - 0.04 ) * 25 ) }
    map { m|^call \d+ = ([0-9.]+)| ? 0 + $1 : () }
    split m|\n|, $analysis;
is_deeply( $stats->{'birth_frames'},
    \@expected_births, 'ring births land on measured onset frames' );
is( scalar $stats->{'birth_frames'}->@*, 3, 'one birth per call' );

my $probe
    = qx|ffprobe -v error -count_frames -select_streams v:0 -show_entries stream=nb_read_frames,r_frame_rate,width,height -of default=noprint_wrappers=1 '$out_path'|;
is( $CHILD_ERROR, 0, 'rendered animation can be probed' );
like( $probe, qr|^nb_read_frames=113$|m, 'encoded video has 113 frames' );
like( $probe, qr|^r_frame_rate=25/1$|m,  'encoded video runs at 25 fps' );
like( $probe, qr|^width=512$|m,          'encoded video is 512 pixels wide' );
like( $probe, qr|^height=512$|m,         'encoded video is 512 pixels high' );

if ( @ARGV == 1 ) {
    my @cmd = (
        'ffmpeg', '-nostdin', '-v',  'error',
        '-i',     $ARGV[0],   '-f',  'f32le',
        '-ac',    1,          '-ar', $sample_rate,
        '-'
    );
    open my $decoded_fh, '-|', @cmd or die "cannot run ffmpeg : $OS_ERROR";
    binmode $decoded_fh;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $pcm_bin = <$decoded_fh>;
    close $decoded_fh;
    die 'ffmpeg decode failed' if $CHILD_ERROR != 0;
    my @decoded = unpack( 'f<*', $pcm_bin );
    my ( $file_ok, $file_analysis ) = $analyze->( \@decoded, $sample_rate );
    die $file_analysis if not $file_ok;
    print "\n$file_analysis\n";
    my $file_duration = scalar(@decoded) / $sample_rate;
    $file_duration = 12 if $file_duration > 12;
    my $file_out = '/var/protocol-7/audio/call-rings-ad-meow.mp4';
    my ( $file_render_ok, $file_result )
        = $render->( $file_analysis, $file_duration, $ARGV[0], $file_out );
    die $file_result if not $file_render_ok;
    chmod( 0664, $file_result );
    print "\n$file_result\n";
}

done_testing();

#,,,.,.,,,...,,.,,,..,,,.,,..,,.,,.,,,,,,,,,.,..,,...,...,,..,.,.,.,,,,.,,,..,
#2PE5JBMEVL64FNRWQABV3D25ZXZPEM3JB3RH2BVUCBT4JQRMQCPXCMPC75VZHVLSRZKXOB2VXDQUG
#\\\|ESTR72TUMGXRKFZDBVDXT5SPDQRC45KEUDI6M2WJ7BUCQYBGFBJ \ / AMOS7 \ YOURUM ::
#\[7]XQT45G7MW6JRQI2BQAON6D7XLUQJY7QNO3GUTH6D67ZF6VYDSGAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
