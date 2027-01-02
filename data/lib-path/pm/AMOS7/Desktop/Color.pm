package AMOS7::Desktop::Color;
our $VERSION = qw| AMOS7::Desktop::Color-VERSION.XY2T2AY |;

use v5.32;
use strict;
use warnings;
use English;

use Exporter;
use base qw| Exporter |;

our @EXPORT_OK = qw| oklab oklch chroma blend_oklch |;

## perceptual color math shared by zenki and standalone scripts : pure ##
## functions, no config, no io [ menu hue slider, ticker font tint ]   ##

my $PI = 4 * atan2( 1, 1 );

sub _linear {
    my ($channel) = @ARG;
    return $channel / 12.92 if $channel <= 0.04045;
    return ( ( $channel + 0.055 ) / 1.055 )**2.4;
}

sub _display {
    my ($channel) = @ARG;
    $channel = 0 if $channel < 0;
    $channel = 1 if $channel > 1;
    return 12.92 * $channel if $channel <= 0.0031308;
    return 1.055 * $channel**( 1 / 2.4 ) - 0.055;
}

sub _cbrt {
    my ($value) = @ARG;
    return $value < 0 ? -( ( -$value )**( 1 / 3 ) ) : $value**( 1 / 3 );
}

## RRGGBB or #RRGGBB -> [ L a b ] | undef ##
sub oklab {
    my ($hex) = @ARG;
    return undef if not defined $hex;
    return undef
        if $hex !~ m|^#?([0-9a-fA-F]{2})([0-9a-fA-F]{2})([0-9a-fA-F]{2})$|;
    my ( $r, $g, $b ) = map { _linear( hex($ARG) / 255 ) } ( $1, $2, $3 );
    my $l
        = _cbrt( 0.4122214708 * $r + 0.5363325363 * $g + 0.0514459929 * $b );
    my $m
        = _cbrt( 0.2119034982 * $r + 0.6806995451 * $g + 0.1073969566 * $b );
    my $s
        = _cbrt( 0.0883024619 * $r + 0.2817188376 * $g + 0.6299787005 * $b );
    return [
        0.2104542553 * $l + 0.7936177850 * $m - 0.0040720468 * $s,
        1.9779984951 * $l - 2.4285922050 * $m + 0.4505937099 * $s,
        0.0259040371 * $l + 0.7827717662 * $m - 0.8086757660 * $s,
    ];
}

## RRGGBB -> [ L C h-radians ] | undef ##
sub oklch {
    my $lab = oklab( $ARG[0] ) // return undef;
    return [
        $lab->[0],
        sqrt( $lab->[1]**2 + $lab->[2]**2 ),
        atan2( $lab->[2], $lab->[1] )
    ];
}

sub chroma {
    my $lch = oklch( $ARG[0] ) // return undef;
    return $lch->[1];
}

## [ L a b ] -> RRGGBB [ no '#', clamped to the srgb gamut ] ##
sub _lab_hex {
    my ( $lab_l, $lab_a, $lab_b ) = @ARG;
    my $l = ( $lab_l + 0.3963377774 * $lab_a + 0.2158037573 * $lab_b )**3;
    my $m = ( $lab_l - 0.1055613458 * $lab_a - 0.0638541728 * $lab_b )**3;
    my $s = ( $lab_l - 0.0894841775 * $lab_a - 1.2914855480 * $lab_b )**3;
    return sprintf '%02X%02X%02X',
        map { int( _display($ARG) * 255 + 0.5 ) } (
        4.0767416621 * $l - 3.3077115913 * $m + 0.2309699292 * $s,
        -1.2684380046 * $l + 2.6097574011 * $m - 0.3413193965 * $s,
        -0.0041960863 * $l - 0.7034186147 * $m + 1.7076147010 * $s
        );
}

## blend in OKLCH : L and C linear, hue along the shorter arc, so the mix  ##
## never crosses the grey axis. an achromatic end takes the hue of the     ##
## other end [ its own angle carries no meaning ]  <base> <target> <amount ##
## 0..1> -> RRGGBB | undef                                                 ##
sub blend_oklch {
    my ( $base_hex, $target_hex, $amount ) = @ARG;
    return undef
        if not defined $amount
        or $amount !~ m{^(?:0(?:\.\d+)?|1(?:\.0+)?|\.\d+)$};
    my $base   = oklch($base_hex)   // return undef;
    my $target = oklch($target_hex) // return undef;

    my $grey = 1e-4;
    $base->[2]   = $target->[2] if $base->[1] < $grey;
    $target->[2] = $base->[2]   if $target->[1] < $grey;

    my $hue_step = $target->[2] - $base->[2];
    $hue_step -= 2 * $PI while $hue_step > $PI;
    $hue_step += 2 * $PI while $hue_step < -$PI;

    my $lab_l  = $base->[0] + ( $target->[0] - $base->[0] ) * $amount;
    my $chroma = $base->[1] + ( $target->[1] - $base->[1] ) * $amount;
    my $angle  = $base->[2] + $hue_step * $amount;
    return _lab_hex( $lab_l, $chroma * cos($angle), $chroma * sin($angle) );
}

## move a colour by offsets in OKLCH. a grey one has no hue of its own, it ##
## starts from the given one  <RRGGBB> <hue degrees> <chroma> <lightness>  ##
## [hue of grey in degrees] -> RRGGBB | undef                              ##
sub shift_oklch {
    my ( $hex, $hue, $chroma, $light, $of_grey ) = @ARG;
    my $color = oklch($hex) // return undef;
    $color->[2] = ( $of_grey // 0 ) * $PI / 180 if $color->[1] < 0.02;

    my $lab_l = $color->[0] + $light;
    my $c     = $color->[1] + $chroma;
    my $angle = $color->[2] + $hue * $PI / 180;
    $lab_l = 0 if $lab_l < 0;
    $lab_l = 1 if $lab_l > 1;
    $c     = 0 if $c < 0;
    return _lab_hex( $lab_l, $c * cos($angle), $c * sin($angle) );
}

1;

#,,..,,.,,.,.,,,,,.,.,,,,,,,,,.,.,...,.,,,,.,,..,,...,...,.,,,,,.,,.,,,,.,,..,
#AJYDW5B6H636POJ2CUBYZQ3EITKS27LBZPCIMUHBX42W7REVRBBNHUG4EZ6NFQVWSNH3SO7J4JZ5M
#\\\|WQCNB6LIRQQN2ESXWKUGYE2AV7BU2LGTG475JQVOXR5VXXRXBL5 \ / AMOS7 \ YOURUM ::
#\[7]QVMGSA7HTNLVYMKIYLE7OYT656YZ62KYU4NDSXR4P4HN5I7KRUCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
