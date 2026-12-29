#!/usr/bin/perl
## [:< ##
## standalone invoke-web render graph collector tests [ synthetic fixture ] ##

use v5.32;
use strict;
use warnings;
use English     qw| -no_match_vars |;
use Cwd         qw| abs_path |;
use FindBin     qw| $Bin |;
use File::Temp  qw| tempdir |;
use POSIX       ();
use Time::HiRes ();
use Test::More;
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data );

sub load_module {
    my ($name) = @_;
    open( my $fh, '<:encoding(UTF-8)', "$root/src/$name" )
        or die "cannot read $name";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    $src = "my \$call = shift;\n" . $src if $name =~ m|\.cmd\.|;
    my $cref = eval "sub {\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
}

{

    package Fake::Render::Db;

    sub selectrow_array {
        my ($self) = @_;
        my @starts = sort { $a <=> $b }
            map { $_->{'started_at'} } @{ $self->{'rows'} };
        return $starts[0];
    }

    sub selectall_arrayref {
        my ( $self, $sql, undef, $after, $upto ) = @_;
        return [
            sort { $a->{'ended_at'} <=> $b->{'ended_at'} }
            grep { $_->{'ended_at'} > $after and $_->{'ended_at'} <= $upto }
                @{ $self->{'rows'} }
        ];
    }
}

$ENV{'TZ'} = 'UTC';
POSIX::tzset();
my $at = sub {
    my ( $day, $hour, $min ) = @_;
    return POSIX::mktime( 0, $min, $hour, $day, 11, 126 );
};

## 101 : before the database [ markers only ] -- 102 \ 103 : database rows ##
## with markers -- 105 : database row, loads but no markers in the log     ##
my $db = bless {
    'rows' => [
        {   'item'         => 102,
            'install'      => 'v7',
            'started_at'   => $at->( 21, 10, 0 ) + 2,
            'ended_at'     => $at->( 21, 10, 16 ),
            'width'        => 1344,
            'height'       => 768,
            'steps'        => 24,
            'passes'       => 2,
            'secs_denoise' => 864,
            'uptime_s'     => 3 * 86400,
            'model'        => 'qwen',
        },
        {   'item'         => 103,
            'install'      => 'v7',
            'started_at'   => $at->( 22, 8, 1 ),
            'ended_at'     => $at->( 22, 8, 9 ),
            'width'        => 1344,
            'height'       => 768,
            'steps'        => 24,
            'passes'       => 1,
            'secs_denoise' => 480,
        },
        {   'item'         => 105,
            'install'      => 'v7',
            'started_at'   => $at->( 22, 9, 0 ),
            'ended_at'     => $at->( 22, 9, 10 ),
            'width'        => 1024,
            'height'       => 1024,
            'steps'        => 20,
            'passes'       => 1,
            'secs_denoise' => 540,
        },
    ],
    },
    'Fake::Render::Db';

$data{'system.root_path'}    = $root;
$code{'base.time'}           = sub { return Time::HiRes::time() };
$code{'base.ntime'}          = sub { return ( $_[0] - 1023228000 ) * 4200 };
$code{'invoke-web.stats.db'} = sub { return $db };
$code{'file.zenka_dir.data_path'} = sub {
    die 'no live data path in tests';
};

load_module($ARG) for qw|
    invoke-web.render_graph.parse_line
    invoke-web.render_graph.enrich
    invoke-web.render_graph.collect
    invoke-web.render_graph.export
    |;

my $fixture = "$Bin/data/render-graph/fixture.zenka.log";
open my $fh, '<:raw', $fixture or die 'fixture missing';
my @lines = <$fh>;
close $fh;

my $dir   = tempdir( CLEANUP => 1 );
my $log   = "$dir/test.zenka.log";
my $write = sub {
    open my $out, '>>:raw', $log or die;
    print {$out} @_;
    close $out;
};

## first half, ending in a partial line inside render 102 ##
$write->( @lines[ 0 .. 8 ], substr( $lines[9], 0, 40 ) );
my $pass = $code{'invoke-web.render_graph.collect'}
    ->( { 'log' => $log, 'dir' => $dir } );
is( $pass->{'error'},   undef, 'first pass ok' );
is( $pass->{'records'}, 1,     'one render before the database' );
ok( !$pass->{'done'}, 'partial line left for later' );

