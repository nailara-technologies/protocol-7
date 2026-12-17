package AMOS7::KeySnapshot;
our $VERSION = qw| AMOS7::KeySnapshot-VERSION.PVKSQFY |;

## which keys of a user count, said in one signed object. pure : no files, no
## clock, no secrets. design : data/md/design/USER-ROOT-KEY.md

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use Exporter qw| import |;
our @EXPORT_OK = qw|
    genesis_state state_load snapshot_body snapshot_wire snapshot_parse snapshot_id
    snapshot_apply snapshot_diff signatures_wanted
    removal_body removal_wire removal_parse removal_apply
    signed_bytes accepted_keys |;

use AMOS7::C25519;
use AMOS7::N7FS       qw| b32 unb32 |;
use AMOS7::N7FS::Sign qw| verify |;
use AMOS7::N7FS::Sum  qw| bmw384_bytes bmw_b32 |;

use constant SNAPSHOT  => 'p7 key snapshot v1';
use constant REMOVAL   => 'p7 key removal v1';
use constant GENESIS   => 'genesis';
use constant PIN       => 'pin';
use constant SIZE_MAX  => 65536;
use constant LINES_MAX => 512;
use constant AHEAD_MAX => 300 * 4200;             ## five minutes in ntime ##
use constant SIGNATURE_TYPE => 'ed25519';

my %category = map { $ARG => 1 } qw| base authorize token |;
my %role     = map { $ARG => 1 } qw| login backup |;

## what a line of the body looks like, in their order ##
my $re_name = qr{[A-Za-z0-9][A-Za-z0-9_.-]{0,63}};
my $re_key  = qr{[A-Z2-7]{52}};
my $re_id   = qr{[A-Z2-7]{77}};
my $re_time = qr{[1-9][0-9]{0,17}};

##[ THE OBJECT ]##############################################################

