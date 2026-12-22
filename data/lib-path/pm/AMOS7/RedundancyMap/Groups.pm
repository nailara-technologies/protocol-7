## [:< ##

package AMOS7::RedundancyMap::Groups;    ###############################

## index names and sizes as drillable, squarified redundancy groups.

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

our $VERSION = qw| AMOS7::RedundancyMap::Groups-VERSION.4NBMROI |;

@EXPORT_OK = qw|
    build_group_view
    group_rectangles
    render_treemap
    format_group_table
    GROUP_WIDTH
    GROUP_HEIGHT
    GROUP_LEGEND
    |;

use AMOS7::RedundancyMap::Picture qw| cell_colour |;
use AMOS7::TERM::Frame            qw| frame_color_enabled |;

use constant GROUP_WIDTH  => 60;
use constant GROUP_HEIGHT => 20;
use constant GROUP_LEGEND =>
    '- missing  + surplus  . ok  * mixed  space empty';

my @DIMENSIONS = qw| category type place folder |;

sub _die {
    die 'redundancy groups : ' . shift() . "\n";
}

sub _uint {
    my $value = shift;
    return defined $value && !ref $value && $value =~ m|\A\d+\z|;
}

sub _text {
    my $value = shift;
    return defined $value && !ref $value;
}

sub _piece {
    my $piece = shift;
    _die('pieces must contain hashes') if ref $piece ne qw| HASH |;
    _die('piece id must be base32 bmw-384')
        if ( $piece->{'id'} // '' ) !~ m|\A[A-Z2-7]{77}\z|;
    _die('piece size must be an unsigned integer')
        if !_uint( $piece->{'size'} // 0 );
    _die('wanted copies must be an unsigned integer')
        if !_uint( $piece->{'wanted'} // 0 );
    _die('present copies must be an unsigned integer')
        if !_uint( $piece->{'present'} // 0 );
    _die('piece categories must be an array')
        if ref( $piece->{'categories'} // [] ) ne qw| ARRAY |;
    _die('category wanted counts must be a hash')
        if ref( $piece->{'category_wanted'} // {} ) ne qw| HASH |;
    _die('piece places must be an array')
        if ref( $piece->{'places'} // [] ) ne qw| ARRAY |;

    _die('piece folders must be an array')
        if ref( $piece->{'folders'} // [] ) ne qw| ARRAY |;

    foreach my $key (qw| name folder type |) {
        _die("piece $key must be text")
            if exists $piece->{$key} && !_text( $piece->{$key} );
    }
    my %copy = %{$piece};
    $copy{'size'}            = 0 + ( $piece->{'size'}    // 0 );
    $copy{'wanted'}          = 0 + ( $piece->{'wanted'}  // 0 );
    $copy{'present'}         = 0 + ( $piece->{'present'} // 0 );
    $copy{'name'}            = $piece->{'name'}   // $piece->{'id'};
    $copy{'folder'}          = $piece->{'folder'} // '';
    $copy{'type'}            = $piece->{'type'}   // qw| unknown |;
    $copy{'categories'}      = [ @{ $piece->{'categories'}      // [] } ];
    $copy{'category_wanted'} = { %{ $piece->{'category_wanted'} // {} } };
    $copy{'places'}          = [ @{ $piece->{'places'}          // [] } ];
    $copy{'folders'}         = [ @{ $piece->{'folders'}         // [] } ];
    return \%copy;
}

sub _coverage {
    my $record  = shift;
    my $missing = $record->{'missing_copies'} > 0;
    my $surplus = $record->{'surplus_copies'} > 0;
    $record->{'state'}
        = $missing && $surplus ? qw| mixed |
        : $missing             ? qw| missing |
        : $surplus             ? qw| surplus |
        :                        qw| ok |;
    my $count = $record->{'copies_present'} - $record->{'copies_wanted'};
    $count = -1 if $record->{'state'} eq qw| missing | && $count >= 0;
    $count =  1 if $record->{'state'} eq qw| surplus | && $count <= 0;
    $count
        = $record->{'missing_bytes'} >= $record->{'surplus_bytes'} ? -1 : 1
        if $record->{'state'} eq qw| mixed | && $count == 0;
    $record->{'count'} = $count;
    return $record;
}

sub _totals {
    my ( $name, $path, $parts ) = @ARG;
    my $record = {
        qw| name |           => $name,
        qw| path |           => $path,
        qw| bytes |          => 0,
        qw| copies_wanted |  => 0,
        qw| copies_present | => 0,
        qw| surplus_bytes |  => 0,
        qw| missing_bytes |  => 0,
        qw| surplus_copies | => 0,
        qw| missing_copies | => 0,
        qw| pieces |         => scalar @{$parts},
    };
    foreach my $part ( @{$parts} ) {
        my $missing = $part->{'wanted'} - $part->{'present'};
        my $surplus = -$missing;
        $record->{'bytes'}          += $part->{'size'} * $part->{'present'};
        $record->{'copies_wanted'}  += $part->{'wanted'};
        $record->{'copies_present'} += $part->{'present'};
        $record->{'missing_copies'} += $missing if $missing > 0;
        $record->{'surplus_copies'} += $surplus if $surplus > 0;
        $record->{'missing_bytes'}  += $part->{'size'} * $missing
            if $missing > 0;
        $record->{'surplus_bytes'} += $part->{'size'} * $surplus
            if $surplus > 0;
    }
    return _coverage($record);
}

sub _part {
    my ( $piece, $path, $wanted, $present ) = @ARG;
    my $part = { %{$piece} };
    $part->{'wanted'}  = $wanted;
    $part->{'present'} = $present;
    my $total = _totals( $piece->{'name'}, $path, [$part] );
    $part->{'totals'} = $total;
    $part->{'path'}   = $path;
    return $part;
}

sub _cells {
    my $part = shift;
    my @cells;
    foreach my $depth ( 0 .. 3 ) {
        my $address = $depth ? substr( $part->{'id'}, 0, $depth ) : qw| - |;
        my $path    = $part->{'path'} . '/cell/' . $address;
        my $cell    = _totals( $address, $path, [$part] );
        $cell->{'address'} = $address;
        push @cells, $cell;
    }
    return \@cells;
}

sub _root_groups {
    my ( $pieces, $by, $known_places ) = @ARG;
    my %groups;
    foreach my $original ( @{$pieces} ) {
        my $piece = _piece($original);
        if ( $by eq qw| category | ) {
            foreach my $category ( @{ $piece->{'categories'} } ) {
                _die('category names must be text')
                    if !_text($category);
                my $wanted = $piece->{'category_wanted'}{$category}
                    // $piece->{'wanted'};
                _die('category wanted counts must be unsigned integers')
                    if !_uint($wanted);
                my $path = "category/$category";
                push @{ $groups{$path}{'parts'} },
                    _part( $piece, "$path/piece/$piece->{'id'}", 0 + $wanted,
                    $piece->{'present'} );
                $groups{$path}{'name'} = $category;
            }
        } elsif ( $by eq qw| place | ) {
            my %places = map { $ARG => TRUE } @{ $piece->{'places'} };
            push @{ $groups{'_known'} }, keys %places;
        } else {
            ## a node referenced from several folders lists under each one,
            ## its copies counted once per folder group
            my @names
                = $by eq qw| folder |
                ? grep {length} @{ $piece->{'folders'} }
                : ();
            @names = ( $piece->{$by} ) if !@names;
            foreach my $name (
                map { ( !defined $ARG || $ARG eq '' ) ? qw| <none> | : $ARG }
                @names ) {
                my $path = "$by/$name";
                push @{ $groups{$path}{'parts'} },
                    _part( $piece, "$path/piece/$piece->{'id'}",
                    $piece->{'wanted'}, $piece->{'present'} );
                $groups{$path}{'name'} = $name;
            }
        }
    }
    if ( $by eq qw| place | ) {
        my %places = map { $ARG => TRUE }
            ( @{$known_places}, @{ delete $groups{'_known'} // [] } );
        foreach my $place ( sort keys %places ) {
            _die('place names must be text') if !_text($place);
            my $path = "place/$place";
            $groups{$path}{'name'} = $place;
            foreach my $original ( @{$pieces} ) {
                my $present = grep { $ARG eq $place }
                    @{ $original->{'places'} // [] };
                my $piece = _piece($original);
                push @{ $groups{$path}{'parts'} },
                    _part(
                    $piece,
                    "$path/piece/$original->{'id'}",
                    $original->{'wanted'} // 0,
                    $present ? 1 : 0
                    );
            }
        }
    }
    my @groups;
    foreach my $path ( keys %groups ) {
        my $parts = $groups{$path}{'parts'} // [];
        @{$parts} = sort {
            $b->{'size'} * $b->{'present'} <=> $a->{'size'} * $a->{'present'}
                || $a->{'path'} cmp $b->{'path'}
        } @{$parts};
        my $group
            = _totals( $groups{$path}{'name'}, $path, $parts );
        $group->{'parts'} = $parts;
        push @groups, $group;
    }
    @groups = sort {
        $b->{'bytes'} <=> $a->{'bytes'} || $a->{'path'} cmp $b->{'path'}
    } @groups;
    return \@groups;
}

sub build_group_view {
    my %opt    = @ARG;
    my $pieces = $opt{'pieces'} // [];
    _die('pieces must be an array') if ref $pieces ne qw| ARRAY |;
    my $by = $opt{'by'} // qw| category |;
    _die('group dimension must be category, type, place, or folder')
        if !grep { $ARG eq $by } @DIMENSIONS;
    _die('known places must be an array')
        if ref( $opt{'places'} // [] ) ne qw| ARRAY |;
    my $groups = _root_groups( $pieces, $by, $opt{'places'} // [] );
    my $open   = $opt{'open'};
    return {
        qw| by |      => $by,
        qw| kind |    => qw| groups |,
        qw| path |    => '',
        qw| records | => $groups,
        }
        if !defined $open || $open eq '';

    foreach my $group ( @{$groups} ) {
        return {
            qw| by |      => $by,
            qw| kind |    => qw| pieces |,
            qw| path |    => $open,
            qw| records | =>
                [ map { $ARG->{'totals'} } $group->{'parts'}->@* ],
            }
            if $open eq $group->{'path'};
        foreach my $part ( $group->{'parts'}->@* ) {
            my $cells = _cells($part);
            return {
                qw| by |      => $by,
                qw| kind |    => qw| cells |,
                qw| path |    => $open,
                qw| records | => $cells,
                }
                if $open eq $part->{'path'};
            foreach my $cell ( @{$cells} ) {
                return {
                    qw| by |      => $by,
                    qw| kind |    => qw| cell |,
                    qw| path |    => $open,
                    qw| records | => [$cell],
                    }
                    if $open eq $cell->{'path'};
            }
        }
    }
    _die("unknown group path [ $open ]");
}

sub _worst {
    my ( $row, $side ) = @ARG;
    return 0 if !@{$row} || $side <= 0;
    my $sum = 0;
    my ( $minimum, $maximum );
    foreach my $item ( @{$row} ) {
        my $area = $item->{'area'};
        $sum += $area;
        $minimum = $area if !defined $minimum || $area < $minimum;
        $maximum = $area if !defined $maximum || $area > $maximum;
    }
    my $square = $side * $side;
    my $first  = $square * $maximum / ( $sum * $sum );
    my $second = $sum * $sum / ( $square * $minimum );
    return $first > $second ? $first : $second;
}

sub _lay_row {
    my ( $row, $x, $y, $width, $height, $vertical ) = @ARG;
    my $sum = 0;
    $sum += $ARG->{'area'} foreach @{$row};
    my @rectangles;
    if ($vertical) {
        my $thick = $sum / $height;
        my $at    = $y;
        foreach my $index ( 0 .. $#{$row} ) {
            my $length
                = $index == $#{$row}
                ? $y + $height - $at
                : $row->[$index]{'area'} / $thick;
            push @rectangles,
                {
                qw| record | => $row->[$index]{'record'},
                qw| x |      => $x,
                qw| y |      => $at,
                qw| width |  => $thick,
                qw| height | => $length,
                };
            $at += $length;
        }
        return ( \@rectangles, $thick );
    }
    my $thick = $sum / $width;
    my $at    = $x;
    foreach my $index ( 0 .. $#{$row} ) {
        my $length
            = $index == $#{$row}
            ? $x + $width - $at
            : $row->[$index]{'area'} / $thick;
        push @rectangles,
            {
            qw| record | => $row->[$index]{'record'},
            qw| x |      => $at,
            qw| y |      => $y,
            qw| width |  => $length,
            qw| height | => $thick,
            };
        $at += $length;
    }
    return ( \@rectangles, $thick );
}

sub _squarify {
    my ( $items, $x, $y, $width, $height ) = @ARG;
    return () if !@{$items};
    if ( @{$items} == 1 ) {
        return {
            qw| record | => $items->[0]{'record'},
            qw| x |      => $x,
            qw| y |      => $y,
            qw| width |  => $width,
            qw| height | => $height,
        };
    }
    my $vertical = $width >= $height;
    my $side     = $vertical ? $height : $width;
    my @row      = ( shift @{$items} );
    while ( @{$items}
        && _worst( [ @row, $items->[0] ], $side ) <= _worst( \@row, $side ) )
    {
        push @row, shift @{$items};
    }
    my ( $laid, $thick )
        = _lay_row( \@row, $x, $y, $width, $height, $vertical );
    my @rest
        = $vertical
        ? _squarify( $items, $x + $thick, $y, $width - $thick, $height )
        : _squarify( $items, $x, $y + $thick, $width, $height - $thick );
    return ( @{$laid}, @rest );
}

sub group_rectangles {
    my ( $records, %opt ) = @ARG;
    _die('group records must be an array') if ref $records ne qw| ARRAY |;
    my $width  = $opt{'width'}  // GROUP_WIDTH;
    my $height = $opt{'height'} // GROUP_HEIGHT;
    _die('treemap dimensions must be positive integers')
        if !_uint($width)
        || !_uint($height)
        || $width < 1
        || $height < 1;
    my @items;
    my $total = 0;
    foreach my $record ( @{$records} ) {
        _die('group record must be a hash') if ref $record ne qw| HASH |;
        _die('group bytes must be an unsigned integer')
            if !_uint( $record->{'bytes'} // 0 );
        next if !$record->{'bytes'};
        push @items,
            {
            qw| record | => $record,
            qw| bytes |  => 0 + $record->{'bytes'},
            };
        $total += $record->{'bytes'};
    }
    return [] if !$total;
    @items = sort {
               $b->{'bytes'} <=> $a->{'bytes'}
            || $a->{'record'}{'path'} cmp $b->{'record'}{'path'}
    } @items;
    $ARG->{'area'} = $ARG->{'bytes'} * $width * $height / $total
        foreach @items;
    return [ _squarify( \@items, 0, 0, $width, $height ) ];
}

sub _mark {
    my $record = shift;
    return qw| * | if ( $record->{'state'} // '' ) eq qw| mixed |;
    return qw| - | if ( $record->{'state'} // '' ) eq qw| missing |;
    return qw| + | if ( $record->{'state'} // '' ) eq qw| surplus |;
    return qw| . |;
}

sub _fg {
    return sprintf "\e[38;2;%d;%d;%dm", @{ shift() };
}

sub _bg {
    return sprintf "\e[48;2;%d;%d;%dm", @{ shift() };
}

sub render_treemap {
    my ( $records, %opt ) = @ARG;
    my $width      = $opt{'width'}  // GROUP_WIDTH;
    my $height     = $opt{'height'} // GROUP_HEIGHT;
    my $rectangles = group_rectangles( $records, %opt );
    my @cells      = map {undef} 1 .. $width * $height;
    foreach my $rectangle ( @{$rectangles} ) {
        foreach my $row ( 0 .. $height - 1 ) {
            next
                if $row + 0.5 < $rectangle->{'y'}
                || $row + 0.5 >= $rectangle->{'y'} + $rectangle->{'height'};
            foreach my $column ( 0 .. $width - 1 ) {
                next
                    if $column + 0.5 < $rectangle->{'x'}
                    || $column + 0.5
                    >= $rectangle->{'x'} + $rectangle->{'width'};
                $cells[ $row * $width + $column ] = $rectangle->{'record'};
            }
        }
    }
    my $colour = frame_color_enabled( $opt{'handle'} // \*STDOUT );
    my $marks  = $opt{'marks'} || !$colour;
    my @lines;
    if ($marks) {
        foreach my $row ( 0 .. $height - 1 ) {
            my $line = '';
            foreach my $column ( 0 .. $width - 1 ) {
                my $record = $cells[ $row * $width + $column ];
                if ( !defined $record ) {
                    $line
                        .= _bg( cell_colour( { qw| empty | => TRUE } ) )
                        . ' '
                        . "\e[0m"
                        if $colour;
                    $line .= ' ' if !$colour;
                    next;
                }
                my $rgb
                    = cell_colour( { qw| count | => $record->{'count'} } );
                my $mark = _mark($record);
                $line .= _fg($rgb) . $mark . "\e[0m" if $colour;
                $line .= $mark                       if !$colour;
            }
            push @lines, $line;
        }
    } else {
        for ( my $row = 0; $row < $height; $row += 2 ) {
            my $line = '';
            foreach my $column ( 0 .. $width - 1 ) {
                my $upper = $cells[ $row * $width + $column ];
                my $lower = $cells[ ( $row + 1 ) * $width + $column ];
                my $up_rgb
                    = defined $upper
                    ? cell_colour( { qw| count | => $upper->{'count'} } )
                    : cell_colour( { qw| empty | => TRUE } );
                my $low_rgb
                    = defined $lower
                    ? cell_colour( { qw| count | => $lower->{'count'} } )
                    : cell_colour( { qw| empty | => TRUE } );
                $line .= _fg($up_rgb) . _bg($low_rgb) . "\x{2580}\e[0m";
            }
            push @lines, $line;
        }
    }
    push @lines, GROUP_LEGEND if $opt{'legend'} // TRUE;
    return \@lines;
}

sub format_group_table {
    my $records = shift;
    _die('group records must be an array') if ref $records ne qw| ARRAY |;
    my $width = length qw| path |;
    foreach my $record ( @{$records} ) {
        _die('group record must be a hash') if ref $record ne qw| HASH |;
        my $length = length( $record->{'path'} // '' );
        $width = $length if $length > $width;
    }
    my @lines = (
        sprintf(
            '%-*s  %s  %s  %s  %s  %s  %s  %s',
            $width,
            qw| path name |,
            'present bytes',
            'copies wanted',
            'copies present',
            'surplus bytes',
            'missing bytes',
            qw| state |
        )
    );
    foreach my $record ( @{$records} ) {
        push @lines, sprintf(
            '%-*s  %s  %d  %d  %d  %d  %d  %s',
            $width,
            @{$record}{
                qw| path name bytes copies_wanted copies_present surplus_bytes
                    missing_bytes state |
            }
        );
    }
    push @lines, 'no groups' if !@{$records};
    return \@lines;
}

1;

#,,,,,..,,,..,,.,,,,,,,,.,,..,...,.,,,...,,..,..,,...,...,,,,,,,,,,.,,,,.,...,
#C3XG2OPKOOLOLR7KL3LFK3KWQ3IHR4G2IMNXAIBEL5YLDJYYNSUXNVOEN3HHIIVFGQTX2NWCCH3DC
#\\\|B2AB2AHONKYHPJOYDYZMEMIADLKOIBOARRAOIC2M6MTVCJYLIAO \ / AMOS7 \ YOURUM ::
#\[7]32GTCPUBXRWSAU3TMBWMUSR534CZ2ZKEU5SILL6EOUQU2GQYEKCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