## rest of the line and the log : continues from the offset ##
$write->( substr( $lines[9], 40 ), @lines[ 10 .. $#lines ] );
$pass = $code{'invoke-web.render_graph.collect'}
    ->( { 'log' => $log, 'dir' => $dir } );
is( $pass->{'records'}, 3, 'three database renders on the second pass' );
ok( $pass->{'done'}, 'done at the end of the log' );

open $fh, '<:encoding(UTF-8)', "$dir/render-graph.state" or die;
my $state = do { local $RS = undef; <$fh> };
close $fh;
like( $state, qr{^open\.item = 104$}m, 'render in flight kept in the state' );
like( $state, qr{^db_done = \d+}m,     'last database render remembered' );

open $fh, '<:encoding(UTF-8)', "$dir/render-graph.lines" or die;
my @export = <$fh>;
close $fh;
my @renders = grep {m{^render }} @export;
is( scalar @renders, 4, 'four renders exported' );
my %by = map { m{item=(\d+)} ? ( $1 => $ARG ) : () } @renders;

like( $by{101}, qr{ vram_tf=100\.0 }, '101 transformer share from markers' );
like( $by{101}, qr{ vram_te=80\.0 },  '101 text encoder share' );
like( $by{101}, qr{ wall=720\.0 },    '101 wall time from the log' );
unlike( $by{101}, qr{s_step|size}, '101 log only : no db fields' );
like( $by{102}, qr{ vram_tf=50\.0 }, '102 lowest of two transformer loads' );
like( $by{102}, qr{ s_step=18\.00 }, '102 s/step counts passes' );
like( $by{102}, qr{ size=1344x768 }, '102 size' );
unlike( $by{102}, qr{vram_te}, '102 text encoder share unknown, not 0' );
like( $by{103}, qr{ vram_tf=83\.7 }, '103 share' );
like( $by{103}, qr{ wall=480\.0 },   '103 wall time from the database' );
like( $by{105}, qr{ vram_tf=14\.0 }, '105 share without queue markers' );
like(
    $by{105},
    qr{ vram_te=12\.0 },
    '105 text encoder share without markers'
);
like( $by{105}, qr{ s_step=27\.00 }, '105 s/step' );

my @boots = grep {m{^boot }} @export;
ok( ( grep {m{source=uptime}} @boots ),   'boot from database uptime' );
ok( ( grep {m{source=inferred}} @boots ), 'inferred boot after a log gap' );
ok( ( grep {m{source=proc}} @boots ),     'current boot from /proc/uptime' );

## a repeated pass from offset 0 rewrites the same keys ##
unlink "$dir/render-graph.state";
$code{ 'invoke-web.rend' . 'er_graph.collect' }
    ->( { 'log' => $log, 'dir' => $dir } );
open $fh, '<:encoding(UTF-8)', "$dir/render-graph.lines" or die;
is( scalar( grep {m{^render }} <$fh> ), 4, 'no duplicates after a re-run' );
close $fh;

## offline page copy : data and stylesheet inlined ##
open $fh, '<:encoding(UTF-8)', "$dir/render-graph.html" or die;
my $html = do { local $RS = undef; <$fh> };
close $fh;
like( $html, qr{id="render-data">\n## render graph export}, 'data inlined' );
unlike( $html, qr{<link[^>]+spectrum\.css}, 'stylesheet inlined' );
unlike( $html, qr{https?://},               'no external urls' );

## budget : a zero budget still advances in chunks and resumes ##
unlink "$dir/render-graph.state", "$dir/render-graph.records";
my $rounds = 0;
do {
    $pass = $code{'invoke-web.render_graph.collect'}
        ->( { 'log' => $log, 'dir' => $dir, 'budget' => 0 } );
} until $pass->{'done'} or ++$rounds > 50;
ok( $pass->{'done'}, 'budgeted passes reach the end' );

done_testing();

#,,..,,,,,,,.,..,,,,.,...,.,.,,,.,..,,,..,,,.,..,,...,...,..,,,,,,...,,..,,..,
#LZUU6ATAVY5EBP2U672CGIKOHZQP5ROATX4G32TG5OLZDXCDFR7YUNFIQGLATM3HVCPN2J6DGWDHK
#\\\|QSGV245Y33Q2ZDDTODBJH32NF2RKXCJLFALEG7Q6SC52TN7WL5G \ / AMOS7 \ YOURUM ::
#\[7]F3V6WYHOLTICKHMZLCJGPOXZK25SKBCDOG2PZIFL2P2CVN62MIBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
