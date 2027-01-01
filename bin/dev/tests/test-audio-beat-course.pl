#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use File::Spec::Functions qw| catfile catdir |;
use File::Path            qw| make_path |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;
use PDL;
use PDL::FFT;
use POSIX ();
use Imager;
use Digest::BMW;
use Crypt::Misc qw| encode_b32r |;

## audio beat course : made up signals with known beats go through the real ##
## decode, analysis, record and spiral modules. the kick positions are the  ##
## measure, a right tempo alone would hide lost beats                       ##

use constant TRUE  => 5;
use constant FALSE => 0;

my $root
    = abs_path( catdir( $RealBin, map { File::Spec->updir } 1 .. 3 ) );
unshift @INC, catdir( $root, qw| data lib-path pm | );
require AMOS7::Config::Writer;

our ( %code, %data );
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub load_module {
    my $name = shift;
    open my $fh, '<:encoding(UTF-8)', catfile( $root, 'src', $name )
        or die "cannot read $name : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $source = <$fh>;
    close $fh;
    $source =~ s|\n#[,.]{3}.*\z|\n|s;
    $source =~ s|<\[([a-z][-\w.]*)\]>(?=\s*->)|\$code{'$1'}|g;
    $source =~ s|<\[([a-z][-\w.]*)\]>|\$code{'$1'}->()|g;
    $source =~ s{<([a-z][-\w]*(?:\.[-\w]+)+)>}
                {'$data' . join '', map {"{'$ARG'}"} split m|\.|, $1}ge;
    $code{$name} = eval "no strict 'refs'; sub {\n$source\n}"
        or die "compile error in $name : $EVAL_ERROR";
}

my $dir = tempdir( 'beat-course-XXXXXX', 'TMPDIR' => 1, 'CLEANUP' => 1 );
( $data{'audio'}{'path'}{'ffmpeg_bin'} )
    = grep { -x $ARG } map {"$ARG/ffmpeg"} split m|:|, $ENV{'PATH'};
$data{'audio'}{'cfg'}{'output_dir'}     = $dir;
$data{'audio'}{'beat-course'}{'format'} = 'protocol-7 beat course v3';
$code{'chk-sum.bmw.ctx'}                = sub { Digest::BMW->new(shift) };
$code{'chk-sum.bmw.filesum'}            = sub {
    my ( $bits, $path ) = @ARG;
    open my $fh, '<:raw', $path or return undef;
    return encode_b32r( Digest::BMW->new($bits)->addfile($fh)->digest );
};
load_module($ARG) for qw| audio.beat-course.features audio.analyze.beat-course
    audio.beat-course.grid audio.beat-course.load audio.beat-course.save
    audio.beat-course.summary audio.beat-course.job
    audio.beat-course.seams
    audio.render_phrase_spiral.v1 |;

## :[ signals ]: ##

my $rate = 11025;
srand 13;

sub write_wav {
    my ( $name, $seconds, $kicks, $noise ) = @ARG;
    my $pcm  = grandom( $seconds * $rate ) * $noise;
    my $t    = sequence( int( 0.2 * $rate ) ) / $rate;
    my $kick = ( $t * 2 * 3.14159265 * 55 )->sin * ( $t * -18 )->exp * 0.6;
    foreach my $at ( $kicks->@* ) {
        my $from = int( $at * $rate );
        last if $from + $kick->nelem > $pcm->nelem;
        $pcm->slice( "$from:" . ( $from + $kick->nelem - 1 ) ) += $kick;
    }
    my $bytes
        = pack( 's<*', ( $pcm->clip( -1, 1 ) * 32000 )->rint->list );
    my $path = catfile( $dir, "$name.wav" );
    open my $fh, '>:raw', $path or die $OS_ERROR;
    print {$fh} pack(
        'a4Va4a4VvvVVvva4V',
        'RIFF',    36 + length $bytes,
        'WAVE',    'fmt ', 16, 1,      1, $rate,
        $rate * 2, 2,      16, 'data', length $bytes
    ), $bytes;
    close $fh;
    return $path;
}

