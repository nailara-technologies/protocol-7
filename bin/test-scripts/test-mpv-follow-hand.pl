#!/usr/bin/env perl

## a player on a line of time is moved by hand : the line has to go with it ##
## a stand-in player answers in the order the real one does                 ##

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
    qw| mpv.follow.correct mpv.cmd.follow-time mpv.follow.report
    mpv.follow.moving mpv.follow.landing mpv.follow.handler.landed
    mpv.follow.handler.tick mpv.follow.handler.position
    mpv.follow.handler.no_position mpv.handler.event.seek
    mpv.handler.event.start-file mpv.handler.event.playback-restart
    mpv.handler.event.property-change.pause |
) {
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open my $fh, '<:raw', $path or die "cannot read $name : $OS_ERROR";
    my $source = do { local $RS = undef; <$fh> };
    close $fh;
    $source = "my \$call = shift;\n$source" if $name =~ m|\.cmd\.|;
    $code{$name} = eval 'sub { ' . p7_syntax__translate($source) . "\n}"
        or die "$name compile : $EVAL_ERROR";
}

## time, timers and a player ##
my $clock = 1000;
my ( @timers, @queue, @reports, @jumps );
my %player = ( 'place' => 0, 'speed' => 1, 'pause' => FALSE );

sub Timer::cancel    { return shift->{'off'} = 1 }
sub Timer::is_active { return !shift->{'off'} }

$code{'base.time'}          = sub {$clock};
$code{'base.logs'}          = sub { };
$code{'base.interval.next'} = sub {
    return shift->{'type'} eq 'mpv-follow-land' ? 0.17 : 0.1;
};
$code{'event.add_timer'} = sub {
    my $timer = bless { shift->%* }, 'Timer';
    $timer->{'at'} = $clock + $timer->{'after'};
    push @timers, $timer;
    return $timer;
};
$code{'protocol-7.route-send'}
    = sub { push @reports, shift->{'call_args'}{'args'} };

sub event {
    my @event = @ARG;
    push @queue, sub { $code{ $event[0] }->( $event[1] ) }
}

sub jump {
    my $place = shift;
    $player{'place'} = $place < 0 ? 0 : $place;
    event('mpv.handler.event.seek');
    event('mpv.handler.event.playback-restart');
}

sub pausing {
    my $paused = shift;
    return if $player{'pause'} == $paused;
    $player{'pause'} = $paused;
    event( 'mpv.handler.event.property-change.pause', { 'data' => $paused } );
}
$code{'mpv.send_command'} = sub {
    my ( $command, $name, $value ) = @ARG;
    if ( $command eq 'get_property' ) {
        my $reply = pop $data{'mpv'}{'command'}{'reply'}->@*;
        push @queue, sub {
            $code{ $reply->{'handler'} }->( $player{'place'} );
            $code{ $reply->{'callback'} }->('success');
        };
    } elsif ( $command eq 'seek' ) {
        push @jumps, $name;
        jump($name);
    } elsif ( $name eq 'pause' ) {
        pausing( $value eq 'yes' ? TRUE : FALSE );
    } elsif ( $name eq 'speed' ) {
        $player{'speed'} = $value;
    }
};

sub run {
    my $until = $clock + shift;
    while ( $clock < $until ) {
        ( shift @queue )->() while @queue;
        foreach my $timer ( grep { !$ARG->{'off'} and $ARG->{'at'} <= $clock }
            @timers ) {
            $timer->{'off'} = 1;
            $code{ $timer->{'handler'} }->($timer);
        }
        @timers = grep { !$ARG->{'off'} } @timers;
        $clock += 0.01;
        $player{'place'} += 0.01 * $player{'speed'} if !$player{'pause'};
    }
    return;
}
sub follow { return $code{'mpv.cmd.follow-time'}->( { 'args' => shift } ) }
sub line   { return $data{'mpv'}{'follow'}{'line'} }

