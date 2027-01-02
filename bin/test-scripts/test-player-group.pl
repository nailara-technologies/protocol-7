#!/usr/bin/env perl

## groups of players on a line of time : who is told what, and when not ##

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

our ( %data, %code );
my ( $checks, $failed, $clock, @sent ) = ( 0, 0, 1000 );

sub ok {
    my ( $condition, $label ) = @ARG;
    $checks++;
    $failed++ if not $condition;
    say $condition ? "ok   : $label" : "FAIL : $label";
    return;
}

foreach my $path ( glob "$main::root_path/src/player-group.*" ) {
    my $name = ( File::Spec->splitpath($path) )[2];
    open my $fh, '<:raw', $path or die "cannot read $name : $OS_ERROR";
    my $source = do { local $RS = undef; <$fh> };
    close $fh;
    $source = "my \$call = shift;\n$source" if $name =~ m|\.cmd\.|;
    $code{$name} = eval 'sub { ' . p7_syntax__translate($source) . "\n}"
        or die "$name compile : $EVAL_ERROR";
}
$code{'base.time'}             = sub {$clock};
$code{'base.logs'}             = sub { };
$code{'protocol-7.route-send'} = sub { push @sent, shift };
$code{'base.interval.next'}    = sub {2.7};
my ( @timers, $cancelled );
$code{'event.add_timer'} = sub {
    push @timers, shift;
    return bless {}, qw| Test::Timer |;
};
{

    package Test::Timer;
    sub is_active {1}
    sub cancel    { $cancelled++ }
}
$code{'player-group.init_code'}->();

sub command {
    my ( $name, $args ) = @ARG;
    @sent = ();
    return $code{"player-group.cmd.$name"}->( { 'args' => $args } );
}
sub good { return command(@ARG)->{'mode'} ne 'false' }

## what a player was told : since, from, rate, delay, who ##
sub told {
    my $target = shift;
    my ($message)
        = grep { $ARG->{'command'} eq "$target.follow-time" } @sent;
    return if not defined $message;
    return split ' ', $message->{'call_args'}{'args'};
}
my ( $sound, $disc ) = ( 'mpv[audio-1]', 'mpv[disc]' );

ok( !good('show'),                         'nothing there yet' );
ok( !good( 'play', 'film' ),               '.. and no group to play' );
ok( good( 'add', "film $sound" ),          'the sound comes in' );
ok( good( 'add', "film $disc 0.05 0.12" ), '.. and the picture' );
ok( !@sent,                                '.. no line yet, nobody is told' );
ok( good( 'play', 'film 600' ),            'playing' );
ok( @sent == 2,                            '.. both are told' );
ok( join( ' ', told($sound) ) eq '1000.000000 600.000000 1 0 film.1',
    '.. the sound in its own time' );
ok( join( ' ', told($disc) ) eq '1000.120000 600.000000 1 0.05 film.2',
    '.. the picture by its clock and with its delay' );

$clock = 1010;
ok( good( 'moved', 'film.2 1010.12 700 1' ),  'a hand on the picture' );
ok( @sent == 1 && ( told($sound) )[1] == 700, '.. the sound follows' );
ok( abs( ( told($sound) )[0] - 1010 ) < 1e-6, '.. at the same moment' );
ok( !told($disc),                             '.. the picture gets no echo' );

$clock = 1020;
good( 'moved', 'film.1 :hold: 710 1' );
ok( ( told($disc) )[0] eq ':hold:' && ( told($disc) )[1] == 710,
    'a pause on the sound holds the picture' );
$clock = 1050;
ok( command( 'show', 'film' )->{'data'} =~ m|held at 710\.00|,
    '.. and stays there' );
good( 'seek', 'film +5' );
ok( ( told($sound) )[0] eq ':hold:' && ( told($disc) )[1] == 715,
    'a jump while held' );
good( 'play', 'film' );
ok( @sent == 2 && ( told($sound) )[0] == 1050 && ( told($sound) )[1] == 715,
    'on again from there' );
good( 'play', 'film' );
ok( @sent == 2 && ( told($sound) )[0] == 1050 && ( told($sound) )[1] == 715,
    'playing already : the same line again, for a restarted player'
);
$clock = 1060;
good( 'seek', 'film -30' );
ok( ( told($disc) )[1] == 695, 'back by a distance' );
good( 'seek', 'film -9000' );
ok( ( told($disc) )[1] == 0, '.. never before the start' );
good( 'hold', 'film' );
ok( @sent == 2, 'hold reaches both' );
good( 'play', 'film 100' );

