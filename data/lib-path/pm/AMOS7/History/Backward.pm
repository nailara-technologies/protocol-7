package AMOS7::History::Backward;
our $VERSION = qw| AMOS7::History::Backward-VERSION.BOMHSLQ |;

use v5.32.0;
use strict;
use English;
use warnings;

use Exporter;
use base qw| Exporter |;
use vars qw| @EXPORT_OK |;

use AMOS7::CHKSUM qw| amos_chksum |;

@EXPORT_OK = qw| new_state state_at truncate compact read_until_known rebase
    differences checksum line_diff apply_line_diff |;

sub _refuse {
    my $message = shift;
    die sprintf( "history : $message\n", @ARG );
}

sub checksum {
    my $state = shift;
    _refuse('state must be defined text') if not defined $state or ref $state;
    return amos_chksum( \$state );
}

sub _codec {
    my $opt   = shift;
    my $diff  = $opt->{'diff'}  // \&line_diff;
    my $apply = $opt->{'apply'} // \&apply_line_diff;
    _refuse('diff codec must contain code references')
        if ref $diff ne qw| CODE |
        or ref $apply ne qw| CODE |;
    return ( $diff, $apply );
}

sub _verify_head {
    my $history = shift;
    _refuse('history must be a hash reference')
        if ref $history ne qw| HASH |;
    _refuse('history differentials must be an array reference')
        if ref $history->{'differentials'} ne qw| ARRAY |;
    _refuse('history state must be defined text')
        if not defined $history->{'state'}
        or ref $history->{'state'};
    _refuse('history header checksum is missing')
        if not defined $history->{'checksum'}
        or not length $history->{'checksum'};
    _refuse('head checksum mismatch')
        if checksum( $history->{'state'} ) ne $history->{'checksum'};
    return;
}

sub _copy_data {
    my $data = shift;
    return [ map { _copy_data($ARG) } $data->@* ]
        if ref $data eq qw| ARRAY |;
    return { map { $ARG => _copy_data( $data->{$ARG} ) } keys $data->%* }
        if ref $data eq qw| HASH |;
    return $data;
}

