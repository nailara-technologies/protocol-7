package AMOS7::InputRouter;
our $VERSION = qw| AMOS7::InputRouter-VERSION.EJNRDYY |;

use v5.32;
use strict;
use warnings;
use English;

use constant TRUE  => 5;
use constant FALSE => 0;

my %modifier_name = map { $ARG => TRUE } qw|
    Shift_L Shift_R Control_L Control_R Alt_L Alt_R Meta_L Meta_R
    Super_L Super_R Hyper_L Hyper_R Caps_Lock Num_Lock ISO_Level3_Shift
    |;

sub new {
    my ( $class, $args ) = @ARG;
    die 'local_host, peer_host and backend required'
        if ref $args ne 'HASH'
        or not length $args->{'local_host'} // ''
        or not length $args->{'peer_host'}  // ''
        or ref $args->{'backend'} ne 'HASH';

    my $self = {
        'local_host'          => $args->{'local_host'},
        'peer_host'           => $args->{'peer_host'},
        'backend'             => $args->{'backend'},
        'send'                => $args->{'send'}    // sub { return TRUE },
        'persist'             => $args->{'persist'} // sub { return TRUE },
        'now'                 => $args->{'now'}     // sub { return 0 },
        'links'               => $args->{'links'}   // [],
        'controller'          => $args->{'controller'} ? TRUE : FALSE,
        'local_input_policy'  => $args->{'local_input_policy'} // 'revoke',
        'take_back'           => $args->{'take_back'}  // 'Scroll_Lock',
        'epoch_seed'          => $args->{'epoch_seed'} // 'phase1',
        'epoch_counter'       =>  0,
        'sequence'            =>  0,
        'reply_sequence'      =>  0,
        'last_sequence'       => -1,
        'last_reply_sequence' =>  0,
        'state'               => 'idle',
        'role'                => 'none',
        'physical_keys'       => {},
        'physical_buttons'    => {},
        'source_modifiers'    => {},
        'desired_modifiers'   => {},
        'injected_keys'       => {},
        'injected_buttons'    => {},
        'suppressed_keys'     => {},
        'suppressed_buttons'  => {},
        'queue'               => [],
        'unacked'             => {},
        'motion_remainder'    => { 'x' => 0, 'y' => 0 },
        'target_pointer'      => { 'x' => 0, 'y' => 0 },
        'held_off'            => FALSE,
        'retry_blocked'       => FALSE,
        'needs_neutral'       => FALSE,
        'queue_limit'         => $args->{'queue_limit'} // 512,
    };
    return bless $self, $class;
}

sub state      { return $_[0]->{'state'} }
sub role       { return $_[0]->{'role'} }
sub epoch      { return $_[0]->{'epoch'} }
sub held_off   { return $_[0]->{'held_off'} ? TRUE : FALSE }
sub queue_size { return scalar $_[0]->{'queue'}->@* }