sub kicks {
    my ( $seconds, $tempo ) = @ARG;
    my ( $at,      @kicks ) = (0.5);
    while ( $at < $seconds ) {
        push @kicks, $at;
        $at += 60 / $tempo->($at);
    }
    return \@kicks;
}

## beat position at every real kick : whole number distance, no lost beat ##
sub check_beats {
    my ( $name,   $path, $kicks, $seconds ) = @ARG;
    my ( $energy, $fr ) = $code{'audio.beat-course.features'}->($path);
    my ( $course, $error )
        = $code{'audio.analyze.beat-course'}->( $energy, $fr );
    return ok( FALSE, "$name : $error" ) if not defined $course;
    my $beat = $course->{'beat'};
    my @rest;
    foreach my $i ( grep { $kicks->[$ARG] > 3 } 0 .. $kicks->$#* ) {
        last if $kicks->[$i] > $seconds - 3;
        push @rest, $beat->at( int( $kicks->[$i] * $fr ) ) - $i;
    }
    my ( $low, $high ) = ( sort { $a <=> $b } @rest )[ 0, -1 ];
    ok( $high - $low < 0.12,
        sprintf '%s : every kick on its beat [ spread %.3f ]',
        $name, $high - $low
    );
    return $course;
}

my $steady_kicks = kicks( 130, sub {140} );
my $steady       = write_wav( 'steady', 130, $steady_kicks, 0.05 );
my $course       = check_beats( 'steady 140', $steady, $steady_kicks, 130 );
ok( !( grep { abs( $ARG - 140 ) > 0.25 } $course->{'tempo'}->@[ 1 .. 11 ] ),
    'steady 140 : tempo right at every step' );
ok( !$course->{'breaks'}->@*, 'steady 140 : no breaks' );

my $ramp_kicks = kicks( 180, sub { 140 + 10 * $ARG[0] / 180 } );
check_beats(
    'ramp 140 to 150',
    write_wav( 'ramp', 180, $ramp_kicks, 0.05 ),
    $ramp_kicks, 180
);

## an intro at another tempo, then a steady beat : loose hits are no tempo, ##
## clear ones are                                                           ##
foreach my $case (
    [ 0.08, 146, 'an unclear intro takes the tempo that follows' ],
    [ 0.02, 192, 'a clear intro keeps its own tempo' ]
) {
    my ( $loose, $expected, $name ) = $case->@*;
    my @hits = map { $ARG + $loose * ( rand() - 0.5 ) }
        grep { $ARG < 46 } kicks( 150, sub {192} )->@*;
    my $path = write_wav( 'intro', 150,
        [ @hits, grep { $ARG > 48 } kicks( 150, sub {146} )->@* ], 0.05 );
    my $intro = $code{'audio.analyze.beat-course'}
        ->( $code{'audio.beat-course.features'}->($path) );
    ok( abs( $intro->{'tempo'}[1] - $expected ) < 1,
        sprintf '%s [ %.1f ]',
        $name, $intro->{'tempo'}[1]
    );
}

my $all      = kicks( 150, sub {146} );
my $gap      = [ grep { $ARG < 60 or $ARG > 76 } $all->@* ];
my $gap_path = write_wav( 'gap', 150, $gap, 0.01 );
my ( $energy, $fr ) = $code{'audio.beat-course.features'}->($gap_path);
my $broken = $code{'audio.analyze.beat-course'}->( $energy, $fr );
my $after  = $broken->{'beat'}->at( int( 120.0 * $fr ) )
    - $broken->{'beat'}->at( int( 30.0 * $fr ) );
