## [:< ##

# name  = tts.player.profile
# descr = raw audio format, rate and channel profile of a cached reference

my $ref = shift                       // return undef;
my $rec = ( <tts.ref> // {} )->{$ref} // return undef;
my $p   = $rec->{'render_profile'}    // $rec->{'profile'} // {};
my ( $fmt, $rate, $channels )
    = ( $p->{'format'}, $p->{'rate'}, $p->{'channels'} );
if ( not defined $fmt ) {
    my $e = ( <tts.cache.index> // {} )->{$ref} // {};
    ( $fmt, $rate, $channels ) = CORE::split( m{-}, $e->{'format'} // '' );
}
$fmt      = qw| s16le | if ( $fmt      // '' ) !~ m|\A[a-z0-9]{2,10}\z|;
$rate     = 22050       if ( $rate     // '' ) !~ m|\A\d{4,6}\z|;
$channels = 1           if ( $channels // '' ) !~ m{\A[12]\z};
return {
    'format'       => $fmt,
    'rate'         => $rate + 0,
    'channels'     => $channels + 0,
    'sample_bytes' => $fmt eq qw| s16le | ? 2 : 0,
    'byte_rate'    => $rate * $channels * 2,
    'key'          => join( '-', $fmt, $rate, $channels )
};

#,,.,,..,,,,.,,..,,..,,.,,...,,..,,,.,,,.,,.,,..,,...,...,..,,,,.,,,,,,,.,,.,,
#OW3JJG3KSZLIHKUEK346HSHTLTKRNRKZAQDVCDTTB2XKXTL7G2RNSYNOG4XD5DHTIDCYAQWBNIXS6
#\\\|JKPOWGNH5O4FQPKAJYOZ5BWKL57ZDKHAKC6HRPIB757REHAZSFW \ / AMOS7 \ YOURUM ::
#\[7]OORQQMKT7RBM5A2AAN3GDVQFUM2QDNW6I2SOOQYEN3ONNYAWFKCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
