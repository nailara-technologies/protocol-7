#!/usr/bin/env perl

## views of a mix : place, colours, breaks, and a view that fails ##

use v5.32;
use strict;
use warnings;
use English;
use bytes ();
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
my ( $checks, $failed, $clock, @sent, @timers, @told, @logs )
    = ( 0, 0, 1000 );

sub ok {
    my ( $condition, $label ) = @ARG;
    $checks++;
    $failed++ if not $condition;
    say $condition ? "ok   : $label" : "FAIL : $label";
    return;
}

foreach my $path (
    glob("$main::root_path/src/mix-view.*"),
    glob("$main::root_path/src/plugin.mix-view.*"),
    "$main::root_path/src/base.reply.mode_text"
) {
    my $name = ( File::Spec->splitpath($path) )[2];
    open my $fh, '<:raw', $path or die "cannot read $name : $OS_ERROR";
    my $source = do { local $RS = undef; <$fh> };
    close $fh;
    $source = "my \$call = shift;\n$source" if $name =~ m|\.cmd\.|;
    $code{$name} = eval 'sub { ' . p7_syntax__translate($source) . "\n}"
        or die "$name compile : $EVAL_ERROR";
}
$code{'base.time'} = sub {$clock};
$code{'base.logs'} = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
$code{'base.interval.next'}    = sub {0.17};
$code{'event.add_timer'}       = sub { push @timers, shift; undef };
$code{'protocol-7.route-send'} = sub { push @sent,   shift };
my $status = 'on';
$code{'plugin.mix-view.tmux.tell'} = sub {
    push @told, "@ARG";
    return $status  if "@ARG" =~ m|show-options|;
    return "60\n30" if "@ARG" =~ m|list-clients|;
    return '';
};
$code{'mix-view.init_code'}->();

sub command {
    my ( $name, $args ) = @ARG;
    return $code{"mix-view.cmd.$name"}->( { 'args' => $args } );
}
sub good { return command(@ARG)->{'mode'} ne 'false' }

## a mix of 64 beats, half a second each. from beat 32 on 1 second each. ##
## blue on every beat, the kick is gone from beat 20 to 40               ##
my $text = sprintf
    'return {times={%s},beats=64,kick="%s",quiet="%s",color="%s"}' . "\n",
    '1.000,9.000,17.000,33.000,49.000',
    ( 9 x 20 ) . ( 0 x 20 ) . ( 9 x 24 ),
    ( 0 x 63 ) . '1', 'FF0000000000000000000000' x 64;
my $record = $code{'mix-view.record.read'}->($text);
ok( defined $record && $record->{'beats'} == 64,    'the record is read' );
ok( !defined $code{'mix-view.record.read'}->($ARG), 'refused : no record' )
    foreach '', 'os.exit()', $text =~ s{beats=64}{beats=65}r;

my $beat = sub { $code{'mix-view.record.beat'}->( $record, shift ) };
ok( $beat->(1) == 0 && $beat->(9) == 16 && $beat->(5.25) == 8.5,
    'beat of a place' );
ok( $beat->(25) == 40, '.. where the mix has become slower' );
ok( $beat->(0) == -2 && $beat->(50) == 65, '.. before and after the marks' );

my $cells = $code{'mix-view.record.colors'}->( $record, -2, 2, 4 );
ok( !defined $cells->[0] && "$cells->[1]->@*" eq '0 0 127.5 1',
    'colours : nothing before the mix, blue on the beat'
);
ok( "$cells->[2]->@*" eq '0 0 0 0', '.. and dark between' );
$cells = $code{'mix-view.record.colors'}->( $record, 252, 4, 2 );
ok( $cells->[0][2] < 10 && !defined $cells->[1],
    '.. a silent beat has hardly any light, then the mix is over' );

ok( $code{'mix-view.record.colors'}->( $record, 80, 2, 1 )->[0][3] == 0,
    '.. and no kick in a break' );

