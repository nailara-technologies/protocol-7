package AMOS7::KeySuccession::Witness;

## durable key succession witnesses with explicit pins and signed evidence.
## restoring an older file can roll this store back ; callers compare the head
## sequence and id elsewhere when they need to detect that external rollback.

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use constant TRUE  => 5;
use constant FALSE => 0;

use Exporter;
use base qw| Exporter |;
use vars qw| @EXPORT_OK $VERSION |;

our $VERSION = qw| AMOS7::KeySuccession::Witness-VERSION.OFM56HI |;

@EXPORT_OK = qw|
    witness_pin
    witness_anchor
    witness_load
    witness_apply
    witness_decide
    witness_seen
    witness_head
    witness_path
    MAX_REFUSALS
    MAX_CONFLICTS
    SEEN_INTERVAL
    witness_forget
    take_lock
    |;

use Errno qw| ENOENT |;
use Fcntl
    qw| O_RDONLY O_RDWR O_WRONLY O_CREAT O_EXCL O_NOFOLLOW LOCK_EX LOCK_NB |;
use Time::HiRes ();
use IO::Handle;
use Math::BigInt;
use AMOS7::C25519;
use AMOS7::N7FS                  qw| b32 unb32 |;
use AMOS7::N7FS::Sign            qw| verify |;
use AMOS7::N7FS::Sum             qw| bmw384_bytes bmw_b32 |;
use AMOS7::KeySuccession::Accept qw| step_allowed |;
use AMOS7::KeySuccession qw| genesis_state parse_statement statement_id
    verify_statement GENESIS MAX_STATEMENT |;

use constant FORMAT_LABEL  => 'p7 key succession witness v2';
use constant MAX_NOW       => '18446744073709551615';
use constant MAX_REFUSALS  => 32;
use constant MAX_CONFLICTS => 32;
use constant SEEN_INTERVAL => 13 * 60 * 60;

use constant PINNED => "pinned\n";

## tests can stop a writer at either side of the atomic rename.
our $BEFORE_WRITE;
our $BEFORE_RENAME;
our $AFTER_RENAME;

sub _refuse {
    my $message = shift;
    $message = sprintf $message, @ARG if @ARG;
    die "key succession witness : $message\n";
}

sub _location {
    my %opt       = @_;
    my $directory = $opt{'directory'} // '';
    my $identity  = $opt{'identity'}  // '';
    my $role      = $opt{'key_role'}  // '';
    _refuse('invalid directory')
        if not length $directory or not -d $directory;
    _refuse('invalid identity')
        if $identity !~ m|\A[A-Za-z0-9][A-Za-z0-9_.:@-]{0,127}\z|;
    _refuse('invalid key role')
        if $role !~ m|\A[a-z][a-z0-9.-]{0,63}\z|;
    my $name = bmw_b32(
        bmw384_bytes("p7 key succession witness path\0$identity\0$role") );
    return {
        'directory' => $directory,
        'identity'  => $identity,
        'key_role'  => $role,
        'path'      => "$directory/$name.witness",
        'lock_path' => "$directory/$name.lock",
        'wait'      => $opt{'wait'},
    };
}

sub witness_path {
    return _location(@_)->{'path'};
}

## only a pin creates the lock of an identity never seen : asking for an  ##
## unknown one leaves no file. a store brought back without its lock gets ##
## one                                                                    ##
sub _lock {
    my ( $location, $create ) = @ARG;
    $create = TRUE if CORE::lstat $location->{'path'};
    my $flags = O_RDWR | O_NOFOLLOW;
    $flags |= O_CREAT if $create;
    my $lock;
    if ( not sysopen $lock, $location->{'lock_path'}, $flags, 0600 ) {
        _refuse('no explicit pin exists')
            if not $create and $OS_ERROR == ENOENT;
        _refuse( 'cannot open identity lock : %s', $OS_ERROR );
    }
    chmod 0600, $lock
        or _refuse( 'cannot set identity lock mode : %s', $OS_ERROR );
    take_lock( $lock, $location->{'wait'} )
        or _refuse('busy, another process holds the store');
    return $lock;
}

## an event loop must not stand still for a lock : with <wait> seconds  ##
## [ 0 \\ some ] it gives up after them, without it waits as long as it ##
## takes                                                                ##
sub take_lock {
    my ( $lock, $wait ) = @ARG;
    return flock( $lock, LOCK_EX ) ? TRUE : FALSE if not defined $wait;
    my $until = Time::HiRes::time() + $wait;
    while (1) {
        return TRUE  if flock( $lock, LOCK_EX | LOCK_NB );
        return FALSE if Time::HiRes::time() >= $until;
        Time::HiRes::sleep(0.07);
    }
}

## the lock file remembers that a store was there : a store that vanished ##
## is no identity never seen, pinning it anew could bring an old key back ##
sub _mark_pinned {
    my $lock = shift;
    return if -s $lock;
    _write_all( $lock, PINNED );
    return;
}

