#!/usr/bin/env perl

use v5.32.0;
use strict;
use English;
use warnings;

## durable pins, statement catch-up, evidence, corruption and writer crashes.

use FindBin qw| $RealBin |;
use lib "$RealBin/../../data/lib-path/pm";
use File::Temp                    qw| tempdir |;
use AMOS7::KeySuccession          qw| build_statement statement_id GENESIS |;
use AMOS7::KeySuccession::Accept  qw| accepted_keys DAY |;
use AMOS7::KeySuccession::Witness qw| witness_pin witness_anchor witness_load
    witness_apply witness_decide witness_seen witness_forget witness_head witness_path
    MAX_REFUSALS MAX_CONFLICTS SEEN_INTERVAL |;
use AMOS7::N7FS::Sign qw| seed_signer new_seed |;

my ( $pass, $fail ) = ( 0, 0 );

sub ok ($$) {
    my ( $condition, $label ) = @_;
    $condition ? $pass++ : $fail++;
    say $condition ? 'ok   - ' : 'FAIL - ', $label;
}

sub refused ($$) {
    my ( $code, $pattern ) = @_;
    my $result = eval { $code->(); 1 };
    my $error  = $EVAL_ERROR // '';
    say "       unexpected refusal result : $error"
        if $result or $error !~ $pattern;
    return ( not $result and $error =~ $pattern ) ? 1 : 0;
}

sub read_bytes {
    my $path = shift;
    open my $fh, '<:raw', $path or die "read $path : $OS_ERROR\n";
    local $INPUT_RECORD_SEPARATOR;
    my $bytes = <$fh>;
    close $fh or die "close $path : $OS_ERROR\n";
    return $bytes;
}

sub write_bytes {
    my ( $path, $bytes ) = @_;
    open my $fh, '>:raw', $path or die "write $path : $OS_ERROR\n";
    print {$fh} $bytes or die "print $path : $OS_ERROR\n";
    close $fh          or die "close $path : $OS_ERROR\n";
    return;
}

sub new_store {
    return tempdir(
        'key-succession-witness-XXXXXX',
        'TMPDIR'  => 1,
        'CLEANUP' => 1
    );
}

my @keys     = map { seed_signer( new_seed() ) } 0 .. 6;
my %identity = (
    'identity' => 'alice@example',
    'key_role' => 'user.auth',
);

sub rotation {
    my ( $old, $new, $sequence, $previous, %over ) = @_;
    return build_statement(
        'old_signer'     => $old,
        'new_signer'     => $new,
        'identity'       => $identity{'identity'},
        'key_role'       => $identity{'key_role'},
        'sequence'       => $sequence,
        'previous'       => $previous,
        'valid_from'     => 100 + $sequence,
        'old_auth_until' => 200 + $sequence,
        'issued_at'      => 100 + $sequence,
        'reason'         => 'manual',
        %over,
    );
}

my $directory = new_store();
my $path      = witness_path( 'directory' => $directory, %identity );
ok( index( $path, "$directory/" ) == 0
        && $path =~ m|/[A-Z2-7]{77}\.witness\z|,
    'the store name is a bounded digest below the caller directory'
);
my $other_role_path = witness_path(
    'directory' => $directory,
    'identity'  => $identity{'identity'},
    'key_role'  => 'cube.server',
);
ok( $other_role_path ne $path,
    'a different role has a different store file' );
ok( refused(
        sub {
            witness_path(
                'directory' => $directory,
                'identity'  => '../../outside',
                'key_role'  => 'user.auth',
            );
        },
        qr|invalid identity|
    ),
    'a path-like identity is refused before a file name is built'
);
ok( refused(
        sub {
            witness_apply(
                'without_waiting' => 1,
                'directory'       => $directory,
                %identity,
                'statement' => '',
                'now'       => 150,
            );
        },
        qr|no explicit pin|
    ),
    'nothing is accepted or pinned on first sight'
);