sub _copy_history {
    my ( $history, $differentials ) = @ARG;
    return {
        checksum      => $history->{'checksum'},
        state         => $history->{'state'},
        differentials => _copy_data( $differentials // [] ),
    };
}

sub _states {
    my ( $history, $opt ) = @ARG;
    _verify_head($history);
    my ( undef, $apply ) = _codec( $opt // {} );
    my @states = [ $history->{'checksum'}, $history->{'state'} ];
    for my $entry ( $history->{'differentials'}->@* ) {
        _refuse('differential must be a hash reference')
            if ref $entry ne qw| HASH |;
        _refuse('differential source checksum does not join the chain')
            if not defined $entry->{'from'}
            or $entry->{'from'} ne $states[-1][0];
        _refuse('differential target checksum is missing')
            if not defined $entry->{'to'}
            or not length $entry->{'to'};
        my $state = $apply->( $states[-1][1], $entry->{'diff'} );
        _refuse( 'checksum mismatch at differential target [ %s ]',
            $entry->{'to'} )
            if checksum($state) ne $entry->{'to'};
        push @states, [ $entry->{'to'}, $state ];
    }
    return \@states;
}

sub new_state {
    my ( $history, $new_state, %opt ) = @ARG;
    _refuse('new state must be defined text')
        if not defined $new_state or ref $new_state;
    my $new_checksum = checksum($new_state);
    if ( not defined $history ) {
        return {
            checksum      => $new_checksum,
            state         => $new_state,
            differentials => [],
        };
    }
    _verify_head($history);
    my ($diff) = _codec( \%opt );
    unshift $history->{'differentials'}->@*,
        {
        from => $new_checksum,
        to   => $history->{'checksum'},
        diff => $diff->( $new_state, $history->{'state'} ),
        };
    $history->{'checksum'} = $new_checksum;
    $history->{'state'}    = $new_state;
    return $history;
}

sub state_at {
    my ( $history, $wanted, %opt ) = @ARG;
    _refuse('target checksum must be defined')
        if not defined $wanted or not length $wanted;
    my $states = _states( $history, \%opt );
    for my $state ( $states->@* ) {
        return $state->[1] if $state->[0] eq $wanted;
    }
    _refuse( 'checksum is not reachable [ %s ]', $wanted );
}

sub truncate {
    my ( $history, $keep ) = @ARG;
    _verify_head($history);
    _refuse('keep count must be a non-negative integer')
        if not defined $keep or $keep !~ m|\A[0-9]+\z|;
    my $count = $history->{'differentials'}->@*;
    splice $history->{'differentials'}->@*, $keep if $keep < $count;
    return $history;
}

sub compact {
    my ( $history, $keep_checksums, %opt ) = @ARG;
    _refuse('keep checksums must be an array reference')
        if ref $keep_checksums ne qw| ARRAY |;
    my $states = _states( $history, \%opt );
    my %known  = map { $ARG->[0] => 1 } $states->@*;
    my %keep   = map { $ARG      => 1 } $keep_checksums->@*;
    for my $wanted ( keys %keep ) {
        _refuse( 'cannot keep unknown checksum [ %s ]', $wanted )
            if not $known{$wanted};
    }
    my ($diff)     = _codec( \%opt );
    my $last       = $history->{'differentials'}->@* - 1;
    my @boundaries = grep {
        $keep{ $history->{'differentials'}[$ARG]{'to'} } or $ARG == $last
    } 0 .. $last;
    my @compacted;
    my $newer = 0;
    for my $boundary (@boundaries) {
        my $older = $boundary + 1;
        push @compacted,
            {
            from => $states->[$newer][0],
            to   => $states->[$older][0],
            diff => $diff->( $states->[$newer][1], $states->[$older][1] ),
            };
        $newer = $older;
    }
    $history->{'differentials'} = \@compacted;
    return $history;
}

sub read_until_known {
    my ( $history, $known_checksums ) = @ARG;
    _refuse('known checksums must be a hash reference')
        if ref $known_checksums ne qw| HASH |;
    _verify_head($history);
    return _copy_history($history)
        if $known_checksums->{ $history->{'checksum'} };
    my @newer;
    for my $entry ( $history->{'differentials'}->@* ) {
        push @newer, $entry;
        last if $known_checksums->{ $entry->{'to'} };
    }
    return _copy_history( $history, \@newer );
}

sub differences {
    my ( $history, $receiver_checksum ) = @ARG;
    _refuse('receiver checksum must be defined')
        if not defined $receiver_checksum or not length $receiver_checksum;
    my $result = read_until_known( $history, { $receiver_checksum => 1 } );
    _refuse( 'receiver checksum is not reachable [ %s ]', $receiver_checksum )
        if $receiver_checksum ne $history->{'checksum'}
        and not grep { $ARG->{'to'} eq $receiver_checksum }
        $result->{'differentials'}->@*;
    return $result;
}

sub rebase {
    my ( $truncated, $older, %opt ) = @ARG;
    my $new_states = _states( $truncated, \%opt );
    my $old_states = _states( $older,     \%opt );
    my %old_position;
    $old_position{ $old_states->[$ARG][0] } = $ARG
        for 0 .. $old_states->@* - 1;
    my $joint;
    for my $position ( 0 .. $new_states->@* - 1 ) {
        my $sum = $new_states->[$position][0];
        if ( exists $old_position{$sum} ) {
            $joint = [ $position, $old_position{$sum}, $sum ];
            last;
        }
    }
    _refuse('no shared checksum joint exists') if not defined $joint;
    my @newer = $truncated->{'differentials'}->@[ 0 .. $joint->[0] - 1 ];
    my @tail  = $older->{'differentials'}
        ->@[ $joint->[1] .. $older->{'differentials'}->@* - 1 ];
    return _copy_history( $truncated, [ @newer, @tail ] );
}

sub line_diff {
    my ( $newer, $older ) = @ARG;
    my @new_lines = split m|(?<=\n)|, $newer;
    my @old_lines = split m|(?<=\n)|, $older;
    my $new_count = @new_lines;
    my $old_count = @old_lines;
    my @length    = map { [ (0) x ( $old_count + 1 ) ] } 0 .. $new_count;
    for my $new_pos ( reverse 0 .. $new_count - 1 ) {
        for my $old_pos ( reverse 0 .. $old_count - 1 ) {
            $length[$new_pos][$old_pos]
                = $new_lines[$new_pos] eq $old_lines[$old_pos]
                ? $length[ $new_pos + 1 ][ $old_pos + 1 ] + 1
                : (
                $length[ $new_pos + 1 ][$old_pos]
                    > $length[$new_pos][ $old_pos + 1 ]
                ? $length[ $new_pos + 1 ][$old_pos]
                : $length[$new_pos][ $old_pos + 1 ]
                );
        }
    }
    my @changes;
    my ( $new_pos, $old_pos ) = ( 0, 0 );
    while ( $new_pos < $new_count and $old_pos < $old_count ) {
        if ( $new_lines[$new_pos] eq $old_lines[$old_pos] ) {
            push @changes, [ qw| = |, $new_lines[$new_pos] ];
            ++$new_pos;
            ++$old_pos;
        } elsif ( $length[ $new_pos + 1 ][$old_pos]
            >= $length[$new_pos][ $old_pos + 1 ] ) {
            push @changes, [ qw| - |, $new_lines[$new_pos] ];
            ++$new_pos;
        } else {
            push @changes, [ qw| + |, $old_lines[$old_pos] ];
            ++$old_pos;
        }
    }
    while ( $new_pos < $new_count ) {
        push @changes, [ qw| - |, $new_lines[$new_pos] ];
        ++$new_pos;
    }
    while ( $old_pos < $old_count ) {
        push @changes, [ qw| + |, $old_lines[$old_pos] ];
        ++$old_pos;
    }
    return \@changes;
}

sub apply_line_diff {
    my ( $newer, $changes ) = @ARG;
    _refuse('line differential must be an array reference')
        if ref $changes ne qw| ARRAY |;
    my @new_lines = split m|(?<=\n)|, $newer;
    my @old_lines;
    my $position = 0;
    for my $change ( $changes->@* ) {
        _refuse('line change must contain an operation and text')
            if ref $change ne qw| ARRAY |
            or $change->@* != 2;
        my ( $operation, $line ) = $change->@*;
        if ( $operation eq qw| + | ) {
            push @old_lines, $line;
            next;
        }
        _refuse('line differential exceeds its source state')
            if $position >= @new_lines;
        _refuse('line differential does not match its source state')
            if $operation ne qw| - | and $operation ne qw| = |
            or $new_lines[$position] ne $line;
        push @old_lines, $line if $operation eq qw| = |;
        ++$position;
    }
    _refuse('line differential leaves unprocessed source lines')
        if $position != @new_lines;
    return join q||, @old_lines;
}

1;

__END__

=head1 NAME

AMOS7::History::Backward - full current state with newest-first backward diffs

=head1 DATA MODEL

A history is a plain hash with C<checksum>, C<state>, and C<differentials>.
The checksum is the AMOS checksum of the complete, unmodified state text.
Differentials are newest first. Each plain entry has C<from> and C<to>
checksums and an opaque C<diff> payload. Applying that payload to the newer
state produces the older state named by C<to>. There are no serialized types,
code references, or storage-specific objects in the history.

The default payload is an array of C<[ operation, line ]> arrays. Operations
C<=> and C<-> consume one line from the newer state; C<+> inserts one older
line. The final C<+> operation is an addition in the backward direction.

C<new_state>, C<truncate>, and C<compact> modify and return their history.
C<read_until_known>, C<differences>, and C<rebase> return independent copies.
Truncation and compaction never replace the head checksum or complete state.
Compaction retains requested intermediate checksums and the oldest reachable
checksum; the latter bounds the final squashed differential.

=head1 SWAPPABLE DIFF CODEC

Operations that create or apply differentials accept trailing named options
C<diff> and C<apply>. Both are code references with the same direction as
C<line_diff( $newer, $older )> and C<apply_line_diff( $newer, $diff )>.
Supply the same codec when reading or compacting histories made with it.
The history operations depend only on this interface and the plain entry
fields, allowing an N7FS differential implementation to replace the codec.

=cut

#,,,.,,,.,.,,,..,,.,.,,,.,,..,,..,...,,.,,,,,,..,,...,..,,.,.,...,,..,..,,,..,
#4ZZLRKOP7AGY5PO57657QY2ZFDYIXTX6VMZBF4VE7SFR5FBQQJZ2XIZREJSNT2UCIIY46RNW4DYLG
#\\\|QCGBGQ7NQOQ7EVRQEY3QPH5QRPZQTDHNZAZFSVNMN7MGHEA5JJT \ / AMOS7 \ YOURUM ::
#\[7]5JUAKFMEY4EI6OZ4TCRE4AQEYHL3NSSFKTNTGX7LPJ3QD6K5Z4BY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
