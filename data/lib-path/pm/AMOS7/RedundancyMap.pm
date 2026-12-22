package AMOS7::RedundancyMap;

## sparse redundancy maps, keyed additive sums, and canonical native lines.

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use constant TRUE  => 5;
use constant FALSE => 0;

use Exporter;
use base qw| Exporter |;
use vars qw| @EXPORT_OK $VERSION |;

our $VERSION = qw| AMOS7::RedundancyMap-VERSION.YD6RPII |;

@EXPORT_OK = qw|
    new_map
    build_map
    place_map
    add_piece
    remove_piece
    merge_maps
    balance
    compare_maps
    complete_region
    map_to_bytes
    map_from_bytes
    keyed_sum
    key_mark
    sum128_add
    sum128_sub
    cell
    children
    cells_at
    MAX_COUNT
    MAX_NTIME
    MAX_MAP_BYTES
    CELL_BYTES
    |;

use AMOS7::N7FS::Sum qw| bmw384_bytes bmw_b32 |;
use AMOS7::NTIME     qw| unix_to_ntime |;

use constant MAX_COUNT     => 4294967295;
use constant MAX_NTIME     => "9223372036854775807";
use constant MAX_UNIX_V1   => 4294967295;
use constant MAX_MAP_BYTES => 134217728;
use constant CELL_BYTES    => 24;
use constant MAX_DIGITS    => 75;
use constant ZERO_SUM      => "\0" x 16;
use constant SUM_LABEL     => "p7 redundancy sum 1\0";
use constant MARK_LABEL    => "p7 redundancy key mark 1\0";

my @DIGITS = split //, 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

sub _die {
    die 'redundancy map : ' . shift() . "\n";
}

sub _uint {
    my ( $value, $maximum ) = @ARG;
    return FALSE if !defined $value or ref $value;
    return FALSE if $value                        !~ m|\A\d+\z|;
    return FALSE if length($value) > 1 and $value =~ m|\A0|;
    return FALSE if length($value) > length("$maximum");
    return FALSE
        if length($value) == length("$maximum")
        and $value gt "$maximum";
    return TRUE;
}

sub _digits {
    my $digits = shift // '';
    return
           _uint( $digits, MAX_DIGITS )
        && $digits >= 3
        && $digits % 3 == 0;
}

sub _key {
    my $key = shift;
    return
           defined $key
        && !ref $key
        && !utf8::is_utf8($key)
        && length($key) >= 1
        && length($key) <= 1024;
}

sub _id {
    my $id = shift;
    return
           defined $id
        && !ref $id
        && !utf8::is_utf8($id)
        && length($id) == 48;
}

sub _sum {
    my $sum = shift;
    return
           defined $sum
        && !ref $sum
        && !utf8::is_utf8($sum)
        && length($sum) == 16;
}

sub _map {
    return ref( $ARG[0] ) eq __PACKAGE__;
}

sub _address {
    my ( $map, $address, $depth ) = @ARG;
    return FALSE       if !defined $address or ref $address;
    return $depth == 0 if $depth == 0 && $address eq '';
    return FALSE       if $depth < 1 || $depth > $map->{'digits'};
    return FALSE       if length($address) != $depth;
    return $address =~ m|\A[A-Z2-7]+\z|;
}

sub _compatible {
    my ( $left, $right ) = @ARG;
    _die('two maps are needed')
        if !_map($left) || !_map($right);
    _die('map address size differs')
        if $left->{'digits'} != $right->{'digits'};
    _die('map key differs')
        if $left->{'key_mark'} ne $right->{'key_mark'};
    return TRUE;
}

sub key_mark {
    my $key = shift;
    _die('invalid key') if !_key($key);
    return unpack 'H16', bmw384_bytes( MARK_LABEL . $key );
}

sub keyed_sum {
    my ( $key, $id ) = @ARG;
    _die('invalid key')     if !_key($key);
    _die('invalid bmw-384') if !_id($id);
    my $labelled = SUM_LABEL . pack( 'N', length $key ) . $key . $id;
    return substr bmw384_bytes($labelled), 0, 16;
}