my $pinned = witness_pin(
    'directory' => $directory,
    %identity,
    'current_pub' => $keys[0]->public,
);
my $head = witness_head($pinned);
ok( $head->{'sequence'} eq '0' && $head->{'id'} eq GENESIS,
    'explicit pinning creates the genesis head'
);
ok( ( ( CORE::stat $path )[2] & 0777 ) == 0600,
    'the durable state has mode 0600'
);
my $pin_bytes = read_bytes($path);
my $same_pin  = witness_pin(
    'directory' => $directory,
    %identity,
    'current_pub' => $keys[0]->public,
);
ok( read_bytes($path) eq $pin_bytes
        && witness_head($same_pin)->{'id'} eq GENESIS,
    'repeating the same explicit pin does not rewrite it'
);
ok( refused(
        sub {
            witness_pin(
                'directory' => $directory,
                %identity,
                'current_pub' => $keys[1]->public,
            );
        },
        qr|existing pin is never replaced|
        )
        && $pinned->{'pin_pub'} eq $keys[0]->public,
    'an existing pin refuses a replacement key'
);

my @wires;
my $previous = GENESIS;
foreach my $sequence ( 1 .. 3 ) {
    my $wire = rotation( $keys[ $sequence - 1 ],
        $keys[$sequence], $sequence, $previous );
    push @wires, $wire;
    $previous = statement_id($wire);
}
my $bad_four = rotation( $keys[3], $keys[4], 4, GENESIS );
my $applied  = witness_apply(
    'without_waiting' => 1,
    'directory'       => $directory,
    %identity,
    'statements' => [ @wires, $bad_four ],
    'now'        => 150,
);
ok( $applied->{'accepted'} == 3
        && $applied->{'failure'}{'reason'} eq 'previous'
        && $applied->{'failure'}{'step'} == 4
        && $applied->{'failure'}{'sequence'} eq '4'
        && $applied->{'failure'}{'id'} eq statement_id($bad_four),
    'a failing chain step is named after the verified prefix is kept'
);
my $loaded = witness_load( 'directory' => $directory, %identity );
ok( witness_head($loaded)->{'sequence'} eq '3'
        && witness_head($loaded)->{'id'} eq statement_id( $wires[2] ),
    'the verified prefix survives reopening after the later failure'
);
ok( join( '', $loaded->{'statements'}->@* ) eq join( '', @wires )
        && $loaded->{'statements'}->@* == 3,
    'every accepted statement is retained in full canonical wire form'
);

my $catchup_directory = new_store();
witness_pin(
    'directory' => $catchup_directory,
    %identity,
    'current_pub' => $keys[0]->public,
);
my $caught_up = witness_apply(
    'without_waiting' => 1,
    'directory'       => $catchup_directory,
    %identity,
    'statements' => $loaded->{'statements'},
    'now'        => 150,
);
ok( $caught_up->{'accepted'} == 3
        && witness_head($caught_up)->{'id'} eq witness_head($loaded)->{'id'},
    'another explicitly pinned receiver catches up from retained statements'
);

my $replayed = witness_apply(
    'without_waiting' => 1,
    'directory'       => $directory,
    %identity,
    'statement' => $wires[2],
    'now'       => 10000,
);
ok( $replayed->{'accepted'} == 1
        && !$replayed->{'changed'}
        && witness_head($replayed)->{'sequence'} eq '3',
    'replaying the current statement is idempotent after reopening'
);
my $old_replay = witness_apply(
    'without_waiting' => 1,
    'directory'       => $directory,
    %identity,
    'statement' => $wires[1],
    'now'       => 150,
);
ok( $old_replay->{'changed'}
        && $old_replay->{'failure'}{'reason'} eq 'old_sequence'
        && witness_head($old_replay)->{'sequence'} eq '3',
    'an old statement is a bounded refusal and cannot roll back the head'
);
my $old_replay_again = witness_apply(
    'without_waiting' => 1,
    'directory'       => $directory,
    %identity,
    'statement' => $wires[1],
    'now'       => 151,
);
ok( !$old_replay_again->{'changed'}
        && $old_replay_again->{'refusals'}->@* == 2,
    'replaying a known refusal does not rewrite or duplicate it'
);
say '       refusal count ', scalar $old_replay_again->{'refusals'}->@*
    if $old_replay_again->{'refusals'}->@* != 2;

