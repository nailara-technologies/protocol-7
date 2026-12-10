#!/usr/bin/perl

use v5.32.0;
use strict;
use English;
use warnings;

BEGIN {
    use File::Spec;
    use Cwd     qw| abs_path |;
    use FindBin qw| $RealBin |;
    my $up_dir = File::Spec->updir;
    my $root   = abs_path( File::Spec->catdir( $RealBin, $up_dir, $up_dir ) );
    my $lib    = File::Spec->catdir( $root, qw| data lib-path pm | );
    die "not found : $lib\n" if not -d $lib;
    unshift @INC, $lib;
}

use Test::More;
use AMOS7::History::Backward qw| new_state state_at truncate compact
    read_until_known rebase differences checksum |;

my @states = (
    "name = root\nmode = init\n",
    "name = root\nmode = init\nrelease = one\n",
    "name = root\nmode = active\nrelease = one\n",
    "name = root\nmode = active\nrelease = two\ncount = 3\n",
    "name = root\nmode = current\nrelease = two\ncount = 4\n",
);
my @sums;
my $history;
for my $state (@states) {
    $history = new_state( $history, $state );
    push @sums, scalar checksum($state);
}

is( $history->{'checksum'},
    $sums[4], 'new_state writes the current checksum' );
is( $history->{'state'}, $states[4],
    'new_state keeps the full current state' );
is( $history->{'differentials'}->@*,
    4, 'new_state prepends backward entries' );
is( $history->{'differentials'}[0]{'to'},
    $sums[3], 'the old head checksum becomes the first target' );
for my $position ( 0 .. $#states ) {
    is( state_at( $history, $sums[$position] ),
        $states[$position],
        "state_at rebuilds state $position and verifies its checksum" );
}

my $known = read_until_known( $history, { $sums[1] => 1 } );
is( $known->{'differentials'}->@*, 3, 'backward read stops at known state' );
is_deeply(
    [ map { $ARG->{'to'} } $known->{'differentials'}->@* ],
    [ @sums[ 3, 2, 1 ] ],
    'backward read returns only newer entries in newest-first order'
);
is( state_at( $known, $sums[1] ),
    $states[1], 'the returned newer part reaches the known state' );
my $already_known = read_until_known( $history, { $sums[4] => 1 } );
is( $already_known->{'differentials'}->@*,
    0, 'a known head needs no differentials' );

my $exact = differences( $history, $sums[2] );
is( $exact->{'differentials'}->@*,
    2, 'exact target returns only entries newer than the receiver' );
is( $exact->{'differentials'}[-1]{'to'},
    $sums[2], 'exact target ends at the receiver checksum' );
ok( !eval { differences( $history, 'not-a-state' ); 1 },
    'exact target rejects an unreachable receiver checksum'
);
like(
    $EVAL_ERROR,
    qr|receiver checksum is not reachable|,
    'unreachable receiver failure is clear'
);

my $truncated = rebase( $history, $history );
truncate( $truncated, 2 );
is( $truncated->{'differentials'}->@*, 2, 'truncate keeps newest entries' );
is( $truncated->{'checksum'},
    $sums[4], 'truncate leaves the header untouched' );
is( $truncated->{'state'}, $states[4],
    'truncate leaves full state untouched' );
is( state_at( $truncated, $sums[2] ),
    $states[2], 'the oldest retained differential remains verifiable' );
ok( !eval { state_at( $truncated, $sums[1] ); 1 },
    'truncated oldest states are no longer reachable'
);

my $rebased = rebase( $truncated, $history );
is( $rebased->{'differentials'}->@*, 4,
    'one shared joint restores the tail' );
is( state_at( $rebased, $sums[0] ),
    $states[0], 'rebased history reaches the original oldest state' );
is( $rebased->{'checksum'}, $sums[4], 'rebase retains the newer head' );

my $unrelated = new_state( undef, "unrelated\n" );
ok( !eval { rebase( $truncated, $unrelated ); 1 },
    'rebase fails without a shared checksum'
);
like(
    $EVAL_ERROR,
    qr|no shared checksum joint exists|,
    'missing joint failure is clear'
);

my $compacted = rebase( $history, $history );
compact( $compacted, [ @sums[ 1, 3 ] ] );
is( $compacted->{'checksum'},
    $sums[4], 'compact leaves the header untouched' );
is( $compacted->{'state'}, $states[4],
    'compact leaves full state untouched' );
is_deeply(
    [ map { $ARG->{'to'} } $compacted->{'differentials'}->@* ],
    [ @sums[ 3, 1, 0 ] ],
    'compact squashes neighbours around retained and oldest checksums'
);

for my $position ( 4, 3, 1, 0 ) {
    is( state_at( $compacted, $sums[$position] ),
        $states[$position], "compacted history retains state $position" );
}
ok( !eval { state_at( $compacted, $sums[2] ); 1 },
    'compact removes unlisted intermediate checksums'
);
ok( !eval { compact( $compacted, ['not-a-state'] ); 1 },
    'compact rejects unknown retained checksums'
);

my $tampered = rebase( $history, $history );
unshift $tampered->{'differentials'}[0]{'diff'}->@*,
    [ qw| + |, "tampered\n" ];
ok( !eval { state_at( $tampered, $sums[3] ); 1 },
    'a tampered differential is rejected'
);
like(
    $EVAL_ERROR,
    qr|checksum mismatch at differential target|,
    'tampering is detected by target checksum mismatch'
);

my $diff_calls  = 0;
my $apply_calls = 0;
my $codec_diff  = sub {
    ++$diff_calls;
    return AMOS7::History::Backward::line_diff(@ARG);
};
my $codec_apply = sub {
    ++$apply_calls;
    return AMOS7::History::Backward::apply_line_diff(@ARG);
};
my $custom = new_state( undef, $states[0] );
new_state( $custom, $states[1], diff => $codec_diff, apply => $codec_apply );
is( state_at( $custom, $sums[0], diff => $codec_diff, apply => $codec_apply ),
    $states[0],
    'a caller-supplied differential codec rebuilds state'
);
is( $diff_calls,  1, 'the swappable diff function was used' );
is( $apply_calls, 1, 'the swappable apply function was used' );

done_testing();

#,,,,,..,,,,.,,.,,.,,,,.,,..,,,.,,.,,,...,..,,..,,...,...,..,,.,.,,,,,..,,.,.,
#O4JKGZPRO33QLC5OKRRB52TRDLGWWORVKHRDBWCILYWSWLYNSQQACYT2Z5DFA6OCH6TPTBMCCFBGK
#\\\|ITHDT2LGEJ44KGJBYQ26DZIC7DZ43VDZH4EJPGK2LQYR7VI7GDW \ / AMOS7 \ YOURUM ::
#\[7]ISJV64DM6UYL6VAO2P6UFOSF2MHUNUCHZBVNMODYLAKOVNJ7H6DA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
