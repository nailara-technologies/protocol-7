## [:< ##

# name  = memory.cmd.move
# descr = move an entry between public and private trees
# param = <id> public|private [ force ]

my $args = $call->{'args'} // '';
my ( $id, $where, $force )
    = $args =~ m{\A\s*(\S+)\s+(public|private)(?:\s+(force))?\s*\z};
return {
    'mode' => qw| false |,
    'data' => 'expected <id> public|private [ force ]'
    }
    if not defined $id;

my $found = <[memory.entry.find]>->( { 'id' => $id } );
return { 'mode' => qw| false |, 'data' => $found->{'error'} }
    if ref $found eq qw| HASH | and defined $found->{'error'};
return { 'mode' => qw| false |, 'data' => 'entry not found' }
    if not defined $found;
my $entry = <[memory.entry.read]>->($found);
return { 'mode' => qw| false |, 'data' => $entry->{'error'} }
    if defined $entry->{'error'};

if (    $where eq qw| public |
    and $entry->{'where'} eq qw| private |
    and not defined $force ) {
    my $classified = <[memory.classify]>->(
        $entry->{'text'}, $entry->{'metadata'}->{'type'}
    );
    if ( $classified->{'private'} ) {
        my $rules = join ' ', sort keys %{ $classified->{'rules'} // {} };
        return {
            'mode' => qw| false |,
            'data' => "public move refused [ $rules ]"
        };
    }
}

return { 'mode' => qw| true |, 'data' => "moved $id $where" }
    if $entry->{'where'} eq $where;
my $dirs
    = <[memory.entry.dirs]>
    ->( { 'agent' => $entry->{'metadata'}->{'agent'} } );
return { 'mode' => qw| false |, 'data' => $dirs->{'error'} }
    if defined $dirs->{'error'};
my $target_dir = $dirs->{ $where . '_dir' };
my $target     = "$target_dir/$id.md";
my $committed  = FALSE;
$committed = <[memory.entry.tracked]>->( $entry->{'path'} )
    if $where eq qw| private | and $entry->{'where'} eq qw| public |;
my $saved = <[memory.entry.save]>->(
    {   'path'     => $target,
        'old_path' => $entry->{'path'},
        'where'    => $where,
        'content'  => $entry->{'raw'}
    }
);
return { 'mode' => qw| false |, 'data' => $saved->{'error'} }
    if ref $saved eq qw| HASH | and defined $saved->{'error'};
my $ack = "moved $id $where";
$ack .= ' [ stays in the git history ]' if $committed;
return { 'mode' => qw| true |, 'data' => $ack };

#,,,,,,.,,.,.,,..,,,.,,..,,,.,.,,,.,.,...,..,,..,,...,...,,,,,,..,.,.,,.,,.,.,
#WXYC3YWRU25UP3FNO5EEHKITNBZK6CEXWDSORIJHRSCQSVLIO5VQ322MMIEDQPVJB75JHDCMXKSNO
#\\\|APXHJAODSTDVXKQXWSL6PM5KZZZRKP6XBEMVU6BIFKTXYC6EFZA \ / AMOS7 \ YOURUM ::
#\[7]46772LQENP33HDJXWBBXDGAGOBFBENLJHDO4MPUYPRO4OKFF5EDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