witness_load( 'directory' => $directory, %identity );
my $equivocation = rotation(
    $keys[2], $keys[6], 3,
    statement_id( $wires[1] ),
    'reason' => 'recovery',
);
my $found = witness_apply(
    'without_waiting' => 1,
    'directory'       => $directory,
    %identity,
    'statement' => $equivocation,
    'now'       => 150,
);
ok( $found->{'failure'}{'reason'} eq 'equivocation'
        && $found->{'changed'}
        && $found->{'failure'}{'id'} eq statement_id($equivocation),
    'a second signed successor is recorded as equivocation'
);
my $with_evidence = witness_load( 'directory' => $directory, %identity );
my $evidence      = $with_evidence->{'equivocations'}{'3'};
ok( ref $evidence eq 'ARRAY'
        && $evidence->@* == 2
        && $evidence->[0] eq $wires[2]
        && $evidence->[1] eq $equivocation,
    'both equivocating statements survive a restart as evidence'
);
ok( exists $with_evidence->{'state'}{'equivocation'}{'3'},
    'the replayed state durably refuses the equivocated sequence'
);
my $evidence_before = read_bytes($path);
my $evidence_replay = witness_apply(
    'without_waiting' => 1,
    'directory'       => $directory,
    %identity,
    'statement' => $equivocation,
    'now'       => 150,
);
ok( !$evidence_replay->{'changed'}
        && $evidence_replay->{'failure'}{'reason'} eq 'equivocation'
        && read_bytes($path) eq $evidence_before,
    'replaying known evidence does not rewrite or duplicate it'
);

my $concurrent_directory = new_store();
witness_pin(
    'directory' => $concurrent_directory,
    %identity,
    'current_pub' => $keys[0]->public,
);
my $first_a = rotation( $keys[0], $keys[1], 1, GENESIS );
my $first_b
    = rotation( $keys[0], $keys[2], 1, GENESIS, 'reason' => 'scheduled' );
pipe my $gate_read, my $gate_write or die "gate pipe : $OS_ERROR\n";
my @children;

foreach my $wire ( $first_a, $first_b ) {
    my $pid = fork;
    die "fork : $OS_ERROR\n" if not defined $pid;
    if ( $pid == 0 ) {
        close $gate_write;
        my $start = '';
        sysread $gate_read, $start, 1;
        close $gate_read;
        my $ok = eval {
            witness_apply(
                'without_waiting' => 1,
                'directory'       => $concurrent_directory,
                %identity,
                'statement' => $wire,
                'now'       => 150,
            );
            1;
        };
        exit( $ok ? 0 : 1 );
    }
    push @children, $pid;
}
close $gate_read;
print {$gate_write} 'xx' or die "start writers : $OS_ERROR\n";
close $gate_write;
my $writers_ok = 1;
foreach my $pid (@children) {
    waitpid $pid, 0;
    $writers_ok = 0 if $CHILD_ERROR != 0;
}
my $concurrent = witness_load(
    'directory' => $concurrent_directory,
    %identity
);
my $concurrent_evidence = $concurrent->{'equivocations'}{'1'};
ok( $writers_ok
        && witness_head($concurrent)->{'sequence'} eq '1'
        && $concurrent->{'statements'}->@* == 1
        && ref $concurrent_evidence eq 'ARRAY'
        && $concurrent_evidence->@* == 2
        && join( '', sort @{$concurrent_evidence} ) eq
        join( '', sort ( $first_a, $first_b ) ),
    'two simultaneous successors serialize to one head and two evidence wires'
);

my $crash_directory = new_store();
witness_pin(
    'directory' => $crash_directory,
    %identity,
    'current_pub' => $keys[0]->public,
);
witness_apply(
    'without_waiting' => 1,
    'directory'       => $crash_directory,
    %identity,
    'statement' => $first_a,
    'now'       => 150,
);
my $second    = rotation( $keys[1], $keys[2], 2, statement_id($first_a) );
my $crash_pid = fork;
die "crash fork : $OS_ERROR\n" if not defined $crash_pid;

if ( $crash_pid == 0 ) {
    local $AMOS7::KeySuccession::Witness::BEFORE_RENAME = sub {
        kill 'KILL', $PROCESS_ID;
        exit 127;
    };
    witness_apply(
        'without_waiting' => 1,
        'directory'       => $crash_directory,
        %identity,
        'statement' => $second,
        'now'       => 150,
    );
    exit 127;
}
waitpid $crash_pid, 0;
ok( ( $CHILD_ERROR & 127 ) == 9,
    'the crash test killed the writer between sync and rename' );