sub _read_bytes {
    my $path   = shift;
    my @before = CORE::lstat $path;
    if ( not @before ) {
        return undef if $OS_ERROR == ENOENT;
        _refuse( 'cannot inspect store file : %s', $OS_ERROR );
    }
    _refuse('store file is a symlink')          if -l _;
    _refuse('store file is not a regular file') if not -f _;
    sysopen( my $fh, $path, O_RDONLY | O_NOFOLLOW )
        or _refuse( 'cannot open store file : %s', $OS_ERROR );
    binmode $fh;
    my @opened = CORE::stat $fh;
    _refuse('store file changed while opening')
        if $opened[0] != $before[0]
        or $opened[1] != $before[1];

    my $bytes = '';
    while (1) {
        my $read = sysread( $fh, my $part, 1048576 );
        _refuse( 'cannot read store file : %s', $OS_ERROR )
            if not defined $read;
        last if $read == 0;
        $bytes .= $part;
    }
    my @after = CORE::stat $fh;
    close $fh or _refuse( 'cannot close store file : %s', $OS_ERROR );
    _refuse('store file changed while reading')
        if $after[0] != $before[0]
        or $after[1] != $before[1]
        or $after[7] != length $bytes;
    return $bytes;
}

sub _write_all {
    my ( $fh, $bytes ) = @_;
    my $offset = 0;
    while ( $offset < length $bytes ) {
        my $written = syswrite $fh, $bytes, length($bytes) - $offset, $offset;
        _refuse( 'cannot write store file : %s', $OS_ERROR )
            if not defined $written;
        _refuse('store write made no progress') if $written == 0;
        $offset += $written;
    }
    $fh->sync or _refuse( 'cannot sync store file : %s', $OS_ERROR );
    return;
}

sub _sync_directory {
    my $directory = shift;
    ## the directory is the caller's choice and may be reached by a symlink ##
    sysopen( my $dh, $directory, O_RDONLY )
        or _refuse( 'cannot open store directory : %s', $OS_ERROR );
    $dh->sync or _refuse( 'cannot sync store directory : %s',  $OS_ERROR );
    close $dh or _refuse( 'cannot close store directory : %s', $OS_ERROR );
    return;
}

sub _publish {
    my ( $location, $bytes ) = @_;
    ## one name, as the lock allows one writer : what a crash left goes ##
    ## away                                                             ##
    my $temporary = "$location->{'path'}.tmp";
    unlink $temporary
        or $OS_ERROR == ENOENT
        or _refuse( 'cannot remove old temporary file : %s', $OS_ERROR );
    sysopen( my $fh, $temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW,
        0600 )
        or _refuse( 'cannot create temporary store file : %s', $OS_ERROR );
    my $published = FALSE;
    my $ok        = eval {
        chmod 0600, $fh or _refuse( 'cannot set store mode : %s', $OS_ERROR );
        $BEFORE_WRITE->() if ref $BEFORE_WRITE eq 'CODE';
        _write_all( $fh, $bytes );
        close $fh or _refuse( 'cannot close store file : %s', $OS_ERROR );
        $BEFORE_RENAME->() if ref $BEFORE_RENAME eq 'CODE';
        rename $temporary, $location->{'path'}
            or _refuse( 'cannot publish store file : %s', $OS_ERROR );
        $published = TRUE;
        $AFTER_RENAME->() if ref $AFTER_RENAME eq 'CODE';
        _sync_directory( $location->{'directory'} );
        1;
    };
    my $error = $EVAL_ERROR;
    if ( not $ok ) {
        close $fh         if not $published;
        unlink $temporary if not $published;
        $error = "stored, but the disk did not confirm it : $error"
            if $published;
        die $error;
    }
    return;
}

sub _take_line {
    my ( $bytes, $offset ) = @_;
    my $end = index( $bytes, "\n", ${$offset} );
    _refuse('truncated store line') if $end < 0;
    my $line = substr( $bytes, ${$offset}, $end - ${$offset} );
    ${$offset} = $end + 1;
    return $line;
}

sub _number {
    my $value = shift // '';
    return $value =~ m{\A(?:0|[1-9][0-9]{0,19})\z};
}

sub _id {
    my $value = shift // '';
    return $value =~ m|\A[A-Z2-7]{77}\z|;
}

sub _compare {
    my ( $left, $right ) = @ARG;
    return length($left) <=> length($right) || $left cmp $right;
}

sub _statement_record {
    my ( $wire, $expected_id ) = @_;
    my $record = parse_statement($wire);
    _refuse( 'damaged statement in store : %s', $record )
        if not ref $record;
    _refuse('statement id does not match its event')
        if $record->{'id'} ne $expected_id;
    return $record;
}

sub _step {
    my ( $parsed, $at ) = @_;
    return {
        'id'             => $parsed->{'id'},
        'sequence'       => $parsed->{'sequence'},
        'previous'       => $parsed->{'previous'},
        'old_pub'        => $parsed->{'old_pub_raw'},
        'new_pub'        => $parsed->{'new_pub_raw'},
        'valid_from'     => $parsed->{'valid_from'},
        'old_auth_until' => $parsed->{'old_auth_until'},
        'at'             => $at,
    };
}

sub _blank_record {
    my ( $location, $pin_pub, $sequence, $previous ) = @ARG;
    my $state_sequence
        = $sequence eq '0'
        ? '0'
        : Math::BigInt->new($sequence)->bsub(1)->bstr;
    return {
        'identity'        => $location->{'identity'},
        'key_role'        => $location->{'key_role'},
        'pin_pub'         => $pin_pub,
        'anchor_sequence' => $sequence,
        'anchor_previous' => $previous,
        'last_seen'       => 0,
        'state'           => genesis_state(
            'identity'    => $location->{'identity'},
            'key_role'    => $location->{'key_role'},
            'current_pub' => $pin_pub,
            'sequence'    => $state_sequence,
            'previous'    => $previous,
        ),
        'statements'    => [],
        'steps'         => [],
        'equivocations' => {},
        'conflicts'     => {},
        'refusals'      => [],
        'decisions'     => [],
        'events'        => [],
    };
}

