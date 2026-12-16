#!/usr/bin/env perl

use v5.32.0;
use strict;
use English;
use warnings;

## regular files stand in for devices, including all failures and timing.

use FindBin qw| $RealBin |;
use lib "$RealBin/../../data/lib-path/pm";
use File::Temp               qw| tempdir |;
use Errno                    qw| EAGAIN EACCES ENXIO ENODEV EIO |;
use AMOS7::N7FS::Sum         qw| bmw384_bytes |;
use AMOS7::VerifyMap         qw| new_map cell_bounds |;
use AMOS7::VerifyMap::Reader qw| open_reader |;

my ( $pass, $fail ) = ( 0, 0 );
my $directory = tempdir(
    DIR     => "$RealBin/../../data/scratchpad",
    CLEANUP => 1
);
my $fixtures = 0;

sub ok ($$) {
    my ( $condition, $label ) = @ARG;
    $condition ? $pass++ : $fail++;
    say $condition ? 'ok   - ' : 'FAIL - ', $label;
}

sub dies ($$) {
    my ( $code, $label ) = @ARG;
    my $result = eval { $code->(); 1 };
    ok( !$result && $EVAL_ERROR, $label );
    say "       expected refusal, got success" if $result;
}

sub fixture {
    my $bytes = shift;
    my $path  = "$directory/reader-fixture-" . $fixtures++;
    open my $fh, '>:raw', $path or die "$path : $OS_ERROR";
    print {$fh} $bytes;
    close $fh or die "$path : $OS_ERROR";
    return $path;
}

sub file_bytes {
    my $path = shift;
    open my $fh, '<:raw', $path or die "$path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR;
    my $bytes = <$fh>;
    close $fh or die "$path : $OS_ERROR";
    return $bytes;
}

sub test_reader {
    my ( $bytes, %opt ) = @ARG;
    my $path = fixture($bytes);
    my $map  = new_map(
        'name' => 'reader.test',
        'size' => length($bytes),
        'side' => $opt{'side'} // 1,
    );
    my $reader = open_reader(
        'path'       => $path,
        'map'        => $map,
        'direct'     => 0,
        'block_size' => 16,
        'alignment'  => 1,
        %opt,
    );
    return ( $reader, $map, $path );
}

sub zero_random {
    return sub {0};
}

sub source_reader {
    my ( $source, $maximum, $observed ) = @ARG;
    return sub {
        my %request = @ARG;
        push @{$observed}, [ @request{qw| offset length |} ]
            if defined $observed;
        return substr $source, $request{'offset'},
            $request{'length'} < $maximum ? $request{'length'} : $maximum;
    };
}

my $uneven = join '', map { chr( ( $ARG * 37 ) % 256 ) } 0 .. 1002;
my ( $reader, $map, $path ) = test_reader( $uneven, 'side' => 4 );
my @expected = map {
    my ( $offset, $length ) = cell_bounds( $map, $ARG );
    bmw384_bytes( substr $uneven, $offset, $length );
} 0 .. 15;
my %expected = map { $ARG => $expected[$ARG] } 0 .. 15;
my $result   = $reader->read_pass(
    'random'   => zero_random(),
    'cells'    => 16,
    'expected' => \%expected,
);
my $exact = @{ $result->{'cells'} } == 16;
foreach my $cell ( @{ $result->{'cells'} } ) {
    my $id = $cell->{'cell'};
    $exact = 0
        if $cell->{'outcome'} ne 'ok'
        || $cell->{'bytes'} != length(
        substr $uneven,
        [ cell_bounds( $map, $id ) ]->[0],
        [ cell_bounds( $map, $id ) ]->[1]
        )
        || $cell->{'checksum'} ne $expected{$id}
        || $cell->{'comparison'} ne 'match';
}
ok( $exact,
          'unaligned borders and the final '
        . 'cell checksum exactly their bytes' );
ok( $result->{'direct'} eq 'no'
        && $result->{'cells'}->[15]->{'direct'} eq 'no',
    'an explicitly cached pass reports direct no at pass and cell level'
);
ok( file_bytes($path) eq $uneven,
    'cached verification leaves the file unchanged' );
