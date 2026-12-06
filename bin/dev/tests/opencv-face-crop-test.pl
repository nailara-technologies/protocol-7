#!/usr/bin/perl
## [:< ##
## standalone opencv face crop geometry tests [ no zenka ] ##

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
load_module($_) for qw|
    opencv.face.crop-box
    opencv.faces.extract
    opencv.viewer.crop-items
    opencv.cmd.view
    opencv.batch-extract.run
    opencv.batch-extract.step
    |;
my ( $pass, $fail ) = ( 0, 0 );

sub box_is {
    my ( $label, $rect, $width, $height, $margin, $expected ) = @_;
    my $box
        = $code{'opencv.face.crop-box'}->( $rect, $width, $height, $margin );
    my $actual = defined $box ? join( ' ', $box->@* ) : 'undef';
    if ( $actual eq $expected ) {
        $pass++;
        print "ok     - $label\n";
    } else {
        $fail++;
        print "NOT OK - $label : got $actual : expected $expected\n";
    }
}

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

{

    package Inline::Python;

    sub py_call_function {
        my ( $main, $function, $path, $boxes, $output_size ) = @_;
        $main::python_calls++;
        @main::boxes_seen       = map { [@$_] } @$boxes;
        $main::output_size_seen = $output_size;
        return [ map {"\x89PNG\r\n\x1a\nfake-$_"} 0 .. $#$boxes ];
    }
}

box_is(
    'margin expands around the rect centre',
    [ 40, 30, 20, 20 ],
    100, 100, 0.6, '28 18 44 44'
);
box_is(
    'the longest rect side determines the square',
    [ 30, 20, 20, 40 ],
    120, 100, 0.5, '0 0 80 80'
);
box_is(
    'a right edge box shifts inside without shrinking',
    [ 90, 30, 20, 20 ],
    120, 100, 0.6, '76 18 44 44'
);
box_is(
    'a bottom edge box shifts inside without shrinking',
    [ 30, 85, 20, 30 ],
    100, 100, 0.5, '10 40 60 60'
);
box_is(
    'an oversized square shrinks first and stays centred on the face',
    [ 45, 15, 20, 20 ],
    100, 40, 0.6, '35 0 40 40'
);
box_is(
    'negative edges clamp to the image origin',
    [ -5, -10, 20, 20 ],
    100, 100, 0.6, '0 0 44 44'
);
box_is(
    'a tiny image remains one bounded square',
    [ 0, 0, 10, 10 ],
    10, 10, 0.6, '0 0 10 10'
);
box_is(
    'zero margin still centres a square on a wide rect',
    [ 10, 20, 30, 10 ],
    100, 80, 0, '10 10 30 30'
);

my $invalid
    = $code{'opencv.face.crop-box'}->( [ 1, 2, 0, 3 ], 10, 10, 0.6 );
if ( not defined $invalid ) {
    $pass++;
    print "ok     - invalid rect geometry is rejected\n";
} else {
    $fail++;
    print "NOT OK - invalid rect geometry is rejected\n";
}

my $scratch = tempdir(
    'protocol-7-opencv' . '-face-crop-test-XXXXXX',
    TMPDIR  => 1,
    CLEANUP => 1
);
my $record_dir = "$scratch/records";
my $crop_dir   = "$scratch/faces";
my $source     = "$scratch/source.png";
make_path($record_dir);
my $sum = 'A' x 77;
$data{'opencv.record_dir'}           = $record_dir;
$data{'opencv.face_crop_dir'}        = $crop_dir;
$data{'opencv.cfg.face_crop_margin'} = 0.6;
$data{'opencv.cfg.face_crop_size'}   = 64;
$code{'opencv.image-sum'}            = sub { return $sum };
$code{'opencv.python.ensure'}        = sub { return 5 };
$code{'chk-sum.bmw.strsum'}          = sub { return 'C' x 77 };
$code{'opencv.votes.read'}           = sub {
    return { 'up' => 7, 'down' => 0, 'drop' => 0, 'events' => 1 };
};
$code{'file.write'}->( $source, 'source' );
$code{'file.write'}->(
    "$record_dir/$sum.faces.p7",
    $code{'format.inline-nested.encode'}->(
        [   [ 'format',            'protocol-7 opencv detection v1' ],
            [ 'image-checksum',    $sum ],
            [ 'source-path',       $source ],
            [ 'image-size',        '100 100' ],
            [ 'detection.0.rect',  '40 30 20 20' ],
            [ 'detection.0.score', '0.91' ],
            [ 'detection.1.rect',  '90 30 20 20' ],
            [ 'detection.1.score', '0.82' ],
        ]
    )
);

my $extracted = $code{'opencv.faces.extract'}->($sum);
ok( $extracted->{'mode'} eq 'true'
        && $extracted->{'data'}->{'extracted'} == 2
        && $main::python_calls == 1
        && @main::boxes_seen == 2
        && $main::output_size_seen == 64,
    'extraction sends every pending crop box to one python call'
);
ok( join( ' ', $main::boxes_seen[0]->@* ) eq '28 18 44 44'
        && join( ' ', $main::boxes_seen[1]->@* ) eq '56 18 44 44',
    'extraction uses the tested crop geometry for every detection'
);
ok( -f "$crop_dir/$sum.0.png"
        && -f "$crop_dir/$sum.0.p7"
        && -f "$crop_dir/$sum.1.png"
        && -f "$crop_dir/$sum.1.p7",
    'each member key receives one png and one native record'
);
my $crop_record = $code{'file.read'}->("$crop_dir/$sum.0.p7");
my $crop_pairs  = $code{'format.inline-nested.decode'}->($crop_record);
my %crop_values = map { $ARG->[0] => $ARG->[1] } @$crop_pairs;
ok( $crop_values{'format'} eq 'protocol-7 opencv face crop v1'
        && $crop_values{'member-key'} eq "$sum.0"
        && $crop_values{'image-checksum'} eq $sum
        && $crop_values{'source-path'} eq $source
        && $crop_values{'detection-index'} == 0
        && $crop_values{'rect'} eq '40 30 20 20'
        && $crop_values{'margin'} == 0.6
        && $crop_values{'crop-box'} eq '28 18 44 44'
        && $crop_values{'output-size'} eq '64 64'
        && $crop_values{'detection-score'} == 0.91
        && $crop_values{'crop-checksum'} eq 'C' x 77,
    'the native crop record retains all required source and crop fields'
);
my $skipped = $code{'opencv.faces.extract'}->($sum);
ok( $skipped->{'mode'} eq 'true'
        && $skipped->{'data'}->{'extracted'} == 0
        && $skipped->{'data'}->{'skipped'} == 2
        && $main::python_calls == 1,
    'complete crop pairs are stored once and skipped on a repeat'
);
my $items = $code{'opencv.viewer.crop-items'}->();
ok( $items->{'mode'} eq 'true' && $items->{'data'}->@* == 2,
    'the viewer loads every complete crop record'
);
my $item = $items->{'data'}[0];
ok( $item->{'image-checksum'} eq 'C' x 77
        && $item->{'source-image-checksum'} eq $sum
        && $item->{'source-image'} eq $source
        && $item->{'member-key'} eq "$sum.0"
        && $item->{'path'} eq "$crop_dir/$sum.0.png"
        && $item->{'votes'}->{'up'} == 7,
    'crop votes use the crop checksum and details name the source image'
);

$code{'viewer.attach'} = sub {
    return { 'mode' => 'true', 'data' => 'CROPSESSION' };
};
$code{'viewer.session.set-items'} = sub {
    @main::session_items = @{ $_[1] };
    return { 'mode' => 'true', 'data' => 'set' };
};
$code{'viewer.window.ensure'} = sub {
    return { 'mode' => 'false', 'data' => 'window test stub' };
};
my $view = $code{'opencv.cmd.view'}->( { 'args' => 'crops' } );
ok( $view->{'mode'} eq 'size'
        && $view->{'data'} =~ m|^items : 2$|m
        && $view->{'data'} !~ m|listing : active|
        && @main::session_items == 2
        && $main::session_items[0]->{'image-checksum'} eq 'C' x 77,
    'opencv.view crops attaches the crop source directly'
);

$code{'opencv.memory-available'} = sub { return 4096 };
$code{'base.interval.next'}      = sub {
    push @main::interval_types, $_[0]->{'type'};
    return 0.01;
};
$code{'event.add_timer'} = sub {
    push @main::timer_handlers, $_[0]->{'handler'};
    return 5;
};
$code{'base.log'}  = sub { return 5 };
$code{'base.logs'} = sub { return 5 };
$code{'base.exit'} = sub { die 'unexpected batch exit' };
my $batch = $code{'opencv.batch-extract.run'}->();
$code{'opencv.batch-extract.step'}->();
ok( $batch->{'mode'} eq 'true'
        && $main::timer_handlers[0] eq 'opencv.batch-extract.step'
        && $main::timer_handlers[-1] eq 'opencv.batch.finish'
        && !exists $data{'opencv.batch.state'},
    'the scratch batch schedules its steps and completion through timers'
);
ok( join( ',', @main::interval_types ) eq
        'opencv-extract-step,opencv-extract-finish',
    'the scratch batch uses configured interval types and skips saved crops'
);

$data{'opencv.batch.state'} = {
    'records'   => ['pending'],
    'processed' => 0,
    'total'     => 1,
};
@main::interval_types = ();
$code{'opencv.memory-available'} = sub { return 0 };
$code{'opencv.batch-extract.step'}->();
ok( $main::interval_types[0] eq 'opencv-memory-wait'
        && $main::timer_handlers[-1] eq 'opencv.batch-extract.step'
        && $data{'opencv.batch.state'}->{'processed'} == 0
        && $data{'opencv.batch.state'}->{'records'}->@* == 1,
    'low memory defers the record without running extraction'
);
delete $data{'opencv.batch.state'};

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,,,,,,.,.,.,,..,...,,..,...,,.,,..,,,,.,,..,..,,...,...,,..,,,.,,.,,,,,,,,,,
#H5VTNJJXM5TZNISHTCBY66FC27D2BTRKRDG7266FBMQDAVQMMMMA5A22FF36N2PQM4LBIAPDDAZZI
#\\\|APGCAQBOF4AICQIGPMMSCBMLL5NSGXAAZ6HWI42RXFBKOU4SITQ \ / AMOS7 \ YOURUM ::
#\[7]3LTQY64P5TJBGONY77LFLXG34XOCQ6WFOH47DASMQXACMKQWDQAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
