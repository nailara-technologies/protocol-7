## [:< ##

package AMOS7::Backup::Holder;    ###########################################

## where sealed pieces are kept : a directory with a mark, here or on another
## machine. a holder only ever adds : no request replaces, renames or deletes
## a piece. design : data/md/design/AUTO-BACKUP.md
##
## the wire, one line each way, over ssh with a forced command :
##   < p7-backup-receive 1 <holder id>
##   > have <set> <name>              < yes | no
##   > put <set> <name> <bytes> ..    < ok | refused <reason>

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

our $VERSION = qw| AMOS7::Backup::Holder-VERSION.RPLA7HY |;

@EXPORT_OK = qw| holder_init holder_id holder_open holder_have holder_put
    holder_close holder_pieces holder_sets receive_loop |;

use Time::HiRes ();
use Fcntl       qw| :flock |;
use IPC::Open2  qw| open2 |;
use AMOS7::N7FS qw| b32 random_bytes refuse read_file
    write_new_file make_dirs sync_dir |;
use AMOS7::Backup::Piece qw| piece_id piece_check |;

use constant MARK      => '.p7-backup-holder';
use constant MARK_HEAD => 'p7 backup holder v1';
use constant GREETING  => 'p7-backup-receive 1';
use constant MAX_PIECE => AMOS7::Backup::Piece::MAX_PIECE();
use constant MIN_FREE  => 1024 * 1024 * 1024;
use constant PATIENCE  => 144;    ## seconds for one answer ##

my $SET_RE   = qr{[a-z][a-z0-9-]{0,31}};
my $PIECE_RE = qr{\d{17}-[A-Z2-7]{77}\.p7bk};
my $ID_RE    = qr{[A-Z2-7]{26}};

##[ A DIRECTORY ]#############################################################