sub _sum128_combine {
    my ( $left, $right, $subtract ) = @ARG;
    my @left  = unpack 'N4', $left;
    my @right = unpack 'N4', $right;
    my $carry = 0;
    foreach my $at ( reverse 0 .. 3 ) {
        my $value
            = $subtract
            ? $left[$at] - $right[$at] - $carry
            : $left[$at] + $right[$at] + $carry;
        if ($subtract) {
            if ( $value < 0 ) {
                $value += 4294967296;
                $carry = 1;
            } else {
                $carry = 0;
            }
        } else {
            if ( $value > MAX_COUNT ) {
                $value -= 4294967296;
                $carry = 1;
            } else {
                $carry = 0;
            }
        }
        $left[$at] = $value;
    }
    return pack 'N4', @left;
}

sub sum128_add {
    my ( $left, $right ) = @ARG;
    _die('a 128 bit sum is sixteen bytes')
        if !_sum($left) || !_sum($right);
    return _sum128_combine( $left, $right, FALSE );
}

sub sum128_sub {
    my ( $left, $right ) = @ARG;
    _die('a 128 bit sum is sixteen bytes')
        if !_sum($left) || !_sum($right);
    return _sum128_combine( $left, $right, TRUE );
}

sub _sum128_scale {
    my ( $sum, $wanted ) = @_;
    return $sum if $wanted == 1;
    my $result    = ZERO_SUM;
    my $addend    = $sum;
    my $remaining = $wanted;
    while ($remaining) {
        $result = _sum128_combine( $result, $addend, FALSE )
            if $remaining % 2;
        $remaining = int( $remaining / 2 );
        $addend    = _sum128_combine( $addend, $addend, FALSE )
            if $remaining;
    }
    return $result;
}

sub _blank_map {
    my ( $digits, $mark, $key ) = @ARG;
    return bless {
        'digits'   => 0 + $digits,
        'key_mark' => $mark,
        'key'      => $key,
        'cells'    => [ map { {} } 0 .. $digits ],
        'checks'   => [ map { {} } 0 .. $digits ],
        },
        __PACKAGE__;
}

sub new_map {
    my %opt    = @_;
    my $digits = $opt{'digits'} // 3;
    _die('address digits are positive steps of three')
        if !_digits($digits);
    _die('invalid key') if !_key( $opt{'key'} );
    return _blank_map( $digits, key_mark( $opt{'key'} ), $opt{'key'} );
}

sub _require_key {
    my $map = shift;
    _die('this map has no key for new piece sums') if !_key( $map->{'key'} );
    return $map->{'key'};
}

sub _piece_address {
    my ( $map, $id ) = @ARG;
    return substr bmw_b32($id), 0, $map->{'digits'};
}

sub _piece_arguments {
    my ( $map, $id, $wanted, $checked ) = @ARG;
    _die('not a redundancy map') if !_map($map);
    _die('invalid bmw-384')      if !_id($id);
    _die('wanted copies are a positive 32 bit count')
        if !_uint( $wanted, MAX_COUNT ) || $wanted == 0;
    _die('invalid check time') if !_uint( $checked, MAX_NTIME );
    return TRUE;
}

sub add_piece {
    my ( $map, $id, %opt ) = @_;
    my $wanted  = $opt{'wanted'}  // 1;
    my $checked = $opt{'checked'} // 0;
    _piece_arguments( $map, $id, $wanted, $checked );
    my $key       = _require_key($map);
    my $root      = $map->{'cells'}->[0]{''};
    my $old_count = $root ? $root->{'count'} : 0;
    _die('map count overflow') if $old_count + $wanted > MAX_COUNT;
    my $address = _piece_address( $map, $id );
    my $sum     = _sum128_scale( keyed_sum( $key, $id ), $wanted );

    foreach my $depth ( reverse 0 .. $map->{'digits'} ) {
        my $prefix = substr $address, 0, $depth;
        my $known  = $map->{'checks'}->[$depth]{$prefix};
        if ( !defined $known || $checked < $known ) {
            $map->{'checks'}->[$depth]{$prefix} = "$checked";
        }
        my $floor = $map->{'checks'}->[$depth]{$prefix};
        my $cell  = $map->{'cells'}->[$depth]{$prefix} //= {
            'count'   => 0,
            'sum'     => ZERO_SUM,
            'checked' => $floor,
        };
        $cell->{'count'} += $wanted;
        $cell->{'sum'}     = _sum128_combine( $cell->{'sum'}, $sum, FALSE );
        $cell->{'checked'} = $floor;
    }
    return $map;
}

