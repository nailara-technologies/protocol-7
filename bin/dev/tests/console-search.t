#!/usr/bin/env perl

## console search engine [ brief 121 ] : parse of real-shaped console       ##
## lines, filters, bounded reads from the end, a confined highlight and the ##
## plain face without escapes                                               ##

use v5.32;
use utf8;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;
use Test::More;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Console::Search qw|
    parse_line plain_text search render_colour render_plain header_line
    console_ids console_path
    |;

binmode( Test::More->builder->$ARG, ':encoding(UTF-8)' )
    for qw| output failure_output todo_output |;

my $fixture = catfile( $RealBin, qw| data console-search combined.stdout | );
ok( -f $fixture, 'fixture present' );

my $all = search( path => $fixture, last => 100 );
is( $all->{'error'}, undef, 'fixture read' );
my @records = @{ $all->{'records'} };
is( scalar @records, 10, 'every line is a record' );

##[ parse ]###################################################################

is( $records[0]{'zenka'}, undef, 'banner line has no zenka' );
unlike( $records[0]{'plain'}, qr|\r|, 'banner carriage return dropped' );
is( $records[0]{'pos'}, 0, 'first record at position 0' );

my ($cube) = grep { ( $ARG->{'zenka'} // '' ) eq 'cube' } @records;
is( $cube->{'host'}, 'host-a',             'host field' );
is( $cube->{'text'}, 'started : 13 zenki', 'text field' );

my ($claude) = grep { ( $ARG->{'zenka'} // '' ) eq 'claude' } @records;
is( $claude->{'text'},
    ': reading source list from disk.,',
    "'.:' separator keeps the colon"
);

my ($child) = grep { ( $ARG->{'zenka'} // '' ) eq 'weather.child' } @records;
ok( $child, 'child zenka name with a dot' );
is( $child->{'text'}, 'temperature : 13 °C', 'utf-8 decoded text' );
my @fgs = map { $ARG->[2] // '' } @{ $child->{'spans'} };
ok( ( grep { $ARG eq '2;197;141;7' } @fgs ), 'colour spans as data' );

## positions are byte offsets of line starts ##
open( my $fh, '<:raw', $fixture ) or die $OS_ERROR;
my $bytes = do { local $INPUT_RECORD_SEPARATOR; <$fh> };
close($fh);
foreach my $record (@records) {
    is( substr( $bytes, $record->{'pos'} - 1, 1 ),
        "\n", "line start at $record->{'pos'}" )
        if $record->{'pos'};
}

##[ filters ]#################################################################

my $r = search( path => $fixture, pattern => 'offline', last => 100 );
is( $r->{'matches'},                        2, 'literal pattern' );
is( scalar @{ $r->{'records'}[1]{'hits'} }, 2, 'two hits on one line' );

is( search( path => $fixture, pattern => 'o.fline' )->{'matches'},
    0, 'literal by default' );
is( search( path => $fixture, pattern => 'o.fline', regex => 1 )->{'matches'},
    2,
    'regex on request'
);
is( search( path => $fixture, pattern => 'OFFLINE', nocase => 1 )
        ->{'matches'},
    2,
    'ignore case'
);
ok( defined search( path => $fixture, pattern => '(', regex => 1 )->{'error'},
    'invalid regex is an error, not a die'
);

is( search( path => $fixture, zenka => 'cube' )->{'matches'}, 2, 'zenka' );
is( search( path => $fixture, zenka => 'weather.*' )->{'matches'},
    1, 'zenka glob' );
is( search( path => $fixture, host => 'host-b' )->{'matches'}, 2, 'host' );
is( search( path => $fixture, host => 'host-b', pattern => 'host-a' )
        ->{'matches'},
    1,
    'host + pattern'
);

my $last = search( path => $fixture, pattern => 'offline', last => 1 );
like( $last->{'records'}[0]{'text'}, qr|again|, 'last=1 is the newest' );

my $cut = $records[5]{'pos'};
my $to  = search( path => $fixture, to => $cut, last => 100 );
is( $to->{'matches'}, 5, 'to= position' );
my $from = search( path => $fixture, from => $cut, last => 100 );
is( $from->{'records'}[0]{'pos'}, $cut, 'from= on a line start' );

##[ bounded read ]############################################################

my $small = search( path => $fixture, last => 100, budget => 300 );
ok( $small->{'budget_hit'} || $small->{'bytes'} <= 300, 'budget bounds' );
ok( $small->{'bytes'} <= 300, 'no more bytes than the budget' );
ok( $small->{'matches'} < 10, 'fewer records under a small budget' );
is( $small->{'records'}[-1]{'pos'}, $records[-1]{'pos'},
    'read from the end' );
like(
    header_line($small),
    qr|\[ budget reached \]|,
    'header names the budget'
);
unlike( header_line($all), qr|budget|, 'header fixed without signal' );

## blocks : a line that spans a block border stays whole ##
{
    local $AMOS7::Console::Search::BLOCK_BYTES = 37;
    my $blocked = search( path => $fixture, last => 100 );
    is_deeply(
        [ map { $ARG->{'plain'} } @{ $blocked->{'records'} } ],
        [ map { $ARG->{'plain'} } @records ],
        'small blocks give the same records'
    );
}

## unterminated last line + a large file read only from its end ##
{
    my $dir = tempdir( CLEANUP => 1 );
    my $big = catfile( $dir, 'big' );
    open( my $out, '>:raw', $big ) or die $OS_ERROR;
    print {$out} ". host-a.filler      . line $ARG\n" for 1 .. 50_000;
    print {$out} '. host-b.tail        . open end';
    close($out);
    my $tail = search( path => $big, last => 2, budget => 4096 );
    is( $tail->{'records'}[-1]{'text'}, 'open end', 'unterminated last' );
    ok( $tail->{'bytes'} <= 4096, 'large file : bounded bytes' );
}

##[ faces ]###################################################################

my $line = $r->{'records'}[1];
my $hl   = "\e[48;2;1;2;3m";
my $out  = render_colour( $line, highlight => $hl );
is( plain_text($out), $line->{'plain'}, 'colour face keeps the text' );
my $stripped = $out;
$stripped =~ s|\Q$hl\E||g;
$stripped =~ s|\e\[0m(?:\e\[1m)?(?:\e\[[34]8;[0-9;]+m)*||g;
my $orig = $line->{'raw'};
$orig =~ s|\e\[0m(?:\e\[1m)?(?:\e\[[34]8;[0-9;]+m)*||g;
is( $stripped, $orig, 'removing the highlight gives the original' );

## the highlight covers each match only : after it the line colours return ##
## before the next character                                               ##
my @parts = split( m|\Q$hl\E|, $out );
is( scalar @parts, 3, 'one highlight per match' );
foreach my $part ( @parts[ 1 .. $#parts ] ) {
    like(
        $part,
        qr|^offline\e\[0m\e\[38;2;6;71;195m\e\[48;2;9;5;24m|,
        'restore right after the match'
    );
}

## a match across a colour change keeps its background ##
my $cross = search( path => $fixture, pattern => 'mpera' );
my $cout  = render_colour( $cross->{'records'}[0], highlight => $hl );
like(
    $cout,
    qr|\Q$hl\Emp\e\[38;2;197;141;7m\Q$hl\Eera|,
    'highlight re-applied after a colour change inside the match'
);

## zero-length matches give no highlight ##
my $zero = search(
    path    => $fixture,
    pattern => 'x*',
    regex   => 1,
    zenka   => 'cube',
    last    => 1
);
my $zout = render_colour( $zero->{'records'}[0], highlight => $hl );
unlike( $zout, qr|\Q$hl\E|, 'zero-length match not highlighted' );

## plain face ##
my $plain = render_plain($line);
unlike( $plain, qr|\e|, 'plain face without escapes' );
like(
    $plain,
    qr|^: \d+ : host-a\.external : \[4242\] offline|,
    'plain face fields'
);
unlike( render_plain( $records[0] ), qr|[\e\r]|, 'plain banner line' );

##[ sources ]#################################################################

{
    my $dir = tempdir( CLEANUP => 1 );
    open( my $o, '>', catfile( $dir, 'AB2C7DE' ) ) or die $OS_ERROR;
    close($o);
    open( $o, '>', catfile( $dir, 'not-an-id' ) ) or die $OS_ERROR;
    close($o);
    is_deeply( [ console_ids($dir) ], ['AB2C7DE'], 'cube ids listed' );
    is( console_path( 'AB2C7DE', $dir ), "$dir/AB2C7DE", 'console path' );
    is( console_path('../x'),            undef, 'no path from a bad id' );
}
ok( defined search( path => '/nonexistent/console' )->{'error'},
    'missing file is an error' );

done_testing();

#,,..,,,.,...,,.,,,,.,...,.,.,,,.,,,,,,.,,,..,..,,...,...,...,,.,,,,.,,.,,,,.,
#5P6LEWWV4JXET6UY4ARNNM6ZWSORZZJ4JHAVOQW42SBDMXJ5PTXJJPFBZC7DRCIDBZ37CZJMHXDRU
#\\\|Q7L7YJP4S2O6XEYPJHOD3ZTSGD2U53G3PXWBDWNXZ4QGCTA3UIF \ / AMOS7 \ YOURUM ::
#\[7]MXIUGRKT2VU2AEMITKHPIWXXB3ACLZPRZVIX4TSSQ7F2ACSNPWDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
