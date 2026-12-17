package AMOS7::KeySuccession::Accept;

## pure accepted-key and next-step policy over a loaded witness record.  a
## clock behind the last time seen ends nothing more, and brings nothing back
## : what had ended by then stays ended.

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

our $VERSION = qw| AMOS7::KeySuccession::Accept-VERSION.PHZY3RA |;

@EXPORT_OK = qw| accepted_keys step_allowed MIN_CLOCK DAY |;

use Math::BigInt;

use constant DAY        => 24 * 60 * 60;
use constant MIN_CLOCK  => 1767225600;
use constant THREE_DAYS => 3 * DAY;

sub _number {
    my $value = shift // '';
    return $value =~ m{\A(?:0|[1-9][0-9]{0,19})\z};
}

sub _compare {
    my ( $left, $right ) = @ARG;
    return length($left) <=> length($right) || $left cmp $right;
}

sub _add {
    my ( $left, $right ) = @ARG;
    return Math::BigInt->new($left)->badd($right)->bstr;
}

sub _min {
    my ( $left, $right ) = @ARG;
    return _compare( $left, $right ) <= 0 ? $left : $right;
}

sub _max {
    my ( $left, $right ) = @ARG;
    return _compare( $left, $right ) >= 0 ? $left : $right;
}

sub _key {
    my ( $pub, $why, $until ) = @ARG;
    return { 'pub' => $pub, 'why' => $why, 'until' => $until };
}

sub _step_at {
    my ( $record, $sequence ) = @_;
    foreach my $step ( $record->{'steps'}->@* ) {
        return $step if $step->{'sequence'} eq $sequence;
    }
    return;
}

sub _mode {
    my $record = shift;
    my $mode   = 'follow';
    foreach my $decision ( $record->{'decisions'}->@* ) {
        next if $decision->{'action'} eq 'confirm';
        $mode = $decision->{'action'};
    }
    return $mode;
}

sub _active_conflict {
    my ( $record, $policy ) = @ARG;
    my @active = sort { _compare( $a->{'sequence'}, $b->{'sequence'} ) }
        grep { $_->{'status'} eq 'active' } values $record->{'conflicts'}->%*;
    foreach my $conflict (@active) {
        my $step = _step_at( $record, $conflict->{'sequence'} )
            // die "key succession accept : conflict has no retained step\n";
        my $end = _step_end( $record, $step, $policy );
        next
            if defined $end
            and _compare( $conflict->{'at'}, $end ) >= 0;
        return $conflict;
    }
    return;
}

sub _chosen_at {
    my ( $record, $step ) = @_;
    foreach my $conflict ( values $record->{'conflicts'}->%* ) {
        next if $conflict->{'sequence'} ne $step->{'sequence'};
        next if $conflict->{'status'} ne 'chosen';
        next if $conflict->{'chosen_id'} ne $step->{'id'};
        return $conflict->{'decision_at'};
    }
    return;
}

sub _confirmed_at {
    my ( $record, $sequence ) = @_;
    my $at;
    foreach my $decision ( $record->{'decisions'}->@* ) {
        $at = $decision->{'at'}
            if $decision->{'action'} eq 'confirm'
            and $decision->{'sequence'} eq $sequence;
    }
    return $at;
}

sub _timed_end {
    my ( $step, $policy ) = @ARG;
    return if $policy->{'end'} ne 'auto';
    my $end  = _add( $step->{'at'}, $policy->{'days'} * DAY );
    my $most = _add( $step->{'at'}, $policy->{'most'} * DAY );
    $end = _min( _max( $end, $step->{'old_auth_until'} ), $most );
    return _max( $end, $step->{'valid_from'} );
}

sub _step_end {
    my ( $record, $step, $policy ) = @ARG;
    my $chosen = _chosen_at( $record, $step );
    return _max( $chosen, $step->{'valid_from'} ) if defined $chosen;
    my $until     = _timed_end( $step, $policy );
    my $confirmed = _confirmed_at( $record, $step->{'sequence'} );
    $until = defined $until ? _min( $until, $confirmed ) : $confirmed
        if defined $confirmed;
    $until = _max( $until, $step->{'valid_from'} ) if defined $until;
    return $until;
}

sub _result {
    my ( $keys, $state, $clock, $notices ) = @ARG;
    return {
        'keys'    => $keys,
        'state'   => $state,
        'clock'   => $clock,
        'notices' => $notices,
    };
}

