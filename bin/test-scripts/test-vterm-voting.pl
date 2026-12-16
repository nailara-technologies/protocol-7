#!/usr/bin/env perl

## tests the sub-bit vote and the 5 of 7 consensus of vterm :  a sum from zero
## inside a layer, equal votes between the layers

use v5.32;
use warnings;
use English;
use FindBin;

use constant { TRUE => 5, FALSE => 0 };

our ( %code, %data );
my $src = "$FindBin::RealBin/../../src";
my ( $passed, $failed ) = ( 0, 0 );

sub ok {
    my ( $good, $name ) = @ARG;
    $good     ? $passed++        : $failed++;
    say $good ? "  ok   : $name" : "  FAIL : $name";
}

sub compile_module {
    my $name = shift;
    open my $fh, '<:encoding(UTF-8)', "$src/$name" or die "$name : $OS_ERROR";
    my $text = do { local $RS = undef; <$fh> };
    close $fh;
    $text =~ s|\n#,[,.].*\z||s;
    $text =~ s|<\[([\w.]+)\]>\s*->|\$code{'$1'}->|g;
    $text =~ s|<\[([\w.]+)\]>|\$code{'$1'}->()|g;
    $text =~ s{<([a-z_0-9]+(?:\.[a-z_0-9]+)+)>}
              {join '', '$data', map {"{'$ARG'}"} split m|\.|, $1}ge;
    $code{$name} = eval "sub { $text }" or die "$name : $EVAL_ERROR";
}

$code{'base.logs'} = sub { };
$code{'base.time'} = sub {time};
compile_module($ARG) for qw| vterm.init_code vterm.cell vterm.subbit
    vterm.subbit.check_threshold vterm.subbit.determine_route
    vterm.consensus vterm.consensus.check_channel
    vterm.consensus.cell_fingerprint vterm.consensus.declaration_value
    vterm.consensus.ghosts vterm.consensus.interference_pattern |;
$code{'vterm.init_code'}->();

sub fresh { return $code{'vterm.cell'}->(qw| create |) }

sub vote {
    my ( $cell, $step, $count, $channel ) = @ARG;
    $code{'vterm.subbit'}->( qw| vote |, $cell, $step, undef, $channel )
        for 1 .. $count;
    return $cell;
}

sub layer {
    my ( $step, $count ) = @ARG;
    my $cell = fresh();
    vote( $cell, $step, $count, $ARG ) for qw| r g b |;
    return $cell;
}

sub layers {
    my ( $n, @how ) = @ARG;
    return map { layer(@how) } 1 .. $n;
}
sub compute { return $code{'vterm.consensus'}->( qw| compute |, 0, 0, @ARG ) }

my %state = $data{'vterm'}{'state'}->%*;

say ': a layer, the sum from zero';
ok( vote( fresh(),  1, 4 )->{state} == $state{'superposition'}, '+4 open' );
ok( vote( fresh(),  1, 5 )->{state} == $state{'declared_set'},  '+5 sets' );
ok( vote( fresh(), -1, 5 )->{state} == $state{'declared_clear'},
    '-5 clears' );
my $mixed = vote( vote( fresh(), 1, 5 ), -1, 2 );
ok( $mixed->{state} == $state{'superposition'}, '5 for, 2 against : open' );
ok( vote( $mixed, 1, 2 )->{state} == $state{'declared_set'},
    '  :.. and decided by further votes' );
my $red = vote( fresh(), 1, 5, 'r' );
vote( $red, 1, 1, 'g' );
ok( $red->{state} == $state{'declared_set'},
    'a vote on green does not undo red'
);
my $cell = fresh();
ok( !$code{'vterm.subbit'}->( qw| vote |, $cell, 100 )
        && $cell->{subbit_r} == 0,
    'one vote is one step'
);
ok( !$code{'vterm.subbit'}->( qw| vote |, $cell, 1, undef, 'x' )
        && $cell->{vote_count} == 0,
    'an unknown channel counts nothing'
);

say ': phase';
my @phase
    = map { vote( $cell, $ARG % 2 ? 1 : -1, 1 )->{alternation} } 1 .. 40;
ok( !( grep { $phase[$ARG] == $phase[ $ARG - 1 ] } 1 .. $#phase ),
    'alternates with every vote, past the window too'
);
ok( $cell->{route}{phase} eq 'even' && $cell->{route}{secret_vote} == 1,
    'zero state after an even count routes positive' );

say ': between the layers';
ok( compute( layers( 5, 1, 5 ), layers( 2, -1, 5 ) )->{state}
        == $state{'declared_set'},
    '5 set, 2 clear : set'
);
my $clear = compute( layers( 5, -1, 5 ), layers( 2, 1, 5 ) );
ok( $clear->{state} == $state{'declared_clear'}
        && "@{ $clear->{fg_rgb} }" eq '0 0 0',
    '5 clear, 2 set : clear'
);
ok( compute( layers( 4, 1, 5 ), layers( 3, -1, 5 ) )->{state}
        == $state{'superposition'},
    '4 to 3 : open'
);
ok( compute( layers( 3, 1, 5 ), layers( 2, -1, 5 ) )->{state}
        == $state{'superposition'},
    '3 set, 2 clear are not five votes'
);
ok( compute( layers( 5, 1, 5 ) )->{state} == $state{'declared_set'},
    'two missing : set' );
my $loud = compute( layers( 5, -1, 5 ), layers( 1, 1, 100 ), layer( 1, 5 ) );
ok( $loud->{state} == $state{'declared_clear'},
    'a layer with a large sum has one vote'
);
my $open = compute( layers( 4, 1, 100 ), layers( 3, -1, 5 ) );
ok( !( grep { $ARG < 0 || $ARG > 255 } @{ $open->{fg_rgb} } ),
    'colours stay in range' );
ok( ref $code{'vterm.consensus'}->(
        qw| check_layer_agreement |,
        layers( 4, 1, 5 ),
        layers( 3, 1, 6 )
    ),
    'sums 5 and 6 are the same declaration'
);
ok( @{ compute( layers( 4, 1, 5 ), layers( 3, -1, 5 ) )->{ghost_trails} }
        == 3,
    'the three dissenting layers are named'
);

say ': stored cells';
my $many = layer( 1, 100 );
vote( $many, 1, 100, 'r' );
$many->{confidence} = 0.8;
my $back = $code{'vterm.cell'}
    ->( qw| unpack |, $code{'vterm.cell'}->( qw| pack |, $many ) );
ok( abs( $back->{confidence} - 0.8 ) < 0.01, 'confidence survives' );
ok( $back->{subbit_r} == 127, 'a large sum does not turn negative' );
ok( $back->{alternation} == $many->{alternation}, 'phase survives' );

printf "\nvterm voting tests : %d passed, %d failed\n", $passed, $failed;
exit( $failed ? 1 : 0 );

#,,,.,.,,,,.,,,,.,,,.,,,.,,,.,,,.,..,,..,,.,,,..,,...,...,.,,,...,...,,,.,.,.,
#BPJBS6BICIYAV7HDJ6ONW7JC4KHJQJA2RE6S7SNNVIPCEVFUONICCFJZEXROSARIEDDIMYSL3VKZW
#\\\|P4A5YFS667TER5FTC52VP4MYC53ILKTA7XTU6YVIE5YR2TDOBMW \ / AMOS7 \ YOURUM ::
#\[7]SB5KLTEVBQX3OAMUOEFO7JVOCIKLJWWL276EA4Z2VHECEXNKZOAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
