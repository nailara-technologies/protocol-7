#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## call zenka : real modules with stand-ins for mpv and timer watchers ##

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = abs_path("$RealBin/../..");
my $dir  = tempdir( CLEANUP => 1 );

our ( %code, %data, $call );

sub translate_code {
    my $source = shift;
    $source =~ s{<\[\$([A-Za-z_]\w*)\]>(?=\s*->)}{chr(36).qq|code{\$$1}|}eg;
    $source =~ s{<\[\$([A-Za-z_]\w*)\]>}{chr(36).qq|code{\$$1}->()|}eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $source =~ s{<([A-Za-z][-\w]*(?:\.[-\w]+)*)>}{
        chr(36) . qq|data{'| . join( "'}{'", split m|\.|, $1 ) . qq|'}|
    }ge;
    return $source;
}

sub load_module {
    my $name = shift;
    my $path = "$root/src/$name";
    open my $fh, '<:encoding(UTF-8)', $path or die "cannot read $path";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $source = <$fh>;
    close $fh;
    my @segments = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $source, -1;

    for ( my $index = 0; $index < @segments; $index += 2 ) {
        $segments[$index] = translate_code( $segments[$index] );
    }
    my $body = join '', @segments;
    my $set  = $name =~ m|\.cmd\.| ? 'local $call = shift; ' : '';
    $code{$name} = eval "no strict 'refs'; sub { $set$body\n }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
}

load_module($ARG) for qw|
    base.cfg_bool base.interval.rhythm.non-linear base.interval.next
    call.library call.stop_episode call.emit call.repeat
    call.handler.volume_reply
    call.cmd.start call.cmd.answer call.cmd.stop call.cmd.status
    |;

my ( @sent, @timers, @logs );
my $current_volume = 42;
my $getter_fails   = 0;

$code{'base.assert.harmony'} = sub {TRUE};

{

    package CallTestTimer;

    sub new {
        my ( $class, $params ) = @_;
        return bless { %{$params}, 'cancelled' => 0 }, $class;
    }

    sub cancel { $_[0]->{'cancelled'} = 1 }

    sub fire {
        my $self = shift;
        return if $self->{'cancelled'};
        $self->{'cb'}->();
    }
}

$code{'event.add_timer'} = sub {
    my $timer = CallTestTimer->new(shift);
    push @timers, $timer;
    return $timer;
};

$code{'protocol-7.route-send'} = sub {
    my $request = shift;
    push @sent, $request;
    if ( $request->{'command'} eq 'mpv[audio-0].get-volume' ) {
        $code{'call.handler.volume_reply'}->(
            {   'cmd'       => $getter_fails ? 'FALSE' : 'TRUE',
                'call_args' => {
                      'args' => $getter_fails
                    ? 'unavailable'
                    : "$current_volume%"
                },
                'params' => $request->{'reply'}{'params'}
            }
        );
    } elsif ( $request->{'command'} eq 'mpv[audio-0].set-volume' ) {
        $current_volume = $request->{'call_args'}{'args'};
    }
    return TRUE;
};

$code{'base.logs'} = sub {
    my ( $level, $format, @args ) = @ARG;
    push @logs, sprintf $format, @args;
    return TRUE;
};

$data{'call'} = {
    'cfg' => {
        'library' => $dir,
        'mpv'     => { 'instance' => 'mpv[audio-0]' },
        'volume'  => { 'start'    => 55, 'step' => 3, 'cap' => 89 }
    }
};
$data{'base'}{'interval'}{'cfg'}{'type'}{'call-repeat'} = {
    'start'      => 3,
    'factor'     => 1.7,
    'cap'        => 89,
    'cap_jitter' => 13,
    'harmonic'   => 'no'
};

sub command {
    my ( $name, $args ) = @ARG;
    return $code{"call.cmd.$name"}->( { 'args' => $args, 'reply_id' => 1 } );
}

sub start_episode {
    my $name = shift // 'default';
    return command( 'start', "name=$name" );
}

sub plays {
    return grep { $ARG->{'command'} eq 'mpv[audio-0].play' } @sent;
}

sub volumes {
    return map { $ARG->{'call_args'}{'args'} }
        grep { $ARG->{'command'} eq 'mpv[audio-0].set-volume' } @sent;
}

srand 13;

my $reply = start_episode();
is( $reply->{'mode'}, 'false', 'empty library is refused' );
is( scalar @sent,     0,       'empty library sends nothing to mpv' );
is( scalar @timers,   0,       'empty library arms no timer' );

foreach my $file (qw| alpha.ogg beta.wav gamma.mp3 ignored.txt |) {
    open my $sound_fh, '>', catfile( $dir, $file ) or die $OS_ERROR;
    close $sound_fh;
}

$reply = start_episode();
is( $reply->{'mode'}, 'true', 'a library sound starts an episode' );
is( scalar plays(),   1,      'start plays one call immediately' );
is_deeply( [ volumes() ], [55], 'the first call uses the start volume' );
is( $timers[-1]->{'after'}, 3, 'the first repeat starts short' );

