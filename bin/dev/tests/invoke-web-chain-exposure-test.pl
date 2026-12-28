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
    |;
$data{'invoke-web.root'} = $tmp;

my $dark = Imager->new( 'xsize' => 100, 'ysize' => 20, 'channels' => 3 );
foreach my $y ( 0 .. 19 ) {
    my @row = map { Imager::Color->new( $ARG, $ARG, $ARG ) } 0 .. 99;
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
my $analysis = $code{'image.analyze.file'}->( $uploads[0][0] );
my $hist     = $analysis->{'luma'}->{'histogram'};
my $seen     = 0;
my $p99      = 0;
my $count    = $analysis->{'width'} * $analysis->{'height'};

foreach my $level ( 0 .. 255 ) {
    $seen += $hist->[$level] // 0;
    if ( $seen >= $count * 0.99 ) { $p99 = $level; last }
}
cmp_ok( $p99, '>=', 234, 'the transformed p99 reaches about 92 percent' );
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
ok( ( grep {m{p99 \d+ %, stretched}} @logs ),
    'the exposure decision is logged'
);

my $bright = Imager->new( 'xsize' => 10, 'ysize' => 10, 'channels' => 3 );
$bright->box( 'filled' => 1, 'color' => '#dddddd' );
$bright->write( 'file' => "$tmp/outputs/images/bright.png", 'type' => 'png' );
@uploads = ();
$code{'invoke-web.batch.chain_exposure'}->( $chain, 42, 'bright.png' );
is( scalar @uploads, 0, 'a bright enough reference is kept' );
ok( ( grep {m{p99 87 %, kept}} @logs ), 'keeping the reference is logged' );

$chain->{'exposure'} = 'off';
@uploads             = ();
@advanced            = ();
$code{'invoke-web.batch.chain_exposure'}->( $chain, 43, 'dark.png' );
is( scalar @uploads,  0, 'exposure=off disables upload processing' );
is( scalar @advanced, 1, 'exposure=off advances immediately' );

done_testing();

#,,,,,,.,,,,.,.,,,,,,,,.,,,,.,,..,,.,,...,,.,,..,,...,...,,.,,,..,,,.,,,.,,..,
#3YJJTSWTATKITD6Q6HCR53T25PW4TI56EC3TZ3U5VF4SDWHJNQLTO2JLXYZFJ6ELXLVZVIGCTXOJC
#\\\|YXSYI23F3NTN2DMC4CCLRWR4UQJCFOGT6HU4XHNPB3UIIYAD2RA \ / AMOS7 \ YOURUM ::
#\[7]BURTW6KOC6A5552T7WHWQGYCEA6TPDKYF2QPQUKYR3VVP7PWG4CI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