my $after_crash = witness_load(
    'directory' => $crash_directory,
    %identity
);
ok( witness_head($after_crash)->{'sequence'} eq '1'
        && $after_crash->{'statements'}->@* == 1
        && $after_crash->{'statements'}[0] eq $first_a,
    'a kill before rename leaves the complete old state active'
);
my $crash_path = witness_path(
    'directory' => $crash_directory,
    %identity
);
my @temporary = glob "$crash_path.tmp*";
ok( @temporary == 1 && ( ( CORE::stat $temporary[0] )[2] & 0777 ) == 0600,
    'the interrupted temporary file is same-directory and mode 0600'
);
my $after_retry = witness_apply(
    'without_waiting' => 1,
    'directory'       => $crash_directory,
    %identity,
    'statement' => $second,
    'now'       => 150,
);
ok( !$after_retry->{'failure'}
        && witness_head($after_retry)->{'sequence'} eq '2'
        && $after_retry->{'statements'}->@* == 2,
    'a later writer ignores crash debris and publishes the complete new state'
);

sub damaged_store {
    my $dir = new_store();
    witness_pin(
        'directory' => $dir,
        %identity,
        'current_pub' => $keys[0]->public,
    );
    witness_apply(
        'without_waiting' => 1,
        'directory'       => $dir,
        %identity,
        'statement' => $first_a,
        'now'       => 150,
    );
    return ( $dir, witness_path( 'directory' => $dir, %identity ) );
}

my ( $damaged_directory, $damaged_path ) = damaged_store();
my $damaged_bytes = read_bytes($damaged_path);
substr( $damaged_bytes, 100, 1 )
    = substr( $damaged_bytes, 100, 1 ) eq 'A' ? 'B' : 'A';
write_bytes( $damaged_path, $damaged_bytes );
ok( refused(
        sub {
            witness_apply(
                'without_waiting' => 1,
                'directory'       => $damaged_directory,
                %identity,
                'statement' => $first_a,
                'now'       => 150,
            );
        },
        qr|checksum|,
        )
        && witness_head(
        witness_load( 'directory' => $directory, %identity ) )->{'sequence'}
        eq '3',
    'a damaged file is refused and never reopened as an empty old-key state'
);

my ( $truncated_directory, $truncated_path ) = damaged_store();
write_bytes( $truncated_path, substr( read_bytes($truncated_path), 0, -30 ) );
ok( refused(
        sub { witness_load( 'directory' => $truncated_directory, %identity ) }
        ,
        qr|truncated|,
    ),
    'a truncated file is refused with a reason'
);

my ( $version_directory, $version_path ) = damaged_store();
my $version_bytes = read_bytes($version_path);
$version_bytes =~ s|witness v2|witness v3|;
write_bytes( $version_path, $version_bytes );
ok( refused(
        sub { witness_load( 'directory' => $version_directory, %identity ) },
        qr|unknown store version|,
    ),
    'an unknown store version is refused with a reason'
);

my ( $link_directory, $link_path ) = damaged_store();
unlink $link_path or die "unlink symlink fixture : $OS_ERROR\n";
symlink $path, $link_path or die "symlink fixture : $OS_ERROR\n";
ok( refused(
        sub { witness_load( 'directory' => $link_directory, %identity ) },
        qr|symlink|,
    ),
    'a symlinked store file is refused with a reason'
);

my ( $pin_damage_directory, $pin_damage_path ) = damaged_store();
write_bytes( $pin_damage_path, "damaged\n" );
ok( refused(
        sub {
            witness_pin(
                'directory' => $pin_damage_directory,
                %identity,
                'current_pub' => $keys[0]->public,
            );
        },
        qr|damaged store label|,
    ),
    'explicit pinning cannot replace a damaged existing state'
);