sub _advance {
    my ( $record, $wire, $at ) = @_;
    my $next = verify_statement( $record->{'state'}, $wire, MAX_NOW );
    _refuse( 'stored statement does not verify : %s',
        ref $next ? 'state' : $next )
        if not ref $next;
    _refuse('stored statement does not advance the head')
        if $next->{'previous'} eq $record->{'state'}{'previous'}
        && $next->{'sequence'} eq $record->{'state'}{'sequence'};
    my $parsed = parse_statement($wire);
    push $record->{'statements'}->@*, $wire;
    push $record->{'steps'}->@*,      _step( $parsed, $at );
    $record->{'state'} = $next;
    return;
}

sub _step_at {
    my ( $record, $sequence ) = @_;
    foreach my $step ( $record->{'steps'}->@* ) {
        return $step if $step->{'sequence'} eq $sequence;
    }
    return undef;
}

sub _step_closed {
    my ( $record, $sequence ) = @_;
    foreach my $decision ( $record->{'decisions'}->@* ) {
        return TRUE
            if $decision->{'action'} eq 'confirm'
            and $decision->{'sequence'} eq $sequence;
        return TRUE
            if $decision->{'action'} eq 'pin-only'
            and _compare( $decision->{'at'},
            _step_at( $record, $sequence )->{'at'} ) >= 0;
    }
    return FALSE;
}

sub _valid_equivocation {
    my ( $record, $parsed, $original_step ) = @ARG;
    return FALSE if not defined $original_step;
    return FALSE if $parsed->{'id'} eq $original_step->{'id'};
    my $original_wire;
    foreach my $at ( 0 .. $record->{'steps'}->$#* ) {
        if ( $record->{'steps'}[$at]{'sequence'} eq $parsed->{'sequence'} ) {
            $original_wire = $record->{'statements'}[$at];
            last;
        }
    }
    return FALSE if not defined $original_wire;
    my $original = parse_statement($original_wire);
    foreach my $field (qw| identity key_role sequence previous old_pub |) {
        return FALSE if $parsed->{$field} ne $original->{$field};
    }
    return FALSE
        if not verify( $parsed->{'old_pub_raw'},
        $parsed->{'signed'}, $parsed->{'old_sig_raw'} );
    return FALSE
        if not verify( $parsed->{'new_pub_raw'},
        $parsed->{'signed'}, $parsed->{'new_sig_raw'} );
    return TRUE;
}

sub _remove_event {
    my ( $record, $event ) = @_;
    $record->{'events'}
        = [ grep { $ARG ne $event } $record->{'events'}->@* ];
    return;
}

sub _prune_conflict {
    my $record = shift;
    return if keys( $record->{'conflicts'}->%* ) < MAX_CONFLICTS;
    foreach my $event ( $record->{'events'}->@* ) {
        next if $event->{'type'} ne 'equivocation';
        my $sequence = $event->{'sequence'};
        ## a chosen one is still needed to read the decision about it ##
        next if $record->{'conflicts'}{$sequence}{'status'} ne 'late';
        delete $record->{'conflicts'}{$sequence};
        delete $record->{'equivocations'}{$sequence};
        _remove_event( $record, $event );
        return TRUE;
    }
    return FALSE;
}

sub _add_equivocation {
    my ( $record, $event, $parsed ) = @_;
    my $sequence = $parsed->{'sequence'};
    _prune_conflict($record)
        or _refuse('the active conflict limit is reached')
        if keys( $record->{'conflicts'}->%* ) >= MAX_CONFLICTS;
    my $original = _step_at( $record, $sequence );
    my $original_wire;
    foreach my $at ( 0 .. $record->{'steps'}->$#* ) {
        if ( $record->{'steps'}[$at]{'sequence'} eq $sequence ) {
            $original_wire = $record->{'statements'}[$at];
            last;
        }
    }
    $record->{'equivocations'}{$sequence}
        = [ $original_wire, $parsed->{'wire'} ];
    $record->{'conflicts'}{$sequence} = {
        'sequence'    => $sequence,
        'original_id' => $original->{'id'},
        'id'          => $parsed->{'id'},
        'status'      => $event->{'status'},
        'at'          => $event->{'at'},
    };
    $record->{'state'}{'equivocation'}{$sequence} = {
        $original->{'id'} => TRUE,
        $parsed->{'id'}   => TRUE,
        }
        if $event->{'status'} eq 'active';
    push $record->{'events'}->@*, $event;
    return;
}

sub _add_refusal {
    my ( $record, $event ) = @_;
    foreach my $known ( $record->{'refusals'}->@* ) {
        return FALSE
            if $known->{'reason'} eq $event->{'reason'}
            and $known->{'id'} eq $event->{'id'}
            and $known->{'sequence'} eq $event->{'sequence'};
    }
    push $record->{'refusals'}->@*,
        {
        'at'       => $event->{'at'},
        'step'     => $event->{'step'},
        'reason'   => $event->{'reason'},
        'id'       => $event->{'id'},
        'sequence' => $event->{'sequence'},
        };
    push $record->{'events'}->@*, $event;
    if ( $record->{'refusals'}->@* > MAX_REFUSALS ) {
        my $old = shift $record->{'refusals'}->@*;
        foreach my $known ( $record->{'events'}->@* ) {
            next if $known->{'type'} ne 'refusal';
            if (   $known->{'at'} eq $old->{'at'}
                && $known->{'reason'} eq $old->{'reason'}
                && $known->{'id'} eq $old->{'id'}
                && $known->{'sequence'} eq $old->{'sequence'} ) {
                _remove_event( $record, $known );
                last;
            }
        }
    }
    return TRUE;
}