sub accepted_keys {
    my %opt = @_;
    my $pin = $opt{'pin'};
    die "key succession accept : pin must be 32 bytes\n"
        if not defined $pin
        or length($pin) != 32
        or utf8::is_utf8($pin);
    my $now = $opt{'now'};
    die "key succession accept : invalid receiver time\n"
        if not _number($now);
    my $record = $opt{'record'};
    if ( not defined $record ) {
        die "key succession accept : absent record must be explicit\n"
            if not $opt{'absent'};
        return _result(
            [ _key( $pin, 'pin', undef ) ],
            'none',
            _compare( $now, MIN_CLOCK ) < 0 ? 'behind' : 'ok',
            [ _compare( $now, MIN_CLOCK ) < 0 ? ('clock') : () ]
        );
    }
    die "key succession accept : record must be plain loaded data\n"
        if ref $record ne 'HASH'
        or ref $record->{'steps'} ne 'ARRAY'
        or ref $record->{'decisions'} ne 'ARRAY'
        or ref $record->{'conflicts'} ne 'HASH'
        or not _number( $record->{'last_seen'} );
    my $policy = $opt{'policy'} // {};
    die "key succession accept : policy must be a hash\n"
        if ref $policy ne 'HASH';
    my $end  = $policy->{'end'}  // 'confirm';
    my $days = $policy->{'days'} // 34;
    my $most = $policy->{'most'} // 90;
    die "key succession accept : invalid end policy\n"
        if $end ne 'confirm' and $end ne 'auto';
    die "key succession accept : invalid day policy\n"
        if not _number($days)
        or not _number($most)
        or $days > $most;
    $policy = { 'end' => $end, 'days' => $days, 'most' => $most };

    my $clock
        = _compare( $now, MIN_CLOCK ) < 0
        || _compare( $now, $record->{'last_seen'} ) < 0
        ? 'behind'
        : 'ok';
    ## a machine that starts in 1970 must not bring a retired key back ##
    $now = _max( $now, $record->{'last_seen'} );
    return _result( [ _key( $pin, 'pin', undef ) ],
        'pin-only', $clock,
        [ 'pin-only', $clock eq 'behind' ? ('clock') : () ] )
        if $pin ne $record->{'pin_pub'};

    my $mode = _mode($record);
    return _result( [ _key( $pin, 'pin', undef ) ],
        'pin-only', $clock,
        [ 'pin-only', $clock eq 'behind' ? ('clock') : () ] )
        if $mode eq 'pin-only';

    if ( my $conflict = _active_conflict( $record, $policy ) ) {
        my $step = _step_at( $record, $conflict->{'sequence'} )
            // die "key succession accept : conflict has no retained step\n";
        return _result( [ _key( $step->{'old_pub'}, 'old', undef ) ],
            'conflict', $clock,
            [ 'conflict', $clock eq 'behind' ? ('clock') : () ] );
    }

    if ( not $record->{'steps'}->@* ) {
        return _result( [ _key( $pin, 'pin', undef ) ],
            'following', $clock, [ $clock eq 'behind' ? ('clock') : () ] );
    }
    my $step_at = 0;
    foreach my $next_at ( 1 .. $record->{'steps'}->$#* ) {
        my $previous_end = _step_end( $record,
            $record->{'steps'}[ $next_at - 1 ], $policy );
        last
            if not defined $previous_end
            or _compare( $now, $previous_end ) < 0;
        $step_at = $next_at;
    }
    my $step = $record->{'steps'}[$step_at];
    foreach my $field (
        qw| id sequence old_pub new_pub valid_from old_auth_until at |) {
        die "key succession accept : incomplete retained step\n"
            if not defined $step->{$field};
    }
    foreach my $field (qw| valid_from old_auth_until at |) {
        die "key succession accept : invalid retained step time\n"
            if not _number( $step->{$field} );
    }

    my $new_valid = _compare( $now, $step->{'valid_from'} ) >= 0;
    my $timed     = _timed_end( $step, $policy );
    my $until     = _step_end( $record, $step, $policy );
    my $old_alive = !defined $until
        || _compare( $now, $until ) < 0;

    my @keys;
    push @keys, _key( $step->{'new_pub'}, 'newest', undef )  if $new_valid;
    push @keys, _key( $step->{'old_pub'}, 'old',    $until ) if $old_alive;
    my $state
        = $old_alive        || !$new_valid        ? 'waiting'
        : $mode eq 'chosen' || $mode eq 'use-key' ? 'chosen'
        :                                           'following';

    my @notices;
    push @notices, 'clock' if $clock eq 'behind';
    push @notices, 'step'  if _compare( $now, $step->{'at'} ) >= 0;
    if ( defined $timed ) {
        my $middle
            = Math::BigInt->new( $step->{'at'} )->badd($timed)->bdiv(2)->bstr;
        push @notices, 'middle' if _compare( $now, $middle ) >= 0;
        my $warning = Math::BigInt->new($timed)->bsub(THREE_DAYS)->bstr;
        push @notices, 'ending' if _compare( $now, $warning ) >= 0;
    }
    return _result( \@keys, $state, $clock, \@notices );
}

sub step_allowed {
    my $result = accepted_keys(@_);
    return 'clock'    if $result->{'clock'} eq 'behind';
    return 'pin-only' if $result->{'state'} eq 'pin-only';
    return 'conflict' if $result->{'state'} eq 'conflict';
    return 'waiting'  if $result->{'state'} eq 'waiting';
    return;
}

1;

#,,.,,,.,,,,.,,..,,,,,...,.,,,.,,,...,...,.,,,..,,...,..,,..,,,,.,.,.,.,,,,.,,
#FY535G4L5R6J5PSDWVZDNND42DU26X6ON6ZNZPHZK7FOXX5T5KA4TFA2JYTVC5BX6KT7PP2YTZPXM
#\\\|KKFWIFKSKMBEXQYA5SYXTPIYCX5NWHDSIP5R3H7X6OYHT4LPKRQ \ / AMOS7 \ YOURUM ::
#\[7]F5YILJRDHD6GBQ3KABNPEBBFOHKFHYE7UYDN2E7WF5CTAJZEN6DY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
