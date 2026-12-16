#!/usr/bin/env perl

use v5.32.0;
use strict;
use English;
use warnings;

## in-memory verification maps, hostile canonical lines, and decoded png data.

use FindBin qw| $RealBin |;
use lib "$RealBin/../../data/lib-path/pm";
use Compress::Raw::Zlib qw| crc32 Z_OK Z_STREAM_END |;
use AMOS7::N7FS::Sum    qw| bmw384_bytes bmw_b32 |;
use AMOS7::VerifyMap    qw| new_map cell_bounds record_check record_write
    draw_cell map_to_bytes map_from_bytes merge_maps condition_png
    checksums_png checksums_from_png difference_png difference_cell_png
    DEFAULT_SIDE MAX_MAP_BYTES |;

my ( $pass, $fail ) = ( 0, 0 );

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

sub random_source {
    my $state = shift // 123456789;
    return sub {
        my $limit = shift;
        $state = ( $state * 48271 ) % 2147483647;
        return $state % $limit;
    };
}

sub checked_map {
    my ( $name, %opt ) = @_;
    my $map = new_map(
        'name'   => $name,
        'size'   => $opt{'size'}   // 4096,
        'side'   => $opt{'side'}   // 2,
        'serial' => $opt{'serial'} // 'test-stick',
    );
    foreach my $cell ( 0 .. $map->{'side'} * $map->{'side'} - 1 ) {
        record_check(
            $map,
            'cell'    => $cell,
            'time'    => $opt{'time'}    // 100,
            'read_ms' => $opt{'read_ms'} // 10,
            'outcome' => 'good',
        );
    }
    return $map;
}

sub decode_png {
    my $png = shift;
    ok( substr( $png, 0, 8 ) eq "\x89PNG\r\n\x1a\n",
        'test decoder sees the png signature'
    );
    my $at = 8;
    my ( $width, $height, $depth, $color, $compressed, $ended )
        = ( 0, 0, 0, 0, '', 0 );
    while ( $at < length $png ) {
        my $length = unpack 'N', substr( $png, $at, 4 );
        my $type   = substr( $png, $at + 4, 4 );
        my $data   = substr( $png, $at + 8, $length );
        my $sum    = unpack 'N', substr( $png, $at + 8 + $length, 4 );
        die "test decoder : chunk checksum\n"
            if crc32( $type . $data ) != $sum;
        $at += 12 + $length;
        if ( $type eq 'IHDR' ) {
            ( $width, $height, $depth, $color ) = unpack 'NNCC', $data;
        } elsif ( $type eq 'IDAT' ) {
            $compressed .= $data;
        } elsif ( $type eq 'IEND' ) {
            $ended = 1;
        }
    }
    die "test decoder : incomplete png\n" if !$ended;
    my ( $inflate, $status )
        = Compress::Raw::Zlib::Inflate->new( -AppendOutput => 1 );
    die "test decoder : inflate setup\n" if $status != Z_OK;
    my $raw = '';
    $status = $inflate->inflate( $compressed, $raw );
    die "test decoder : inflate\n" if $status != Z_STREAM_END;
    my $stride = $width * 3;
    die "test decoder : data size\n"
        if length($raw) != $height * ( $stride + 1 );
    my $rgb = '';

    foreach my $row ( 0 .. $height - 1 ) {
        my $line = substr( $raw, $row * ( $stride + 1 ), $stride + 1 );
        die "test decoder : nonzero filter\n"
            if substr( $line, 0, 1 ) ne "\0";
        $rgb .= substr( $line, 1 );
    }
    return ( $width, $height, $depth, $color, $rgb );
}

sub test_hilbert_xy {
    my ( $side, $distance ) = @ARG;
    my ( $x,    $y )        = ( 0, 0 );
    for ( my $step = 1; $step < $side; $step *= 2 ) {
        my $rx = 1 & int( $distance / 2 );
        my $ry = 1 & ( $distance ^ $rx );
        if ( $ry == 0 ) {
            if ( $rx == 1 ) {
                $x = $step - 1 - $x;
                $y = $step - 1 - $y;
            }
            ( $x, $y ) = ( $y, $x );
        }
        $x += $step * $rx;
        $y += $step * $ry;
        $distance = int( $distance / 4 );
    }
    return ( $x, $y );
}

sub block_pixel {
    my ( $rgb, $width, $side, $cell ) = @ARG;
    my ( $x, $y ) = test_hilbert_xy( $side, $cell );
    return substr $rgb, ( $y * 4 * $width + $x * 4 ) * 3, 3;
}

