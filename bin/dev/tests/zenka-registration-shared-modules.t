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

## the real tree : X-11 gpu alert targets are dynamic, no gap ##
my $x11 = AMOS7::Zenka::Registration::check( 'X-11', { 'root' => $root } );
is( scalar(
        grep {m|^dynamic route-send target : src/X-11\.handler\.read_gpu_|}
            $x11->{'warnings'}->@*
    ),
    2,
    'X-11 gpu targets listed apart in the check'
);
ok( !grep( {m|unresolved route-send|} $x11->{'declaration_errors'}->@* ),
    'X-11 : no unresolved route-send gap' );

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

## sprintf \ concat targets : literal parts resolve, the rest is dynamic ##
put( 'src/foo.built',
          "my \$zenka = qw| bar |;\n<[protocol-7.route-send]>->( { 'command' "
        . "=> sprintf( qw| cube.%s.alpha |, \$zenka ) } "
        . ");\n<[protocol-7.command.send.local]>->( { 'command' => "
        . "'cube.' . 'bar' . '.beta' } "
        . ");\n<[protocol-7.route-send]>->( { 'command' => sprintf "
        . "'%s.gamma', 'bar' } );\n<[protocol-7.route-send]>->( { "
        . "'command' => sprintf( qw| cube.%s.delta |, \$ARG ) } "
        . ");\n<[protocol-7.route-send]>->( { 'command' => \$prefix . "
        . "'.eps' } );\n<[protocol-7.route-send]>->( { 'command' => "
        . "qw| bar.zeta | } );\n" );
my ( $built, undef, undef, $gaps, $runtime )
    = AMOS7::Zenka::Registration::route_declarations( $scratch, 'foo' );
my %built = map { $ARG => 1 } @$built;
ok( $built{$ARG}, "resolved $ARG" )
    for qw| bar.alpha bar.beta bar.gamma bar.zeta channels.react |;
ok( !grep( {m|delta\|eps|} @$built ), 'runtime parts never resolved' );
is( scalar(@$runtime),                     2, 'two dynamic targets' );
is( scalar( grep {m|foo\.built|} @$gaps ), 0, 'dynamic is no gap' );
unlink catfile( $scratch, 'src/foo.built' );

## a lexical set twice is no one-step literal ##
put( 'src/foo.twice',
          "my \$z = 'bar';\n\$z = 'other';\n<[protocol-7.route-send]>->( "
        . "{ 'command' => \$z . '.x' } );\n" );
( $built, undef, undef, undef, $runtime )
    = AMOS7::Zenka::Registration::route_declarations( $scratch, 'foo' );
ok( !grep( {m|\.x$|} @$built ), 'reassigned lexical stays unresolved' );
is( scalar(@$runtime), 1, 'reassigned lexical is dynamic' );
unlink catfile( $scratch, 'src/foo.twice' );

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

#,,..,.,.,,,,,.,,,..,,.,,,..,,..,,...,...,..,,..,,...,...,,..,.,.,,.,,,,,,.,,,
#FYAND6MJCBVAERQQJKEORPLAVELW2GZEPZPK5BHB3LJBBB67NYZUGOY24OWRXH27XO5542SHZ5ZUU
#\\\|JTJUXEJ5S5ITMUJNY3DSMIY2DCWQM5B7CUWMXQK4PXOLMEKC6RI \ / AMOS7 \ YOURUM ::
#\[7]ECV4QLVV5T6O4OF4IJRDEWQJSCVOUO6AIZY3BXVAYQARANLTYKBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
