package AMOS7::KeySuccession::Host;

## the succession store of one host : where the witness of a pinned login key
## is, which keys count for it now, and one offered statement. used by the
## login and by the console, so both follow the same rule.
##
## the store hangs on the pinned key itself : <base>/<zenka>/<user>/<pin b32>/
## another pin is another directory, a key put in by hand starts without one
##
## next to <base> a marker says that a pin has a store : <base>-known/. when
## the store is gone then, the user is refused. without it the pinned key,
## perhaps a retired one, would silently count again

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use constant TRUE  => 5;
use constant FALSE => 0;

use Exporter;
use base qw| Exporter |;
use vars qw| @EXPORT_OK $VERSION |;

our $VERSION = qw| AMOS7::KeySuccession::Host-VERSION.WALEDHI |;

@EXPORT_OK = qw|
    host_directory
    host_load
    host_keys
    host_rule
    host_used
    host_last_old
    host_offer
    host_decide
    host_forget
    KEY_ROLE
    |;

use IO::Handle;
use Time::HiRes ();
use Errno       qw| ENOENT |;
use Fcntl       qw| O_RDONLY O_RDWR O_WRONLY O_CREAT O_NOFOLLOW O_DIRECTORY |;
use AMOS7::N7FS qw| b32 |;
use AMOS7::KeySuccession          qw| parse_statement MAX_FUTURE_SKEW |;
use AMOS7::KeySuccession::Accept  qw| accepted_keys MIN_CLOCK |;
use AMOS7::KeySuccession::Witness qw| witness_anchor witness_pin
    witness_load witness_apply witness_decide witness_seen
    take_lock |;

use AMOS7::N7FS::Sum qw| bmw384_bytes bmw_b32 |;

use constant KEY_ROLE      => 'user.auth';
use constant SEEN_INTERVAL => 46800;         ## as in the witness ##

## what was read and checked stays until its file changes : a login must ##
## not check the whole history again, least of all for a stranger        ##
my %checked;

sub _refuse {
    my $message = shift;
    $message = sprintf $message, @ARG if @ARG;
    die "key succession : $message\n";
}

