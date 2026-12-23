#!/usr/bin/env perl

## zenka-register counts sends of shared modules a zenka loads and maps ##
## cube.<cmd> to the bare grant the cube checks                         ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Path            qw| make_path |;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;
use Test::More;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Zenka::Registration ();

## the real tree : the four zenki loading channels.client.* ##
foreach my $name (qw| notify tts ticker settings |) {
    my ($outgoing)
        = AMOS7::Zenka::Registration::route_declarations( $root, $name );
    my %have = map { $ARG => 1 } @$outgoing;
    ok( $have{'subscribe-presence'},      "$name sends subscribe-presence" );
    ok( $have{'channels.publish'},        "$name sends channels.publish" );
    ok( !grep( {m|^cube\.|} @$outgoing ), "$name : no cube. prefix kept" );
}

## a scratch tree : -add-cmd with a bare cube command ##
my $scratch = tempdir( CLEANUP => 1 );
make_path( catfile( $scratch, qw| cfg zenki |, $ARG ) ) for qw| foo cube |;
make_path( catfile( $scratch, 'src' ) );

sub put {
    my ( $path, $text ) = @ARG;
    open my $fh, '>:encoding(UTF-8)', catfile( $scratch, $path ) or die $!;
    print {$fh} $text;
    close $fh;
}
put( 'cfg/zenki/foo/zenka.v7',
    "access.cmd.usr.cube = heart\nmodules.load = foo shared.x\n" );
put( 'cfg/zenki/cube/access.zenki', "access.cmd.usr.foo = bar.baz\n" );
put( 'cfg/zenki/cube/auth.zenki',   "auth.setup.usr.foo = :zenka:\n" );
put( 'src/shared.x.send',
          "<[protocol-7.route-send]>->( { 'command' "
        . "=> qw| cube.channels.react | } );\n" );
put( 'src/foo.main', "1;\n" );

my ($outgoing)
    = AMOS7::Zenka::Registration::route_declarations( $scratch, 'foo' );
is_deeply( $outgoing, ['channels.react'],
    'shared module without a cfg dir counts for its loader' );

foreach my $entry (qw| subscribe-presence cube.channels.ack |) {
    my $plan = eval {
        AMOS7::Zenka::Registration::register( 'foo',
            { 'root' => $scratch, 'add_cmd' => [$entry] } );
    };
    ok( $plan, "-add-cmd $entry accepted" ) or diag $EVAL_ERROR;
}
open my $fh, '<', catfile( $scratch, 'cfg/zenki/cube/access.zenki' ) or die;
my $text = do { local $RS = undef; <$fh> };
like( $text, qr/\bsubscribe-presence\b/,    'bare cube command written' );
like( $text, qr/(?<![.\w])channels\.ack\b/, 'cube. stripped on -add-cmd' );
unlike( $text, qr/cube\./, 'no cube. grant' );
ok( !eval {
        AMOS7::Zenka::Registration::register( 'foo',
            { 'root' => $scratch, 'add_cmd' => ['bad*'] } );
    },
    'wildcards still refused'
);

done_testing();

#,,,,,,,,,,.,,,,,,,,,,,,.,,.,,.,,,,,,,,,,,...,..,,...,...,.,,,,,.,,.,,,..,...,
#YD6WEBJJ4YOXZJHW2B5IAPK6RB5WVAGIZ7NS3GZI7FY3UHY32FI3WK66E37YXTAZ6PIDN6CF36RPI
#\\\|AKW4N2G6ASKDN4BS2V3JFCFYV4OESZ4CSBL67ZH7WZMCWYK5OA6 \ / AMOS7 \ YOURUM ::
#\[7]UWH57LNUFAIHFTGZ2TSMNUXHNGPGNZYM56ZQRTUHTF6AJFDIK6DQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