my $bass = $code{'mix-view.record.bands'}->($record)->{'bass'};
ok( @{$bass} == 64 && $bass->[0] > 0.99 && $bass->[63] == 0,
    'bass : blue is mostly bass, a silent beat has none'
);
my $mixed = {
    'beats' => 3,
    'quiet' => '000',
    'color' => pack( 'C*',
        ( 255, 64,  13 ) x 4,
        ( 255, 64,  13 ) x 4,
        ( 242, 255, 26 ) x 4 )
};
$mixed->{'bands'} = $code{'mix-view.record.bands'}->($mixed);
$bass = $mixed->{'bands'}{'bass'};
ok( $bass->[1] > 0.99 && $bass->[2] < 0.02, '.. and highs are none' );

my $curve = $code{'mix-view.curve'};
ok( $curve->(0) == 0 && abs( $curve->(1) - 1 ) < 1e-9 && $curve->(7) == 1,
    'curve : nothing stays nothing, full stays full' );
ok( $curve->(0.3) > 0.5 && $curve->(0.9) - $curve->(0.8) < 0.07,
    '.. weak is lifted, strong held back' );

## signals and layers ##
$mixed->{'kick'} = '990';
my $signal = sub { $code{'mix-view.signal'}->( shift, $mixed, shift ) };
ok( $signal->( 'pulse', 0 ) == 1 && $signal->( 'pulse', 0.9 ) < 0.2,
    'signal : the pulse lets go' );
ok( $signal->( 'bass/2', 1.5 ) < $signal->( 'bass/2', 1 )
        && $signal->( 'bass/2', 1.5 ) > $signal->( 'bass/2', 2 ),
    '.. a mean glides'
);
ok( $signal->( 'wave/2', 1 ) > 0.99 && $signal->( 'place', 2 ) == 1,
    '.. wave and place' );
ok( !defined $signal->( 'other', 1 ), '.. no such signal' );

my $shift = sub {
    my ( $beat, @lines ) = @ARG;
    my ($layers) = $code{'mix-view.layers.read'}->(@lines);
    return join ' ',
        map { sprintf '%.3f', $ARG }
        $code{'mix-view.layers.shift'}->( $layers, $mixed, $beat )->@*;
};
my @one
    = ( 'place 0:0,0,0 0.5:10,0.02,0 1:-10,0,0', 'kick 0:0,0,0 1:5,0.01,0' );
ok( $shift->( 0.5, $one[0] ) eq '5.000 0.010 0.000', 'a gradient' );
ok( $shift->( 2, @one ) eq '-10.000 0.000 0.000'
        && $shift->( 1, @one ) eq '15.000 0.030 0.000',
    '.. and a second layer on top'
);
ok( $shift->( 0.5, 'place:press 0:0,0,0 1:10,0,0' ) eq
        sprintf( '%.3f 0.000 0.000', 10 * $code{'mix-view.curve'}->(0.25) ),
    '.. a layer through the compressor'
);
ok( $shift->( 1, 'kick 0:0,0,0 1:900,9,9' ) eq '60.000 0.150 0.040',
    '.. the sum is limited : a text stays readable' );
ok( !defined( ( $code{'mix-view.layers.read'}->($ARG) )[0] ),
    "refused : layer $ARG" )
    foreach 'bass', 'bass 0:1,2,3', 'loud 0:0,0,0 1:0,0,0',
    'bass 0:0,0 1:0,0';

require AMOS7::Desktop::Color;
my $grey  = AMOS7::Desktop::Color::shift_oklch( 'B2B2B2', 0, 0.07, 0, 273 );
my @light = map { AMOS7::Desktop::Color::oklch($ARG)->[0] } 'B2B2B2', $grey;
ok( $grey ne 'B2B2B2' && abs( $light[0] - $light[1] ) < 0.005,
    "grey gets a colour and stays as light as it was [ $grey ]"
);