## the mark names the holder, wherever it is mounted. an older mark without ##
## an id gets one                                                           ##
sub holder_init {
    my $dir = shift;
    make_dirs( $dir, 0700 );
    my $id = holder_id($dir);
    return $id if defined $id;
    my $path = "$dir/" . MARK;
    refuse( '%s is not a backup mark', $path )
        if -e $path
        and ( read_file($path) // '' ) ne MARK_HEAD . "\n";
    $id = b32( random_bytes(16) );
    unlink "$path.new";
    write_new_file( "$path.new", MARK_HEAD . "\nid = $id\n" );
    rename "$path.new", $path
        or refuse( 'cannot write %s : %s', $path, $OS_ERROR );
    sync_dir($dir);
    return $id;
}

sub holder_id {
    my $dir  = shift;
    my $text = read_file( "$dir/" . MARK ) // return undef;
    my $head = MARK_HEAD;
    return $text =~ m{\A\Q$head\E\nid = ($ID_RE)\n\z} ? $1 : undef;
}

sub holder_sets {
    opendir( my $dh, shift ) or return;
    my @sets = sort grep {m{\A$SET_RE\z}} readdir $dh;
    closedir $dh;
    return @sets;
}

sub holder_pieces {
    my ( $dir, $set ) = @ARG;
    opendir( my $dh, "$dir/$set" ) or return;
    my @names = sort grep {m{\A$PIECE_RE\z}} readdir $dh;
    closedir $dh;
    return @names;
}

sub _valid {
    my ( $set, $name ) = @ARG;
    return $set =~ m{\A$SET_RE\z} && $name =~ m{\A$PIECE_RE\z} ? TRUE : FALSE;
}

sub _dir_have {
    my ( $dir, $set, $name ) = @ARG;
    my $bytes = read_file("$dir/$set/$name") // return FALSE;
    return index( $name, '-' . piece_id($bytes) . '.' ) == 17 ? TRUE : FALSE;
}

## whole or not at all, never over another file, read back from the disk ##
sub _dir_put {
    my ( $dir, $set, $name, $bytes ) = @ARG;
    refuse('bad set or piece name') if not _valid( $set, $name );
    refuse('piece does not match its name')
        if index( $name, '-' . piece_id( $bytes->$* ) . '.' ) != 17;
    my $path = "$dir/$set/$name";
    make_dirs( "$dir/$set", 0700 );
    if ( not -e $path ) {
        refuse('no space left for backups')
            if _free($dir) < MIN_FREE + length $bytes->$*;
        open( my $lock, '>>', "$dir/.lock" )
            or refuse( 'holder lock : %s', $OS_ERROR );
        flock( $lock, LOCK_EX ) or refuse( 'holder lock : %s', $OS_ERROR );
        if ( not -e $path ) {
            my $part = "$dir/$set/.$name.part";
            unlink $part;
            write_new_file( $part, $bytes->$* );
            ## no hard links on a fat file system : the lock keeps the ##
            ## rename from replacing anything                          ##
            if ( link $part, $path ) { unlink $part }
            else {
                rename $part, $path
                    or refuse( 'cannot place a piece : %s', $OS_ERROR );
            }
            sync_dir("$dir/$set");
        }
    }
    refuse('the stored copy differs') if not _dir_have( $dir, $set, $name );
    return TRUE;
}

sub _free {
    return 2**62 if $ENV{'P7_BACKUP_TEST_FREE'};
    open( my $df, '-|', 'df', '-Pk', '--', shift ) or return 0;
    my @lines = <$df>;
    close $df;
    return ( ( split m|\s+|, $lines[-1] // '' )[3] // 0 ) * 1024;
}

##[ ANY HOLDER ]##############################################################

## { path } or { ssh }, with the expected id -> a connection, undef when it ##
## is away. another id than expected is an error, never a place to write    ##
sub holder_open {
    my $holder = shift;
    if ( defined $holder->{'path'} ) {
        return undef if not -e "$holder->{'path'}/" . MARK;
        _expect_id( $holder, holder_id( $holder->{'path'} ) );
        return { 'path' => $holder->{'path'} };
    }
    local $SIG{'PIPE'} = 'IGNORE';
    my ( $from, $to );
    my $pid = eval {
        open2(
            $from, $to, $ENV{'P7_BACKUP_SSH'} // 'ssh',
            qw| -T -o BatchMode=yes -o ConnectTimeout=13 -o ControlPath=none
                -o ClearAllForwardings=yes -o ServerAliveInterval=11
                -o ServerAliveCountMax=3 |,
            $holder->{'ssh'}
        );
    } // return undef;
    binmode $ARG, ':raw' foreach $from, $to;
    my $link = { 'from' => $from, 'to' => $to, 'pid' => $pid };
    $link->{'rate'} = $holder->{'rate'} * 1e6 if $holder->{'rate'};
    my $head = GREETING;
    my $line = _answer($link);
    if ( not defined $line ) { holder_close($link); return undef }
    my ($id) = $line =~ m{\A\Q$head\E ($ID_RE)\z};

    if ( not eval { _expect_id( $holder, $id ); TRUE } ) {
        my $error = $EVAL_ERROR;
        holder_close($link);
        die $error;
    }
    return $link;
}

sub _expect_id {
    my ( $holder, $id ) = @ARG;
    refuse('the holder does not name itself') if not defined $id;
    refuse( 'another holder than expected [ %s ]', $id )
        if $id ne $holder->{'id'};
    return;
}

## one line, at most 200 bytes, undef after a long silence or at the end ##
sub _answer {
    my $link = shift;
    my $line = '';
    my $done = eval {
        local $SIG{'ALRM'} = sub { die "silent\n" };
        alarm PATIENCE;
        while ( length $line < 200 ) {
            my $got = sysread $link->{'from'}, my $byte, 1;
            die "ended\n" if not $got;
            last          if $byte eq "\n";
            $line .= $byte;
        }
        alarm 0;
        TRUE;
    };
    alarm 0;
    return $done ? $line : undef;
}

sub _ask {
    my ( $link, @parts ) = @ARG;
    local $SIG{'PIPE'} = 'IGNORE';
    my $sent = eval {
        local $SIG{'ALRM'} = sub { die "silent\n" };
        foreach my $part (@parts) {
            my $at = 0;
            while ( $at < length $part ) {
                alarm PATIENCE;
                my $put = syswrite $link->{'to'}, $part, 65536, $at;
                die "ended\n" if not $put;
                $at += $put;
                _pace( $link, $put ) if $link->{'rate'};
            }
        }
        alarm 0;
        TRUE;
    };
    alarm 0;
    return ( $sent ? _answer($link) : undef )
        // refuse('the holder stopped answering');
}

## a line that must not be filled : each part waits until the ones before ##
## it are paid for, idle time is not saved up                             ##
sub _pace {
    my ( $link, $bytes ) = @ARG;
    my $now = Time::HiRes::time();
    my $due = $link->{'due'} // $now;
    $due = $now if $due < $now;
    $link->{'due'} = $due + $bytes / $link->{'rate'};
    alarm 0;
    Time::HiRes::sleep( $link->{'due'} - $now );
    return;
}

sub holder_have {
    my ( $link, $set, $name ) = @ARG;
    return _dir_have( $link->{'path'}, $set, $name )
        if defined $link->{'path'};
    return _ask( $link, "have $set $name\n" ) eq 'yes' ? TRUE : FALSE;
}

sub holder_put {
    my ( $link, $set, $name, $bytes ) = @ARG;
    return _dir_put( $link->{'path'}, $set, $name, $bytes )
        if defined $link->{'path'};
    my $answer = _ask( $link, "put $set $name " . length( $bytes->$* ) . "\n",
        $bytes->$* );
    refuse( 'holder : %s', $answer =~ s|[^\x20-\x7e]|?|gr )
        if $answer ne 'ok';
    return TRUE;
}

sub holder_close {
    my $link = shift;
    return if not defined $link->{'pid'};
    close $link->{'to'};
    close $link->{'from'};
    kill 'TERM', $link->{'pid'};
    waitpid $link->{'pid'}, 0;
    return;
}

##[ THE RECEIVING END ]#######################################################

## knows the sender's public key only. ends at the first line it does not  ##
## understand : after that nothing on the wire can be trusted to be a line ##
sub receive_loop {
    my ( $dir, $signers, $in, $out ) = @ARG;
    my $id = holder_id($dir) // refuse( '%s is no backup holder', $dir );
    binmode $ARG, ':raw' foreach $in, $out;
    my $say = sub { syswrite $out, shift() . "\n" };
    $say->( GREETING . " $id" );
    my $link = { 'from' => $in };

    while ( defined( my $line = _answer($link) ) ) {
        if ( $line =~ m{\Ahave ($SET_RE) ($PIECE_RE)\z} ) {
            $say->( _dir_have( $dir, $1, $2 ) ? 'yes' : 'no' );
            next;
        }
        my ( $set, $name, $size )
            = $line =~ m|\Aput ($SET_RE) ($PIECE_RE) (\d{1,9})\z|;
        if ( not defined $size or $size > MAX_PIECE ) {
            $say->('refused not understood');
            return FALSE;
        }
        my $bytes = '';
        while ( length $bytes < $size ) {
            my $got = eval {
                local $SIG{'ALRM'} = sub { die "silent\n" };
                alarm PATIENCE;
                my $count = sysread $in, $bytes, $size - length $bytes,
                    length $bytes;
                alarm 0;
                $count;
            };
            alarm 0;
            return FALSE if not $got;
        }
        my $done = eval {
            piece_check( $bytes, 'signers' => $signers, 'set' => $set );
            _dir_put( $dir, $set, $name, \$bytes );
        };
        my $why = ( $EVAL_ERROR || 'failed' ) =~ s{\An7fs : |\s+\z}{}gr;
        $say->( $done ? 'ok' : 'refused ' . substr $why, 0, 144 );
    }
    return TRUE;
}

1;

#,,,.,,,.,.,,,,.,,.,,,,,.,,,,,.,,,,,,,.,,,...,..,,...,...,..,,.,.,,,,,,,,,,,,,
#GBB22LBB57B6ENLFD6DWWL7AAIF7GRSCETFLF2LSTJP4S52LXXK2VONGYQ7GEXJJ4VFCZ6FGTDGXI
#\\\|5D3ZDYHV2I3SNJYUEA25WTKQISYK2LTQJ3AWMGHF3CSFDJH7RF6 \ / AMOS7 \ YOURUM ::
#\[7]U76CWHJS6IEIWLFK7IFEPGBJE4X5MW5JVJ4BLMBSIN2RFDUGC4BQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
