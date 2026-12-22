## [:< ##

# name  = power.suspend-cycle.command
# param = <config key> <callback> [ <argument> .. ]
# descr = run one configured native helper without blocking the event loop

my ( $key, $callback, @args ) = @ARG;
my $command = <power.cfg.suspend-cycle>->{$key} // '';
if ( $command !~ m|\S| ) {
    $callback->( { 'ok' => FALSE, 'error' => "$key is not configured" } );
    return FALSE;
}

my @command = grep {length} split m|\s+|, $command;
push @command, @args;
my $started = <[stream_child.start]>->(
    {   'cmd'           => \@command,
        'group'         => TRUE,
        'report'        => FALSE,
        'on_line'       => qw| power.suspend-cycle.helper_line |,
        'on_gone'       => qw| power.suspend-cycle.helper_gone |,
        'timer_handler' => qw| power.handler.suspend-cycle-helper-timeout |,
        'stop'          => qw| KILL |,
        'interval'      => { 'stop' => qw| suspend-cycle-helper | },
        'data'          => {
            'key'      => $key,
            'callback' => $callback,
            'output'   => []
        }
    }
);
if ( not $started->{'ok'} ) {
    $callback->(
        {   'ok'    => FALSE,
            'error' => "cannot start $key : $started->{'error'}"
        }
    );
    return FALSE;
}
if ( not <[stream_child.arm]>->( $started->{'handle'} ) ) {
    <[stream_child.signal]>->( $started->{'handle'}, qw| KILL |, TRUE );
    <[stream_child.gone]>->( $started->{'handle'}, qw| timer-failed | );
    return FALSE;
}
return TRUE;

#,,,,,,.,,,.,,,,.,.,.,.,,,..,,,.,,,,.,,.,,.,,,..,,...,..,,..,,...,.,,,.,.,.,.,
#NHUJQLJ7GULZDT7QMIOMYAXQMLOMIMYHK6OSXGHBPUXLF7ZZXD23TEYV6ZMM3JPVLSLZB4VORF4QG
#\\\|B7QUHOJ7YRHFWK66HS32MSTMQTEF3KY53LPFESN2HZNDBVUJ6JF \ / AMOS7 \ YOURUM ::
#\[7]WIC2HSPX3H7C4ZZUM4GBEQFXTUV53M4FUFOLYOXUJSYJBYF7DGCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