my $return = sub {
    my $found = $code{'mix-view.record.return'}->( $record, @ARG ) // [];
    return "$found->@*";
};
ok( $return->(0) eq '20 40' && $return->(39.9) eq '20 40',
    'the next break, and the one that is running'
);
ok( $return->(40) eq '' && $return->( 0, 21 ) eq '',
    '.. none left, and a short one is none'
);

## as a player without sound ##
my $name = 'index:psytrance:KAYQQ2Y';
ok( good( 'follow-time', "1000 5 1 0 film.3 $name" ), 'takes a line' );
ok( @sent == 1 && $sent[0]{'command'} eq 'content.index-resolve',
    'asks for the file of the mix' );
my $answer = sub {
    my ( $mode, $reply ) = @ARG;
    my $to = $sent[-1]{'reply'};
    $code{ $to->{'handler'} }->(
        {   'cmd'       => $mode,
            'call_args' => { 'args' => $reply },
            'params'    => $to->{'params'}
        }
    );
};
$answer->( 'TRUE', '/mixes/a.mp3' );
ok( $sent[-1]{'command'} eq 'audio.mix-disc', '.. then for its record' );
$code{'file.slurp'} = sub { return \$text };
$answer->( 'TRUE', '/records/a.disc' );
ok( $data{'mix-view'}{'record'}{'beats'} == 64, '.. and has it' );
ok( !@timers, 'no view is open : nothing runs' );
good( 'follow-time', "1000 5 1 0 film.3 $name" );
ok( @sent == 2, 'the same mix again is not asked for' );