sub is_modifier {
    my ( undef, $key ) = @ARG;
    return exists $modifier_name{ $key // '' } ? TRUE : FALSE;
}

sub map_entry {
    my ( undef, $link, $position ) = @ARG;
    die 'edge link and position required'
        if ref $link ne 'HASH' or not defined $position;

    my $source_start = $link->{'source_interval'}[0];
    my $source_end   = $link->{'source_interval'}[1];
    my $target_start = $link->{'target_interval'}[0];
    my $target_end   = $link->{'target_interval'}[1];
    die 'invalid edge interval'
        if not defined $source_end
        or not defined $target_end
        or $source_end <= $source_start
        or $target_end < $target_start;

    my $fraction
        = ( $position - $source_start ) / ( $source_end - $source_start );
    $fraction = 0 if $fraction < 0;
    $fraction = 1 if $fraction > 1;
    my $offset = $link->{'entry_offset'} // 0;
    my $mapped
        = int($target_start + $offset
            + $fraction * ( $target_end - $target_start )
            + 0.5 );
    $mapped = $target_start if $mapped < $target_start;
    $mapped = $target_end   if $mapped > $target_end;

    my $edge = $link->{'target_edge'} // 'left';
    my $x    = $edge eq 'left' ? 0 : $link->{'target_width'} - 1;
    return { 'x' => $x, 'y' => $mapped };
}

sub crossing {
    my ( $self, $event ) = @ARG;
    return undef if $self->{'state'} ne 'idle' or $self->{'needs_neutral'};
    return undef if not $self->{'controller'}  or $self->{'held_off'};
    return undef if ( $event->{'type'} // '' ) ne 'motion';

    for my $link ( $self->{'links'}->@* ) {
        next if $link->{'source_host'} ne $self->{'local_host'};
        next if $link->{'target_host'} ne $self->{'peer_host'};
        my $edge    = $link->{'source_edge'};
        my $outward = $edge eq 'right' && $event->{'dx'} > 0
            || $edge eq 'left' && $event->{'dx'} < 0;
        next if not $outward;

        my $boundary
            = $edge eq 'right'
            ? $link->{'source_width'} - 1
            : 0;
        my $on_boundary
            = $edge eq 'right'
            ? $event->{'x'} >= $boundary
            : $event->{'x'} <= $boundary;
        next if not $on_boundary;
        next
            if $event->{'y'} < $link->{'source_interval'}[0]
            or $event->{'y'} > $link->{'source_interval'}[1];
        return $link;
    }
    return undef;
}

sub begin_cross {
    my ( $self, $link, $event ) = @ARG;
    return FALSE
        if $self->{'held_off'}
        or $self->{'retry_blocked'}
        or not $self->{'controller'};

    $self->{'epoch_counter'}++;
    $self->{'epoch'} = join '-', $self->{'local_host'},
        $self->{'epoch_seed'}, $self->{'epoch_counter'};
    $self->{'sequence'}            = 0;
    $self->{'last_sequence'}       = -1;
    $self->{'last_reply_sequence'} = 0;
    $self->{'unacked'}             = {};
    $self->{'queue'}               = [];
    $self->{'role'}                = 'source';
    $self->{'state'}               = 'crossing';
    $self->{'active_link'}         = $link;
    $self->{'home'}         = { 'x' => $event->{'x'}, 'y' => $event->{'y'} };
    $self->{'entry'}        = $self->map_entry( $link, $event->{'y'} );
    $self->{'target_ready'} = FALSE;
    $self->{'source_modifiers'} = {
        map  { $ARG => TRUE }
        grep { $self->is_modifier($ARG) }
            keys $self->{'physical_keys'}->%*
    };
    $self->{'suppressed_keys'} = {
        map  { $ARG => TRUE }
        grep { not $self->is_modifier($ARG) }
            keys $self->{'physical_keys'}->%*
    };
    $self->{'suppressed_buttons'} = { $self->{'physical_buttons'}->%* };

    my $frame = $self->_frame(
        'enter',
        {   'seq'        => 0,
            'entry_x'    => $self->{'entry'}{'x'},
            'entry_y'    => $self->{'entry'}{'y'},
            'layout_rev' => $link->{'layout_rev'} // 1,
            'neutral'    => $self->_source_neutral ? 1 : 0,
            'modifiers'  => $self->_modifier_list,
        }
    );
    $self->_send($frame);
    return TRUE;
}

sub capture_batch {
    my ( $self, @events ) = @ARG;
    my @expanded;

    for ( my $index = 0; $index < @events; $index++ ) {
        my $event = $events[$index];
        my $next  = $events[ $index + 1 ];
        if (    defined $next
            and ( $event->{'type'} // '' ) eq 'key'
            and ( $next->{'type'}  // '' ) eq 'key'
            and !$event->{'pressed'}
            and $next->{'pressed'}
            and $event->{'key'} eq $next->{'key'}
            and ( $event->{'time'} // 0 ) > 0
            and $event->{'time'} == $next->{'time'} ) {
            $index++;
            next;
        }
        push @expanded, $event;
    }

    for my $event (@expanded) {
        next if $event->{'synthetic'};
        my $type = $event->{'type'} // '';

        if (    $type eq 'key'
            and $event->{'pressed'}
            and $event->{'key'} eq $self->{'take_back'} ) {
            $self->take_back;
            next;
        }

        if ( $type eq 'key' ) {
            $self->{'physical_keys'}{ $event->{'key'} }
                = $event->{'pressed'} ? TRUE : FALSE;
            delete $self->{'physical_keys'}{ $event->{'key'} }
                if not $event->{'pressed'};
            if ( $self->is_modifier( $event->{'key'} ) ) {
                if ( $event->{'pressed'} ) {
                    $self->{'source_modifiers'}{ $event->{'key'} } = TRUE;
                } else {
                    delete $self->{'source_modifiers'}{ $event->{'key'} };
                }
            }
        } elsif ( $type eq 'button' ) {
            $self->{'physical_buttons'}{ $event->{'button'} }
                = $event->{'pressed'} ? TRUE : FALSE;
            delete $self->{'physical_buttons'}{ $event->{'button'} }
                if not $event->{'pressed'};
        }

        if (    $self->{'role'} eq 'target'
            and $self->{'state'} =~ m{^(crossing|remote-active)$}
            and $self->{'local_input_policy'} eq 'revoke'
            and $type =~ m{^(motion|key|button)$} ) {
            $self->revoke_local('deliberate-local-input');
            next;
        }

        if ( $self->{'needs_neutral'} ) {
            if ( $self->_physical_neutral ) {
                $self->{'needs_neutral'} = FALSE;
                $self->{'state'}         = 'idle';
                $self->{'role'}          = 'none';
            }
            next;
        }

        if (    $self->{'role'} eq 'source'
            and $self->{'state'} =~ m{^(crossing|remote-active)$} ) {
            $self->_capture_remote($event);
        } elsif ( $self->{'state'} eq 'idle' ) {
            if ( my $link = $self->crossing($event) ) {
                $self->begin_cross( $link, $event );
            }
        }
    }
    return TRUE;
}

sub _capture_remote {
    my ( $self, $event ) = @ARG;
    my $type = $event->{'type'} // '';

    if ( $type eq 'motion' ) {
        my $link  = $self->{'active_link'};
        my $ratio = $link->{'pointer_ratio'} // 1;
        my %delta;
        for my $axis (qw| x y |) {
            my $value = $event->{ 'd' . $axis } * $ratio * 1024
                + $self->{'motion_remainder'}{$axis};
            my $whole = int($value);
            $self->{'motion_remainder'}{$axis} = $value - $whole;
            $delta{$axis} = $whole;
        }
        return if not $delta{'x'} and not $delta{'y'};
        $self->_emit(
            { 'type' => 'motion', 'dx' => $delta{'x'}, 'dy' => $delta{'y'} }
        );
    } elsif ( $type eq 'key' ) {
        my $key = $event->{'key'};
        if ( $self->{'state'} eq 'crossing' and not $self->is_modifier($key) )
        {
            if ( $event->{'pressed'} ) {
                $self->{'suppressed_keys'}{$key} = TRUE;
            } else {
                delete $self->{'suppressed_keys'}{$key};
            }
        } elsif ( $self->is_modifier($key) ) {
            $self->_emit(
                {   'type'      => 'modifiers',
                    'modifiers' => $self->_modifier_list
                }
            );
        } elsif ( $self->{'suppressed_keys'}{$key} ) {
            delete $self->{'suppressed_keys'}{$key}
                if not $event->{'pressed'};
        } else {
            $self->_emit(
                {   'type'    => 'key',
                    'key'     => $key,
                    'pressed' => $event->{'pressed'} ? 1 : 0
                }
            );
        }
    } elsif ( $type eq 'button' ) {
        my $button = $event->{'button'};
        if ( $self->{'state'} eq 'crossing' ) {
            if ( $event->{'pressed'} ) {
                $self->{'suppressed_buttons'}{$button} = TRUE;
            } else {
                delete $self->{'suppressed_buttons'}{$button};
            }
        } elsif ( $self->{'suppressed_buttons'}{$button} ) {
            delete $self->{'suppressed_buttons'}{$button}
                if not $event->{'pressed'};
        } else {
            $self->_emit(
                {   'type'    => 'button',
                    'button'  => $button,
                    'pressed' => $event->{'pressed'} ? 1 : 0
                }
            );
        }
    }

    $self->_activate_if_neutral if $self->{'state'} eq 'crossing';
    return TRUE;
}

sub _emit {
    my ( $self, $event ) = @ARG;
    if ( $self->{'state'} eq 'remote-active' ) {
        $self->_send( $self->_frame( $event->{'type'}, $event ) );
        return TRUE;
    }

    my $queue = $self->{'queue'};
    if (    $event->{'type'} eq 'motion'
        and @$queue
        and $queue->[-1]{'type'} eq 'motion' ) {
        $queue->[-1]{'dx'} += $event->{'dx'};
        $queue->[-1]{'dy'} += $event->{'dy'};
    } else {
        push @$queue, $event;
    }
    if ( @$queue > $self->{'queue_limit'} ) {
        $self->fence('transition-queue-full');
        return FALSE;
    }
    return TRUE;
}

sub _activate_if_neutral {
    my ($self) = @ARG;
    return FALSE if $self->{'state'} ne 'crossing';
    return FALSE if not $self->{'target_ready'};
    return FALSE if not $self->_source_neutral;
    return FALSE if $self->{'activate_sent'};

    return $self->fence('local-grab-refused')
        if not $self->{'backend'}{'grab'}->();
    $self->{'backend'}{'hide_cursor'}->();
    $self->{'backend'}{'marker'}->(
        'remote-active',
        'controlling ' . $self->{'peer_host'} . ' : shared-input'
    );
    $self->{'activate_sent'} = TRUE;
    $self->_send( $self->_frame( 'activate', { 'neutral' => 1 } ) );
    return TRUE;
}

sub source_reply {
    my ( $self, $reply ) = @ARG;
    return FALSE if $self->{'role'} ne 'source';
    return FALSE if ( $reply->{'epoch'} // '' ) ne ( $self->{'epoch'} // '' );
    return FALSE
        if ( $reply->{'reply_seq'} // 0 ) <= $self->{'last_reply_sequence'};
    $self->{'last_reply_sequence'} = $reply->{'reply_seq'};

    if ( defined $reply->{'ack'} ) {
        delete $self->{'unacked'}{$ARG}
            for grep { $ARG <= $reply->{'ack'} } keys $self->{'unacked'}->%*;
    }

    my $status = $reply->{'status'} // '';
    if ( $status eq 'ready' and $self->{'state'} eq 'crossing' ) {
        $self->{'target_ready'} = TRUE;
        $self->_activate_if_neutral;
    } elsif ( $status eq 'active' and $self->{'state'} eq 'crossing' ) {
        $self->{'state'} = 'remote-active';
        my @queued = $self->{'queue'}->@*;
        $self->{'queue'} = [];
        $self->_emit($ARG) for @queued;
    } elsif ( $status =~ m{^(return|released)$} ) {
        $self->_local_cleanup;
        $self->{'state'} = 'idle';
        $self->{'role'}  = 'none';
    } elsif ( $status =~ m{^(held-off|revoked|fenced|stale|refused)$} ) {
        $self->{'retry_blocked'} = TRUE if $status eq 'held-off';
        $self->fence( 'target-' . $status );
    }
    return TRUE;
}

sub heartbeat {
    my ($self) = @ARG;
    return $self->_frame('heartbeat');
}

sub allow_retry {
    my ($self) = @ARG;
    $self->{'retry_blocked'} = FALSE;
    return TRUE;
}

sub receive_frame {
    my ( $self, $frame ) = @ARG;
    return $self->_reply( 'refused', $frame, 'invalid-frame' )
        if ref $frame ne 'HASH'
        or ( $frame->{'source'} // '' ) ne $self->{'peer_host'}
        or ( $frame->{'target'} // '' ) ne $self->{'local_host'}
        or ( $frame->{'epoch'}  // '' ) !~ m{^[A-Za-z0-9-]+$}
        or ( $frame->{'seq'}    // '' ) !~ m{^\d+$};

    my $kind = $frame->{'kind'} // '';
    return $self->_reply( 'held-off', $frame, 'deliberate-grant-required' )
        if $self->{'held_off'};

    if ( $kind eq 'enter' ) {
        if ( ( $self->{'epoch'} // '' ) eq $frame->{'epoch'}
            and $self->{'role'} eq 'target' ) {
            return $self->_reply( 'ready', $frame,
                'release-and-neutral-complete' );
        }
        return $self->_reply( 'refused', $frame, 'invalid-enter-sequence' )
            if $frame->{'seq'} != 0;

        $self->_release_all;
        $self->{'role'}              = 'target';
        $self->{'state'}             = 'crossing';
        $self->{'epoch'}             = $frame->{'epoch'};
        $self->{'last_sequence'}     = 0;
        $self->{'reply_sequence'}    = 0;
        $self->{'active_link'}       = $self->_return_link;
        $self->{'desired_modifiers'} = { map { $ARG => TRUE } split m{,},
            $frame->{'modifiers'} // '' };
        $self->{'target_pointer'} = {
            'x' => ( $frame->{'entry_x'} // 0 ) * 1024,
            'y' => ( $frame->{'entry_y'} // 0 ) * 1024,
        };
        $self->{'backend'}{'warp'}->(
            int( $self->{'target_pointer'}{'x'} / 1024 ),
            int( $self->{'target_pointer'}{'y'} / 1024 )
        );
        $self->_reconcile_modifiers;
        $self->{'backend'}{'marker'}->(
            'crossing',
            'controlled by '
                . $self->{'peer_host'}
                . ' : release-and-neutral'
        );
        return $self->_reply( 'ready', $frame,
            'release-and-neutral-complete' );
    }

    return $self->_reply( 'stale', $frame, 'epoch-refused' )
        if ( $self->{'epoch'} // '' ) ne $frame->{'epoch'}
        or $self->{'role'} ne 'target';
    return $self->_reply( 'stale', $frame, 'sequence-replay-refused' )
        if $frame->{'seq'} <= $self->{'last_sequence'};

    if ( $frame->{'seq'} != $self->{'last_sequence'} + 1 ) {
        $self->_release_all;
        $self->{'state'} = 'fenced';
        return $self->_reply( 'fenced', $frame, 'sequence-gap' );
    }
    $self->{'last_sequence'} = $frame->{'seq'};

    if ( $kind eq 'activate' ) {
        return $self->_reply( 'stale', $frame, 'unexpected-activate' )
            if $self->{'state'} ne 'crossing';
        $self->{'state'} = 'remote-active';
        $self->{'backend'}{'marker'}->(
            'remote-active',
            'controlled by ' . $self->{'peer_host'} . ' : shared-input'
        );
        return $self->_reply( 'active', $frame, 'target-ready' );
    }

    if ( $kind eq 'heartbeat' ) {
        return $self->_reply( $self->{'state'}, $frame, 'live' );
    }

    if ( $kind eq 'leave' ) {
        $self->_release_all;
        $self->{'backend'}{'marker'}->( 'idle', '' );
        $self->{'state'} = 'idle';
        $self->{'role'}  = 'none';
        return $self->_reply( 'released', $frame, 'ledger-released' );
    }

    if ( $kind eq 'revoke' ) {
        $self->{'held_off'} = TRUE;
        $self->_release_all;
        $self->{'backend'}{'marker'}
            ->( 'held-off', 'source held off : deliberate grant required' );
        $self->{'state'} = 'fenced';
        return $self->_reply( 'revoked', $frame, 'held-off' );
    }

    if ( $self->{'state'} ne 'remote-active' ) {
        return $self->_reply( 'stale', $frame, 'not-active' );
    }

    if ( $kind eq 'modifiers' ) {
        $self->{'desired_modifiers'}
            = { map { $ARG => TRUE } split m{,},
            $frame->{'modifiers'} // '' };
        $self->_reconcile_modifiers;
    } elsif ( $kind eq 'key' ) {
        $self->_reconcile_modifiers;
        my $key = $frame->{'key'} // '';
        return $self->_malformed( $frame, 'invalid-key' )
            if $key !~ m{^[A-Za-z0-9_]+$};
        if ( $frame->{'pressed'} ) {
            if ( not $self->{'injected_keys'}{$key} ) {
                $self->{'backend'}{'inject_key'}->( $key, TRUE );
                $self->{'injected_keys'}{$key} = TRUE;
            }
        } elsif ( $self->{'injected_keys'}{$key} ) {
            $self->{'backend'}{'inject_key'}->( $key, FALSE );
            delete $self->{'injected_keys'}{$key};
        }
        $self->{'persist'}->();
    } elsif ( $kind eq 'button' ) {
        my $button = $frame->{'button'} // '';
        return $self->_malformed( $frame, 'invalid-button' )
            if $button !~ m{^\d+$}
            or $button < 1
            or $button > 9;
        if ( $frame->{'pressed'} ) {
            if ( not $self->{'injected_buttons'}{$button} ) {
                $self->{'backend'}{'inject_button'}->( $button, TRUE );
                $self->{'injected_buttons'}{$button} = TRUE;
            }
        } elsif ( $self->{'injected_buttons'}{$button} ) {
            $self->{'backend'}{'inject_button'}->( $button, FALSE );
            delete $self->{'injected_buttons'}{$button};
        }
        $self->{'persist'}->();
    } elsif ( $kind eq 'motion' ) {
        return $self->_malformed( $frame, 'invalid-motion' )
            if ( $frame->{'dx'} // '' ) !~ m{^-?\d+$}
            or ( $frame->{'dy'} // '' ) !~ m{^-?\d+$};
        $self->{'backend'}{'inject_motion'}
            ->( $frame->{'dx'}, $frame->{'dy'} );
        $self->{'target_pointer'}{'x'} += $frame->{'dx'};
        $self->{'target_pointer'}{'y'} += $frame->{'dy'};
        if ( $self->_return_crossed( $frame->{'dx'}, $frame->{'dy'} ) ) {
            $self->_release_all;
            $self->{'backend'}{'marker'}->( 'idle', '' );
            $self->{'state'} = 'idle';
            $self->{'role'}  = 'none';
            return $self->_reply( 'return', $frame, 'return-edge' );
        }
    } else {
        $self->_release_all;
        $self->{'state'} = 'fenced';
        return $self->_reply( 'fenced', $frame, 'unknown-frame-kind' );
    }

    return $self->_reply( $self->{'state'}, $frame, 'applied' );
}

sub _return_crossed {
    my ( $self, $dx, $dy ) = @ARG;
    my $link = $self->{'active_link'} // return FALSE;
    return FALSE if $link->{'source_host'} ne $self->{'local_host'};
    my $edge = $link->{'source_edge'} // 'left';
    my $x    = int( $self->{'target_pointer'}{'x'} / 1024 );
    my $y    = int( $self->{'target_pointer'}{'y'} / 1024 );
    return TRUE
        if $edge eq 'left' && $x <= 0 && $dx < 0
        || $edge eq 'right' && $x >= $link->{'source_width'} - 1 && $dx > 0;
    return FALSE;
}

sub _return_link {
    my ($self) = @ARG;
    my ($link) = grep {
                $ARG->{'source_host'} eq $self->{'local_host'}
            and $ARG->{'target_host'} eq $self->{'peer_host'}
    } $self->{'links'}->@*;
    return $link;
}

sub _reconcile_modifiers {
    my ($self) = @ARG;
    for my $key ( keys $self->{'injected_keys'}->%* ) {
        next if not $self->is_modifier($key);
        next if $self->{'desired_modifiers'}{$key};
        $self->{'backend'}{'inject_key'}->( $key, FALSE );
        delete $self->{'injected_keys'}{$key};
    }
    for my $key ( keys $self->{'desired_modifiers'}->%* ) {
        next if not $self->is_modifier($key);
        next if $self->{'injected_keys'}{$key};
        $self->{'backend'}{'inject_key'}->( $key, TRUE );
        $self->{'injected_keys'}{$key} = TRUE;
    }
    $self->{'persist'}->();
    return TRUE;
}

sub safety_timeout {
    my ($self) = @ARG;
    $self->fence('input-silence');
    return TRUE;
}

sub link_loss {
    my ($self) = @ARG;
    $self->fence('link-loss');
    return TRUE;
}

sub take_back {
    my ($self) = @ARG;
    if ( $self->{'role'} eq 'target' ) {
        return $self->revoke_local('local-take-back');
    }
    my $epoch = $self->{'epoch'};
    if ( defined $epoch and $self->{'role'} eq 'source' ) {
        $self->_send(
            $self->_frame( 'leave', { 'reason' => 'source-take-back' } ) );
    }
    $self->fence('source-take-back');
    return TRUE;
}

sub revoke_local {
    my ( $self, $reason ) = @ARG;
    $self->{'held_off'} = TRUE;
    $self->_release_all;
    $self->_local_cleanup;
    $self->{'state'}         = 'fenced';
    $self->{'needs_neutral'} = TRUE if $self->{'role'} eq 'source';
    $self->{'backend'}{'marker'}
        ->( 'held-off', 'source held off : deliberate grant required' );
    $self->{'persist'}->();
    return TRUE;
}

sub grant_local {
    my ($self) = @ARG;
    $self->{'held_off'}      = FALSE;
    $self->{'retry_blocked'} = FALSE;
    $self->{'state'}         = 'idle';
    $self->{'role'}          = 'none';
    $self->{'needs_neutral'} = FALSE;
    $self->{'backend'}{'marker'}->( 'idle', '' );
    $self->{'persist'}->();
    return TRUE;
}

sub fence {
    my ( $self, $reason ) = @ARG;
    $self->_release_all if $self->{'role'} eq 'target';
    $self->_local_cleanup;
    $self->{'state'}         = 'fenced';
    $self->{'needs_neutral'} = TRUE;
    $self->{'last_reason'}   = $reason;
    return TRUE;
}

sub _local_cleanup {
    my ($self) = @ARG;
    $self->{'backend'}{'ungrab'}->();
    $self->{'backend'}{'show_cursor'}->();
    $self->{'backend'}{'marker'}->( 'idle', '' );
    if ( $self->{'role'} eq 'source' and defined $self->{'home'} ) {
        $self->{'backend'}{'warp'}
            ->( $self->{'home'}{'x'}, $self->{'home'}{'y'} );
    }
    $self->{'queue'}         = [];
    $self->{'unacked'}       = {};
    $self->{'target_ready'}  = FALSE;
    $self->{'activate_sent'} = FALSE;
    return TRUE;
}

sub _release_all {
    my ($self) = @ARG;
    for my $key ( sort keys $self->{'injected_keys'}->%* ) {
        $self->{'backend'}{'inject_key'}->( $key, FALSE );
    }
    for my $button ( sort keys $self->{'injected_buttons'}->%* ) {
        $self->{'backend'}{'inject_button'}->( $button, FALSE );
    }
    $self->{'injected_keys'}     = {};
    $self->{'injected_buttons'}  = {};
    $self->{'desired_modifiers'} = {};
    $self->{'persist'}->();
    return TRUE;
}

sub export_state {
    my ($self) = @ARG;
    return {
        'format'   => 'input-router-state-1',
        'peer'     => $self->{'peer_host'},
        'held_off' => $self->{'held_off'} ? 1 : 0,
        'keys'     => join( ',', sort keys $self->{'injected_keys'}->%* ),
        'buttons'  => join( ',', sort keys $self->{'injected_buttons'}->%* ),
    };
}

sub restore_state {
    my ( $self, $state ) = @ARG;
    return FALSE if ref $state ne 'HASH';
    return FALSE if ( $state->{'format'} // '' ) ne 'input-router-state-1';
    return FALSE if ( $state->{'peer'}   // '' ) ne $self->{'peer_host'};
    $self->{'held_off'}      = $state->{'held_off'} ? TRUE : FALSE;
    $self->{'injected_keys'} = {
        map { $ARG => TRUE } grep { length $ARG }
            split m{,},
        $state->{'keys'} // ''
    };
    $self->{'injected_buttons'} = {
        map { $ARG => TRUE } grep { length $ARG }
            split m{,},
        $state->{'buttons'} // ''
    };
    $self->{'role'} = 'target'
        if keys $self->{'injected_keys'}->%*
        or keys $self->{'injected_buttons'}->%*;
    $self->_release_all;
    $self->{'role'} = 'none';
    $self->{'backend'}{'marker'}
        ->( 'held-off', 'source held off : deliberate grant required' )
        if $self->{'held_off'};
    return TRUE;
}

sub _source_neutral {
    my ($self) = @ARG;
    return not keys( $self->{'suppressed_keys'}->%* )
        && not keys( $self->{'suppressed_buttons'}->%* );
}

sub _physical_neutral {
    my ($self) = @ARG;
    return not keys( $self->{'physical_keys'}->%* )
        && not keys( $self->{'physical_buttons'}->%* );
}

sub _modifier_list {
    my ($self) = @ARG;
    return join ',', sort keys $self->{'source_modifiers'}->%*;
}

sub _frame {
    my ( $self, $kind, $fields ) = @ARG;
    my $sequence
        = exists $fields->{'seq'} ? $fields->{'seq'} : ++$self->{'sequence'};
    return {
        'kind'        => $kind,
        'epoch'       => $self->{'epoch'},
        'seq'         => $sequence,
        'source'      => $self->{'local_host'},
        'target'      => $self->{'peer_host'},
        'source_time' => $self->{'now'}->(),
        'device'      => 'seat',
        $fields->%*,
    };
}

sub _send {
    my ( $self, $frame ) = @ARG;
    if ( keys( $self->{'unacked'}->%* ) >= $self->{'queue_limit'} ) {
        $self->fence('unacknowledged-queue-full');
        return FALSE;
    }
    $self->{'unacked'}{ $frame->{'seq'} } = $frame;
    $self->{'send'}->($frame);
    return TRUE;
}

sub _malformed {
    my ( $self, $frame, $reason ) = @ARG;
    $self->_release_all;
    $self->{'state'} = 'fenced';
    return $self->_reply( 'fenced', $frame, $reason );
}

sub _reply {
    my ( $self, $status, $frame, $reason ) = @ARG;
    return {
        'status'    => $status,
        'epoch'     => $frame->{'epoch'} // '',
        'reply_seq' => ++$self->{'reply_sequence'},
        'ack'       => $self->{'last_sequence'},
        'reason'    => $reason,
    };
}

1;

#,,,,,,,.,.,,,.,,,,,.,,..,.,.,...,.,,,,,,,...,..,,...,...,..,,,.,,.,.,,,,,,.,,
#W47H6AWLMWPM4YSYAO6MEZLL76FP4CWTBZNOFFG4SP73SK4B6LUOXS5QLGG5QLXF5AUP6SRK3JZI4
#\\\|CSETEAOF7HBBGHKY3YMPIEHIZTRZATHOP4CJE46UEE4DUEVJV63 \ / AMOS7 \ YOURUM ::
#\[7]3IE6PKYXBXKEX24Q4O7JRNJ4LJN42DPBSR4VW2T7CORHMNQQXUBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
