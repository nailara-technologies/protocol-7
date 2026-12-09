#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## complain sound selection without playback [ warning-sound -print ] ##

use File::Spec;
use File::Temp qw| tempdir |;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;

BEGIN {
    my $root = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir(
                $RealBin, File::Spec->updir, File::Spec->updir
            )
        )
    );
    $main::root_path = $root;
}

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $cond, $name ) = @ARG;
    if   ($cond) { $pass++; say "ok   - $name" }
    else         { $fail++; say "FAIL - $name" }
    return $cond;
}

my $root_path = $main::root_path;
my $ws        = "$root_path/bin/warning-sound";
my $tmp       = tempdir(
    'notify-complain-XXXXXX',
    'DIR'     => ( $ENV{'HOME'} // $root_path ),
    'CLEANUP' => 1
);
my $library = "$tmp/meows";
my $empty   = "$tmp/empty";
my $config  = "$tmp/config";
mkdir $library or die "$library : $OS_ERROR";
mkdir $empty   or die "$empty : $OS_ERROR";

foreach my $name (qw| one.mp3 two.ogg three.wav ignore.txt |) {
    open my $fh, '>', "$library/$name" or die "$name : $OS_ERROR";
    close $fh;
}

sub write_config {
    my $path = shift;
    open my $fh, '>', $config or die "$config : $OS_ERROR";
    print {$fh} "warning-sound.complain.path = $path\n";
    close $fh;
    return;
}

local $ENV{'P7_WARNING_SOUND_CFG'} = $config;
write_config($library);
my $out    = qx|$^X $ws -profile complain -print 2>&1|;
my @picked = $out =~ m{\Q$library\E/[^\s]+\.(?:mp3|ogg|wav)}g;
ok( $CHILD_ERROR == 0
        && @picked == 1
        && $out =~ m{ -loop-file=no }
        && $out !~ m{yourum\.warning\.ogg},
    'complain picks one library file and never loops'
) or say "#   $out";

write_config($empty);
$out = qx|$^X $ws -profile complain -print 2>&1|;
my @warnings = $out =~ m{complain library empty or missing}g;
ok( $CHILD_ERROR == 0
        && @warnings == 1
        && $out =~ m{ -speed=0\.24 -volume=55 }
        && $out =~ m{yourum\.warning\.ogg},
    'an empty library falls back to soft and logs once'
) or say "#   $out";

say "1..", $pass + $fail;
say "# pass $pass fail $fail";
exit( $fail ? 1 : 0 );

#,,.,,.,.,.,,,,,,,..,,.,,,.,.,,,,,.,,,..,,...,..,,...,...,,.,,,,,,,..,..,,...,
#Q2RLINBCGQG4MZNURUZGEFS6YLMYX3A7DPQ3TSS46HRGCJTPJI2UA6XHWENICDZV6BTCBTZK7OSGE
#\\\|XEV3IUPVFHKQLZBFTNEEAITG5MHNVL7RUAZDMP5AHJER4SVDQ7F \ / AMOS7 \ YOURUM ::
#\[7]GMM7L4ZNP4X6ATUQNTXXSSOEBOTUCBD5XYLAH2HZSB5GAWPPTSBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