good( 'add', 'film mpv[wall]' );
ok( @sent == 1 && ( told('mpv[wall]') )[4] eq 'film.3',
    'who comes later gets the running line'
);
good( 'add', "film $disc 0.08 0.12" );
ok( @sent == 1
        && ( told($disc) )[4] eq 'film.2'
        && ( told($disc) )[3] == 0.08,
    'a new delay, the same player'
);
good( 'drop', 'film mpv[wall]' );
ok( @sent == 1 && ( told('mpv[wall]') )[0] eq ':stop:', 'one leaves' );

## separate : a deck is moved, the other one plays on ##
ok( good( 'mode', 'film separate' ) && !@sent,
    'separate : nothing is to be heard of it'
);
$clock = 1070;
good( 'moved', 'film.2 1070.12 500 1.01' );
ok( !@sent, '.. a hand on one leaves the other alone' );
my $shown = command( 'show', 'film' )->{'data'};
ok( $shown =~ m|runs at 110\.00 s| && $shown =~ m|runs at 500\.00 s|,
    '.. both have their place' );
good( 'hold', 'film' );
ok( @sent == 2 && ( told($sound) )[1] == 110 && ( told($disc) )[1] == 500,
    '.. held each at its own' );
good( 'mode', 'film together' );
ok( @sent == 2 && ( told($disc) )[1] == 110, 'together : the first leads' );

## a mix by its name : all load it, then all begin ##
my $mix = 'index:psytrance:KAYQQ2Y';
$clock = 1100;
ok( good( 'play', "film $mix" ) && @sent == 2 && @timers == 1,
    'a mix by its name : both are told, nobody begins yet'
);
ok( join( ' ', ( told($disc) )[ 0, 1, 5 ] ) eq ":hold: 0.000000 $mix",
    '.. held at its start' );
$clock = 1103;
@sent  = ();
my $fired = sub {
    my $data  = shift->{'data'};
    my $event = bless {}, qw| Test::Event |;
    {
        no warnings;
        *Test::Event::w    = sub {$event};
        *Test::Event::data = sub {$data};
    }
    $code{'player-group.handler.begin'}->($event);
};
$fired->( $timers[0] );
ok( join( ' ', ( told($sound) )[ 0, 1, 5 ] ) eq "1103.000000 0.000000 $mix",
    '.. then all begin' );
good( 'seek', 'film 90' );
ok( ( told($sound) )[5] eq $mix, '.. every later line names it too' );
ok( command( 'show', 'film' )->{'data'} =~ m|$mix|, '.. and it is shown' );
good( 'play', "film $mix" );
$cancelled = 0;
good( 'hold', 'film' );
ok( $cancelled == 1,              'held while it loads : it does not begin' );
ok( !good( 'play', "film $ARG" ), "refused : play $ARG" )
    foreach '/etc/passwd', 'https://x.example/a', 'index:a', 'index:a:b c';

## refusals ##
$code{'player-group.handler.told'}->(
    {   'cmd'       => 'FALSE',
        'call_args' => { 'args' => 'not there' },
        'params'    => { 'name' => 'film', 'number' => 2 }
    }
);
ok( command( 'show', '' )->{'data'} =~ m|not there|, 'trouble is shown' );
ok( !good( 'moved', $ARG ),                          "refused : $ARG" )
    foreach 'film.9 1 1 1', 'film 1 1 1', 'film.1 x 1 1', 'film.1 1 1 99',
    'other.1 1 1 1', 'film.1 1 1 1 1';
ok( !good( 'add', $ARG ), "refused : $ARG" )
    foreach 'film', 'Film mpv', 'film mpv[a b]', 'film a;b', 'film mpv x';
ok( !good( 'seek', "film $ARG" ), "refused : seek $ARG" )
    foreach '', 'x', '--5';
good( 'drop', 'film' );
ok( @sent == 2 && !good('show'), 'all leave, the group is gone' );

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,..,.,.,,,,,.,,,,,,,,,.,,.,,,,.,,..,...,,..,..,,...,...,.,,,,,.,...,..,,,,,,
#VW7XUFK6V5WWWNNSOGLKCF56KGNWXRUHVVWKSDIPJ7T7NH7V3X3LL5COH3E5HZ3SCG3H5KZBNLGDG
#\\\|7ZTPWOINLJTW2LE4VE3HW2UL2RJZ5UN5CQU3REEU7IOGPP7I5MX \ / AMOS7 \ YOURUM ::
#\[7]NNM3BBDJFYODFC45CGYTA5SRBFAUMEONT32DU7QGK3FBWOHB3YDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
