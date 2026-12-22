#!/usr/bin/perl
use v5.32.0;
use strict;
use English;
use warnings;

use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;
use Test::More;

use lib abs_path("$RealBin/../../data/lib-path/pm");
use AMOS7                qw| %C |;
use AMOS7::TERM::Options qw| option_hint option_list |;

my $root = abs_path("$RealBin/../..");
my $text = <<'EOF';

    .: example command line options :.

    -q  .......  quiet output [ single ]
EOF

chomp( my $legacy_text = $text );
my @legacy_lines = split "\n", $legacy_text;
map { $ARG =~ s|(\s?\W+\s?)|$C{B01}$C{0}$1$C{B02}$C{T}|g } @legacy_lines;
map { $ARG = sprintf "$C{B00}$C{0}$ARG$C{R}\n" } @legacy_lines;
my $expected = join( '', @legacy_lines ) . "\n";

chomp( my $foreground_text = $text );
my @foreground_lines = split "\n", $foreground_text;
map { $ARG =~ s|(\s?\W+\s?)|$C{0}$1$C{T}|g } @foreground_lines;
map { $ARG = sprintf "$C{T}$ARG$C{R}\n" } @foreground_lines;
my $foreground_expected = join( '', @foreground_lines ) . "\n";

is( option_list( $text, 'example' ),
    $expected, 'option table matches the legacy byte sequence' );
is( option_list( $text, 'example', 'foreground' ),
    $foreground_expected,
    'foreground palette matches ned and todo without background colors' );
is( option_hint('example'),
    "$C{B00}$C{0}example [ -options ]$C{R}",
    'short hint advertises only -options'
);

sub run_tool {
    my @command = @ARG;
    open my $fh, '-|', @command or die "cannot run @command : $OS_ERROR";
    my $output = do { local $INPUT_RECORD_SEPARATOR; <$fh> }
        // '';
    close $fh;
    return ( $output, $CHILD_ERROR >> 8 );
}

my ( $amos_output, $amos_status )
    = run_tool( "$root/bin/amos-chksum", '-options' );
is( $amos_status, 5, 'amos-chksum keeps its option list exit status' );

open my $amos_fh, '<', "$root/bin/amos-chksum"
    or die "cannot read amos-chksum : $OS_ERROR";
my $amos_source = do { local $INPUT_RECORD_SEPARATOR; <$amos_fh> };
close $amos_fh;
my ($amos_text)
    = $amos_source =~ m{(my \$option_list = <<'EOL';\n.*?^EOL\n)}ms;
ok( defined $amos_text, 'found the amos-chksum option heredoc' );
$amos_text =~ s{\Amy \$option_list = <<'EOL';\n}{};
$amos_text =~ s{EOL\n\z}{};
is( $amos_output,
    option_list( $amos_text, 'amos-chksum' ),
    'amos-chksum prints the shared renderer output'
);

for my $arg (qw| -options -h -help --help |) {
    my ( $output, $status )
        = run_tool( "$root/bin/admin/zenka-register", $arg );
    is( $status, 5, "zenka-register accepts $arg [ exit 5 : TRUE ]" );
    $output =~ s{\e\[[0-9;]*m}{}g;
    like(
        $output,
        qr/zenka-register command line options/,
        "$arg prints the option table"
    );
    unlike( $output, qr/(?:-h|-help|--help)/,
        "$arg does not advertise help aliases" );
}

my ( $hint, $hint_status ) = run_tool("$root/bin/admin/zenka-register");
is( $hint_status, 0, 'zenka-register accepts no arguments' );
is( $hint,
    option_hint('zenka-register') . "\n",
    'zenka-register prints the short hint without arguments'
);

done_testing();

#,,,,,,.,,...,...,...,.,,,.,,,..,,.,,,,.,,...,..,,...,...,..,,.,,,.,.,.,.,,..,
#QXV5YRZ5P4JX6P3AXS3E6MKEKHCPM3HNWGE4TVSJHEHL7PNNZB2ALYTRHLUDKX35KX37QF6XEBPBS
#\\\|IMWGSIMO3L7R7YFTX6MEBWST4VDTHO2666ZNCJGAYGWCUCEF4HU \ / AMOS7 \ YOURUM ::
#\[7]JZYUG2XU24BEU4PRDJ6Y7CLOQBRETZXVUKSFA5B2IKD7XSQ5QYCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