my @delays = $timers[-1]->{'after'};
my @files  = ( plays() )[0]->{'call_args'}{'args'};
$timers[-1]->fire();
push @delays, $timers[-1]->{'after'};
push @files, ( plays() )[-1]->{'call_args'}{'args'};
is( scalar plays(), 2, 'the timer plays the second call' );
ok( $delays[1] > $delays[0], 'the repeat interval grows' );
is_deeply( [ volumes() ], [ 55, 58 ], 'the repeat is a little louder' );
isnt( $files[-1], $files[-2], 'the same file is not played twice in a row' );

$reply = command( 'status', '' );
is( $reply->{'mode'}, 'size', 'multi-line status uses size mode' );
like( $reply->{'data'}, qr|^episodes=1$|m, 'status counts the episode' );
like(
    $reply->{'data'},
    qr|^name=default calls=2 next=\d+\.\ds$|m,
    'status reports calls and seconds to the next call'
);

$timers[-1]->fire() while plays() < 13;
is( scalar plays(), 13, 'the episode stops at exactly 13 calls' );
my @played_files = map { $ARG->{'call_args'}{'args'} } plays();
my $no_repeats   = 1;
foreach my $index ( 1 .. $#played_files ) {
    $no_repeats = 0 if $played_files[$index] eq $played_files[ $index - 1 ];
}
ok( $no_repeats, 'no consecutive file repeats in the whole episode' );
is_deeply(
    [ volumes() ],
    [ 55, 58, 61, 64, 67, 70, 73, 76, 79, 82, 85, 88, 89, 42 ],
    'volume grows to its cap and restores at the limit'
);
is( scalar keys %{ $data{'call'}{'episodes'} },
    0, 'the limit removes the episode' );
ok( ( grep {m|13-call limit|} @logs ), 'the automatic limit is logged' );

@delays = map { $ARG->{'after'} } @timers;
my $growing = 1;
foreach my $index ( 1 .. $#delays ) {
    $growing = 0 if $delays[$index] < $delays[ $index - 1 ];
}
ok( $growing, 'all repeat intervals grow or hold at the cap' );
ok( $delays[-1] >= 89 && $delays[-1] < 102, 'the cap includes its jitter' );

my $old_sends = scalar @sent;
$code{'call.repeat'}->('default');
is( scalar @sent, $old_sends,
    'a late repeat cannot revive a finished episode' );

@sent = ();
start_episode('kitchen');
my $answer_timer = $timers[-1];
$reply = command( 'answer', 'kitchen' );
is( $reply->{'mode'}, 'true', 'answer accepts the episode name' );
is( $answer_timer->{'cancelled'},
    1, 'answer cancels the pending timer at once' );
is( scalar keys %{ $data{'call'}{'episodes'} },
    0, 'answer removes the episode' );
is( ( volumes() )[-1], 42, 'answer restores the original volume' );
my $answer_sends = scalar @sent;
$answer_timer->fire();
$code{'call.repeat'}->('kitchen');
is( scalar @sent, $answer_sends, 'answer plays nothing more' );

start_episode('one');
start_episode('two');
my $stop_one = $timers[-2];
my $stop_two = $timers[-1];
$reply = command( 'stop', '' );
is( $reply->{'data'}, 'stopped 2 call episodes',
    'stop reports all episodes' );
ok( $stop_one->{'cancelled'} && $stop_two->{'cancelled'},
    'stop cancels every episode timer' );
is( command( 'status', '' )->{'data'},
    'episodes=0', 'stop leaves no episodes' );
is( ( volumes() )[-1], 42, 'stop restores the original volume once' );

@sent         = ();
@logs         = ();
$getter_fails = 1;
start_episode('no-getter');
is( scalar plays(), 1, 'getter failure does not block the call' );
command( 'answer', 'no-getter' );
is_deeply( [ volumes() ], [55], 'getter failure leaves volume unrestored' );
is( ( scalar grep {m|volume getter failed|} @logs ),
    1, 'getter failure is logged once' );

$getter_fails   = 0;
$current_volume = 42;
@sent           = ();
start_episode('first');
start_episode('second');
command( 'answer', 'first' );
is( ( volumes() )[-1], 55, 'an overlapping answer does not restore yet' );
command( 'answer', 'second' );
is_deeply(
    [ volumes() ],
    [ 55, 55, 42 ],
    'the last overlapping answer restores the first volume'
);

done_testing();

#,,.,,,,,,,..,.,,,,,.,..,,,.,,.,.,..,,,.,,.,.,..,,...,...,,,.,,..,,,,,,,,,,,,,
#D4DOPL67EW5WEHSBMLL5Q6EIEK5RDWPHSARKXNBPMVLQVVIKO5AWLYZHO4AOWSOJSZKL6Z4C3QG3O
#\\\|CKNLCGMGNNAGD5K5DZG3FWE2Z3GSHXEHHZPBSGQRXES4FZKWSXA \ / AMOS7 \ YOURUM ::
#\[7]VBYANYASVUQ2MXI7NPPTFHHW4UQPH7LYSUK3LTROJATU3P2XIECI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