## leftovers, vanished stores, weak keys ##
sub pinned_store {
    my $key   = shift;
    my %store = ( 'directory' => new_store(), %identity );
    witness_pin( %store, 'current_pub' => $key->public );
    return %store;
}
{
    my %store = ( 'directory' => new_store(), %identity );
    write_bytes( witness_path(%store) . '.tmp', 'left by a crash' );
    ok( eval { witness_pin( %store, 'current_pub' => $keys[0]->public ); 1 }
            && !-e witness_path(%store) . '.tmp',
        'a leftover temporary file does not block the store'
    );

    my $link = new_store() . '/link';
    symlink new_store(), $link or die "symlink : $OS_ERROR\n";
    my %linked = ( 'directory' => $link, %identity );
    ok( eval { witness_pin( %linked, 'current_pub' => $keys[0]->public ); 1 },
        'a directory reached by a symlink works'
    );

    my $empty   = new_store();
    my %unknown = ( 'directory' => $empty, %identity );
    ok( refused(
            sub { witness_pin( %unknown, 'current_pub' => "\0" x 32 ) },
            qr|weak|
        ),
        'a weak key is not pinned'
    );
    my $refused
        = refused( sub { witness_load(%unknown) }, qr|no explicit pin| );
    my @left = glob "$empty/*";
    ok( $refused && !@left, 'asking for an unknown identity leaves no file' );

    my %gone = pinned_store( $keys[0] );
    unlink witness_path(%gone) or die "unlink : $OS_ERROR\n";
    ok( refused(
            sub { witness_pin( %gone, 'current_pub' => $keys[0]->public ) },
            qr|is missing|
        ),
        'a vanished store is not pinned anew with an old key'
    );

    my %back = pinned_store( $keys[0] );
    ( my $lock = witness_path(%back) ) =~ s|witness\z|lock|;
    unlink $lock or die "unlink : $OS_ERROR\n";
    ok( witness_head( witness_load(%back) )->{'sequence'} == 0 && -s $lock,
        'a store brought back without its lock file works' );
}

