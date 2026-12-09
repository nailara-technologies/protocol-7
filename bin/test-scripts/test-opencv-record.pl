#!/usr/bin/env perl
use v5.32;
use strict;
use warnings;
use English;

use File::Spec;
use File::Path qw| make_path |;
use File::Find;
use File::Temp qw| tempdir |;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;
use Test::More;

BEGIN {
    my $up_dir    = File::Spec->updir;
    my $root_path = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir( $RealBin, $up_dir, $up_dir )
        )
    );
    my $local_lib_path
        = File::Spec->catdir( $root_path, qw| data lib-path pm | );
    die "not found : $local_lib_path" if !-d $local_lib_path;
    unshift( @INC, $local_lib_path );
    $main::root_path = $root_path;
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our %code;
our %data;
our $python_calls = 0;

sub compile_module {
    my $module_name = shift;
    my $src_path
        = File::Spec->catfile( $main::root_path, 'src', $module_name );
    open( my $fh, '<', $src_path ) or die "cannot read $src_path : $!";
    my $src = join( '', <$fh> );
    close($fh);
    my $translated = p7_syntax__translate($src);
    my $cref       = eval "sub {\n# line 1 \"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR"
        if not defined $cref;
    $code{$module_name} = $cref;
    return $cref;
}

{

    package Inline::Python;

    sub py_call_function {
        $main::python_calls++;
        return {
            'detections' => [],
            'truncated'  => 0,
            'detector'   => 'stand-in',
            'model'      => 'stand-in-model',
            'width'      => 640,
            'height'     => 480,
        };
    }
}

my $temporary_dir = tempdir( CLEANUP => 1 );
my $record_dir    = File::Spec->catdir( $temporary_dir, 'records' );
my $crop_dir      = File::Spec->catdir( $temporary_dir, 'crops' );
my $image_path    = File::Spec->catfile( $temporary_dir, 'image.png' );
make_path($record_dir);
open( my $image_fh, '>', $image_path ) or die "image stand-in : $OS_ERROR";
print {$image_fh} "image stand-in\n";
close($image_fh);

%data = (
    'opencv' => {
        'model_dir'  => $temporary_dir,
        'record_dir' => $record_dir,
        'crop_dir'   => $crop_dir,
        'model'      => { 'file' => { 'yolo' => 'yolo.onnx' } },
    }
);

my @writes;
$code{'opencv.model.verify'}         = sub {1};
$code{'opencv.python.ensure'}        = sub {1};
$code{'opencv.image-sum'}            = sub {'IMAGE_SUM'};
$code{'chk-sum.bmw.filesum'}         = sub {'CROP_SUM'};
$code{'format.inline-nested.encode'} = sub {'native-record'};
$code{'file.write'}                  = sub {
    my ( $path, $content ) = @ARG;
    push @writes, $path;
    open( my $fh, '>', $path ) or die "record stand-in : $OS_ERROR";
    print {$fh} $content;
    close($fh);
    return 1;
};

compile_module($ARG)
    for qw| opencv.detect opencv.cmd.cats-detect opencv.cmd.faces-detect
    opencv.cmd.nsfw-detect |;

sub files_below_temporary_dir {
    my @paths;
    find( sub { push @paths, $File::Find::name if -f $ARG }, $temporary_dir );
    return [ sort @paths ];
}

my $initial_files = files_below_temporary_dir();
my $reply         = $code{'opencv.detect'}
    ->( 'cats', $image_path, { 'record' => 0, 'crop' => 0 } );
is( $reply->{'mode'}, 'true', 'record zero completes detection' );
ok( !exists $reply->{'data'}{'record_path'},
    'record zero omits the record path'
);
is( $reply->{'data'}{'record'},
    'native-record', 'record zero retains the native reply data' );
is( scalar @writes, 0, 'record zero never calls the record writer' );
is_deeply( files_below_temporary_dir(),
    $initial_files, 'record zero writes no files' );

foreach my $command (qw| cats faces nsfw |) {
    $reply = $code{"opencv.cmd.$command-detect"}
        ->( { 'args' => "$image_path record=0" } );
    is( $reply->{'mode'}, 'size', "$command command accepts record zero" );
    like(
        $reply->{'data'},
        qr/^record : none$/m,
        "$command command reports no record"
    );
}
is_deeply( files_below_temporary_dir(),
    $initial_files,
    'all non-recording commands leave the directory unchanged' );

$reply = $code{'opencv.cmd.cats-detect'}->( { 'args' => $image_path } );
my $expected_record = File::Spec->catfile( $record_dir, 'IMAGE_SUM.cats.p7' );
is( $reply->{'mode'}, 'size', 'default command completes detection' );
like(
    $reply->{'data'},
    qr/^\Qrecord : $expected_record\E$/m,
    'default command reports its record path'
);
is( scalar @writes, 1, 'default writes one record' );
open( my $record_fh, '<', $expected_record ) or die "record read : $OS_ERROR";
my $record_content = join( '', <$record_fh> );
close($record_fh);
is( $record_content, 'native-record',
    'default preserves the record content' );

my $calls_before_refusals = $python_calls;
$reply = $code{'opencv.cmd.cats-detect'}
    ->( { 'args' => "$image_path record=0 crop=1" } );
is( $reply->{'mode'}, 'false', 'record zero with crops is refused' );
is( $reply->{'data'},
    'record=0 does not allow crop=1 : crops are files',
    'crop refusal explains the file conflict'
);

foreach my $value ( '', qw| 2 yes 00 -1 | ) {
    $reply = $code{'opencv.cmd.cats-detect'}
        ->( { 'args' => "$image_path record=$value" } );
    is( $reply->{'mode'}, 'false', "record value [$value] is refused" );
    is( $reply->{'data'},
        'record expects 0 or 1',
        "record value [$value] gets a clear error"
    );
}
is( $python_calls, $calls_before_refusals,
    'invalid combinations refuse before python detection' );
is( scalar @writes, 1, 'refusals write no additional records' );

foreach my $command (qw| cats faces nsfw |) {
    $reply = $code{"opencv.cmd.$command-detect"}->( { 'args' => '' } );
    like( $reply->{'data'}, qr/record=0/,
        "$command usage lists record zero" );
}

done_testing();

#,,..,...,..,,.,.,.,.,,..,,,,,..,,.,,,.,,,..,,..,,...,.,.,,..,...,.,,,.,,,,.,,
#3PU5WTGRRWZYXWGR3EWWZIVORSJXKNDZP63GRASI5LDZBJZSPIYDUBK2Z2SAHMDEVMMGYTENQ3G5O
#\\\|RVW7OHDVEGI3FUPWM4YNCLGHR6T7FAUOLYTDUBTXW33QBNYLMYE \ / AMOS7 \ YOURUM ::
#\[7]HBNFOIKHM4FX55RXFHRN664SBPV5YYLC4QDQKL4JS72TDJOV7UBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