ok( good( 'show', 'tmux' ) && @timers == 1, 'a view opens and it runs' );
my ($line) = grep {m|\@mix-view #\[|} @told;
my @shown = $line =~ m|[fb]g=#(\w{6})|g;
ok( @shown == 120, 'two cells in each of 60 characters' );
ok( hex( substr $shown[60], 4 ) > 240,
    "the present stands in the middle and glows [ $shown[60] ]" );
## it must not compete with the text beside it ##
my @store = @shown[ 0 .. 56, 64 .. 119 ];
my $sum   = 0;
$sum += hex( substr $ARG, 4 ) - 42 foreach @store;
ok( $sum / @store < 9, '.. the store lies just above the ground' );
ok( $shown[62] lt $shown[60] && $shown[64] lt $shown[60],
    '.. what comes is darker' );
ok( hex( substr $shown[58], 4 ) > hex( substr $shown[46], 4 ),
    '.. the past fades out' );
ok( $shown[0] eq '09052A', '.. before the mix there is only the ground' );
my $before = @told;
$code{'mix-view.tick'}->();
ok( @told == $before, 'nothing has moved : nothing is sent' );
$clock += 0.5;
$code{'mix-view.tick'}->();
ok( @told == $before + 1, 'a beat later it has' );

ok( abs( $timers[-1]{'after'} - 0.128 ) < 0.001,
    "woken at the next quarter beat [ $timers[-1]{'after'} ]" );
{
    my $glow = sub {
        my $at = shift;
        @told = ();
        good( 'follow-time', "1000 $at 1 0 film.3 $name" );
        $clock = 1000;
        $data{'mix-view'}{'open'}{'tmux'}{'drawn'} = '';
        $code{'mix-view.tick'}->();
        my @line = $told[-1] =~ m|[fb]g=#(\w{6})|g;
        return hex substr $line[60], 4;
    };
    my ( $on, $less, $off, $break ) = map { $glow->($ARG) } 5.01, 5.14, 5.39,
        12.01;
    ok( $on > 240 && $less < $on && $off < $less && $off > 150,
        "at once, and it lets go softly [ $on $less $off ]"
    );
    ok( $break < $on, ".. less without the kick [ $break ]" );
}
@timers = ();
good( 'follow-time', ":hold: 5 1 0 film.3 $name" );
ok( !@timers, 'held : it rests' );
good( 'follow-time', "1000 5 1 0 film.3 $name" );
ok( @timers == 1, '.. and goes on' );

## a broken view ##
$code{'plugin.mix-view.broken.open'}  = sub { return {} };
$code{'plugin.mix-view.broken.draw'}  = sub { die "no light\n" };
$code{'plugin.mix-view.broken.close'} = sub { };
good( 'show', 'broken' );
ok( !exists $data{'mix-view'}{'open'}{'broken'}
        && exists $data{'mix-view'}{'open'}{'tmux'}
        && $logs[-1] =~ m|no light|,
    'a view that fails is closed, the other one stays'
);
@told = ();
ok( good( 'show', 'tmux off' ) && grep( {m|status on|} @told ),
    'closed : tmux has its line back' );
## the text of the terminals ##
my @wrote;
$code{'base.perlmod.autoload'} = sub { };
$code{'plugin.mix-view.text.terminals'}
    = sub { shift->{'terminals'} = ['x'] };
$code{'plugin.mix-view.text.tell'} = sub { push @wrote, $ARG[1] };
$data{'mix-view'}{'cfg'}{'text'} = {
    'color'       => 'B2B2B2',
    'palette'     => '244:808080 248:1D1A4A*0',
    'rest'        => '0,0.07,0',
    'hue_of_grey' => 273,
    'layer'       => { '1' => 'bass 0:0,0,0 1:0,0.07,0' }
};
ok( good( 'show', 'text' )
        && $wrote[-1]
        =~ m|\A\e\]10;#\w{6}\e\\\e\]4;244;#\w{6}\e\\\e\]4;248;#\w{6}\e\\\z|,
    'text : the usual colour and the greys of the palette'
);
ok( $wrote[-1] =~ m|248;#1D1A4A|, '.. a ground that takes no part' );
{
    my $held = $clock;
    $clock = 9000;
    $code{'mix-view.tick'}->();
    my $grey
        = AMOS7::Desktop::Color::shift_oklch( 'B2B2B2', 0, 0.07, 0, 273 );
    ok( $wrote[-1] =~ m|10;#$grey|,
        '.. the mix is over : its resting colour' );
    $clock = $held;
}
good( 'show', 'text off' );
ok( $wrote[-1] eq "\e]110\e\\\e]104;244\e\\\e]104;" . "248\e\\",
    '.. and its own colour again' );

{
    my $line = delete $data{'mix-view'}{'line'};
    @timers = ();
    good( 'show', 'text' );
    ok( @timers == 1 && $timers[0]{'after'} == 5,
        'nothing is heard : it looks for new terminals now and then' );
    good( 'show', 'text off' );
    $data{'mix-view'}{'line'} = $line;
}
## the strip on the desktop, its window is only noted here ##
my @windows;
$code{'plugin.mix-view.strand.window'} = sub {
    my ( $state, $display ) = @ARG;
    push @windows, $display;
    return 'no display' if $display eq ':9';
    $state->{'window'} = 1;
    return undef;
};
$code{'plugin.mix-view.strand.pump'}  = sub { };
$code{'plugin.mix-view.strand.close'} = sub { };
my $display_is = sub {
    $code{'plugin.mix-view.strand.found'}->(
        {   'params'    => $sent[-1]{'reply'}{'params'},
            'cmd'       => 'TRUE',
            'call_args' => { 'args' => shift }
        }
    );
};
@sent = ();
ok( good( 'show', 'strand' )
        && $sent[-1]{'command'} eq 'X-11.get_display'
        && !@windows,
    'strand : it asks for the display and does not wait'
);
good( 'show', 'strand off' );
$display_is->(':3');
ok( !@windows, '.. closed meanwhile : the answer opens nothing' );
good( 'show', 'strand' );
$display_is->(':9');
ok( !exists $data{'mix-view'}{'open'}{'strand'},
    '.. no window : the view closes' );
ok( good( 'show', 'strand rims' )
        && $data{'mix-view'}{'open'}{'strand'}{'strips'}->@* == 2
        && good( 'show', 'strand bar' )
        && $data{'mix-view'}{'open'}{'strand'}{'strips'}->@* == 1,
    '.. two looks, changed while it is open'
);

foreach my $at ( 0, 50, 70, 100 ) {
    my $shape = $code{'plugin.mix-view.strand.shape'}->( $at, 97 );
    my ( $now, $edges ) = $shape->@{qw| now edges |};
    my $middle = 50 * ( $edges->[$now] + $edges->[ $now + 1 ] );
    ok( abs( $middle - $at ) < 2.1
            && $shape->{'edges'}->@* == $shape->{'count'} + 1
            && !(
            grep { $edges->[$ARG] >= $edges->[ $ARG + 1 ] }
            0 .. $shape->{'count'} - 1
            ),
        ".. the present at $at : " . sprintf '%.1f',
        $middle
    );
}
ok( good( 'show', 'strand rims 0,100' ) && join( ' ',
        map { $ARG->{'shape'}{'now'} }
            $data{'mix-view'}{'open'}{'strand'}{'strips'}->@* ) eq '0 48',
    '.. two lines, two places'
);
ok( !good( 'show', 'strand bar 101' ) && !good( 'show', 'strand off 5' ),
    '.. no such place' );
ok( !good( 'show', 'strand round' ) && !good( 'show', 'text bar' ),
    '.. no such look' );
good( 'show', 'strand off' );

## stargate : a round of 12 beats, the 13th is the first of the next ##
{
    my $round = $code{'plugin.mix-view.stargate.round'};
    my ( $struck, $falls, $near, $blocked ) = map { $round->($ARG) } 24,
        35.01, 35.99, 38;
    ok( $struck->{'mirrors'}[0] == 1 && !defined $struck->{'drop'},
        'stargate : the first beat strikes the first mirror'
    );
    ok( $falls->{'drop'} < 0.05
            && $near->{'drop'} > 0.99
            && $falls->{'speed'} > 10 * $near->{'speed'},
        'stargate : the drop falls in the last beat and is braked'
    );
    ok( !$struck->{'rings'}->@* && scalar $blocked->{'rings'}->@*,
        'stargate : blocked, the beam comes back a beat later'
    );
    ok( !$round->(3)->{'rings'}->@*,
        'stargate : nothing comes back before a drop has fallen' );
    ok( defined $round->( 12.5, 13 )->{'drop'}
            && !defined $round->( 12.5, 12 )->{'drop'},
        'stargate : a round of 13 to compare'
    );
}

$data{'mix-view'}{'cfg'}{'open'} = 'text other';
$code{'mix-view.open_configured'}->();
ok( exists $data{'mix-view'}{'open'}{'text'} && $logs[-1] =~ m|no such view|,
    'views of the configuration open, an unknown one is logged'
);

$status = '2';
ok( !good( 'show', 'tmux' ), 'lines in use by others are not taken' );
ok( !good( 'show', $ARG ),   "refused : show $ARG" )
    foreach 'other', 'tmux on', 'tmux off off';
ok( !good( 'follow-time', $ARG ), "refused : $ARG" )
    foreach 'x 1', '1000', '1000 5 1 0 a /etc/passwd', '1000 5 9';

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,.,,,,.,.,,,.,.,.,.,,,,,.,,,.,.,..,,.,,,,,.,..,,...,...,...,.,.,,,,,,,,,,..,
#IXNNNRQBKIH6URY7AO6AYUPF7KNV4M6L2GHY7LEITBBIG7BJZO4ZHVGSIVM7U5TRLEY7DEZQIKX5E
#\\\|LAYC7PXI7AL4M7MXC5GD3UUQE6SCLM3KLGLOOVRIX4QUIPYC62Q \ / AMOS7 \ YOURUM ::
#\[7]TURATULDIMUSLPFJRVIDWDUTYQAFZZQHVA6J2RKOUWRRSQJE5EBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
