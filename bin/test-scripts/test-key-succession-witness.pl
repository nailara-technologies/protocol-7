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
use AMOS7::KeySuccession::Witness qw| witness_pin witness_load witness_apply
    witness_head witness_path |;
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
                'directory' => $directory,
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
    'directory' => $directory,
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
    'directory' => $catchup_directory,
    %identity,
    'statements' => $loaded->{'statements'},
    'now'        => 150,
);
ok( $caught_up->{'accepted'} == 3
        && witness_head($caught_up)->{'id'} eq witness_head($loaded)->{'id'},
    'another explicitly pinned receiver catches up from retained statements'
);

my $replayed = witness_apply(
    'directory' => $directory,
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
    'directory' => $directory,
    %identity,
    'statement' => $wires[1],
    'now'       => 150,
);
ok( !$old_replay->{'changed'}
        && $old_replay->{'failure'}{'reason'} eq 'old_sequence'
        && witness_head($old_replay)->{'sequence'} eq '3',
    'an old statement cannot roll the durable head back'
);

witness_load( 'directory' => $directory, %identity );
my $equivocation = rotation(
    $keys[2], $keys[6], 3,
    statement_id( $wires[1] ),
    'reason' => 'recovery',
);
my $found = witness_apply(
    'directory' => $directory,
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
    'directory' => $directory,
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
                'directory' => $concurrent_directory,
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
    'directory' => $crash_directory,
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
        'directory' => $crash_directory,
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
    'directory' => $crash_directory,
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
        'directory' => $dir,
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
                'directory' => $damaged_directory,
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
$version_bytes =~ s|witness v1|witness v2|;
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

say "key succession witness tests : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,,,,.,,,,.,,,,,,...,..,,,,,,,,,,.,.,,,.,...,..,,...,...,.,,,,,.,..,,,..,...,
#M7WXZWDXY7FYUSAM5BWNUDYFSITNN4CLTZQ5EVLIHENQWUOY3OQSW3O6CQHRMUOPBHBRXH7G2YR3U
#\\\|QUZK3EOPTM7GSNSEA6JHGLG52WQJYSFR3PF3365U566AK3ASYF4 \ / AMOS7 \ YOURUM ::
#\[7]MMMRN7MFPMYRTYHRULCTWEKZ7S4MV5IUZA76Z7Y2HKI3P43AZYDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
