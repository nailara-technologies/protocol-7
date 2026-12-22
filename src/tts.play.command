## [:< ##

# name  = tts.play.command
# descr = shared tail of speak and play : started now, or a deferred reply

my ( $call, $ref, $prio, $who, $o ) = @ARG;
my $p = <[tts.play.submit]>->(
    {   'ref'       => $ref,
        'priority'  => $prio,
        'deadline'  => <[tts.deadline]>->( $o->{'deadline'} ),
        'requester' => $who->{'id'}
    }
);
return { 'mode' => qw| false |, 'data' => $p->{'error'} } if not $p->{'ok'};
return { 'mode' => qw| true |,  'data' => "playing $p->{'id'} $ref" }
    if $p->{'state'} eq qw| started |;
## pending : the reply follows when playback starts. a gone caller cancels ##
## nothing [ the reply is dropped by the session layer ]                   ##
my ($entry) = grep { $ARG->{'id'} eq $p->{'id'} } @{ <tts.play.queue> // [] };
if ( defined $entry and defined $call->{'reply_id'} ) {
    $entry->{'reply_id'} = $call->{'reply_id'};
    return { 'mode' => qw| deferred | };
}
return { 'mode' => qw| true |, 'data' => "waiting $p->{'id'} $ref" };

#,,,.,..,,...,,,.,.,.,...,,,,,,.,,,.,,,..,,,.,..,,...,...,.,.,...,..,,.,,,,,.,
#QUZJLTYWH7IFJATRFEWLPF6QMJW6VJF4DMMOGVWXSK23ITNIJDNXFTWEX7TVBYB2H6BPK4CUOB736
#\\\|UBSN35ELFJU5IBYFHXJ2XXSNVW2NLMVJ6CKPXNHGZXFNC26TXZ5 \ / AMOS7 \ YOURUM ::
#\[7]K3FDG4FCOLQ4VTI7XX4SV6AK5PJOYD2ZCQKJQ5ZUL7DTLYNRCEBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
