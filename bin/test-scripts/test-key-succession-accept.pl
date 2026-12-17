#!/usr/bin/env perl

use v5.32.0;
use strict;
use English;
use warnings;

## table-driven accepted keys, admin decisions, conflicts, and clock limits.

use FindBin qw| $RealBin |;
use lib "$RealBin/../../data/lib-path/pm";
use AMOS7::KeySuccession::Accept
    qw| accepted_keys step_allowed MIN_CLOCK DAY |;

my ( $pass, $fail ) = ( 0, 0 );

sub ok ($$) {
    my ( $condition, $label ) = @ARG;
    $condition ? $pass++ : $fail++;
    say $condition ? 'ok   - ' : 'FAIL - ', $label;
}

my $T = MIN_CLOCK;
my $D = DAY;
my @K = map { "$ARG" x 32 } qw| 0 1 2 3 4 5 6 7 8 9 |;

sub record {
    my $events = shift;
    my $record = {
        'pin_pub'   => $K[0],
        'last_seen' => 0,
        'steps'     => [],
        'decisions' => [],
        'conflicts' => {},
    };
    foreach my $event ( split ' ', $events ) {
        my ( $name, $offset ) = split m|:|, $event;
        my $at = $T + ( $offset // 0 );
        if ( $name =~ m|\Alearn([12])\z| ) {
            my $sequence = $1;
            my $previous = $sequence == 1 ? 'A' : 'B';
            push $record->{'steps'}->@*,
                {
                'id'             => $previous,
                'sequence'       => "$sequence",
                'old_pub'        => $K[ $sequence - 1 ],
                'new_pub'        => $K[$sequence],
                'valid_from'     => $at,
                'old_auth_until' => $at,
                'at'             => $at,
                };
            $record->{'last_seen'} = $at;
        } elsif ( $name eq 'future' ) {
            $record->{'steps'}[-1]{'valid_from'}     = $at + 1000;
            $record->{'steps'}[-1]{'old_auth_until'} = $at + 40 * $D;
        } elsif ( $name =~ m|\Awish(\d+)\z| ) {
            $record->{'steps'}[-1]{'old_auth_until'}
                = $record->{'steps'}[-1]{'at'} + $1 * $D;
        } elsif ( $name =~ m|\A(conflict\|late)([12])\z| ) {
            my ( $status, $sequence ) = ( $1, $2 );
            $record->{'conflicts'}{$sequence} = {
                'sequence'    => "$sequence",
                'original_id' => $sequence == 1        ? 'A'      : 'B',
                'id'          => $sequence == 1        ? 'C'      : 'D',
                'status'      => $status eq 'conflict' ? 'active' : 'late',
                'at'          => $at,
            };
            $record->{'last_seen'} = $at;
        } elsif ( $name =~ m|\Achoose([ab])([12])\z| ) {
            my ( $side, $sequence ) = ( $1, $2 );
            my $conflict = $record->{'conflicts'}{$sequence};
            $conflict->{'status'}      = 'chosen';
            $conflict->{'chosen_id'}   = $side eq 'a' ? 'A' : 'C';
            $conflict->{'decision_at'} = $at;
            if ( $side eq 'b' ) {
                $record->{'steps'} = [ grep { $_->{'sequence'} <= $sequence }
                        $record->{'steps'}->@* ];
                $record->{'steps'}[-1]{'id'}      = 'C';
                $record->{'steps'}[-1]{'new_pub'} = $K[5];
            }
            push $record->{'decisions'}->@*,
                { 'action' => 'use-key', 'at' => $at, 'id' => 'C' };
            $record->{'last_seen'} = $at;
        } elsif ( $name eq 'pin' ) {
            push $record->{'decisions'}->@*,
                { 'action' => 'pin-only', 'at' => $at };
            $record->{'last_seen'} = $at;
        } elsif ( $name eq 'follow' ) {
            push $record->{'decisions'}->@*,
                { 'action' => 'follow', 'at' => $at };
            $record->{'last_seen'} = $at;
        } elsif ( $name =~ m|\Aconfirm([12])\z| ) {
            push $record->{'decisions'}->@*,
                { 'action' => 'confirm', 'sequence' => "$1", 'at' => $at };
            $record->{'last_seen'} = $at;
        } elsif ( $name eq 'seen' ) {
            $record->{'last_seen'} = $at;
        } else {
            die "unknown table event $name\n";
        }
    }
    return $record;
}

sub view {
    my $result = shift;
    return join ' ',
        map { 0 + substr( $_->{'pub'}, 0, 1 ) } $result->{'keys'}->@*;
}

## name, prior events, now, end, days, most, accepted keys, state, next step.
my @CASES = (
    [ 'pin', '', $T, 'confirm', 34, 90, '0', 'none', '' ],
    [   'first step confirm',
        'learn1', $T + 1, 'confirm', 34, 90, '1 0', 'waiting', 'waiting'
    ],
    [   'first step auto',
        'learn1', $T + 1, 'auto', 34, 90, '1 0', 'waiting', 'waiting'
    ],
    [   'future new key',
        'learn1 future',
        $T + 999, 'auto', 34, 90, '0', 'waiting', 'waiting'
    ],
    [   'future key starts',
        'learn1 future',
        $T + 1000, 'auto', 34, 90, '1 0', 'waiting', 'waiting'
    ],
    [   'confirmed, clock back',
        'learn1 confirm1:1000',
        $T + 999, 'confirm', 34, 90, '1', 'following', 'clock'
    ],
    [   'confirmed exactly',
        'learn1 confirm1:1000',
        $T + 1000, 'confirm', 34, 90, '1', 'following', ''
    ],
    [   'confirmed after',
        'learn1 confirm1:1000',
        $T + 1001, 'confirm', 34, 90, '1', 'following', ''
    ],
    [   'one second before', 'learn1', $T + 34 * $D - 1, 'auto',
        34,                  90,       '1 0',            'waiting',
        'waiting'
    ],
    [   'exactly at end',
        'learn1', $T + 34 * $D,
        'auto',   34, 90, '1', 'following', ''
    ],
    [   'one second after',
        'learn1', $T + 34 * $D + 1,
        'auto',   34, 90, '1', 'following', ''
    ],
    [   'longer wish', 'learn1 wish40', $T + 39 * $D, 'auto',
        34,            90,              '1 0',        'waiting',
        'waiting'
    ],
    [   'longer wish ends',
        'learn1 wish40',
        $T + 40 * $D,
        'auto', 34, 90, '1', 'following', ''
    ],
    [   'wish over maximum',
        'learn1 wish100',
        $T + 89 * $D,
        'auto', 34, 90, '1 0', 'waiting', 'waiting'
    ],
    [   'maximum wish ends',
        'learn1 wish100',
        $T + 90 * $D,
        'auto', 34, 90, '1', 'following', ''
    ],
    [   'second step refused',
        'learn1 learn2:100',
        $T + 1000, 'auto', 34, 90, '1 0', 'waiting', 'waiting'
    ],
    [   'second step',
        'learn1 learn2:' . 35 * $D,
        $T + 35 * $D,
        'auto', 34, 90, '2 1', 'waiting', 'waiting'
    ],
    [   'second step ends',
        'learn1 learn2:' . 35 * $D,
        $T + 69 * $D,
        'auto', 34, 90, '2', 'following', ''
    ],
    [   'conflict waiting',
        'learn1 conflict1:100',
        $T + 100, 'confirm', 34, 90, '0', 'conflict', 'conflict'
    ],
    [   'conflict beyond end',
        'learn1 conflict1:100',
        $T + 100 * $D,
        'auto', 34, 90, '0', 'conflict', 'conflict'
    ],
    [   'conflict learned after end',
        'learn1 conflict1:' . 35 * $D,
        $T + 35 * $D,
        'auto', 34, 90, '1', 'following', ''
    ],
    [   'late conflict',
        'learn1 late1:100',
        $T + 34 * $D,
        'auto', 34, 90, '1', 'following', ''
    ],
    [   'choose original',
        'learn1 conflict1:100 choosea1:200',
        $T + 200, 'confirm', 34, 90, '1', 'chosen', ''
    ],
    [   'choose second',
        'learn1 conflict1:100 chooseb1:200',
        $T + 200, 'confirm', 34, 90, '5', 'chosen', ''
    ],
    [   'pin before step',
        'pin:50 learn1:100',
        $T + 100, 'auto', 34, 90, '0', 'pin-only', 'pin-only'
    ],
    [   'pin after step',
        'learn1 pin:100',
        $T + 100, 'auto', 34, 90, '0', 'pin-only', 'pin-only'
    ],
    [   'follow after pin',
        'learn1 pin:100 follow:200',
        $T + 200, 'auto', 34, 90, '1 0', 'waiting', 'waiting'
    ],
    [   'follow after choice',
        'learn1 conflict1:100 chooseb1:200 follow:300',
        $T + 300, 'confirm', 34, 90, '5', 'following', ''
    ],
    [   'clock behind',
        'learn1 seen:' . 40 * $D,
        $T + 39 * $D,
        'auto', 34, 90, '1', 'following', 'clock'
    ],
    [   'clock ahead', 'learn1', $T + 35 * $D, 'auto',
        34,            90,       '1',          'following',
        ''
    ],
    [ 'clock 1970', 'learn1', 0, 'auto', 34, 90, '1 0', 'waiting', 'clock' ],
);

foreach my $case (@CASES) {
    my ( $name, $events, $now, $end, $days, $most, $keys, $state, $step )
        = $case->@*;
    my $record = record($events);
    my $result = accepted_keys(
        'pin'    => $K[0],
        'record' => $events eq '' ? undef : $record,
        'absent' => $events eq '',
        'now'    => $now,
        'policy' => { 'end' => $end, 'days' => $days, 'most' => $most },
    );
    my $allowed = step_allowed(
        'pin'    => $K[0],
        'record' => $events eq '' ? undef : $record,
        'absent' => $events eq '',
        'now'    => $now,
        'policy' => { 'end' => $end, 'days' => $days, 'most' => $most },
    ) // '';
    my $passed
        = view($result) eq $keys
        && $result->{'state'} eq $state
        && $allowed eq $step;
    ok( $passed, "table : $name" );
    say '       got ', view($result), " / $result->{'state'} / $allowed"
        if not $passed;
}

my $repin = accepted_keys(
    'pin'    => $K[9],
    'record' => record('learn1'),
    'now'    => $T + 100,
    'policy' => { 'end' => 'auto' },
);
ok( view($repin) eq '9' && $repin->{'state'} eq 'pin-only' && step_allowed(
        'pin'    => $K[9],
        'record' => record('learn1'),
        'now'    => $T + 100,
        'policy' => { 'end' => 'auto' },
    ) eq 'pin-only',
    'a hand re-pin never follows the old anchor'
);
ok( !eval {
        accepted_keys( 'pin' => $K[0], 'record' => undef, 'now' => $T );
        1;
    },
    'an undefined record without the absent marker dies'
);

my $live = record('learn1');
foreach my $case (
    [ 'current key before end', 1, $T + 100,     1 ],
    [ 'retired key before end', 0, $T + 100,     1 ],
    [ 'current key after end',  1, $T + 34 * $D, 1 ],
    [ 'retired key after end',  0, $T + 34 * $D, 0 ],
) {
    my ( $name, $key, $now, $expected ) = $case->@*;
    my $result = accepted_keys(
        'pin'    => $K[0],
        'record' => $live,
        'now'    => $now,
        'policy' => { 'end' => 'auto' },
    );
    my $reachable = grep { $_->{'pub'} eq $K[$key] } $result->{'keys'}->@*;
    ok( ( $reachable ? 1 : 0 ) == $expected, "thief view : $name" );
}

my $notices = accepted_keys(
    'pin'    => $K[0],
    'record' => record('learn1'),
    'now'    => $T + 32 * $D,
    'policy' => { 'end' => 'auto' },
)->{'notices'};
ok( join( ' ', @{$notices} ) eq 'step middle ending',
    'step, midpoint, and three-day notices are exposed'
);
my $limited = accepted_keys(
    'pin'    => $K[0],
    'record' => record('learn1'),
    'now'    => $T + 100,
    'policy' => { 'end' => 'auto' },
);
ok( $limited->{'keys'}->@* == 2
        && ( $limited->{'keys'}[0]{'until'} // 0 ) == 0
        && $limited->{'keys'}[1]{'until'} == $T + 34 * $D,
    'the newest key has no end and the old key has the host end'
);

say "key succession accept tests : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,.,,,,..,,..,..,,,,,,.,.,,,,,...,.,,,,.,,..,,...,...,,.,,..,,...,,..,.,.,
#T3CX7GG5G54WZCL7CXBVMVPGY4CMR5RG455KYJIE72WOLCUQ6IUYVKLABPGOBLSDH3R7TLYIEWEPM
#\\\|NFJV4POUON6LY3HUWCCI7O2OIH32FIVI6LEXQGH4H6XRBIOSHUR \ / AMOS7 \ YOURUM ::
#\[7]XIPFOX433O2HAUEZZJSX4V2SMOX32F36PPOAFPMT3IEZ5IZS4IBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
