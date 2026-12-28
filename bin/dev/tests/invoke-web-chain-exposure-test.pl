#!/usr/bin/perl
## [:< ##
## standalone invoke-web chain exposure tests ##

use v5.32;
use strict;
use warnings;
use English    qw| -no_match_vars |;
use Cwd        qw| abs_path |;
use FindBin    qw| $Bin |;
use File::Path qw| make_path |;
use File::Temp qw| tempdir |;
use Test::More;
use Imager;
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my $tmp
    = tempdir( 'invoke-web-exposure-XXXX', DIR => "$root/var", CLEANUP => 1 );
make_path( "$tmp/outputs/images", "$tmp/state" );
my ( %code, %data );
my ( @logs, @uploads, @advanced );

sub load_module {
    my ($name) = @_;
    open( my $fh, '<', "$root/src/$name" ) or die "cannot read $name";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    my $cref = eval "sub {\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
}

{

    package Fake::Exposure::Db;
    sub selectrow_array { return '' }
}
$code{'invoke-web.queue.db'} = sub { return bless {}, 'Fake::Exposure::Db' };
$code{'base.cfg_bool'}       = sub {
    return FALSE if defined $_[0] and $_[0] =~ m{\A(?:off|no|0)\z};
    return TRUE;
};
$code{'base.logs'} = sub { push @logs, sprintf( $_[1], @_[ 2 .. $#_ ] ) };
$code{'base.perlmod.autoload'}       = sub { return TRUE };
$code{'chk-sum.bmw.L13-str'}         = sub { return 'EXPOSURETEST' };
$code{'file.zenka_dir.data_path'}    = sub { return $tmp };
$code{'invoke-web.batch.chain_next'} = sub {
    push @advanced, $_[0];
    return { 'mode' => 'deferred' };
};
$code{'invoke-web.ref.upload'} = sub {
    push @uploads, [@_];
    return TRUE;
};
load_module('image.analyze.file');
load_module($ARG) for qw|
    invoke-web.batch.chain_exposure
    invoke-web.handler.chain_exposure
    invoke-web.image.tint_deviation
    |;
$data{'invoke-web.root'} = $tmp;

my $dark = Imager->new( 'xsize' => 100, 'ysize' => 20, 'channels' => 3 );
## dark blue-violet field with a lit violet band : a blacklight pass 1 ##
foreach my $y ( 0 .. 19 ) {
    my @row = map {
        $y < 4
            ? Imager::Color->new( 2 * int( $ARG / 5 ), 0,
            5 * int( $ARG / 5 ) )
            : Imager::Color->new( 1, 0, 3 )
    } 0 .. 99;
    $dark->setscanline( 'y' => $y, 'pixels' => \@row );
}
ok( $dark->write( 'file' => "$tmp/outputs/images/dark.png", 'type' => 'png' ),
    'dark source image written'
);
my $next = {
    'ref_ids' => ['reference'],
    'session' => {
        'graph' => {
            'nodes' => {
                'reference' => {
                    'image' => { 'image_name' => 'dark.png', 'width' => 100 },
                },
            },
        },
    },
};
my $chain = { 'queue' => [$next], 'exposure' => TRUE };
my $deferred
    = $code{'invoke-web.batch.chain_exposure'}->( $chain, 41, 'dark.png' );
is( $deferred->{'mode'}, 'deferred',
    'a dark reference waits for its upload' );
is( scalar @uploads, 1, 'the stretched reference is uploaded once' );
my $soft = Imager->new( 'file' => $uploads[0][0] );
my ( $sum, $top, $hue_ok ) = ( 0, 0, 1 );

foreach my $y ( 0 .. 19 ) {
    foreach my $color ( $soft->getscanline( 'y' => $y ) ) {
        my ( $r, $g, $b ) = ( $color->rgba )[ 0 .. 2 ];
        $sum += 0.2126 * $r + 0.7152 * $g + 0.0722 * $b;
        $top    = $b if $b > $top;
        $hue_ok = 0
            if $y < 4
            and $b > 40
            and abs( $r / $b - 0.4 ) > 0.03;
    }
}
my $mean = $sum / 2000;
cmp_ok( $mean, q|>=|, 3,
    q|the soft stretch lifts the mean well above the source [ about 1.9 ]| );
cmp_ok( $mean, '<=', 9,   'the soft stretch stays below a washed out look' );
cmp_ok( $top,  '<',  251, 'the soft knee keeps the peaks below clipping' );
ok( $hue_ok, 'one factor per pixel keeps the hue of the violet band' );
$code{'invoke-web.handler.chain_exposure'}->(
    {   'ok'     => TRUE,
        'data'   => { 'image_name' => 'stretched.png' },
        'params' => $uploads[0][3],
    }
);
is( $next->{'session'}->{'graph'}->{'nodes'}->{'reference'}->{'image'}
        ->{'image_name'},
    'stretched.png', 'the next pass uses the stretched upload'
);
ok( !exists $next->{'session'}->{'graph'}->{'nodes'}->{'reference'}
        ->{'image'}->{'width'},
    'stale reference dimensions are removed'
);
ok( ( grep {m{tint dev [\d.]+ -> [\d.]+ deg.*stretched}} @logs ),
    'the exposure decision is logged' );

my $bright = Imager->new( 'xsize' => 10, 'ysize' => 10, 'channels' => 3 );
$bright->box( 'filled' => 1, 'color' => '#dddddd' );
$bright->write( 'file' => "$tmp/outputs/images/bright.png", 'type' => 'png' );
@uploads = ();
$code{'invoke-web.batch.chain_exposure'}->( $chain, 42, 'bright.png' );
is( scalar @uploads, 0, 'a bright enough reference is kept' );
ok( ( grep {m{mean [\d.]+, p99 87 %, kept}} @logs ),
    'keeping the reference is logged' );

$chain->{'exposure'} = 'off';
@uploads             = ();
@advanced            = ();
$code{'invoke-web.batch.chain_exposure'}->( $chain, 43, 'dark.png' );
is( scalar @uploads,  0, 'exposure=off disables upload processing' );
is( scalar @advanced, 1, 'exposure=off advances immediately' );

done_testing();

#,,..,..,,,,.,.,.,,.,,.,,,,.,,,..,.,.,,.,,...,..,,...,...,.,.,..,,.,.,.,.,,,.,
#IEHL6LWTSGL7KGI73FOUL2HQN6ROQYYTPZZGFNPNCDEK3N6XYCRLDFH3SIAZ6EAK3PF2NI4NRZ2ZQ
#\\\|CBASNELBAX5R4OTPLZ2ZWKSIZNVVRI35TD25HNHQROXOFXFURWL \ / AMOS7 \ YOURUM ::
#\[7]L7Q3EHL7UEDK6HFTTUND6DKPHORHLZAW6XUVBSJF3ZMVKGBA7MCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
