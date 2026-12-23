## [:< ##

# name  = tts.play.command
# descr = shared tail of speak and play : started now, or a deferred reply

my ( $call, $ref, $prio, $who, $o ) = @ARG;
my $param   = ref $call->{'param'} eq qw| HASH | ? $call->{'param'} : {};
my $session = $param->{'route_source_sid'} // '';
$session = $call->{'session_id'} // ''
    if not length $session and $who->{'id'} eq qw| cube |;
$session = '' if $session eq ( <session.id> // '' );
my $p = <[tts.target.play_submit]>->(
    {   'ref'            => $ref,
        'priority'       => $prio,
        'deadline'       => <[tts.deadline]>->( $o->{'deadline'} ),
        'requester'      => $who->{'id'},
        'requester_info' => $who,
        'target_session' => $session,
        'origin'         => $who->{'id'},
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

#,,.,,,,.,,.,,,..,...,,,,,,..,..,,,..,,.,,,,.,..,,...,...,,.,,.,,,,,.,,,,,...,
#IZFAAH6XWQCXQKFQRLQWGHQZ23AAGBQ3NNOJBZBPYVXLL6LN6YHHH7I5NILM5COWEVIFGI3YTK5QG
#\\\|KPL5D6HOCQKYQREA2CI5H4CANTBXOY52Z7IRSW37DOAPRWYQ33R \ / AMOS7 \ YOURUM ::
#\[7]52OPYEJNAKF5L75TJOHL7KZXHQL43VEU2PYOQQ4V3WCFYYVMRKDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