ok( abs( $after - 90 * 146 / 60 ) < 0.15,
    sprintf 'gap in the kick : no beat lost over it [ %.2f of %.2f ]',
    $after, 90 * 146 / 60
);
ok( $broken->{'breaks'}->@* == 1
        && abs( $broken->{'breaks'}[0][0] - 60 ) < 3
        && abs( $broken->{'breaks'}[0][1] - 76 ) < 3,
    'gap in the kick : listed as the only break'
);

ok( 40 * $fr < $energy->dim(0), 'features cover the whole file' );
my ( undef, $short_error )
    = $code{'audio.analyze.beat-course'}->( $energy->slice('0:500,:'), $fr );
ok( $short_error =~ m|too short|, 'too short audio is refused' );

## :[ record ]: ##

my $ticks = 0;
my $text  = $code{'audio.beat-course.job'}
    ->( { 'path' => $steady }, sub { $ticks++ } );
ok( $text =~ m|^tempo   : \d+:\d+ 140\.0$|m, 'summary names one tempo' );
ok( $ticks >= 3,                             'the job reports progress' );
my ($record_path) = $text =~ m|^record  : (\S+)$|m;
my $record = $code{'audio.beat-course.load'}->($record_path);
ok( defined $record && $record->{'grid'}->dim(1) == $record->{'beats'} * 32,
    'record and grid read back' );
my @times   = split m| |, $record->{'beat.times'};
my $sixteen = 16 * 60 / 140;
ok( !(  grep { abs( $times[$ARG] - $times[ $ARG - 1 ] - $sixteen ) > 0.05 }
        2 .. $#times - 1
    ),
    'beat times are 16 beats apart'
);
my $off = ( $times[5] - 0.5 ) / ( 60 / 140 );
ok( abs( $off - POSIX::floor( $off + 0.5 ) ) < 0.12,
    'beat times are the times of real kicks'
);

my $calls = 0;
{
    no warnings 'redefine';
    my $real = $code{'audio.beat-course.features'};
    local $code{'audio.beat-course.features'}
        = sub { $calls++; $real->(@ARG) };
    my $job = sub {
        $code{'audio.beat-course.job'}
            ->( { 'path' => $steady, @ARG }, sub { } );
    };
    $job->();
    ok( $calls == 0, 'a stored record is used again' );
    my $png = $job->( 'bars' => 4 );
    ok( $calls == 0 && -s $png, 'the spiral is drawn from the record' );
    my $image = Imager->new( 'file' => $png );
    ok( $image && $image->getwidth == 1400, 'spiral has its size' );
    my @middle = $image->getpixel( 'x' => 700, 'y' => 700 )->rgba;
    ok( "@middle[0..2]" eq '9 5 42', 'the middle stays empty' );

    ( my $grid_path = $record_path ) =~ s|p7$|grid|;
    open my $fh, '+<:raw', $grid_path or die $OS_ERROR;
    seek $fh, 1000, 0;
    print {$fh} "\xff\x01\xff";
    close $fh;
    ok( !defined $code{'audio.beat-course.load'}->($record_path),
        'a damaged grid is refused' );
    $job->();
    ok( $calls == 1
            && defined $code{'audio.beat-course.load'}->($record_path),
        'and calculated again'
    );
}

my $rising = $code{'audio.beat-course.summary'}->(
    {   'length'       => 120,
        'beats'        => 290,
        'breaks'       => '-',
        'tempo.step'   => 10,
        'tempo.values' => '146.0 146.0 146.0 146.0 147.0 148.5 '
            . '150.0 151.5 153.0 154.5 154.5 154.5',
        'tempo.clear' => join( ' ', (20) x 12 ),
    },
    '/x'
);
ok( $rising =~ m|^tempo   : 0:00 146\.0 \.\. 1:00 150\.0 \.\. 1:30 154\.5$|m,
    'summary shows a rising tempo'
);

