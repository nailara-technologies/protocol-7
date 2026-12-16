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

our $VERSION = qw| AMOS7::KeySuccession::Witness-VERSION.WV6CKFA |;

@EXPORT_OK = qw|
    witness_pin
    witness_load
    witness_apply
    witness_head
    witness_path
    |;

use Errno qw| ENOENT |;
use Fcntl qw| O_RDONLY O_RDWR O_WRONLY O_CREAT O_EXCL O_NOFOLLOW LOCK_EX |;
use IO::Handle;
use AMOS7::C25519;
use AMOS7::N7FS          qw| b32 unb32 |;
use AMOS7::N7FS::Sum     qw| bmw384_bytes bmw_b32 |;
use AMOS7::KeySuccession qw| genesis_state parse_statement statement_id
    verify_statement GENESIS MAX_STATEMENT |;

use constant FORMAT_LABEL => 'p7 key succession witness v1';
use constant MAX_NOW      => '18446744073709551615';

use constant PINNED => "pinned\n";

## a test can stop here after the temporary file is synced and before rename.
our $BEFORE_RENAME;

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
    flock( $lock, LOCK_EX )
        or _refuse( 'cannot take identity lock : %s', $OS_ERROR );
    return $lock;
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
        _write_all( $fh, $bytes );
        close $fh or _refuse( 'cannot close store file : %s', $OS_ERROR );
        $BEFORE_RENAME->() if ref $BEFORE_RENAME eq 'CODE';
        rename $temporary, $location->{'path'}
            or _refuse( 'cannot publish store file : %s', $OS_ERROR );
        $published = TRUE;
        _sync_directory( $location->{'directory'} );
        1;
    };
    my $error = $EVAL_ERROR;
    if ( not $ok ) {
        close $fh         if not $published;
        unlink $temporary if not $published;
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

sub _statement_record {
    my ( $wire, $expected_id ) = @_;
    my $record = parse_statement($wire);
    _refuse( 'damaged statement in store : %s', $record )
        if not ref $record;
    _refuse('statement id does not match its event')
        if $record->{'id'} ne $expected_id;
    return $record;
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

    my $offset        = $first_end + 1;
    my $identity_line = _take_line( $body, \$offset );
    my $role_line     = _take_line( $body, \$offset );
    my $pin_line      = _take_line( $body, \$offset );
    my $sequence_line = _take_line( $body, \$offset );
    my $previous_line = _take_line( $body, \$offset );
    my $events_line   = _take_line( $body, \$offset );

    _refuse('store identity does not match its file')
        if $identity_line ne "identity $location->{'identity'}";
    _refuse('store role does not match its file')
        if $role_line ne "key_role $location->{'key_role'}";
    my ($pin_text) = $pin_line =~ m|\Apin_pub ([A-Z2-7]+)\z|;
    my $pin_pub = defined $pin_text ? unb32($pin_text) : undef;
    _refuse('damaged pinned public key')
        if not defined $pin_pub
        or length($pin_pub) != 32
        or b32($pin_pub) ne $pin_text;
    my ($expected_sequence) = $sequence_line =~ m|\Asequence (\d+)\z|;
    _refuse('damaged head sequence')
        if not defined $expected_sequence
        or not _number($expected_sequence);
    my ($expected_previous) = $previous_line =~ m|\Aprevious (\S+)\z|;
    _refuse('damaged head id')
        if not defined $expected_previous
        or $expected_previous ne GENESIS && not _id($expected_previous);
    my ($event_count) = $events_line =~ m|\Aevents (\d+)\z|;
    _refuse('damaged event count')
        if not defined $event_count
        or not _number($event_count);

    my $state = genesis_state(
        'identity'    => $location->{'identity'},
        'key_role'    => $location->{'key_role'},
        'current_pub' => $pin_pub,
    );
    my $record = {
        'identity'      => $location->{'identity'},
        'key_role'      => $location->{'key_role'},
        'pin_pub'       => $pin_pub,
        'state'         => $state,
        'statements'    => [],
        'equivocations' => {},
        'events'        => [],
    };

    foreach my $event_index ( 1 .. $event_count ) {
        my $event_line = _take_line( $body, \$offset );
        my ( $type, $first_id, $second_id, $length );
        if ( $event_line =~ m|\Astatement ([A-Z2-7]{77}) (\d+)\z| ) {
            ( $type, $first_id, $length ) = ( 'statement', $1, $2 );
        } elsif ( $event_line
            =~ m|\Aequivocation ([A-Z2-7]{77}) ([A-Z2-7]{77}) (\d+)\z| ) {
            ( $type, $first_id, $second_id, $length )
                = ( 'equivocation', $1, $2, $3 );
        } else {
            _refuse( 'damaged event %d header', $event_index );
        }
        _refuse( 'damaged event %d length', $event_index )
            if not _number($length)
            or $length < 1
            or $length > MAX_STATEMENT
            or $offset + $length > length $body;
        my $wire = substr( $body, $offset, $length );
        $offset += $length;
        my $parsed = _statement_record( $wire,
            $type eq 'statement' ? $first_id : $second_id );

        if ( $type eq 'statement' ) {
            my $next = verify_statement( $state, $wire, MAX_NOW );
            _refuse( 'stored statement %d does not verify : %s',
                $event_index, ref $next ? 'state' : $next )
                if not ref $next;
            _refuse( 'stored statement %d does not advance the head',
                $event_index )
                if $next->{'previous'} eq $state->{'previous'}
                && $next->{'sequence'} eq $state->{'sequence'};
            $state = $next;
            push $record->{'statements'}->@*, $wire;
            push $record->{'events'}->@*,
                { 'type' => 'statement', 'id' => $first_id, 'wire' => $wire };
        } else {
            _refuse( 'equivocation event %d is not at the current head',
                $event_index )
                if $state->{'previous'} ne $first_id
                or $state->{'previous'} eq $second_id
                or exists $state->{'equivocation'}{ $parsed->{'sequence'} };
            my $next = verify_statement( $state, $wire, MAX_NOW );
            _refuse( 'stored equivocation %d does not verify : %s',
                $event_index, ref $next ? 'state' : $next )
                if ( $next // '' ) ne 'equivocation';
            my $original = $record->{'statements'}[-1] // '';
            $state->{'equivocation'}{ $parsed->{'sequence'} }
                = { $first_id => TRUE, $second_id => TRUE };
            $record->{'equivocations'}{ $parsed->{'sequence'} }
                = [ $original, $wire ];
            push $record->{'events'}->@*,
                {
                'type'        => 'equivocation',
                'original_id' => $first_id,
                'id'          => $second_id,
                'wire'        => $wire,
                };
        }
    }
    _refuse('trailing bytes after stored events') if $offset != length $body;
    _refuse('stored head sequence does not match its history')
        if $state->{'sequence'} ne $expected_sequence;
    _refuse('stored head id does not match its history')
        if $state->{'previous'} ne $expected_previous;
    $record->{'state'} = $state;
    return $record;
}

sub _encode {
    my $record = shift;
    my $bytes  = join '',
        FORMAT_LABEL . "\n",
        "identity $record->{'identity'}\n",
        "key_role $record->{'key_role'}\n",
        'pin_pub ' . b32( $record->{'pin_pub'} ) . "\n",
        "sequence $record->{'state'}{'sequence'}\n",
        "previous $record->{'state'}{'previous'}\n",
        'events ' . scalar( $record->{'events'}->@* ) . "\n";
    foreach my $event ( $record->{'events'}->@* ) {
        if ( $event->{'type'} eq 'statement' ) {
            $bytes .= sprintf "statement %s %d\n",
                $event->{'id'}, length $event->{'wire'};
        } else {
            $bytes .= sprintf "equivocation %s %s %d\n",
                $event->{'original_id'}, $event->{'id'},
                length $event->{'wire'};
        }
        $bytes .= $event->{'wire'};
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

sub witness_pin {
    my $location = _location(@_);
    my %opt      = @_;
    my $public   = $opt{'current_pub'} // '';
    _refuse('pinned public key must be 32 bytes') if length $public != 32;
    _refuse('pinned public key is weak')
        if AMOS7::C25519::small_order($public);
    my $lock   = _lock( $location, TRUE );
    my $record = _read_store( $location, $lock );
    if ( defined $record ) {
        _refuse('an existing pin is never replaced')
            if $record->{'pin_pub'} ne $public;
        return $record;
    }
    $record = {
        'identity' => $location->{'identity'},
        'key_role' => $location->{'key_role'},
        'pin_pub'  => $public,
        'state'    => genesis_state(
            'identity'    => $location->{'identity'},
            'key_role'    => $location->{'key_role'},
            'current_pub' => $public,
        ),
        'statements'    => [],
        'equivocations' => {},
        'events'        => [],
    };
    _publish( $location, _encode($record) );
    _mark_pinned($lock);
    return $record;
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
        : (),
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

    my $lock   = _lock($location);
    my $record = _read_store( $location, $lock )
        // _refuse('no explicit pin exists');
    my $state = $record->{'state'};
    my ( $accepted, $changed ) = ( 0, FALSE );
    my $failure;
    foreach my $index ( 0 .. $wires->$#* ) {
        my $wire = $wires->[$index] // '';
        my $next = verify_statement( $state, $wire, $opt{'now'} );
        if ( ref $next eq 'HASH' ) {
            $accepted++;
            my $advanced = $next->{'previous'} ne $state->{'previous'}
                || $next->{'sequence'} ne $state->{'sequence'};
            if ($advanced) {
                my $parsed = parse_statement($wire);
                push $record->{'statements'}->@*, $wire;
                push $record->{'events'}->@*,
                    {
                    'type' => 'statement',
                    'id'   => $parsed->{'id'},
                    'wire' => $wire,
                    };
                $changed = TRUE;
            }
            $state = $next;
            next;
        }

        $failure = _failure( $index + 1, $wire, $next );
        if ( $next eq 'equivocation' ) {
            my $parsed   = parse_statement($wire);
            my $sequence = $parsed->{'sequence'};
            if ( not exists $state->{'equivocation'}{$sequence} ) {
                my $original     = $record->{'statements'}[-1] // '';
                my $original_id  = statement_id($original);
                my $evidence_ids = {
                    $original_id    => TRUE,
                    $parsed->{'id'} => TRUE,
                };
                $state->{'equivocation'}{$sequence} = $evidence_ids;
                $record->{'equivocations'}{$sequence}
                    = [ $original, $wire ];
                push $record->{'events'}->@*,
                    {
                    'type'        => 'equivocation',
                    'original_id' => $original_id,
                    'id'          => $parsed->{'id'},
                    'wire'        => $wire,
                    };
                $changed = TRUE;
            }
        }
        last;
    }
    $record->{'state'} = $state;
    _publish( $location, _encode($record) ) if $changed;
    return {
        'accepted'      => $accepted,
        'changed'       => $changed,
        'failure'       => $failure,
        'state'         => $state,
        'statements'    => $record->{'statements'},
        'equivocations' => $record->{'equivocations'},
        'events'        => $record->{'events'},
        'identity'      => $record->{'identity'},
        'key_role'      => $record->{'key_role'},
        'pin_pub'       => $record->{'pin_pub'},
    };
}

1;

#,,,,,.,.,,.,,..,,,.,,...,,,,,,,.,,.,,,,,,,,.,..,,...,...,..,,.,.,.,,,..,,,..,
#WVBDLPWPCLUU6UUALWAGEXRHM7L7TK4GMA3BNLZZU3H2VAHS24BUDH7ZAAFUQAVHCI37ZE5F2DKWS
#\\\|DUENX6SEO6OLBYMIHK7KANDLGBQ6YOSMCAJGCD6233UUV457Y2Q \ / AMOS7 \ YOURUM ::
#\[7]64JUGPODRD7I4BN4Z7T6ATFOGGPJAIOGAEJPNUZFZPQ67S24G4CI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