sub _prefix_before {
    my ( $record, $sequence ) = @_;
    my $prefix = _blank_record(
        {   'identity' => $record->{'identity'},
            'key_role' => $record->{'key_role'},
        },
        $record->{'pin_pub'},
        $record->{'anchor_sequence'},
        $record->{'anchor_previous'}
    );
    $prefix->{'last_seen'} = $record->{'last_seen'};
    foreach my $at ( 0 .. $record->{'steps'}->$#* ) {
        my $step = $record->{'steps'}[$at];
        last if _compare( $step->{'sequence'}, $sequence ) >= 0;
        _advance( $prefix, $record->{'statements'}[$at], $step->{'at'} );
    }
    return $prefix;
}

sub _active_conflict {
    my $record = shift;
    my @active = sort { _compare( $a->{'sequence'}, $b->{'sequence'} ) }
        grep { $_->{'status'} eq 'active' } values $record->{'conflicts'}->%*;
    return $active[0];
}

sub _choose {
    my ( $record, $event ) = @_;
    my $id       = $event->{'id'};
    my $conflict = _active_conflict($record);
    _refuse('use-key needs an active conflict') if not defined $conflict;
    _refuse('use-key must name one of the two successors')
        if $id ne $conflict->{'original_id'}
        and $id ne $conflict->{'id'};
    my $sequence = $conflict->{'sequence'};
    my $dropped
        = $id eq $conflict->{'id'}
        ? grep { _compare( $_->{'sequence'}, $sequence ) > 0 }
        $record->{'steps'}->@*
        : 0;
    _refuse('use-key drop count does not match the branch')
        if $dropped != $event->{'dropped'};

    if ( $id eq $conflict->{'id'} ) {
        my $wire   = $record->{'equivocations'}{$sequence}[1];
        my $at     = $conflict->{'at'};
        my $prefix = _prefix_before( $record, $sequence );
        $record->{'state'}      = $prefix->{'state'};
        $record->{'statements'} = $prefix->{'statements'};
        $record->{'steps'}      = $prefix->{'steps'};
        _advance( $record, $wire, $at );
        foreach my $known ( values $record->{'conflicts'}->%* ) {
            $known->{'status'} = 'superseded'
                if _compare( $known->{'sequence'}, $sequence ) > 0;
        }
        $record->{'state'}{'equivocation'} = {};
    } else {
        delete $record->{'state'}{'equivocation'}{$sequence};
    }
    $conflict->{'status'}      = 'chosen';
    $conflict->{'chosen_id'}   = $id;
    $conflict->{'decision_at'} = $event->{'at'};
    push $record->{'decisions'}->@*, $event;
    return;
}

