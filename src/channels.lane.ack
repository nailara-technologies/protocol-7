## [:< ##

# name  = channels.lane.ack
# descr = receiver progress for one lane : acknowledged bytes leave the
#         in-flight budget, a sample feeds the segment controller and the
#         lane's link is driven again. without a caller sample the lane
#         measures itself from its own push log [ rtt, jitter, throughput,
#         queue age ]
# param = <lane> <bytes> [ \%sample | undef ] [ now ] [ no_drive ]
#         sample : { throughput, rtt, jitter, ack_age, loss, queue_age }
#         [ bytes per second \ seconds \ fraction ]
# return = in-flight bytes left

my ( $lane, $bytes, $sample, $now, $no_drive ) = @ARG;
return 0   if ref $lane ne qw| HASH |;
$bytes = 0 if not defined $bytes or $bytes !~ m|\A\d+\z|;
$now //= <[base.ntime]>;

$lane->{'inflight'} -= $bytes;
$lane->{'inflight'} = 0 if $lane->{'inflight'} < 0;

##  own measurement : the push log is [ bytes, ntime ] per packet  ##
my $log = $lane->{'push_log'} //= [];
if ( ref $sample ne qw| HASH | and $bytes and $log->@* ) {
    my ( $covered, $oldest ) = ( 0, undef );
    while ( $log->@* and $covered + $log->[0][0] <= $bytes ) {
        my $entry = shift $log->@*;
        $covered += $entry->[0];
        $oldest //= $entry->[1];
    }
    if ( defined $oldest ) {
        my $rtt = ( $now - $oldest ) / 4200;
        my $span
            = ( $now - ( $lane->{'last_ack'} // $oldest ) ) / 4200 || $rtt;
        my $head = ( $lane->{'queue'} // [] )->[0];
        $sample = {
            'rtt'        => $rtt,
            'jitter'     => abs( $rtt - ( $lane->{'last_rtt'} // $rtt ) ),
            'throughput' => $span > 0 ? $covered / $span : undef,
            'queue_age'  => $head ? ( $now - $head->{'enqueued'} ) / 4200 : 0,
        };
        $lane->{'last_rtt'} = $rtt;
    }
}
$lane->{'last_ack'} = $now if $bytes;

<[channels.lane.segment.adapt]>->( $lane, $sample, $now )
    if ref $sample eq qw| HASH |;

<[channels.lane.schedule]>->( $lane->{'link'}, { 'now' => $now } )
    if not $no_drive
    and $bytes
    and defined $lane->{'link'};

return $lane->{'inflight'};

#,,,,,...,,,.,,..,...,,.,,,.,,,.,,,,.,...,,,.,..,,...,..,,...,,.,,,.,,,,.,.,.,
#VDDVIBX3C7CZ36AQTALTQMWVAYSKZLZ6E6ADYP6Z2CCGQEDQPO5WNOG2VOC3M7ZIGV23MQ734JN2K
#\\\|DH33JNIB5OOEFWINUY32AIOXJONW5FUND7NGVIXFUQRTNF3THJ4 \ / AMOS7 \ YOURUM ::
#\[7]RTQCIIWHINGA3GBCLU3A77JV4ANBA7QKR3GAAAFV47YACEZ4TYAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