sub place {
    return line()->{'from'} if line()->{'held'};
    return line()->{'from'}
        + line()->{'rate'} * ( $clock - line()->{'since'} );
}
sub near { return abs( $ARG[0] - $ARG[1] ) < ( $ARG[2] // 0.03 ) }

foreach my $delay ( 0, 0.2 ) {
    my $with = $delay ? ' [ with a delay ]' : '';
    ( @reports, @jumps, @queue, @timers ) = ();
    delete $data{'mpv'}{'follow'};
    %player = ( 'place' => 0, 'speed' => 1, 'pause' => FALSE );

    ok( follow("$clock 100 1 $delay decks")->{'mode'} eq 'true',
        "follows a line$with" );
    run(8);
    ok( near( $player{'place'}, 108 + $delay ), '.. and is there' );
    ok( @jumps && !@reports, '.. its own jumps are no news' );

    @jumps = ();
    jump( $player{'place'} + 60 );
    run(3);
    ok( !@jumps,                                "a jump by hand stays$with" );
    ok( near( $player{'place'}, 171 + $delay ), '.. where it went' );
    ok( near( place(), $player{'place'} ),      '.. the line went with it' );
    ok( @reports == 1,                          '.. told once' );
    my ( $group, $since, $from, $rate ) = split ' ', $reports[0];
    ok( $group eq 'decks' && $rate == 1, '.. to its group' );
    ok( near( $from + $clock - $since, 171 ),
        '.. as the line of all, without the delay'
    );

    @reports = ();
    foreach ( 1 .. 20 ) { jump( $player{'place'} + 5 ); run(0.05) }
    run(2);
    ok( @reports == 1 && !@jumps, "a key held down is one report$with" );
    ok( near( place(), $player{'place'} ), '.. and the last place counts' );

    @reports = ();
    my $held = $player{'place'};
    pausing(TRUE);
    run(3);
    ok( $player{'pause'} && !@jumps, "a pause by hand stays$with" );
    ok( @reports == 1    && $reports[0] =~ m|^decks :hold: |, '.. is told' );
    ok( near( ( split ' ', $reports[0] )[2], $held - $delay ),
        '.. with its place' );
    jump( $held + 30 );
    run(1);
    ok( @reports == 2
            && near( ( split ' ', $reports[1] )[2], $held + 30 - $delay ),
        '.. a jump while it is held too'
    );
    @reports = ();
    pausing(FALSE);
    run(3);
    ok( !line()->{'held'} && !@jumps, "and on again$with" );
    ok( @reports == 1 && near( place(), $player{'place'} ),
        '.. from where it was' );

    ## what the group says is no wish of a hand ##
    @reports = ();
    follow(":hold: 50 1 $delay decks");
    run(1);
    ok( $player{'pause'} && near( $player{'place'}, 50 + $delay ),
        "held by the group$with" );
    ok( follow('')->{'data'} =~ m|^held at|, '.. and says so' );
    follow("$clock 50 1 $delay decks");
    run(5);
    ok( !$player{'pause'} && near( $player{'place'}, 55 + $delay ),
        '.. and released' );
    ok( !@reports, '.. without an echo' );
}

## alone, without a group ##
( @reports, @jumps ) = ();
follow("$clock 100");
run(5);
@jumps = ();
jump(300);
run(3);
ok( !@jumps && near( $player{'place'}, 303 ), 'alone : the jump stays too' );
ok( !@reports,                                '.. and nobody is told' );

## the jump of a file that loads is none of a hand ##
event('mpv.handler.event.start-file');
jump(0);
run(5);
ok( near( $player{'place'}, place() ) && place() > 300,
    'a file that loads goes to the line, not the line to it'
);

ok( follow(':hold: x')->{'mode'} eq 'false',        'no place : refused' );
ok( follow('1 2 1 0 a;b')->{'mode'} eq 'false',     'odd group : refused' );
ok( follow('1 2 1 0 decks 7')->{'mode'} eq 'false', 'too much : refused' );

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,.,,,,,,,,.,.,.,,..,,..,,,,,...,.,,,...,,..,..,,...,...,.,,,..,,,..,.,.,...,
#HRY7TUYP3AH7CNIVNBT5KC5X3YHP3CIS352HYD4OGWEJFATHI6SG367L2L5NK7HVZJ7J6QHA5VACE
#\\\|NWKQ5X5RCTFQKIDSSIJ2Z7QLEWOWSA5SUZTPEOUKLJLCKP3OOMY \ / AMOS7 \ YOURUM ::
#\[7]SKAWY3YK2DDW6342GXO2CB2PQKXCY5AHF4SLR6OPV5O3AUIO36BQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
