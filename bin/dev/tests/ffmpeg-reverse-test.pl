#!/usr/bin/perl
## [:< ##
## standalone ffmpeg reversal tests [ scratch media, no zenka ] ##

use v5.32;
use strict;
use warnings;
use English               qw| -no_match_vars |;
use open                  qw| :encoding(UTF-8) |;
use Cwd                   qw| abs_path |;
use File::Copy            qw| move |;
use File::Path            qw| make_path remove_tree |;
use File::Spec::Functions qw| catdir catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $Bin |;
use constant { TRUE => 5, FALSE => 0 };    ## as bin/Protocol-7 ##

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data );

sub load_module {
    my $name = shift;
    my $path = "$root/src/$name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    my $prefix = $name =~ m|\.cmd\.| ? "my \$call = shift;\n" : '';
    my $cref   = eval "sub {\n$prefix$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
    return $cref;
}

sub find_bin {
    my $name = shift;
    foreach my $directory ( split( m|:|, $ENV{'PATH'} // '' ) ) {
        my $path = catfile( $directory, $name );
        return $path if -x $path;
    }
    die "required binary not found : $name";
}

my $ffmpeg  = find_bin('ffmpeg');
my $ffprobe = find_bin('ffprobe');
my $scratch = tempdir(
    'protocol-7-ffmpeg-reverse-test-XXXXXX',
    TMPDIR  => 1,
    CLEANUP => 1
);
$data{'ffmpeg.path.ffmpeg_bin'}         = $ffmpeg;
$data{'ffmpeg.path.ffprobe_bin'}        = $ffprobe;
$data{'ffmpeg.quality'}                 = 20;
$data{'ffmpeg.threads'}                 = 1;
$data{'ffmpeg.reverse_memory'}          = 268435456;
$data{'ffmpeg.reverse_segment_seconds'} = 4;
$data{'system.path.zenka-dirs.var_P7'}  = $scratch;
$data{'system.zenka.name'}              = 'ffmpeg';

my @progress;
$code{'base.log'} = sub {
    my ( $level, $message ) = @_;
    push @progress, $message if $level == 2;
    return TRUE;
};
$code{'base.gen_id'} = sub {
    my $ids = shift;
    my $id  = 100000;
    $id++ while exists $ids->{$id};
    $ids->{$id} = TRUE;
    return $id;
};

load_module($ARG) for qw|
    ffmpeg.validate_path
    ffmpeg.run
    ffmpeg.reverse_probe
    ffmpeg.reverse_clip
    |;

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

sub video_hashes {
    my $path      = shift;
    my $pipe_from = '-' . '|';
    open( my $fh, $pipe_from, $ffmpeg, qw| -v error -i |,
        $path, qw| -map 0:v:0 -f framemd5 - | )
        or die "cannot hash video frames : $OS_ERROR";
    my @hashes;
    while ( my $line = <$fh> ) {
        next if $line =~ m|^\s*#|;
        push @hashes, $1 if $line =~ m|([0-9a-f]{32})\s*$|;
    }
    close($fh) or die "frame hashing failed : $path";
    return \@hashes;
}

sub audio_hash {
    my ( $path, $reverse ) = @_;
    my @command = ( $ffmpeg, qw| -v error -i |, $path, qw| -map 0:a:0 | );
    push @command, qw| -af areverse | if $reverse;
    push @command, qw| -f hash -hash md5 - |;
    my $pipe_from = '-' . '|';
    open( my $fh, $pipe_from, @command )
        or die "cannot hash audio : $OS_ERROR";
    chomp( my $hash = <$fh> // '' );
    close($fh) or die "audio hashing failed : $path";
    return $hash;
}

sub audio_rms {
    my ( $path, $start ) = @_;
    my $pipe_from = '-' . '|';
    open( my $fh, $pipe_from, $ffmpeg, qw| -v error -ss |,
        $start, qw| -t 1 -i |, $path,
        qw| -map 0:a:0 -f s16le -acodec pcm_s16le - | )
        or die "cannot decode audio : $OS_ERROR";
    binmode $fh;
    my ( $sum, $count ) = ( 0, 0 );
    while ( read( $fh, my $buffer, 65536 ) ) {
        foreach my $sample ( unpack( 's<*', $buffer ) ) {
            $sum += $sample * $sample;
            $count++;
        }
    }
    close($fh) or die "audio decode failed : $path";
    die "no audio samples decoded : $path" if not $count;
    return sqrt( $sum / $count );
}

sub stream_duration {
    my $path      = shift;
    my $pipe_from = '-' . '|';
    open(
        my $fh, $pipe_from, $ffprobe, qw| -v error
            -show_entries format=duration -of default=nokey=1:noprint_wrappers=1 |,
        $path
    ) or die "cannot probe duration : $OS_ERROR";
    chomp( my $duration = <$fh> // '' );
    close($fh) or die "duration probe failed : $path";
    die "invalid duration for $path : $duration"
        if $duration !~ m|^\d+(?:\.\d+)?$|;
    return $duration;
}

sub work_entries {
    my $work_root = catdir( $scratch, 'ffmpeg', 'reverse_clip' );
    return () if not -d $work_root;
    opendir( my $fh, $work_root ) or die "cannot inspect work directory";
    my @entries = grep { $ARG ne '.' and $ARG ne '..' } readdir $fh;
    closedir $fh;
    return @entries;
}

my $source         = catfile( $scratch, 'source.mkv' );
my @source_command = (
    $ffmpeg,
    qw| -nostdin -loglevel error -y -f lavfi -i |,
    'testsrc=size=96x64:rate=12:duration=4',
    qw| -f lavfi -i |,
    'sine=frequency=440:sample_rate=48000:duration=4',
    qw| -filter_complex |,
    '[1:a]volume=0.05+0.95*t/4:eval=frame[audio]',
    qw| -map 0:v:0 -map [audio] -c:v ffv1 -pix_fmt yuv420p
        -c:a flac -t 4 |,
    $source
);
system(@source_command) == 0 or die 'cannot create synthetic source clip';
ok( -f $source, 'synthetic testsrc and sine clip created' );

my $segmented = catfile( $scratch, 'segmented.mkv' );
$data{'ffmpeg.reverse_memory'} = 12 * 96 * 64 * 3;
my $segment_error;
{
    local $EVAL_ERROR;
    eval {
        $code{'ffmpeg.reverse_clip'}->( $source, $segmented, ':lossless:' );
    };
    $segment_error = $EVAL_ERROR;
}
ok( !$segment_error && -f $segmented,
    'memory gate forces one-second lossless segments' );
die $segment_error if $segment_error;
ok( scalar work_entries() == 0, 'segment pieces removed after success' );
ok( scalar( grep {m|reverse : piece \d+ of \d+|} @progress ) >= 2,
    'segment progress emitted at level 2' );

my $source_hashes    = video_hashes($source);
my $segmented_hashes = video_hashes($segmented);
my $expected_hashes  = join ',', reverse $source_hashes->@*;
ok( join( ',', $segmented_hashes->@* ) eq $expected_hashes,
    'segmented output matches every source frame in reverse order'
);
ok( $segmented_hashes->[0] eq $source_hashes->[-1]
        && $segmented_hashes->[-1] eq $source_hashes->[0],
    'first and last framemd5 hashes cross-match'
);
ok( $source_hashes->@* == 48 && $segmented_hashes->@* == $source_hashes->@*,
    'segmented output preserves frame count' );
ok( abs( stream_duration($source) - stream_duration($segmented) ) <= 1 / 12,
    'segmented duration differs by at most one frame' );
ok( audio_hash( $source, TRUE ) eq audio_hash( $segmented, FALSE ),
    'segmented PCM audio is exactly reversed' );

my $source_metadata = $code{'ffmpeg.reverse_probe'}->($source);
my $output_metadata = $code{'ffmpeg.reverse_probe'}->($segmented);
ok( $source_metadata->{'rate'} eq $output_metadata->{'rate'}
        && $source_metadata->{'pix_fmt'} eq $output_metadata->{'pix_fmt'}
        && $source_metadata->{'width'} == $output_metadata->{'width'}
        && $source_metadata->{'height'} == $output_metadata->{'height'},
    'frame rate, pixel format and size are preserved'
);

my $normal = catfile( $scratch, 'normal.mp4' );
my $normal_error;
{
    local $EVAL_ERROR;
    eval { $code{'ffmpeg.reverse_clip'}->( $source, $normal, 'segment=1' ); };
    $normal_error = $EVAL_ERROR;
}
ok( !$normal_error && -f $normal,
    'default x264 and AAC segmented path runs' );
die $normal_error if $normal_error;
my $normal_hashes = video_hashes($normal);
ok( $normal_hashes->@* == $source_hashes->@*
        && abs( stream_duration($source) - stream_duration($normal) )
        <= 1 / 12,
    'default output preserves frame count and duration'
);
ok( $code{'ffmpeg.reverse_probe'}->($normal)->{'has_audio'}
        && audio_rms( $normal, 0 ) > 2 * audio_rms( $normal, 3 ),
    'default AAC audio is present and reversed'
);

$data{'ffmpeg.reverse_memory'} = 268435456;
my $short = catfile( $scratch, 'short.mkv' );
my $short_error;
{
    local $EVAL_ERROR;
    eval { $code{'ffmpeg.reverse_clip'}->( $source, $short, 'lossless=1' ); };
    $short_error = $EVAL_ERROR;
}
ok( !$short_error && -f $short,
    'lossless=1 flag uses the one-pass memory gate' );
die $short_error if $short_error;
my $short_hashes = video_hashes($short);
ok( join( ',', $short_hashes->@* ) eq $expected_hashes,
    'one-pass output matches every source frame in reverse order'
);
ok( $short_hashes->@* == $source_hashes->@*
        && abs( stream_duration($source) - stream_duration($short) )
        <= 1 / 12,
    'one-pass output preserves frame count and duration'
);
ok( audio_hash( $source, TRUE ) eq audio_hash( $short, FALSE ),
    'one-pass PCM audio is exactly reversed' );

my $lossless_mp4 = catfile( $scratch, 'lossless.mp4' );
my $mp4_error;
{
    local $EVAL_ERROR;
    eval {
        $code{'ffmpeg.reverse_clip'}
            ->( $source, $lossless_mp4, 'lossless=1' );
    };
    $mp4_error = $EVAL_ERROR;
}
ok( !$mp4_error && -f $lossless_mp4, 'x264 qp 0 lossless MP4 path runs' );
die $mp4_error if $mp4_error;
my $mp4_hashes = video_hashes($lossless_mp4);
ok( join( ',', $mp4_hashes->@* ) eq $expected_hashes
        && abs( stream_duration($source) - stream_duration($lossless_mp4) )
        <= 1 / 12,
    'x264 qp 0 preserves exact reversed frames and duration'
);

my $muted = catfile( $scratch, 'muted.mkv' );
my $muted_error;
{
    local $EVAL_ERROR;
    eval {
        $code{'ffmpeg.reverse_clip'}
            ->( $source, $muted, 'lossless=1', 'no-audio=1' );
    };
    $muted_error = $EVAL_ERROR;
}
ok( !$muted_error && -f $muted, 'no-audio=1 flag is accepted' );
die $muted_error if $muted_error;
ok( !$code{'ffmpeg.reverse_probe'}->($muted)->{'has_audio'},
    'no-audio=1 removes the audio stream' );

my $wrapper = catfile( $scratch, 'ffmpeg-fail-piece' );
open( my $wrapper_fh, '>', $wrapper ) or die "cannot write failure wrapper";
print {$wrapper_fh} <<'END_WRAPPER';
#!/usr/bin/perl
use strict;
use warnings;
for my $argument (@ARGV) {
    exit 42 if $argument =~ m|source_000001\.mkv$|;
}
exec $ENV{'P7_TEST_REAL_FFMPEG'}, @ARGV;
END_WRAPPER
close $wrapper_fh;
chmod 0755, $wrapper or die "cannot make failure wrapper executable";
$data{'ffmpeg.path.ffmpeg_bin'} = $wrapper;
my $failed_output = catfile( $scratch, 'failed.mkv' );
my $piece_error;
{
    local $ENV{'P7_TEST_REAL_FFMPEG'} = $ffmpeg;
    local $EVAL_ERROR;
    eval {
        $code{'ffmpeg.reverse_clip'}
            ->( $source, $failed_output, ':lossless:', 'segment=1' );
    };
    $piece_error = $EVAL_ERROR;
}
$data{'ffmpeg.path.ffmpeg_bin'} = $ffmpeg;
ok( $piece_error =~ m|ffmpeg failed| && !-e $failed_output,
    'a failed piece fails the run without a partial output'
);
ok( scalar work_entries() == 0, 'failed piece artifacts are removed' );

my $deferred_args;
$code{'ffmpeg.command_start'} = sub {
    my ( $call, $operation, $args ) = @_;
    $deferred_args = [ $operation, $args->@* ];
    return { 'mode' => 'deferred' };
};
load_module('ffmpeg.cmd.reverse_clip');
my $reply = $code{'ffmpeg.cmd.reverse_clip'}->(
    {   'reply_id' => 'test',
        'args'     => "$source $short :no-audio: lossless=1 segment=1",
    }
);
ok( $reply->{'mode'} eq 'deferred'
        && $deferred_args->[0] eq 'ffmpeg.reverse_clip'
        && join( ' ', $deferred_args->@[ 1 .. 2 ] ) eq "$source $short"
        && join( ' ', $deferred_args->@[ 3 .. 5 ] ) eq
        ':no-audio: lossless=1 segment=1',
    'command keeps positional order and defers appended options'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,,,,,,.,.,,,.,.,,..,.,.,...,,,.,.,,,..,,.,.,..,,...,...,.,.,..,,...,,..,.,,,
#SZCEZYP7TQJATBUAHZWNFJGKFG7OWWC5LKE2EYKW2RRSS33FSBHEVIKSTUWGF45NBSQN3X7ZJFNGU
#\\\|BDIKGCXFJ7E2QXDLRMZP5DMKSHFL3SAV2UB2VQPEXBF6ZGDQI65 \ / AMOS7 \ YOURUM ::
#\[7]JAWGKPCXK7CFJMC264CIGHSLEGFUMBD7RFDN2OIFFRJ2BGH7VKAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