## { base, zenka, user, pin => raw } ##
sub host_directory {
    my %opt = @ARG;
    _refuse('no base directory') if ( $opt{'base'} // '' ) !~ m|\A/|;
    foreach my $name (qw| zenka user |) {
        _refuse( 'bad %s name', $name )
            if ( $opt{$name} // '' )
            !~ m|\A[A-Za-z0-9_][A-Za-z0-9._-]{0,127}\z|;
    }
    _refuse('a pinned key has 32 bytes') if length( $opt{'pin'} // '' ) != 32;
    return join '/', @opt{qw| base zenka user |}, b32( $opt{'pin'} );
}

## each level for the owner only. an existing one is left as it is ##
sub _make_directory {
    my %opt  = @ARG;
    my $path = $opt{'base'};
    foreach my $part ( '', $opt{'zenka'}, $opt{'user'}, b32( $opt{'pin'} ) ) {
        $path .= "/$part" if length $part;
        next              if -d $path and not -l $path;
        mkdir $path, 0700
            or -d $path && !-l $path
            or _refuse( 'cannot create the store directory : %s', $OS_ERROR );
        ( my $parent = $path ) =~ s|/[^/]+\z||;
        _sync($parent);
    }
    return;
}

## others must not be able to put an older store in place ##
sub _only_ours {
    my %opt  = @ARG;
    my $path = $opt{'base'};
    my @path = ( $path, "$path-known" );
    push @path, $path .= "/$ARG"
        for $opt{'zenka'}, $opt{'user'}, b32( $opt{'pin'} );
    foreach my $at ( @path, $opt{'file'} // () ) {
        my @stat = CORE::lstat $at or next;
        _refuse( 'not a plain path : %s',    $at ) if -l _;
        _refuse( 'writable for others : %s', $at )
            if ( $stat[2] & 022 ) != 0;
        _refuse( 'owned by another user : %s', $at )
            if $stat[4] != $EFFECTIVE_USER_ID
            and $EFFECTIVE_USER_ID != 0;
    }
    return;
}

## every change of a store, its marker and its place holds this one lock ##
sub _exclusive {
    my %opt       = @ARG;
    my $directory = "$opt{'base'}-known";
    mkdir $directory, 0700
        or -d $directory && !-l $directory
        or _refuse( 'cannot create the marker directory : %s', $OS_ERROR );
    sysopen my $lock, "$directory/lock", O_RDWR | O_CREAT | O_NOFOLLOW, 0600
        or _refuse( 'cannot open the lock : %s', $OS_ERROR );
    take_lock( $lock, $opt{'wait'} )
        or _refuse('busy, another process holds the store');
    return $lock;
}

sub _marker {
    my %opt = @ARG;
    host_directory(%opt);    ## checks the names ##
    return sprintf '%s-known/%s.%s.%s', @opt{qw| base zenka user |},
        b32( $opt{'pin'} );
}

sub _sync {
    my $path = shift;
    sysopen my $fh, $path, O_RDONLY | O_NOFOLLOW
        or _refuse( 'cannot open for syncing : %s', $OS_ERROR );
    $fh->sync or _refuse( 'cannot sync : %s', $OS_ERROR );
    close $fh;
    return;
}

## after the store exists, before its first step ##
sub _mark {
    my %opt    = @ARG;
    my $marker = _marker(%opt);
    return if CORE::lstat $marker;
    sysopen my $fh, $marker, O_WRONLY | O_CREAT | O_NOFOLLOW, 0600
        or _refuse( 'cannot write the marker : %s', $OS_ERROR );
    close $fh;
    _sync("$opt{'base'}-known");
    return;
}

## written by another user, the files would not be readable for the login ##
sub _owner_only {
    my $owner = ( CORE::stat shift )[4]
        // _refuse( 'cannot read the store directory : %s', $OS_ERROR );
    _refuse(
        'to be changed only by its owner, %s',
        scalar getpwuid($owner) // $owner
    ) if $owner != $EFFECTIVE_USER_ID;
    return;
}

## the names in the directory, undef when there is none. anything that only ##
## looks like `none` [ no permission, a link, a file ] is an error          ##
sub _names {
    my $directory = shift;
    my $fh;
    if ( not sysopen $fh, $directory, O_RDONLY | O_NOFOLLOW | O_DIRECTORY ) {
        return undef if $OS_ERROR == ENOENT;
        _refuse( 'cannot open the store directory : %s', $OS_ERROR );
    }
    close $fh;
    opendir my $dh, $directory
        or _refuse( 'cannot read the store directory : %s', $OS_ERROR );
    my @name = readdir $dh;
    closedir $dh;
    return \@name;
}

sub _where {
    my %opt       = @ARG;
    my $directory = host_directory(%opt);
    my $marked    = CORE::lstat _marker(%opt);
    my $names     = _names($directory);
    if ( not defined $names ) {
        _refuse('the store is missing') if $marked;
        return undef;
    }
    my @store = grep {m|\A[A-Z2-7]+\.witness\z|} $names->@*;
    _refuse('more than one store for one key') if @store > 1;
    if ( not @store ) {
        ## a marked lock without its store : the store was lost ##
        _refuse('the store is missing') if $marked;
        foreach my $lock ( grep {m|\.lock\z|} $names->@* ) {
            _refuse('the store is missing') if -s "$directory/$lock";
        }
        return undef;
    }
    _only_ours( %opt, 'file' => "$directory/$store[0]" );
    sysopen my $fh, "$directory/$store[0]", O_RDONLY | O_NOFOLLOW
        or _refuse( 'cannot read the store : %s', $OS_ERROR );
    my $head = '';
    defined sysread( $fh, $head, 512 )
        or _refuse( 'cannot read the store : %s', $OS_ERROR );
    close $fh;
    my ($identity) = $head =~ m|\A[^\n]+\nidentity (\S+)\n|
        or _refuse('damaged store header');
    return {
        'directory' => $directory,
        'identity'  => $identity,
        'key_role'  => KEY_ROLE,
        'wait'      => $opt{'wait'},
        'file'      => "$directory/$store[0]"
    };
}

sub _stamp { return join ' ', ( Time::HiRes::lstat shift )[ 0, 1, 7, 9, 10 ] }

## the loaded record, undef when this key never had a successor. dies for ##
## everything else : the caller then refuses this one user                ##
sub host_load {
    my %opt   = @ARG;
    my $where = _where(%opt) // return undef;
    my $stamp = _stamp( $where->{'file'} );
    my $known = $checked{ $where->{'file'} };
    if ( not defined $known or $known->{'stamp'} ne $stamp ) {
        my $record = eval { witness_load( $where->%* ) };
        my $error  = $EVAL_ERROR;
        die $error if not defined $record and $error =~ m|busy|;
        $error = "key succession : the store belongs to another key\n"
            if defined $record
            and $record->{'pin_pub'} ne $opt{'pin'};
        $known = {
            'stamp'  => $stamp,
            'record' => $record,
            'error'  => $error
        };
        delete $checked{ $where->{'file'} };
        $checked{ $where->{'file'} } = $known
            if _stamp( $where->{'file'} ) eq $stamp;
    }
    die $known->{'error'} if length $known->{'error'};
    return $known->{'record'};
}

## the rule for a loaded record [ undef : this key has no successor ] ##
sub host_rule {
    my ( $record, %opt ) = @ARG;
    return accepted_keys(
        'pin'    => $opt{'pin'},
        'record' => $record,
        'absent' => defined $record ? FALSE : TRUE,
        'now'    => $opt{'now'},
        'policy' => $opt{'policy'}
    );
}

## what counts for this pin now : see AMOS7::KeySuccession::Accept ##
sub host_keys {
    my %opt    = @ARG;
    my $record = host_load(%opt);
    if ( defined $record
        and $opt{'now'} - $record->{'last_seen'} >= SEEN_INTERVAL ) {
        my $where = _where(%opt);
        ## remembering the time is a help, not a condition for a login ##
        eval { witness_seen( $where->%*, 'now' => $opt{'now'} ) };
    }
    return host_rule( $record, %opt );
}

## the old key logged in, perhaps from a machine that has no other : the ##
## admin sees it before confirming. kept as the time of the marker       ##
sub host_used {
    my $marker = _marker(@ARG);
    return utime undef, undef, $marker;
}

sub host_last_old {
    return ( CORE::lstat _marker(@ARG) )[9];
}

## one statement, from a session whose key counts. returns  { word =>       ##
## taken|known|<why not>, sequence, id, rule }. the word says why something ##
## was refused, a broken store dies                                         ##
sub host_offer {
    my %opt    = @ARG;
    my $wire   = $opt{'statement'} // '';
    my $parsed = parse_statement($wire);
    return { 'word' => $parsed } if not ref $parsed;
    return { 'word' => 'role' }  if $parsed->{'key_role'} ne KEY_ROLE;
    return { 'word' => 'identity' }
        if $parsed->{'identity'} !~ m|\Auser:[A-Z2-7]{77}\z|;

    my $lock   = _exclusive(%opt);
    my $record = host_load(%opt);
    my $where  = _where(%opt);
    if ( not defined $record ) {

        ## the first one : checked completely before anything is written ##
        return { 'word' => 'clock' } if $opt{'now'} < MIN_CLOCK;
        return { 'word' => 'old_key' }
            if $parsed->{'old_pub_raw'} ne $opt{'pin'};
        ## the first key of all gives the identity its name ##
        return { 'word' => 'identity' }
            if $parsed->{'sequence'} eq '1'
            and $parsed->{'identity'} ne 'user:'
            . bmw_b32( bmw384_bytes( $opt{'pin'} ) );
        return { 'word' => 'not_yet_valid' }
            if $parsed->{'valid_from'} > $opt{'now'} + MAX_FUTURE_SKEW;
        my @id = (
            'identity' => $parsed->{'identity'},
            'key_role' => KEY_ROLE
        );
        my $anchor = eval {
            witness_anchor(
                @id,
                'current_pub' => $opt{'pin'},
                'statement'   => $wire
            );
        };
        return { 'word' => 'anchor' } if not defined $anchor;
        _make_directory(%opt);
        $where = {
            'directory' => host_directory(%opt),
            'wait'      => $opt{'wait'},
            @id
        };
        witness_pin( $where->%*, $anchor->%* );
    }

    _mark(%opt);
    my $done = witness_apply(
        $where->%*,
        'statement' => $wire,
        'now'       => $opt{'now'},
        'policy'    => $opt{'policy'}
    );
    host_used(%opt) if $done->{'accepted'} and $done->{'changed'};
    return {
          'word' => $done->{'failure'} ? $done->{'failure'}{'reason'}
        : $done->{'changed'} ? 'taken'
        : 'known',
        'sequence' => $done->{'state'}{'sequence'},
        'id'       => $done->{'state'}{'previous'},
        'changed'  => $done->{'changed'},
        'rule'     => host_rule( $done, %opt )
    };
}

## { action => confirm|follow|pin-only|use-key, sequence, id } ##
sub host_decide {
    my %opt   = @ARG;
    my $where = _where(%opt) // _refuse('no successor is known for this key');
    _owner_only( $where->{'directory'} );
    my $lock = _exclusive(%opt);
    return witness_decide( $where->%*,
        map { $ARG => $opt{$ARG} }
        grep { defined $opt{$ARG} } qw| action now sequence id | );
}

## the admin starts over : the directory is put aside whole, so a damaged ##
## store goes too. the marker goes last, between the two the user is      ##
## refused and a second call ends it                                      ##
sub host_forget {
    my %opt       = @ARG;
    my $directory = host_directory(%opt);
    my $marker    = _marker(%opt);
    my $found     = _names($directory);
    _refuse('no successor is known for this key')
        if not defined $found
        and not CORE::lstat $marker;
    _owner_only( -d $opt{'base'} ? $opt{'base'} : "$opt{'base'}-known" );
    my $lock = _exclusive(%opt);
    if ( defined $found ) {
        my $kept = "$directory.$opt{'now'}.old";
        _refuse('put aside in this second already') if CORE::lstat $kept;
        rename $directory, $kept
            or _refuse( 'cannot put the store aside : %s', $OS_ERROR );
        _sync("$opt{'base'}/$opt{'zenka'}/$opt{'user'}");
    }
    unlink $marker
        or $OS_ERROR == ENOENT
        or _refuse( 'cannot remove the marker : %s', $OS_ERROR );
    _sync("$opt{'base'}-known") if -d "$opt{'base'}-known";
    return TRUE;
}

1;

#,,.,,,.,,,,,,...,.,.,.,.,..,,,.,,,,,,...,..,,..,,...,..,,.,.,..,,.,.,.,,,..,,
#4V6ZEBG4YLNPNDWDE3PM7V7AQPZ5GZA6O2TOGSCCTKXSNJFF5L3M5R7LWF5KVNYLBU42BKFUZ6JB6
#\\\|7MXU5NI5I37ISNOS75GFPSYURZFR3X6GRY3S4TDKIU2ODW74TOF \ / AMOS7 \ YOURUM ::
#\[7]HA2DPMMYDBXJN6IEIMOVDMGVXCQZX3GYDE54ROKLJS7B5DMU76DY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
