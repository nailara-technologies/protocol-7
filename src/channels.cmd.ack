## [:< ##

# name  = channels.cmd.ack
# descr = acknowledge lane bytes and drive that subscription
# param = <category> <bytes> [ survives command-id rewrites ]

my ( $cat, $bytes ) = split m{\s+}, ( $call->{'args'} // '' );
my $sid = $call->{'session_id'} // '';
my ($sub) = grep {
            ref $ARG eq qw| HASH |
        and $ARG->{'session'} eq $sid
        and $ARG->{'category'} eq ( $cat // '' )
} values %{ <channels.event_subscriptions> // {} };
return { 'mode' => qw| false |, 'data' => 'unknown subscription' }
    if ref $sub ne qw| HASH |;
return { 'mode' => qw| false |, 'data' => 'byte count expected' }
    if ( $bytes // '' ) !~ m|\A\d+\z|;
my $left = <[channels.lane.ack]>->( $sub->{'lane'}, $bytes );
return { 'mode' => qw| true |, 'data' => $left };

#,,,,,,.,,,,,,,..,.,,,..,,,,,,.,.,,,.,,.,,,,,,..,,...,...,...,,.,,...,,..,..,,
#47KKQTNSYCLCVWAHGGFASUX5O76Q4CMPJ6SYMSA77XKV73CPIPV75C7DNJIGCX7BQHA3CYQBO77W2
#\\\|5Z3GULWUVKEMEQBH666IPPGP2FG3KQUPPTQNCCM7XUTAPLXR2DT \ / AMOS7 \ YOURUM ::
#\[7]MDCTUEZ5P4U55HT564PRL6EFC6QRKH2TNYMSSG676F65OL7KFUCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
