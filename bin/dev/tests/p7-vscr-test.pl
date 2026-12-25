#!/usr/bin/env perl
## p7-vscr : a tiny gtk window on a virtual screen, grab, key, grab again ##
use v5.32;
use strict;
use warnings;
use English;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir tempfile |;
use Test::More;
use Gtk3;

my $vscr = "$RealBin/../../p7-vscr";
my $out  = tempdir( 'p7-vscr-test-XXXXXX', TMPDIR => 1, CLEANUP => 1 );

## the tiny window : an entry that shows typed keys ##
my ( $fh, $program ) = tempfile(
    'p7-vscr-win-XXXXXX',
    TMPDIR => 1,
    SUFFIX => '.pl',
    UNLINK => 1
);
print {$fh} <<'EOP';
use Gtk3 -init;
my $w = Gtk3::Window->new;
$w->set_title('p7-vscr-test');
$w->set_default_size( 320, 120 );
my $e = Gtk3::Entry->new;
$e->modify_font( Pango::FontDescription::from_string('Sans 34') );
$w->add($e);
$w->show_all;
Gtk3->main;
EOP
close $fh;

sub not_uniform {
    my ($path) = @_;
    my $pixbuf = Gtk3::Gdk::Pixbuf->new_from_file($path);
    my $pixels = $pixbuf->get_pixels;
    my $first  = substr $pixels, 0, $pixbuf->get_n_channels;
    my %seen;
    for ( my $i = 0; $i < length $pixels; $i += 997 ) {
        $seen{ substr $pixels, $i, $pixbuf->get_n_channels } = 1;
    }
    return keys(%seen) > 1;
}

my $sizes_before = qx| ls /tmp/.X11-unix |;
my @paths        = map { chomp; $ARG } qx|
    $vscr run -local -out $out -wait p7-vscr-test -steps 'type xyz , key Return' perl $program
|;
is( $CHILD_ERROR >> 8, 0, 'run exits 0' );
is( scalar @paths,     2, 'two grabs : window and after the steps' );
ok( -s $ARG,                  "png written $ARG" ) for @paths;
ok( not_uniform( $paths[0] ), 'first grab is not uniform' );
ok( qx| cmp -s $paths[0] $paths[1] && echo same | eq '',
    'the key changed the window' );
is( qx| ls /tmp/.X11-unix |, $sizes_before, 'no display left behind' );

## open \ do \ close ##
my ($id) = map { chomp; $ARG } qx| $vscr open -local 2>/dev/null |;
like( $id // '', qr|^[a-z0-9]+$|, 'open gives an id' );
qx| $vscr start $id -wait p7-vscr-test perl $program 2>/dev/null |;
my ($grab) = map { chomp; $ARG } qx| $vscr do $id -out $out 'type ab' |;
ok( defined $grab && -s $grab && not_uniform($grab), 'do grabs' );
like( qx| $vscr close $id |, qr|closed|, 'close' );
is( qx| ls /tmp/.X11-unix |, $sizes_before, 'close stops everything' );

done_testing;

#,,.,,,,.,,.,,..,,,,,,...,,,.,,,,,,..,.,.,.,,,..,,...,...,,..,,,.,,,,,,..,,.,,
#HBSONALDM2VALKBZJIGEQWNILUWNJ7CHDRVAFB2A5BBOGCXSHWTLLWTIWPNARAV6K3PM2KDQSAVYK
#\\\|BXFGVV4ATL7JRFSUV2QUKD37IZDTAYYH42MU4K6APB7W6OSNFWZ \ / AMOS7 \ YOURUM ::
#\[7]FTSVLT4MSCHY46S5DXTSOD6ZB5BPGQKDJWMME6WQ2LND3AZRFQCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