## a break after which the kick returns one beat further on in the phrase : ##
## taken back when the tempo leaves the count open, kept when it does not   ##
foreach my $case (
    [ 0.5, 1, 'seam : an open count follows the phrase' ],
    [ 0.0, 0, 'seam : music that moved on is left alone' ]
) {
    my ( $open, $seams, $name ) = $case->@*;
    my $frames = 86 * 600;
    my $count  = sequence( double(), $frames ) / 86 * 140 / 60;
    $count += $open * ( ( $count - 700 ) / 20 )->clip( 0, 1 );
    my $beats  = int( $count->at(-1) );
    my $phrase = zeroes( ushort(), 3, 32 * $beats ) + 30000;
    my $mute   = sub {
        my ( $from, $to ) = @ARG;
        $phrase->slice( '(0),' . 32 * $from . ':' . ( 32 * $to - 1 ) ) .= 0;
    };
    $mute->( 700, 724 );
    foreach my $turn ( 2 .. 40 ) {
        my $return = 32 * $turn + ( $turn < 22 ? 19 : 20 );
        $mute->( $return - 2, $return )
            if $return < 700
            or $return > 740 and $return < $beats - 1;
    }
    my $track = { 'beat' => $count };
    my $last  = $count->at(-1);
    my @found = $code{'audio.beat-course.seams'}->( $phrase, $track, 86, 32 );
    my $moved = $last - $track->{'beat'}->at(-1);
    ok( @found == $seams && abs( $moved - $seams ) < 0.01,
        sprintf '%s [ %d seams, moved %.2f ]',
        $name, scalar @found, $moved
    );
}

## only the first quarter of every turn sounds : ccw it lies top left ##
my $quarter = zeroes( ushort(), 3, 32 * 4 * 20 );
$quarter->slice( ",$ARG:" . ( $ARG + 31 ) ) .= 40000
    for map { $ARG * 128 } 0 .. 19;
my $ccw_png = catfile( $dir, 'ccw.png' );
$code{'audio.render_phrase_spiral.v1'}
    ->( $quarter, 32, $ccw_png, { 'bars' => 1, 'size' => 400 } );
my $ccw   = Imager->new( 'file' => $ccw_png );
my $light = sub {
    my ( $left, $top ) = @ARG;
    my $part = $ccw->crop(
        'left'   => $left,
        'top'    => $top,
        'width'  => 120,
        'height' => 120
    )->scale( 'xpixels' => 1, 'ypixels' => 1, 'type' => 'nonprop' );
    my @rgba = $part->getpixel( 'x' => 0, 'y' => 0 )->rgba;
    return $rgba[0] + $rgba[1] + $rgba[2];
};
ok( $light->( 60, 60 ) > 2 * $light->( 220, 60 ),
    'the spiral turns counter clockwise'
);

my $noise = write_wav( 'noise', 60, [], 0.2 );
my $found = eval {
    $code{'audio.beat-course.job'}->( { 'path' => $noise }, sub { } );
} // $EVAL_ERROR;
ok( $found =~ m{no steady beat|no clear tempo}, 'noise has no clear tempo' );
my $nothing = catfile( $dir, 'empty.wav' );
open my $fh, '>', $nothing or die $OS_ERROR;
close $fh;
ok( !defined eval {
        $code{'audio.beat-course.job'}->( { 'path' => $nothing }, sub { } );
    },
    'a file without audio is an error'
);

say sprintf '%d passed, %d failed', $pass, $fail;
exit( $fail ? 1 : 0 );

#,,..,,..,,..,.,,,.,,,.,.,,,,,,.,,..,,..,,,,,,..,,...,...,.,.,,..,.,.,,,,,..,,
#ZBVOIB75A6MZQUAPITMDKWIZDDWVQJK4B5YOZWR3IYSCMVTL44KV75EMRM64PCQH46TFOKOP2QYBO
#\\\|RF7QXE2VTKSK3PTFPUJRGNORVIQJJLTRUJEHPD75UJ6FQJVCYF7 \ / AMOS7 \ YOURUM ::
#\[7]UVYW65R6GHQ5OKNX5G5P6PBDUAT245ORXROQ4ZDSYQ6HMX3EBWAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
