## [:< ##

# name  = opencv.cmd.ring
# descr = summarize detected faces as a character ring

my $load_reply = <[opencv.ring.load]>;
return $load_reply if $load_reply->{'mode'} ne qw| true |;
my $faces      = $load_reply->{'data'};
my $hand_reply = <[opencv.ring.hand-load]>;
return $hand_reply if $hand_reply->{'mode'} ne qw| true |;
my $group_reply = <[opencv.ring.group]>->( $faces, $hand_reply->{'data'} );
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

#,,..,,,.,,,.,,..,..,,.,.,.,,,,,.,,.,,.,,,.,.,..,,...,...,...,.,,,,..,,,.,.,.,
#UWBE75NOE7P42CYWS5SVPD3WYO2EQQKFMPLLHISQG7AVS67QTVQUEFPQAGB2RMUDZBTRQ2LFEJILY
#\\\|W54DUDJVF77HC44MOHUNSWXRFRIWQRRKDQOFFXLUOYRQGRVQVFM \ / AMOS7 \ YOURUM ::
#\[7]MJELTF6BNSGBB45CTV7G352POLIETJC4BKGN7UW7XZVTH5V4HGBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
