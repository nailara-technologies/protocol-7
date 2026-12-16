#!/usr/bin/env perl

use v5.32.0;
use strict;
use English;
use warnings;

## in-memory key succession chains, exact refusals, and mutation coverage.

use FindBin qw| $RealBin |;
use lib "$RealBin/../../data/lib-path/pm";
use Data::Dumper;
use AMOS7::N7FS          qw| b32 |;
use AMOS7::N7FS::Sign    qw| seed_signer new_seed verify |;
use AMOS7::KeySuccession qw| build_statement parse_statement signed_bytes
    statement_id genesis_state verify_statement LABEL GENESIS
    MAX_STATEMENT MAX_FUTURE_SKEW |;

my ( $pass, $fail ) = ( 0, 0 );

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $cond ? $pass++ : $fail++;
    say $cond ? 'ok   - ' : 'FAIL - ', $label;
}

sub dump_state {
    local $Data::Dumper::Sortkeys = 1;
    local $Data::Dumper::Terse    = 1;
    local $Data::Dumper::Indent   = 0;
    return Dumper(shift);
}

sub copy_state {
    my $copy = eval dump_state(shift);
    die $EVAL_ERROR if $EVAL_ERROR;
    return $copy;
}

sub accepted {
    my ( $state, $wire, $label, $now ) = @ARG;
    $now //= 150;
    my $result = eval { verify_statement( $state, $wire, $now ) };
    ok( !$EVAL_ERROR && ref $result eq 'HASH', $label );
    say "       $EVAL_ERROR" if $EVAL_ERROR;
    return $result;
}

