## [:< ##

# name  = tts.voice.profile
# descr = one voice profile from config, undef when it is not usable

## a voice is usable when it is built in, or a reference voice with a    ##
## documented consent record and the bmw checksum of its reference audio ##
my $id  = shift // return undef;
my $cfg = ( <tts.cfg.voice> // {} )->{$id};
return undef if ref $cfg ne qw| HASH | or $id !~ m|\A[a-z0-9][\w-]{0,40}\z|;
my $kind    = $cfg->{'kind'}    // qw| built-in |;
my $backend = $cfg->{'backend'} // '';
return undef if $backend !~ m|\A[a-z][\w-]{0,20}\z|;
return undef if not length( $cfg->{'model'} // '' );

if ( $kind eq qw| reference | ) {
    return undef if not length( $cfg->{'consent'} // '' );
    return undef if ( $cfg->{'ref_sum'} // '' ) !~ m|\A[A-Z2-7]{52,103}\z|;
} elsif ( $kind ne qw| built-in | ) {
    return undef;
}
return {
    'id'       => $id,
    'kind'     => $kind,
    'backend'  => $backend,
    'model'    => $cfg->{'model'},
    'revision' => $cfg->{'revision'} // qw| 1 |,
    'ref_sum'  => $kind eq qw| reference | ? $cfg->{'ref_sum'} : '',
    'consent'  => $cfg->{'consent'}  // '',
    'language' => $cfg->{'language'} // qw| en |,
    'speed'    => $cfg->{'speed'}    // qw| 1 |,
    'prosody'  => $cfg->{'prosody'}  // qw| default |,
    'format'   => $cfg->{'format'}   // qw| s16le |,
    'rate'     => $cfg->{'rate'}     // 22050,
    'channels' => $cfg->{'channels'} // 1,
    'traits'   => $cfg->{'traits'}   // ''
};

#,,..,.,.,...,,.,,,,,,.,,,,,,,.,.,,.,,,,.,...,..,,...,...,,.,,.,,,,..,...,,,.,
#2UP337CDPNYRDZUFSOK7CISBYOHWZN6HYBUVTB4SG2I4UD2IH7P6Q4EABEH44Z65OUQNF5DMYZ6JM
#\\\|QX4O42VEHN6JEULEOSBYYORERFS33NGA4GQJOAILYOAFUP4IIMX \ / AMOS7 \ YOURUM ::
#\[7]VYW7BAEAOH72PBPFLDH3TAQEL36HJ25O2NJUMJYZ5IQXFLL76OAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
