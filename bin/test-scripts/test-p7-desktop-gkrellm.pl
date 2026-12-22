#!/usr/bin/env perl
use v5.32;
use strict;
use warnings;
use English;

use Test::More;
use File::Temp qw| tempdir |;
use File::Path qw| make_path |;
use FindBin    qw| $RealBin |;
use Cwd        qw| abs_path |;

my $root     = abs_path("$RealBin/../..");
my $desktop  = "$root/bin/p7-desktop";
my $template = "$root/data/configs/desktop/photonic/.gkrellm2/user-config";

sub slurp {
    my $path = shift;
    open my $fh, '<:raw', $path or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR;
    my $content = readline($fh);
    close $fh;
    return $content;
}

sub chart_lines {
    my $content = shift;
    return $content
        =~ m{^((?:(?:cpu|disk|net) chart_config \S+|proc chart_config) \d+[^\n]*)$}gm;
}

sub install_config {
    my ( $home, $height ) = @_;
    my @command = ( $^X, $desktop, qw| install |, $home );
    push @command, qw| -screen-height |, $height if defined $height;
    open my $output_fh, '-|', @command
        or die "cannot run p7-desktop : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR;
    readline($output_fh);
    close $output_fh;
    my $status = $CHILD_ERROR;
    return $status, slurp("$home/.gkrellm2/user-config");
}

my %expected_height = (
    768  => 25,
    900  => 40,
    1080 => 40,
    800  => 26,
    600  => 20,
);
my %config;
foreach my $height ( sort { $a <=> $b } keys %expected_height ) {
    my $home = tempdir( CLEANUP => 1 );
    my ( $status, $content ) = install_config( $home, $height );
    is $status, 0, "install succeeds for $height px screen";
    $config{$height} = $content;
    my ($proc_height) = $content =~ m|^proc chart_config (\d+) |m;
    is $proc_height, $expected_height{$height},
        "$height px screen gives $expected_height{$height} px charts";
    my $scale = $height / 900;
    $scale = 0.85 if $scale < 0.85;
    $scale = 2    if $scale > 2;
    my $tint = slurp("$home/.config/tint2/tint2rc");
    my ($task_size) = $tint =~ m|^task_font = White Rabbit (\d+)$|m;
    is $task_size, int( 13 * $scale + 0.5 ),
        "$height px screen scales tint2 task font";
    my $jgmenu = slurp("$home/.config/jgmenu/jgmenurc");
    like $jgmenu, qr|^font\s+= White Rabbit \Q$task_size\E$|m,
        "$height px screen uses the same scale for jgmenu";
    my $openbox = slurp("$home/.config/openbox/rc.xml");
    my ($menu_size)
        = $openbox
        =~ m|<font place="MenuItem">\s*<name>[^<]+</name>\s*<size>(\d+)</size>|;
    is $menu_size, int( 11 * $scale + 0.5 ),
        "$height px screen scales openbox menu font";
    my $theme = slurp("$home/.themes/amos-base/openbox-3/themerc");
    my ($theme_size) = $theme =~ m|^menu.items.font:.*pixelsize=(\d+)|m;
    is $theme_size, $menu_size, "$height px screen scales openbox theme font";
}

my @sample_charts = chart_lines( $config{768} );
is scalar @sample_charts, 20, 'sample contains all supported chart lines';
my @wrong_charts = grep {
    $_ !~ m{^(?:(?:cpu|disk|net) chart_config \S+|proc chart_config) 25 }
} @sample_charts;
is scalar @wrong_charts, 0, 'cpu, disk, proc, and net chart heights change';
my ($meminfo_chart) = $config{768} =~ m|^(meminfo chart_config [^\n]*)$|m;
is $meminfo_chart,
    'meminfo chart_config 20 20 0 1 0 0 : 0 0 0 0 500 : 0 0 0 0 500',
    'meminfo chart height stays unchanged';

{
    local $ENV{'DISPLAY'};
    delete $ENV{'DISPLAY'};
    my $home = tempdir( CLEANUP => 1 );
    my ( $status, $content ) = install_config( $home, undef );
    is $status, 0, 'install succeeds without X';
    is_deeply [ chart_lines($content) ], [ chart_lines( slurp($template) ) ],
        'unknown screen height leaves chart lines unchanged';
}

{
    my $home = tempdir( CLEANUP => 1 );
    make_path "$home/.gkrellm2";
    my $kept = "cpu chart_config cpu 37 20 0 0 0 0\ncustom user setting\n";
    open my $fh, '>:raw', "$home/.gkrellm2/user-config" or die $OS_ERROR;
    print {$fh} $kept;
    close $fh;
    my ( $status, $content ) = install_config( $home, 768 );
    is $status,  0,     'install with an existing user config succeeds';
    is $content, $kept, 'differing user config remains kept';
}

my $base = slurp($template);
foreach my $name (qw| cni-000 cni-001 |) {
    like $base, qr/^net enables \Q$name\E 1 1 0$/m,
        "$name cable interface enabled";
    like $base,
        qr/^net chart_config \Q$name\E 40 5 0 1 0 0 : 0 0 0 0 500 : 0 0 0 0 500$/m,
        "$name cable chart scale";
}
foreach my $name (qw| rni-000 rni-001 |) {
    like $base, qr/^net enables \Q$name\E 1 1 0$/m,
        "$name radio interface enabled";
    like $base,
        qr/^net chart_config \Q$name\E 40 15000 0 1 0 0 : 0 0 0 0 500 : 0 0 0 0 500$/m,
        "$name radio chart scale";
    like $base, qr/^gkrellmwireless \Q$name\E 60$/m,
        "$name wireless monitor configured";
    cmp_ok index( $base, "net enables $name " ), '<',
        index( $base, 'net chart_config ' ),
        "$name is enabled before any chart config";
}
like $base, qr/^net chart_config enp0s25 40 5 /m,
    'existing wired interface chart retained';
like $base, qr/^net chart_config wlan0 40 15000 /m,
    'existing wireless interface chart retained';

done_testing;

#,,..,..,,.,.,,.,,..,,,,.,...,,.,,...,.,,,...,..,,...,...,,..,,.,,,,,,,..,.,,,
#5J6S6H4ID26AMVAATQKYPD4KBE6HIVOZBFAGPGU2AJDQ4PK2GHTCJHMITU7PQ24RC73CICHUWHYCG
#\\\|7GDEV5GNPJFIMSHYSUCLXLV75ZAUIQLDU2MPHNJ4DL7MLQTFFJ2 \ / AMOS7 \ YOURUM ::
#\[7]53XQ4DQ63C3NMV4JBJEJFHYVW6PBZSQTJTHMD6IQGODHKVIS7CBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
