#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use FindBin qw| $RealBin |;
use PDL;
use PDL::FFT;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );
my $path = File::Spec->catfile( $root, 'src', 'audio.analyze.calls' );
open my $module_fh, '<:encoding(UTF-8)', $path
    or die "cannot read $path : $OS_ERROR";
local $INPUT_RECORD_SEPARATOR = undef;
my $source = <$module_fh>;
close $module_fh;
$source =~ s{\n#[^\n]*\z}{\n} while $source =~ m{\n#[,\[\\|:][^\n]*\z};
## <audio.cfg.x> data paths as the loader converts them [ unset here ] ##
$source =~ s{<(audio\.cfg\.[\w-]+)>}{undef}g;
my $analyze = eval "sub {\n$source\n}";
die "compile error in audio.analyze.calls : $EVAL_ERROR" if $EVAL_ERROR;

my $sample_rate = 22050;
my $duration    = 13;
my @pcm         = (0) x ( $sample_rate * $duration );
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

## two nearby tones join, short and high-band tones do not become calls ##
$add_tone->( 0.40, 1.00,  1000, 0.7 );
$add_tone->( 1.08, 1.40,  1000, 0.7 );
$add_tone->( 2.00, 2.45,  1000, 0.7 );
$add_tone->( 3.00, 3.60,  4000, 0.9 );
$add_tone->( 4.00, 4.025, 1000, 0.7 );
$add_tone->( 4.50, 4.80,  1000, 0.7 );

## six seconds of quiet end the episode before the lone call ##
$add_tone->( 11.20, 11.50, 1000, 0.7 );

my ( $ok, $output ) = $analyze->( \@pcm, $sample_rate );
ok( $ok, 'synthetic signal analysis succeeds' );
diag $output;

my @call_lines = $output =~ m|^call \d+ =|mg;
is( scalar @call_lines, 4, 'only four qualifying calls are reported' );
like( $output, qr|^call 1 = 0\.36 - 1\.43 :|m,   'gap joins the first call' );
like( $output, qr|^call 2 = 1\.96 - 2\.49 :|m,   'second call is detected' );
like( $output, qr|^call 3 = 4\.46 - 4\.83 :|m,   'third call is detected' );
like( $output, qr|^call 4 = 11\.16 - 11\.53 :|m, 'lone call is detected' );
unlike( $output, qr|^call \d+ = 3\.96|m, 'short tone is dropped' );
unlike( $output, qr|^call \d+ = 2\.9|m,  'high-band tone is rejected' );
like( $output, qr|^boundary = 4\.83$|m, 'six second quiet sets boundary' );
like( $output, qr|^calls = 4$|m,        'call count is native output' );

if ( @ARGV == 1 ) {
    my @cmd = (
        'ffmpeg', '-nostdin', '-v',  'error',
        '-i',     $ARGV[0],   '-f',  'f32le',
        '-ac',    1,          '-ar', $sample_rate,
        '-'
    );
    open my $pcm_fh, '-|', @cmd or die "cannot run ffmpeg : $OS_ERROR";
    binmode $pcm_fh;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $pcm_bin = <$pcm_fh>;
    close $pcm_fh;
    die 'ffmpeg decode failed' if $CHILD_ERROR != 0;
    my @decoded = unpack( 'f<*', $pcm_bin );
    my ( $file_ok, $file_output ) = $analyze->( \@decoded, $sample_rate );
    die $file_output if not $file_ok;
    print "\n$file_output\n";
}

done_testing();

#,,..,.,.,...,,,,,.,.,.,,,...,...,.,.,.,.,,.,,..,,...,...,,..,,,,,,..,,.,,,,,,
#K2IEJMFWKFV3E64USBSIEEWFDJE6BHRXIIVAHZ6ZC2DK4OOWALINIV47JSRL2MQ7D6FJKXQSZHHK6
#\\\|XKJ24MWA6NXMWT45QR75HTR6UD4CK7FK6ZWUMMT3LQPTZBYW74S \ / AMOS7 \ YOURUM ::
#\[7]GSNHHPJ2ISDJFOOXA5C7Y7Y2J6S6YVG543MOLZUNUG2MAGJPZGDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