sub refused {
    my ( $state, $wire, $reason, $label, $now ) = @ARG;
    $now //= 150;
    my $before = dump_state($state);
    my $result = eval { verify_statement( $state, $wire, $now ) };
    ok( !$EVAL_ERROR
            && !ref($result)
            && ( $result // '' ) eq $reason
            && dump_state($state) eq $before,
        $label
    );
    say "       $EVAL_ERROR" if $EVAL_ERROR;
    say "       expected $reason, got ", ( $result // 'undef' )
        if !$EVAL_ERROR and ( $result // '' ) ne $reason;
}

sub rotation {
    my ( $old, $new, $sequence, $previous, %over ) = @ARG;
    return build_statement(
        'old_signer'     => $old,
        'new_signer'     => $new,
        'identity'       => 'alice@example',
        'key_role'       => 'user.auth',
        'sequence'       => $sequence,
        'previous'       => $previous,
        'valid_from'     => 110,
        'old_auth_until' => 210,
        'issued_at'      => 105,
        'reason'         => 'manual',
        %over,
    );
}

sub resign {
    my ( $body, $old, $new ) = @ARG;
    my $signed = signed_bytes($body);
    return
          $body
        . 'old_sig '
        . b32( $old->sign($signed) ) . "\n"
        . 'new_sig '
        . b32( $new->sign($signed) ) . "\n";
}

my @keys     = map { seed_signer( new_seed() ) } 0 .. 4;
my $other    = seed_signer( new_seed() );
my $stranger = seed_signer( new_seed() );
my @states   = genesis_state(
    'identity'    => 'alice@example',
    'key_role'    => 'user.auth',
    'current_pub' => $keys[0]->public,
);
my @wires;

## five keys and four signed links exercise history beyond one rotation.
foreach my $sequence ( 1 .. 4 ) {
    my $wire = rotation(
        $keys[ $sequence - 1 ], $keys[$sequence],
        $sequence,              $states[-1]->{'previous'},
        'valid_from'     => 100 + $sequence,
        'old_auth_until' => 200 + $sequence,
        'issued_at'      => 100 + $sequence,
        'reason'         => $sequence % 2 ? 'manual' : 'scheduled',
    );
    my $next = accepted( $states[-1], $wire,
        "rotation $sequence advances the receiver" );
    ok( $next->{'current_pub'} eq $keys[$sequence]->public
            && $next->{'sequence'} eq $sequence
            && $next->{'previous'} eq statement_id($wire),
        "rotation $sequence records its key and id"
    );
    push @wires,  $wire;
    push @states, $next;
}
ok( keys %{ $states[-1]->{'old_keys'} } == 4,
    'the chain retains every old public key'
);
ok( dump_state( $states[0] ) eq dump_state(
        genesis_state(
            'identity'    => 'alice@example',
            'key_role'    => 'user.auth',
            'current_pub' => $keys[0]->public,
        )
    ),
    'genesis is plain reproducible data'
);

my $replayed = accepted( $states[-1], $wires[-1],
    'the identical current statement is an idempotent replay' );
ok( dump_state($replayed) eq dump_state( $states[-1] ),
    'replay returns the same state without changing it'
);
refused( $states[-1], $wires[-2], 'old_sequence',
    'an older statement changes nothing' );

my $record = parse_statement( $wires[-1] );
ok( ref $record eq 'HASH'
        && $record->{'wire'} eq $wires[-1]
        && $record->{'label'} eq LABEL
        && $record->{'id'} eq statement_id( $wires[-1] ),
    'strict parsing preserves the one canonical wire object'
);
ok( verify(
        $keys[-2]->public, $record->{'signed'}, $record->{'old_sig_raw'}
        )
        && verify(
        $keys[-1]->public, $record->{'signed'}, $record->{'new_sig_raw'}
        ),
    'both keys sign the same labelled bytes'
);
ok( !verify( $keys[-2]->public, $record->{'body'}, $record->{'old_sig_raw'} ),
    'the domain label is part of the signed bytes'
);

my $state = $states[2];
my $wire  = rotation( $keys[2], $other, 3, $state->{'previous'} );
my $body  = parse_statement($wire)->{'body'};
accepted( $state, $wire, 'the negative-test statement is otherwise valid' );

refused(
    $state,    rotation( $stranger, $other, 3, $state->{'previous'} ),
    'old_key', 'a statement from the wrong old key is refused'
);
refused( $state, rotation( $keys[2], $other, 4, $state->{'previous'} ),
    'sequence', 'a skipped sequence is refused' );
my $second = rotation( $keys[1], $other, 2, $states[1]->{'previous'} );
refused( $state, $second, 'equivocation',
    'a second successor signed by the same old key is equivocation' );
refused( $state,
    resign( parse_statement($second)->{'body'}, $stranger, $other ),
    'old_signature', 'without its signature it accuses nobody' );
refused( $state, rotation( $stranger, $other, 2, $states[1]->{'previous'} ),
    'old_key', 'nor does a statement by another key' );
ok( statement_id($wire) eq statement_id($body)
        && statement_id($wire) ne statement_id($second),
    'the id names the statement without its signatures'
);
refused(
    $state,     rotation( $keys[2], $other, 3, GENESIS ),
    'previous', 'a wrong previous statement id is refused'
);

my $missing_old = $wire;
$missing_old =~ s|^old_sig .*\n||m;
refused( $state, $missing_old, 'encoding',
    'a missing old signature is refused' );
my $missing_new = $wire;
$missing_new =~ s|^new_sig .*\n||m;
refused( $state, $missing_new, 'encoding',
    'a missing new signature is refused' );
refused(
    $state,          resign( $body, $stranger, $other ),
    'old_signature', 'an old signature by another key is refused'
);
refused(
    $state,          resign( $body, $keys[2], $stranger ),
    'new_signature', 'a new signature by another key is refused'
);
my @swapped_lines = split m|\n|, $wire;
( $swapped_lines[-2], $swapped_lines[-1] )
    = ( $swapped_lines[-1], $swapped_lines[-2] );
(   $swapped_lines[-2] =~ s|^new_sig|old_sig|,
    $swapped_lines[-1] =~ s|^old_sig|new_sig|
);
refused(
    $state,          join( "\n", @swapped_lines ) . "\n",
    'old_signature', 'swapped signatures are refused'
);

refused(
    $state,
    rotation(
        $keys[2], $other, 3, $state->{'previous'},
        'identity' => 'bob@example'
    ),
    'identity',
    'a changed identity is refused even with both signatures'
);
refused(
    $state,
    rotation(
        $keys[2], $other, 3, $state->{'previous'},
        'key_role' => 'cube.server'
    ),
    'role',
    'a changed role is refused even with both signatures'
);
refused( $state, rotation( $keys[2], $keys[1], 3, $state->{'previous'} ),
    'reintroduced_key', 'an earlier lineage key cannot become new again' );
refused( $state, rotation( $keys[2], $keys[2], 3, $state->{'previous'} ),
    'reintroduced_key', 'the current key cannot become its own successor' );
refused(
    $state,
    rotation(
        $keys[2], $other, 3, $state->{'previous'},
        'valid_from'     => 211,
        'old_auth_until' => 210
    ),
    'times',
    'valid_from after old_auth_until is refused'
);
accepted(
    $state,
    rotation(
        $keys[2], $other, 3, $state->{'previous'},
        'valid_from'     => 150,
        'old_auth_until' => 150
    ),
    'an explicitly empty overlap has ordered equal times'
);
refused(
    $state,
    rotation(
        $keys[2], $other, 3, $state->{'previous'},
        'valid_from'     => 150 + MAX_FUTURE_SKEW + 1,
        'old_auth_until' => 9000
    ),
    'not_yet_valid',
    'valid_from beyond the explicit clock skew is refused'
);
accepted(
    $state,
    rotation(
        $keys[2], $other, 3, $state->{'previous'},
        'valid_from'     => 150 + MAX_FUTURE_SKEW,
        'old_auth_until' => 9000
    ),
    'the exact future clock-skew boundary is accepted'
);
accepted( $states[-1], $wires[-1],
    'historical learning survives old-key expiry', 10000 );

my $bad = 0;
foreach my $at ( 0 .. length($wire) - 1 ) {
    my $changed = $wire;
    substr( $changed, $at, 1 ) ^.= "\x01";
    my $result = eval { verify_statement( $state, $changed, 150 ) };
    $bad++ if $EVAL_ERROR or ref $result;
}
ok( $bad == 0, 'an altered byte at every position is refused' );

refused(
    $state,     $wire . "extra value\n",
    'encoding', 'an extra line is refused'
);
my @reordered = split m|\n|, $wire;
( $reordered[2], $reordered[3] ) = ( $reordered[3], $reordered[2] );
refused(
    $state,     join( "\n", @reordered ) . "\n",
    'encoding', 'reordered lines are refused'
);
refused( $state, 'x' x ( MAX_STATEMENT + 1 ),
    'too_large', 'an oversized statement is refused before parsing' );
refused( $state, $wire . ' ',
    'too_large', 'oversize is checked before the encoding' )
    if length($wire) == MAX_STATEMENT;
refused( $state, $wire . "\n", 'encoding', 'an extra blank line is refused' );
refused(
    $state,     substr( $wire, 0, -1 ),
    'encoding', 'the final newline is mandatory'
);
my $crlf = $wire;
$crlf =~ s|\n|\r\n|g;
refused( $state, $crlf, 'encoding', 'carriage returns are not canonical' );
my $leading_zero = $wire;
$leading_zero =~ s|^sequence 3$|sequence 03|m;
refused( $state, $leading_zero, 'encoding',
    'a leading zero is not a canonical number' );
my $lower_key = $wire;
$lower_key =~ s|^old_pub (.*)$|'old_pub ' . lc $1|me;
refused( $state, $lower_key, 'encoding',
    'lower-case base32 is not canonical' );
my $padded_key = $wire;
$padded_key =~ s|^old_pub (.*)$|old_pub $1=|m;
refused( $state, $padded_key, 'encoding', 'base32 padding is not canonical' );

my $equivocated = copy_state($state);
$equivocated->{'equivocation'}{'3'} = { statement_id($wire) => 1 };
refused( $equivocated, $wire, 'equivocation',
    'a recorded equivocation refuses an otherwise valid statement' );
my $future = rotation( $keys[2], $other, 3, $state->{'previous'} );
refused( $state, $future, 'time',
    'receiver time is caller supplied and checked', '' );
refused( $state, $future, 'time', 'negative receiver time is refused', -1 );

my $zero_state = copy_state($state);
$zero_state->{'current_pub'} = "\0" x 32;
my $zero = $wire;
$zero =~ s|^old_pub .*$|'old_pub ' . b32( "\0" x 32 )|me;
$zero =~ s|^old_sig .*$|'old_sig ' . b32( "\0" x 64 )|me;
refused( $zero_state, $zero, 'state',
          'a low-order all-zero public key does '
        . 'not bypass signature verification' );

## points of small order, each with both sign bits : no signature passes ##
my ( $forged, $honest ) = ( 0, 0 );
foreach my $hex (
    '00' x 32,
    '01' . '00' x 31,
    '26e8958fc2b227b045c3f489f2ef98f0d5dfac05d3c63339b13802886d53fc05',
    'c7176a703d4dd84fba3c0b760d10670f2a2053fa2c39ccc64ec7fd7792ac037a',
    'ec' . 'ff' x 30 . '7f',
    'ed' . 'ff' x 30 . '7f',
    'ee' . 'ff' x 30 . '7f'
) {
    foreach my $sign ( "\0", "\x80" ) {
        my $weak = pack 'H64', $hex;
        substr( $weak, 31, 1 ) |.= $sign;
        foreach my $count ( 1 .. 89 ) {
            $forged++
                if grep { verify( $weak, "message $count", $ARG ) } "\0" x 64,
                "\1" . "\0" x 63, $weak . "\0" x 32;
        }
    }
}
ok( $forged == 0, 'made-up signatures pass for no key of small order' );
foreach my $count ( 1 .. 34 ) {
    my $signer = seed_signer( new_seed() );
    $honest++
        if verify(
        $signer->public,
        "message $count",
        $signer->sign("message $count")
        );
}
ok( $honest == 34, 'real keys verify as before' );

## the same old key in another spelling : plus a point of order eight, made ##
## with the old secret. fixed statements, seed 'M' x 32, found by review    ##
{
    my $first = <<'WIRE';
label p7 key rotation v1
algorithm ed25519
identity alice@example
key_role user.auth
old_pub MKTBDNDS3CNQ4X6JHQDJXH3QBNGFKLKVXQHIPNLABDXRPNVSX27A
new_pub RZEG5D5XSSM5XIVHRHDLCY45ICKJKIZ4PHQOV5JOF2Q7ZHN3W47Q
sequence 1
previous genesis
valid_from 1
old_auth_until 9
issued_at 1
reason manual
old_sig YHLYSTQWRKIKE3PV236ILQVGZIZSSIUY5APN6O5AIW6C5XLRXPWHJPRANTSXC3KPOYML4HQZ36DXFU25AZSUQCIQLTFGV5WI5RFAMCQ
new_sig U55DCS7ROH6V3TPOMLK6KHA4PONL2JOJECIEHVHZF3NCNGEIPDCX4VJABAUDH5PT7DQC2FZXO7CTTU4JYRM6P4L7EFIBVJCER7PTSDA
WIRE
    my $second = <<'WIRE';
label p7 key rotation v1
algorithm ed25519
identity alice@example
key_role user.auth
old_pub RZEG5D5XSSM5XIVHRHDLCY45ICKJKIZ4PHQOV5JOF2Q7ZHN3W47Q
new_pub D7IFHUKZNGZWM7Q4BIXGIBLUC547TS6DCXDQ6VADSEYKUMZJZ3HQ
sequence 2
previous HALPN3SMWFKHLKN3LQHACX2TCC74E7VNQE4QGWQDREGJIMW53RRJSOQIRRXBEKH7CTFGLNIA6HARE
valid_from 2
old_auth_until 9
issued_at 2
reason manual
old_sig G2TW666W2GIGAIE3NAWFWOIO34MMDX6KUHG5GUZ555FQXG4KIK7MZSOKKLMTOP5MDE7EGHN7KLW3FW6BONVSGU3RK6LQWYV7MVG4UBY
new_sig BERN3CD755GXL3ZPEIYMUKC6XPPJ2ZRUDSKFPFGONLIQ6XLL5CISUI4VFQUXW3VE6UIO6EGR3QLFW55NBQMCGJZPJGI6QK5C65VOUBY
WIRE
    my $start = genesis_state(
        'identity'    => 'alice@example',
        'key_role'    => 'user.auth',
        'current_pub' => seed_signer( 'M' x 32 )->public
    );
    my $then = verify_statement( $start, $first, 1 );
    ok( ref $then, 'the first fixed statement verifies' );
    ok( verify_statement( $then, $second, 2 ) eq 'reintroduced_key',
        'the old key plus a small order point is the old key'
    );

    ( my $bare = $first ) =~ s{(old|new)_sig [A-Z2-7]+}
        {"$1_sig " . b32( "\0" x 64 )}ge;
    ok( verify_statement( $then, $bare, 1 ) eq 'old_signature',
        'a repeated statement needs its signatures too'
    );
    ok( ref verify_statement( $then, $first, 1 ),
        '  :.. and passes with them' );
}

say "key succession tests : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,,,,.,,,.,.,,,.,,.,,,..,..,,,..,,.,,,.,,.,.,..,,...,...,...,,.,,,,.,.,.,,,,,
#CAE6KXRAZGQN3P3Y34OZML76XM3MVM546GPF6TFHCZ5YOVTBALOAAUF2YJEN5Q6FNBJYM253TCMTG
#\\\|A6B5YUDL2G73WUIRWW7FW5YX7XSJVLOXJJMEKZY7MXOFY7HVIDZ \ / AMOS7 \ YOURUM ::
#\[7]2W6D73T77LS4I4WWPNXCXCPSJVZJFGMAQD3LKLZ26UAT52K7WYDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
