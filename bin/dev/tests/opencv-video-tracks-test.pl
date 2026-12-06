#!/usr/bin/perl
## [:< ##
## standalone opencv video track tests [ no video decode, no zenka ] ##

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

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data );

$code{'file.read'} = sub {
    my $path = shift // return undef;
    open( my $fh, '<', $path ) or return undef;
    my $content = do { local $RS = undef; <$fh> };
    close $fh;
    return $content;
};
$code{'file.write'} = sub {
    my ( $path, $content ) = @_;
    open( my $fh, '>', $path ) or return 0;
    print {$fh} $content // '';
    return close($fh) ? 1 : 0;
};
$code{'file.put_bin'} = sub {
    my ( $path, $content ) = @_;
    open( my $fh, '>:raw', $path ) or return 0;
    print {$fh} $content;
    return close($fh) ? 1 : 0;
};
$code{'file.make_path'} = sub {
    my $path = shift;
    make_path($path);
    return $path;
};

sub load_module {
    my ( $name, $source_name ) = @_;
    $source_name //= $name;
    my $path = "$root/src/$source_name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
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
load_module($ARG) for qw|
    opencv.track.overlap
    opencv.track.link
    opencv.track.pick
    opencv.face.crop-box
    opencv.video-tracks.finalize
    opencv.viewer.track-items
    opencv.cmd.view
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

sub face {
    my ( $x, $feature, $score ) = @ARG;
    return {
        'rect'      => [ $x, 10, 20, 20 ],
        'feature'   => $feature,
        'score'     => $score // 0.9,
        'sharpness' => 120,
        'pose'      => 0.95,
        'landmarks' => [ [ 1, 2 ], [ 3, 2 ], [ 2, 4 ], [ 1, 6 ], [ 3, 6 ] ],
    };
}

$data{'opencv.face.cosine_limit'} = 0.363;
my $overlap
    = $code{'opencv.track.overlap'}->( [ 0, 0, 20, 20 ], [ 10, 0, 20, 20 ] );
ok( abs( $overlap - 1 / 3 ) < 0.000001,
    'box overlap uses intersection over union'
);
ok( $code{'opencv.track.overlap'}->( [ 0, 0, 20, 20 ], [ 30, 0, 20, 20 ] )
        == 0,
    'disjoint boxes have no overlap'
);

my $linked = $code{'opencv.track.link'}->(
    {   0 => [ face( 0, [ 1, 0 ] ), face( 100, [ 0, 1 ] ) ],
        2 => [ face( 2, [ 1, 0 ] ), face( 102, [ 0, 1 ] ) ],
        4 => [ face( 104, [ 0, 1 ] ) ],
        6 => [ face( 6, [ 1, 0 ], 0.97 ), face( 106, [ 0, 1 ] ) ],
    },
    { 'step' => 2, 'gap' => 1, 'overlap' => 0.1 }
);
ok( $linked->{'mode'} eq 'true' && $linked->{'data'}->@* == 2,
    'overlap and cosine keep two identities in separate tracks'
);
my $track = $linked->{'data'}[0];
ok( $track->{'start-frame'} == 0
        && $track->{'end-frame'} == 6
        && keys( $track->{'frames'}->%* ) == 7,
    'a missed detection round bridges and fills every source frame'
);
ok( $track->{'frames'}{0}{'detected'}
        && $track->{'frames'}{2}{'detected'}
        && $track->{'frames'}{6}{'detected'}
        && !$track->{'frames'}{1}{'detected'}
        && !$track->{'frames'}{3}{'detected'}
        && !$track->{'frames'}{4}{'detected'}
        && !$track->{'frames'}{5}{'detected'},
    'detected and interpolated boxes stay explicitly marked'
);
ok( $track->{'frames'}{1}{'rect'}[0] == 1
        && $track->{'frames'}{3}{'rect'}[0] == 3
        && $track->{'frames'}{4}{'rect'}[0] == 4
        && $track->{'frames'}{5}{'rect'}[0] == 5,
    'interpolated boxes move linearly between detections'
);
ok( ref $track->{'frames'}{2}{'landmarks'} eq 'ARRAY'
        && !exists $track->{'frames'}{4}{'landmarks'},
    'landmarks remain attached only to detected frames'
);
ok( $track->{'embedding-frame'} == 6
        && join( ' ', $track->{'embedding'}->@* ) eq '1 0',
    'the best detection supplies the identity embedding reference'
);

my $unbridged = $code{'opencv.track.link'}->(
    { 0 => [ face( 0, [ 1, 0 ] ) ], 6 => [ face( 6, [ 1, 0 ] ) ] },
    { 'step' => 2, 'gap' => 1, 'overlap' => 0.1 }
);
ok( $unbridged->{'data'}->@* == 2,
    'a gap beyond the configured rounds starts a new track' );
my $no_overlap = $code{'opencv.track.link'}->(
    { 0 => [ face( 0, [ 1, 0 ] ) ], 2 => [ face( 80, [ 1, 0 ] ) ] },
    { 'step' => 2, 'gap' => 1, 'overlap' => 0.1 }
);
ok( $no_overlap->{'data'}->@* == 2,
    'identity similarity does not link boxes without overlap' );
my $wrong_identity = $code{'opencv.track.link'}->(
    { 0 => [ face( 0, [ 1, 0 ] ) ], 2 => [ face( 2, [ 0, 1 ] ) ] },
    { 'step' => 2, 'gap' => 1, 'overlap' => 0.1 }
);
ok( $wrong_identity->{'data'}->@* == 2,
    'box overlap does not override a failed cosine check' );

my $pick_track = {
    'frames' => {
        0  => { 'detected' => TRUE,  'frame-score' => 0.90 },
        1  => { 'detected' => TRUE,  'frame-score' => 0.99 },
        2  => { 'detected' => TRUE,  'frame-score' => 0.80 },
        10 => { 'detected' => TRUE,  'frame-score' => 0.95 },
        11 => { 'detected' => TRUE,  'frame-score' => 0.94 },
        20 => { 'detected' => TRUE,  'frame-score' => 0.70 },
        40 => { 'detected' => FALSE, 'frame-score' => 99 },
    },
};
my $picked = $code{'opencv.track.pick'}->( $pick_track, 3, 3 );
ok( join( ' ', $picked->@* ) eq '1 10 20',
    'best frames are score ranked, spread and returned in sequence order' );
ok( $code{'opencv.track.pick'}->( $pick_track, 5, 3 )->@* == 3,
    'neighbours and interpolated frames cannot fill extra pick slots'
);
ok( join( ' ', $code{'opencv.track.pick'}->( $pick_track, 3, 1 )->@* ) eq
        '1 10 11',
    'the minimum frame distance is configurable'
);

my $scratch = tempdir(
    'protocol-7-opencv' . '-video-tracks-test-XXXXXX',
    TMPDIR  => 1,
    CLEANUP => 1
);
my $crop_dir = "$scratch/track-frames";
make_path($crop_dir);
my $video_sum = 'A' x 77;
my $crop_sum  = 'C' x 77;
my $member    = "$video_sum.0.6";
open( my $png_fh, '>:raw', "$crop_dir/$member.png" ) or die $OS_ERROR;
print {$png_fh} "\x89PNG\r\n\x1a\nfake";
close $png_fh;
$code{'file.write'}->(
    "$crop_dir/$member.p7",
    $code{'format.inline-nested.encode'}->(
        [   [ 'format',         'protocol-7 opencv video track frame v1' ],
            [ 'member-key',     $member ],
            [ 'video-checksum', $video_sum ],
            [ 'source-path',    '/videos/source.mp4' ],
            [ 'track-index',    0 ],
            [ 'frame-index',    6 ],
            [ 'crop-checksum',  $crop_sum ],
            [ 'frame-score',    3.25 ],
        ]
    )
);
$data{'opencv.track_crop_dir'} = $crop_dir;
$code{'opencv.votes.read'}     = sub {
    return { 'up' => 3, 'down' => 1, 'drop' => 0, 'events' => 4 };
};
my $items = $code{'opencv.viewer.track-items'}->($video_sum);
ok( $items->{'mode'} eq 'true'
        && $items->{'data'}->@* == 1
        && $items->{'data'}[0]{'image-checksum'} eq $crop_sum
        && $items->{'data'}[0]{'votes'}{'up'} == 3,
    'track crop votes are read by crop checksum'
);
ok( $items->{'data'}[0]{'video'} eq '/videos/source.mp4'
        && $items->{'data'}[0]{'track'} == 0
        && $items->{'data'}[0]{'frame'} == 6,
    'the viewer detail names video, track and frame'
);
ok( $code{'opencv.viewer.track-items'}->( 'B' x 77 )->{'data'}->@* == 0,
    'the optional video checksum filters the track viewer source'
);

$code{'viewer.attach'} = sub {
    return { 'mode' => 'true', 'data' => 'TRACKSESSION' };
};
$code{'viewer.session.set-items'} = sub {
    @main::session_items = @{ $_[1] };
    return { 'mode' => 'true', 'data' => 'set' };
};
$code{'viewer.window.ensure'} = sub {
    return { 'mode' => 'false', 'data' => 'window test stub' };
};
my $view = $code{'opencv.cmd.view'}->( { 'args' => "tracks $video_sum" } );
ok( $view->{'mode'} eq 'size'
        && $view->{'data'} =~ m|^items : 1$|m
        && @main::session_items == 1
        && $main::session_items[0]{'crop-checksum'} eq $crop_sum,
    'opencv.view tracks attaches the filtered crop vote session'
);

{

    package Inline::Python;

    sub py_call_function {
        my ( $main, $function, $path, $requests, $output_size ) = @_;
        $main::crop_function = $function;
        $main::crop_path     = $path;
        @main::crop_requests
            = map { [ $_->[0], [ $_->[1]->@* ] ] } @$requests;
        $main::crop_out_size = $output_size;
        return [ map {"\x89PNG\r\n\x1a\nfinal-$_"} 0 .. $#$requests ];
    }
}

my $final_video_sum = 'D' x 77;
my $final_records   = "$scratch/final-records";
my $final_crops     = "$scratch/final-crops";
make_path($final_records);
$data{'opencv.record_dir'}               = $final_records;
$data{'opencv.track_crop_dir'}           = $final_crops;
$data{'opencv.cfg.face_crop_margin'}     = 0.6;
$data{'opencv.cfg.face_crop_size'}       = 32;
$data{'opencv.cfg.video_track_best'}     = 1;
$data{'opencv.cfg.video_track_distance'} = 3;
$code{'opencv.python.ensure'}            = sub { return TRUE };
$code{'chk-sum.bmw.strsum'}              = sub { return $crop_sum };
my $finalized = $code{'opencv.video-tracks.finalize'}->(
    {   'video-path'     => '/videos/final.mp4',
        'video-checksum' => $final_video_sum,
        'frame-count'    => 8,
        'frame-rate'     => 25,
        'last-frame'     => 2,
        'width'          => 100,
        'height'         => 100,
        'step'           => 2,
        'gap'            => 1,
        'settings'       => {},
        'sampled'        => {
            0 => [ face( 0, [ 1, 0 ], 0.90 ) ],
            2 => [ face( 2, [ 1, 0 ], 0.97 ) ],
        },
    }
);
ok( $finalized->{'mode'} eq 'true'
        && $finalized->{'data'}{'tracks'} == 1
        && $finalized->{'data'}{'crops'} == 1
        && $main::crop_function eq 'video_crop_frames'
        && $main::crop_path eq '/videos/final.mp4'
        && $main::crop_requests[0][0] == 2
        && $main::crop_out_size == 32,
    'finalization requests the picked crop from the full source video'
);
my $track_record = $code{'file.read'}
    ->( "$final_records/" . "$final_video_sum.tracks.p7" );
my $track_pairs  = $code{'format.inline-nested.decode'}->($track_record);
my %track_values = map { $ARG->[0] => $ARG->[1] } @$track_pairs;
ok( $track_values{'format'} eq 'protocol-7 opencv video face tracks v1'
        && $track_values{'video-checksum'} eq $final_video_sum
        && $track_values{'frame-count'} == 8
        && $track_values{'frame-rate'} == 25
        && $track_values{'track-count'} == 1
        && $track_values{'track.0.frame.1.detected'} == 0
        && $track_values{'track.0.frame.1.box'} eq '1 10 20 20'
        && !exists $track_values{'track.0.frame.1.landmarks'}
        && $track_values{'track.0.picks'} eq '2'
        && $track_values{'track.0.embedding-frame'} == 2,
    'the native video record contains metadata, interpolation and picks'
);
my $final_member      = "$final_video_sum.0.2";
my $final_crop_record = $code{'file.read'}->("$final_crops/$final_member.p7");
my $final_crop_pairs
    = $code{'format.inline-nested.decode'}->($final_crop_record);
my %final_crop_values = map { $ARG->[0] => $ARG->[1] } @$final_crop_pairs;
ok( $final_crop_values{'format'} eq 'protocol-7 opencv video track frame v1'
        && $final_crop_values{'video-checksum'} eq $final_video_sum
        && $final_crop_values{'track-index'} == 0
        && $final_crop_values{'frame-index'} == 2
        && $final_crop_values{'crop-checksum'} eq $crop_sum
        && -f "$final_crops/$final_member.png",
    'the picked frame receives a native crop record and a raw png'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,,,,,..,..,,,..,.,,,,.,,..,,,,,,,,.,,.,,,.,,..,,...,...,,,,,,.,,,,.,..,,.,,,
#JCNOU2PKBERIZK62DJ5RR7EZJZXRV2UHQYORMG3DDAYS42VVEFIIDUSB3VMBL5M4SF3FBEPXYP5T6
#\\\|BSZBBA2PVO3PMWUWDUBIAX6XEZ6UXWHJ75CGP3FZNQPAUKCDPND \ / AMOS7 \ YOURUM ::
#\[7]EEGWHG2O2CWUNC5ACJGXP3AGWJZFCLBKJZBR2U7LSNWSHFYFVEDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
