## [:< ##

# name  = channels.desktop.ack
# descr = receiver progress for one desktop lane. a measured link rate from
#         the receiver re-sizes the shared part of every mixed link of the
#         session [ adaptive bandwidth, smoothed ]
# param = <session> <category> <bytes> [ rate bytes per second ] [ now ]
# return = in-flight bytes left, undef for an unknown lane

my ( $name, $category, $bytes, $rate, $now ) = @ARG;
my $session = <[channels.desktop.session]>->($name)  // return undef;
my $lane    = $session->{'lanes'}{ $category // '' } // return undef;

if ( defined $rate and $rate =~ m|\A\d{1,12}\z| and $rate > 0 ) {
    my $old = $session->{'rate'};
    $session->{'rate'} = int( $old + 0.25 * ( $rate - $old ) );
    <[channels.desktop.bound]>->($session)
        if abs( $session->{'rate'} - $old ) > $old * 0.13;
}
return <[channels.lane.ack]>->( $lane, $bytes, undef, $now );

#,,,,,...,.,.,...,,..,,,.,.,,,..,,.,,,,..,...,..,,...,...,..,,...,..,,.,,,,.,,
#LUHA4JFP5KWK4HIGPHHE754FADC6DHB4WYDZQAZMJ2W6DLHELNELEB7XLBV7WIPL4KV5IS4L2VE3Q
#\\\|XFMPZA7BXGNGOX6PFIQ6BP3SVRAEKDNH37ABXPSC5N2XWY5FOSN \ / AMOS7 \ YOURUM ::
#\[7]VM2BMAJZLGYNJLNWHIM45NO52JEPGQD57VXONKMW4POJXLS3IYDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