$reader->close;

my ( $short_reader, $short_map ) = test_reader($uneven);
my @short_requests;
my $short = $short_reader->read_pass(
    'random'       => zero_random(),
    'cells'        => 1,
    'block_reader' => source_reader( $uneven, 3, \@short_requests ),
);
ok( @short_requests > 16
        && $short->{'cells'}->[0]->{'checksum'} eq bmw384_bytes($uneven),
    'short reads continue at the right offset until each block is complete'
);
$short_reader->close;

my $readable_data = 'readable without an independent truth claim';
my ( $readable_reader, $readable_map ) = test_reader($readable_data);
my $readable = $readable_reader->read_pass(
    'random' => zero_random(),
    'cells'  => 1,
);
ok( $readable->{'cells'}->[0]->{'comparison'} eq 'readable'
        && $readable->{'cells'}->[0]->{'recorded'} eq 'good'
        && $readable_map->{'cells'}->[0]->{'state'} eq 'good',
    'a readable cell without an expected '
        . 'checksum is recorded as readable good'
);
$readable_reader->close;

my $wrong_data = join '', map { chr( 65 + $ARG ) } 0 .. 63;
my ( $wrong_reader, $wrong_map ) = test_reader( $wrong_data, 'side' => 2 );
my $wrong = $wrong_reader->read_pass(
    'random'   => zero_random(),
    'cells'    => 2,
    'expected' => {
        0 => bmw384_bytes('different bytes'),
        1 => bmw384_bytes( substr $wrong_data, 16, 16 ),
    },
);
ok( $wrong->{'cells'}->[0]->{'comparison'} eq 'mismatch'
        && $wrong_map->{'cells'}->[0]->{'state'} eq 'suspect'
        && $wrong_map->{'cells'}->[1]->{'state'} eq 'good',
    'expected checksums distinguish wrong cells from matching cells'
);
my %drawn = map { $ARG->{'cell'} => 1 } @{ $wrong->{'cells'} };
ok( keys(%drawn) == 2, 'a pass never draws the same cell twice' );
$wrong_reader->close;

my ( $retry_reader, $retry_map ) = test_reader($wrong_data);
my $retry_calls = 0;
my $retry       = $retry_reader->read_pass(
    'random'       => zero_random(),
    'cells'        => 1,
    'max_retries'  => 2,
    'block_reader' => sub {
        my %request = @ARG;
        return ( undef, EAGAIN ) if !$retry_calls++;
        return substr $wrong_data, $request{'offset'}, $request{'length'};
    },
);
ok( $retry->{'cells'}->[0]->{'outcome'} eq 'ok'
        && $retry->{'cells'}->[0]->{'retries'} == 1
        && $retry_calls == 5,
    'a transient read error is retried and counted once'
);
$retry_reader->close;

my ( $error_reader, $error_map ) = test_reader( $wrong_data, 'side' => 2 );
my $error_calls = 0;
my $error       = $error_reader->read_pass(
    'random'       => zero_random(),
    'cells'        => 2,
    'max_retries'  => 2,
    'block_reader' => sub {
        my %request = @ARG;
        if ( $request{'offset'} < 16 ) {
            $error_calls++;
            return ( undef, EACCES );
        }
        return substr $wrong_data, $request{'offset'}, $request{'length'};
    },
);
ok( $error_calls == 3
        && $error->{'cells'}->[0]->{'outcome'} eq 'error'
        && $error->{'cells'}->[0]->{'errno'} == EACCES
        && $error->{'cells'}->[1]->{'outcome'} eq 'ok',
    'a persistent error has bounded retries and the next cell goes on'
);
ok( $error_map->{'cells'}->[0]->{'state'} eq 'suspect'
        && $error->{'cells'}->[0]->{'recorded'} eq 'suspect',
    'a cell that gives no data is suspect'
);
$error_reader->close;

