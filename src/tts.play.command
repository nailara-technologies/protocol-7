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

#,,.,,,..,,,.,.,.,,.,,...,,,.,..,,...,...,,,,,..,,...,.,.,.,.,...,,,.,...,,.,,
#A7G7QMGHG2RMCJDZMQXCNGMFPRYXRXNBEA4YTIPV63BLCQ5HSQER4CD7YGUKXVMYBZPR5ES46PA2E
#\\\|L2GXU46HDII52CU7RIJTZYVYSJSWKBAAAC3WTCY7HBCOOWEVPNI \ / AMOS7 \ YOURUM ::
#\[7]ED3EH7OGDC6IMEP4KGAFK6UO4WXBMDZ4G5IBO4RDQFC2YJTALGDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
