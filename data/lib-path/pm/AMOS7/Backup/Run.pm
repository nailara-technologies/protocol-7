## [:< ##

package AMOS7::Backup::Run;    ##############################################

## one backup pass : look for settled changes, seal them into the spool, hand
## the spool to every holder, read back what arrived. made for a short-lived
## process, so no key outlives a pass. design : data/md/design/AUTO-BACKUP.md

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

our $VERSION = qw| AMOS7::Backup::Run-VERSION.IDXLZFQ |;

@EXPORT_OK = qw| config_read base_key_signer holder_init backup_pass
    backup_status restore_pieces |;

use Fcntl       qw| :flock O_RDONLY O_NOFOLLOW O_NONBLOCK S_ISREG S_ISDIR |;
use Time::HiRes ();
use AMOS7::N7FS qw| b32 unb32 refuse read_file write_new_file
    make_dirs sync_dir ntime_now |;
use AMOS7::N7FS::Sign    qw| seed_signer |;
use AMOS7::N7FS::Sum     qw| bmw384_bytes bmw_b32 |;
use AMOS7::Backup::Piece qw| piece_seal piece_open piece_id |;

use constant HOLDER_MARK => '.p7-backup-holder';
use constant HOLDER_HEAD => 'p7 backup holder v1';
use constant FILE_LIMIT  => 64 * 1024 * 1024;

my $NAME_RE  = qr{[a-z][a-z0-9-]{0,31}};
my $PIECE_RE = qr{\A(\d{17})-([A-Z2-7]{77})\.p7bk\z};

##[ SET-UP ]##################################################################