my $now = 100;
my ( $stall_reader, $stall_map ) = test_reader(
    $wrong_data,
    'side'  => 2,
    'clock' => sub {$now},
);
my $stall = $stall_reader->read_pass(
    'random'       => zero_random(),
    'cells'        => 4,
    'stall_ms'     => 10,
    'block_reader' => sub {
        my %request = @ARG;
        $now += 0.025 if $request{'offset'} < 16;
        return substr $wrong_data, $request{'offset'}, $request{'length'};
    },
);
ok( $stall->{'cells'}->[0]->{'outcome'} eq 'stalled'
        && $stall->{'cells'}->[0]->{'milliseconds'} >= 25
        && $stall->{'cells'}->[0]->{'slowest_ms'} >= 25
        && $stall->{'cells'}->[0]->{'checksum'} eq
        bmw384_bytes( substr $wrong_data, 0, 16 ),
    'a stalled cell reports total and slowest-block time and exact read bytes'
);
ok( $stall_map->{'cells'}->[0]->{'state'} eq 'suspect'
        && @{ $stall->{'cells'} } == 4,
    'a suspect cell is not read again in the same pass'
);
$stall_reader->close;

foreach my $gone_errno ( ENXIO, ENODEV, EIO ) {
    my ( $gone_reader, $gone_map ) = test_reader( $wrong_data, 'side' => 2 );
    my $gone_calls = 0;
    my $gone       = $gone_reader->read_pass(
        'random'       => zero_random(),
        'cells'        => 2,
        'block_reader' => sub {
            my %request = @ARG;
            ## once away, nothing answers any more ##
            if ( $gone_calls || $request{'offset'} >= 16 ) {
                $gone_calls++;
                return ( undef, $gone_errno );
            }
            return substr $wrong_data, $request{'offset'}, $request{'length'};
        },
    );
    ok( $gone->{'outcome'} eq 'device_gone'
            && $gone->{'cells'}->[-1]->{'errno'} == $gone_errno
            && ( $gone_calls == 1 || $gone_errno == EIO )
            && $gone_map->{'cells'}->[1]->{'state'} eq 'unknown'
            && $gone_map->{'cells'}->[0]->{'state'} eq 'good',
        "device loss errno $gone_errno ends the pass without a suspect cell"
    );
    $gone_reader->close;
}

$now = 200;
my ( $time_reader, $time_map )
    = test_reader( $uneven, 'clock' => sub {$now}, );
my $time = $time_reader->read_pass(
    'random'       => zero_random(),
    'cells'        => 1,
    'time_budget'  => 0.010,
    'block_reader' => sub {
        my %request = @ARG;
        $now += 0.004;
        return substr $uneven, $request{'offset'}, $request{'length'};
    },
);
ok( $time->{'outcome'} eq 'time_budget'
        && $time->{'cells'}->[0]->{'error'} eq 'time_budget'
        && $time->{'bytes_read'} == 48
        && $now - 200 <= 0.014
        && $time_map->{'cells'}->[0]->{'state'} eq 'unknown',
    'time budget returns partial work after no more than one block overrun'
);
$time_reader->close;

my ( $byte_reader, $byte_map ) = test_reader($uneven);
my $byte = $byte_reader->read_pass(
    'random'       => zero_random(),
    'cells'        => 1,
    'byte_budget'  => 20,
    'block_reader' => source_reader( $uneven, 16 ),
);
ok( $byte->{'outcome'} eq 'byte_budget'
        && $byte->{'bytes_read'} == 32
        && $byte->{'bytes_read'} <= 20 + 16
        && $byte_map->{'cells'}->[0]->{'state'} eq 'unknown',
    'byte budget overruns by at most one block and does not mark a suspect'
);
$byte_reader->close;

my ( $stop_reader, $stop_map ) = test_reader($uneven);
my $stop_calls = 0;
my $stop       = $stop_reader->read_pass(
    'random'       => zero_random(),
    'cells'        => 1,
    'stop'         => sub { ++$stop_calls > 1 },
    'block_reader' => source_reader( $uneven, 16 ),
);
ok( $stop->{'outcome'} eq 'stopped'
        && $stop->{'bytes_read'} == 32
        && $stop_calls == 2
        && $stop_map->{'cells'}->[0]->{'state'} eq 'unknown',
    'the stop callback runs between blocks and preserves prior results'
);
$stop_reader->close;

