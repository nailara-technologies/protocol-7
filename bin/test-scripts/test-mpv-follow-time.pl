#!/usr/bin/env perl

## players on a line of time, simulated : late start, a card that runs off, ##
## rough positions. the speed has to bring them there and keep them         ##

use v5.32;
use strict;
use warnings;
use English;
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;

BEGIN {
    my $root
        = abs_path(
        File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir )
        );
    $main::root_path = $root;
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use constant { TRUE => 5, FALSE => 0 };

our ( %data, %code, $call );
my ( $checks, $failed ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @ARG;
    $checks++;
    $failed++ if not $condition;
    say $condition ? "ok   : $label" : "FAIL : $label";
    return;
}

foreach my $name (
    qw| mpv.follow.correct mpv.cmd.follow-time
    mpv.follow.handler.position mpv.follow.handler.no_position |
) {
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open my $fh, '<:raw', $path or die "cannot read $name : $OS_ERROR";
    my $source = do { local $RS = undef; <$fh> };
    close $fh;
    $source = "my \$call = shift;\n$source" if $name =~ m|\.cmd\.|;
    $code{$name} = eval 'sub { ' . p7_syntax__translate($source) . "\n}"
        or die "$name compile : $EVAL_ERROR";
}

## play one player for some seconds, returns the errors in ms [ real ones ] ##
sub play {
    my (%set) = @ARG;
    my $line = { 'since' => 1000, 'from' => 20, 'rate' => $set{'rate'} // 1 };
    my $state = { 'lead' => $set{'lead'} };
    my ( $place, $speed, $now, $jumps, $fastest )
        = ( $set{'place'}, 1, 1000, 0, 0 );
    my @errors;
    while ( $now < 1000 + $set{'seconds'} ) {
        my $seen = $place + ( rand() - 0.5 ) * 2 * ( $set{'rough'} // 0 );
        my $next
            = $code{'mpv.follow.correct'}->( $line, $state, $seen, $now );
        my $still = 0;
        if ( defined $next->{'seek'} ) {
            $jumps++;
            $place = $next->{'seek'};
            $still = $set{'seek_time'} // 0;
        }
        $speed = $next->{'speed'} if defined $next->{'speed'};
        my $off = abs( $speed / $line->{'rate'} - 1 );
        $fastest = $off if $off > $fastest;
        my $pass = 0.2;
        $now   += $still + $pass;
        $place += $pass * $speed * ( $set{'card'} // 1 );
        push @errors,
            1000 * ( $place - 20 - $line->{'rate'} * ( $now - 1000 ) );
    }
    return ( \@errors, $jumps, $fastest );
}

sub worst {
    my ( $errors, $last ) = @ARG;
    my $worst = 0;
    foreach my $error ( $errors->@[ -$last .. -1 ] ) {
        $worst = abs $error if abs $error > $worst;
    }
    return $worst;
}

## the worst of ten seconds before a moment ##
sub until_second {
    my ( $errors, $second ) = @ARG;
    return worst( [ $errors->@[ 0 .. $second * 5 - 1 ] ], 50 );
}

srand 13;
foreach my $case (
    [ 'a bit early',        'place' => 20.3, 'jumps'  => 1 ],
    [ 'a bit late',         'place' => 19.7, 'jumps'  => 1 ],
    [ 'far away',           'place' => 0, 'seek_time' => 0.25, 'jumps' => 2 ],
    [ 'a card running off', 'place' => 20.1, 'card'   => 1.0005 ],
    [ 'a faster line',      'place' => 20.1, 'rate'   => 1.0333 ]
) {
    my ( $name,   %set ) = $case->@*;
    my ( $errors, $jumps, $fastest ) = play( %set, 'seconds' => 100 );
    my ( $soon,   $later )
        = map { until_second( $errors, $ARG ) } ( 30, 90 );
    ok( $soon < 5 && $later < 0.5,
        sprintf '%s : %.2f ms after 20 s, %.2f ms after 80 s',
        $name, $soon, $later
    );
    ok( $jumps == ( $set{'jumps'} // 0 ),
        sprintf '.. with %d jumps', $jumps );
    ok( $fastest < 0.0201,
        sprintf '.. speed off by %.2f %% at most',
        100 * $fastest
    );
}

## learned wrong once : it must not jump past the line for ever ##
{
    my ( $errors, $jumps )
        = play( 'place' => 0, 'lead' => 2, 'seconds' => 100 );
    ok( $jumps <= 3, "a wrong lead is given up : $jumps jumps" );
    ok( until_second( $errors, 90 ) < 0.5, '.. and the line is reached' );
}

foreach my $case ( [ 16, 5 ], [ 50, 12 ] ) {
    my ( $rough, $most ) = $case->@*;
    my ($errors) = play(
        'place'   => 20.05,
        'seconds' => 100,
        'rough'   => $rough / 1000
    );
    ok( until_second( $errors, 90 ) < $most,
        sprintf 'positions rough by %d ms, kept within %.1f ms',
        $rough, until_second( $errors, 90 )
    );
}

## the command ##
my @sent;
$code{'mpv.send_command'}        = sub { push @sent, join ' ', @ARG };
$code{'mpv.follow.handler.tick'} = sub { };

sub command {
    return $code{'mpv.cmd.follow-time'}->( { 'args' => $ARG[0] } );
}
ok( command('')->{'mode'} eq 'false',   'no line at first' );
ok( command($ARG)->{'mode'} eq 'false', "refused : '$ARG'" )
    for '1000', 'a 20', '1000 20 9', '1000 20 1 8', '1000 20 1 0 1',
    ':stop:';
ok( command('1000 20 1 0.04')->{'mode'} eq 'true', 'a line is taken' );
ok( abs( $data{'mpv'}{'follow'}{'line'}{'since'} - 999.96 ) < 1e-6,
    'an output that shows late starts earlier' );
ok( command('')->{'mode'} eq 'true', 'it tells what it follows' );
ok( command('')->{'data'} =~ m|nothing is playing|,
    '.. and says so when nothing plays' );
$data{'mpv'}{'follow'}{'state'}{'error'} = 0.0123;
ok( command('')->{'data'} =~ m|-12\.3 ms|, '.. else how far it is off' );
@sent = ();
ok( command(':stop:')->{'mode'} eq 'true', 'stopped' );
ok( "@sent" =~ m|speed 1\b|, '.. at the plain speed of the line' );

## an answer : the handler gets the value, the callback the result, always ##
my $clock = 1000;
$code{'base.time'}     = sub { $clock += 0.001 };
$code{'base.logs'}     = sub { };
$data{'mpv'}{'follow'} = {
    'line'  => { 'since' => 1000, 'from' => 20, 'rate' => 1 },
    'state' => {}
};
my $follow = $data{'mpv'}{'follow'};
@sent = ();

foreach my $turn ( 1 .. 5 ) {
    $follow->{'asked'} = $clock;
    $code{'mpv.follow.handler.position'}->( 20 + $clock - 1000 );
    $code{'mpv.follow.handler.no_position'}->('success');
}
ok( defined $follow->{'state'}{'error'}, 'an answer is remembered' );
ok( !$follow->{'state'}{'silent'},       '.. and the sound asked again' );
my $missing = sub {
    $code{'mpv.follow.handler.no_position'}->('property unavailable');
};
my $hears = sub {
    $follow->{'asked'} = $clock;
    $code{'mpv.follow.handler.position'}->( 20 + $clock - 1000 );
};
$missing->();
ok( $follow->{'state'}{'silent'}, 'without sound the picture is asked' );
ok( defined $follow->{'state'}{'error'}, '.. and nothing forgotten yet' );
$hears->() for 1 .. 12;
ok( $follow->{'state'}{'silent'}, '.. for a while' );
$hears->();
ok( !$follow->{'state'}{'silent'}, '.. then it looks for the sound again' );
$missing->();
$hears->();
ok( defined $follow->{'state'}{'error'}, 'a film without sound goes on' );
$missing->() for 1 .. 2;
ok( !defined $follow->{'state'}{'error'}, 'neither : nothing is playing' );

## the line names what is to be played ##
{
    my @told;
    my $clock = 2000;
    local $code{'base.time'}               = sub {$clock};
    local $code{'mpv.send_command'}        = sub { push @told, "@ARG" };
    local $code{'mpv.follow.handler.tick'} = sub { };
    my $line = sub {
        @told = ();
        my $reply = $code{'mpv.cmd.follow-time'}->( { 'args' => shift } );
        return $reply->{'mode'} ne 'false';
    };
    my $loads = sub {
        scalar grep {m|^loadfile|} @told;
    };
    my $name = 'index:psytrance:KAYQQ2Y';
    $data{'mpv'} = { 'follow' => {} };
    ok( $line->(":hold: 0 1 0 film.1 $name") && $loads->() == 1,
        'a name in the line is loaded' );
    ok( !grep( {m|^seek|} @told ), '.. without a jump in the old file' );
    $clock += 3;
    ok( $line->("2003 0 1 0 film.1 $name") && $loads->() == 0,
        '.. once, also while it still loads' );
    $data{'mpv'}{'current'}{'path'} = $name;
    $clock += 60;
    ok( $line->("2003 90 1 0 film.1 $name") && $loads->() == 0,
        '.. and not again while it plays' );
    delete $data{'mpv'}{'current'}{'path'};
    ok( $line->("2003 5 1 0 film.1 $name") && $loads->() == 1,
        'it had ended : loaded again' );
    ok( !$line->("2003 5 1 0 film.1 $ARG") && !@told, "refused : $ARG" )
        foreach '/etc/passwd', 'https://x.example/a', 'index:KAYQQ2Y',
        "$name extra";
}

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,,,,.,,,.,,,..,,.,.,,..,.,.,..,,.,.,..,,.,,,..,,...,...,,.,,.,.,,,,,.,.,..,,
#K3LXML4NPESD4SYCPZKEP3P32RQRH4BHGP5NBMW67YR7CYTLB5VJGYYZSHTY7SZ5NGIQ7KK2VW52U
#\\\|4IR2ROHIFUWGFNZOERDFO4UPGSEW53BM4D3QN6MPBMNFFTUIF3I \ / AMOS7 \ YOURUM ::
#\[7]DYFFNQ6NTHELYAER45YNV7HGXH7ZKCQWXOHAESHEGKESHF4K3KDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
