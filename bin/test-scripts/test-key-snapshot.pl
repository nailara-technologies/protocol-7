#!/usr/bin/env perl
use v5.32.0;
use strict;
use English;
use warnings;
## AMOS7::KeySnapshot : who may change what, forks, removals, every reason

use FindBin qw| $RealBin |;
use lib "$RealBin/../../data/lib-path/pm";
use Data::Dumper;
use AMOS7::N7FS       qw| b32 unb32 |;
use AMOS7::N7FS::Sign qw| seed_signer |;
use AMOS7::NTIME      qw| unix_to_ntime |;
use AMOS7::KeySnapshot
    qw| genesis_state state_load snapshot_body snapshot_wire
    snapshot_parse snapshot_id snapshot_apply snapshot_diff
    signatures_wanted removal_body removal_wire removal_parse removal_apply
    signed_bytes accepted_keys |;

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $cond, $label ) = @ARG;
    $cond ? $pass++ : $fail++;
    say $cond ? '  ok    ' : '  FAIL  ', $label;
    return $cond;
}

sub flat {
    local $Data::Dumper::Sortkeys = 1;
    local $Data::Dumper::Terse    = 1;
    local $Data::Dumper::Indent   = 0;
    return Dumper(shift);
}

my %signer;
foreach my $name (
    qw| base auth token auth2 base2 laptop desk server bak extra thief |) {
    $signer{$name} = seed_signer( substr $name x 32, 0, 32 );
}
sub pub { return $signer{ $ARG[0] }->public }

my $unix = 1797480000;
my $now  = int unix_to_ntime($unix);
my $at   = sub { return $now - 1000 + shift };

my %install = (
    'laptop' => 'A' x 26,
    'desk'   => 'B' x 26,
    'server' => 'C' x 26,
    'bak'    => 'A' x 26,
    'extra'  => 'D' x 26,
    'base'   => 'pin'
);

my $key = sub {
    my ( $name, $label ) = @ARG;
    return {
        'install' => $install{$name},
        'role'    => $name eq 'bak' ? 'backup' : 'login',
        'pub'     => pub($name),
        'name'    => $label // $name
    };
};
my %category = (
    'base'  => 'base',
    'base2' => 'base',
    'auth'  => 'authorize',
    'auth2' => 'authorize',
    'token' => 'token',
    'thief' => 'token'
);
my $who = sub {
    my ( $name, $category ) = @ARG;
    return {
        'name'     => $name,
        'pub'      => pub($name),
        'category' => $category // $category{$name}
    };
};

sub sign {
    my ( $body, @name ) = @ARG;
    return snapshot_wire(
        $body,
        {   map { pub($ARG) => $signer{$ARG}->sign( signed_bytes($body) ) }
                @name
        }
    );
}

