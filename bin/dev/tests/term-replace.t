#!/usr/bin/perl

use v5.32;
use strict;
use warnings;
use English    qw| -no_match_vars |;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;
use Test::More;

my $root  = abs_path("$RealBin/../../..") or die 'cannot locate project root';
my $tool  = "$root/bin/dev/term-replace";
my $tmp   = tempdir( CLEANUP => 1 );
my $rules = "$tmp/rules.cfg";
my $input = "$tmp/input.txt";
my $report = "$tmp/ambiguous.txt";

write_file( $rules,
          "term = role\nterm = lone maintainer\nreplace.role "
        . "= contributor\nkeep = \\bchown\\b\n" );
write_file( $input,
    "the role reviews\nchown changes the role\nthe role and lone maintainer "
        . "decide\na lone maintainer decides\nno tracked term here\n" );
my $before = read_file($input);
my $dry    = run_tool('-dry');
is( read_file($input), $before, 'dry run writes nothing' );
ok( !-e $report, 'dry run writes no report unless requested' );
like( $dry, qr{:1:replaced:the role reviews},   'replacement listed' );
like( $dry, qr{:2:kept:chown changes the role}, 'keep rule listed' );
like(
    $dry,
    qr{:3:ambiguous:the role and lone maintainer},
    'partial replacement remains ambiguous'
);
like(
    $dry,
    qr{:4:ambiguous:a lone maintainer decides},
    'unmatched term remains ambiguous'
);
like( $dry, qr{total:replaced=1 kept=1 ambiguous=2}, 'dry-run totals' );

my $applied = run_tool( '-apply', '-report', $report );
is( read_file($input),
    "the contributor reviews\nchown changes the role\nthe role and lone "
        . "maintainer decide\na lone maintainer decides\nno tracked term "
        . "here\n",
    'apply changes deterministic replacements only'
);
like( $applied, qr{total:replaced=1 kept=1 ambiguous=2}, 'apply totals' );
is( read_file($report),
    "$input:3:the role and lone maintainer "
        . "decide\n$input:4:a lone maintainer decides\n",
    'ambiguous report contains original lines'
);
my $usage = run_tool('-options');
like( $usage, qr{rule format :},        'options documents native rules' );
like( $usage, qr{-dry\s+list.*default}, 'options documents dry default' );

done_testing();

sub run_tool {
    my @args = @ARG;
    @args = ( '-rules', $rules, @args, $input ) if $args[0] ne '-options';
    open( my $fh, '-|', $EXECUTABLE_NAME, $tool, @args )
        or die "cannot run term-replace : $OS_ERROR";
    my $output = do { local $RS = undef; readline $fh };
    close $fh or die 'term-replace failed';
    return $output;
}

sub write_file {
    my ( $path, $content ) = @ARG;
    open( my $fh, '>:raw', $path ) or die "cannot write $path : $OS_ERROR";
    print {$fh} $content;
    close $fh or die "cannot close $path : $OS_ERROR";
}

sub read_file {
    my $path = shift;
    open( my $fh, '<:raw', $path ) or die "cannot read $path : $OS_ERROR";
    my $content = do { local $RS = undef; readline $fh };
    close $fh or die "cannot close $path : $OS_ERROR";
    return $content;
}

#,,..,...,.,,,,.,,...,.,.,,,,,..,,,.,,,,,,,,,,..,,...,...,,.,,...,.,.,,,,,,,,,
#46GGZUCIAZ5BAXLHJGVPTNRST47ETAPP4U7BH7SSHGVDI2UCFIUOH45PI74ARFKMIWIIEAWHPB2CE
#\\\|PRCYTDHQEE6WQ6TUQAPOSHEETNS4I7GQSYFBSEWIDISAXMEJ6LA \ / AMOS7 \ YOURUM ::
#\[7]D4DQONKEUCFRSGRKJHNVELDCJRAOP4JVEGOB2UOKYBX2RXMREGAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
