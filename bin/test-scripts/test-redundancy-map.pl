#!/usr/bin/env perl

use v5.32.0;
use strict;
use English;
use warnings;

## sparse redundancy maps, exact arithmetic, hostile lines, and measurements.

use FindBin qw| $RealBin |;
use lib "$RealBin/../../data/lib-path/pm";
use Time::HiRes      qw| time |;
use AMOS7::N7FS::Sum qw| bmw384_bytes bmw_b32 |;
use AMOS7::RedundancyMap
    qw| new_map build_map place_map add_piece remove_piece
    merge_maps balance compare_maps complete_region map_to_bytes map_from_bytes
    keyed_sum key_mark sum128_add sum128_sub cell children cells_at MAX_COUNT
    MAX_NTIME MAX_MAP_BYTES CELL_BYTES |;

my ( $pass, $fail ) = ( 0, 0 );
my $KEY = "redundancy-map-test-key\0\x01";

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

sub refusal ($$$) {
    my ( $bytes, $reason, $label ) = @ARG;
    my ( $map, $got ) = map_from_bytes($bytes);
    ok( !defined $map && ( $got // '' ) eq $reason, $label );
    say "       expected $reason, got ", ( $got // 'a map' )
        if ( $got // '' ) ne $reason;
}

sub piece {
    return bmw384_bytes(shift);
}

sub test_map {
    return new_map( 'digits' => 3, 'key' => $KEY );
}

sub signature {
    my $map = shift;
    my @parts;
    foreach my $depth ( 0 .. $map->{'digits'} ) {
        foreach my $address ( sort keys %{ $map->{'cells'}->[$depth] } ) {
            my $cell = $map->{'cells'}->[$depth]{$address};
            push @parts, join ':', $address, $cell->{'count'},
                unpack( 'H32', $cell->{'sum'} );
        }
    }
    return join "\n", @parts;
}

sub leaf_balance {
    my ( $actual, $should, $id ) = @_;
    my $address = substr bmw_b32($id), 0, 3;
    my ($result)
        = grep { $ARG->{'address'} eq $address }
        @{ balance( [$actual], $should ) };
    return $result;
}

sub body_of {
    my $bytes = shift;
    $bytes =~ s|checksum [A-Z2-7]{77}\n\z||;
    return $bytes;
}

sub rewire {
    my $body = shift;
    return $body . 'checksum ' . bmw_b32( bmw384_bytes($body) ) . "\n";
}

sub same_cell_pair {
    my $first  = piece('same-cell-first');
    my $prefix = substr bmw_b32($first), 0, 3;
    foreach my $number ( 0 .. 100000 ) {
        my $second = piece("same-cell-second-$number");
        return ( $first, $second )
            if substr( bmw_b32($second), 0, 3 ) eq $prefix;
    }
    die "test could not find a same-cell pair\n";
}

sub random_source {
    my $state = shift // 123456789;
    return sub {
        my $limit = shift;
        $state = ( $state * 48271 ) % 2147483647;
        return $state % $limit;
    };
}

my $empty = test_map();
ok( !defined cell( $empty, '' )
        && !keys %{ cells_at( $empty, 3 ) }
        && CELL_BYTES == 24,
    'an empty map stores no cells and a binary cell is twenty-four bytes'
);
my $empty_wire = map_to_bytes($empty);
my ( $empty_read, $empty_error ) = map_from_bytes($empty_wire);
ok( defined $empty_read
        && !defined $empty_error
        && map_to_bytes($empty_read) eq $empty_wire,
    'an empty native-line map round trips exactly'
);
dies(
    sub { add_piece( $empty_read, piece('no-key') ) },
    'a map read without its key cannot add keyed piece sums'
);
my ( $empty_keyed, $key_error )
    = map_from_bytes( $empty_wire, 'key' => $KEY );
ok( defined $empty_keyed && !defined $key_error,
    'supplying the matching key restores piece insertion'
);
my ( undef, $wrong_key_error )
    = map_from_bytes( $empty_wire, 'key' => 'wrong' );
ok( ( $wrong_key_error // '' ) eq 'key',
    'a supplied key must match the stored short key mark' );

foreach my $digits ( 0, 1, 2, 4, 5, 7, 76, -3, '03', 'three' ) {
    dies(
        sub { new_map( 'digits' => $digits, 'key' => $KEY ) },
        "half step or invalid address width $digits is refused"
    );
}
my $levels = test_map();
my $one    = piece('one-piece');
add_piece( $levels, $one, 'checked' => 100 );
my $one_address = substr bmw_b32($one), 0, 3;
ok( defined cell( $levels, substr( $one_address, 0, 1 ) )
        && defined cell( $levels, substr( $one_address, 0, 2 ) )
        && defined cell( $levels, $one_address ),
    'single base32 digits are valid levels above a three-digit address'
);
ok( cell( $levels, '' )->{'count'} == 1
        && cell( $levels, $one_address )->{'count'} == 1
        && cell( $levels, $one_address )->{'checked'} == 100,
    'one piece reaches the root and every leaf field'
);
ok( keys %{ children( $levels, '' ) } == 1
        && exists children( $levels, '' )->{ substr( $one_address, 0, 1 ) },
    'only occupied children are returned'
);
my $oldest_place = place_map(
    'key'   => $KEY,
    'disks' => [
        [ { 'id' => $one, 'checked' => 200 } ],
        [ { 'id' => $one, 'checked' => 50 } ],
    ],
);
my $oldest_merged = merge_maps(
    build_map(
        'key'    => $KEY,
        'pieces' => [ { 'id' => $one, 'checked' => 200 } ],
    ),
    build_map(
        'key'    => $KEY,
        'pieces' => [ { 'id' => $one, 'checked' => 50 } ],
    ),
);
ok( cell( $oldest_place, $one_address )->{'checked'} == 50
        && cell( $oldest_merged, $one_address )->{'checked'} == 50,
    'place deduplication and place merging both keep the oldest check'
);
dies( sub { new_map( 'digits' => 3, 'key' => '' ) },
    'an empty key is refused' );
dies(
    sub { add_piece( $levels, 'short' ) },
    'a short piece checksum is refused'
);
dies( sub { add_piece( $levels, $one, 'wanted' => 0 ) },
    'zero wanted copies are refused' );
dies( sub { add_piece( $levels, $one, 'checked' => "9223372036854775808" ) },
    'a check time beyond the ntime ceiling is refused' );

my $should_one = build_map(
    'key'    => $KEY,
    'pieces' => [ { 'id' => $one, 'checked' => 100 } ],
);
my $none = test_map();
my $lost = leaf_balance( $none, $should_one, $one );
ok( $lost->{'count'} == -1
        && $lost->{'state'} eq 'missing'
        && !$lost->{'sum_equal'},
    'one lost piece is a signed missing count'
);
my $surplus = leaf_balance( $should_one, $none, $one );
ok( $surplus->{'count'} == 1 && $surplus->{'state'} eq 'surplus',
    'one surplus piece is a signed surplus count' );
my ( $same_a, $same_b ) = same_cell_pair();
my $same_a_map = build_map( 'key' => $KEY, 'pieces' => [$same_a] );
my $same_b_map = build_map( 'key' => $KEY, 'pieces' => [$same_b] );
my $cancelled  = leaf_balance( $same_a_map, $same_b_map, $same_a );
ok( $cancelled->{'count'} == 0
        && !$cancelled->{'sum_equal'}
        && $cancelled->{'state'} eq 'cancelled',
    'one lost and one surplus in a cell are cancelled, never balanced'
);
my $place = place_map(
    'key'   => $KEY,
    'disks' => [ [ $same_a, $same_a, $same_b ], [$same_a] ],
);
ok( cell( $place, '' )->{'count'} == 2 && signature($place) eq signature(
        build_map( 'key' => $KEY, 'pieces' => [ $same_a, $same_b ] )
    ),
    'two disks of one place contribute each exact piece once'
);

my $weighted = build_map(
    'key'    => $KEY,
    'pieces' => [
        { 'id' => $same_a, 'wanted' => 3, 'checked' => 90 },
        { 'id' => $same_b, 'wanted' => 2, 'checked' => 80 },
    ],
);
ok( cell( $weighted, '' )->{'count'} == 5
        && cell( $weighted, substr( bmw_b32($same_a), 0, 3 ) )->{'count'}
        == 5,
    'the should map applies each piece wanted count to every level'
);
my $weighted_balance = leaf_balance( $place, $weighted, $same_a );
ok( $weighted_balance->{'count'} == -3
        && $weighted_balance->{'state'} eq 'missing',
    'different wanted numbers appear in balance arithmetic'
);
my $part        = place_map( 'key' => $KEY, 'disks' => [ [$same_a] ] );
my $part_should = build_map( 'key' => $KEY, 'pieces' => [$same_a] );
ok( !(  grep { $ARG->{'state'} ne 'balanced' }
        @{ balance( [$part], $part_should ) }
    ),
    'a partial disk balances against its own should map'
);
ok( leaf_balance( $part, $weighted, $same_a )->{'count'} == -4,
    'the same partial disk is missing copies against a larger should map'
);

my $age = test_map();
add_piece( $age, $one,    'checked' => 100 );
add_piece( $age, $same_a, 'checked' => 50 )
    if substr( bmw_b32($same_a), 0, 3 ) eq $one_address;
remove_piece( $age, $one );
add_piece( $age, $one, 'checked' => 200 );
ok( cell( $age, $one_address )->{'checked'} == 100,
    'removing and re-adding cannot take back the oldest cell check' );
my $age_empty = test_map();
add_piece( $age_empty, $one, 'checked' => 100 );
remove_piece( $age_empty, $one );
ok( !defined cell( $age_empty, $one_address ),
    'removing the last piece removes the occupied cell'
);
add_piece( $age_empty, $one, 'checked' => 200 );
ok( cell( $age_empty, $one_address )->{'checked'} == 100,
    'an empty-cell check floor survives removal and a newer re-add'
);
my ($age_wire) = map_from_bytes( map_to_bytes($age_empty), 'key' => $KEY );
remove_piece( $age_wire, $one );
add_piece( $age_wire, $one, 'checked' => 300 );
ok( cell( $age_wire, $one_address )->{'checked'} == 100,
    'native lines retain empty-cell check floors'
);

my $roundtrip = build_map(
    'key'    => $KEY,
    'pieces' => [
        { 'id' => $same_a, 'wanted' => 2, 'checked' => 70 },
        { 'id' => $same_b, 'wanted' => 1, 'checked' => 60 },
    ],
);
my $roundtrip_before = signature($roundtrip);
remove_piece( $roundtrip, $same_a, 'wanted' => 2 );
add_piece( $roundtrip, $same_a, 'wanted' => 2, 'checked' => 999 );
ok( signature($roundtrip) eq $roundtrip_before,
    'remove and add again gives identical count and sum at every level' );
dies(
    sub { remove_piece( $same_b_map, $same_b, 'wanted' => 2 ) },
    'removing more copies than a cell holds is refused'
);
my $same_b_before = signature($same_b_map);
dies( sub { remove_piece( $same_b_map, $same_a ) },
    'emptying a cell with a piece that was never in it is refused' );
ok( signature($same_b_map) eq $same_b_before,
    'the refused removal leaves the map as it was'
);

my @ordered = map { piece("ordered-$ARG") } 0 .. 39;
my $forward = build_map(
    'key'    => $KEY,
    'pieces' =>
        [ map { { 'id' => $ordered[$ARG], 'checked' => $ARG + 1 } } 0 .. 39 ],
);
my $reverse = build_map(
    'key'    => $KEY,
    'pieces' => [
        map { { 'id' => $ordered[$ARG], 'checked' => $ARG + 1 } }
            reverse 0 .. 39
    ],
);
ok( map_to_bytes($forward) eq map_to_bytes($reverse),
    'order of adding does not change cells, sums, checks, or native lines' );
my $levels_ok = 1;

foreach my $depth ( 0 .. 2 ) {
    my $parents = cells_at( $forward, $depth );
    my $child   = cells_at( $forward, $depth + 1 );
    foreach my $address ( keys %{$parents} ) {
        my ( $count, $sum, $checked ) = ( 0, "\0" x 16, undef );
        foreach my $child_address (
            grep { substr( $ARG, 0, $depth ) eq $address }
            keys %{$child}
        ) {
            my $record = $child->{$child_address};
            $count += $record->{'count'};
            $sum     = sum128_add( $sum, $record->{'sum'} );
            $checked = $record->{'checked'}
                if !defined $checked || $record->{'checked'} < $checked;
        }
        $levels_ok = 0
            if $count != $parents->{$address}{'count'}
            || $sum ne $parents->{$address}{'sum'}
            || $checked != $parents->{$address}{'checked'};
    }
}
ok( $levels_ok,
    'every level adds counts and sums and keeps the oldest check' );

my $merged = merge_maps( $same_a_map, $same_b_map );
ok( signature($merged) eq signature($place),
    'merging different places adds counts and keyed sums' );
my $other_key = new_map( 'digits' => 3, 'key' => 'another-key' );
dies(
    sub { merge_maps( $same_a_map, $other_key ) },
    'merging maps of two keys is refused'
);
dies(
    sub { balance( [$same_a_map], $other_key ) },
    'balancing maps of two keys is refused'
);
dies(
    sub { compare_maps( $same_a_map, $other_key ) },
    'comparing maps of two keys is refused'
);
my $wider = new_map( 'digits' => 6, 'key' => $KEY );
dies(
    sub { compare_maps( $same_a_map, $wider ) },
    'comparing maps of different address widths is refused'
);

my $compare_left = build_map(
    'key'    => $KEY,
    'pieces' => [ map { piece("compare-$ARG") } 0 .. 99 ],
);
my $compare_right = build_map(
    'key'    => $KEY,
    'pieces' => [ map { piece("compare-$ARG") } 0 .. 99 ],
);
my $equal_compare = compare_maps( $compare_left, $compare_right );
ok( $equal_compare->{'looked'} == 1
        && !$equal_compare->{'stopped'}
        && !@{ $equal_compare->{'differences'} },
    'equal maps stop after one root comparison'
);
remove_piece( $compare_right, piece('compare-3') );
remove_piece( $compare_right, piece('compare-71') );
my $two_compare = compare_maps( $compare_left, $compare_right );
ok( @{ $two_compare->{'differences'} } == 2
        && !$two_compare->{'stopped'}
        && $two_compare->{'looked'} < 10000,
    'root-first comparison returns exactly the differing leaf cells'
);
my $cancel_compare = compare_maps( $same_a_map, $same_b_map );
ok( @{ $cancel_compare->{'differences'} } == 1
        && $cancel_compare->{'differences'}[0] eq
        substr( bmw_b32($same_a), 0, 3 ),
    'comparison sees a cancelled count with a different keyed sum'
);
my @callback_calls;
my $callback_compare = compare_maps(
    $compare_left,
    $compare_right,
    'children' => sub {
        my ( $side, $map, $prefix ) = @ARG;
        push @callback_calls, "$side:$prefix";
        return children( $map, $prefix );
    },
);
ok( join( ',', @{ $callback_compare->{'differences'} } ) eq
        join( ',', @{ $two_compare->{'differences'} } )
        && @callback_calls >= 4,
    'a children callback supplies later '
        . 'remote levels without changing results'
);
my $early = compare_maps( $compare_left, $none, 'max_share' => 0 );
ok( $early->{'stopped'}
        && $early->{'stop_depth'} == 1
        && $early->{'looked'} == 33,
    'a differing share above the limit stops early and says so'
);
dies( sub { compare_maps( $compare_left, $none, 'max_share' => 1.1 ) },
    'an invalid differing-share limit is refused' );
dies(
    sub {
        compare_maps( $compare_left, $none, 'children' => sub { return [] } );
    },
    'a children callback must return sparse cell records'
);
dies(
    sub {
        compare_maps(
            $compare_left,
            $none,
            'children' => sub {
                return { '!' => { 'count' => 1, 'sum' => "\0" x 16 } };
            },
        );
    },
    'a children callback cannot invent a non-base32 address'
);

my $complete_left  = build_map( 'key' => $KEY, 'pieces' => [$same_a] );
my $complete_right = build_map( 'key' => $KEY, 'pieces' => [$same_b] );
my $completed      = complete_region(
    $complete_left,
    $complete_right,
    $one_address eq substr( bmw_b32($same_a), 0, 3 )
    ? $one_address
    : substr( bmw_b32($same_a), 0, 3 ),
    [$same_a],
    [$same_b]
);
ok( $completed->{'state'} eq 'completed'
        && @{ $completed->{'missing'} } == 1
        && $completed->{'missing'}[0] eq $same_b
        && @{ $completed->{'surplus'} } == 1
        && $completed->{'surplus'}[0] eq $same_a,
    'completion names exact missing and surplus pieces in a matching region'
);
my $changed
    = complete_region( $complete_left, $complete_right,
    substr( bmw_b32($same_a), 0, 3 ),
    [$same_a], [] );
ok( $changed->{'state'} eq 'changed'
        && join( ',', @{ $changed->{'changed_sides'} } ) eq 'right'
        && !@{ $changed->{'missing'} }
        && !@{ $changed->{'surplus'} },
    'a piece list that does not add up to its map makes the region changed'
);
dies(
    sub {
        complete_region( $complete_left, $complete_right,
            substr( bmw_b32($same_a), 0, 3 ),
            [$one], [$same_b] );
    },
    'completion refuses a piece outside the named leaf'
);

my $expected_keyed = substr bmw384_bytes(
    "p7 redundancy sum 1\0" . pack( 'N', length $KEY ) . $KEY . $one ), 0, 16;
ok( keyed_sum( $KEY, $one ) eq $expected_keyed
        && key_mark($KEY) eq
        unpack( 'H16', bmw384_bytes( "p7 redundancy key mark 1\0" . $KEY ) ),
    'the labelled BMW-384 keyed sum and '
        . 'short key mark match their construction'
);
my $ff = "\xff" x 16;
ok( sum128_add( $ff, "\0" x 15 . "\1" ) eq "\0" x 16,
    'addition carries through and wraps all 128 bits'
);
ok( sum128_sub( "\0" x 16, "\0" x 15 . "\1" ) eq $ff,
    'subtraction borrows through and wraps all 128 bits'
);
dies(
    sub { sum128_add( 'short', "\0" x 16 ) },
    'a short 128 bit operand is refused'
);
my $middle          = pack 'H32', '0000000100000000ffffffffffffffff';
my $middle_expected = pack 'H32', '00000001000000010000000000000000';
ok( sum128_add( $middle, "\0" x 15 . "\1" ) eq $middle_expected,
    'carry crosses each 32 bit limb without floating point arithmetic'
);
my $scaled = build_map(
    'key'    => $KEY,
    'pieces' => [ { 'id' => $one, 'wanted' => MAX_COUNT } ],
);
my $scaled_expected
    = sum128_sub( substr( keyed_sum( $KEY, $one ), 4, 12 ) . "\0" x 4,
    keyed_sum( $KEY, $one ) );
ok( cell( $scaled, '' )->{'count'} == MAX_COUNT
        && cell( $scaled, '' )->{'sum'} eq $scaled_expected,
    'a maximum wanted count scales the full 128 bit sum exactly'
);
dies( sub { add_piece( $scaled, $one ) }, 'map count overflow is refused' );

my $wire_map = build_map(
    'key'    => $KEY,
    'pieces' => [
        { 'id' => $same_a,             'checked' => 70 },
        { 'id' => $same_b,             'checked' => 60 },
        { 'id' => piece('wire-other'), 'checked' => 50 },
    ],
);
my $wire = map_to_bytes($wire_map);
my ( $wire_read, $wire_error ) = map_from_bytes( $wire, 'key' => $KEY );
ok( defined $wire_read
        && !defined $wire_error
        && map_to_bytes($wire_read) eq $wire,
    'an occupied map round trips byte for byte with its key restored'
);
my $changed_bytes = 0;

foreach my $at ( 0 .. length($wire) - 1 ) {
    my $damaged = $wire;
    substr( $damaged, $at, 1 ) = chr( ord( substr( $damaged, $at, 1 ) ) ^ 1 );
    my $read = map_from_bytes($damaged);
    $changed_bytes++ if not defined $read;
}
ok( $changed_bytes == length($wire),
    'every one-byte change of a small map is refused [ '
        . length($wire)
        . ' bytes ]'
);
my $body = body_of($wire);
refusal( rewire( $body . "unknown value\n" ),
    'lines',
    'an unknown native line is refused after checksum verification' );
my $floor_map = test_map();
add_piece( $floor_map, $one, 'checked' => 100 );
remove_piece( $floor_map, $one );
add_piece( $floor_map, $same_a, 'checked' => 200 );
my $floor_body = body_of( map_to_bytes($floor_map) );
$floor_body =~ s|^floor ([A-Z2-7]+) 100$|floor $1 99|m;
refusal( rewire($floor_body),
    'checks', 'a check floor that no longer reduces is refused' );
refusal( rewire( $body =~ s|^cell - \d+|cell - 4294967296|mr ),
    'limits', 'a too large cell count is refused' );
my $bad_parent = $body;
$bad_parent
    =~ s|^cell - (\d+) ([0-9a-f]{32})|'cell - ' . $1 . ' ' . ('0' x 32)|me;
refusal( rewire($bad_parent),
    'levels', 'a parent sum that does not add up is refused' );
refusal( rewire( $body =~ s|^digits 3$|digits 4|mr ),
    'limits', 'a half-step address width in a file is refused' );
refusal( rewire( $body =~ s|^key |key 0|mr ),
    'header', 'a malformed key mark is refused after checksum verification' );
my @wire_lines = split m|\n|, $body, -1;
pop @wire_lines;
my @cell_indexes = grep { $wire_lines[$ARG] =~ m|\Acell | } 0 .. $#wire_lines;
my @cell_lines   = @wire_lines[@cell_indexes];
@wire_lines[@cell_indexes] = reverse @cell_lines;
refusal( rewire( join( '', map {"$ARG\n"} @wire_lines ) ),
    'order', 'wrong cell order is refused independently of its checksum' );
refusal( "\0" x ( MAX_MAP_BYTES + 1 ),
    'too_large', 'the native-line byte limit is enforced before parsing' );

sub ref_combine {
    my ( $left, $right, $subtract ) = @ARG;
    my @left  = unpack 'n8', $left;
    my @right = unpack 'n8', $right;
    my $carry = 0;
    foreach my $at ( reverse 0 .. 7 ) {
        my $value
            = $subtract
            ? $left[$at] - $right[$at] - $carry
            : $left[$at] + $right[$at] + $carry;
        if ( $value < 0 ) {
            $value += 65536;
            $carry = 1;
        } elsif ( $value > 65535 ) {
            $value -= 65536;
            $carry = 1;
        } else {
            $carry = 0;
        }
        $left[$at] = $value;
    }
    return pack 'n8', @left;
}

sub ref_scale {
    my ( $sum, $wanted ) = @ARG;
    my $result = "\0" x 16;
    $result = ref_combine( $result, $sum, 0 ) foreach 1 .. $wanted;
    return $result;
}

sub ref_apply {
    my ( $cells, $checks, $id, $wanted, $checked, $subtract ) = @ARG;
    my $address = substr bmw_b32($id), 0, 3;
    my $sum     = ref_scale( keyed_sum( $KEY, $id ), $wanted );
    foreach my $depth ( reverse 0 .. 3 ) {
        my $prefix = substr $address, 0, $depth;
        if ( !$subtract ) {
            $checks->{$prefix} = $checked
                if !defined $checks->{$prefix}
                || $checked < $checks->{$prefix};
        }
        my $record = $cells->{$prefix} //= {
            'count'   => 0,
            'sum'     => "\0" x 16,
            'checked' => $checks->{$prefix},
        };
        $record->{'count'} += $subtract ? -$wanted : $wanted;
        $record->{'sum'} = ref_combine( $record->{'sum'}, $sum, $subtract );
        $record->{'checked'} = $checks->{$prefix};
        delete $cells->{$prefix} if $record->{'count'} == 0;
    }
}

my $random    = random_source(975318642);
my $random_ok = 1;
foreach my $case ( 0 .. 999 ) {
    my $map = test_map();
    my ( %cells, %checks, %available );
    my @ids;
    foreach my $operation ( 0 .. 19 ) {
        if ( @ids && $random->(3) == 0 ) {
            my $id = $ids[ $random->( scalar @ids ) ];
            next if !$available{$id};
            remove_piece( $map, $id );
            ref_apply( \%cells, \%checks, $id, 1, 0, 1 );
            $available{$id}--;
        } else {
            my $id      = piece("random-$case-$operation");
            my $wanted  = 1 + $random->(5);
            my $checked = $random->(100000);
            add_piece(
                $map, $id,
                'wanted'  => $wanted,
                'checked' => $checked
            );
            ref_apply( \%cells, \%checks, $id, $wanted, $checked, 0 );
            $available{$id} += $wanted;
            push @ids, $id;
        }
    }
    my %addresses = map { $ARG => 1 } (
        keys %cells,
        map {
            %{ $map->{'cells'}->[$ARG] }
                ? keys %{ $map->{'cells'}->[$ARG] }
                : ()
        } 0 .. 3
    );
    foreach my $address ( keys %addresses ) {
        my $expected = $cells{$address};
        my $actual   = $map->{'cells'}->[ length $address ]{$address};
        if (( $expected ? 1 : 0 ) != ( $actual ? 1 : 0 )
            || $expected && ( $expected->{'count'} != $actual->{'count'}
                || $expected->{'sum'} ne $actual->{'sum'}
                || $expected->{'checked'} != $actual->{'checked'} )
        ) {
            $random_ok = 0;
            say "       random mismatch case $case address $address";
        }
    }
    my $encoded = eval { map_to_bytes($map) };
    if ( !defined $encoded ) {
        $random_ok = 0;
        say "       random invalid map case $case : $EVAL_ERROR";
        next;
    }
    my ( $decoded, $error ) = map_from_bytes( $encoded, 'key' => $KEY );
    if ( !defined $decoded || map_to_bytes($decoded) ne $encoded ) {
        $random_ok = 0;
        say "       random roundtrip mismatch case $case : ",
            ( $error // '' );
    }
}
ok( $random_ok,
          '1000 random add/remove cases match an '
        . 'independent 16 bit-limb exact implementation' );

sub rss_kib {
    open my $status, '<', '/proc/self/status' or return undef;
    my $kib;
    while ( my $line = readline $status ) {
        $kib = $1 if $line =~ m|\AVmRSS:\s+(\d+) kB|;
    }
    close $status;
    return $kib;
}

if ( !$ENV{'P7_REDUNDANCY_QUICK'} ) {
    my $benchmark  = test_map();
    my $before_rss = rss_kib();
    my $started    = time;
    add_piece( $benchmark, piece("million-$ARG"), 'checked' => 123 )
        foreach 0 .. 999999;
    my $elapsed   = time - $started;
    my $after_rss = rss_kib();
    my $memory_delta
        = defined $before_rss && defined $after_rss
        ? $after_rss - $before_rss
        : -1;
    ok( cell( $benchmark, '' )->{'count'} == 1000000,
        'one million pieces are added for throughput and memory measurement'
    );
    say sprintf 'measure - add pieces=1000000 seconds=%.3f '
        . 'pieces_per_second=%.0f rss_before_kib=%s '
        . 'rss_after_kib=%s map_rss_delta_kib=%s',
        $elapsed, 1000000 / $elapsed, $before_rss // 'unknown',
        $after_rss // 'unknown', $memory_delta;

    my @base = map { piece("difference-benchmark-$ARG") } 0 .. 11999;
    my ( %selected, @lost );
    foreach my $id (@base) {
        my $address = substr bmw_b32($id), 0, 3;
        next if $selected{$address}++;
        push @lost, $id;
        last if @lost == 100;
    }
    my %lost            = map { $ARG => 1 } @lost;
    my $benchmark_left  = build_map( 'key' => $KEY, 'pieces' => \@base );
    my $benchmark_right = build_map(
        'key'    => $KEY,
        'pieces' => [ grep { not $lost{$ARG} } @base ],
    );
    $started = time;
    my $benchmark_compare = compare_maps( $benchmark_left, $benchmark_right );
    $elapsed = time - $started;
    ok( @{ $benchmark_compare->{'differences'} } == 100,
        'the comparison benchmark has exactly one hundred leaf differences' );
    say sprintf 'measure - compare differences=100 '
        . 'seconds=%.6f cells_looked=%d',
        $elapsed, $benchmark_compare->{'looked'};
} else {
    say 'info - quick mutation mode skips the '
        . 'million-piece and timing measurements';
}

## v1 files keep unix check times : read once as ntime, written as v2
{
    use AMOS7::NTIME qw| unix_to_ntime |;
    my $unix  = 1797932831;
    my $v2map = build_map(
        'key'    => $KEY,
        'pieces' => [ { 'id' => $one, 'wanted' => 2, 'checked' => $unix } ],
    );
    my $v2bytes = map_to_bytes($v2map);
    ok( $v2bytes =~ m|\Ap7 redundancy map 2\n|,
        'maps are always written as v2'
    );
    my ($body) = $v2bytes =~ m|\A(.*\n)checksum |s;
    $body =~ s|\Ap7 redundancy map 2|p7 redundancy map 1|;
    my $v1bytes = $body . 'checksum ' . bmw_b32( bmw384_bytes($body) ) . "\n";
    my ( $v1map, $why ) = map_from_bytes($v1bytes);
    my $ntime = unix_to_ntime( $unix, 0 );
    ok( defined $v1map && cell( $v1map, $one_address )->{'checked'} eq $ntime,
        'a v1 file converts its unix checks to ntime on read'
    ) or say "refused : ", $why // '';
    my $again = map_to_bytes($v1map);
    ok( $again =~ m|\Ap7 redundancy map 2\n| && $again =~ m| \Q$ntime\E\n|,
        'a v1 file read then written comes out v2 in ntime' );
    my ($v2back) = map_from_bytes($again);
    ok( defined $v2back
            && cell( $v2back, $one_address )->{'checked'} eq $ntime,
        'the v2 file reads back unchanged'
    );
    my $big = $body;
    $big =~ s|\b$unix\b|4294967296|g;
    my ( $none, $reason )
        = map_from_bytes(
        $big . 'checksum ' . bmw_b32( bmw384_bytes($big) ) . "\n" );
    ok( !defined $none, 'a v1 time beyond four bytes is refused' );
}

say "result - $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,,.,,.,.,.,,,..,,.,,,..,,.,.,.,,,.,.,...,..,,...,..,,.,.,,.,,...,...,.,.,
#PUV5GLJSYA7EBHDNZ4SSPRJU2QFONJHE33BQP5CGSGM5N7B4CGCLS4DIYHD7FBXCA66TXCCLYOC4S
#\\\|BMS2T7PJ75NPZNPGADDTITWFTIM25J4PLDDW7LXILB6IKMFT46X \ / AMOS7 \ YOURUM ::
#\[7]FSTI5I3TELYGZS3NFKS6OMNJHLNOGY5R4D6BGTMOR2J6WFTGNYCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