## after <previous>, the signers, the keys, who signs ##
sub snap {
    my ( $previous, $time, $signers, $keys, $by, %more ) = @ARG;
    return sign(
        snapshot_body(
            'user'      => 'ann',
            'signed_at' => $at->($time),
            'previous'  => $previous,
            'signers'   =>
                [ map { ref $ARG ? $ARG : $who->($ARG) } @{$signers} ],
            'keys'    => [ map { ref $ARG ? $ARG : $key->($ARG) } @{$keys} ],
            'readmit' => [ map { pub($ARG) } @{ $more{'readmit'} // [] } ]
        ),
        @{$by}
    );
}
sub id { return snapshot_parse(shift)->{'id'} }

sub remove {
    my ( $id, $name, $by, $time ) = @ARG;
    my $body = removal_body(
        'user'      => 'ann',
        'snapshot'  => $id,
        'signed_at' => $at->( $time // 50 ),
        'pub'       => pub($name)
    );
    return sign( $body, $by );
}

sub refused {
    my ( $state, $wire, $reason, $label, $clock ) = @ARG;
    my $before = flat($state);
    my $result = (
        $wire =~ m{\A[^\n]*removal}
        ? \&removal_apply
        : \&snapshot_apply
    )->( $state, $wire, $clock // $now );
    ok( !ref $result && $result eq $reason && flat($state) eq $before,
        "$label : $reason" )
        or say '        got ', ref $result ? 'a new state' : $result;
    return;
}

sub logins {
    return join ' ',
        sort map { $ARG->{'name'} }
        @{ accepted_keys( shift, shift // 'login' ) };
}

## from today's pin ##
my $pin = genesis_state( 'ann', pub('base') );
ok( logins($pin) eq 'pin',          'the pin alone logs in' );
ok( logins( $pin, 'backup' ) eq '', 'and does no backups' );

my $s1 = snap(
    'genesis', 1, [qw| base auth token |],
    [qw| laptop desk server bak |],
    [qw| base auth token laptop desk server bak |]
);
my $one = snapshot_apply( $pin, $s1, $now );
ok( ref $one, 'the pin signs the first snapshot' ) or say $one;
ok( logins($one) eq 'desk laptop server',
    'its keys log in, the pin no more' );
ok( logins( $one, 'backup' ) eq 'bak', 'the backup key is apart' );
refused( $pin, snap( 'genesis', 1, ['base'], ['laptop'], ['base'] ),
    'no_proof', 'a key nobody showed the secret of' );
refused( $pin, snap( 'genesis', 1, ['base'], ['base'], ['thief'] ),
    'unknown_signer', 'a stranger' );
refused( $pin, snap( 'genesis', 1, [qw| base thief |], ['base'], ['thief'] ),
    'signatures', 'a stranger who lists himself' );

## who may change what : base, auth, token are there now ##
my $id1  = id($s1);
my @all  = qw| base auth token |;
my @keys = qw| laptop desk server bak |;
my %case = (
    'a new key'     => [ \@all, [ @keys, 'extra' ],      ['extra'] ],
    'a key gone'    => [ \@all, [qw| laptop desk bak |], [] ],
    'another label' =>
        [ \@all, [ $key->( 'laptop', 'lap2' ), qw| desk server bak | ], [] ],
    'a signer gone'   => [ [qw| base auth |],        \@keys, [] ],
    'base replaced'   => [ [qw| base2 auth token |], \@keys, ['base2'] ],
    'auth replaced'   => [ [qw| base auth2 token |], \@keys, ['auth2'] ],
    'nothing changed' => [ \@all,                    \@keys, [] ],
    'a category relabelled' =>
        [ [ 'base', $who->( 'auth', 'token' ), 'token' ], \@keys, [] ],
);

foreach my $what ( sort keys %case ) {
    my ( $signers, $list, $proof ) = @{ $case{$what} };
    foreach my $alone (@all) {
        refused( $one,
            snap( $id1, 2, $signers, $list, [ $alone, @{$proof} ] ),
            'signatures', "$what, $alone alone" );
    }
    foreach
        my $pair ( [qw| base auth |], [qw| base token |], [qw| auth token |] )
    {
        ok( ref snapshot_apply(
                $one,
                snap( $id1, 2, $signers, $list, [ @{$pair}, @{$proof} ] ),
                $now
            ),
            "$what, @{$pair}"
        );
    }
}

## two of one category are one ##
my $twins = snapshot_apply(
    $one,
    snap( $id1, 2, [qw| base base2 auth |], \@keys, [qw| base auth base2 |] ),
    $now
);
my $idt = id( $twins->{'chain'}[-1] );
refused( $twins,
    snap( $idt, 3, [qw| base base2 |], \@keys, [qw| base base2 |] ),
    'signatures', 'two base keys' );

## the list of the host decides, never the new one ##
refused(
    $one,
    snap(
        $id1, 2,
        [ $who->( 'base', 'token' ), 'auth', $who->( 'thief', 'base' ) ],
        \@keys, [qw| base thief |]
    ),
    'signatures',
    'base with a thief who calls himself base'
);

## content ##
my $good = snap( $id1, 2, \@all, \@keys, [qw| base auth |] );
( my $bent = $good ) =~ s|( laptop)\n|${1}s\n|;
refused( $one, $bent, 'bad_signature', 'a changed line' );
( my $other = $good ) =~ s|\Auser|user|;
$other =~ s|user ann|user bob|;
refused( $one, $other, 'user', 'somebody else' );
refused( $one,
    sign( ( $good =~ m{\A(.*?\n)sig }s )[0], qw| base auth laptop | ),
    'unknown_signer', 'a login key that signs along' );
my ($body) = $good =~ m{\A(.*?\n)sig }s;
my @line   = split m{^}m, $body;
refused( $one,
    sign( join( '', @line[ 0 .. 3, 5, 4, 6 .. $#line ] ), qw| base auth | ),
    'order', 'signers in another order' );
refused( $one, sign( "$body\n", qw| base auth | ),
    'encoding', 'an empty line' );
refused( $one, sign( $body =~ s|\n|\r\n|r, qw| base auth | ),
    'encoding', 'another line end' );
refused( $one, sign( $body =~ s|v1|v2|r, qw| base auth | ), 'label', 'v2' );
refused( $one, $good =~ s| ed25519 | fido2 |r,
    'signature_type', 'a type not known yet' );
refused( $one, $good . ( split m{^}m, $good )[-1],
    'encoding', 'a signature twice' );
refused( $one, 'x' x 70000 . "\n", 'too_large', 'far too much' );
refused( $one, '',                 'encoding',  'nothing' );

foreach my $bad (
    [   'weak_key',
        [ $who->('base') ],
        [ { %{ $key->('desk') }, 'pub' => "\1" . "\0" x 31 } ]
    ],
    [   'duplicate',
        [ $who->('base') ],
        [   $key->('desk'),
            { %{ $key->('extra') }, 'install' => $install{'desk'} }
        ]
    ],
    [ 'no_signer', [],                           [ $key->('desk') ] ],
    [ 'category',  [ $who->( 'base', 'king' ) ], [] ],
) {
    my ( $reason, $signers, $list ) = @{$bad};
    my $done = eval {
        snapshot_body(
            'user'      => 'ann',
            'signed_at' => $now,
            'previous'  => 'genesis',
            'signers'   => $signers,
            'keys'      => $list
        );
        1;
    };
    ok( !$done && $EVAL_ERROR =~ m|$reason|, "not made : $reason" )
        or print $EVAL_ERROR // '';
}

## time : five minutes of clock difference are fine, ten are not ##
my $minutes = sub {
    return snap( $id1, 1000 + 60 * 4200 * shift,
        \@all, \@keys, [qw| base auth |] );
};
ok( ref snapshot_apply( $one, $minutes->(2), $now ), 'two minutes ahead' );
refused( $one, $minutes->(10), 'time', 'ten minutes ahead' );
refused( $one, $good, 'time',  'a host clock in 1970', 1 );
refused( $one, $good, 'clock', 'no clock',             '' );
refused( $one, snap( $id1, 1, \@all, \@keys, [qw| base auth |] ),
    'old', 'not later than the one before' );

## the chain ##
my $two = snapshot_apply( $one, $good, $now );
refused( $two, $good, 'same', 'the same again' );
refused( $two, $s1,   'same', 'an older one put back' );
my $s3 = snap( id($good), 3, [qw| base2 auth token |], \@keys,
    [qw| base auth base2 |] );
my $three = snapshot_apply( $two, $s3, $now );
my $s4    = snap( id($s3), 4, [qw| base2 auth token |], [qw| laptop bak |],
    [qw| base2 token |] );
ok( ref snapshot_apply( $three, $s4, $now ), 'the new base signs on' );
refused( $one, $s4, 'gap', 'a host that missed some' );
{
    my $state = $one;
    $state = snapshot_apply( $state, $ARG, $now ) for $good, $s3, $s4;
    ok( ref $state && logins($state) eq 'laptop', 'and it catches up' );
}

## two after the same one ##
my $rival = snap( $id1, 5, \@all, [qw| laptop bak extra |],
    [qw| auth token extra |] );
refused( $two,
    snap( $id1, 5, \@all, [qw| laptop bak extra |], [qw| base extra |] ),
    'signatures', 'a weaker rival changes nothing' );
my $fork = snapshot_apply( $two, $rival, $now );
ok( ref $fork && $fork->{'rival'} eq $rival, 'a full rival is noted' );
ok( logins($fork) eq logins($two),           'the host keeps what it had' );
refused( $fork, $rival, 'same', 'said once' );
refused( $fork, $good,  'same', 'the one it has' );
ok( flat( snapshot_apply( $fork, $s3, $now ) ) eq flat(
        snapshot_apply( snapshot_apply( $two, $s3, $now ), $rival, $now )
    ),
    'a rival cannot stop the chain, early or late the same'
);

## one signer takes a key out ##
my $r1   = remove( $id1, 'laptop', 'base' );
my $less = removal_apply( $one, $r1, $now );
ok( ref $less && logins($less) eq 'desk server', 'removed by base alone' );
refused( $less, $r1, 'same', 'again' );
my $r2 = remove( $id1, 'desk',   'token' );
my $r3 = remove( $id1, 'server', 'auth' );
my $ab = removal_apply( removal_apply( $one, $r2, $now ), $r3, $now );
my $ba = removal_apply( removal_apply( $one, $r3, $now ), $r2, $now );
ok( flat($ab) eq flat($ba), 'the order does not matter' );
refused( $one, remove( $id1, 'laptop', 'thief' ),
    'unknown_signer', 'a stranger removes' );
refused( $one, remove( $id1, 'laptop', 'laptop' ),
    'unknown_signer', 'a login key removes' );
refused( $one, remove( $id1, 'extra', 'base' ),
    'unknown_key', 'a key not there' );
refused( $one, remove( id($good), 'laptop', 'base' ),
    'gap', 'for another snapshot' );
refused( $one, $r1 =~ s|signed_at (\d)|signed_at 9|r, 'time', 'the future' );
refused( $one, $r1 =~ s|(signed_at \d+)\d|${1}9|r =~ s|99\n|98\n|r,
    'bad_signature', 'changed' );
refused( $one, $s1 =~ s|snapshot|removal|r, 'encoding', 'a snapshot as one' );
refused( $one,
    ( $r1 =~ m{\A(.*?\n)sig }s )[0] . ( $s1 =~ m{^(sig .*\n)}m )[0],
    'bad_signature', 'a signature made for a snapshot' );

## a thief of base can shut out, never let in, and it can be undone ##
my $hit = $one;
$hit = removal_apply( $hit, remove( $id1, $ARG, 'base' ), $now )
    for qw| laptop desk server bak |;
ok( logins($hit) eq '', 'one signer takes out every key' );
my $keep = snap( $id1, 60, \@all, \@keys, [qw| auth token |] );
ok( logins( snapshot_apply( $hit, $keep, $now ) ) eq '',
    'a snapshot that does not name it leaves a key removed'
);
my $back = snap( $id1, 60, [qw| base2 auth token |], \@keys,
    [qw| auth token base2 |], 'readmit' => [qw| laptop desk server |] );
my $healed = snapshot_apply( $hit, $back, $now );
ok( ref $healed && logins($healed) eq 'desk laptop server',
    'two others let them in again and replace base'
);
refused( $healed, $r1, 'readmitted', 'the old removal put back' );
refused(
    $healed,      remove( $id1, 'laptop', 'base', 900 ),
    'readmitted', 'nor can the stolen base remove them once more'
);
ok( logins( $healed, 'backup' ) eq '',
    'but one that was not let in again by name'
);
{
    my $drop  = snap( $id1, 60, \@all, ['desk'], [qw| base auth |] );
    my $again = snap( id($drop), 61, \@all, [qw| desk laptop |],
        [qw| base auth laptop |] );
    my $named = snap( id($drop), 61, \@all, [qw| desk laptop |],
        [qw| base auth laptop |], 'readmit' => ['laptop'] );
    my $without = snapshot_apply( $less, $drop, $now );
    ok( logins( snapshot_apply( $without, $again, $now ) ) eq 'desk',
        'left out and listed again : still removed' );
    ok( logins( snapshot_apply( $without, $named, $now ) ) eq 'desk laptop',
        'until it is named' );
}
refused(
    $one,
    snap(
        $id1,   2, [ @all, $who->( 'laptop', 'token' ) ],
        \@keys, [qw| base auth |]
    ),
    'no_proof',
    'a login key that shall sign now shows it can'
);
my $late = snapshot_apply( $one, $keep, $now );
ok( logins( removal_apply( $late, $r1, $now ) ) eq
        logins( snapshot_apply( $less, $keep, $now ) ),
    'removal before or after the snapshot : the same'
);

## for the one who signs ##
my $diff = snapshot_diff( snapshot_parse($s1), snapshot_parse($s4) );
ok( "@{ $diff->{'signer_gone'} }" eq pub('base')
        && "@{ $diff->{'signer_new'} }" eq pub('base2')
        && @{ $diff->{'key_gone'} } == 2
        && !@{ $diff->{'key_new'} },
    'the difference, for people'
);
my $wanted = signatures_wanted( snapshot_parse($s1), snapshot_parse($s3) );
ok( $wanted->{'categories'} == 2 && "@{ $wanted->{'proof'} }" eq pub('base2'),
    'what still has to be collected'
);

## the rest of the refusals, on lines written by hand ##
my $line_of = sub {
    my ( $name, $role, $install ) = @ARG;
    return "key $install $role " . b32( pub($name) ) . " x\n";
};
my $head = join "\n", 'p7 key snapshot v1', 'user ann', "signed_at $now",
    "previous $id1", 'signer base base ' . b32( pub('base') ), '';
my $hand = sub { return sign( join( '', $head, @ARG ), qw| base auth | ) };
refused( $one, $hand->( $line_of->( 'desk', 'king', 'A' x 26 ) ),
    'role', 'a role not known' );
refused(
    $one,
    $hand->(
        $line_of->( 'desk', 'login', 'A' x 26 ),
        'readmit ' . b32( pub('extra') ) . "\n"
    ),
    'readmit',
    'let in again, but not listed'
);
refused( $one,
    $hand->( 'key ' . 'A' x 26 . ' login ' . b32( "\0" x 32 ) . " x\n" ),
    'weak_key', 'a key everybody can sign for' );
refused(
    $one,
    sign(
        $head
            =~ s|(signer base base \S+\n)|"signer base authorize " . b32( pub('auth') ) . "\n$1"|er,
        qw| base auth |
    ),
    'duplicate',
    'two signers of one name'
);
refused( $one, join( '', map {"x $ARG\n"} 1 .. 600 ),
    'too_large', 'too many lines' );
refused(
    $one,
    $body
        . join( '', map { 'sig ' . 'A' x 52 . " ed25519 x$ARG\n" } 1 .. 600 ),
    'too_large',
    'too many signatures'
);

## the key 'M' x 32 and the same one with a point of order eight added ##
{
    my @spelled = map { unb32($ARG) }
        'MKTBDNDS3CNQ4X6JHQDJXH3QBNGFKLKVXQHIPNLABDXRPNVSX27A',
        'D7IFHUKZNGZWM7Q4BIXGIBLUC547TS6DCXDQ6VADSEYKUMZJZ3HQ';
    my @twice = (
        { %{ $key->('desk') },  'pub' => $spelled[0] },
        { %{ $key->('extra') }, 'pub' => $spelled[1] }
    );
    ok( !eval {
            snapshot_body(
                'user'      => 'ann',
                'signed_at' => $now,
                'previous'  => $id1,
                'signers'   => [ $who->('base') ],
                'keys'      => \@twice
            );
            1;
        }
            && $EVAL_ERROR =~ m|duplicate|,
        'not made : one key in two spellings'
    );
    my $wire = snapshot_wire(
        $head . join(
            '',
            sort map {
                "key $ARG->{'install'} login " . b32( $ARG->{'pub'} ) . " x\n"
            } @twice
        ),
        { map { $ARG => 'x' x 64 } pub('base'), pub('auth'), @spelled }
    );
    no warnings qw| redefine once |;
    local *AMOS7::KeySnapshot::verify = sub { return 1 };
    refused( $one, $wire, 'duplicate', 'one key in two spellings' );
}

foreach my $bad (
    [ 'ann', "\0" x 32,   'weak_key' ],
    [ 'ann', 'x',         'weak_key' ],
    [ 'a b', pub('base'), 'user' ]
) {
    ok( !eval { genesis_state( @{$bad}[ 0, 1 ] ); 1 }
            && $EVAL_ERROR =~ m|$bad->[2]|,
        "no pin state : $bad->[2]"
    );
}
my $broken = { %{$two}, 'chain' => [ 'x', $two->{'chain'}[1] ] };
refused( $broken, $rival, 'gap', 'a broken chain' );
refused( $broken, $r1,    'gap', 'a broken chain, removal' );
refused(
    $two,  snap( $id1, 1, \@all, ['desk'], [qw| base auth |] ),
    'old', 'a rival not later than the parent'
);
refused( $one, $r1, 'clock', 'a removal without a clock', '' );
refused( $one, $r1 =~ s|user ann|user bob|r, 'user', 'a removal for bob' );
refused(
    $pin,  remove( $id1, 'base', 'base' ),
    'gap', 'a removal ahead of its snapshot'
);
refused( $one, $r1 . ( $r2 =~ m{^(sig .*\n)}m )[0],
    'signatures', 'a removal signed twice' )
    if $r1 =~ m{^(sig .*)}m and $1 lt( $r2 =~ m{^(sig .*)}m )[0];
refused( $one, $r2 . ( $r1 =~ m{^(sig .*\n)}m )[0],
    'signatures', 'a removal signed twice' )
    if $r2 =~ m{^(sig .*)}m and $1 lt( $r1 =~ m{^(sig .*)}m )[0];
refused( $one, $r1 =~ s|^sig .*\n||mr, 'signatures', 'a removal unsigned' );
ok( !ref removal_parse( $r1 =~ s|remove .*|remove x|r ), 'a bent removal' );

## every byte of a snapshot counts ##
my $taken = 0;
foreach my $place ( map { int( rand length $good ) } 1 .. 200 ) {
    my $try = $good;
    substr( $try, $place, 1 )
        = chr( ord( substr $try, $place, 1 ) ^ ( 1 + int rand 127 ) );
    $taken++ if ref snapshot_apply( $one, $try, $now );
}
ok( !$taken, '200 changed bytes, none taken' ) or say "taken $taken";

## a broken state accepts nobody ##
ok( !@{ accepted_keys( { %{$one}, 'chain' => ['x'] }, 'login' ) },
    'a broken state lets nobody in' );
refused( { %{$one}, 'chain' => ['x'] }, $good, 'gap', 'and takes nothing' );

## two for the same key, after different snapshots ##
{
    my $newer = remove( id($good), 'laptop', 'auth' );
    my $ab = removal_apply( removal_apply( $two, $r1, $now ), $newer, $now );
    my $b  = removal_apply( $two,                             $newer, $now );
    ok( ref $ab && flat($ab) eq flat($b),
        'the one for the later snapshot stays'
    );
    refused( $b, $r1, 'same', 'and the earlier one adds nothing' );
}

## back from disk : checked from the pin on ##
my $full
    = removal_apply(
    snapshot_apply( snapshot_apply( $two, $s3, $now ), $rival, $now ),
    $r1, $now );
ok( flat( state_load( 'ann', pub('base'), $full ) ) eq flat($full),
    'stored and loaded : the same' );
ok( state_load( 'ann', pub('base2'), $full ) eq 'signatures',
    'below another pin' );
foreach my $change (
    [   'signatures',
        'a line changed on disk',
        sub { $ARG[0]{'chain'}[1] =~ s|^sig [^\n]*\n\z||m }
    ],
    [   'gap',
        'one missing in between',
        sub { splice @{ $ARG[0]{'chain'} }, 1, 1 }
    ],
    [   'bad_signature',
        'a removal made up',
        sub {
            $_->{'wire'} =~ s|(signed_at \d+)\d|${1}1|
                for values %{ $ARG[0]{'removed'} };
        }
    ],
) {
    my ( $reason, $label, $do ) = @{$change};
    my $copy = eval flat($full);
    $do->($copy);
    my $got = state_load( 'ann', pub('base'), $copy );
    ok( !ref $got && $got eq $reason, "$label : $reason" )
        or say '        got ', ref $got ? 'a state' : $got;
}

## the same objects in any order make the same host [ model by review ] ##
srand 17122026;
my $named = snap( id($s3), 9, [qw| base2 auth token |], \@keys,
    [qw| base2 auth |], 'readmit' => [qw| laptop |] );
my @removal = (
    $r1, $r2, $r3,
    remove( id($good), 'laptop', 'auth' ),
    remove( id($s3),   'bak',    'base2' ),
    remove( $id1,      'laptop', 'token', 70 )
);
my $deliver = sub {
    my @order = @ARG;
    my $state = $pin;
    foreach ( 1 .. 4 ) {    ## what came too early is asked for again ##
        foreach my $wire (@order) {
            my $result = (
                $wire =~ m{\A[^\n]*removal}
                ? \&removal_apply
                : \&snapshot_apply
            )->( $state, $wire, $now );
            $state = $result if ref $result;
        }
    }
    return $state;
};
my ( $different, $split, $alarmed ) = ( 0, 0, 0 );
my $expected = flat( $deliver->( $s1, $good, $s3, $named, @removal ) );
foreach ( 1 .. 60 ) {
    my @object = sort { rand() <=> 0.5 } $s1, $good, $s3, $named, @removal;
    @object = map { splice @object, rand @object, 1 } 1 .. @object;
    $different++ if flat( $deliver->(@object) ) ne $expected;
    @object = map { splice @object, rand @object, 1 } 1 .. @object;
    splice @object, rand @object, 0, $rival;
    my $state = $deliver->(@object);
    $alarmed++ if defined $state->{'rival'};
    $split++
        if $state->{'chain'}[1] eq $good
        and flat( { %{$state}, 'rival' => undef } ) ne $expected;
}
ok( !$different,    '60 orders, one result' ) or say "different $different";
ok( $alarmed == 60, 'with a rival every host raises the alarm' );
ok( !$split,        'and those on the same branch are the same' );

say sprintf "\npassed : %d  failed : %d", $pass, $fail;
exit( $fail ? 1 : 0 );

#,,,.,.,,,,,.,,..,,.,,...,,,.,,,,,,.,,,.,,..,,..,,...,...,,,,,,,,,.,,,...,...,
#MJYXEX7DT7PJ5SL5BWOYXJ3FZUVCTAI5OGIX4346EUJMPGVAY2DVA3HCFLNJWWGR5V73Y5I36WWUY
#\\\|SK5KHXJC34TQNGSNW5ER4RCLYNTXOXMU46JQ4EIJVW63372C27E \ / AMOS7 \ YOURUM ::
#\[7]DEJVALTCLVKBKQAPIWNCB66GTSB56Q5AIOUK5SXJXHKOELLAOYCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