$now = 300;
my @slept;
my ( $rate_reader, undef ) = test_reader(
    $wrong_data,
    'side'    => 2,
    'clock'   => sub {$now},
    'sleeper' => sub { push @slept, $ARG[0]; $now += $ARG[0] },
);
my $rate = $rate_reader->read_pass(
    'random'       => zero_random(),
    'cells'        => 2,
    'rate_mb_s'    => 1,
    'block_reader' => source_reader( $wrong_data, 16 ),
);
my $slept_total = 0;
$slept_total += $ARG foreach @slept;
ok( @slept == 1
        && $slept_total > 0.000015
        && $slept_total < 0.000017
        && $rate->{'outcome'} eq 'ok'
        && $rate->{'elapsed_ms'} == 1
        && !grep( { $ARG->{'milliseconds'} } @{ $rate->{'cells'} } ),
    'rate limiting paces later blocks by bytes already read'
);
$rate_reader->close;

$now   = 400;
@slept = ();
my ( $rate_limit_reader, $rate_limit_map ) = test_reader(
    substr( $wrong_data, 0, 48 ),
    'clock'   => sub {$now},
    'sleeper' => sub { push @slept, $ARG[0]; $now += $ARG[0] },
);
my $rate_limit = $rate_limit_reader->read_pass(
    'random'       => zero_random(),
    'cells'        => 2,
    'rate_mb_s'    => 1,
    'time_budget'  => 0.000020,
    'block_reader' => source_reader( $wrong_data, 16 ),
);
ok( $rate_limit->{'outcome'} eq 'time_budget'
        && $rate_limit->{'bytes_read'} == 32
        && $now - 400 <= 0.000020001
        && @slept == 2
        && $rate_limit_map->{'cells'}->[0]->{'state'} eq 'unknown',
    'rate sleeps are capped by the remaining time budget'
);
$rate_limit_reader->close;

my ( $empty_reader, $empty_map ) = test_reader( 'abc', 'side' => 2 );
my $empty_calls = 0;
my $empty       = $empty_reader->read_pass(
    'random'       => zero_random(),
    'cells'        => 4,
    'block_reader' => sub {
        $empty_calls++;
        my %request = @ARG;
        return substr 'abc', $request{'offset'}, $request{'length'};
    },
);
my $empty_ok = grep {
           $ARG->{'cell_bytes'} == 0
        && $ARG->{'bytes'} == 0
        && $ARG->{'outcome'} eq 'ok'
        && $ARG->{'checksum'} eq bmw384_bytes('')
} @{ $empty->{'cells'} };
ok( $empty_ok == 1 && $empty_calls == 3 && @{ $empty->{'cells'} } == 4,
    'an empty final cell is checksummed without a device read'
);
$empty_reader->close;

my $mismatch_path = fixture('four');
my $mismatch_map  = new_map( 'name' => 'wrong.size', 'size' => 5 );
dies( sub { open_reader( 'path' => $mismatch_path, 'map' => $mismatch_map ) },
    'a file size different from the map size is refused' );

my $link_path = "$directory/reader-link";
symlink $mismatch_path, $link_path or die "symlink : $OS_ERROR";
my $link_map = new_map( 'name' => 'link.size', 'size' => 4 );
dies( sub { open_reader( 'path' => $link_path, 'map' => $link_map ) },
    'the no-follow open refuses a symbolic link' );

my $direct_bytes = join '', map { chr( ( $ARG * 19 ) % 256 ) } 0 .. 4999;
my $direct_path  = fixture($direct_bytes);
my $direct_map   = new_map(
    'name' => 'direct.test',
    'size' => length($direct_bytes),
    'side' => 2,
);
my $direct_reader = open_reader(
    'path' => $direct_path,
    'map'  => $direct_map,
);
my %direct_expected = map {
    my ( $offset, $length ) = cell_bounds( $direct_map, $ARG );
    $ARG => bmw384_bytes( substr $direct_bytes, $offset, $length );
} 0 .. 3;
my $direct = $direct_reader->read_pass(
    'random'   => zero_random(),
    'cells'    => 4,
    'expected' => \%direct_expected,
);
my $direct_exact = @{ $direct->{'cells'} } == 4;
foreach my $cell ( @{ $direct->{'cells'} } ) {
    $direct_exact = 0
        if $cell->{'outcome'} ne 'ok'
        || $cell->{'checksum'} ne $direct_expected{ $cell->{'cell'} };
}
ok( $direct_exact,
    'the native reader handles direct or cached unaligned cells' );