sub _decode {
    my ( $location, $bytes ) = @_;
    _refuse('damaged empty store file') if not length $bytes;
    _refuse('truncated store file [ final newline missing ]')
        if $bytes !~ m|\n\z|;
    _refuse('damaged non-ascii store file')
        if $bytes =~ m|[^\x20-\x7e\n]|;

    my $first_end = index( $bytes, "\n" );
    my $first     = substr( $bytes, 0, $first_end );
    if ( $first ne FORMAT_LABEL ) {
        _refuse('unknown store version')
            if $first =~ m|\Ap7 key succession witness v[0-9]+\z|;
        _refuse('damaged store label');
    }

    my $last_end = rindex( $bytes, "\n", length($bytes) - 2 );
    _refuse('truncated store checksum') if $last_end < 0;
    my $checksum_line = substr( $bytes, $last_end + 1 );
    my ($stored_sum) = $checksum_line =~ m|\Achecksum ([A-Z2-7]{77})\n\z|;
    _refuse('damaged store checksum line') if not defined $stored_sum;
    my $body = substr( $bytes, 0, $last_end + 1 );
    _refuse('store checksum does not match')
        if bmw_b32( bmw384_bytes($body) ) ne $stored_sum;

    my $offset = $first_end + 1;
    my @head   = map { _take_line( $body, \$offset ) } 1 .. 9;
    _refuse('store identity does not match its file')
        if $head[0] ne "identity $location->{'identity'}";
    _refuse('store role does not match its file')
        if $head[1] ne "key_role $location->{'key_role'}";
    my ($pin_text) = $head[2] =~ m|\Apin_pub ([A-Z2-7]+)\z|;
    my $pin_pub = defined $pin_text ? unb32($pin_text) : undef;
    _refuse('damaged pinned public key')
        if not defined $pin_pub
        or length($pin_pub) != 32
        or b32($pin_pub) ne $pin_text;
    my ($anchor_sequence) = $head[3] =~ m|\Aanchor_sequence (\d+)\z|;
    my ($anchor_previous) = $head[4] =~ m|\Aanchor_previous (\S+)\z|;
    my ($head_sequence)   = $head[5] =~ m|\Asequence (\d+)\z|;
    my ($head_previous)   = $head[6] =~ m|\Aprevious (\S+)\z|;
    my ($last_seen)       = $head[7] =~ m|\Alast_seen (\d+)\z|;
    my ($event_count)     = $head[8] =~ m|\Aevents (\d+)\z|;

    foreach my $number ( $anchor_sequence, $head_sequence, $last_seen,
        $event_count ) {
        _refuse('damaged number in store header')
            if not defined $number
            or not _number($number);
    }
    foreach my $id ( $anchor_previous, $head_previous ) {
        _refuse('damaged id in store header')
            if not defined $id
            or $id ne GENESIS && not _id($id);
    }

    my $record = _blank_record( $location, $pin_pub, $anchor_sequence,
        $anchor_previous );
    $record->{'last_seen'} = $last_seen;
    my $latest_at = 0;
    foreach my $event_index ( 1 .. $event_count ) {
        my $event_line = _take_line( $body, \$offset );
        my ( $event, $wire, $parsed );
        if ( $event_line =~ m|\Astatement (\d+) ([A-Z2-7]{77}) (\d+)\z| ) {
            $event = { 'type' => 'statement', 'at' => $1, 'id' => $2 };
            my $length = $3;
            _refuse( 'damaged event %d length', $event_index )
                if not _number($length)
                or $length < 1
                or $length > MAX_STATEMENT
                or $offset + $length > length $body;
            $wire = substr( $body, $offset, $length );
            $offset += $length;
            $parsed = _statement_record( $wire, $event->{'id'} );
            $event->{'wire'} = $wire;
            _advance( $record, $wire, $event->{'at'} );
        } elsif ( $event_line
            =~ m|\Aequivocation (\d+) (active\|late) ([A-Z2-7]{77}) ([A-Z2-7]{77}) (\d+) (\d+)\z|
        ) {
            $event = {
                'type'        => 'equivocation',
                'at'          => $1,
                'status'      => $2,
                'original_id' => $3,
                'id'          => $4,
                'sequence'    => $5,
            };
            my $length = $6;
            _refuse( 'damaged event %d length', $event_index )
                if not _number($length)
                or $length > MAX_STATEMENT
                or $offset + $length > length $body;
            $wire = substr( $body, $offset, $length );
            $offset += $length;
            $parsed = _statement_record( $wire, $event->{'id'} );
            $event->{'wire'} = $wire;
            _refuse('equivocation sequence does not match its statement')
                if $parsed->{'sequence'} ne $event->{'sequence'};
            my $original = _step_at( $record, $event->{'sequence'} );
            _refuse('equivocation does not match the retained statement')
                if not defined $original
                or $original->{'id'} ne $event->{'original_id'}
                or not _valid_equivocation( $record, $parsed, $original );
            my $is_current
                = $record->{'state'}{'sequence'} eq $event->{'sequence'};
            _refuse('an active equivocation is not at the open head')
                if $event->{'status'} eq 'active'
                and ( not $is_current
                or _step_closed( $record, $event->{'sequence'} ) );
            _refuse('a late equivocation belongs to an open head')
                if $event->{'status'} eq 'late'
                and $is_current
                and not _step_closed( $record, $event->{'sequence'} );
            _refuse('duplicate equivocation evidence')
                if exists $record->{'conflicts'}{ $event->{'sequence'} };
            _add_equivocation( $record, $event, $parsed );
        } elsif ( $event_line
            =~ m|\Arefusal (\d+) (\d+) ([a-z][a-z0-9_-]{0,31}) (\S+) (\S+)\z|
        ) {
            $event = {
                'type'     => 'refusal',
                'at'       => $1,
                'step'     => $2,
                'reason'   => $3,
                'id'       => $4,
                'sequence' => $5,
            };
            _refuse('damaged refusal event')
                if not _number( $event->{'at'} )
                or not _number( $event->{'step'} )
                or $event->{'id'} ne '-' && not _id( $event->{'id'} )
                or $event->{'sequence'} ne '-'
                && not _number( $event->{'sequence'} );
            _refuse('duplicate refusal event')
                if grep {
                       $_->{'reason'} eq $event->{'reason'}
                    && $_->{'id'} eq $event->{'id'}
                    && $_->{'sequence'} eq $event->{'sequence'}
                } $record->{'refusals'}->@*;
            _add_refusal( $record, $event );
        } elsif ( $event_line =~ m|\Aconfirm (\d+) (\d+)\z| ) {
            $event = {
                'type'     => 'admin',
                'action'   => 'confirm',
                'at'       => $1,
                'sequence' => $2,
            };
            _refuse('damaged confirmation event')
                if not _number( $event->{'at'} )
                or not _number( $event->{'sequence'} )
                or $record->{'state'}{'sequence'} ne $event->{'sequence'}
                or not defined _step_at( $record, $event->{'sequence'} );
            push $record->{'decisions'}->@*, $event;
        } elsif ( $event_line =~ m|\A(follow\|pin-only) (\d+)\z| ) {
            $event = { 'type' => 'admin', 'action' => $1, 'at' => $2 };
            _refuse('damaged admin event') if not _number( $event->{'at'} );
            push $record->{'decisions'}->@*, $event;
        } elsif ( $event_line =~ m|\Ause-key (\d+) ([A-Z2-7]{77}) (\d+)\z| ) {
            $event = {
                'type'    => 'admin',
                'action'  => 'use-key',
                'at'      => $1,
                'id'      => $2,
                'dropped' => $3,
            };
            _refuse('damaged use-key event')
                if not _number( $event->{'at'} )
                or not _number( $event->{'dropped'} );
            _choose( $record, $event );
        } else {
            _refuse( 'damaged event %d header : %s',
                $event_index, $event_line );
        }
        _refuse( 'damaged event %d receiver time', $event_index )
            if not _number( $event->{'at'} );
        $latest_at = $event->{'at'}
            if _compare( $event->{'at'}, $latest_at ) > 0;
        push $record->{'events'}->@*, $event
            if $event->{'type'} eq 'statement'
            or $event->{'type'} eq 'admin';
    }
    _refuse('trailing bytes after stored events') if $offset != length $body;
    _refuse('stored head sequence does not match its history')
        if $record->{'state'}{'sequence'} ne $head_sequence;
    _refuse('stored head id does not match its history')
        if $record->{'state'}{'previous'} ne $head_previous;
    _refuse('last_seen is older than an event')
        if _compare( $last_seen, $latest_at ) < 0;
    return $record;
}

