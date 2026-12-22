#!/usr/bin/env perl
use v5.32;
use strict;
use warnings;
use English;

use File::Spec;
use File::Path qw| make_path |;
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
        return {
            'pages'    => 1,
            'repeats'  => 0,
            'selected' => [
                {   'page'      => 1,
                    'file'      => '000001.jpg',
                    'time'      => 1,
                    'score'     => 2,
                    'sharpness' => 3,
                    'glare'     => 0,
                    'skin'      => 0,
                    'corners'   => '0,0 1,0 1,1 0,1',
                }
            ],
            'repeat_records'      => [],
            'geometry_rejections' => [
                {   'file'   => '000002.jpg',
                    'reason' => 'axis deviation 25 degrees'
                }
            ],
        };
    }
}

my $temporary_dir = tempdir( CLEANUP => 1 );
my $sequence      = File::Spec->catdir( $temporary_dir, 'sequence' );
make_path($sequence);
my $jpeg = "\xff\xd8\xff\x00invalid utf8\xff\xd9";
open( my $index_fh, '>', "$sequence/index.p7" ) or die $OS_ERROR;
print {$index_fh} "format : test\n";
close($index_fh);
open( my $jpeg_fh, '>:raw', "$sequence/000001.jpg" ) or die $OS_ERROR;
print {$jpeg_fh} $jpeg;
close($jpeg_fh);

my @read_args;
my @logs;
$code{'opencv.python.ensure'} = sub {1};
$code{'base.time.steady'}     = sub {13};
$code{'base.logs'}            = sub { push @logs, [@ARG]; return 1 };
$code{'file.make_path'}       = sub {
    my ( $path, $mode ) = @ARG;
    mkdir( $path, $mode ) or die $OS_ERROR;
    return $path;
};
$code{'file.read'} = sub {
    push @read_args, [@ARG];
    open( my $fh, '<:raw', $ARG[0] ) or return undef;
    my $content = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> };
    close($fh);
    return $content;
};
$code{'file.put_bin'} = sub {
    open( my $fh, '>:raw', $ARG[0] ) or return 0;
    print {$fh} $ARG[1];
    return close($fh);
};
$code{'format.inline-nested.encode'} = sub {'native record'};
$code{'file.write'}                  = sub {
    open( my $fh, '>', $ARG[0] ) or return 0;
    print {$fh} $ARG[1];
    return close($fh);
};

compile_module('opencv.pages.run');
my $reply = $code{'opencv.pages.run'}->($sequence);
is( $reply->{'mode'},   'true', 'binary jpeg copies complete' );
is( $read_args[0]->[1], ':raw', 'jpeg read bypasses utf8 decoding' );
open( my $copy_fh, '<:raw', "$sequence/pages/0001.jpg" ) or die $OS_ERROR;
my $copy = do { local $INPUT_RECORD_SEPARATOR = undef; <$copy_fh> };
close($copy_fh);
is( $copy, $jpeg, 'copied jpeg bytes are unchanged' );
is( ( CORE::stat("$sequence/pages") )[2] & 07777,
    0750, 'page directory is group readable' );
is( ( CORE::stat("$sequence/pages/0001.jpg") )[2] & 07777,
    0640, 'page jpeg is group readable' );
is( ( CORE::stat("$sequence/pages/pages.p7") )[2] & 07777,
    0640, 'page record is group readable' );
my $geometry_logged = grep {
            $ARG->[1] =~ m|geometry rejected|
        and $ARG->[3] eq 'axis deviation 25 degrees'
} @logs;
ok( $geometry_logged, 'geometry rejection reason reaches the zenka log' );

@logs = ();
my @command_replies;
$code{'base.callback.cmd_reply'}
    = sub { push @command_replies, [@ARG]; return 1 };
my $wait_calls = 0;
$code{'base.waitpid'} = sub {
    return 0 if $wait_calls++;
    $CHILD_ERROR = 1 << 8;
    return 4242;
};
$code{'base.zenki.resume_ondemand_timeout'} = sub {1};
compile_module('opencv.parent.cmd.batch-result');
compile_module('opencv.handler.sig_chld.batch');

%data = (
    'opencv' => {
        'child' => { 'pid' => 4242 },
        'batch' => {
            'job' => {
                'operation' => 'pages',
                'reply_id'  => 77,
            },
        },
    },
);
$reply = $code{'opencv.parent.cmd.batch-result'}->(
    { 'param' => { 'mode' => 'false' }, 'data' => 'page source missing' } );
is( $reply->{'mode'}, 'true', 'child error reaches the parent handler' );
$code{'opencv.handler.sig_chld.batch'}->();
is( scalar @command_replies,  1,  'finished child sends one deferred reply' );
is( $command_replies[0]->[0], 77, 'reply uses the original caller id' );
is( $command_replies[0]->[1]->{'mode'},
    'false', 'nonzero exit makes the reply fail' );
is( $command_replies[0]->[1]->{'data'},
    'page source missing : child exit 1',
    'reply contains child error and exit code'
);
my $exit_logged
    = grep { $ARG->[1] =~ m|exit %d| and ( $ARG->[3] // 0 ) == 1 } @logs;
ok( $exit_logged, 'child exit code reaches the zenka log' );

my $second_sequence = File::Spec->catdir( $temporary_dir, 'second' );
make_path($second_sequence);
open( $index_fh, '>', "$second_sequence/index.p7" ) or die $OS_ERROR;
print {$index_fh} "format : test\n";
close($index_fh);
%data = ();
$code{'opencv.base.fork_batch_child'}
    = sub { $data{'opencv'}{'child'}{'pid'} = 4243; return 1 };
compile_module('opencv.cmd.pages');
$reply = $code{'opencv.cmd.pages'}
    ->( { 'args' => $second_sequence, 'reply_id' => 88 } );
is( $reply->{'mode'}, 'deferred', 'page command waits for child completion' );
is( $data{'opencv'}{'batch'}{'job'}{'reply_id'},
    88, 'page command retains the caller reply id' );

done_testing();

#,,.,,,.,,,..,,,,,...,,..,,.,,,..,...,,,.,.,.,..,,...,..,,...,,,.,,.,,..,,.,,,
#OEVI6GUB2C6B3KXKUZ7HHDEA5OBYXXEVORVNDQ3J6C7YY4VCY7EZS4A7DKDH6OHTSAANYY2JGY2PM
#\\\|3AYX3PXWLPDQKCFE46YLL6YPGIBWQIO4UHJ77DMZHRRAIEXKDCD \ / AMOS7 \ YOURUM ::
#\[7]OVHVPDGCGT5XBZ3VL6CIMWNZAC3PUGJDOMVZO5KDWBUYTTZHJ2CA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