## later anchors, receiver time, decisions, and branch selection ##
{
    my $anchor = witness_anchor(
        %identity,
        'current_pub' => $keys[1]->public,
        'statement'   => $second,
    );
    ok( $anchor->{'sequence'} eq '2'
            && $anchor->{'previous'} eq statement_id($first_a),
        'a verified statement builds the later pin anchor'
    );
    ok( refused(
            sub {
                witness_anchor(
                    %identity,
                    'current_pub' => $keys[0]->public,
                    'statement'   => $second,
                );
            },
            qr|old key is not the pin|
        ),
        'an anchor cannot be built from another key\'s statement'
    );
    my %later = ( 'directory' => new_store(), %identity );
    witness_pin( %later, 'current_pub' => $keys[1]->public, %{$anchor} );
    my $later = witness_apply(
        'without_waiting' => 1,
        %later,
        'statement' => $second,
        'now'       => 150,
    );
    my $later_loaded = witness_load(%later);
    ok( witness_head($later_loaded)->{'sequence'} eq '2'
            && $later_loaded->{'anchor_sequence'} eq '2'
            && $later_loaded->{'steps'}[0]{'at'} eq '150'
            && $later_loaded->{'last_seen'} eq '150',
        'the later anchor and receiver time survive a reload'
    );
    my $later_replay = witness_apply(
        'without_waiting' => 1,
        %later,
        'statement' => $second,
        'now'       => 151,
    );
    ok( $later_replay->{'accepted'} == 1
            && !$later_replay->{'changed'}
            && $later_replay->{'last_seen'} eq '150',
        'a replay adds no event and does not lower or rewrite receiver time'
    );

    my %decided = ( 'directory' => new_store(), %identity );
    witness_pin( %decided, 'current_pub' => $keys[0]->public );
    witness_apply(
        %decided,
        'without_waiting' => 1,
        'statement'       => $first_a,
        'now'             => 150
    );
    witness_decide(
        %decided,
        'action'   => 'confirm',
        'sequence' => 1,
        'now'      => 160
    );
    my $late = witness_apply(
        %decided,
        'without_waiting' => 1,
        'statement'       => $first_b,
        'now'             => 161
    );
    my $decided = witness_load(%decided);
    ok( $decided->{'decisions'}->@* == 1
            && $decided->{'conflicts'}{'1'}{'status'} eq 'late'
            && !exists $decided->{'state'}{'equivocation'}{'1'},
        'confirmation is durable and later evidence changes no accepted head'
    );
    ok( refused(
            sub {
                witness_decide(
                    %decided,
                    'action'   => 'confirm',
                    'sequence' => 0,
                    'now'      => 162
                );
            },
            qr|newest step|
        ),
        'confirmation is limited to the newest retained step'
    );
    witness_decide( %decided, 'action' => 'pin-only', 'now' => 163 );
    witness_decide( %decided, 'action' => 'follow',   'now' => 164 );
    my $followed = witness_load(%decided);
    ok( join( ' ', map { $_->{'action'} } $followed->{'decisions'}->@* ) eq
            'confirm pin-only follow',
        'pin-only and follow are separate durable admin events'
    );

    foreach my $side (qw| original second |) {
        my %branch = ( 'directory' => new_store(), %identity );
        witness_pin( %branch, 'current_pub' => $keys[0]->public );
        witness_apply(
            %branch,
            'without_waiting' => 1,
            'statement'       => $first_a,
            'now'             => 150
        );
        witness_apply(
            %branch,
            'without_waiting' => 1,
            'statement'       => $first_b,
            'now'             => 151
        );
        witness_apply(
            %branch,
            'without_waiting' => 1,
            'statement'       => $second,
            'now'             => 152
        );
        witness_decide(
            %branch,
            'action' => 'use-key',
            'id' => statement_id( $side eq 'original' ? $first_a : $first_b ),
            'now' => 153,
        );
        my $chosen = witness_load(%branch);
        ok( $chosen->{'conflicts'}{'1'}{'status'} eq 'chosen'
                && $chosen->{'statements'}->@*
                == ( $side eq 'original' ? 2 : 1 )
                && witness_head($chosen)->{'id'} eq
                statement_id( $side eq 'original' ? $second : $first_b ),
            "use-key chooses the $side successor and reloads the right branch"
        );

        if ( $side eq 'second' ) {
            my $continued
                = rotation( $keys[2], $keys[3], 2, statement_id($first_b) );
            my $next = witness_apply(
                %branch,
                'without_waiting' => 1,
                'statement'       => $continued,
                'now'             => 154
            );
            ok( !$next->{'failure'}
                    && witness_head($next)->{'sequence'} eq '2'
                    && $next->{'steps'}->@* == 2,
                'the discarded later step is '
                    . 'replaced by one on the chosen branch'
            );
        }
    }

    my %seen = ( 'directory' => new_store(), %identity );
    witness_pin( %seen, 'current_pub' => $keys[0]->public );
    my $seen_path   = witness_path(%seen);
    my $seen_before = read_bytes($seen_path);
    my $early       = witness_seen( %seen, 'now' => 100 );
    ok( !$early->{'changed'} && read_bytes($seen_path) eq $seen_before,
        'receiver time alone is not written before thirteen hours'
    );
    my $seen = witness_seen( %seen, 'now' => SEEN_INTERVAL );
    my $down = witness_seen( %seen, 'now' => 100 );
    ok( $seen->{'changed'}
            && !$down->{'changed'}
            && witness_load(%seen)->{'last_seen'} eq SEEN_INTERVAL,
        'the receiver clock watermark writes '
            . 'at the interval and never goes down'
    );
}

