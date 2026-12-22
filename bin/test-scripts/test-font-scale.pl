#!/usr/bin/env perl
use v5.32;
use strict;
use warnings;
use English;

use Test::More;
use FindBin qw| $RealBin |;

use lib "$RealBin/../../data/lib-path/pm";
use AMOS7::Desktop::FontScale qw|
    scale_value scaled_size tint2rc jgmenurc openbox_rc openbox_theme
    |;
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

cmp_ok abs( scale_value( undef, 768 ) - 768 / 900 ), '<', 0.000001,
    'laptop height gives compact scale';
is scale_value( undef, 900 ),   1,   'reference height gives unit scale';
is scale_value( undef, 1080 ),  1.2, 'large screen gives larger scale';
is scale_value( 1.5, 1080 ),    1.5, 'configured scale overrides height';
is scale_value( 'bad', undef ), 1, 'invalid scale and unknown height use one';
is scaled_size( 13, 1.25, 9 ),  16, 'font sizes round to integers';
is scaled_size( 8, 0.5, 8 ),    8,  'font sizes retain readable minimum';

my $tint = <<'TINT2';
task_font = White Rabbit 13
time2_font = White Rabbit 12
bat2_font = White Rabbit 9
custom_font = sans 30
TINT2
my $tint_scaled = <<'TINT2_SCALED';
task_font = White Rabbit 16
time2_font = White Rabbit 14
bat2_font = White Rabbit 11
custom_font = sans 30
TINT2_SCALED
is tint2rc( $tint, 1.2 ), $tint_scaled, 'tint2 fonts scale together';

my $jgmenu = "#font = sans 30\nfont = White Rabbit 13\n";
is jgmenurc( $jgmenu, 1.2 ),
    "#font = sans 30\nfont = White Rabbit 16\n",
    'jgmenu changes its active font only';

my $openbox = <<'OPENBOX';
<font place="ActiveWindow"><size>8</size></font>
<font place="MenuItem"><size>11</size></font>
OPENBOX
my $openbox_scaled = <<'OPENBOX_SCALED';
<font place="ActiveWindow"><size>10</size></font>
<font place="MenuItem"><size>13</size></font>
OPENBOX_SCALED
is openbox_rc( $openbox, 1.2 ), $openbox_scaled,
    'openbox fonts scale together';

my $theme = "window.active.label.text.font:sans:pixels"
    . "ize=7\nmenu.items.font:sans:pixelsize=11\n";
is openbox_theme( $theme, 1.2 ),
    "window.active.label.text.font:sans:pixels"
    . "ize=8\nmenu.items.font:sans:pixelsize=13\n",
    'openbox theme pixel sizes scale together';

our %data;
our %code;
my $path = "$RealBin/../../src/desktop.font.scale";
open my $fh, '<:raw', $path or die "cannot read $path : $OS_ERROR";
my $source = join '', <$fh>;
close $fh;
my $adapter = eval 'sub { ' . p7_syntax__translate($source) . ' }';
die "desktop.font.scale compile : $EVAL_ERROR" if not $adapter;
$data{'desktop'}{'font'}{'scale'} = 1.4;
is $adapter->(768), 1.4, 'zenka adapter gives configured value precedence';
delete $data{'desktop'}{'font'}{'scale'};
is $adapter->(1080), 1.2, 'zenka adapter derives automatic value';

done_testing;

#,,,,,,,.,.,,,,,.,.,.,.,,,.,,,..,,,..,.,,,,.,,..,,...,...,..,,.,,,,.,,,,.,,..,
#P6POU2KAKVZOQD3L7LPHQKUYVGU3LZS5VFVFGCSL5AGIB653YTSCPJRUROBXNJ3CTF653VKUOQULK
#\\\|M67EU3INTSBRGWQDWMFXPYGKYYIXROL52NOUOY6OE4DHAYBNV3X \ / AMOS7 \ YOURUM ::
#\[7]5RT5N5IJ2ZGOVJEA4R7PQPBOOBVA4AXEN4OTRBWMBPACK2IGGUDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
