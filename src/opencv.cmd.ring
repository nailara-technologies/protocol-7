## [:< ##

# name  = opencv.cmd.ring
# descr = summarize detected faces as a character ring

my $load_reply = <[opencv.ring.load]>;
return $load_reply if $load_reply->{'mode'} ne qw| true |;
my $faces       = $load_reply->{'data'};
my $group_reply = <[opencv.ring.group]>->( $faces, {} );
return $group_reply if $group_reply->{'mode'} ne qw| true |;
my $layout_reply = <[opencv.ring.layout]>->( $group_reply->{'data'} );
return $layout_reply if $layout_reply->{'mode'} ne qw| true |;

my $layout = $layout_reply->{'data'};
my $output = sprintf "faces : %d\ncharacters : %d\n", scalar $faces->@*,
    scalar $layout->@*;
foreach my $character ( $layout->@* ) {
    $output .= sprintf "character %s : members %d : centre %.6f %.6f\n",
        $character->{'id'}, scalar $character->{'members'}->@*,
        $character->{'x'},  $character->{'y'};
    foreach my $member ( $character->{'members'}->@* ) {
        $output .= sprintf "  %s : %.6f %.6f : %s : detection %d\n",
            $member->{'key'}, $member->{'x'}, $member->{'y'},
            $member->{'source-path'}, $member->{'index'};
    }
}
return { 'mode' => qw| size |, 'data' => $output };

0;

#,,.,,.,.,,.,,.,,,..,,,,.,,,.,,,.,,,.,,..,..,,..,,...,...,..,,,,,,,,.,.,,,...,
#BXXXYGPQISMUBIVNPOOXDJCJLL23WRLXWX272I4NA3B75LNLFE6AOQ76CL5BTTTL23ZU44UAL4RD6
#\\\|DJHES672LI3VXEI7SBRNC77KXSPQ77DEE6HKHSO4HA3G6LULG5F \ / AMOS7 \ YOURUM ::
#\[7]K7MBWRNVGYBJ6XZOLYEDBN2GJ3XYOCHVFWV4UIYH3QO43UHWX6CI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
