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

our $VERSION = qw| AMOS7::RedundancyMap::Groups-VERSION.YCZPWVY |;

@EXPORT_OK = qw|
    build_group_view
    group_rectangles
    render_treemap
    format_group_table
    format_group_overview
    overview_records
    GROUP_WIDTH
    GROUP_HEIGHT
    GROUP_LEGEND
    |;

use AMOS7::RedundancyMap::Picture qw| cell_colour |;
use AMOS7::TERM::Frame            qw| frame_color_enabled |;

use constant GROUP_WIDTH  => 60;
use constant GROUP_HEIGHT => 20;
use constant GROUP_LEGEND =>
    '- missing  ? unchecked  + surplus  . ok  * mixed  space empty';
use constant OVERVIEW_ROWS => 24;

## folders open level by level : the largest split until enough areas show ##
use constant FOLDER_AREAS     => 13;
use constant FOLDER_AREAS_MAX => 24;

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
    _die('unchecked copies must be an unsigned integer')
        if !_uint( $piece->{'unchecked'} // 0 );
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
    $copy{'size'}            = 0 + ( $piece->{'size'}      // 0 );
    $copy{'wanted'}          = 0 + ( $piece->{'wanted'}    // 0 );
    $copy{'present'}         = 0 + ( $piece->{'present'}   // 0 );
    $copy{'unchecked'}       = 0 + ( $piece->{'unchecked'} // 0 );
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
        = $missing && $surplus          ? qw| mixed |
        : $missing                      ? qw| missing |
        : $record->{'unchecked_copies'} ? qw| unchecked |
        : $surplus                      ? qw| surplus |
        :                                 qw| ok |;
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
        qw| name |             => $name,
        qw| path |             => $path,
        qw| bytes |            => 0,
        qw| copies_wanted |    => 0,
        qw| copies_present |   => 0,
        qw| surplus_bytes |    => 0,
        qw| missing_bytes |    => 0,
        qw| surplus_copies |   => 0,
        qw| missing_copies |   => 0,
        qw| unchecked_bytes |  => 0,
        qw| unchecked_copies | => 0,
        qw| extent |           => 0,
        qw| pieces |           => scalar @{$parts},
    };
    foreach my $part ( @{$parts} ) {
        my $missing   = $part->{'wanted'} - $part->{'present'};
        my $surplus   = -$missing;
        my $unchecked = $part->{'unchecked'} // 0;
        $unchecked = $missing > 0 ? $missing : 0 if $unchecked > $missing;
        $missing -= $unchecked;
        my $copies = $part->{'present'};
        $copies = $part->{'wanted'} if $part->{'wanted'} > $copies;
        $record->{'extent'}           += $part->{'size'} * $copies;
        $record->{'unchecked_copies'} += $unchecked;
        $record->{'unchecked_bytes'}  += $part->{'size'} * $unchecked;
        $record->{'bytes'}            += $part->{'size'} * $part->{'present'};
        $record->{'copies_wanted'}    += $part->{'wanted'};
        $record->{'copies_present'}   += $part->{'present'};
        $record->{'missing_copies'}   += $missing if $missing > 0;
        $record->{'surplus_copies'}   += $surplus if $surplus > 0;
        $record->{'missing_bytes'}    += $part->{'size'} * $missing
            if $missing > 0;
        $record->{'surplus_bytes'} += $part->{'size'} * $surplus
            if $surplus > 0;
    }
    return _coverage($record);
}

sub _part {
    my ( $piece, $path, $wanted, $present, $unchecked ) = @ARG;
    my $part = { %{$piece} };
    $part->{'unchecked'} = $unchecked if defined $unchecked;
    $part->{'wanted'}    = $wanted;
    $part->{'present'}   = $present;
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
            my $name = $piece->{$by} // '';
            $name = qw| <none> | if $name eq '';
            my $path = "$by/$name";
            push @{ $groups{$path}{'parts'} },
                _part( $piece, "$path/piece/$piece->{'id'}",
                $piece->{'wanted'}, $piece->{'present'} );
            $groups{$path}{'name'} = $name;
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
                    $present ? 1 : 0,
                    scalar(
                        grep { $ARG eq $place }
                            @{ $original->{'places_unchecked'} // [] }
                        )
                    ? 1
                    : 0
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

## [ piece, folder ] pairs below a folder, by the next path element ; the ##
## pieces of the folder itself are the group '<folder>/.'                 ##
sub _folder_split {
    my ( $folder, $pairs ) = @ARG;
    my %groups;
    foreach my $pair ( @{$pairs} ) {
        my $rest = substr $pair->[1], length $folder;
        my $name
            = $rest =~ m|\A(/[^/]+)| ? $folder . $1
            : $rest eq ''            ? "$folder/."
            :                          $pair->[1];
        push @{ $groups{$name} }, $pair;
    }
    return \%groups;
}

## a folder with nothing but one subfolder shows as that subfolder ##
sub _folder_descend {
    my ( $folder, $pairs ) = @ARG;
    while (TRUE) {
        my $groups = _folder_split( $folder, $pairs );
        my ( $only, @more ) = keys %{$groups};
        return ( $folder, $groups )
            if @more
            or $only eq "$folder/."
            or $only eq $folder;
        $folder = $only;
    }
}

sub _folder_extent {
    my $pairs = shift;
    my ( %seen, $bytes );
    foreach my $piece ( map { $ARG->[0] } @{$pairs} ) {
        next if $seen{ $piece->{'id'} }++;
        $bytes += $piece->{'size'};
    }
    return $bytes // 0;
}

sub _folder_areas {
    my ( $folder, $pairs ) = @ARG;
    my %areas;
    my $add = sub {
        my ( $name, $list ) = @ARG;
        my $area = {
            qw| pairs |  => $list,
            qw| extent | => _folder_extent($list)
        };
        if ( $name !~ m|/\.\z| and $name =~ m|\A/| ) {
            ( $name, my $split ) = _folder_descend( $name, $list );
            $area->{'split'} = $split if keys %{$split} > 1;
        }
        $areas{$name} = $area;
    };
    my $first = _folder_split( $folder, $pairs );
    $add->( $ARG, $first->{$ARG} ) foreach sort keys %{$first};

    while ( keys %areas < FOLDER_AREAS ) {
        my ($largest) = sort {
            $areas{$b}{'extent'} <=> $areas{$a}{'extent'} || $a cmp $b
            }
            grep {
            $areas{$ARG}{'split'}
                and keys(%areas) - 1 +
                keys %{ $areas{$ARG}{'split'} } <= FOLDER_AREAS_MAX
            } keys %areas;
        last if not defined $largest;
        my $split = delete( $areas{$largest} )->{'split'};
        $add->( $ARG, $split->{$ARG} ) foreach sort keys %{$split};
    }
    return \%areas;
}

sub _folder_group {
    my ( $name, $pairs ) = @ARG;
    my $path = "folder/$name";
    my %seen;
    my @parts = map {
        _part( $ARG, "$path/piece/$ARG->{'id'}", $ARG->{'wanted'},
            $ARG->{'present'} )
    } sort {
        $b->{'size'} <=> $a->{'size'} || $a->{'name'} cmp $b->{'name'}
        }
        grep { !$seen{ $ARG->{'id'} }++ } map { $ARG->[0] } @{$pairs};
    my $group = _totals( $name, $path, \@parts );
    $group->{'parts'} = \@parts;
    return $group;
}

sub _folder_view {
    my ( $pieces, $open ) = @ARG;
    my @pairs;
    foreach my $original ( @{$pieces} ) {
        my $piece = _piece($original);
        ## a node referenced from several folders lists under each one, its ##
        ## copies counted once per area                                     ##
        my @names = grep {length} @{ $piece->{'folders'} };
        @names = ( $piece->{'folder'} ) if !@names;
        foreach my $name (@names) {
            $name = qw| <none> | if $name eq '';
            $name =~ s|/+\z||;
            push @pairs, [ $piece, $name ];
        }
    }
    my $view = sub {
        my ( $kind, $records ) = @ARG;
        return {
            qw| by |      => qw| folder |,
            qw| kind |    => $kind,
            qw| path |    => $open,
            qw| records | => $records,
        };
    };
    my $groups = sub {
        my $areas   = shift;
        my @records = map { _folder_group( $ARG, $areas->{$ARG}{'pairs'} ) }
            keys %{$areas};
        return [
            sort {
                       $b->{'extent'} <=> $a->{'extent'}
                    || $a->{'path'} cmp $b->{'path'}
            } @records
        ];
    };
    return $view->( qw| groups |, $groups->( _folder_areas( '', \@pairs ) ) )
        if $open eq '';

    my ($folder) = $open =~ m|\Afolder/(.*)\z|s;
    _die("unknown group path [ $open ]") if not defined $folder;
    my $id
        = $folder =~ s|/piece/([A-Z2-7]{77})(?:/cell/[-A-Z2-7]+)?\z||
        ? $1
        : undef;
    ( my $base = $folder ) =~ s{/\.?\z}{};
    my $direct = $folder =~ m|/\.\z|;
    my @below  = grep {
        $ARG->[1] eq $base
            or not $direct
            and index( $ARG->[1], "$base/" ) == 0
    } @pairs;
    @below = grep { $ARG->[0]{'id'} eq $id } @below if defined $id;
    _die("unknown group path [ $open ]")            if !@below;
    if ( defined $id or not grep { $ARG->[1] ne $base } @below ) {
        my $group = _folder_group( $folder, \@below );
        return _open_groups( [$group], qw| folder |, $open ) if defined $id;
        return $view->(
            qw| pieces |, [ map { $ARG->{'totals'} } $group->{'parts'}->@* ]
        );
    }
    return $view->( qw| groups |,
        $groups->( _folder_areas( $base, \@below ) ) );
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
    my $open = $opt{'open'};
    return _folder_view( $pieces, $open // '' ) if $by eq qw| folder |;
    my $groups = _root_groups( $pieces, $by, $opt{'places'} // [] );
    return {
        qw| by |      => $by,
        qw| kind |    => qw| groups |,
        qw| path |    => '',
        qw| records | => $groups,
        }
        if !defined $open || $open eq '';

    return _open_groups( $groups, $by, $open );
}

sub _open_groups {
    my ( $groups, $by, $open ) = @ARG;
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
        ## the area is the space the wanted copies take, so what is missing ##
        ## or unchecked stays visible                                       ##
        my $bytes = $record->{'extent'} // $record->{'bytes'};
        next if !$bytes;
        push @items,
            {
            qw| record | => $record,
            qw| bytes |  => 0 + $bytes,
            };
        $total += $bytes;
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
    return qw| ? | if ( $record->{'state'} // '' ) eq qw| unchecked |;
    return qw| . |;
}

sub _record_colour {
    my $record = shift;
    return cell_colour( { qw| empty | => TRUE } ) if !defined $record;
    my $rgb
        = ( $record->{'state'} // '' ) eq qw| unchecked |
        ? cell_colour( { qw| state | => qw| unchecked | } )
        : cell_colour( { qw| count | => $record->{'count'} } );
    ## three shades of one colour keep areas of the same state apart ##
    return $rgb if !defined $record->{'key'};
    my $shade = ( 1, 0.77, 0.57 )[ ord( $record->{'key'} ) % 3 ];
    return [ map { int( $ARG * $shade ) } @{$rgb} ];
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
    ## the key letter of an area at its middle, where the area has a cell ##
    my %keys;
    foreach my $rectangle ( @{$rectangles} ) {
        my $key = $rectangle->{'record'}{'key'} // next;
        my $column
            = int( $rectangle->{'x'} + $rectangle->{'width'} / 2 );
        my $row = int( $rectangle->{'y'} + $rectangle->{'height'} / 2 );
        $row -= $row % 2 if !$marks;
        my $cell = $cells[ $row * $width + $column ] // next;
        $keys{ $row * $width + $column } = $key
            if $cell == $rectangle->{'record'};
    }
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
                my $rgb  = _record_colour($record);
                my $mark = $keys{ $row * $width + $column } // _mark($record);
                $line .= _fg($rgb) . $mark . "\e[0m" if $colour;
                $line .= $mark                       if !$colour;
            }
            push @lines, $line;
        }
    } else {
        for ( my $row = 0; $row < $height; $row += 2 ) {
            my $line = '';
            foreach my $column ( 0 .. $width - 1 ) {
                my $upper   = $cells[ $row * $width + $column ];
                my $lower   = $cells[ ( $row + 1 ) * $width + $column ];
                my $up_rgb  = _record_colour($upper);
                my $low_rgb = _record_colour($lower);
                my $key     = $keys{ $row * $width + $column };
                if ( defined $key ) {
                    $line
                        .= _fg( [ 4, 8, 32 ] ) . _bg($up_rgb) . "$key\e[0m";
                    next;
                }
                $line .= _fg($up_rgb) . _bg($low_rgb) . "\x{2580}\e[0m";
            }
            push @lines, $line;
        }
    }
    push @lines, GROUP_LEGEND if $opt{'legend'} // TRUE;
    return \@lines;
}

sub _size_label {
    my $bytes = shift // 0;
    return qw| - | if !$bytes;
    my @units = qw| B KB MB GB TB |;
    while ( $bytes >= 1000 and @units > 1 ) {
        $bytes /= 1000;
        shift @units;
    }
    return sprintf $units[0] eq qw| B | ? '%d %s' : '%.1f %s', $bytes,
        $units[0];
}

## the largest records with a key letter each, the others as one ##
sub overview_records {
    my $records = shift;
    _die('group records must be an array') if ref $records ne qw| ARRAY |;
    my @sorted = sort {
        ( $b->{'extent'} // 0 ) <=> ( $a->{'extent'} // 0 )
            || $a->{'path'} cmp $b->{'path'}
    } @{$records};
    my @rest
        = @sorted > OVERVIEW_ROWS ? splice( @sorted, OVERVIEW_ROWS ) : ();
    my $key   = qw| a |;
    my @shown = map {
        { %{$ARG}, qw| key | => $key++ }
    } @sorted;
    return \@shown if !@rest;
    my $other = _totals( scalar(@rest) . ' more', '', [] );
    foreach my $record (@rest) {
        $other->{$ARG} += $record->{$ARG} // 0
            foreach qw| bytes copies_wanted copies_present surplus_bytes
            missing_bytes unchecked_bytes surplus_copies missing_copies
            unchecked_copies extent pieces |;
    }
    return [ @shown, _coverage($other) ];
}

sub format_group_overview {
    my $records = shift;
    _die('group records must be an array') if ref $records ne qw| ARRAY |;
    return ['no groups']                   if !@{$records};
    my @lines = sprintf '%1s  %10s  %7s  %10s  %10s  %10s  %s', ' ',
        qw| space files missing unchecked surplus name |;
    foreach my $record ( @{$records} ) {
        push @lines, sprintf '%1s  %10s  %7d  %10s  %10s  %10s  %s',
            $record->{'key'} // ' ',
            _size_label( $record->{'extent'} ),
            $record->{'pieces'},
            map( { _size_label( $record->{"${ARG}_bytes"} ) }
            qw| missing unchecked surplus | ),
            $record->{'name'};
    }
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

#,,..,,,,,,.,,,.,,,,,,,.,,,,.,,..,,.,,.,.,.,.,..,,...,...,,,,,..,,,..,,,,,...,
#2ZD5X3D324SDL3SBKUMRPLG6VRK4DTQTGDH3ZSAMPHO6KON263UKP7FAZGZNJPKNJAZNGJTXZCRHS
#\\\|YTE2T2AQFVM63HCWF4FLHQIDHURGEQL3LV4UMHQ23BZQHREPLJO \ / AMOS7 \ YOURUM ::
#\[7]IB355NS2HMQHC44YC3KJWLGY7KRKMHMRUUCZC5BLGEN77VKXPICA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
