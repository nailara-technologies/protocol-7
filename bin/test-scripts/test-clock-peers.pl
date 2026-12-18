#!/usr/bin/env perl
use v5.32.0;
use strict;
use warnings;
use English;

use Test::More;
use FindBin     qw| $RealBin |;
use File::Temp  qw| tempdir |;
use POSIX       qw| strftime |;
use Date::Parse qw| str2time |;
use lib "$RealBin/../../data/lib-path/pm";

use constant { TRUE => 5, FALSE => 0 };

our ( %data, %code, $call );

sub translate_code {
    my $code = shift;
    $code =~ s{<\[(\$\w+)\]>(?=\s*->)}{chr(36).qq|code{$1}|}eg;
    $code =~ s{<\[(\$\w+)\]>}{chr(36).qq|code{$1}->()|}eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $code =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, ${^CAPTURE}[0];
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $code;
}

sub load_src {
    my $name = shift;
    my $path = "$RealBin/../../src/$name";
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR;
    my $src = <$fh>;
    close $fh;
    $src =~ s{^#,,.*}{}ms;
    my @seg = split m{('(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*"|\#[^\n]*)}x,
        $src, -1;

    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $sub
        = eval qq|sub {\n#line 1 "src/$name"\n| . join( '', @seg ) . qq|\n}|;
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
    return;
}

load_src("system.clock.$ARG")
    for qw| offset cmd.clock-now cmd.clock-peers peers.start peers.arm
    peers.poll peers.line peers.gone |;

## fakes : a fixed local clock, a recording spawn ##
my ( $wall, $steady ) = ( 1_797_000_000.5, 5000 );
my ( @spawned, @timers, @logged );
$code{'system.clock.offset'} = sub {
    return {
        'offset' => $wall - $steady,
        'steady' => $steady,
        'wall'   => $wall
    };
};
$code{'base.time.steady'}   = sub { return sprintf '%.6f', $steady };
$code{'base.ntime.b32'}     = sub { return 'AT' . int( $ARG[0] ) };
$code{'base.interval.next'} = sub { return 21 };
$code{'event.add_timer'}    = sub { push @timers, $ARG[0]; return 'timer' };
$code{'stream_child.user_env'} = sub { return {} };
$code{'stream_child.arm'}      = sub {TRUE};
$code{'base.logs'}
    = sub { my ( $l, $f, @a ) = @ARG; push @logged, sprintf $f, @a };
$code{'stream_child.start'} = sub {
    push @spawned, $ARG[0];
    return { 'ok' => TRUE, 'handle' => { 'data' => $ARG[0]{'data'} } };
};

package FakeEvent {
    sub new  { my ( $c, $d ) = @_; return bless { 'd' => $d }, $c }
    sub w    { return $_[0] }
    sub data { return $_[0]{'d'} }
}

## the peer's own answer ##
my $reply = $code{'system.clock.cmd.clock-now'}->();
like(
    $reply->{'data'},
    qr|\Aclock\.now = wall:1797000000\.500000 steady:5000\.000000\n\z|,
    'clock-now : wall and steady to the microsecond'
);

## no peers configured ##
is( $code{'system.clock.cmd.clock-peers'}->()->{'data'},
    "no clock peers configured\n",
    'clock-peers : none configured says so'
);

## two peers, one bad alias ignored ##
$data{'system'}{'clock'}{'peers'} = 'hosta hostb Bad.Name';
$code{'system.clock.peers.start'}->();
is( scalar @timers, 2, 'start : one timer per valid alias' );
like(
    $code{'system.clock.cmd.clock-peers'}->()->{'data'},
    qr|\Ahosta +: not measured yet\nhostb +: not measured yet\n\z|,
    'clock-peers : before the first answer'
);

## hosta answers 0.25 s ahead, after a 2.4 s wait ##
$code{'system.clock.peers.poll'}
    ->( FakeEvent->new( { 'alias' => 'hosta' } ) );
is_deeply(
    $spawned[0]{'cmd'},
    [ ':::', 'hosta', 'system.clock-now' ],
    'poll : p-7-r asks the peer for clock-now'
);
is( $spawned[0]{'env'}{'PROTOCOL_7_BIN_P7R_USER'},
    'clock-peers', 'poll : the narrow clock-peers label' );
my $handle = $data{'system'}{'clock'}{'peer_runs'}{'hosta'}{'handle'};
$steady += 2.4;
$wall   += 2.4;
ok( $code{'system.clock.peers.line'}->(
        sprintf( 'clock.now = wall:%.6f steady:1.000000', $wall + 0.25 ),
        $handle
    ),
    'line : the reply is taken'
);
ok( !$code{'system.clock.peers.line'}->( 'garbage', $handle ),
    'line : a malformed reply is ignored' );
$code{'system.clock.peers.gone'}->( 'eof', $handle );
my $s = $data{'system'}{'clock'}{'peer_state'}{'hosta'};
is( $s->{'offset'}, '0.250000', 'gone : the offset is peer minus local' );
is( $s->{'wait'},   '2.400000', 'gone : the wait bounds the way back' );
is( scalar @timers, 3,          'gone : the next comparison is armed' );

## hostb never answers ##
$code{'system.clock.peers.poll'}
    ->( FakeEvent->new( { 'alias' => 'hostb' } ) );
my $hb = $data{'system'}{'clock'}{'peer_runs'}{'hostb'}{'handle'};
$hb->{'exit'} = 255;
$code{'system.clock.peers.gone'}->( 'ended', $hb );

my $text = $code{'system.clock.cmd.clock-peers'}->()->{'data'};
like(
    $text,
    qr|^hosta +: \+0\.250 s \[ way back at most 2\.400 s \] at AT\d+\n|m,
    'clock-peers : offset, bound and time of the measurement'
);
like(
    $text,
    qr|^hostb +: no answer \[ ended, exit 255 \]\n|m,
    'clock-peers : a peer without answer says why'
);

## a stale handle is ignored ##
ok( !$code{'system.clock.peers.line'}->(
        'clock.now = wall:1 steady:1',
        { 'data' => { 'alias' => 'hosta' } }
    ),
    'line : an answer of an old child is ignored'
);

done_testing();

#,,.,,,.,,..,,,..,.,.,...,,.,,.,,,,,,,.,.,,.,,..,,...,...,,.,,.,.,...,...,,.,,
#FKU5JCGPCHVWNDOICPK2QF5YBO54D5HLBEMAYRX3GH4CW5CIWRTAW2WX7GBUBPPJIHCMZQM5KNMWU
#\\\|O4BM5KVFBMRRE233WPAEFP7AXBSEOWTJWKFAH2SPBVJ3CCYEZ7J \ / AMOS7 \ YOURUM ::
#\[7]XKL7Y5BSVEZON7WE76LENRJDAREPXU7S2F5GE7EMIS6OH55K6CAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
