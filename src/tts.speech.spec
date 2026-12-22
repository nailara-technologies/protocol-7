## [:< ##

# name  = tts.speech.spec
# descr = deterministic speech reference without rendering : redacted text,
#         resolved voice and the cache key any host derives alike
# param = <text> [ voice ]
# return = { ok, ref, text, voice, bytes, sum } or { ok => FALSE, error }

my ( $text, $voice ) = @ARG;
my $fail = sub { return { 'ok' => FALSE, 'error' => shift } };
my $clean
    = <[tts.text.sanitize]>->( $text, { 'requester' => qw| channels | } );
return $fail->( $clean->{'rule'} ) if not $clean->{'ok'};
my $profile = <[tts.voice.resolve]>->( $voice, TRUE )
    // return $fail->(qw| no-voice |);
my $key = <[tts.cache.key]>->( $clean->{'text'}, $profile )
    // return $fail->(qw| no-key |);
my $octets = $clean->{'text'};
utf8::encode($octets) if utf8::is_utf8($octets);
return {
    'ok'    => TRUE,
    'ref'   => "tts.$key",
    'text'  => $clean->{'text'},
    'voice' => $profile->{'id'},
    'bytes' => length $octets,
    'sum'   => <[chk-sum.bmw.512.B32]>->( \$octets ),
};

#,,,.,.,.,.,,,...,..,,..,,,.,,,,,,,,,,.,,,,,,,..,,...,...,..,,...,.,.,,.,,...,
#Z4ZMXLFGMIT2WK7G6MB5FQIQHYAH7ITMUXRM3O4LJM3UCQGPKVQ63ADVTIF2CC52SQDPOZBILCKJE
#\\\|OLVCCBY3TCQCE2INBM6LN4J4T7YF6URJA5CW5I2FLQ646XYOJWQ \ / AMOS7 \ YOURUM ::
#\[7]SVDE6M7SILCY5WFLZW33VZSSA4BEG5FATM2RU53CEDRLBYSYPUAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