sub _encode {
    my $record = shift;
    my $bytes  = join '',
        FORMAT_LABEL . "\n",
        "identity $record->{'identity'}\n",
        "key_role $record->{'key_role'}\n",
        'pin_pub ' . b32( $record->{'pin_pub'} ) . "\n",
        "anchor_sequence $record->{'anchor_sequence'}\n",
        "anchor_previous $record->{'anchor_previous'}\n",
        "sequence $record->{'state'}{'sequence'}\n",
        "previous $record->{'state'}{'previous'}\n",
        "last_seen $record->{'last_seen'}\n",
        'events ' . scalar( $record->{'events'}->@* ) . "\n";
    foreach my $event ( $record->{'events'}->@* ) {
        my $type = $event->{'type'};
        if ( $type eq 'statement' ) {
            $bytes .= sprintf "statement %d %s %d\n", $event->{'at'},
                $event->{'id'}, length $event->{'wire'};
            $bytes .= $event->{'wire'};
        } elsif ( $type eq 'equivocation' ) {
            $bytes .= sprintf "equivocation %d %s %s %s %s %d\n",
                $event->{'at'},          $event->{'status'},
                $event->{'original_id'}, $event->{'id'},
                $event->{'sequence'},    length $event->{'wire'};
            $bytes .= $event->{'wire'};
        } elsif ( $type eq 'refusal' ) {
            $bytes .= sprintf "refusal %d %d %s %s %s\n", $event->{'at'},
                $event->{'step'}, $event->{'reason'}, $event->{'id'},
                $event->{'sequence'};
        } elsif ( $event->{'action'} eq 'confirm' ) {
            $bytes .= sprintf "confirm %d %s\n", $event->{'at'},
                $event->{'sequence'};
        } elsif ( $event->{'action'} eq 'use-key' ) {
            $bytes .= sprintf "use-key %d %s %d\n", $event->{'at'},
                $event->{'id'}, $event->{'dropped'};
        } else {
            $bytes .= sprintf "%s %d\n", $event->{'action'}, $event->{'at'};
        }
    }
    return $bytes . 'checksum ' . bmw_b32( bmw384_bytes($bytes) ) . "\n";
}

sub _read_store {
    my ( $location, $lock ) = @ARG;
    my $bytes = _read_bytes( $location->{'path'} );
    if ( not defined $bytes ) {
        _refuse('the store of a pinned identity is missing') if -s $lock;
        return undef;
    }
    _mark_pinned($lock);
    return _decode( $location, $bytes );
}

sub _learned {
    my ( $record, $now ) = @_;
    $record->{'last_seen'} = $now
        if _compare( $now, $record->{'last_seen'} ) > 0;
    return;
}

sub witness_anchor {
    my %opt      = @_;
    my $public   = $opt{'current_pub'} // '';
    my $wire     = $opt{'statement'}   // '';
    my $parsed   = parse_statement($wire);
    my $identity = $opt{'identity'} // '';
    my $role     = $opt{'key_role'} // '';
    _refuse( 'invalid anchor statement : %s', $parsed ) if not ref $parsed;
    _refuse('an anchor statement needs a positive sequence')
        if $parsed->{'sequence'} eq '0';
    _refuse('anchor public key must be 32 bytes') if length $public != 32;
    _refuse( 'anchor statement old key is not the pin', )
        if $parsed->{'old_pub_raw'} ne $public;
    my $sequence = Math::BigInt->new( $parsed->{'sequence'} )->bsub(1)->bstr;
    my $state    = genesis_state(
        'identity'    => $identity,
        'key_role'    => $role,
        'current_pub' => $public,
        'sequence'    => $sequence,
        'previous'    => $parsed->{'previous'},
    );
    my $next = verify_statement( $state, $wire, MAX_NOW );
    _refuse( 'anchor statement does not verify : %s', $next )
        if not ref $next;
    return {
        'current_pub' => $public,
        'sequence'    => $parsed->{'sequence'},
        'previous'    => $parsed->{'previous'},
    };
}