## unique refusals and active conflicts have hard retained limits ##
{
    my %flood = ( 'directory' => new_store(), %identity );
    witness_pin( %flood, 'current_pub' => $keys[0]->public );
    foreach my $at ( 0 .. MAX_REFUSALS + 7 ) {
        my $bad = rotation( $keys[0], $keys[1], 1, statement_id($first_a),
            'issued_at' => 1000 + $at );
        witness_apply(
            %flood,
            'without_waiting' => 1,
            'statement'       => $bad,
            'now'             => 200 + $at
        );
    }
    my $flood = witness_load(%flood);
    my $refusal_events
        = grep { $_->{'type'} eq 'refusal' } $flood->{'events'}->@*;
    ok( $flood->{'refusals'}->@* == MAX_REFUSALS
            && $refusal_events == MAX_REFUSALS,
        'unique persisted refusals are bounded on disk and after reload'
    );

    my @many = map { seed_signer( new_seed() ) } 0 .. 2 * MAX_CONFLICTS + 3;
    my %many = ( 'directory' => new_store(), %identity );
    witness_pin( %many, 'current_pub' => $many[0]->public );
    my $previous = GENESIS;
    foreach my $sequence ( 1 .. MAX_CONFLICTS + 1 ) {
        my $original = rotation( $many[ $sequence - 1 ],
            $many[$sequence], $sequence, $previous );
        my $alternate = rotation(
            $many[ $sequence - 1 ],
            $many[ $sequence + MAX_CONFLICTS + 1 ],
            $sequence, $previous, 'reason' => 'recovery'
        );
        witness_apply(
            %many,
            'without_waiting' => 1,
            'statement'       => $original,
            'now'             => 150
        );
        witness_apply(
            %many,
            'without_waiting' => 1,
            'statement'       => $alternate,
            'now'             => 151
        );
        $previous = statement_id($original);
    }
    my $many = witness_load(%many);
    ok( keys( $many->{'conflicts'}->%* ) == MAX_CONFLICTS
            && $many->{'refusals'}->@* == 1
            && $many->{'refusals'}[0]{'reason'} eq 'conflict-limit',
        'active conflict evidence stops growing at its hard limit'
    );
}

## a crash on either side of publication leaves one complete state ##
foreach my $point (qw| before-write after-rename |) {
    my %crash = ( 'directory' => new_store(), %identity );
    witness_pin( %crash, 'current_pub' => $keys[0]->public );
    witness_apply(
        %crash,
        'without_waiting' => 1,
        'statement'       => $first_a,
        'now'             => 150
    );
    my $pid = fork;
    die "publication crash fork : $OS_ERROR\n" if not defined $pid;
    if ( $pid == 0 ) {
        my $stop = sub { kill 'KILL', $PROCESS_ID; exit 127; };
        if ( $point eq 'before-write' ) {
            local $AMOS7::KeySuccession::Witness::BEFORE_WRITE = $stop;
            witness_decide( %crash, 'action' => 'follow', 'now' => 160 );
        } else {
            local $AMOS7::KeySuccession::Witness::AFTER_RENAME = $stop;
            witness_decide( %crash, 'action' => 'follow', 'now' => 160 );
        }
        exit 127;
    }
    waitpid $pid, 0;
    my $after = witness_load(%crash);
    ok( ( $CHILD_ERROR & 127 ) == 9
            && $after->{'decisions'}->@*
            == ( $point eq 'after-rename' ? 1 : 0 )
            && $after->{'statements'}->@* == 1,
        "a $point crash leaves one complete old or new state"
    );
}

