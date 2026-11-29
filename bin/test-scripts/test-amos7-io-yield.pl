#!/usr/bin/env perl
use v5.32;
use strict;
use warnings;
use English;

use Test::More;
use Digest::BMW;
use File::Spec;
use File::Path qw| make_path |;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use lib File::Spec->catdir( $RealBin, qw| .. .. data lib-path pm | );
use AMOS7::IO::Yield;

my $tmp  = tempdir( 'amos7-io-yield-XXXXXX', 'TMPDIR' => 1, 'CLEANUP' => 1 );
my $path = File::Spec->catfile( $tmp, 'generated.bin' );
open my $out, '>:raw', $path or die "write $path : $OS_ERROR";
my $content = join '', map { chr( $ARG % 251 ) x 97 } 0 .. 8192;
print {$out} $content or die "write $path : $OS_ERROR";
close $out            or die "close $path : $OS_ERROR";

open my $direct_fh, '<:raw', $path or die "read $path : $OS_ERROR";
my $direct = Digest::BMW->new(384);
$direct->addfile($direct_fh);
close $direct_fh;

open my $yield_fh, '<:raw', $path or die "read $path : $OS_ERROR";
my $io = AMOS7::IO::Yield->new(
    'path'    => $path,
    'sleeper' => sub { },
);
my $yield = Digest::BMW->new(384);
my $buf   = '';
my $bytes;

while ( defined( $bytes = $io->read( $yield_fh, \$buf ) ) and $bytes ) {
    $yield->add($buf);
    cmp_ok( $bytes, '<=', 8 * 1024 * 1024, 'read stays within chunk bounds' );
}
close $yield_fh;
is( $yield->digest, $direct->digest,
    'chunked yield checksum matches addfile' );

my $now = 0;
my @sleeps;
my $controller = AMOS7::IO::Yield->new(
    'clock'   => sub { return $now },
    'sleeper' => sub { push @sleeps, $ARG[0]; $now += $ARG[0] },
);
$controller->done( 64 * 1024, 0.01 ) for 1 .. 8;
my $quiet_delay = $controller->state->{'delay'};
$controller->done( 64 * 1024, 0.08 ) for 1 .. 6;
my $busy = $controller->state;
cmp_ok( $busy->{'delay'}, '>', $quiet_delay,
    'injected latency causes backoff' );
is( $busy->{'yielding'}, 'yes', 'state reports yielding under contention' );
cmp_ok( $busy->{'chunk'}, '>=', 64 * 1024,
    'backoff keeps the chunk minimum' );
cmp_ok(
    $busy->{'chunk'}, '<=',
    8 * 1024 * 1024,
    'backoff keeps the chunk maximum'
);

$controller->done( $controller->state->{'chunk'}, 0.005 ) for 1 .. 3000;
my $recovered = $controller->state;
is( $recovered->{'delay'},    0,    'quiet latency restores zero delay' );
is( $recovered->{'yielding'}, 'no', 'state reports recovery' );

$controller->done( 8 * 1024 * 1024, 1 ) for 1 .. 200;
cmp_ok( $controller->state->{'chunk'},
    '>=', 64 * 1024, 'sustained contention respects the chunk minimum' );
$controller->done( 64 * 1024, 0.00001 ) for 1 .. 1000;
cmp_ok(
    $controller->state->{'chunk'},
    '<=',
    8 * 1024 * 1024,
    'recovery respects the chunk maximum'
);

$controller->pause;
is( $controller->state->{'paused'}, 'yes', 'pause is visible in state' );
$controller->resume;
is( $controller->state->{'paused'}, 'no', 'resume clears paused state' );

my $shared_tick = 0;
my $shared;
$shared = AMOS7::IO::Yield->new(
    'fadvise' => 0,
    'clock'   => sub {
        return 0 if not $shared_tick++ % 2;
        return 0.01 * 65536 / $shared->{'chunk'};
    },
    'sleeper' => sub { },
);
my $learned;
foreach my $index ( 1 .. 12 ) {
    my $small_path = File::Spec->catfile( $tmp, "small-$index.bin" );
    open my $small_out, '>:raw', $small_path
        or die "write $small_path : $OS_ERROR";
    print {$small_out} 'x' x 65536;
    close $small_out;
    open my $small_fh, '<:raw', $small_path
        or die "read $small_path : $OS_ERROR";
    my $small_buf = '';
    $shared->read( $small_fh, \$small_buf );
    close $small_fh;
    $learned = $shared->state->{'baseline'} if $index == 8;
}
is( $learned, 0.01, 'shared controller learns over many small files' );
is( $shared->state->{'baseline'},
    $learned, 'shared controller retains its baseline across later files' );