sub witness_pin {
    my $location = _location(@_);
    my %opt      = @_;
    my $public   = $opt{'current_pub'} // '';
    _refuse('pinned public key must be 32 bytes') if length $public != 32;
    _refuse('pinned public key is weak')
        if AMOS7::C25519::small_order($public);
    my $has_anchor = defined $opt{'sequence'} || defined $opt{'previous'};
    _refuse('anchor sequence and previous are needed together')
        if $has_anchor
        and ( not defined $opt{'sequence'} or not defined $opt{'previous'} );
    my $sequence = $opt{'sequence'} // 0;
    my $previous = $opt{'previous'} // GENESIS;
    _refuse('invalid anchor sequence') if not _number($sequence);
    _refuse('invalid anchor previous id')
        if $previous ne GENESIS and not _id($previous);

    my $lock   = _lock( $location, TRUE );
    my $record = _read_store( $location, $lock );
    if ( defined $record ) {
        _refuse('an existing pin is never replaced')
            if $record->{'pin_pub'} ne $public;
        _refuse('an existing anchor is never replaced')
            if $record->{'anchor_sequence'} ne $sequence
            or $record->{'anchor_previous'} ne $previous;
        return $record;
    }
    $record = _blank_record( $location, $public, $sequence, $previous );
    _publish( $location, _encode($record) );
    _mark_pinned($lock);
    return $record;
}

## an admin starts over : the pin was replaced by hand, or a clock was far  ##
## ahead once. the pin alone counts until the next statement. the old store ##
## is kept beside, nothing reads it any more. stopped in between it is      ##
## either still in use or gone completely                                   ##
sub witness_forget {
    my $location = _location(@_);
    my %opt      = @_;
    _refuse('invalid receiver time') if not _number( $opt{'now'} );
    my $lock = _lock($location);
    if ( CORE::lstat $location->{'path'} ) {
        my $kept = "$location->{'path'}.$opt{'now'}.old";
        link( $location->{'path'}, $kept )
            or _refuse( 'cannot keep the old store : %s', $OS_ERROR );
    }
    truncate( $lock, 0 )
        or _refuse( 'cannot reset the identity lock : %s', $OS_ERROR );
    $BEFORE_RENAME->() if ref $BEFORE_RENAME eq 'CODE';
    unlink $location->{'path'}
        or $OS_ERROR == ENOENT
        or _refuse( 'cannot remove the store : %s', $OS_ERROR );
    _sync_directory( $location->{'directory'} );
    return TRUE;
}

sub witness_load {
    my $location = _location(@_);
    my $lock     = _lock($location);
    return _read_store( $location, $lock )
        // _refuse('no explicit pin exists');
}

sub witness_head {
    my $record = shift;
    _refuse('head needs a loaded witness') if ref $record ne 'HASH';
    return {
        'sequence' => $record->{'state'}{'sequence'},
        'id'       => $record->{'state'}{'previous'},
    };
}

sub _failure {
    my ( $step, $wire, $reason ) = @_;
    my $parsed = parse_statement($wire);
    return {
        'step'   => $step,
        'reason' => $reason,
        ref $parsed
        ? ( 'id' => $parsed->{'id'}, 'sequence' => $parsed->{'sequence'} )
        : ( 'id' => '-', 'sequence' => '-' ),
    };
}

sub witness_apply {
    my $location = _location(@_);
    my %opt      = @_;
    _refuse('statement and statements exclude each other')
        if defined $opt{'statement'} and defined $opt{'statements'};
    my $wires
        = defined $opt{'statement'}         ? [ $opt{'statement'} ]
        : ref $opt{'statements'} eq 'ARRAY' ? $opt{'statements'}
        :   _refuse('apply needs one statement or an ordered chain');
    _refuse('receiver time is required') if not defined $opt{'now'};
    _refuse('invalid receiver time')     if not _number( $opt{'now'} );

    ## the waiting time is checked below the lock, two callers at once ##
    ## could both find the way free otherwise                          ##
    my $policy = $opt{'policy'};
    _refuse('apply needs the policy of the host')
        if ref $policy ne 'HASH'
        and not $opt{'without_waiting'};

    my $lock   = _lock($location);
    my $record = _read_store( $location, $lock )
        // _refuse('no explicit pin exists');
    my ( $accepted, $changed ) = ( 0, FALSE );
    my $failure;
    foreach my $index ( 0 .. $wires->$#* ) {
        my $wire   = $wires->[$index] // '';
        my $parsed = parse_statement($wire);
        my $original
            = ref $parsed
            ? _step_at( $record, $parsed->{'sequence'} )
            : undef;
        if (    ref $parsed
            and defined $original
            and _valid_equivocation( $record, $parsed, $original ) ) {
            $failure = _failure( $index + 1, $wire, 'equivocation' );
            my $sequence = $parsed->{'sequence'};
            my $known    = $record->{'conflicts'}{$sequence};
            ## one proof per step is enough. a second one must not replace ##
            ## the first : its later time would lift the conflict          ##
            last if defined $known;
            my $status = 'late';
            if ( $record->{'state'}{'sequence'} eq $sequence
                and not _step_closed( $record, $sequence ) ) {
                $status = 'active';
            }
            my $event = {
                'type'        => 'equivocation',
                'at'          => $opt{'now'},
                'status'      => $status,
                'original_id' => $original->{'id'},
                'id'          => $parsed->{'id'},
                'sequence'    => $sequence,
                'wire'        => $wire,
            };
            my $stored = eval {
                _add_equivocation( $record, $event, $parsed );
                1;
            };
            if ( not $stored ) {
                die $EVAL_ERROR
                    if $EVAL_ERROR !~ m|active conflict limit|;
                my $refusal_changed = _add_refusal(
                    $record,
                    {   'type'     => 'refusal',
                        'at'       => $opt{'now'},
                        'step'     => $index + 1,
                        'reason'   => 'conflict-limit',
                        'id'       => $parsed->{'id'},
                        'sequence' => $sequence,
                    }
                );
                $changed = TRUE if $refusal_changed;
            }
            $changed = TRUE if $stored;
            last;
        }

        my $next = verify_statement( $record->{'state'}, $wire, $opt{'now'} );
        if ( ref $next eq 'HASH' ) {
            $accepted++;
            my $advanced
                = $next->{'previous'} ne $record->{'state'}{'previous'}
                || $next->{'sequence'} ne $record->{'state'}{'sequence'};
            my $not_now
                = $advanced && $policy
                ? step_allowed(
                'pin'    => $record->{'pin_pub'},
                'record' => $record,
                'now'    => $opt{'now'},
                'policy' => $policy
                )
                : undef;
            if ( defined $not_now ) {    ## nothing wrong, only too early ##
                $accepted--;
                $failure = _failure( $index + 1, $wire, $not_now );
                last;
            }
            if ($advanced) {
                _learned( $record, $opt{'now'} );
                _advance( $record, $wire, $opt{'now'} );
                push $record->{'events'}->@*,
                    {
                    'type' => 'statement',
                    'at'   => $opt{'now'},
                    'id'   => $parsed->{'id'},
                    'wire' => $wire,
                    };
                $changed = TRUE;
            }
            next;
        }

        $failure = _failure( $index + 1, $wire, $next );
        my $refusal_changed = _add_refusal(
            $record,
            {   'type'     => 'refusal',
                'at'       => $opt{'now'},
                'step'     => $index + 1,
                'reason'   => $next,
                'id'       => $failure->{'id'},
                'sequence' => $failure->{'sequence'},
            }
        );
        $changed = TRUE if $refusal_changed;
        last;
    }
    if ($changed) {
        _learned( $record, $opt{'now'} );
        _publish( $location, _encode($record) );
    }
    $record->{'accepted'} = $accepted;
    $record->{'changed'}  = $changed;
    $record->{'failure'}  = $failure;
    return $record;
}