sub remove_piece {
    my ( $map, $id, %opt ) = @_;
    my $wanted = $opt{'wanted'} // 1;
    _piece_arguments( $map, $id, $wanted, $opt{'checked'} // 0 );
    my $key     = _require_key($map);
    my $address = _piece_address( $map, $id );
    my $leaf    = $map->{'cells'}->[ $map->{'digits'} ]{$address};
    _die('removing more pieces than the cell holds')
        if !defined $leaf || $leaf->{'count'} < $wanted;
    my $sum = _sum128_scale( keyed_sum( $key, $id ), $wanted );

    ## emptying a cell must use up its sum too : else the piece was not in ##
    ## it                                                                  ##
    _die('the removed piece is not the one in the cell')
        if $leaf->{'count'} == $wanted and $leaf->{'sum'} ne $sum;

    foreach my $depth ( reverse 0 .. $map->{'digits'} ) {
        my $prefix = substr $address, 0, $depth;
        my $cell   = $map->{'cells'}->[$depth]{$prefix};
        _die('map count underflow') if $cell->{'count'} < $wanted;
        $cell->{'count'} -= $wanted;
        $cell->{'sum'} = _sum128_combine( $cell->{'sum'}, $sum, TRUE );
        delete $map->{'cells'}->[$depth]{$prefix} if $cell->{'count'} == 0;
    }
    return $map;
}

sub _entry {
    my $entry = shift;
    return ( $entry, 1, 0 ) if _id($entry);
    _die('piece entries are raw bmw-384 values or hashes')
        if ref $entry ne 'HASH';
    my $id = $entry->{'id'};
    _die('invalid bmw-384') if !_id($id);
    return ( $id, $entry->{'wanted'} // 1, $entry->{'checked'} // 0 );
}

sub build_map {
    my %opt = @_;
    _die('pieces must be an array') if ref $opt{'pieces'} ne 'ARRAY';
    my $map
        = new_map( 'digits' => $opt{'digits'} // 3, 'key' => $opt{'key'} );
    foreach my $entry ( @{ $opt{'pieces'} } ) {
        my ( $id, $wanted, $checked ) = _entry($entry);
        add_piece( $map, $id, 'wanted' => $wanted, 'checked' => $checked );
    }
    return $map;
}

sub place_map {
    my %opt = @_;
    _die('disks must be an array of piece arrays')
        if ref $opt{'disks'} ne 'ARRAY';
    my %pieces;
    foreach my $disk ( @{ $opt{'disks'} } ) {
        _die('disks must be an array of piece arrays')
            if ref $disk ne 'ARRAY';
        foreach my $entry ( @{$disk} ) {
            my ( $id, undef, $checked ) = _entry($entry);
            _die('invalid check time') if !_uint( $checked, MAX_NTIME );
            $pieces{$id} = $checked
                if !exists $pieces{$id} || $checked < $pieces{$id};
        }
    }
    return build_map(
        'digits' => $opt{'digits'} // 3,
        'key'    => $opt{'key'},
        'pieces' => [
            map { { 'id' => $ARG, 'checked' => $pieces{$ARG} } }
            sort keys %pieces
        ],
    );
}

sub cell {
    my ( $map, $address ) = @ARG;
    $address = '' if defined $address && $address eq '-';
    _die('invalid cell address')
        if !_map($map)
        || !defined $address
        || length($address) > $map->{'digits'}
        || !_address( $map, $address, length $address );
    my $record = $map->{'cells'}->[ length $address ]{$address};
    return undef if !defined $record;
    return { %{$record} };
}

sub children {
    my ( $map, $prefix ) = @ARG;
    $prefix = '' if defined $prefix && $prefix eq '-';
    _die('invalid parent address')
        if !_map($map)
        || !defined $prefix
        || length($prefix) >= $map->{'digits'}
        || !_address( $map, $prefix, length $prefix );
    my $depth = length($prefix) + 1;
    my %children;
    foreach my $digit (@DIGITS) {
        my $address = $prefix . $digit;
        my $record  = $map->{'cells'}->[$depth]{$address};
        $children{$address} = { %{$record} } if defined $record;
    }
    return \%children;
}

sub cells_at {
    my ( $map, $depth ) = @ARG;
    _die('invalid level')
        if !_map($map) || !_uint( $depth, $map->{'digits'} );
    return {
        map { $ARG => { %{ $map->{'cells'}->[$depth]{$ARG} } } }
            keys %{ $map->{'cells'}->[$depth] }
    };
}

sub merge_maps {
    my @maps = @ARG == 1 && ref $ARG[0] eq 'ARRAY' ? @{ $ARG[0] } : @ARG;
    _die('merge needs at least one map') if !@maps;
    _die('not a redundancy map')         if grep { !_map($ARG) } @maps;
    $_->{'digits'} == $maps[0]{'digits'}
        && $_->{'key_mark'} eq $maps[0]{'key_mark'}
        || _die('merge map identity differs')
        foreach @maps;
    my ($key) = grep { defined $ARG } map { $ARG->{'key'} } @maps;
    my $merged = _blank_map( $maps[0]{'digits'}, $maps[0]{'key_mark'}, $key );

    foreach my $map (@maps) {
        foreach my $depth ( 0 .. $map->{'digits'} ) {
            foreach my $address ( keys %{ $map->{'checks'}->[$depth] } ) {
                my $checked = $map->{'checks'}->[$depth]{$address};
                my $known   = $merged->{'checks'}->[$depth]{$address};
                $merged->{'checks'}->[$depth]{$address} = $checked
                    if !defined $known || $checked < $known;
            }
            foreach my $address ( keys %{ $map->{'cells'}->[$depth] } ) {
                my $source = $map->{'cells'}->[$depth]{$address};
                my $target = $merged->{'cells'}->[$depth]{$address} //= {
                    'count'   => 0,
                    'sum'     => ZERO_SUM,
                    'checked' => $source->{'checked'},
                };
                _die('map count overflow')
                    if $target->{'count'} + $source->{'count'} > MAX_COUNT;
                $target->{'count'} += $source->{'count'};
                $target->{'sum'}
                    = _sum128_combine( $target->{'sum'}, $source->{'sum'},
                    FALSE );
            }
        }
    }
    foreach my $depth ( 0 .. $merged->{'digits'} ) {
        foreach my $address ( keys %{ $merged->{'cells'}->[$depth] } ) {
            $merged->{'cells'}->[$depth]{$address}{'checked'}
                = $merged->{'checks'}->[$depth]{$address};
        }
    }
    return $merged;
}

sub balance {
    my ( $places, $should ) = @ARG;
    _die('places must be a nonempty map array')
        if ref $places ne 'ARRAY' || !@{$places};
    my $actual = merge_maps($places);
    _compatible( $actual, $should );
    my %cells;
    foreach my $depth ( 0 .. $actual->{'digits'} ) {
        foreach my $map ( $actual, $should ) {
            $cells{$ARG} = TRUE foreach keys %{ $map->{'cells'}->[$depth] };
        }
    }
    my @result;
    foreach my $address (
        sort { length($a) <=> length($b) || $a cmp $b }
        keys %cells
    ) {
        my $left      = $actual->{'cells'}->[ length $address ]{$address};
        my $right     = $should->{'cells'}->[ length $address ]{$address};
        my $left_sum  = $left  ? $left->{'sum'}  : ZERO_SUM;
        my $right_sum = $right ? $right->{'sum'} : ZERO_SUM;
        my $count     = ( $left ? $left->{'count'} : 0 )
            - ( $right ? $right->{'count'} : 0 );
        my $sum_equal = $left_sum eq $right_sum ? TRUE : FALSE;
        push @result,
            {
            'address'   => $address,
            'count'     => $count,
            'sum'       => sum128_sub( $left_sum, $right_sum ),
            'sum_equal' => $sum_equal,
            'state'     => $count < 0 ? 'missing'
            : $count > 0  ? 'surplus'
            : !$sum_equal ? 'cancelled'
            :               'balanced',
            };
    }
    return \@result;
}

sub _same_cell {
    my ( $left, $right ) = @ARG;
    return ( $left ? $left->{'count'} : 0 )
        == ( $right ? $right->{'count'} : 0 )
        && ( $left  ? $left->{'sum'}    : ZERO_SUM ) eq
        ( $right ? $right->{'sum'} : ZERO_SUM );
}

sub _remote_children {
    my ( $callback, $side, $map, $prefix ) = @ARG;
    my $records
        = defined $callback
        ? $callback->( $side, $map, $prefix )
        : children( $map, $prefix );
    _die('children callback must return a hash') if ref $records ne 'HASH';
    my $depth = length($prefix) + 1;
    foreach my $address ( keys %{$records} ) {
        _die('children callback returned a wrong address')
            if !_address( $map, $address, $depth )
            || substr( $address, 0, length $prefix ) ne $prefix;
        my $record = $records->{$address};
        _die('children callback returned a wrong cell')
            if ref $record ne 'HASH'
            || !_uint( $record->{'count'}, MAX_COUNT )
            || $record->{'count'} == 0
            || !_sum( $record->{'sum'} );
    }
    return $records;
}

sub compare_maps {
    my ( $left, $right, %opt ) = @_;
    _compatible( $left, $right );
    my $share = $opt{'max_share'} // 1;
    _die('maximum differing share is between zero and one')
        if !defined $share
        || ref $share
        || $share !~ m{\A(?:0|1|0?\.\d+|1\.0+)\z}
        || $share > 1;
    my $callback = $opt{'children'};
    _die('children must be a callback')
        if defined $callback && ref $callback ne 'CODE';
    my $looked = 1;
    return {
        'looked'      => $looked,
        'stopped'     => FALSE,
        'differences' => [],
        }
        if _same_cell( $left->{'cells'}->[0]{''},
        $right->{'cells'}->[0]{''} );

    my @parents = ('');
    my @differences;
    foreach my $depth ( 1 .. $left->{'digits'} ) {
        my @next;
        my $different   = 0;
        my $level_cells = 0;
        foreach my $prefix (@parents) {
            my $left_children
                = _remote_children( $callback, 'left', $left, $prefix );
            my $right_children
                = _remote_children( $callback, 'right', $right, $prefix );
            foreach my $digit (@DIGITS) {
                my $address = $prefix . $digit;
                my $l       = $left_children->{$address};
                my $r       = $right_children->{$address};
                $looked++;
                $level_cells++;
                next if _same_cell( $l, $r );
                $different++;
                if ( $depth == $left->{'digits'} ) {
                    push @differences, $address;
                } else {
                    push @next, $address;
                }
            }
        }
        if (   $depth < $left->{'digits'}
            && $different > $share * $level_cells ) {
            return {
                'looked'      => $looked,
                'stopped'     => TRUE,
                'stop_depth'  => $depth,
                'share'       => $different / $level_cells,
                'differences' => [],
            };
        }
        @parents = @next;
        last if !@parents;
    }
    return {
        'looked'      => $looked,
        'stopped'     => FALSE,
        'differences' => \@differences,
    };
}

sub _exact_pieces {
    my ( $map, $address, $pieces ) = @_;
    _die('exact pieces must be an array') if ref $pieces ne 'ARRAY';
    my $key = _require_key($map);
    my %counts;
    my ( $count, $sum ) = ( 0, ZERO_SUM );
    foreach my $entry ( @{$pieces} ) {
        my ( $id, $wanted, undef ) = _entry($entry);
        _piece_arguments( $map, $id, $wanted, 0 );
        _die('piece lies outside the completed cell')
            if _piece_address( $map, $id ) ne $address;
        _die('region count overflow') if $count + $wanted > MAX_COUNT;
        $count += $wanted;
        $counts{$id} += $wanted;
        $sum = _sum128_combine( $sum,
            _sum128_scale( keyed_sum( $key, $id ), $wanted ), FALSE );
    }
    return ( \%counts, { 'count' => $count, 'sum' => $sum } );
}

sub complete_region {
    my ( $left, $right, $address, $left_pieces, $right_pieces ) = @ARG;
    _compatible( $left, $right );
    _die('completion needs one full leaf address')
        if !_address( $left, $address, $left->{'digits'} );
    my ( $left_counts, $left_actual )
        = _exact_pieces( $left, $address, $left_pieces );
    my ( $right_counts, $right_actual )
        = _exact_pieces( $right, $address, $right_pieces );
    my @changed;
    push @changed,
        'left'
        if !_same_cell( $left->{'cells'}->[ $left->{'digits'} ]{$address},
        $left_actual );
    push @changed,
        'right'
        if !_same_cell( $right->{'cells'}->[ $right->{'digits'} ]{$address},
        $right_actual );
    return {
        'state'         => 'changed',
        'changed_sides' => \@changed,
        'missing'       => [],
        'surplus'       => [],
        }
        if @changed;

    my ( @missing, @surplus );
    my %ids = map { $ARG => TRUE }
        ( keys %{$left_counts}, keys %{$right_counts} );
    foreach my $id ( sort keys %ids ) {
        my $difference
            = ( $right_counts->{$id} // 0 ) - ( $left_counts->{$id} // 0 );
        push @missing, ($id) x $difference  if $difference > 0;
        push @surplus, ($id) x -$difference if $difference < 0;
    }
    return {
        'state'         => 'completed',
        'changed_sides' => [],
        'missing'       => \@missing,
        'surplus'       => \@surplus,
    };
}

sub _ordered {
    return sort { length($a) <=> length($b) || $a cmp $b } @ARG;
}

sub _validate_map {
    my $map = shift;
    return 'map'    if !_map($map);
    return 'limits' if !_digits( $map->{'digits'} );
    return 'key'    if ( $map->{'key_mark'} // '' ) !~ m|\A[0-9a-f]{16}\z|;
    return 'cells'
        if ref $map->{'cells'} ne 'ARRAY'
        || ref $map->{'checks'} ne 'ARRAY'
        || @{ $map->{'cells'} } != $map->{'digits'} + 1
        || @{ $map->{'checks'} } != $map->{'digits'} + 1;

    foreach my $depth ( 0 .. $map->{'digits'} ) {
        return 'cells'
            if ref $map->{'cells'}->[$depth] ne 'HASH'
            || ref $map->{'checks'}->[$depth] ne 'HASH';
        foreach my $address ( keys %{ $map->{'checks'}->[$depth] } ) {
            return 'address'
                if !_address( $map, $address, $depth );
            return 'limits'
                if !_uint( $map->{'checks'}->[$depth]{$address}, MAX_NTIME );
        }
        foreach my $address ( keys %{ $map->{'cells'}->[$depth] } ) {
            my $record = $map->{'cells'}->[$depth]{$address};
            return 'address' if !_address( $map, $address, $depth );
            return 'cells'   if ref $record ne 'HASH';
            return 'limits'
                if !_uint( $record->{'count'}, MAX_COUNT )
                || $record->{'count'} == 0
                || !_uint( $record->{'checked'}, MAX_NTIME );
            return 'sum' if !_sum( $record->{'sum'} );
            return 'checks'
                if ( $map->{'checks'}->[$depth]{$address} // '' ) ne
                $record->{'checked'};
        }
    }

    foreach my $depth ( 0 .. $map->{'digits'} - 1 ) {
        my %count;
        my %sum;
        my %checked;
        foreach my $address ( keys %{ $map->{'cells'}->[ $depth + 1 ] } ) {
            my $parent = substr $address, 0, $depth;
            my $record = $map->{'cells'}->[ $depth + 1 ]{$address};
            $count{$parent} += $record->{'count'};
            $sum{$parent} = _sum128_combine( $sum{$parent} // ZERO_SUM,
                $record->{'sum'}, FALSE );
        }
        foreach my $address ( keys %{ $map->{'checks'}->[ $depth + 1 ] } ) {
            my $parent = substr $address, 0, $depth;
            my $time   = $map->{'checks'}->[ $depth + 1 ]{$address};
            $checked{$parent} = $time
                if !defined $checked{$parent} || $time < $checked{$parent};
        }
        foreach my $address ( keys %{ $map->{'cells'}->[$depth] } ) {
            my $record = $map->{'cells'}->[$depth]{$address};
            return 'levels'
                if ( $count{$address} // 0 ) != $record->{'count'}
                || ( $sum{$address} // ZERO_SUM ) ne $record->{'sum'};
        }
        foreach my $address ( keys %{ $map->{'checks'}->[$depth] } ) {
            return 'checks'
                if !defined $checked{$address}
                || $checked{$address} ne $map->{'checks'}->[$depth]{$address};
        }
    }
    return undef;
}

sub map_to_bytes {
    my $map   = shift;
    my $error = _validate_map($map);
    _die("invalid map : $error") if defined $error;
    my $body = join '',
        "p7 redundancy map 2\n",
        "digits $map->{'digits'}\n",
        "key $map->{'key_mark'}\n";
    foreach my $depth ( 0 .. $map->{'digits'} ) {
        foreach
            my $address ( _ordered( keys %{ $map->{'cells'}->[$depth] } ) ) {
            my $record = $map->{'cells'}->[$depth]{$address};
            my $name   = length $address ? $address : '-';
            $body .= join( ' ',
                'cell', $name, $record->{'count'},
                unpack( 'H32', $record->{'sum'} ),
                $record->{'checked'} ) . "\n";
        }
    }
    foreach my $depth ( 0 .. $map->{'digits'} ) {
        foreach
            my $address ( _ordered( keys %{ $map->{'checks'}->[$depth] } ) ) {
            next if exists $map->{'cells'}->[$depth]{$address};
            my $name = length $address ? $address : '-';
            $body .= join( ' ',
                'floor', $name, $map->{'checks'}->[$depth]{$address} ) . "\n";
        }
    }
    my $bytes = $body . 'checksum ' . bmw_b32( bmw384_bytes($body) ) . "\n";
    _die('map byte limit exceeded') if length($bytes) > MAX_MAP_BYTES;
    return $bytes;
}

## a v1 unix check time as ntime [ before ntime zero is ntime zero ]
sub _legacy_ntime {
    my $unix = shift;
    return '0' if $unix <= 1023228000;
    return unix_to_ntime( $unix, 0 );
}

sub _read_refusal {
    my $reason = shift;
    return wantarray ? ( undef, $reason ) : undef;
}

sub _wire_order {
    my ( $previous, $address ) = @ARG;
    return TRUE if !defined $previous;
    return length($previous) < length($address)
        || length($previous) == length($address) && $previous lt $address;
}

sub map_from_bytes {
    my ( $bytes, %opt ) = @_;
    $bytes //= '';
    return _read_refusal('too_large') if length($bytes) > MAX_MAP_BYTES;
    return _read_refusal('encoding')
        if utf8::is_utf8($bytes)
        || $bytes !~ m|\n\z|
        || $bytes =~ m|[^\x20-\x7e\n]|;
    my $checksum_at = rindex( $bytes, "\n", length($bytes) - 2 );
    return _read_refusal('encoding') if $checksum_at < 0;
    my $body     = substr( $bytes, 0, $checksum_at + 1 );
    my $sum_line = substr( $bytes, $checksum_at + 1 );
    return _read_refusal('checksum')
        if $sum_line !~ m|\Achecksum ([A-Z2-7]{77})\n\z|;
    return _read_refusal('checksum')
        if bmw_b32( bmw384_bytes($body) ) ne $1;

    my @lines = split m|\n|, $body, -1;
    pop @lines;
    my $format = shift @lines // '';
    return _read_refusal('version')
        if $format ne 'p7 redundancy map 1'
        && $format ne 'p7 redundancy map 2';
    ## a v1 file keeps unix check times : converted to ntime once, here ##
    my $legacy = $format eq 'p7 redundancy map 1';
    return _read_refusal('header') if @lines < 2;
    my $digits_line = shift @lines;
    my $key_line    = shift @lines;
    return _read_refusal('header') if $digits_line !~ m|\Adigits (\d+)\z|;
    my $digits = $1;
    return _read_refusal('header') if $key_line !~ m|\Akey ([0-9a-f]{16})\z|;
    my $mark = $1;
    return _read_refusal('limits') if !_digits($digits);
    my $map = _blank_map( $digits, $mark, undef );
    my ( $kind, $previous ) = ( 'cell', undef );

    foreach my $line (@lines) {
        if ( $line =~ m{\Acell (-|[A-Z2-7]+) (\d+) ([0-9a-f]{32}) (\d+)\z} ) {
            return _read_refusal('order') if $kind ne 'cell';
            my ( $name, $count, $sum, $checked ) = ( $1, $2, $3, $4 );
            my $address = $name eq '-' ? '' : $name;
            my $depth   = length $address;
            return _read_refusal('address')
                if !_address( $map, $address, $depth );
            return _read_refusal('order')
                if !_wire_order( $previous, $address );
            return _read_refusal('limits')
                if !_uint( $count, MAX_COUNT )
                || $count == 0
                || !_uint( $checked, $legacy ? MAX_UNIX_V1 : MAX_NTIME );
            $checked = _legacy_ntime($checked) if $legacy;
            $map->{'cells'}->[$depth]{$address} = {
                'count'   => 0 + $count,
                'sum'     => pack( 'H32', $sum ),
                'checked' => $checked,
            };
            $map->{'checks'}->[$depth]{$address} = $checked;
            $previous = $address;
        } elsif ( $line =~ m{\Afloor (-|[A-Z2-7]+) (\d+)\z} ) {
            if ( $kind eq 'cell' ) {
                $kind     = 'floor';
                $previous = undef;
            }
            my ( $name, $checked ) = ( $1, $2 );
            my $address = $name eq '-' ? '' : $name;
            my $depth   = length $address;
            return _read_refusal('address')
                if !_address( $map, $address, $depth );
            return _read_refusal('order')
                if !_wire_order( $previous, $address )
                || exists $map->{'checks'}->[$depth]{$address};
            return _read_refusal('limits')
                if !_uint( $checked, $legacy ? MAX_UNIX_V1 : MAX_NTIME );
            $checked = _legacy_ntime($checked) if $legacy;
            $map->{'checks'}->[$depth]{$address} = $checked;
            $previous = $address;
        } else {
            return _read_refusal('lines');
        }
    }
    my $error = _validate_map($map);
    return _read_refusal($error) if defined $error;
    if ( exists $opt{'key'} ) {
        return _read_refusal('key') if !_key( $opt{'key'} );
        return _read_refusal('key') if key_mark( $opt{'key'} ) ne $mark;
        $map->{'key'} = $opt{'key'};
    }
    return wantarray ? ( $map, undef ) : $map;
}

1;

#,,,.,...,..,,,.,,.,.,,,.,,..,,,,,,,,,,.,,,..,..,,...,...,...,.,,,.,,,.,.,..,,
#6LAFM6GGT3A7WAVSTG3WXPOG323CLOVFMLG4FTSSUD6PW7MO4DB5EAKHG7N33B6L6ZYLCCD2ISVOE
#\\\|J2GEMMRAUY2MZQ3P5KZZ2P26WB2YCVA2SI663BIV5E37TY25VBK \ / AMOS7 \ YOURUM ::
#\[7]BN44TUJXLAZWC6MPMCE52EP7ANLSBRR2NJ3PHLDBDKCCQJLQ3KAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