my $device_now     = 0;
my @device_samples = (
    { 'read_bytes' => 0, 'write_bytes' => 0, 'ticks' => 0 },
    {   'read_bytes'  => 1_000_000_000,
        'write_bytes' => 0,
        'ticks'       => 2000
    },
    {   'read_bytes'  => 2_200_000_000,
        'write_bytes' => 0,
        'ticks'       => 4000
    },
);
my @own_samples = ( 0, 1_000_000_000, 1_800_000_000 );
my $device      = AMOS7::IO::Yield->new(
    'disk'      => 'sdd',
    'clock'     => sub { return $device_now },
    'sleeper'   => sub { },
    'diskstats' => sub { return shift @device_samples },
    'self_io'   => sub { return shift @own_samples },
);
$device->done( 64 * 1024, 0.01 );
$device_now = 2;
$device->done( 64 * 1024, 0.01 );
is( $device->state->{'busy'}, 1, 'lone reader keeps the device fully busy' );
is( $device->state->{'others_rate'},
    0, 'lone reader has no other device load' );
is( $device->state->{'delay'}, 0,
    'lone reader does not yield at full speed' );
$device_now = 4;
$device->done( 64 * 1024, 0.01 );
cmp_ok( $device->state->{'others_rate'},
    '>', 0, 'competitor load is measured separately' );
cmp_ok( $device->state->{'delay'},
    '>', 0, 'competitor load makes reader yield' );

my $sys_root = File::Spec->catdir( $tmp, 'sys' );
make_path(
    "$sys_root/dev/block",
    "$sys_root/block/sdd",
    "$sys_root/block/nvme0n1/nvme0n1p1",
    "$sys_root/block/mmcblk0/mmcblk0p1",
    "$sys_root/block/dm-3",
);
symlink '../../block/sdd',               "$sys_root/dev/block/8:0";
symlink '../../block/nvme0n1/nvme0n1p1', "$sys_root/dev/block/259:0";
symlink '../../block/mmcblk0/mmcblk0p1', "$sys_root/dev/block/179:0";
symlink '../../block/dm-3',              "$sys_root/dev/block/253:0";
open my $partition_out, '>', "$sys_root/block/nvme0n1/nvme0n1p1/partition";
print {$partition_out} "1\n";
close $partition_out;
open $partition_out, '>', "$sys_root/block/mmcblk0/mmcblk0p1/partition";
print {$partition_out} "1\n";
close $partition_out;
my $whole = AMOS7::IO::Yield->new(
    'path'     => $path,
    'sys_root' => $sys_root,
    'device'   => '8:0'
);
is( $whole->{'disk'}, 'sdd', 'whole disk keeps its own device name' );
my $nvme = AMOS7::IO::Yield->new(
    'path'     => $path,
    'sys_root' => $sys_root,
    'device'   => '259:0'
);
is( $nvme->{'disk'}, 'nvme0n1',
    'nvme partition resolves to its parent disk' );
my $mmc = AMOS7::IO::Yield->new(
    'path'     => $path,
    'sys_root' => $sys_root,
    'device'   => '179:0'
);
is( $mmc->{'disk'}, 'mmcblk0', 'mmc partition resolves to its parent disk' );
my $dm = AMOS7::IO::Yield->new(
    'path'     => $path,
    'sys_root' => $sys_root,
    'device'   => '253:0'
);
is( $dm->{'disk'}, 'dm-3', 'whole device mapper disk keeps its own name' );

my $cached_first = AMOS7::IO::Yield->new( 'sleeper' => sub { } );
$cached_first->done( 64 * 1024,                       0.00001 );
$cached_first->done( $cached_first->state->{'chunk'}, 0.01 ) for 1 .. 7;
is( $cached_first->state->{'baseline'},
    0.01, 'cached first sample does not become the baseline' );
is( $cached_first->state->{'delay'},
    0, 'cached first sample does not lock the controller into backoff' );

## tiny reads carry their fixed cost scaled to a whole chunk : no sample ##
my $tiny = AMOS7::IO::Yield->new( 'fadvise' => 0, 'sleeper' => sub { } );
$tiny->done( 1024, 0.01 ) for 1 .. 20;
is( $tiny->state->{'baseline'}, undef, 'tiny reads never set the baseline' );
is( $tiny->state->{'delay'},    0,     'tiny reads never cause a backoff' );

done_testing();

#,,..,,,,,...,,..,,,.,,,,,...,,,,,.,,,,..,,.,,..,,...,...,...,,,.,,,.,.,,,.,,,
#K55KHSGZHETZMV4R4UWHQITJWXS7DY465KB3LQO75U5QVGMEAOPET6PA4G2PQ5FLRPVGI4YJ4MWVU
#\\\|UWQLAASJWMSDOOSIBXBNVYGEWBKHDOEORWQGXYGCDHECXMLFFHP \ / AMOS7 \ YOURUM ::
#\[7]UXX56RVMXQCIS5U55JP26NQLIGHFYHMP2FBIOS2G6E4CCSZEAKCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