## '<key> = <value>' lines. set.<name> and skip.<name> may repeat ##
sub config_read {
    my ( $dir, $home ) = @ARG;
    my $text = read_file("$dir/config")
        // refuse( 'no backup config [ %s/config ]', $dir );
    my %cfg = (
        'dir'    => $dir,
        'set'    => {},
        'skip'   => {},
        'holder' => {},
        'settle' => 21
    );
    my $line_no = 0;
    foreach my $line ( split m|\n|, $text ) {
        $line_no++;
        next if $line =~ m{^\s*(?:#|\z)};
        my ( $key, $value )
            = $line =~ m{^\s*([a-z0-9._-]+)\s*=\s*(\S.*?)\s*$}
            or
            refuse( 'backup config line %d : not <key> = <value>', $line_no );
        $value =~ s|\A~/|$home/| if $key !~ m|\Askip\.|;
        if ( $key =~ m{\A(set|skip)\.($NAME_RE)\z} ) {
            my ( $kind, $set ) = ( $1, $2 );
            refuse( 'backup config line %d : not an absolute path', $line_no )
                if $kind eq 'set'
                and $value !~ m|\A/|;
            $value =~ s{(?<=.)/+\z}{};
            push $cfg{$kind}{$set}->@*,
                $kind eq 'set' ? $value : _glob($value);
        } elsif ( $value =~ m|\A/| and $key =~ m{\Aholder\.($NAME_RE)\z} ) {
            $cfg{'holder'}{$1} = $value;
        } elsif ( $key eq 'settle' and $value =~ m|\A\d{1,4}\z| ) {
            $cfg{'settle'} = $value;
        } elsif ( $key eq 'source' and $value =~ m|\A[\w.-]{1,64}\z| ) {
            $cfg{'source'} = $value;
        } elsif ( $key eq 'recovery_public' ) {
            $cfg{'recovery_public'} = unb32($value);
            refuse('backup config : recovery_public is not a key')
                if length( $cfg{'recovery_public'} // '' ) != 32;
        } else {
            refuse( 'backup config line %d : unknown entry [ %s ]',
                $line_no, $key );
        }
    }
    foreach my $set ( keys $cfg{'skip'}->%* ) {
        refuse( 'backup config : skip.%s without set.%s', $set, $set )
            if not $cfg{'set'}{$set};
    }
    return \%cfg;
}

## '*' inside one name, matched against each name below the set's path ##
sub _glob {
    my $re = join '[^/]*', map {quotemeta} split m|\*|, shift, -1;
    return qr{\A$re\z};
}

## the user's '<user>.base' key : 'U:' is the mark of an unencrypted one ##
sub base_key_signer {
    my $path = shift;
    my @st   = CORE::stat $path or refuse( 'no signing key %s', $path );
    refuse( 'signing key %s is readable by others', $path ) if $st[2] & 0077;
    chomp( my $text = read_file($path) // '' );
    my $bytes = unb32($text) // '';
    refuse( 'signing key %s needs a passphrase or is not valid', $path )
        if length $bytes != 34
        or substr( $bytes, 0, 2 ) ne 'U:';
    return seed_signer( substr $bytes, 2 );
}

## a holder carries a mark : an unmounted disk is an empty directory, never ##
## written to                                                               ##
sub holder_init {
    my $path = shift;
    make_dirs( $path, 0700 );
    write_new_file( "$path/" . HOLDER_MARK, HOLDER_HEAD . "\n" )
        if not -e "$path/" . HOLDER_MARK;
    return;
}

sub _holder_present {
    my $path = shift;
    return ( read_file( "$path/" . HOLDER_MARK ) // '' ) eq HOLDER_HEAD
        . "\n";
}

sub _replace {
    my ( $path, $bytes ) = @ARG;
    unlink "$path.new";
    write_new_file( "$path.new", $bytes );
    chmod 0600, "$path.new";
    rename "$path.new", $path
        or refuse( 'cannot replace %s : %s', $path, $OS_ERROR );
    sync_dir( $path =~ s|/[^/]+\z||r );
    return;
}

##[ LOOKING ]#################################################################

## regular files below a path. links are never followed ##
sub _files {
    my ( $path, $skip, $found, $notes ) = @ARG;
    my @st = Time::HiRes::lstat($path);
    if ( not @st ) {
        $notes->{'failed'}++ if not $OS_ERROR{'ENOENT'};
        return $OS_ERROR{'ENOENT'} ? TRUE : FALSE;
    }
    if ( S_ISDIR( $st[2] ) ) {
        my $whole = TRUE;
        my $dh;
        if ( not opendir $dh, $path ) {
            $notes->{'failed'}++;
            return FALSE;
        }
        my @names = sort grep { $ARG ne '.' and $ARG ne '..' } readdir $dh;
        closedir $dh;
        foreach my $name (@names) {
            next if grep { $name =~ $ARG } $skip->@*;
            $whole = FALSE
                if not _files( "$path/$name", $skip, $found, $notes );
        }
        return $whole;
    }
    if ( S_ISREG( $st[2] ) ) {
        $found->{$path} = \@st;
    } else {
        $notes->{'special'}++;
    }
    return TRUE;
}

## fractions of a second : two changes in one second are two changes ##
sub _stamp {
    my @st = @ARG;
    return sprintf '%s,%s,%.6f,%.6f', @st[ 1, 7, 9, 10 ];
}    ##  inode, size, mtime, ctime  ##

## the bytes and the state they belong to, undef when it changed meanwhile ##
sub _read_settled {
    my $path = shift;
    sysopen( my $fh, $path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK )
        or return undef;
    binmode $fh, ':raw';
    my @before = Time::HiRes::stat($fh);
    return undef if not S_ISREG( $before[2] );
    my $bytes = do { local $INPUT_RECORD_SEPARATOR; <$fh> }
        // '';
    my @after = Time::HiRes::stat($fh);
    close $fh;
    return undef
        if _stamp(@before) ne _stamp(@after)
        or length $bytes != $after[7];
    return ( \$bytes, \@after );
}

## known files per set : '<b32 path> <stamp> <bmw of the content>' ##
sub _known_read {
    my $path = shift;
    my %known;
    foreach my $line ( split m|\n|, read_file($path) // '' ) {
        my ( $name, $stamp, $sum ) = split m| |, $line;
        my $file = unb32( $name // '' );
        next if not defined $file or not defined $sum;
        $known{$file} = [ $stamp, $sum ];
    }
    return \%known;
}

sub _known_write {
    my ( $path, $known ) = @ARG;
    _replace(
        $path,
        join '',
        map { join( ' ', b32($ARG), $known->{$ARG}->@* ) . "\n" }
            sort keys $known->%*
    );
    return;
}

##[ THE PASS ]################################################################

sub backup_pass {
    my ( $cfg, $signer ) = @ARG;
    my $dir = $cfg->{'dir'};
    refuse('backup : no recovery key yet [ p7-backup keygen ]')
        if not defined $cfg->{'recovery_public'};
    refuse('backup : no holder in the config')
        if not keys $cfg->{'holder'}->%*;
    make_dirs( "$dir/$ARG", 0700 ) foreach qw| spool known |;

    open( my $lock, '>>', "$dir/lock" )
        or refuse( 'backup lock : %s', $OS_ERROR );
    flock( $lock, LOCK_EX | LOCK_NB )
        or return { 'busy' => TRUE };

    my %report = map { $ARG => 0 }
        qw| sealed gone waiting too_large failed special delivered spool |;
    _seal_set( $cfg, $signer, $ARG, \%report )
        foreach sort keys $cfg->{'set'}->%*;
    _deliver( $cfg, \%report );

    $report{'time'} = CORE::time();
    _replace( "$dir/status",
        join '', map {"$ARG = $report{$ARG}\n"} sort keys %report );
    return \%report;
}

sub _seal_set {
    my ( $cfg, $signer, $set, $report ) = @ARG;
    my $known_path = "$cfg->{'dir'}/known/$set";
    my $known      = _known_read($known_path);
    my ( %found, $partial );
    foreach my $path ( $cfg->{'set'}{$set}->@* ) {
        $partial = TRUE
            if
            not _files( $path, $cfg->{'skip'}{$set} // [], \%found, $report );
    }

    my $spool = sub {
        my ( $fields, $content ) = @ARG;
        my $ntime = sprintf qw| %017d |, int ntime_now();
        my $piece = piece_seal(
            'set'             => $set,
            'ntime'           => int $ntime,
            'fields'          => $fields,
            'content'         => $content,
            'recovery_public' => $cfg->{'recovery_public'},
            'signer'          => $signer
        );
        make_dirs( "$cfg->{'dir'}/spool/$set", 0700 );
        write_new_file(
            sprintf(
                '%s/spool/%s/%s-%s.p7bk',
                $cfg->{'dir'}, $set, $ntime, piece_id($piece)
            ),
            $piece
        );
        return;
    };
    my @source
        = defined $cfg->{'source'} ? ( 'source' => $cfg->{'source'} ) : ();

    my $unsaved = 0;
    my $save    = sub {
        _known_write( $known_path, $known ) if $unsaved;
        $unsaved = 0;
        return;
    };
    foreach my $path ( sort keys %found ) {
        my $stamp = _stamp( $found{$path}->@* );
        next if $known->{$path} and $known->{$path}[0] eq $stamp;
        if ( $found{$path}[7] > FILE_LIMIT ) {
            $report->{'too_large'}++;
            next;
        }
        my $age = Time::HiRes::time() - $found{$path}[10];
        if ( $age >= 0 and $age < $cfg->{'settle'} ) {
            $report->{'waiting'}++;
            next;
        }
        my ( $bytes, $st ) = _read_settled($path);
        if ( not defined $bytes ) {
            $report->{ -r $path ? 'waiting' : 'failed' }++;
            next;
        }
        my $mode = sprintf qw| %04o |, $st->[2] & 07777;
        my $sum  = bmw_b32( bmw384_bytes( $mode . $bytes->$* ) );
        if ( not $known->{$path} or $known->{$path}[1] ne $sum ) {
            $spool->(
                {   'kind'  => 'whole',
                    'path'  => $path,
                    'mode'  => $mode,
                    'mtime' => int $st->[9],
                    @source
                },
                $bytes->$*
            );
            $report->{'sealed'}++;
        }
        $known->{$path} = [ _stamp( $st->@* ), $sum ];
        $save->() if ++$unsaved >= 34;
    }

    ## only a complete look may say that a file is gone : an unreadable or ##
    ## unmounted directory is no deletion                                  ##
    if ( not $partial ) {
        my @roots = grep { -e $ARG } $cfg->{'set'}{$set}->@*;
        foreach my $path ( sort grep { not $found{$ARG} } keys $known->%* ) {
            next
                if not grep { index( $path, "$ARG/" ) == 0 or $path eq $ARG }
                @roots;
            if ( CORE::lstat $path ) {    ## there, only left out now ##
                delete $known->{$path};
                $unsaved++;
                next;
            }
            $spool->( { 'kind' => 'gone', 'path' => $path, @source }, '' );
            delete $known->{$path};
            $unsaved++;
            $report->{'gone'}++;
        }
    }
    $save->();
    return;
}

sub _pieces {
    my $dir = shift;
    opendir( my $dh, $dir ) or return;
    my @names = sort grep { $ARG =~ $PIECE_RE } readdir $dh;
    closedir $dh;
    return @names;
}

sub _sets_in {
    my $dir = shift;
    opendir( my $dh, $dir ) or return;
    my @sets = sort grep { m{\A$NAME_RE\z} and -d "$dir/$ARG" } readdir $dh;
    closedir $dh;
    return @sets;
}

## a piece leaves the spool when every holder has it. one that is away ##
## keeps it there and catches up later                                 ##
sub _deliver {
    my ( $cfg, $report ) = @ARG;
    my $spool = "$cfg->{'dir'}/spool";
    my %there = map { $ARG => _holder_present( $cfg->{'holder'}{$ARG} ) }
        keys $cfg->{'holder'}->%*;
    $report->{"holder.$ARG"} = $there{$ARG} ? 'present' : 'away'
        foreach keys %there;

    foreach my $set ( _sets_in($spool) ) {
        foreach my $name ( _pieces("$spool/$set") ) {
            my $file    = "$spool/$set/$name";
            my $missing = 0;
            my $bytes;
            foreach my $holder ( sort keys %there ) {
                next if -e "$file.$holder";
                if ( $there{$holder} ) {
                    $bytes //= read_file($file);
                    my $done = eval {
                        _put( $cfg->{'holder'}{$holder},
                            $set, $name, \$bytes );
                    };
                    if ($done) {
                        write_new_file( "$file.$holder", '' );
                        $report->{'delivered'}++;
                        next;
                    }
                    $report->{"holder.$holder"} = 'failing';
                }
                $missing++;
            }
            if ($missing) { $report->{'spool'}++; next }
            unlink $file;
            unlink "$file.$ARG" foreach keys %there;
        }
    }
    return;
}

## never replaces : an existing piece must be the same one ##
sub _put {
    my ( $holder, $set, $name, $bytes ) = @ARG;
    my ($id) = ( $name =~ $PIECE_RE )[1];
    refuse('spooled piece is damaged') if piece_id( $bytes->$* ) ne $id;
    my $dir  = "$holder/$set";
    my $path = "$dir/$name";
    make_dirs( $dir, 0700 );
    if ( not -e $path ) {
        my $part = "$dir/.$name.part";
        unlink $part;
        write_new_file( $part, $bytes->$* );
        link( $part, $path )
            or refuse( 'cannot place %s : %s', $path, $OS_ERROR );
        unlink $part;
        sync_dir($dir);
    }
    refuse( 'holder copy differs [ %s ]', $path )
        if piece_id( read_file($path) // '' ) ne $id;
    return TRUE;
}

sub backup_status {
    my $cfg = shift;
    my %status
        = ( read_file("$cfg->{'dir'}/status") // '' ) =~ m{^(\S+) = (.*)$}mg;
    return \%status;
}

##[ RESTORE ]#################################################################

sub _is_empty_dir {
    opendir( my $dh, shift ) or return FALSE;
    my @names = grep { $ARG ne '.' and $ARG ne '..' } readdir $dh;
    closedir $dh;
    return @names ? FALSE : TRUE;
}

## the newest state of every path, written below an empty target directory. ##
## opens every piece, so it is the restore test too                         ##
sub restore_pieces {
    my %opt = @ARG;
    my ( $from, $to ) = @opt{qw| from to |};
    refuse('restore : the target must be a new or empty directory')
        if -e $to
        and not _is_empty_dir($to);
    my %report = ( 'opened' => 0, 'refused' => 0, 'files' => 0, 'gone' => 0 );
    my %latest;
    foreach my $set ( _sets_in($from) ) {
        next if defined $opt{'set'} and $set ne $opt{'set'};
        foreach my $name ( _pieces("$from/$set") ) {
            my $record = eval {
                piece_open(
                    read_file("$from/$set/$name"),
                    'set'     => $set,
                    'secret'  => $opt{'secret'},
                    'signers' => $opt{'signers'}
                );
            };
            if ( not $record ) {
                $report{'refused'}++;
                push $report{'why'}->@*,
                    "$set/$name : " . ( $EVAL_ERROR =~ s|\s+\z||r );
                next;
            }
            $report{'opened'}++;
            my $path = $record->{'fields'}{'path'};
            my $had  = $latest{$set}{$path};
            next if $had and $had->[0] > $record->{'ntime'};
            $latest{$set}{$path}
                = [ $record->{'ntime'}, $record->{'fields'}{'kind'}, $name ];
        }
    }
    make_dirs( $to, 0700 );
    foreach my $set ( sort keys %latest ) {
        foreach my $path ( sort keys $latest{$set}->%* ) {
            my ( undef, $kind, $name ) = $latest{$set}{$path}->@*;
            if ( $kind eq 'gone' ) { $report{'gone'}++; next }
            my $record = piece_open(
                read_file("$from/$set/$name"),
                'set'     => $set,
                'secret'  => $opt{'secret'},
                'signers' => $opt{'signers'}
            );
            my $target = "$to/$set$path";
            make_dirs( $target =~ s|/[^/]+\z||r, 0700 );
            write_new_file( $target, $record->{'content'} );
            chmod oct( $record->{'fields'}{'mode'} // '0600' ) & 0777,
                $target;
            utime $record->{'fields'}{'mtime'}, $record->{'fields'}{'mtime'},
                $target
                if defined $record->{'fields'}{'mtime'};
            $report{'files'}++;
        }
    }
    return \%report;
}

1;

#,,.,,,.,,,.,,...,,..,,..,,,,,.,.,,,.,,,.,..,,..,,...,...,.,,,,.,,,,,,..,,.,,,
#6NI2K3FVFN6XJU4TYVF2QH2O2S4ORISCUEI37H6PJKAY3JYNNUOHCPLI4YEYNEIKP3PW2ZER2HTXU
#\\\|X7ZM5NXN6FGYTQSKCKPAIECQEP7QWT3NO7GFB4VXTBFNDPKWLHX \ / AMOS7 \ YOURUM ::
#\[7]FBZI2HWLTDJXERFXZGPPJOYUMYJ5ENV4DVZTPFKK4HSQEYI2EQBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
