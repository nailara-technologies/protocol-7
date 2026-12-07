#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use FindBin    qw| $RealBin |;
use Cwd        qw| abs_path |;
use Text::Wrap qw| wrap |;

BEGIN {
    my $up   = File::Spec->updir;
    my $root = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    $main::root_path = $root;
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our %data;
our %code;
our $ARG;

my $checks = 0;
my $failed = 0;

sub ok {
    my ( $cond, $label ) = @ARG;
    $checks++;
    if ($cond) { say "ok   : $label"; return 1 }
    $failed++;
    say "FAIL : $label";
    return 0;
}

sub compile_module {
    my ($name) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open( my $fh, '<:raw', $path ) or die "cannot read $name";
    my $source = join( '', <$fh> );
    close($fh);
    my $compiled = eval 'sub { ' . p7_syntax__translate($source) . ' }';
    die "$name compile : $EVAL_ERROR" if not $compiled;
    return $compiled;
}

my $startup = compile_module('compositor.startup');
compile_module('compositor.init_code');
compile_module('compositor.callback.already_running');
compile_module('compositor.callback.not_composited');
ok( 1, 'all compositor modules compile through the p7 translator' );

my @command;
my $written_config;
my $event;
my $reported_pid;
my $child_display;

sub open3 {
    @command       = @_[ 3 .. $#_ ];
    $child_display = $ENV{'DISPLAY'};
    return 4242;
}

sub run_startup {
    my ( $mode, $driver ) = @ARG;
    @command        = ();
    $written_config = undef;
    $event          = undef;
    $reported_pid   = undef;
    $child_display  = undef;

    my $priority_output = '';
    open( my $priority_fh, '>', \$priority_output ) or die;
    open( my $in_fh,       '<', \'' )               or die;
    open( my $out_fh,      '<', \'' )               or die;

    %data = (
        'x11' => {
            'display' => ':13',
            'mode'    => $mode,
            'driver'  => $driver,
        },
        'compositor' => {
            'shadow_color' => '#000013',
            'priority'     => -16,
            'prio_fh'      => $priority_fh,
            'in_fh'        => $in_fh,
            'out_fh'       => $out_fh,
        },
    );
    %code = (
        'base.log'             => sub { return 1 },
        'base.logs'            => sub { return 1 },
        'base.exit'            => sub { die "unexpected startup exit\n" },
        'base.str.os_err'      => sub { return '' },
        'base.get_start_lpw'   => sub { return 24 },
        'file.zenka_dir.write' => sub {
            $written_config = $ARG[1]->$*;
            return length $written_config;
        },
        'file.zenka_dir.data_path' =>
            sub { return '/var/protocol-7/compositor' },
        'base.zenki.report_child_pid' => sub {
            $reported_pid = $ARG[0];
            return 1;
        },
        'event.add_io' => sub { $event = $ARG[0]; return 1 },
    );
    $startup->();
    return $priority_output;
}

run_startup( 'xorg', 'intel' );
my $argv = join ' ', @command;
ok( $command[0] eq 'picom'
        && $child_display eq ':13'
        && $argv =~ m|^picom --config /var/protocol-7/compositor/picom.conf |,
    'picom gets DISPLAY and the explicit generated config path'
);
ok( $argv =~ m|--unredir-if-possible|
        && $argv !~ m{--vsync|--paint-on-overlay|--dbe},
    'default and nvidia path keeps unredirect without removed options'
);
my $visual_options_ok
    = $argv
    =~ m|--shadow --shadow-offset-y -18 --shadow-offset-x -15 --shadow-radius 10 --shadow-opacity 1|
    && $argv
    =~ m|--blur-background-fixed --detect-client-opacity --blur-kern 11x11gaussian|
    && $argv =~ m|--fading --fade-delta 11 --no-fading-destroyed-argb|
    && $argv =~ m|--shadow-blue 0.18 --shadow-green 0.00 --shadow-red 0.00|;
ok( $visual_options_ok, 'shadow blur and fade options retain their values' );
ok( $written_config        =~ m|window_type = 'dock'.*shadow = false|
        && $written_config =~ m|name \*= 'storchencam'.*shadow = false|
        && $written_config =~ m|name \*= 'SciTE'.*opacity = 0.97|
        && $written_config =~ m|class_g \*= 'Xephyr'.*opacity = 0.76|,
    'generated rules cover dock shadows exclusions and opacity'
);
ok( $event->{'data'}->{'bin'} eq 'picom'
        && $event->{'data'}->{'callback_patterns'}->{'no composite extension'}
        eq 'compositor.callback.not_composited'
        && $event->{'data'}->{'callback_patterns'}
        ->{'another composite manager is already running'} eq
        'compositor.callback.already_running',
    'picom output uses the renamed compositor callbacks'
);
ok( $reported_pid == 4242 && !defined $data{'compositor'}{'prio_fh'},
    'child pid reporting and priority cleanup run' );

run_startup( 'xorg', 'nvidia' );
$argv = join ' ', @command;
ok( $argv =~ m|--backend xrender --unredir-if-possible|
        && $argv !~ m{--vsync},
    'nvidia uses the default unredirect path without vsync'
);

my $priority = run_startup( 'xephyr', 'intel' );
$argv = join ' ', @command;
ok( $argv =~ m|--backend xrender --vsync|
        && $argv !~ m{--unredir-if-possible|opengl},
    'xephyr uses xrender with boolean picom vsync'
);
ok( $priority eq "4242 -16\n",
    'picom priority is passed to the priority child' );

say '';
say sprintf ':: %d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,,,,,,,,.,.,.,.,,.,,,.,,...,,,.,.,,,,.,,,.,,..,,...,...,..,,,,,,.,,,,.,,,,.,
#DGL7WP2ZTYOHM6U4KOB4QUFQORDC2ZHUWSVBOJPANAE22OUZHI32WYUI4GSRCS747MOJF4UQJJNB4
#\\\|OTLP5V7MLY3AKP66HQ5UEESHO4D7V3YB3DNWWDSLCYYCTZCUNTY \ / AMOS7 \ YOURUM ::
#\[7]ATZ3NMZMWXQCZECFZSJHFPZHEBVU642VVFT7BV7WGJM2KEH5GUCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
