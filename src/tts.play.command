## [:< ##

# name  = tts.play.command
# descr = shared tail of speak and play : started now, or a deferred reply

my ( $call, $ref, $prio, $who, $o ) = @ARG;
## the alias sid only : a caller-sent param never picks a session      ##
## [ route_source_sid is set by nobody ], a local direct call has none ##
## [ empty sid ]                                                       ##
my $session = $who->{'sid'} // '';
$session = $call->{'session_id'} // ''
    if not length $session and $who->{'id'} eq qw| cube |;
$session = '' if $session eq ( <session.id> // '' );

## speech target : the sending session when present with audio, else the    ##
## caller user's own present audio session, else local playback for an AMOS ##
## user here, else a refusal with the reason                                ##
my $local = FALSE;
if ( length $session and <tts.cfg.target.enabled> ) {
    my $table = <tts.target.presence> // {};
    my $host  = lc( <system.node.name> // qw| local | );
    my $live  = sub {
        my $r = shift;
        return
               ref $r eq qw| HASH |
            && $r->{'host'} eq $host
            && $r->{'state'} eq qw| present |
            && $r->{'audio'};
    };
    if ( not $live->( $table->{$session} ) ) {
        my $user = $who->{'source'} // '';
        my ($best) = sort {
                   ( $b->{'activity'} // 0 ) <=> ( $a->{'activity'} // 0 )
                or ( $b->{'seen'} // 0 ) <=> ( $a->{'seen'} // 0 )
                or $a->{'session'} cmp $b->{'session'}
            }
            grep { $live->($ARG) and ( $ARG->{'user'} // '' ) eq $user }
            values %{$table};
        if ( length $user and defined $best ) {
            $session = $best->{'session'};
            ## another session's presence : ask cube whether it still ##
            ## exists [ async, a gone one is resolved by the reply ]  ##
            <[tts.target.liveness]>->( {} );
        } elsif ( length $user and <[tts.amos_user]>->($user) ) {
            $local   = TRUE;
            $session = '';
        } else {
            my $name = length $user ? $user : qw| caller |;
            return {
                'mode' => qw| false |,
                'data' => "no present audio session for $name "
                    . '[ register one with tts.target-register audio ]'
            };
        }
    }
}
my $p = <[tts.target.play_submit]>->(
    {   'ref'            => $ref,
        'priority'       => $prio,
        'deadline'       => <[tts.deadline]>->( $o->{'deadline'} ),
        'requester'      => $who->{'id'},
        'requester_info' => $who,
        'target_session' => $session,
        'origin'         => $who->{'id'},
        ( $local ? ( 'target_local' => TRUE ) : () ),
    }
);
return { 'mode' => qw| false |, 'data' => $p->{'error'} } if not $p->{'ok'};
return { 'mode' => qw| true |,  'data' => "playing $p->{'id'} $ref" }
    if $p->{'state'} eq qw| started |;
## pending : the reply follows when playback starts. a gone caller cancels ##
## nothing [ the reply is dropped by the session layer ]                   ##
my ($entry) = grep { $ARG->{'id'} eq $p->{'id'} } @{ <tts.play.queue> // [] };
$entry = ( <tts.target.requests> // {} )->{ $p->{'id'} }
    if not defined $entry;

if ( defined $entry and defined $call->{'reply_id'} ) {
    $entry->{'reply_id'} = $call->{'reply_id'};
    return { 'mode' => qw| deferred | };
}
return { 'mode' => qw| true |, 'data' => "waiting $p->{'id'} $ref" };

#,,..,,,.,,,,,.,.,,,,,...,,..,,,.,.,.,.,.,,,.,..,,...,...,..,,,,.,,.,,,.,,..,,
#LQF2WVTLGOFZHG4XOAC73VCRTG4UPNDIT4PBAPDMKOZJBCEE4VA2SERFTZDSWZ5GP7NXCGJ6WGH7U
#\\\|5BDOPEGOAY77663CABTAEAVN2DTUIMPTADY2CS4SQ6VVQX66U3N \ / AMOS7 \ YOURUM ::
#\[7]KC4CCYKCH63S5WENYRVB5KZMO3NDL4XAUFHCNY6F6Z7BM7H2BGBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
