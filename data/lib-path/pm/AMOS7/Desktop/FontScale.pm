package AMOS7::Desktop::FontScale;
our $VERSION = qw| AMOS7::Desktop::FontScale-VERSION.YRMXQDQ |;

use v5.32;
use strict;
use warnings;
use English;

use Exporter;
use base qw| Exporter |;

our @EXPORT_OK = qw|
    scale_value scaled_size tint2rc jgmenurc openbox_rc openbox_theme
    |;

sub scale_value {
    my ( $configured, $screen_height ) = @ARG;
    if (    defined $configured
        and $configured =~ m|^\d+(?:\.\d+)?$|
        and $configured >= 0.5
        and $configured <= 3 ) {
        return 0 + $configured;
    }
    return 1.0
        if not defined $screen_height
        or $screen_height !~ m|^\d+$|
        or $screen_height <= 0;
    my $scale = $screen_height / 900;
    $scale = 0.85 if $scale < 0.85;
    $scale = 2    if $scale > 2;
    return $scale;
}

sub scaled_size {
    my ( $base, $scale, $minimum ) = @ARG;
    my $size = int( $base * $scale + 0.5 );
    $size = $minimum if $size < $minimum;
    return $size;
}

my %TINT2_FONT = map { $ARG => 1 } qw|
    taskbar_name_font task_font time1_font time2_font
    bat1_font bat2_font tooltip_font
    |;

sub tint2rc {
    my ( $text, $scale ) = @ARG;
    foreach my $key ( keys %TINT2_FONT ) {
        $text =~ s{^(\Q$key\E[ \t]*=[ \t]*.*?\D)(\d+(?:\.\d+)?)[ \t]*$}{
            $1 . scaled_size( $2, $scale, 9 );
        }gme;
    }
    return $text;
}

sub jgmenurc {
    my ( $text, $scale ) = @ARG;
    $text =~ s{^(font[ \t]*=[ \t]*.*?\D)(\d+(?:\.\d+)?)[ \t]*$}{
        $1 . scaled_size( $2, $scale, 10 );
    }gme;
    return $text;
}

sub openbox_rc {
    my ( $text, $scale ) = @ARG;
    $text
        =~ s{(<font\s+place="[^"]+"[^>]*>.*?<size>)(\d+(?:\.\d+)?)(</size>)}{
        $1 . scaled_size( $2, $scale, 8 ) . $3;
    }gse;
    return $text;
}

sub openbox_theme {
    my ( $text, $scale ) = @ARG;
    $text =~ s{(pixelsize=)(\d+(?:\.\d+)?)}{
        $1 . scaled_size( $2, $scale, 7 );
    }ge;
    return $text;
}

1;

#,,.,,...,.,.,.,,,,,,,...,..,,.,,,,,.,.,.,,,.,..,,...,...,..,,,..,..,,.,,,,,,,
#2AFRWHEJGWAUMZGXOFCM6MWRI2FAXTKCUJWMBGTTH72X73PFKFWTTGB3Z5DTAXMFT3FK5QS3PJBMS
#\\\|BYQOB4JOGPNOSCB2XNI3DZIBGYSIDXG75OSGZBMIL7LEEO3EO4S \ / AMOS7 \ YOURUM ::
#\[7]SSBNS6UHVD5EA24JN2IESTIUQN6DASVQ6BHIFKXSEQJRDZRSDWDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
