## [:< ##

package AMOS7::Console::Palette;    #########################################

## console palette : the one table of console colours and of the log level
## styles. bin/Protocol-7 builds %colors from %RGB, base.log.format_entry
## styles each level from @LEVEL and AMOS7::Console::Search reads a line's
## level back by the same table. pure data, no state, standalone safe.

use v5.32.0;
use utf8;
use strict;
use warnings;
use English;

use Exporter;
use base qw| Exporter |;
use vars qw| @EXPORT_OK $VERSION |;

use constant TRUE  => 5;
use constant FALSE => 0;

our $VERSION = qw| AMOS7::Console::Palette-VERSION.U7I5P5I |;

@EXPORT_OK = qw| names rgb sgr level_style level_of level_max early_fg |;

## console colours as 24-bit 'r;g;b' [ B = background, p7_fg = foreground ] ##
our %RGB = (
    qw| B00 |        => '0;0;17',
    qw| B01 |        => '9;5;24',
    qw| B02 |        => '9;5;42',
    qw| p7_fg_0000 | => '68;39;172',
    qw| p7_fg_0001 | => '38;46;153',
    qw| p7_fg_0002 | => '170;94;2',
    qw| p7_fg_0003 | => '9;170;94',
    qw| p7_fg_0004 | => '6;71;195',
);

## log level styles [ 0 = error, 1 = default, 2 = info, 3 = debug and up ] ##
our @LEVEL = (
    { bold => TRUE,  bg => qw| B02 |, fg => qw| p7_fg_0003 | },
    { bold => FALSE, bg => qw| B01 |, fg => qw| p7_fg_0004 | },
    { bold => FALSE, bg => qw| B01 |, fg => qw| p7_fg_0001 | },
    { bold => FALSE, bg => qw| B01 |, fg => qw| p7_fg_0000 | },
);

## early log lines [ bin/Protocol-7 before base.log exists : log.noerr,     ##
## log.string, log.fmt ] : one fg for level 0, one for the rest, on the B00 ##
## name background, bold only on '.\7' lines -- level 1 and up look alike   ##
our @EARLY    = ( qw| p7_fg_0002 |, qw| p7_fg_0004 | );
our $EARLY_BG = qw| B00 |;

sub early_fg {
    my $level = shift // 1;
    return ( $level =~ m|^-?\d+$| and $level < 1 ) ? $EARLY[0] : $EARLY[1];
}

sub names { return sort keys %RGB }

sub rgb { return $RGB{ shift // '' } }

## the escape sequence of one colour name ##
sub sgr {
    my $name = shift       // return undef;
    my $rgb  = $RGB{$name} // return undef;
    return sprintf( "\e[%d;2;%sm", $name =~ m|^B| ? 48 : 38, $rgb );
}

sub level_max { return $#LEVEL }

## log level -> style [ undef and below 0 = 0, above the table = the last ] ##
sub level_style {
    my $level = shift // 0;
    $level = 0       if $level !~ m|^\d+$|;
    $level = $#LEVEL if $level > $#LEVEL;
    return $LEVEL[$level];
}

## colour state [ fg, bg as '2;r;g;b', bold ] -> level, undef when the ##
## state is no level style [ banners, names, devmod lines ]            ##
my %by_state;

sub level_of {
    my ( $fg, $bg, $bold ) = @ARG;
    return undef if not defined $fg or not defined $bg;
    if ( not %by_state ) {
        foreach my $level ( 0 .. $#LEVEL ) {
            my $style = $LEVEL[$level];
            my $key   = join( '|',
                '2;' . $RGB{ $style->{'fg'} },
                '2;' . $RGB{ $style->{'bg'} },
                $style->{'bold'} ? 1 : 0 );
            $by_state{$key} //= $level;
        }
        ## an early level 0 line                        ##
        ## [ the rest of the early lines stay unknown ] ##
        $by_state{
            join( '|', '2;' . $RGB{ $EARLY[0] }, '2;' . $RGB{$EARLY_BG}, 0 ) }
            //= 0;
    }
    return $by_state{ join( '|', $fg, $bg, $bold ? 1 : 0 ) };
}

1;

#,,..,,,,,.,,,,,.,.,,,..,,..,,.,,,,..,,.,,,,,,..,,...,...,..,,,,.,,,.,,..,..,,
#CZ5KYL3I3ZFCTTPYMEYTM5QFYPKZIT6U4KAJ27RS6YKJJGUYVAWZHHEIHN4XEKBHZN25OJLAPNKH2
#\\\|CIC7KHANX272M22CAZNNLKJSZBJON3VHMZ37PUGSMB2DF43E7VM \ / AMOS7 \ YOURUM ::
#\[7]ZUS6OONJETTPZMOYADGT7PQIQ6BGDKCWZ5RLAFWCAKFZXMQWQKBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