sub witness_decide {
    my $location = _location(@_);
    my %opt      = @_;
    my $action   = $opt{'action'} // '';
    my $now      = $opt{'now'};
    _refuse('receiver time is required') if not defined $now;
    _refuse('invalid receiver time')     if not _number($now);
    _refuse('unknown admin decision')
        if $action ne 'confirm'
        and $action ne 'follow'
        and $action ne 'pin-only'
        and $action ne 'use-key';

    my $lock   = _lock($location);
    my $record = _read_store( $location, $lock )
        // _refuse('no explicit pin exists');
    my $event = { 'type' => 'admin', 'action' => $action, 'at' => $now };
    if ( $action eq 'confirm' ) {
        my $sequence = $opt{'sequence'} // '';
        _refuse('confirmation only names the newest step')
            if not _number($sequence)
            or $record->{'state'}{'sequence'} ne $sequence
            or not defined _step_at( $record, $sequence );
        $event->{'sequence'} = $sequence;
        push $record->{'decisions'}->@*, $event;
    } elsif ( $action eq 'use-key' ) {
        my $id = $opt{'id'} // '';
        _refuse('use-key needs a statement id') if not _id($id);
        my $conflict = _active_conflict($record);
        _refuse('use-key needs an active conflict') if not defined $conflict;
        $event->{'id'} = $id;
        $event->{'dropped'}
            = $id eq $conflict->{'id'}
            ? scalar
            grep { _compare( $_->{'sequence'}, $conflict->{'sequence'} ) > 0 }
            $record->{'steps'}->@*
            : 0;
        _choose( $record, $event );
    } else {
        push $record->{'decisions'}->@*, $event;
    }
    push $record->{'events'}->@*, $event;
    _learned( $record, $now );
    _publish( $location, _encode($record) );
    return $record;
}

sub witness_seen {
    my $location = _location(@_);
    my %opt      = @_;
    my $now      = $opt{'now'};
    _refuse('receiver time is required') if not defined $now;
    _refuse('invalid receiver time')     if not _number($now);
    my $lock   = _lock($location);
    my $record = _read_store( $location, $lock )
        // _refuse('no explicit pin exists');
    $record->{'changed'} = FALSE;
    return $record if _compare( $now, $record->{'last_seen'} ) <= 0;
    my $elapsed = Math::BigInt->new($now)->bsub( $record->{'last_seen'} );
    return $record if $elapsed->bcmp(SEEN_INTERVAL) < 0;
    $record->{'last_seen'} = $now;
    $record->{'changed'}   = TRUE;
    _publish( $location, _encode($record) );
    return $record;
}

1;

#,,,.,,..,,.,,,,.,,,,,,.,,,,.,,.,,,..,..,,,.,,..,,...,..,,.,.,..,,,..,..,,.,.,
#C7YI5S7IFCK6ROWKR3CNYG6OIF2KFKUMDXTACUJAMIFLDJDCX4HWC2APMDMXIJGQMFQMSU3JYK6KQ
#\\\|WKSWP5ZG637KEI4DFODFUP4ZPELSBGS534ZKQL3KLYNODE27M2O \ / AMOS7 \ YOURUM ::
#\[7]Q7VIZJVZYNER67KYQQYGLJAJNFJ5FXRM2QXJMDC4TCD44F6MAMDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
