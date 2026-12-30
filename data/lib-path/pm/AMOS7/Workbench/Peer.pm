package AMOS7::Workbench::Peer;
our $VERSION = qw| AMOS7::Workbench::Peer-VERSION.7DJ7J2Y |;

## workbenches on several hosts : one host holds each of them and writes, ##
## the others have a mirror. design : data/md/design/WORKBENCH-ZENKA.md   ##

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use Fcntl      qw| :flock |;
use File::Path qw| make_path remove_tree |;
use Exporter   qw| import |;

our @EXPORT_OK = qw| record_read record_write verdict merge pass serve |;

use constant { TRUE => 5, FALSE => 0 };

my $HOST_RE  = qr{[a-z0-9][a-z0-9-]{0,62}};
my $BENCH_RE = qr{[a-z][a-z0-9-]{0,31}/\d{5}};
my $RECORD   = '.record';

## the shelf a session works in directly : live files, so it goes in a run ##
## of its own, where one that is unreadable or gone stops nothing          ##
my $SCRATCH = 'scratch';

## a pass at full rate can take a weak wireless link down ##
my $RATE      = $ENV{'P7_WORKBENCH_RATE'} // '4M';
my $SIZE_MOST = '13M';

##[ RECORD ]##################################################################

## '<key> = <value>' lines : host [ who holds it ], serial ##
## [ +1 with each handover ], from [ who passed it on ]    ##
sub record_read {
    my $path = shift;
    return undef if -l $path   or not -f $path;
    open( my $fh, '<', $path ) or return undef;
    my %record;
    while ( my $line = <$fh> ) {
        $record{$1} = $2
            if $line =~ m{\A\s*(host|serial|from)\s*=\s*(\S+)\s*\z};
        last if $INPUT_LINE_NUMBER > 34;
    }
    close $fh;
    return undef
        if ( $record{'host'} // '' ) !~ m{\A$HOST_RE\z}
        or ( $record{'serial'} // '' )     !~ m|\A\d{1,9}\z|
        or ( $record{'from'}   // 'none' ) !~ m{\A$HOST_RE\z};
    return \%record;
}

sub record_write {
    my ( $path, $record ) = @ARG;
    my $new = "$path.new";
    open( my $fh, '>', $new ) or die "cannot write $new : $OS_ERROR\n";
    foreach my $key (qw| host serial from |) {
        print {$fh} "$key = $record->{$key}\n" if defined $record->{$key};
    }
    close $fh or die "cannot write $new : $OS_ERROR\n";
    chmod 0640, $new;
    rename $new, $path or die "cannot replace $path : $OS_ERROR\n";
    return TRUE;
}

## what to do with a workbench a peer shows : skip, mirror [ copy it ], ##
## take [ it was passed on to this host ] or conflict                   ##
## [ two hosts claim it : nothing is changed ]                          ##
sub verdict {
    my ( $me, $peer, $here, $there ) = @ARG;
    return 'skip' if not defined $there;
    my $to_me
        = $there->{'host'} eq $me && ( $there->{'from'} // '' ) eq $peer
        ? TRUE
        : FALSE;
    if ( not defined $here ) {
        return 'mirror' if $there->{'host'} eq $peer;
        return $to_me ? 'take' : 'skip';
    }
    if ( $there->{'serial'} > $here->{'serial'} ) {
        return 'conflict' if $here->{'host'} eq $me;
        return 'mirror'   if $there->{'host'} eq $peer;
        return $to_me && $here->{'host'} eq $peer ? 'take' : 'skip';
    }
    return 'skip'     if $there->{'serial'} < $here->{'serial'};
    return 'conflict' if $there->{'host'} ne $here->{'host'};
    return $there->{'host'} eq $peer ? 'mirror' : 'skip';
}

##[ MERGE ]###################################################################

sub _benches {
    my $dir = shift;
    my @found;
    foreach my $path ( glob "$dir/*/*" ) {
        my $bench = substr $path, 1 + length $dir;
        push @found, $bench
            if $bench =~ m{\A$BENCH_RE\z}
            and not -l $path
            and -d $path
            and not -l ( $path =~ s|/[^/]+\z||r );
    }
    return sort @found;
}

## partial transfer due to errors, files gone during it ##
my %HARMLESS = ( 23 => TRUE, 24 => TRUE );

sub _rsync {
    my @args     = @ARG;
    my $tolerant = ref $args[0] ? shift(@args)->{'tolerant'} : FALSE;
    my $pid      = CORE::fork();    ## a zenka has a fork of its own ##
    die "cannot fork : $OS_ERROR\n" if not defined $pid;
    if ( not $pid ) {
        open( STDOUT, '>&', \*STDERR );
        exec( 'rsync', @args ) or do {
            print STDERR "cannot start rsync : $OS_ERROR\n";
            require POSIX;
            POSIX::_exit(127);
        };
    }
    waitpid $pid, 0;
    return TRUE if $tolerant and $HARMLESS{ $CHILD_ERROR >> 8 };
    die sprintf "rsync ended with %d\n", $CHILD_ERROR >> 8 || 1
        if $CHILD_ERROR;
    return TRUE;
}

## files and directories only : no links, owners, or modes of the other ##
## side. the content decides, a clock that is off changes nothing       ##
my @COPY = (
    qw| -rt --checksum --delete --safe-links --no-links |,
    '--chmod=D0750,F0640'
);

sub _lock {
    my $sync = shift;
    make_path( $sync, { 'mode' => 0700 } );
    open( my $lock, '>>', "$sync/lock" )
        or die "cannot open $sync/lock : $OS_ERROR\n";
    flock( $lock, LOCK_EX | LOCK_NB )
        or die "busy : another pass is running\n";
    return $lock;
}

## what a peer showed [ inbox : records \ data ] into the workbenches here ##
sub merge {
    my ( $dir, $sync, $me, $peer ) = @ARG;
    my $inbox  = "$sync/in/$peer";
    my %report = map { $ARG => 0 } qw| mirror take conflict |;
    foreach my $bench ( _benches("$inbox/records") ) {
        my $there = record_read("$inbox/records/$bench/$RECORD") // next;
        my $here;
        if ( -e "$dir/$bench" ) {
            ## no record : made before there were any, so by this host ##
            $here = record_read("$dir/$bench/$RECORD")
                // { 'host' => $me, 'serial' => 0 };
        }
        my $verdict = verdict( $me, $peer, $here, $there );
        next if $verdict eq 'skip';
        if ( $verdict eq 'conflict' ) {
            $report{'conflict'}++;
            print STDERR "conflict : $bench is claimed by $here->{'host'} [ "
                . "$here->{'serial'} ] and $there->{'host'} [ "
                . "$there->{'serial'} ]\n";
            next;
        }
        ## the record names what the data has to have : without it, wait ##
        next if not -d "$inbox/data/$bench";
        ## a new one appears together with a record : broken off, it is an ##
        ## unfinished mirror and never taken for one of this host          ##
        if ( not defined $here ) {
            my $new = "$dir/$bench.new";
            make_path( $new, { 'mode' => 0750 } );
            my $serial = $there->{'serial'} - ( $verdict eq 'take' ? 1 : 0 );
            record_write( "$new/$RECORD",
                { 'host' => $peer, 'serial' => $serial < 0 ? 0 : $serial } );
            rename $new, "$dir/$bench"
                or die "cannot make $dir/$bench : $OS_ERROR\n";
        }
        _rsync( @COPY, "--exclude=/$RECORD*",
            "$inbox/data/$bench/", "$dir/$bench/" );
        ## last : from here on the new holder writes ##
        record_write( "$dir/$bench/$RECORD", $there );
        $report{$verdict}++;
    }
    open( my $seen, '>', "$sync/seen.$peer" )
        or die "cannot write $sync/seen.$peer : $OS_ERROR\n";
    close $seen;
    return \%report;
}

##[ PASS ]####################################################################

## records first, then the data : a record that passes a workbench on was ##
## written after its last change, so the data that follows is complete    ##
my @RECORDS_ONLY = (
    '--prune-empty-dirs',     '--include=*/',
    "--include=/*/*/$RECORD", '--exclude=*'
);

my @NO_SCRATCH   = ("--exclude=/*/*/$SCRATCH/");
my @SCRATCH_ONLY = (
    '--include=/*/',            '--include=/*/*/',
    "--include=/*/*/$SCRATCH/", '--exclude=/*/*/*',
    "--max-size=$SIZE_MOST"
);

sub _records_here {
    my ( $dir, $me, $to ) = @ARG;
    remove_tree($to);
    make_path( $to, { 'mode' => 0700 } );
    foreach my $bench ( _benches($dir) ) {
        my $path = "$dir/$bench/$RECORD";
        record_write( $path, { 'host' => $me, 'serial' => 0 } )
            if not -e $path;
        my $record = record_read($path) // next;
        make_path( "$to/$bench", { 'mode' => 0700 } );
        record_write( "$to/$bench/$RECORD", $record );
    }
    return TRUE;
}

## the side that can reach the other one does both directions ##
sub pass {
    my ( $dir, $sync, $me, $peer, $address ) = @ARG;
    my $lock  = _lock($sync);
    my $inbox = "$sync/in/$peer";
    my $out   = "$sync/out";
    make_path( "$inbox/records", "$inbox/data", { 'mode' => 0700 } );

    my @ssh = (
        $ENV{'P7_WORKBENCH_SSH'} // 'ssh',
        qw| -T -o BatchMode=yes -o IdentitiesOnly=yes -o IdentityAgent=none |,
        qw| -o ConnectTimeout=21 -o StrictHostKeyChecking=yes |,
        '-o',
        "HostKeyAlias=$peer",
        '-i',
        "$sync/key",
        '-o',
        "UserKnownHostsFile=$sync/known_hosts"
    );
    my @via = ( '--timeout=144', "--bwlimit=$RATE", '-e', join ' ', @ssh );
    my $scratch = { 'tolerant' => TRUE };

    _rsync( @COPY, @via, @RECORDS_ONLY, "$address:.", "$inbox/records/" );
    _rsync( @COPY, @via, @NO_SCRATCH, "--exclude=/*/*/$RECORD*",
        "$address:.", "$inbox/data/" );
    _rsync( $scratch, @COPY, @via, @SCRATCH_ONLY,
        "$address:.", "$inbox/data/" );
    my $report = merge( $dir, $sync, $me, $peer );

    _records_here( $dir, $me, $out );
    _rsync( @COPY, @via, @NO_SCRATCH, "--exclude=/*/*/$RECORD*", "$dir/",
        "$address:data/" );
    _rsync( $scratch, @COPY, @via, @SCRATCH_ONLY, "$dir/", "$address:data/" );
    _rsync( @COPY, @via, "$out/", "$address:records/" );

    system( @ssh, $address, 'merge' ) == 0
        or die "the merge on $peer failed\n";
    close $lock;
    return $report;
}

## the forced command of the key : read the workbenches, fill the own ##
## inbox, merge it. nothing else                                      ##
sub serve {
    my ( $dir, $sync, $me, $peer ) = @ARG;
    my $asked = $ENV{'SSH_ORIGINAL_COMMAND'} // '';
    my $inbox = "$sync/in/$peer";
    make_path( $sync, { 'mode' => 0700 } );
    make_path( "$inbox/records", "$inbox/data", { 'mode' => 0700 } );
    if ( $asked eq 'merge' ) {
        my $lock   = _lock($sync);
        my $report = merge( $dir, $sync, $me, $peer );
        close $lock;
        return $report;
    }
    if ( $asked =~ m|\Arsync --server --sender | ) {
        _records_here( $dir, $me, "$sync/out" );
        exec 'rrsync', '-ro', $dir;
    } elsif ( $asked =~ m|\Arsync --server | ) {
        exec 'rrsync', '-wo', $inbox;
    }
    die "only a workbench pass is possible here\n";
}

return TRUE;

#,,..,,..,,,,,..,,,,.,,..,.,.,.,,,..,,,.,,..,,..,,...,...,.,.,,.,,...,,,.,..,,
#4SN5LOHEUP2VYAS26VUMZN7A5VTTHZOXS2DGKQ53N2HRZE4EHMTG5UBDGVY3XMC2XZKQMU427KT5Q
#\\\|OF5R5TSAMFWBVQYCNH5JMMNK37LVHR3GKNSA44KSE3PSCAG5BP4 \ / AMOS7 \ YOURUM ::
#\[7]7QY42MN7C5TSACELP3HYYDFVL2JEWIAP67TANQXCG45EF2E6O4DI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
