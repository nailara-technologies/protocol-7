## [:< ##

package AMOS7::RedundancyMap::Picture;    ##############################

## fixed terminal pictures for signed redundancy balances.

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

our $VERSION = qw| AMOS7::RedundancyMap::Picture-VERSION.HUTSRXQ |;

@EXPORT_OK = qw| render_picture colour_table cell_colour grid_size LEGEND |;

use AMOS7::TERM::Frame qw| frame_color_enabled |;

use constant LEGEND => '- too few  + too many  . balanced  space empty';

my @COLOUR_TABLE = (
    { 'value' => -4, 'rgb' => [ 255, 32,  48 ] },
    { 'value' => -3, 'rgb' => [ 238, 32,  128 ] },
    { 'value' => -2, 'rgb' => [ 210, 48,  220 ] },
    { 'value' => -1, 'rgb' => [ 145, 64,  235 ] },
    { 'value' =>  0, 'rgb' => [ 24,  40,  112 ] },
    { 'value' =>  1, 'rgb' => [ 32,  180, 220 ] },
    { 'value' =>  2, 'rgb' => [ 32,  210, 120 ] },
    { 'value' =>  3, 'rgb' => [ 96,  220, 48 ] },
    { 'value' =>  4, 'rgb' => [ 240, 220, 32 ] },
);
my @EMPTY_COLOUR = ( 4, 8, 32 );
## copies seen by an over-age check : neither the alarm nor the ok colour ##
my @UNCHECKED_COLOUR = ( 226, 122, 18 );

sub colour_table {
    return [
        map { { 'value' => $ARG->{'value'}, 'rgb' => [ $ARG->{'rgb'}->@* ] } }
            @COLOUR_TABLE
    ];
}

sub _empty {
    my $cell = shift;
    return FALSE if ref $cell ne qw| HASH |;
    return TRUE  if $cell->{'empty'};
    return TRUE  if ( $cell->{'state'} // '' ) eq qw| empty |;
    return FALSE;
}

sub cell_colour {
    my ( $cell, $age ) = @ARG;
    return [@EMPTY_COLOUR] if _empty($cell);
    return [@UNCHECKED_COLOUR]
        if ref $cell eq qw| HASH |
        and ( $cell->{'state'} // '' ) eq qw| unchecked |;
    my $value = ref $cell eq qw| HASH | ? $cell->{'count'} // 0 : $cell // 0;
    $value = -4 if $value < -4;
    $value =  4 if $value > 4;
    my ($rgb) = map { $ARG->{'rgb'} }
        grep { $ARG->{'value'} == $value } @COLOUR_TABLE;
    return [ @{$rgb} ] if $value != 0;
    $age //= 0;
    $age = 0 if $age < 0;
    $age = 1 if $age > 1;
    my $brightness = 1 - 0.7 * $age;
    return [ map { int( $ARG * $brightness ) } @{$rgb} ];
}

sub grid_size {
    my $count = shift // 0;
    return ( 0, 0 ) if $count < 1;
    my $columns = int sqrt $count;
    $columns++ if $columns * $columns < $count;
    my $rows = int( ( $count + $columns - 1 ) / $columns );
    return ( $columns, $rows );
}

sub _age {
    my ( $ages, $index, $cell ) = @ARG;
    return $cell->{'age'} // 0
        if ref $cell eq qw| HASH | and exists $cell->{'age'};
    return 0 if not defined $ages;
    return $ages->[$index] // 0 if ref $ages eq qw| ARRAY |;
    return $ages->{ $cell->{'address'} } // 0
        if ref $ages eq qw| HASH |
        and ref $cell eq qw| HASH |
        and defined $cell->{'address'};
    return 0;
}

sub _fg {
    my $rgb = shift;
    return sprintf "\e[38;2;%d;%d;%dm", @{$rgb};
}

sub _bg {
    my $rgb = shift;
    return sprintf "\e[48;2;%d;%d;%dm", @{$rgb};
}

sub _mark {
    my $cell = shift;
    return ' ' if _empty($cell);
    my $value = ref $cell eq qw| HASH | ? $cell->{'count'} // 0 : $cell // 0;
    return '-' if $value < 0;
    return '+' if $value > 0;
    return '.';
}

sub render_picture {
    my ( $balance, %opt ) = @ARG;
    die "redundancy picture : balance must be an array\n"
        if ref $balance ne qw| ARRAY |;
    my $colour = frame_color_enabled( $opt{'handle'} // \*STDOUT );
    my $marks  = $opt{'marks'} || !$colour;
    my $ages   = $opt{'age'};
    my ( $columns, $rows ) = grid_size( scalar @{$balance} );
    my @lines;

    if ($marks) {
        foreach my $row ( 0 .. $rows - 1 ) {
            my $line = '';
            foreach my $column ( 0 .. $columns - 1 ) {
                my $index = $row * $columns + $column;
                my $cell  = $balance->[$index] // { 'empty' => TRUE };
                my $rgb  = cell_colour( $cell, _age( $ages, $index, $cell ) );
                my $mark = _mark($cell);
                $line .= _bg($rgb) if $colour and $mark eq ' ';
                $line .= _fg($rgb) . $mark . "\e[0m" if $colour;
                $line .= $mark                       if not $colour;
            }
            push @lines, $line;
        }
    } else {
        for ( my $row = 0; $row < $rows; $row += 2 ) {
            my $line = '';
            foreach my $column ( 0 .. $columns - 1 ) {
                my $upper_index = $row * $columns + $column;
                my $lower_index = ( $row + 1 ) * $columns + $column;
                my $upper = $balance->[$upper_index] // { 'empty' => TRUE };
                my $lower = $balance->[$lower_index] // { 'empty' => TRUE };
                $line .= _fg(
                    cell_colour(
                        $upper, _age( $ages, $upper_index, $upper )
                    )
                );
                $line .= _bg(
                    cell_colour(
                        $lower, _age( $ages, $lower_index, $lower )
                    )
                );
                $line .= "\x{2580}\e[0m";
            }
            push @lines, $line;
        }
    }
    push @lines, LEGEND if $opt{'legend'} // TRUE;
    return \@lines;
}

1;

#,,,,,,,,,.,,,,,.,,..,.,,,.,,,,.,,.,.,.,,,.,,,..,,...,...,,..,,.,,..,,...,.,,,
#6TFSQVXKOU3I7BX7OG4LYCGQWEXEA2QPC2DAWMBDNOVWITRDCWS4RGXH2PMOSGAJP6OXR53GBTHKI
#\\\|W5BC4PDEPPNOEJ3QD3C376AXAJCYLUACCZAEE4HL5GD7QGN6UDO \ / AMOS7 \ YOURUM ::
#\[7]U226EXM73RUTO5DHLFJLQCN4AEPIXO5QT3S75THTNJTCZVHXZCCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
