## [:< ##

# name  = base.p7ref.self
# descr = Construct P7REF for current zenka identity
# return = TYPE:CHKSUM7:ADDR_B32 string

## Get zenka identity from configuration ##
my $zenka_name = <system.zenka.name> // 'unknown';

## Determine TYPE from zenka name ##
my $type = 'ZENKA';    # default

## Map known zenka types ##
$type = 'CUBE'   if $zenka_name =~ m{^cube}i;
$type = 'V7'     if $zenka_name =~ m{^v7}i;
$type = 'CODE'   if $zenka_name =~ m{^coding}i;
$type = 'MODEL'  if $zenka_name =~ m{^model}i;
$type = 'VISION' if $zenka_name =~ m{^lm-vision}i;
$type = 'LOG'    if $zenka_name =~ m{^p7-log}i;
$type = 'HTTPD'  if $zenka_name =~ m{^httpd}i;

## computed once per process : base.indexcube.push signs the anchor only ##
## while it still equals this value, so it never changes after init      ##
return <base.p7ref.self_cache> if defined <base.p7ref.self_cache>;

## host entropy [ public values only, readable before any key loads ] :     ##
## 1. the host-root key id : issuer of the protocol-7.base delegation leaf, ##
## encode_b32r( bmw_384( issuer_pub ) ) as trust.key_id                     ##
## [ no signature check : the anchor is no trust proof, its signature is ]  ##
## 2. the base public key file  3. the host name                            ##
my ( $host_id, $source );
my $backend_user = <system.amos-zenka-user>;
my $home_dir
    = ( defined $backend_user and length $backend_user )
    ? <[base.get_homedir]>->($backend_user)
    : undef;
my $key_dir
    = ( defined $home_dir and length $home_dir )
    ? join( qw| / |, $home_dir, qw| .n user-keys | )
    : undef;

my $first_line = sub {
    my $path = shift;
    return undef if not defined $path or -l $path or not -f $path;
    open( my $fh, '<:raw', $path ) or return undef;
    my $got = read( $fh, my $content, 2060 );
    close($fh);
    return undef if not defined $got or $got > 2052;
    my ($line) = split m|\n|, $content, 2;
    return $line;
};

if ( defined $key_dir ) {
    my $leaf = $first_line->("$key_dir/protocol-7.base.dlg") // '';
    my $head = "p7 delegation v1\0";
    if ( $leaf =~ m|\A[A-Z2-7]+\z| ) {
        my $bytes = eval { Crypt::Misc::decode_b32r($leaf) } // '';
        if ( length($bytes) >= length($head) + 32
            and substr( $bytes, 0, length $head ) eq $head ) {
            require Digest::BMW;
            $host_id = Crypt::Misc::encode_b32r(
                Digest::BMW::bmw_384( substr( $bytes, length $head, 32 ) ) );
            $source = qw| host-root |;
        }
    }
    if ( not defined $host_id ) {
        my $public = $first_line->("$key_dir/protocol-7.base.public") // '';
        ( $host_id, $source ) = ( $public, qw| base-key | )
            if $public =~ m|\A[A-Z2-7]{52}\z|;
    }
}
( $host_id, $source )
    = ( <system.host.hostname> // qw| localhost |, qw| hostname | )
    if not defined $host_id;

my $amos_chksum = $code{'chk-sum.amos'} // $code{'base.chk-sum.amos'};

## CHKSUM7 : this zenka on this host ##
my $chksum7 = substr( $amos_chksum->("$zenka_name:$host_id"), 0, 7 );

## ADDR_B32 : the host alone [ the same for every zenka of one host ] ##
my $addr_b32 = substr( $amos_chksum->($host_id), 0, 6 );

## Assemble P7REF: TYPE:CHKSUM7:ADDR_B32 ##
my $p7ref = sprintf( "%s:%s:%s", $type, $chksum7, $addr_b32 );

<base.p7ref.self_cache> = $p7ref;

<[base.logs]>->(
    $source eq qw| host-root | ? 2 : 1,
    '[p7ref.self] %s -> %s [ entropy : %s ]',
    $zenka_name, $p7ref, $source
);

return $p7ref;

#,,..,..,,,,.,...,.,.,...,.,.,.,,,,..,.,,,,..,.,.,...,...,.,,,..,,.,.,,,.,..,,
#ROIHI67J5FYRE6J6OXFSWMPE3PKFAMOC7JWQOUYJ3M6ZCDRK7YORNHVWONFA2YKX2KUFRRLG7EG6W
#\\\|HTEWVV34CMEES34NUDIDDKQM7B3S25H3WVP2B54P34KETNKTVWX \ / AMOS7 \ YOURUM ::
#\[7]VFEM2EMSTCTQ3GN4NKUHOJWG62MDFOPDRPUBLANUPBMGDRVLNWCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