sub cell_pixel {
    my ( $rgb, $side, $cell ) = @ARG;
    my ( $x, $y ) = test_hilbert_xy( $side, $cell );
    return substr $rgb, ( $y * $side + $x ) * 3, 3;
}

sub refuse_line {
    my ( $bytes, $reason, $label ) = @ARG;
    my ( $map, $got ) = map_from_bytes($bytes);
    ok( !defined $map && ( $got // '' ) eq $reason, $label );
    say "       expected $reason, got ", ( $got // 'a map' )
        if ( $got // '' ) ne $reason;
}

sub rewire {
    my $body = shift;
    return $body . 'checksum ' . bmw_b32( bmw384_bytes($body) ) . "\n";
}

sub body_of {
    my $bytes = shift;
    $bytes =~ s|checksum [A-Z2-7]{77}\n\z||;
    return $bytes;
}

my $default = new_map( 'name' => 'stick.one', 'size' => 34359738368 );
ok( $default->{'side'} == DEFAULT_SIDE
        && @{ $default->{'cells'} } == 16384
        && $default->{'serial'} eq '-'
        && $default->{'trusted'},
    'a default map is trusted and has 128 by 128 cells'
);
dies( sub { new_map( 'name' => 'bad name', 'size' => 1 ) },
    'map names have one restricted spelling' );
dies( sub { new_map( 'name' => 'ok', 'size' => 1, 'side' => 3 ) },
    'the side must be a power of two' );
dies( sub { new_map( 'name' => 'ok', 'size' => 1, 'side' => 0 ) },
    'a zero side is refused' );
dies( sub { new_map( 'name' => 'ok', 'size' => '01' ) },
    'noncanonical sizes are refused' );

my $odd = new_map( 'name' => 'odd', 'size' => 1003, 'side' => 4 );
my ( $offset, $total, @seen ) = ( 0, 0 );
foreach my $cell ( 0 .. 15 ) {
    my ( $start, $length ) = cell_bounds( $odd, $cell );
    $total += $length;
    $offset == $start or $fail++;
    $seen[$ARG]++ foreach $start .. $start + $length - 1;
    $offset = $start + $length;
}
my $bad_coverage = grep { !defined $ARG || $ARG != 1 } @seen;
ok( $total == 1003 && $offset == 1003 && !$bad_coverage,
    'uneven cells cover each byte exactly once without gaps'
);
my ( $first_offset, $first_length ) = cell_bounds( $odd, 0 );
my ( $last_offset,  $last_length )  = cell_bounds( $odd, 15 );
ok( $first_offset == 0
        && $first_length == 63
        && $last_offset + $last_length == 1003,
    'the remainder is distributed over complete cell ranges'
);
my $tiny         = new_map( 'name' => 'tiny', 'size' => 3, 'side' => 2 );
my @tiny_lengths = map { [ cell_bounds( $tiny, $ARG ) ]->[1] } 0 .. 3;
ok( join( ',', @tiny_lengths ) eq '1,1,1,0',
    'empty cells are explicit when bytes are fewer than cells' );

my $states  = new_map( 'name' => 'states', 'size' => 64, 'side' => 2 );
my $wrong_a = "\x01" x 48;
my $wrong_b = "\x02" x 48;
record_check(
    $states,
    'cell'    => 0,
    'time'    => 10,
    'read_ms' => 20,
    'outcome' => 'good'
);
ok( $states->{'cells'}->[0]->{'state'} eq 'good',
    'unknown to good records a successful check'
);
record_check(
    $states,
    'cell'     => 0,
    'time'     => 20,
    'read_ms'  => 30,
    'outcome'  => 'wrong',
    'observed' => $wrong_a
);
ok( $states->{'cells'}->[0]->{'state'} eq 'suspect'
        && $states->{'cells'}->[0]->{'retries'} == 1,
    'a wrong result makes a cell suspect and adds one retry'
);
record_check(
    $states,
    'cell'     => 0,
    'time'     => 30,
    'read_ms'  => 40,
    'outcome'  => 'wrong',
    'observed' => $wrong_a
);
ok( $states->{'cells'}->[0]->{'state'} eq 'damaged'
        && $states->{'cells'}->[0]->{'retries'} == 2,
    'the same wrong bytes twice make a suspect cell damaged'
);
my $back = new_map( 'name' => 'back', 'size' => 4, 'side' => 1 );
record_check(
    $back,
    'cell'     => 0,
    'time'     => $ARG,
    'outcome'  => 'wrong',
    'observed' => $wrong_a
) foreach 1, 2;
record_check( $back, 'cell' => 0, 'time' => 3, 'outcome' => 'good' );
ok( $back->{'cells'}->[0]->{'state'} eq 'cleared'
        && $back->{'cells'}->[0]->{'retries'} == 2,
    'damaged and right again without a write is cleared, not good'
);
record_write( $states, 'cell' => 0, 'time' => 40 );
ok( $states->{'cells'}->[0]->{'state'} eq 'damaged'
        && $states->{'cells'}->[0]->{'last_written'} == 40,
    'a write is logged without silently changing the state'
);
record_check(
    $states,
    'cell'    => 0,
    'time'    => 50,
    'read_ms' => 10,
    'outcome' => 'good'
);
ok( $states->{'cells'}->[0]->{'state'} eq 'good'
        && $states->{'cells'}->[0]->{'retries'} == 2,
    'a logged repair followed by a good check restores good'
);
record_check(
    $states,
    'cell'     => 0,
    'time'     => 60,
    'read_ms'  => 10,
    'outcome'  => 'wrong',
    'observed' => $wrong_a
);
record_check(
    $states,
    'cell'     => 0,
    'time'     => 70,
    'read_ms'  => 10,
    'outcome'  => 'wrong',
    'observed' => $wrong_b
);
ok( $states->{'cells'}->[0]->{'state'} eq 'suspect',
    'different wrong bytes stay suspect rather than becoming damaged' );
record_check(
    $states,
    'cell'    => 0,
    'time'    => 80,
    'read_ms' => 10,
    'outcome' => 'good'
);
ok( $states->{'cells'}->[0]->{'state'} eq 'cleared'
        && $states->{'cells'}->[0]->{'retries'} == 4,
    'a right-again suspect is cleared and keeps all retries'
);
record_check(
    $states,
    'cell'    => 1,
    'time'    => 10,
    'read_ms' => 90,
    'outcome' => 'stalled'
);
record_check(
    $states,
    'cell'    => 1,
    'time'    => 20,
    'read_ms' => 80,
    'outcome' => 'stalled'
);
ok( $states->{'cells'}->[1]->{'state'} eq 'suspect'
        && $states->{'cells'}->[1]->{'retries'} == 2,
    'stalls remain suspect and accumulate retries'
);
record_check(
    $states,
    'cell'    => 1,
    'time'    => 30,
    'read_ms' => 10,
    'outcome' => 'good'
);
ok( $states->{'cells'}->[1]->{'state'} eq 'cleared'
        && $states->{'cells'}->[1]->{'retries'} == 2,
    'clearing after stalls also preserves retries'
);
dies(
    sub {
        record_check(
            $states,
            'cell'     => 2,
            'time'     => 10,
            'outcome'  => 'wrong',
            'observed' => 'short'
        );
    },
    'wrong checks require a forty-eight byte observation'
);
my $clock = new_map( 'name' => 'clock', 'size' => 4, 'side' => 2 );
record_check( $clock, 'cell' => $ARG, 'time' => 100, 'outcome' => 'good' )
    foreach 0 .. 2;
record_check( $clock, 'cell' => 3, 'time' => 99999, 'outcome' => 'good' );
my %by_clock;
my $clock_random = random_source(1234);
$by_clock{ draw_cell( $clock, 'random' => $clock_random, 'now' => 200 ) }++
    foreach 1 .. 400;
ok( $by_clock{3} > 100, 'a check time still to come does not hide a cell' );
record_check( $clock, 'cell' => 3, 'time' => 200, 'outcome' => 'good' );
record_write( $clock, 'cell' => 3, 'time' => 150 );
ok( $clock->{'cells'}->[3]->{'last_verified'} == 200,
    'a clock set right again does not block a cell'
);
dies(
    sub {
        record_check(
            $states,
            'cell'    => 99,
            'time'    => 1,
            'outcome' => 'good'
        );
    },
    'checks outside the map are refused'
);

my $drawn  = checked_map( 'draw', 'side' => 4 );
my $random = random_source(97531);
my %draw_count;
foreach my $round ( 1 .. 2000 ) {
    my $cell = draw_cell( $drawn, 'random' => $random );
    $draw_count{$cell}++;
    record_check(
        $drawn,
        'cell'    => $cell,
        'time'    => 100 + $round,
        'read_ms' => 10,
        'outcome' => 'good'
    );
}
my $starved = grep { $ARG == 0 } values %draw_count;
ok( keys(%draw_count) == 16 && !$starved,
    'two-cell age draws leave no cell starved over many rounds' );
my $weak = checked_map( 'weak', 'side' => 2 );
$weak->{'cells'}->[0]->{'retries'} = 8;
$weak->{'cells'}->[0]->{'read_ms'} = 5000;
$random                            = random_source(86420);
%draw_count                        = ( 0 => 0, 1 => 0, 2 => 0, 3 => 0 );
$draw_count{ draw_cell( $weak, 'random' => $random, 'slow_ms' => 100 ) }++
    foreach 1 .. 4000;
ok( $draw_count{0} > 1200 && $draw_count{0} > $draw_count{1},
    'retries and slow reads give a weak cell more draw entries'
);
$random = random_source(13579);
my %excluded_count;

foreach ( 1 .. 500 ) {
    my $cell = draw_cell(
        $weak,
        'random'  => $random,
        'exclude' => { 0 => 1, 2 => 1 },
    );
    $excluded_count{$cell}++;
}
ok( !exists $excluded_count{0}
        && !exists $excluded_count{2}
        && $excluded_count{1}
        && $excluded_count{3},
    'caller exclusions hold for every draw'
);
my $one = draw_cell(
    $weak,
    'random'  => $random,
    'exclude' => sub { $ARG[0] != 3 },
);
ok( $one == 3, 'an exclusion callback can leave exactly one eligible cell' );
ok( !defined draw_cell(
        $weak,
        'random'  => $random,
        'exclude' => [ 0, 1, 2, 3 ]
    ),
    'excluding every cell returns no draw'
);
dies(
    sub {
        draw_cell( $weak, 'random' => sub {99} );
    },
    'out-of-range random values are refused'
);

my $wire_map = checked_map( 'wire.map', 'size' => 1003 );
$wire_map->{'serial'} = 'serial-7';
record_check(
    $wire_map,
    'cell'     => 1,
    'time'     => 110,
    'read_ms'  => 500,
    'outcome'  => 'wrong',
    'observed' => $wrong_a
);
record_check(
    $wire_map,
    'cell'    => 1,
    'time'    => 120,
    'read_ms' => 20,
    'outcome' => 'good'
);
record_check(
    $wire_map,
    'cell'     => 2,
    'time'     => 110,
    'read_ms'  => 500,
    'outcome'  => 'wrong',
    'observed' => $wrong_a
);
record_check(
    $wire_map,
    'cell'     => 2,
    'time'     => 120,
    'read_ms'  => 500,
    'outcome'  => 'wrong',
    'observed' => $wrong_a
);
record_write( $wire_map, 'cell' => 2, 'time' => 130 );
my $wire = map_to_bytes($wire_map);
my ( $read_map, $read_error ) = map_from_bytes($wire);
ok( defined $read_map && !defined $read_error,
    'the canonical line writer returns bytes the reader accepts' );
ok( !$read_map->{'trusted'} && map_to_bytes($read_map) eq $wire,
    'a parsed stick map is untrusted and round trips byte for byte'
);
ok( $read_map->{'cells'}->[1]->{'state'} eq 'cleared'
        && $read_map->{'cells'}->[1]->{'retries'} == 1
        && $read_map->{'cells'}->[2]->{'state'} eq 'damaged',
    'states and retry counts survive the line file'
);
record_write( $read_map, 'cell' => 2, 'time' => 140 );
record_check(
    $read_map,
    'cell'    => 2,
    'time'    => 140,
    'read_ms' => 10,
    'outcome' => 'good'
);
ok( $read_map->{'cells'}->[2]->{'state'} eq 'good'
        && $read_map->{'cells'}->[2]->{'retries'} == 2,
    'an explicit write reasserts repair authorization after loading'
);
refuse_line( substr( $wire, 0, -1 ),
    'encoding', 'a missing final newline is refused with a reason' );
my $crlf = $wire;
$crlf =~ s|\n|\r\n|g;
refuse_line( $crlf, 'encoding', 'carriage returns are refused' );
refuse_line( "name \xc3\xa4\n",
    'encoding', 'non-ascii line bytes are refused' );
refuse_line( $wire . "\n", 'checksum', 'extra lines are refused' );
my $damaged_wire = $wire;
$damaged_wire =~ s|serial serial-7\n|serial serial-8\n|;
refuse_line( $damaged_wire, 'checksum',
    'a valid-looking line file with the wrong checksum is refused' );
refuse_line( body_of($wire) . "checksum BAD\n",
    'checksum', 'a malformed checksum line is refused' );
my $body = body_of($wire);
refuse_line( rewire( $body =~ s|^p7 verify map 1$|p7 verify map 2|mr ),
    'version', 'only version one has one spelling' );
refuse_line( rewire( $body =~ s|^size 1003$|size 01003|mr ),
    'limits', 'leading zeroes are not alternate number spellings' );
refuse_line( rewire( $body =~ s|^side 2$|side 3|mr ),
    'limits', 'a non-power-of-two side in a line file is refused' );
refuse_line( rewire( $body =~ s|^name wire.map$|name bad name|mr ),
    'encoding', 'extra header fields are refused' );
refuse_line( rewire( $body =~ s|^0 100 0 10 0 good$|0  100 0 10 0 good|mr ),
    'cells', 'double spaces in a cell line are refused' );
refuse_line( rewire( $body =~ s|^1 |0 |mr ),
    'cells', 'duplicate and missing cell numbers are refused' );
refuse_line( rewire( $body =~ s| cleared$| repaired|mr ),
    'state', 'unknown state spellings are refused' );
refuse_line(
    rewire(
        $body
            =~ s|^2 120 130 500 2 damaged$|2 120 130 500 4294967296 damaged|mr
    ),
    'limits',
    'retry overflow is refused'
);
refuse_line( rewire( $body =~ s|^size 1003$|size 9223372036854775808|mr ),
    'limits', 'size overflow is refused' );
refuse_line( rewire( $body =~ s|^2 |4 |mr ),
    'cells', 'an out-of-range cell number is refused' );
refuse_line( rewire( $body . "0 0 0 0 0 unknown\n" ),
    'cells', 'an additional cell is refused' );
refuse_line(
    "\0" x ( MAX_MAP_BYTES + 1 ),
    'too_large',
    'the reader enforces its byte limit before parsing'
);

my $trusted_local = checked_map( 'merge', 'time' => 100 );
my $trusted_new   = checked_map( 'merge', 'time' => 200 );
record_check(
    $trusted_local,
    'cell'     => 1,
    'time'     => 110,
    'read_ms'  => 10,
    'outcome'  => 'wrong',
    'observed' => $wrong_a
);
record_check(
    $trusted_local,
    'cell'     => 1,
    'time'     => 120,
    'read_ms'  => 10,
    'outcome'  => 'wrong',
    'observed' => $wrong_a
);
record_check(
    $trusted_local,
    'cell'     => 1,
    'time'     => 130,
    'read_ms'  => 10,
    'outcome'  => 'wrong',
    'observed' => $wrong_b
);
record_write( $trusted_local, 'cell' => 1, 'time' => 140 );
my $trusted_merged = merge_maps( $trusted_local, $trusted_new );
ok( $trusted_merged->{'cells'}->[0]->{'last_verified'} == 200
        && $trusted_merged->{'cells'}->[0]->{'state'} eq 'good',
    'a trusted merge uses the newest verification time per cell'
);
ok( $trusted_merged->{'cells'}->[1]->{'state'} eq 'good'
        && $trusted_merged->{'cells'}->[1]->{'retries'} == 3
        && $trusted_merged->{'cells'}->[1]->{'last_written'} == 140,
    'trusted newest states retain retry and write maxima'
);

my $stick_good = checked_map( 'merge', 'time' => 999999 );
record_write( $stick_good, 'cell' => 0, 'time' => 999999 );
my ($stick_wire_map) = map_from_bytes( map_to_bytes($stick_good) );
my $local_before     = map_to_bytes($trusted_local);
my $stick_merged     = merge_maps( $trusted_local, $stick_wire_map );
ok( $stick_merged->{'cells'}->[0]->{'last_verified'} == 100
        && $stick_merged->{'cells'}->[0]->{'last_written'} == 0
        && $stick_merged->{'cells'}->[0]->{'state'} eq 'good',
    'forged future stick times and writes cannot excuse a check'
);
ok( $stick_merged->{'cells'}->[1]->{'state'} eq 'damaged'
        && $stick_merged->{'cells'}->[1]->{'last_verified'} == 130
        && $stick_merged->{'cells'}->[1]->{'retries'} == 3,
    'a good stick map cannot improve a weak local cell'
);
ok( map_to_bytes($trusted_local) eq $local_before,
    'merging returns a map without mutating the local input'
);
my $local_weak = checked_map( 'merge', 'time' => 100 );
my $stick_weak = checked_map( 'merge', 'time' => 500 );
record_check(
    $stick_weak,
    'cell'     => 0,
    'time'     => 600,
    'read_ms'  => 900,
    'outcome'  => 'wrong',
    'observed' => $wrong_a
);
($stick_wire_map) = map_from_bytes( map_to_bytes($stick_weak) );
$stick_merged = merge_maps( $local_weak, $stick_wire_map );
ok( $stick_merged->{'cells'}->[0]->{'state'} eq 'suspect'
        && $stick_merged->{'cells'}->[0]->{'last_verified'} == 100
        && $stick_merged->{'cells'}->[0]->{'read_ms'} == 900
        && $stick_merged->{'cells'}->[0]->{'retries'} == 1,
    'a stick map can add weakness, slow speed, and retries'
);
my $unknown_local = new_map(
    'name'   => 'merge',
    'size'   => 4096,
    'side'   => 2,
    'serial' => 'test-stick'
);
$stick_merged = merge_maps( $unknown_local, $stick_wire_map );
ok( $stick_merged->{'cells'}->[1]->{'state'} eq 'unknown'
        && $stick_merged->{'cells'}->[1]->{'last_verified'} == 0,
    'unchecked local cells remain unchecked after a good stick merge'
);
my $old_stick = checked_map( 'merge', 'time' => 10 );
($stick_wire_map) = map_from_bytes( map_to_bytes($old_stick) );
$stick_merged = merge_maps( $local_weak, $stick_wire_map );
ok( $stick_merged->{'cells'}->[0]->{'last_verified'} == 10,
    'an older stick time can request an earlier check, never a later one'
);
dies(
    sub {
        merge_maps( $local_weak,
            checked_map( 'other', 'serial' => 'test-stick' ) );
    },
    'maps with different identities cannot merge'
);

my $condition = checked_map( 'condition', 'side' => 4, 'time' => 900 );
record_check(
    $condition,
    'cell'    => 1,
    'time'    => 900,
    'read_ms' => 100,
    'outcome' => 'good'
);
record_check(
    $condition,
    'cell'     => 2,
    'time'     => 900,
    'read_ms'  => 10,
    'outcome'  => 'wrong',
    'observed' => $wrong_a
);
record_check(
    $condition,
    'cell'     => 3,
    'time'     => 900,
    'read_ms'  => 10,
    'outcome'  => 'wrong',
    'observed' => $wrong_a
);
record_check(
    $condition,
    'cell'    => 3,
    'time'    => 910,
    'read_ms' => 10,
    'outcome' => 'good'
);
$condition->{'cells'}->[4]->{'last_verified'} = 800;
my $condition_zero = condition_png(
    $condition,
    'now'     => 1000,
    'max_age' => 200,
    'slow_ms' => 100,
    'pulse'   => 0
);
my $condition_full = condition_png(
    $condition,
    'now'     => 1000,
    'max_age' => 200,
    'slow_ms' => 100,
    'pulse'   => 1000
);
my ( $cw, $ch, $cd, $ct, $crgb ) = decode_png($condition_zero);
ok( $cw == 4 && $ch == 4 && $cd == 8 && $ct == 2,
    'condition png is eight bit rgb with one hilbert pixel per cell' );
my ( undef, undef, undef, undef, $pulse_rgb ) = decode_png($condition_full);
ok( cell_pixel( $crgb, 4, 2 ) ne cell_pixel( $pulse_rgb, 4, 2 ),
    'weak cells visibly pulse with the caller supplied phase'
);
ok( cell_pixel( $crgb, 4, 3 ) ne cell_pixel( $crgb, 4, 0 ),
    'a cleared cell keeps a visible glow distinct from good'
);
ok( cell_pixel( $crgb, 4, 0 ) ne cell_pixel( $crgb, 4, 4 ),
    'condition hue changes with verification age'
);
ok( cell_pixel( $crgb, 4, 0 ) ne cell_pixel( $crgb, 4, 1 ),
    'condition brightness changes with read speed'
);
my @rgb_bytes = unpack 'C*', $crgb;
my $grey      = 0;

foreach ( my $at = 0; $at < @rgb_bytes; $at += 3 ) {
    $grey++
        if $rgb_bytes[$at] == $rgb_bytes[ $at + 1 ]
        && $rgb_bytes[$at] == $rgb_bytes[ $at + 2 ];
}
ok( !$grey, 'condition pixels are vivid rather than grey' );
dies(
    sub { condition_png( $condition, 'now' => 1000, 'pulse' => 1001 ) },
    'condition animation phase has strict caller supplied limits'
);

my @small_sums = map {
    my $id = $ARG;
    pack( 'C*', map { ( $id * 49 + $ARG * 7 ) % 256 } 0 .. 47 )
} 0 .. 3;
my $sums_png = checksums_png( \@small_sums, 'side' => 2 );
my ( $sw, $sh, $sd, $st, $srgb ) = decode_png($sums_png);
ok( $sw == 8 && $sh == 8 && $sd == 8 && $st == 2,
    'two by two checksums become an eight by eight rgb png'
);
my $exact = 1;
foreach my $cell ( 0 .. 3 ) {
    my ( $x, $y ) = test_hilbert_xy( 2, $cell );
    my $decoded = '';
    foreach my $dy ( 0 .. 3 ) {
        $decoded .= substr $srgb, ( ( $y * 4 + $dy ) * $sw + $x * 4 ) * 3, 12;
    }
    $exact = 0 if $decoded ne $small_sums[$cell];
}
ok( $exact, 'independent png decoding returns every checksum byte exactly' );
my $read_sums = checksums_from_png($sums_png);
ok( join( '', @{$read_sums} ) eq join( '', @small_sums ),
    'the module png reader also returns exact checksum bytes'
);

my @default_sums = map { bmw384_bytes("sample checksum $ARG") } 0 .. 16383;
my $default_png  = checksums_png( \@default_sums );
my ( $dw, $dh, undef, undef, undef ) = decode_png($default_png);
ok( $dw == 512 && $dh == 512,
    'the default 128 by 128 checksum map makes a 512 by 512 picture' );
my $default_read = checksums_from_png($default_png);
ok( join( '', @{$default_read} ) eq join( '', @default_sums ),
    'the full default picture reads back all 786432 checksum bytes'
);

my @after = @small_sums;
$after[1] = "\xa5" x 48;
$after[2] = "\x5a" x 48;
my $difference
    = difference_png( \@small_sums, \@after, { 1 => 1 }, 'side' => 2 );
my ( undef, undef, undef, undef, $drgb ) = decode_png($difference);
my $equal_pixel    = block_pixel( $drgb, 8, 2, 0 );
my $logged_pixel   = block_pixel( $drgb, 8, 2, 1 );
my $unlogged_pixel = block_pixel( $drgb, 8, 2, 2 );
ok( $equal_pixel eq "\0\0\0", 'equal checksums are black in the difference' );
ok( $logged_pixel eq pack( 'C3', 0, 255, 160 )
        && $unlogged_pixel eq pack( 'C3', 255, 0, 255 ),
    'logged and unlogged changes glow in their own hues'
);
ok( block_pixel( $drgb, 8, 2, 3 ) eq "\0\0\0",
    'an unchanged fourth cell remains black too'
);
my $equal_detail = difference_cell_png( $small_sums[0], $small_sums[0], 0 );
my ( $equal_w, $equal_h, undef, undef, $equal_detail_rgb )
    = decode_png($equal_detail);
ok( $equal_w == 64
        && $equal_h == 64
        && $equal_detail_rgb eq "\0" x ( 64 * 64 * 3 ),
    'a finer per-cell picture is a lossless enlarged black equal cell'
);
my $one_changed_byte = $small_sums[0];
substr( $one_changed_byte, 0, 1 )
    = chr( ( ord( substr $one_changed_byte, 0, 1 ) + 1 ) % 256 );
my $cell_detail = difference_cell_png( $small_sums[0], $one_changed_byte, 0,
    'scale' => 1 );
my ( undef, undef, undef, undef, $cell_detail_rgb )
    = decode_png($cell_detail);
ok( substr( $cell_detail_rgb, 0, 3 ) eq pack( 'C3', 64, 0, 255 )
        && substr( $cell_detail_rgb, 3, 3 ) eq "\0\0\0",
    'the finer picture isolates the changed byte and keeps equal bytes black'
);

sub write_samples {
    my $directory = "$RealBin/../../data/scratchpad";
    my $map       = new_map(
        'name'   => 'invented.sample',
        'size'   => 34359738368,
        'serial' => 'sample-stick',
    );
    ## two weak areas, then many draws, each one a check ##
    my $random = random_source(271828);
    my $start  = 1765900000 - 3000000;
    foreach my $cell ( 0 .. 16383 ) {
        my $record = $map->{'cells'}->[$cell];
        my $weak   = $cell >= 5200 && $cell < 5900
            || $cell >= 12000 && $cell < 12200;
        $record->{'last_verified'} = $start + $random->(300000);
        $record->{'read_ms'}
            = $weak ? 700 + $random->(2500) : 40 + $random->(90);
        $record->{'state'} = 'good';
        next if not $weak;
        my $luck = $random->(40);
        $record->{'state'}
            = $luck < 2 ? 'damaged' : $luck < 7 ? 'suspect' : 'good';
        $record->{'state'} = 'cleared' if $luck > 25;
    }
    foreach my $round ( 1 .. 27000 ) {
        my ( $one, $two ) = map { $map->{'cells'}->[ $random->(16384) ] } 1,
            2;
        my $older
            = $one->{'last_verified'} <= $two->{'last_verified'}
            ? $one
            : $two;
        $older->{'last_verified'} = $start + 300000 + $round * 100;
    }
    my @before = map { bmw384_bytes("invented before $ARG") } 0 .. 16383;
    my @after  = @before;
    my %logged;
    foreach my $cell ( 0 .. 16383 ) {
        next if $cell % 97 && $cell % 389;
        $after[$cell] = bmw384_bytes("invented after $cell");
        $logged{$cell} = 1 if $cell % 2 == 0;
    }
    my @pictures = (
        [   'condition',
            condition_png(
                $map,
                'now'     => 1765900000,
                'max_age' => 3000000,
                'slow_ms' => 500,
                'pulse'   => 800,
                'scale'   => 4
            )
        ],
        [ 'checksums',  checksums_png( \@after ) ],
        [ 'difference', difference_png( \@before, \@after, \%logged ) ],
    );
    foreach my $picture (@pictures) {
        my ( $kind, $bytes ) = @{$picture};
        my $path = "$directory/verify-map-$kind.png";
        open my $fh, '>:raw', $path or die "$path : $OS_ERROR";
        print {$fh} $bytes;
        close $fh or die "$path : $OS_ERROR";
        say "sample - $path [ ", length($bytes), ' bytes ]';
    }
}

## claims and pictures from outside ##
{
    my $own   = checked_map( 'claims', 'side' => 2 );
    my $claim = checked_map( 'claims', 'side' => 2 );
    foreach my $cell ( @{ $claim->{'cells'} } ) {
        $cell->{'state'}   = 'damaged';
        $cell->{'retries'} = 4294967295;
    }
    my ($stick) = map_from_bytes( map_to_bytes($claim) );
    my $merged = merge_maps( $own, $stick );
    ok( $merged->{'cells'}->[0]->{'state'} eq 'suspect',
        'damage claimed by a stick map is only a reason to read again' );
    record_check(
        $merged,
        'cell'    => 0,
        'time'    => 500,
        'outcome' => 'stalled'
    );
    ok( $merged->{'cells'}->[0]->{'retries'} == 4294967295,
        'a claimed retry count at the limit does not stop the next check' );
    record_check(
        $merged,
        'cell'    => 0,
        'time'    => 501,
        'outcome' => 'good'
    );
    ok( $merged->{'cells'}->[0]->{'state'} eq 'cleared',
        '  :.. and the own check clears it' );

    my ($deflate) = Compress::Raw::Zlib::Deflate->new( -AppendOutput => 1 );
    my $packed = '';
    $deflate->deflate( "\0" x 1048576, $packed ) foreach 1 .. 8;
    $deflate->flush($packed);
    my $chunk = sub {
        my ( $type, $data ) = @_;
        return
              pack( 'N', length $data )
            . $type
            . $data
            . pack( 'N', Compress::Raw::Zlib::crc32( $type . $data ) );
    };
    my $bomb
        = "\x89PNG\r\n\x1a\n"
        . $chunk->( 'IHDR', pack 'NNCCCCC', 4, 4, 8, 2, 0, 0, 0 )
        . $chunk->( 'IDAT', $packed )
        . $chunk->( 'IEND', '' );
    ok( !eval { checksums_from_png($bomb); 1 } && $EVAL_ERROR =~ m|length|,
        'a picture unpacking to more than its size is refused'
    );

    my $look  = checked_map( 'look', 'side' => 4 );
    my @state = qw| good suspect damaged cleared |;
    $look->{'cells'}->[$ARG]->{'state'} = $state[$ARG] foreach 0 .. 3;
    my ( undef, undef, undef, undef, $rgb )
        = decode_png( condition_png( $look, 'now' => 200 ) );
    my @light = map {
        my $sum = 0;
        $sum += $ARG foreach unpack 'C3', cell_pixel( $rgb, 4, $ARG );
        $sum
    } 0 .. 3;
    ok( $light[2] > $light[1] && $light[1] > $light[0],
        'damaged shines over suspect, suspect over good'
    );
}

write_samples() if @ARGV && $ARGV[0] eq 'write-samples';
say "result - $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,,,,,.,,...,,..,,,.,,,.,.,.,,.,,...,,,,,,,.,..,,...,...,.,,,,..,,..,.,,,,,,,
#5LOF4FQXUCNFSHFG75KYWLQTZ62JT734P222C7JRKMYC4WJBTDS6WLW4WZGLLTZSCZBJCVTVQQ6TG
#\\\|3DQ7NR5TUZQBZMV5PCCNOQUOJH5ZOKFTYM2H4AQE2CHY7AD4ZJE \ / AMOS7 \ YOURUM ::
#\[7]3KB6VARO7ZQJKMQJCNCEM5DAH6SSWPY4R77ABERPIBER44JQ7UDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