ok( $direct->{'direct'} eq 'yes' || $direct->{'direct'} eq 'no',
    'the native pass explicitly reports whether direct reads were used'
);
say "info - native regular-file pass direct => $direct->{'direct'}";
ok( file_bytes($direct_path) eq $direct_bytes,
    'the native read-only pass leaves every file byte unchanged' );
$direct_reader->close;

## what a worn stick does ##
{
    my $content = join '', map { chr( $ARG % 251 ) } 0 .. 63;
    my %sum = map { $ARG => bmw384_bytes( substr $content, 16 * $ARG, 16 ) }
        0 .. 3;
    my $reads = sub {
        my $failing = shift;
        my $times   = shift;
        return sub {
            my %request = @ARG;
            return ( undef, EIO )
                if $request{'offset'} == $failing && $times-- > 0;
            return substr $content, $request{'offset'}, $request{'length'};
        };
    };
    my @common = ( 'random' => zero_random(), 'cells' => 4 );

    my ( $worn_reader, $worn ) = test_reader( $content, 'side' => 2 );
    my $worn_pass = $worn_reader->read_pass(
        @common,
        'expected'     => \%sum,
        'block_reader' => $reads->( 16, 99 )
    );
    ok( $worn_pass->{'outcome'} eq 'ok'
            && @{ $worn_pass->{'cells'} } == 4
            && $worn->{'cells'}->[1]->{'state'} eq 'suspect'
            && 3
            == ( grep { $ARG->{'state'} eq 'good' } @{ $worn->{'cells'} } ),
        'one place answering EIO is suspect, the pass goes on'
    );

    my ( $again_reader, $again ) = test_reader( $content, 'side' => 2 );
    $again_reader->read_pass(
        @common,
        'expected'     => \%sum,
        'block_reader' => $reads->( 16, 1 )
    );
    ok( $again->{'cells'}->[1]->{'state'} eq 'cleared'
            && $again->{'cells'}->[1]->{'retries'} == 1,
        'right only when asked again stays known as weak'
    );
    my ( $plain_reader, $plain ) = test_reader( $content, 'side' => 2 );
    $plain_reader->read_pass( @common, 'block_reader' => $reads->( 16, 1 ) );
    ok( $plain->{'cells'}->[1]->{'state'} eq 'suspect',
        '  :.. and is suspect where nothing can confirm it'
    );

    my ( $doubt_reader, $doubt ) = test_reader( $content, 'side' => 2 );
    $doubt_reader->read_pass( @common,
        'expected' => { %sum, 1 => 'x' x 48 } );
    my $unsure = $doubt_reader->read_pass(@common);
    ok( $doubt->{'cells'}->[1]->{'state'} eq 'suspect' && 1 == (
            grep { ( $ARG->{'record_reason'} // '' ) eq 'needs_checksum' }
                @{ $unsure->{'cells'} }
        ),
        'wrong content is not cleared by being readable'
    );
    $doubt_reader->read_pass( @common, 'expected' => \%sum );
    ok( $doubt->{'cells'}->[1]->{'state'} eq 'cleared',
        '  :.. but by the right checksum' );
}

say "result - $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,,,,,..,.,.,,,,,,.,,..,,,,.,.,.,...,.,.,...,..,,...,...,.,,,,.,,,..,.,,,,,.,
#47XLBIC52UKNOV74L4HWH256RORNRMUNF2UPIRL2JFCPO3RUT5H4UBM4FKEQOVXI7ZA25EFFUSGZY
#\\\|IZLMXQQBSLXYK7IPIW3YPHBR654SNHMOI6Z5TADOSDIZQ3P5XDK \ / AMOS7 \ YOURUM ::
#\[7]JW3JK772ASV5C7Y5KOYQGRHX532IKAOUGWO3ZM6JIE2MHS42DMAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