## user, signed_at, previous, signers => [ { name, category, pub } ], keys ##
## => [ { install, role, pub, name } ], readmit => [ pub ] : pubs raw      ##
sub snapshot_body {
    my %opt  = @ARG;
    my @line = (
        SNAPSHOT,
        "user $opt{'user'}",
        "signed_at $opt{'signed_at'}",
        "previous $opt{'previous'}",
        (   sort map {
                "signer $ARG->{'name'} $ARG->{'category'} "
                    . b32( $ARG->{'pub'} )
            } @{ $opt{'signers'} // [] }
        ),
        (   sort map {
                      "key $ARG->{'install'} $ARG->{'role'} "
                    . b32( $ARG->{'pub'} )
                    . " $ARG->{'name'}"
            } @{ $opt{'keys'} // [] }
        ),
        ( sort map { 'readmit ' . b32($ARG) } @{ $opt{'readmit'} // [] } ),
    );
    my $body  = join '', map {"$ARG\n"} @line;
    my $read  = _body_read($body);
    my $wrong = ref $read ? _spelled_twice($read) : $read;
    die "key snapshot : $wrong\n" if defined $wrong;
    return $body;
}

## signatures : { raw pub => raw signature }. the agent signs signed_bytes( ##
## body ), each signer on its own                                           ##
sub snapshot_wire { return _wire(@ARG) }
sub removal_wire  { return _wire(@ARG) }

sub _wire {
    my ( $body, $signatures ) = @ARG;
    return $body . join '', sort map {
        sprintf "sig %s %s %s\n", b32($ARG), SIGNATURE_TYPE,
            b32( $signatures->{$ARG} )
    } keys %{$signatures};
}

## the first line tells a snapshot from a removal, it is in the sum ##
sub signed_bytes {
    my $body = shift;
    my ($label) = $body =~ m{\A([^\n]*)\n};
    return "$label\0" . bmw384_bytes($body);
}

## of the body : other signatures below it do not make another snapshot ##
sub snapshot_id { return bmw_b32( bmw384_bytes(shift) ) }

sub snapshot_parse {
    my ( $body, $signature ) = _split(shift);
    return $signature if not defined $body;
    my $read = _body_read($body);
    return $read if not ref $read;
    $read->{'signature'} = $signature;
    return $read;
}

## body and { pub => signature }, or undef and the reason ##
sub _split {
    my $wire = shift // '';
    return ( undef, 'too_large' ) if length $wire > SIZE_MAX;
    return ( undef, 'encoding' )
        if utf8::is_utf8($wire)
        or $wire =~ m{[^\x20-\x7e\n]}
        or $wire !~ m{\n\z};
    my ( %signature, $last );
    my $at   = index $wire, "\nsig ";
    my $body = $at < 0 ? $wire : substr $wire, 0, $at + 1;
    my $tail = $at < 0 ? ''    : substr $wire, $at + 1;
    my @line = split m{\n}, $tail;
    return ( undef, 'too_large' ) if @line > LINES_MAX;

    foreach my $line (@line) {
        my ( $pub, $type, $sig )
            = $line =~ m|\Asig ($re_key) (\S+) ([A-Z2-7]{103})\z|;
        return ( undef, 'encoding' )
            if not defined $pub
            or defined $last and $line le $last;
        return ( undef, 'signature_type' ) if $type ne SIGNATURE_TYPE;
        my ( $raw, $bytes ) = ( _raw( $pub, 32 ), _raw( $sig, 64 ) );
        return ( undef, 'encoding' )
            if not defined $raw
            or not defined $bytes
            or exists $signature{$raw};
        $signature{$raw} = $bytes;
        $last = $line;
    }
    return ( $body, \%signature );
}

sub _raw {
    my ( $text, $size ) = @ARG;
    my $raw = unb32($text) // return undef;
    return undef if length $raw != $size or b32($raw) ne $text;
    return $raw;
}

## strict : one spelling per content, as the id is made of the bytes ##
sub _body_read {
    my $body = shift;
    return 'too_large' if length $body > SIZE_MAX;
    my @line = split m{\n}, $body, -1;
    return 'encoding'  if pop(@line) ne '' or @line < 5;
    return 'too_large' if @line > LINES_MAX;
    return 'label'     if shift(@line) ne SNAPSHOT;

    my %read = (
        'body'    => $body,
        'id'      => snapshot_id($body),
        'signer'  => {},
        'key'     => {},
        'readmit' => {}
    );
    ( $read{'user'} ) = shift(@line) =~ m{\Auser ($re_name)\z}
        or return 'encoding';
    ( $read{'signed_at'} ) = shift(@line) =~ m{\Asigned_at ($re_time)\z}
        or return 'encoding';
    ( $read{'previous'} )
        = shift(@line) =~ m{\Aprevious ($re_id|\Q@{[GENESIS]}\E)\z}
        or return 'encoding';

    my %order = ( 'signer' => 1, 'key' => 2, 'readmit' => 3 );
    my ( $part, $last, %name, %place ) = ( 1, '' );
    foreach my $line (@line) {
        my ($kind) = $line =~ m{\A([a-z]+) };
        my $next = $order{ $kind // '' } // return 'encoding';
        return 'order'
            if $next < $part
            or $next == $part and $line le $last;
        ( $part, $last ) = ( $next, $line );

        if ( $kind eq 'signer' ) {
            my ( $name, $category, $pub )
                = $line =~ m{\Asigner ($re_name) ([a-z]+) ($re_key)\z}
                or return 'encoding';
            my $raw = _raw( $pub, 32 ) // return 'encoding';
            return 'category'  if not $category{$category};
            return 'duplicate' if $name{$name}++ or $read{'signer'}{$raw};
            $read{'signer'}{$raw}
                = { 'name' => $name, 'category' => $category };
        } elsif ( $kind eq 'key' ) {
            my ( $install, $role, $pub, $name )
                = $line
                =~ m{\Akey ([A-Z2-7]{26}|\Q@{[PIN]}\E) ([a-z]+) ($re_key) ($re_name)\z}
                or return 'encoding';
            my $raw = _raw( $pub, 32 ) // return 'encoding';
            return 'role' if not $role{$role};
            return 'duplicate'
                if $place{"$install $role"}++
                or $read{'key'}{$raw};
            $read{'key'}{$raw} = {
                'install' => $install,
                'role'    => $role,
                'name'    => $name
            };
        } else {
            my ($pub) = $line =~ m{\Areadmit ($re_key)\z}
                or return 'encoding';
            my $raw = _raw( $pub, 32 ) // return 'encoding';
            return 'readmit' if not $read{'key'}{$raw};
            $read{'readmit'}{$raw} = 1;
        }
    }
    return 'no_signer' if not keys %{ $read{'signer'} };

    foreach my $pub ( keys %{ $read{'signer'} }, keys %{ $read{'key'} } ) {
        return 'weak_key' if AMOS7::C25519::small_order($pub);
    }
    return \%read;
}

## the same key in another spelling would pass as a second one. costs the ##
## most, so only after the signatures                                     ##
sub _spelled_twice {
    my $read = shift;
    my ( %mark, %pub );
    $pub{$ARG} = 1
        foreach keys %{ $read->{'signer'} }, keys %{ $read->{'key'} };
    foreach my $pub ( keys %pub ) {
        my $mark = AMOS7::C25519::owner_mark($pub) // return 'weak_key';
        return 'duplicate' if $mark{$mark}++;
    }
    return;
}

##[ WHAT CHANGES, AND WHO MUST SIGN ]#########################################

## two parsed snapshots -> lists of what is gone \ new \ other, for people ##
sub snapshot_diff {
    my ( $old, $new ) = @ARG;
    my %diff = map { $ARG => [] }
        qw| signer_gone signer_new key_gone key_new renamed |;
    foreach my $kind (qw| signer key |) {
        my ( $was, $is ) = ( $old->{$kind}, $new->{$kind} );
        foreach my $pub ( sort keys %{$was} ) {
            my $same = $is->{$pub}
                && _flat( $was->{$pub} ) eq _flat( $is->{$pub} );
            next if $same;
            my $label_only
                = $kind eq 'key'
                && $is->{$pub}
                && _flat( { %{ $was->{$pub} }, 'name' => '' } ) eq
                _flat( { %{ $is->{$pub} }, 'name' => '' } );
            if ($label_only) {
                push @{ $diff{'renamed'} }, $pub;
                next;
            }
            push @{ $diff{"${kind}_gone"} }, $pub;
            push @{ $diff{"${kind}_new"} },  $pub if $is->{$pub};
        }
        push @{ $diff{"${kind}_new"} },
            grep { not $was->{$ARG} } sort keys %{$is};
    }
    return \%diff;
}

sub _flat {
    my $entry = shift;
    return join "\0", map {"$ARG=$entry->{$ARG}"} sort keys %{$entry};
}

## categories a snapshot needs, by the signers the host HAS : the new list ##
## never decides about itself. one category only : that one, as a pin      ##
sub _categories_wanted {
    my $signers = shift;
    my %have    = map { $ARG->{'category'} => 1 } values %{$signers};
    return keys %have > 1 ? 2 : 1;
}

## for the one who collects : { categories => n, proof => [ new pubs ] } ##
sub signatures_wanted {
    my ( $old, $new ) = @ARG;
    my %proof;    ## also a login key that now may sign ##
    foreach my $kind (qw| signer key |) {
        $proof{$ARG} = 1
            foreach grep { not $old->{$kind}{$ARG} } keys %{ $new->{$kind} };
    }
    return {
        'categories' => _categories_wanted( $old->{'signer'} ),
        'proof'      => [ sort keys %proof ]
    };
}

## undef when the signatures are enough, else the reason ##
sub _signatures_wrong {
    my ( $old, $new ) = @ARG;
    my $given  = $new->{'signature'};
    my $wanted = signatures_wanted( $old, $new );
    my %proof  = map { $ARG => 1 } @{ $wanted->{'proof'} };
    foreach my $pub ( keys %{$given} ) {
        return 'unknown_signer' if not $old->{'signer'}{$pub} || $proof{$pub};
    }
    foreach my $pub ( keys %proof ) {    ## its owner holds the secret ##
        return 'no_proof' if not $given->{$pub};
    }
    my %have = map { $old->{'signer'}{$ARG}{'category'} => 1 }
        grep { $old->{'signer'}{$ARG} } keys %{$given};
    return 'signatures' if keys %have < $wanted->{'categories'};

    my $bytes = signed_bytes( $new->{'body'} );
    foreach my $pub ( sort keys %{$given} ) {
        return 'bad_signature' if not verify( $pub, $bytes, $given->{$pub} );
    }
    return _spelled_twice($new);
}

##[ THE STATE OF A HOST ]#####################################################

## { user, pin, chain => [ wires ], removed => { b32 pub => { at, wire } }, ##
## rival } : plain data, whole it can be checked from the pin again         ##
## [ state_load ]. it depends on WHAT a host knows, not on the order it     ##
## came in : removals only add up, only a later snapshot that names a key   ##
## lets it in again                                                         ##

sub genesis_state {
    my ( $user, $pub ) = @ARG;
    my $read = _genesis( $user // '', $pub // '' );
    die "key snapshot : $read\n" if not ref $read;
    return {
        'user'    => $user,
        'pin'     => b32($pub),
        'chain'   => [],
        'removed' => {},
        'rival'   => undef
    };
}

## from what was stored. nothing is believed but the pin. state or reason ##
sub state_load {
    my ( $user, $pub, $stored ) = @ARG;
    my $state = eval { genesis_state( $user, $pub ) } // return 'pin';
    foreach my $wire ( @{ $stored->{'chain'} // [] } ) {
        my $read = snapshot_parse($wire);
        return $read if not ref $read;
        $state = snapshot_apply( $state, $wire, $read->{'signed_at'} );
        return $state if not ref $state;
    }
    foreach my $entry ( values %{ $stored->{'removed'} // {} } ) {
        my $read = removal_parse( $entry->{'wire'} );
        return $read if not ref $read;
        $state
            = removal_apply( $state, $entry->{'wire'}, $read->{'signed_at'} );
        return $state if not ref $state;
    }
    if ( defined $stored->{'rival'} ) {
        my $read = snapshot_parse( $stored->{'rival'} );
        return $read if not ref $read;
        $state = snapshot_apply( $state, $stored->{'rival'},
            $read->{'signed_at'} );
        return $state if not ref $state;
    }
    return $state;
}

## today's pin, read as a snapshot : it signs and it logs in ##
sub _genesis {
    my ( $user, $pub ) = @ARG;
    return 'user' if $user !~ m{\A$re_name\z};
    return 'weak_key'
        if length $pub != 32
        or AMOS7::C25519::small_order($pub)
        or not defined AMOS7::C25519::owner_mark($pub);
    return {
        'id'        => GENESIS,
        'user'      => $user,
        'signed_at' => 0,
        'signer'    => { $pub => { 'name' => 'base', 'category' => 'base' } },
        'key'       => {
            $pub => {
                'install' => PIN,
                'role'    => 'login',
                'name'    => PIN
            }
        },
        'readmit' => {}
    };
}

## a snapshot of the chain, 0 is the pin. without one : the newest ##
sub _at {
    my ( $state, $at ) = @ARG;
    my $chain = $state->{'chain'};
    $at //= @{$chain};
    return _genesis( $state->{'user'}, _raw( $state->{'pin'}, 32 ) // '' )
        if $at == 0;
    return snapshot_parse( $chain->[ $at - 1 ] );
}

## its place in the chain, undef when it is not there ##
sub _place {
    my ( $state, $id ) = @ARG;
    return 0 if $id eq GENESIS;
    my $chain = $state->{'chain'};
    foreach my $at ( reverse 1 .. @{$chain} ) {
        my ($body) = _split( $chain->[ $at - 1 ] );
        return $at if defined $body and snapshot_id($body) eq $id;
    }
    return;
}

## the new state, or the reason. 'same' and 'old' are no errors ##
sub snapshot_apply {
    my ( $state, $wire, $now ) = @ARG;
    return 'clock' if ( $now // '' ) !~ m{\A$re_time\z};
    my $new = snapshot_parse($wire);
    return $new   if not ref $new;
    return 'user' if $new->{'user'} ne $state->{'user'};
    return 'time' if $new->{'signed_at'} > $now + AHEAD_MAX;
    return 'same' if defined _place( $state, $new->{'id'} );

    my $last = @{ $state->{'chain'} };
    my $at   = _place( $state, $new->{'previous'} ) // return 'gap';
    my $old  = _at( $state, $at );
    return 'state' if not ref $old;
    return 'old'   if $new->{'signed_at'} <= $old->{'signed_at'};
    my $wrong = _signatures_wrong( $old, $new );
    return $wrong if defined $wrong;

    ## a second one after the same one, with enough signatures : somebody ##
    ## else has the keys. noted for the alarm, the host goes on with its  ##
    ## own chain : who can only do this shall not be able to stop it      ##
    if ( $at < $last ) {
        my $rival = $state->{'rival'};
        return 'same'
            if defined $rival
            and snapshot_parse($rival)->{'id'} le $new->{'id'};
        return { %{$state}, 'rival' => $wire };
    }

    my $removed = $state->{'removed'};
    return {
        %{$state},
        'chain'   => [ @{ $state->{'chain'} }, $wire ],
        'removed' => {
            map  { $ARG => $removed->{$ARG} }
            grep { not $new->{'readmit'}{ unb32($ARG) } } keys %{$removed}
        }
    };
}

##[ ONE SIGNER TAKES ONE KEY OUT ]############################################

## user, snapshot [ the id it belongs to ], signed_at, pub [ raw ] ##
sub removal_body {
    my %opt  = @ARG;
    my $body = join '', map {"$ARG\n"} REMOVAL, "user $opt{'user'}",
        "snapshot $opt{'snapshot'}", "signed_at $opt{'signed_at'}",
        'remove ' . b32( $opt{'pub'} );
    die "key removal : not valid\n" if not ref _removal_read($body);
    return $body;
}

sub _removal_read {
    my $body = shift;
    my ( $user, $id, $time, $pub )
        = $body
        =~ m{\A\Q@{[REMOVAL]}\E\nuser ($re_name)\nsnapshot ($re_id|\Q@{[GENESIS]}\E)\nsigned_at ($re_time)\nremove ($re_key)\n\z}
        or return 'encoding';
    my $raw = _raw( $pub, 32 ) // return 'encoding';
    return {
        'body'      => $body,
        'id'        => snapshot_id($body),
        'user'      => $user,
        'snapshot'  => $id,
        'signed_at' => $time,
        'pub'       => $raw
    };
}

sub removal_parse {
    my ( $body, $signature ) = _split(shift);
    return $signature if not defined $body;
    my $read = _removal_read($body);
    return $read        if not ref $read;
    return 'signatures' if keys %{$signature} != 1;
    ( $read->{'signer'}, $read->{'signature'} ) = %{$signature};
    return $read;
}

## judged by the snapshot it belongs to, however many came after. a signer ##
## taken out since still counts for the keys of back then : replacing a    ##
## stolen one means to readmit the keys that stay                          ##
sub removal_apply {
    my ( $state, $wire, $now ) = @ARG;
    return 'clock' if ( $now // '' ) !~ m{\A$re_time\z};
    my $read = removal_parse($wire);
    return $read  if not ref $read;
    return 'user' if $read->{'user'} ne $state->{'user'};
    return 'time' if $read->{'signed_at'} > $now + AHEAD_MAX;
    my $at  = _place( $state, $read->{'snapshot'} ) // return 'gap';
    my $its = _at( $state, $at );
    return 'state'          if not ref $its;
    return 'unknown_signer' if not $its->{'signer'}{ $read->{'signer'} };
    return 'unknown_key'    if not $its->{'key'}{ $read->{'pub'} };

    ## one per key is enough : the latest place, of two there the lower id ##
    my $key = b32( $read->{'pub'} );
    if ( my $known = $state->{'removed'}{$key} ) {
        return 'same' if $known->{'at'} > $at;
        return 'same'
            if $known->{'at'} == $at
            and removal_parse( $known->{'wire'} )->{'id'} le $read->{'id'};
    }
    foreach my $later ( $at + 1 .. @{ $state->{'chain'} } ) {
        my $next = _at( $state, $later );
        return 'state'      if not ref $next;
        return 'readmitted' if $next->{'readmit'}{ $read->{'pub'} };
    }
    return 'bad_signature'
        if not verify( $read->{'signer'}, signed_bytes( $read->{'body'} ),
        $read->{'signature'} );
    return {
        %{$state},
        'removed' => {
            %{ $state->{'removed'} },
            $key => { 'at' => $at, 'wire' => $wire }
        }
    };
}

## [ { pub, install, name } ] for a role. empty when the state is broken ##
sub accepted_keys {
    my ( $state, $role ) = @ARG;
    my $current = _at($state);
    return [] if not ref $current;
    my $key = $current->{'key'};
    return [
        map {
            {   'pub'     => $ARG,
                'install' => $key->{$ARG}{'install'},
                'name'    => $key->{$ARG}{'name'}
            }
        }
        grep {
            $key->{$ARG}{'role'} eq $role
                and not $state->{'removed'}{ b32($ARG) }
        } sort keys %{$key}
    ];
}

return 1;

#,,..,,..,,.,,.,.,,..,.,,,,..,.,.,,.,,..,,...,..,,...,...,.,,,...,,,.,,,.,.,.,
#KUCLZNIADSDVF6KCK647QSACMFVEZEGYDKPGQAO4S7UGKMFZP6WMOH34PXBSKEGAIIP45GZ7UEKGE
#\\\|P34JBLEW7KH7EKI4C4XZIOTQFA5H2UXWJ7NJJX3LFG7MOJJRYVH \ / AMOS7 \ YOURUM ::
#\[7]KN37W7XFOFJ2QP7O6YDWGJQLN5T2YPAFDPRZL5X6ORRONULGVCCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