## store and rule together, with real times ##
{
    my $t    = 1_800_000_000;
    my %auto = ( 'policy'    => { 'end' => 'auto' } );
    my %live = ( 'directory' => new_store(), %identity );
    my $made = sub {
        my ( $old, $new, $sequence, $previous, $at ) = @ARG;
        return rotation(
            @keys[ $old, $new ], $sequence, $previous,
            'valid_from'     => $at,
            'old_auth_until' => $at,
            'issued_at'      => $at
        );
    };
    my $view = sub {
        my ( $record, $now, $pin ) = @ARG;
        my $got = accepted_keys(
            'pin'    => $pin // $keys[0]->public,
            'record' => $record,
            'now'    => $now,
            %auto
        );
        my @which;
        foreach my $key ( $got->{'keys'}->@* ) {
            push @which,
                grep { $keys[$ARG]->public eq $key->{'pub'} } 0 .. $#keys;
        }
        return "@which $got->{'state'}";
    };
    witness_pin( %live, 'current_pub' => $keys[0]->public );
    ok( refused(
            sub {
                witness_apply(
                    %live,
                    'statement' => 'x',
                    'now'       => $t
                );
            },
            qr|needs the policy|
        ),
        'without the policy of the host nothing is applied'
    );
    my $one  = $made->( 0, 1, 1, GENESIS,            $t );
    my $two  = $made->( 1, 2, 2, statement_id($one), $t );
    my $both = witness_apply(
        %live, %auto,
        'statements' => [ $one, $two ],
        'now'        => $t
    );
    ok( $both->{'accepted'} == 1
            && $both->{'failure'}{'reason'} eq 'waiting'
            && $view->( witness_load(%live), $t ) eq '1 0 waiting',
        'a prepared chain takes one step, the first key stays'
    );
    my $days = sub { $t + shift() * DAY };
    my $soon = witness_apply(
        %live, %auto,
        'statement' => $two,
        'now'       => $days->(33)
    );
    ok( !$soon->{'accepted'}, 'a day too early for the second step' );
    witness_apply( %live, %auto, 'statement' => $two, 'now' => $days->(35) );
    ok( $view->( witness_load(%live), $days->(35) ) eq '2 1 waiting',
        'after the waiting time it is taken' );
    witness_seen( %live, 'now' => $days->(80) );
    ok( $view->( witness_load(%live), 0 ) eq '2 following',
        'a clock of 1970 brings no retired key back'
    );
    ok( witness_apply(
            %live, %auto,
            'now'       => 0,
            'statement' => $made->( 2, 3, 3, statement_id($two), 0 )
        )->{'failure'}{'reason'} eq 'clock',
        'and takes no step'
    );

    ## two reports against one step : the first one counts ##
    my %fight = ( 'directory' => new_store(), %identity );
    witness_pin( %fight, 'current_pub' => $keys[0]->public );
    witness_apply( %fight, %auto, 'statement' => $one, 'now' => $t );
    witness_apply(
        %fight, %auto,
        'now'       => $days->(1),
        'statement' => $made->( 0, 3, 1, GENESIS, $t )
    );
    foreach my $day ( 2, 75 ) {
        witness_apply(
            %fight, %auto,
            'now'       => $days->($day),
            'statement' => $made->( 0, 3 + $day % 3, 1, GENESIS, $t + $day )
        );
        ok( $view->( eval { witness_load(%fight) }, $days->(80) ) eq
                '0 conflict',
            "another report on day $day lifts nothing and breaks nothing"
        );
    }

    ## two at once : one step ##
    my %race = ( 'directory' => new_store(), %identity );
    witness_pin( %race, 'current_pub' => $keys[0]->public );
    foreach ( 1 .. 4 ) {
        next if fork // die "race fork : $OS_ERROR\n";
        eval {
            witness_apply(
                %race, %auto,
                'statements' => [ $one, $two ],
                'now'        => $t
            );
        };
        kill 'KILL', $PROCESS_ID;
    }
    1 while wait > 0;
    ok( witness_load(%race)->{'steps'}->@* == 1,
        'several callers at once take one step together'
    );

    ## starting over, also stopped in the middle ##
    my $pid = fork // die "forget fork : $OS_ERROR\n";
    if ( not $pid ) {
        local $AMOS7::KeySuccession::Witness::BEFORE_RENAME
            = sub { kill 'KILL', $PROCESS_ID };
        witness_forget( %live, 'now' => $days->(81) );
        exit 127;
    }
    waitpid $pid, 0;
    ok( $view->( witness_load(%live), $days->(81) ) eq '2 following',
        'stopped while starting over : still in use' );
    witness_forget( %live, 'now' => $days->(82) );
    ok( refused( sub { witness_load(%live) }, qr|no explicit pin| ),
        'started over : no store, the pin alone' );
    ok( witness_pin( %live, 'current_pub' => $keys[5]->public ),
        'and another pin may begin' );
    my @kept = glob witness_path(%live) . '.*.old';
    ok( @kept == 2, 'the old store is kept beside' );
}

say "key succession witness tests : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,.,,,,,.,.,.,.,,,...,,..,,..,..,,,.,,..,,..,,...,..,,...,,,.,.,.,,,,,...,
#QOKB7SXDMJHRJCAA4BYQZU7XBTGKHQ3SW72QZGYIPCYRIL4OHT2O6S4OFGJUUYCU667A4ABEAFBY4
#\\\|GW2S2VGIVTNTMLLCGUJYIBBLBYVD2KRRKEVNOCDUPWLNAZ72BBJ \ / AMOS7 \ YOURUM ::
#\[7]AIJQLMBL37LTYDZWAHUN6UVMKVY6FBVELSVMJXX5K3BX3XNS2ABQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
