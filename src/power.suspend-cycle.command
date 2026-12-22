## [:< ##

# name  = power.suspend-cycle.command
# param = <config key> [ <argument> .. ]
# descr = run one configured native helper without a shell

my $key     = shift                             // '';
my $command = <power.cfg.suspend-cycle>->{$key} // '';
return { 'ok' => FALSE, 'error' => "$key is not configured" }
    if $command !~ m|\S|;

my @command = split m|\s+|, $command;
@command = grep {length} @command;
push @command, @ARG;
my $output = '';
my $pid    = CORE::open( my $fh, '-|', @command );
return { 'ok' => FALSE, 'error' => "cannot fork $key : $OS_ERROR" }
    if not defined $pid;
{
    local $INPUT_RECORD_SEPARATOR = undef;
    $output = readline($fh) // '';
}
CORE::close($fh);
return {
    'ok'    => $CHILD_ERROR == 0 ? TRUE : FALSE,
    'error' => "$key exited with status " . ( $CHILD_ERROR >> 8 ),
    'data'  => $output
};

#,,,.,,,.,..,,...,,,.,,.,,.,.,,,.,,,,,.,.,.,,,.,.,...,...,..,,,,.,,.,,,..,...,
#4MYT427DA4OBDW2LEPNW3DTJ5NR6K357DEHCV5FFVC6U7VOCR374KQUODFF3A4OU5JMZL4ZIPDMC6
#\\\|G5PCV5672KNIKGR4UFASVFJ4SRGC7U5BCA7YBGUDSHFTXHXEH6E \ / AMOS7 \ YOURUM ::
#\[7]7BYCA25SXYMQ74DPF63GOWPICEK3JFI4JYGJY4EWLLVWSBLQTSAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
