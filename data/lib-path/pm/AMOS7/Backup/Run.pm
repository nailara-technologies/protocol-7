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

our $VERSION = qw| AMOS7::Backup::Run-VERSION.KHU6LOI |;

@EXPORT_OK = qw| config_read base_key_signer backup_pass backup_status
    restore_pieces
    restore_done |;

use Fcntl       qw| :flock O_RDONLY O_NOFOLLOW O_NONBLOCK S_ISREG S_ISDIR |;
use Time::HiRes ();
use Digest::BMW ();
use Compress::Raw::Zlib ();
use AMOS7::N7FS         qw| b32 unb32 refuse read_file write_new_file
    make_dirs sync_dir ntime_now |;
use AMOS7::N7FS::Sign     qw| seed_signer |;
use AMOS7::N7FS::Sum      qw| bmw384_bytes bmw_b32 |;
use AMOS7::Backup::Piece  qw| piece_seal piece_open piece_id |;
use AMOS7::Backup::Holder qw| holder_open holder_have holder_put holder_close
    holder_pieces holder_sets |;

use constant FILE_LIMIT  => 64 * 1024 * 1024;      ## per piece ##
use constant XZ_STRONG   => 16 * 1024 * 1024;      ## above : the fast mode ##
use constant XZ_MEMORY   => 128 * 1024 * 1024;     ## to unpack ##
use constant SIZE_LIMIT  => 1024 * 1024 * 1024;    ## per file, in memory ##
use constant LINE_TIME   => 144;                   ## seconds per holder ##
use constant AUDIT_EVERY => 13 * 3600;             ## each holder is asked ##
use constant AUDIT_COUNT => 144;                   ## pieces looked at ##
use constant ALARM_AFTER => 26;                    ## hours without answer ##
use constant FILES_AFTER => 2;                     ## hours, unread files ##
use constant PASS_GAP    => 3 * 3600;       ## no pass : it was off, asleep ##
use constant AWAKE_AFTER => 1800;           ## then first look again ##
use constant RESTORE_AGE => 89 * 24;        ## hours since a test ##
use constant NAME_COUNT  => 13;             ## unchanged files per pass ##
use constant NAME_TIME   => 1;              ## seconds of unchanged checks ##
use constant NAME_EVERY  => 4 * 7 * 86400;  ## four weeks ##

my $NAME_RE = qr{[a-z][a-z0-9-]{0,31}};

##[ SET-UP ]##################################################################

## 'profile = <name>' : the lines of cfg/backup/profiles/<name> take its ##
## place. a profile holds set \ skip \ grow \ settle only -- source,     ##
## holders, rates and keys stay in the private host config               ##
sub _profiles_expand {
    my $text = shift;
    my $file = __FILE__;
    ## loaded through a relative path ##
    $file = "./$file" if $file !~ m|\A/|;
    my $root = $ENV{'P7_ROOT'}
        // ( $file =~ s{/data/lib-path/pm/AMOS7/Backup/Run\.pm\z}{}r );
    my @out;
    foreach my $line ( split m|\n|, $text ) {
        my ($name)
            = $line =~ m|^\s*profile\s*=\s*([a-z0-9][a-z0-9-]{0,63})\s*$|
            or do { push @out, $line; next };
        my $profile = read_file("$root/cfg/backup/profiles/$name")
            // refuse( 'backup profile not found [ %s ]', $name );
        foreach my $entry ( split m|\n|, $profile ) {
            last if $entry =~ m|^#[,.]{20}|;     ## the signature block ##
            next if $entry =~ m{^\s*(?:#|\z)};
            refuse(
                'backup profile %s : only set \ skip \ grow \ settle [ %s ]',
                $name,
                $entry
                )
                if $entry
                !~ m{^\s*(?:set|skip|grow)\.[a-z0-9._-]+\s*=|^\s*settle\s*=};
            push @out, $entry;
        }
    }
    return join "\n", @out;
}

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
        'settle' => 21,
        'grow'   => {}
    );
    $text = _profiles_expand($text);
    my $line_no = 0;
    my ( %only, %after, %rate );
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
        } elsif ( $key =~ m{\Aholder\.($NAME_RE)\z} ) {
            $cfg{'holder'}{$1} = _holder_line( $value, $line_no );
        } elsif ( $key =~ m{\Aholder\.($NAME_RE)\.sets\z} ) {
            $only{$1} = { map { $ARG => TRUE } split m|\s+|, $value };
        } elsif ( $key =~ m{\Aholder\.($NAME_RE)\.alarm\z} ) {
            my $name = $1;
            refuse( 'backup config line %d : hours expected', $line_no )
                if $value !~ m|\A\d{1,4}\z|;
            $after{$name} = $value;
        } elsif ( $key =~ m{\Aholder\.($NAME_RE)\.rate\z} ) {
            my $name = $1;
            refuse( 'backup config line %d : megabytes per second expected',
                $line_no )
                if $value !~ m|\A[1-9]\d{0,3}\z|;
            $rate{$name} = $value;
        } elsif ( $key =~ m{\Agrow\.($NAME_RE)\z}
            and $value =~ m|\A\d{1,5}\z| ) {
            $cfg{'grow'}{ $key =~ s|\Agrow\.||r } = $value;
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
    foreach my $set ( keys $cfg{'skip'}->%*, keys $cfg{'grow'}->%* ) {
        refuse( 'backup config : no set.%s', $set )
            if not $cfg{'set'}{$set};
    }
    foreach my $name ( keys %only ) {
        refuse( 'backup config : holder.%s.sets without holder.%s',
            $name, $name )
            if not $cfg{'holder'}{$name};
        foreach my $set ( keys $only{$name}->%* ) {
            refuse( 'backup config : holder.%s.sets : no set.%s',
                $name, $set )
                if not $cfg{'set'}{$set};
        }
        $cfg{'holder'}{$name}{'sets'} = $only{$name};
    }
    foreach my $name ( keys %after ) {
        refuse( 'backup config : holder.%s.alarm without holder.%s',
            $name, $name )
            if not $cfg{'holder'}{$name};
        $cfg{'holder'}{$name}{'alarm'} = $after{$name};
    }
    foreach my $name ( keys %rate ) {
        refuse( 'backup config : holder.%s.rate without holder.%s on ssh',
            $name, $name )
            if not defined( ( $cfg{'holder'}{$name} // {} )->{'ssh'} );
        $cfg{'holder'}{$name}{'rate'} = $rate{$name};
    }
    return \%cfg;
}

## '<directory> <id>' or 'ssh:<host alias> <id>' ##
sub _holder_line {
    my ( $value, $line_no ) = @ARG;
    my ( $where, $id )      = $value =~ m|\A(\S.*?)\s+([A-Z2-7]{26})\z|
        or refuse(
        'backup config line %d : a holder needs '
            . 'its id [ p7-backup holder <directory> ]',
        $line_no
        );
    return { 'path' => $where, 'id' => $id } if $where =~ m|\A/|;
    return { 'ssh'  => $1,     'id' => $id }
        if $where =~ m|\Assh:([A-Za-z0-9][\w.-]{0,63})\z|;
    refuse( 'backup config line %d : a holder is a directory or ssh:<host>',
        $line_no );
}

## '*' inside one name, matched against each name below the set's path ##
sub _glob {
    my $re = join '[^/]*', map {quotemeta} split m|\*|, shift, -1;
    return qr{\A$re\z};
}

## the signing key of a user : 'U:' is the mark of an unencrypted one ##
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

## the bytes and the state they belong to, undef when it changed meanwhile. ##
## $growing : more may be added while reading, what was there counts        ##
sub _read_settled {
    my ( $path, $growing, $tmp ) = @ARG;
    sysopen( my $fh, $path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK )
        or return undef;
    binmode $fh, ':raw';
    my @before = Time::HiRes::stat($fh);
    return undef if not S_ISREG( $before[2] );
    my $bytes = '';
    while ( length $bytes < $before[7] ) {
        read( $fh, $bytes, $before[7] - length $bytes, length $bytes )
            or last;
    }
    my @after = Time::HiRes::stat($fh);
    close $fh;
    return undef
        if length $bytes != $before[7]
        or $after[7] < $before[7]
        or not $growing and _stamp(@before) ne _stamp(@after);
    my $database = index( $bytes, "SQLite format 3\0" ) == 0 ? TRUE : FALSE;
    if ($database) {
        $bytes = _database( $path, $tmp ) // return undef;
    }
    return ( \$bytes, \@before, $database );
}

## a live database is copied by its own backup call ##
sub _database {
    my ( $path, $tmp ) = @ARG;
    unlink $tmp;
    my $done = eval {
        require DBI;
        my $db
            = DBI->connect( 'dbi:SQLite:uri=file:' . _uri($path) . '?mode=ro',
            '', '', { 'RaiseError' => 1, 'PrintError' => 0 } );
        $db->sqlite_busy_timeout(5000);
        $db->sqlite_backup_to_file($tmp);
        $db->disconnect;
        TRUE;
    };
    my $bytes = $done ? read_file($tmp) : undef;
    unlink $tmp;
    return $bytes;
}

## the copy of a database holds all of its side files : restored next to it ##
## they would undo its newest rows. returns the state of each -wal file, as ##
## new rows may change nothing but that one                                 ##
sub _side_files {
    my $found = shift;
    my %wal;
    foreach my $path ( keys $found->%* ) {
        my @st = Time::HiRes::lstat("$path-wal");
        next               if not @st and not $found->{"$path-journal"};
        next               if not _is_database($path);
        $wal{$path} = \@st if @st;
        delete $found->{"$path-$ARG"} foreach qw| wal shm journal |;
    }
    return \%wal;
}

sub _is_database {
    sysopen( my $fh, shift, O_RDONLY | O_NOFOLLOW | O_NONBLOCK )
        or return FALSE;
    binmode $fh, ':raw';
    my $count = sysread $fh, my $head, 16;
    return $count && $head eq "SQLite format 3\0" ? TRUE : FALSE;
}

sub _uri {
    return shift =~ s|([^A-Za-z0-9/._~-])|sprintf '%%%02X', ord $1|ger;
}

##[ PACKING ]#################################################################

## xz saves a fifth to a third more than zlib on chats and images. zlib is ##
## used where the xz module is not installed, and for all pieces made      ##
## before 2026-12-17                                                       ##
sub _has_xz {
    state $has = eval { require Compress::Raw::Lzma; 1 } ? TRUE : FALSE;
    return $has;
}

sub _xz {
    my $bytes  = shift;
    my $preset = length $bytes->$* > XZ_STRONG ? 1 : 6;
    my ( $xz, $status )
        = Compress::Raw::Lzma::EasyEncoder->new( 'Preset' => $preset );
    return undef if not defined $xz;
    my ( $out, $end ) = ( '', '' );
    return undef
        if $xz->code( $bytes, $out ) != Compress::Raw::Lzma::LZMA_OK()
        or $xz->flush($end) != Compress::Raw::Lzma::LZMA_STREAM_END();
    return $out . $end;
}

sub _un_xz {
    my $bytes = shift;
    refuse('this piece needs the perl module Compress::Raw::Lzma')
        if not _has_xz();
    my ($xz) = Compress::Raw::Lzma::StreamDecoder->new(
        'MemLimit'    => XZ_MEMORY,
        'LimitOutput' => 1
    );
    refuse('cannot unpack xz') if not defined $xz;
    my $end = Compress::Raw::Lzma::LZMA_STREAM_END();
    my ( $out, $status ) = ('');
    while (TRUE) {
        my ( $part, $left ) = ( '', length $bytes );
        $status = $xz->code( $bytes, $part );
        $out .= $part;
        refuse('a packed piece is too large') if length $out > FILE_LIMIT;
        last
            if $status != Compress::Raw::Lzma::LZMA_OK()
            and $status != Compress::Raw::Lzma::LZMA_BUF_ERROR();
        last if not length $part and length $bytes == $left;
    }
    refuse('a packed piece is damaged') if $status != $end or length $bytes;
    return $out;
}

## packed bytes and the method, or nothing when it is not worth it ##
sub _pack {
    my $bytes = shift;
    return if length $bytes->$* < 200;
    my $how = _has_xz()    ? 'xz'        : 'zlib';
    my $out = $how eq 'xz' ? _xz($bytes) : _zlib($bytes);
    return if not defined $out or length $out >= 0.9 * length $bytes->$*;
    return ( $out, $how );
}

sub _zlib {
    my $bytes = shift;
    my ( $z, $out ) = ( Compress::Raw::Zlib::Deflate->new, '' );
    $z->deflate( $bytes, $out ) == Compress::Raw::Zlib::Z_OK()
        or return undef;
    my $end = '';
    $z->flush($end) == Compress::Raw::Zlib::Z_OK() or return undef;
    $out .= $end;
    return $out;
}

## never more than a piece may hold, whatever the packed bytes claim ##
sub _unpack {
    my ( $bytes, $how ) = @ARG;
    return _un_xz($bytes) if $how eq 'xz';
    my $z = Compress::Raw::Zlib::Inflate->new( '-LimitOutput' => 1 );
    my ( $out, $status ) = ('');
    while (TRUE) {
        my $part = '';
        $status = $z->inflate( $bytes, $part );
        $out .= $part;
        refuse('a packed piece is too large') if length $out > FILE_LIMIT;
        last
            if $status != Compress::Raw::Zlib::Z_OK()
            and $status != Compress::Raw::Zlib::Z_BUF_ERROR();
        last if not length $part and not length $bytes;
    }
    refuse('a packed piece is damaged')
        if $status != Compress::Raw::Zlib::Z_STREAM_END()
        or length $bytes;
    return $out;
}

## known files per set : '<b32 path> <stamp> <bmw of mode and content>', in ##
## a growing set also '<size> <bmw of the content> <time of the last        ##
## piece>'                                                                  ##
sub _known_read {
    my $path = shift;
    my %known;
    foreach my $line ( split m|\n|, read_file($path) // '' ) {
        my ( $name, $stamp, $sum, @grown ) = split m| |, $line;
        my $file = unb32( $name // '' );
        next if not defined $file or not defined $sum;
        $known{$file} = [ $stamp, $sum, @grown == 3 ? @grown : () ];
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

## the last name check per path : '<b32 path> <time>', ' bad' behind it ##
## when the content did not match, so a crash never separates the two   ##
sub _names_read {
    my $path  = shift;
    my $now   = CORE::time();
    my $state = {
        'last'   => {},
        'bad'    => {},
        'seen'   => {},
        'slow'   => [],
        'unseen' => [],
        'whole'  => [],
        'path'   => $path
    };
    foreach my $line ( split m|\n|, read_file($path) // '' ) {
        my ( $name, $time, $bad ) = split m| |, $line;
        my $file = unb32( $name // '' );
        next if not defined $file or ( $time // '' ) !~ m|\A\d{1,12}\z|;
        $state->{'last'}{$file} = $time > $now ? $now : $time;
        $state->{'bad'}{$file}  = TRUE if ( $bad // '' ) eq 'bad';
    }
    return $state;
}

sub _names_write {
    my $state = shift;
    my ( $last, $bad ) = $state->@{qw| last bad |};
    _replace(
        $state->{'path'},
        join '',
        map {
            join( ' ', b32($ARG), $last->{$ARG}, $bad->{$ARG} ? 'bad' : () )
                . "\n"
            }
            sort keys $last->%*
    );
    return;
}

## only the canonical base32 form of a 28 byte digest makes a name claim ##
sub _name_stem {
    my ($name) = shift =~ m|([^/]+)\z|;
    return $name =~ m|\A([A-Z2-7]{44}[ACEGIKMOQSUWY246])(?:\.[^.]+)?\z|
        ? $1
        : undef;
}

sub _name_bad {
    my ( $path, $bytes ) = @ARG;
    my $stem = _name_stem($path) // return undef;
    my $sum  = Digest::BMW->new(224)->add($bytes)->digest;
    return b32($sum) eq $stem ? FALSE : TRUE;
}

sub _name_checked {
    my ( $state, $path, $bytes ) = @ARG;
    my $bad = _name_bad( $path, $bytes ) // return;
    $state->{'last'}{$path} = CORE::time();
    delete $state->{'bad'}{$path};
    $state->{'bad'}{$path} = TRUE if $bad;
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
    make_dirs( "$dir/$ARG", 0700 ) foreach qw| spool known holders pieces |;

    open( my $lock, '>>', "$dir/lock" )
        or refuse( 'backup lock : %s', $OS_ERROR );
    flock( $lock, LOCK_EX | LOCK_NB )
        or return { 'busy' => TRUE };

    my %report = map { $ARG => 0 }
        qw| sealed gone waiting growing too_large failed special delivered spool
        damaged repaired name_mismatch |;
    my $watch = _watch_read($cfg);
    my $names = _names_read("$dir/names");
    _start_over($cfg);
    _list_start($cfg);
    _seal_set( $cfg, $signer, $ARG, \%report, $names )
        foreach sort keys $cfg->{'set'}->%*;
    _deliver( $cfg, \%report, $watch );
    _name_slow( $cfg, $names );
    _name_finish( \%report, $watch, $names );
    _alarms( $cfg, \%report, $watch );
    _watch_write( $cfg, $watch );

    $report{'time'} = CORE::time();
    _replace( "$dir/status",
        join '', map {"$ARG = $report{$ARG}\n"} sort keys %report );
    return \%report;
}

sub _seal_set {
    my ( $cfg, $signer, $set, $report, $names ) = @ARG;
    my $known_path = "$cfg->{'dir'}/known/$set";
    my $known      = _known_read($known_path);
    my ( %found, $partial );
    foreach my $path ( $cfg->{'set'}{$set}->@* ) {
        my $whole
            = _files( $path, $cfg->{'skip'}{$set} // [], \%found, $report );
        $partial = TRUE if not $whole;
        my $looked = $whole && -e $path ? 'whole' : 'unseen';
        push $names->{$looked}->@*, $path;
    }
    my $grow = $cfg->{'grow'}{$set};
    my $last = 0;

    my $spool = sub {
        my ( $fields, $content ) = @ARG;
        my $now = int ntime_now();
        $last = $now > $last ? $now : $last + 1;    ## pieces stay in order ##
        my $ntime = sprintf qw| %017d |, $last;
        my ( $packed, $how ) = _pack( \$content );
        if ( defined $packed ) {
            $content = $packed;
            $fields  = { %{$fields}, 'pack' => $how };
        }
        my $piece = piece_seal(
            'set'             => $set,
            'ntime'           => int $ntime,
            'fields'          => $fields,
            'content'         => $content,
            'recovery_public' => $cfg->{'recovery_public'},
            'signer'          => $signer
        );
        make_dirs( "$cfg->{'dir'}/spool/$set", 0700 );
        my $name = sprintf '%s-%s.p7bk', $ntime, piece_id($piece);
        write_new_file( "$cfg->{'dir'}/spool/$set/$name", $piece );
        _listed( $cfg, $set, $name );
        return;
    };
    my @source
        = defined $cfg->{'source'} ? ( 'source' => $cfg->{'source'} ) : ();

    my $unsaved = 0;
    my $save    = sub {
        return if not $unsaved;
        _names_write($names);    ## first : a known file is not read again ##
        _known_write( $known_path, $known );
        $unsaved = 0;
        return;
    };
    my $wal = _side_files( \%found );
    foreach my $path ( sort keys %found ) {
        my $side  = $wal->{$path} ? '+' . _stamp( $wal->{$path}->@* ) : '';
        my $stamp = _stamp( $found{$path}->@* ) . $side;
        my $named
            = !defined($grow)
            && $found{$path}[7] <= SIZE_LIMIT
            && defined _name_stem($path) ? TRUE : FALSE;
        $names->{'seen'}{$path} = TRUE if $named;
        if ( $known->{$path} and $known->{$path}[0] eq $stamp ) {
            push $names->{'slow'}->@*, [ $path, $found{$path} ] if $named;
            next;
        }
        if ( $found{$path}[7] > SIZE_LIMIT ) {
            $report->{'too_large'}++;
            next;
        }
        ## a file that is written to all the time is never settled : in a ##
        ## growing set its whole lines are taken at intervals             ##
        my $had     = $known->{$path};
        my $changed = $found{$path}[10];
        $changed = $wal->{$path}[10]
            if $side and $wal->{$path}[10] > $changed;
        my $age     = Time::HiRes::time() - $changed;
        my $fresh   = $age >= 0 && $age < $cfg->{'settle'};
        my $growing = $fresh    && defined $grow;
        if ($growing) {
            if ( CORE::time() - ( $had && $had->[4] // 0 ) < $grow ) {
                $report->{'growing'}++;
                next;
            }
        } elsif ($fresh) {
            $report->{'waiting'}++;
            next;
        }
        my ( $bytes, $st, $database )
            = _read_settled( $path, $growing, "$cfg->{'dir'}/database.tmp" );
        if ( not defined $bytes ) {
            $report->{ -r $path ? 'waiting' : 'failed' }++;
            next;
        }
        if ($database) {
            delete $names->{'seen'}{$path};
        } elsif ($named) {
            _name_checked( $names, $path, $bytes->$* );
        }
        if ( $growing
            and index( $bytes->$*, "SQLite format 3\0" ) != 0 ) {
            my $end = rindex( $bytes->$*, "\n" ) + 1;
            if ( not $end ) { $report->{'growing'}++; next }
            substr( $bytes->$*, $end ) = '';
        }
        my $mode      = sprintf qw| %04o |, $st->[2] & 07777;
        my $sum       = bmw_b32( bmw384_bytes( $mode . $bytes->$* ) );
        my $size      = length $bytes->$*;
        my $stamp_now = $growing ? 'growing' : _stamp( $st->@* ) . $side;
        my @grown
            = defined $grow
            ? ( $size, bmw_b32( bmw384_bytes( $bytes->$* ) ), CORE::time() )
            : ();
        if ( not $had or $had->[1] ne $sum ) {
            ## only what was added, when all before it is unchanged ##
            my $from = 0;
            $from = $had->[2]
                if @grown
                and $had
                and defined $had->[3]
                and $had->[2] > 0
                and $had->[2] < $size
                and
                bmw_b32( bmw384_bytes( substr $bytes->$*, 0, $had->[2] ) ) eq
                $had->[3];
            my $at = $from;
            do {
                $spool->(
                    {   'kind' => $at ? 'range' : 'whole',
                        $at ? ( 'offset' => $at ) : (),
                        'path'  => $path,
                        'size'  => $size,    ## of the file, not the piece ##
                        'mode'  => $mode,
                        'mtime' => int $st->[9],
                        @source
                    },
                    substr( $bytes->$*, $at, FILE_LIMIT )
                );
                $at += FILE_LIMIT;
            } while ( $at < $size );
            $report->{'sealed'}++;
        }
        $known->{$path} = [ $stamp_now, $sum, @grown ];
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

## unchanged files, oldest first : a bounded look that never holds up news ##
sub _name_slow {
    my ( $cfg, $names ) = @ARG;
    my $now   = CORE::time();
    my $every = $cfg->{'name_every'} // NAME_EVERY;
    my $left  = $cfg->{'name_count'} // NAME_COUNT;
    my $until = Time::HiRes::time() + ( $cfg->{'name_time'} // NAME_TIME );
    my @due   = sort {
        ( $names->{'last'}{ $a->[0] } // 0 )
            <=> ( $names->{'last'}{ $b->[0] } // 0 )
            or $a->[0] cmp $b->[0]
        }
        grep { $now - ( $names->{'last'}{ $ARG->[0] } // 0 ) >= $every }
        $names->{'slow'}->@*;
    foreach my $candidate (@due) {
        last if $left <= 0 or Time::HiRes::time() > $until;
        $left--;
        my ( $path, $before ) = $candidate->@*;
        my ( $bytes, $st, $database )
            = _read_settled( $path, FALSE, "$cfg->{'dir'}/database.tmp" );
        next
            if not defined $bytes
            or _stamp( $st->@* ) ne _stamp( $before->@* );
        if ($database) {
            delete $names->{'seen'}{$path};
            delete $names->{$ARG}{$path} foreach qw| last bad |;
            next;
        }
        _name_checked( $names, $path, $bytes->$* );
    }
    return;
}

## a mismatch stays until the file is right, renamed or gone. below a      ##
## directory that was not read nothing is known to be gone, unless another ##
## directory of the set that holds it was read completely                  ##
sub _name_finish {
    my ( $report, $watch, $names ) = @ARG;
    my $below = sub {
        my ( $path, $roots ) = @ARG;
        return
            scalar grep { $path eq $ARG or index( $path, "$ARG/" ) == 0 }
            $roots->@*;
    };
    foreach my $path ( keys $names->{'last'}->%* ) {
        next
            if $names->{'seen'}{$path}
            or $below->( $path, $names->{'unseen'} )
            and not $below->( $path, $names->{'whole'} );
        delete $names->{$ARG}{$path} foreach qw| last bad |;
    }
    _names_write($names);
    my @bad = sort keys $names->{'bad'}->%*;
    $report->{'name_mismatch'} = scalar @bad;
    ## for a look only, shortened there ##
    delete $watch->{'name-mismatch'};
    _note_item( $watch, 'name-mismatch', b32($ARG) ) foreach @bad;
    return;
}

## a holder is 'filled' with a set once it has every older piece of it : ##
## from then on the spool brings it all that is new                      ##
sub _filled {
    my ( $cfg, $name, @add ) = @ARG;
    my $path = "$cfg->{'dir'}/holders/$name";
    my ( $id, @sets ) = split m|\s+|, read_file($path) // '';
    my %sets
        = ( $id // '' ) eq $cfg->{'holder'}{$name}{'id'}
        ? map { $ARG => TRUE } @sets
        : ();
    if ( my @new = grep { not $sets{$ARG} } @add ) {
        $sets{$ARG} = TRUE foreach @new;
        _replace( $path,
            join( ' ', $cfg->{'holder'}{$name}{'id'}, sort keys %sets )
                . "\n" );
    }
    return \%sets;
}

## what a holder confirmed while it is being filled : asked again in every ##
## pass, those questions alone would use up its time on a slow line        ##
sub _confirmed {
    my ( $cfg, $name ) = @ARG;
    my $path = "$cfg->{'dir'}/filling/$name";
    my ( $id, @have ) = split m|\n|, read_file($path) // '';
    return { map { $ARG => TRUE } @have }
        if ( $id // '' ) eq $cfg->{'holder'}{$name}{'id'};
    unlink $path;    ## none yet, or of another holder of that name ##
    return {};
}

sub _confirm {
    my ( $cfg, $name, $piece ) = @ARG;
    my $dir = "$cfg->{'dir'}/filling";
    mkdir $dir, 0700 if not -d $dir;
    my $new = -s "$dir/$name" ? FALSE : TRUE;
    open( my $fh, '>>', "$dir/$name" )
        or refuse( 'cannot write %s : %s', "$dir/$name", $OS_ERROR );
    print {$fh} "$cfg->{'holder'}{$name}{'id'}\n" if $new;
    print {$fh} "$piece\n";
    close $fh or refuse( 'cannot write %s : %s', "$dir/$name", $OS_ERROR );
    return;
}

sub _wants {
    my ( $cfg, $name, $set ) = @ARG;
    my $only = $cfg->{'holder'}{$name}{'sets'};
    return ( not $only or $only->{$set} ) ? TRUE : FALSE;
}

## no configured holder has the older pieces of a set : a new one, or all ##
## holders were lost. everything in it is sealed anew                     ##
sub _start_over {
    my $cfg = shift;
    my $dir = "$cfg->{'dir'}/holders";

    ## who was left out for a while missed pieces : it is filled again ##
    opendir( my $dh, $dir ) or refuse( 'cannot read %s', $dir );
    my @names = grep {m{\A$NAME_RE\z}} readdir $dh;
    closedir $dh;
    foreach my $name (@names) {
        if ( not $cfg->{'holder'}{$name} ) {
            unlink "$dir/$name", "$cfg->{'dir'}/filling/$name";
            next;
        }
        my @had = sort keys _filled( $cfg, $name )->%*;
        my @keep
            = grep { $cfg->{'set'}{$ARG} and _wants( $cfg, $name, $ARG ) }
            @had;
        _replace( "$dir/$name",
            join( ' ', $cfg->{'holder'}{$name}{'id'}, @keep ) . "\n" )
            if @keep != @had;
    }
    foreach my $set ( sort keys $cfg->{'set'}->%* ) {
        my @names = grep { _wants( $cfg, $ARG, $set ) }
            keys $cfg->{'holder'}->%*;
        next if grep { _filled( $cfg, $ARG )->{$set} } @names;
        unlink "$cfg->{'dir'}/known/$set";
        _filled( $cfg, $ARG, $set ) foreach @names;
    }
    return;
}

## what a holder still needs : [ directory, set, name ], from the spool     ##
## and, for a set it is not filled with, from a directory that is. also the ##
## sets it has afterwards, and whether a source is missing                  ##
sub _needs {
    my ( $cfg, $holder ) = @ARG;
    my $spool  = "$cfg->{'dir'}/spool";
    my $filled = _filled( $cfg, $holder );
    my ( @from, @sets, $missing );
    foreach my $set ( sort keys $cfg->{'set'}->%* ) {
        next if $filled->{$set} or not _wants( $cfg, $holder, $set );
        my $source;
        foreach my $other ( sort keys $cfg->{'holder'}->%* ) {
            next
                if $other eq $holder
                or not defined $cfg->{'holder'}{$other}{'path'}
                or not _filled( $cfg, $other )->{$set};
            my $link
                = eval { holder_open( $cfg->{'holder'}{$other} ) } // next;
            $source = $link->{'path'};
            last;
        }
        if ( not defined $source ) { $missing = TRUE; next }
        push @from, [ $source, $set ];
        push @sets, $set;
    }
    ## news first : a long fill must not hold them up ##
    my @needs;
    my $have = @from ? _confirmed( $cfg, $holder ) : {};
    foreach
        my $from ( ( map { [ $spool, $ARG ] } holder_sets($spool) ), @from ) {
        my ( $dir, $set ) = $from->@*;
        next if not _wants( $cfg, $holder, $set );
        push @needs, map { [ $dir, $set, $ARG ] }
            grep {
                    not -e "$spool/$set/$ARG.$holder"
                and not( $dir ne $spool and $have->{"$set/$ARG"} )
            } holder_pieces( $dir, $set );
    }
    return ( \@needs, \@sets, $missing );
}

sub _deliver {
    my ( $cfg, $report, $watch ) = @ARG;
    my $spool   = "$cfg->{'dir'}/spool";
    my %holders = $cfg->{'holder'}->%*;

    ## directories first : a slow line must not hold them up ##
    foreach my $name (
        sort {
            defined $holders{$a}{'ssh'} <=> defined $holders{$b}{'ssh'}
                or $a cmp $b
        } keys %holders
    ) {
        my ( $needs, $sets, $missing ) = _needs( $cfg, $name );
        my $well = defined $holders{$name}{'ssh'} ? 'up-to-date' : 'present';
        $report->{"holder.$name"} = $missing ? 'not-filled' : $well;
        ## another machine is asked only when there is something for it, or ##
        ## when its copies are to be looked at                              ##
        my $audit = CORE::time() - ( $watch->{"audit.$name"} // 0 )
            >= ( $cfg->{'audit_every'} // AUDIT_EVERY ) ? TRUE : FALSE;
        if (    defined $holders{$name}{'ssh'}
            and not $needs->@*
            and not $audit ) {
            _filled( $cfg, $name, $sets->@* );
            next;
        }
        my $link = eval { holder_open( $holders{$name} ) };
        if ( not $link ) {
            $report->{"holder.$name"} = $EVAL_ERROR ? 'failing' : 'away';
            _reason( $report, $name, $EVAL_ERROR ) if $EVAL_ERROR;
            next;
        }
        my $until
            = Time::HiRes::time() + ( $cfg->{'line_time'} // LINE_TIME );
        my $left = 0;
        my $done = eval {
            foreach my $need ( $needs->@* ) {
                if ( Time::HiRes::time() > $until ) { $left++; next }
                my ( $dir, $set, $piece ) = $need->@*;
                my $spooled = $dir eq $spool;
                if ( not $spooled and holder_have( $link, $set, $piece ) ) {
                    _confirm( $cfg, $name, "$set/$piece" );
                    next;
                }
                my $bytes = _intact( $cfg, $dir, $set, $piece );
                if ( not defined $bytes ) {    ## the others still go ##
                    $report->{'damaged'}++;
                    _note_item( $watch, 'no-copy', "$set/$piece" );
                    next;
                }
                holder_put( $link, $set, $piece, \$bytes );
                write_new_file( "$dir/$set/$piece.$name", '' ) if $spooled;
                _confirm( $cfg, $name, "$set/$piece" ) if not $spooled;
                $report->{'delivered'}++;
            }
            if ( not $left ) {
                _filled( $cfg, $name, $sets->@* );
                unlink "$cfg->{'dir'}/filling/$name";
            }
            _audit( $cfg, $name, $link, $report, $watch, $until )
                if $audit and not $left;
            TRUE;
        };
        my $error = $EVAL_ERROR;
        holder_close($link);
        $watch->{"contact.$name"} = CORE::time() if $done;
        if ( not $done ) {
            $report->{"holder.$name"} = 'failing';
            _reason( $report, $name, $error );
        } elsif ($left) {
            $report->{"holder.$name"} = "catching-up-$left";
        }
    }

    ## a piece leaves the spool when every holder that wants it has it ##
    foreach my $set ( holder_sets($spool) ) {
        foreach my $piece ( holder_pieces( $spool, $set ) ) {
            my $file = "$spool/$set/$piece";
            if (grep { _wants( $cfg, $ARG, $set ) and not -e "$file.$ARG" }
                keys %holders
            ) {
                $report->{'spool'}++;
                next;
            }
            unlink $file;
            unlink "$file.$ARG" foreach keys %holders;
        }
    }
    return;
}

## the piece as its name says, from another directory if this one is bad ##
##[ WATCHING THE BACKUP ]#####################################################

## every piece that was ever sealed, by name : what a holder should have ##
## cannot be learned from what it has                                    ##
sub _listed {
    my ( $cfg, $set, @names ) = @ARG;
    my $path = "$cfg->{'dir'}/pieces/$set";
    open( my $fh, '>>:raw', $path )
        or refuse( 'cannot write %s : %s', $path, $OS_ERROR );
    print {$fh} map {"$ARG\n"} @names
        or refuse( 'cannot write %s : %s', $path, $OS_ERROR );
    close $fh or refuse( 'cannot write %s : %s', $path, $OS_ERROR );
    return;
}

## the first time, or lost : what the directories at hand have. later only ##
## what a pass that was cut off had sealed, but not listed                 ##
sub _list_start {
    my $cfg = shift;
    foreach my $set ( sort keys $cfg->{'set'}->%* ) {
        my $list  = read_file("$cfg->{'dir'}/pieces/$set");
        my @names = holder_pieces( "$cfg->{'dir'}/spool", $set );
        next if defined $list and not @names;
        push @names, map { holder_pieces( $ARG, $set ) } _directories($cfg)
            if not defined $list;
        my %had = map { $ARG => TRUE } split m|\n|, $list // '';
        my %new = map { $ARG => TRUE } grep { not $had{$ARG} } @names;
        _listed( $cfg, $set, sort keys %new );
    }
    return;
}

sub _directories {
    my $cfg = shift;
    my @dirs;
    foreach my $name ( sort keys $cfg->{'holder'}->%* ) {
        next if not defined $cfg->{'holder'}{$name}{'path'};
        my $link = eval { holder_open( $cfg->{'holder'}{$name} ) } // next;
        push @dirs, $link->{'path'};
    }
    return @dirs;
}

## '<key> = <value>' : when each holder last answered, how far its copies ##
## were looked at, since when something is wrong. a file that cannot be   ##
## used is put aside and told about : the backup itself goes on           ##
sub _watch_read {
    my $cfg  = shift;
    my $path = "$cfg->{'dir'}/watch";
    my $now  = CORE::time();
    my %watch;
    if ( -e $path ) {
        my $text = read_file($path) // '';
        my $good = length $text ? TRUE : FALSE;
        foreach my $line ( split m|\n|, $text ) {
            my ( $key, $value ) = $line =~ m{\A(\S+) = (.*)\z};
            my $time
                = ( $key // '' ) =~ m{\A(?:contact|audit|since|pass|woke)};
            if ( not defined $key or $time and $value !~ m|\A\d{1,12}\z| ) {
                $good = FALSE;
                last;
            }
            ## the clock was set back ##
            $value = $now if $time and $value > $now;
            $watch{$key} = $value;
        }
        if ( not $good ) {
            %watch = ();
            rename $path, "$path.broken"
                or refuse( 'cannot put %s aside : %s', $path, $OS_ERROR );
        }
    }
    ## off or asleep : nobody could answer then ##
    $watch{'woke'} = $now
        if defined $watch{'pass'}
        and $now - $watch{'pass'} > PASS_GAP;
    $watch{'pass'} = $now;
    return \%watch;
}

sub _watch_write {
    my ( $cfg, $watch ) = @ARG;
    _replace( "$cfg->{'dir'}/watch",
        join '', map {"$ARG = $watch->{$ARG}\n"} sort keys $watch->%* );
    return;
}

sub _note_item {
    my ( $watch, $key, $item ) = @ARG;
    my %items = map { $ARG => TRUE } $item, split m|\s+|,
        $watch->{$key} // '';
    my @items = sort keys %items;
    $#items        = 88 if @items > 89;
    $watch->{$key} = join ' ', @items;
    return;
}

## some of the pieces a holder should have, in turn : the next ones after ##
## the last look, then those found damaged before. it works out their     ##
## checksum itself. a missing one is sent again                           ##
sub _audit {
    my ( $cfg, $name, $link, $report, $watch, $until ) = @ARG;
    my $filled = _filled( $cfg, $name );
    my %all;
    foreach my $set ( sort keys $cfg->{'set'}->%* ) {
        next if not $filled->{$set} or not _wants( $cfg, $name, $set );
        my $list = read_file("$cfg->{'dir'}/pieces/$set")
            // refuse( 'no list of the pieces in %s', $set );
        foreach my $piece ( split m|\n|, $list ) {
            ## the spool brings it ##
            next if -e "$cfg->{'dir'}/spool/$set/$piece";
            $all{"$set/$piece"} = TRUE;
        }
    }
    my @all    = sort keys %all;
    my $cursor = $watch->{"cursor.$name"} // '';
    my $count  = $cfg->{'audit_count'}    // AUDIT_COUNT;
    my @next   = grep { $ARG gt $cursor } @all;
    $#next = $count - 1 if @next > $count;

    my @known = grep { $all{$ARG} } split m|\s+|,
        $watch->{"damaged.$name"} // '';
    my %damaged = map { $ARG => TRUE } @known;
    my @dirs = grep { $ARG ne ( $link->{'path'} // '' ) } _directories($cfg);
    my ( %missing, %seen );
    foreach my $item ( @next, @known ) {
        ## what was known stays known, the rest waits for the next pass ##
        last if Time::HiRes::time() > $until;
        next if $seen{$item}++;
        my ( $set, $piece ) = split m|/|, $item;
        if ( holder_have( $link, $set, $piece ) ) {
            delete $damaged{$item};
        } else {
            $missing{$set}++;
            my $bytes
                = @dirs ? _intact( $cfg, $dirs[0], $set, $piece ) : undef;
            my $put = defined $bytes
                && eval { holder_put( $link, $set, $piece, \$bytes ); TRUE };
            ## only a copy that is there and differs is damage : no space ##
            ## or a broken line is a failing holder                       ##
            die $EVAL_ERROR
                if defined $bytes
                and not $put
                and $EVAL_ERROR !~ m|stored copy differs|;
            if ($put) {
                $report->{'repaired'}++;
                delete $damaged{$item};
            } else {
                $damaged{$item} = TRUE;
            }
        }
        $cursor = $item if $item gt $cursor;
    }
    $cursor = '' if not @next or @all and $cursor ge $all[-1];
    $watch->{"cursor.$name"} = $cursor;
    $watch->{"audit.$name"}  = CORE::time() if keys %seen or not @next;
    delete $watch->{"damaged.$name"};
    _note_item( $watch, "damaged.$name", $ARG ) foreach sort keys %damaged;

    ## more than a few are gone and a directory has them : the whole set is ##
    ## gone through again                                                   ##
    my @keep = grep { not @dirs or ( $missing{$ARG} // 0 ) <= 13 }
        sort keys $filled->%*;
    _replace( "$cfg->{'dir'}/holders/$name",
        join( ' ', $cfg->{'holder'}{$name}{'id'}, @keep ) . "\n" )
        if @keep < keys $filled->%*;
    return;
}

## pieces without an intact copy at hand : over only when one is seen, or ##
## when neither the spool nor a directory has anything left of it         ##
sub _no_copy {
    my ( $cfg, $watch ) = @ARG;
    my $spool = "$cfg->{'dir'}/spool";
    my @dirs  = ( $spool, _directories($cfg) );
    my @still;
    foreach my $item ( split m|\s+|, $watch->{'no-copy'} // '' ) {
        my ( $set, $piece ) = split m|/|, $item;
        next if not grep { -e "$ARG/$item" } @dirs;
        push @still, $item
            if not defined _intact( $cfg, $spool, $set, $piece );
    }
    delete $watch->{'no-copy'};
    $watch->{'no-copy'} = join ' ', @still if @still;
    return scalar @still;
}

## what is wrong for longer than it may be : alarm.<what> = <number> ##
sub _alarms {
    my ( $cfg, $report, $watch ) = @ARG;
    my $now   = CORE::time();
    my $hours = sub { return int( ( $now - shift ) / 3600 ) };
    my $awake = $now - ( $watch->{'woke'} // 0 ) >= AWAKE_AFTER;
    my %is    = (
        'not-readable'  => $report->{'failed'},
        'too-large'     => $report->{'too_large'},
        'name-mismatch' => $report->{'name_mismatch'},
        'no-copy'       => _no_copy( $cfg, $watch ),
        'not-filled'    => scalar grep { $ARG eq 'not-filled' }
            map { $report->{"holder.$ARG"} // '' }
            keys $cfg->{'holder'}->%*
    );
    foreach my $name ( keys $cfg->{'holder'}->%* ) {
        my $after = $cfg->{'holder'}{$name}{'alarm'} // ALARM_AFTER;
        my $since = $watch->{"contact.$name"} //= $now;
        ## 0 : often off, it catches up when it is back ##
        $report->{"alarm.holder.$name"} = $hours->($since)
            if $awake
            and $after
            and $hours->($since) >= $after;
        my @damaged = split m|\s+|, $watch->{"damaged.$name"} // '';
        $report->{"alarm.damaged.$name"} = scalar @damaged if @damaged;
    }
    foreach my $what ( sort keys %is ) {
        if ( not $is{$what} ) { delete $watch->{"since.$what"}; next }
        $watch->{"since.$what"} //= $now;
        $report->{"alarm.$what"} = $is{$what}
            if $awake
            and $hours->( $watch->{"since.$what"} ) >= FILES_AFTER;
    }
    my ($restored)
        = ( read_file("$cfg->{'dir'}/restored") // '' ) =~ m|\A(\d{1,12})$|m;
    $watch->{'since.first-pass'} //= $now;
    $restored //= $watch->{'since.first-pass'};
    $report->{'alarm.restore-test'} = int( $hours->($restored) / 24 )
        if $hours->($restored) >= RESTORE_AGE;
    $report->{'alarm.state-lost'} = 1 if -e "$cfg->{'dir'}/watch.broken";

    ## what belonged to a holder that is no longer in the config ##
    foreach my $key ( keys $watch->%* ) {
        delete $watch->{$key}
            if $key =~ m{\A(?:contact|audit|cursor|damaged)\.(.+)\z}
            and not $cfg->{'holder'}{$1};
    }
    return;
}

## a restore without any refusal, for the reminder of the next one ##
sub restore_done {
    my $dir = shift;
    return if not -d $dir;
    my $new = "$dir/restored.$PID";    ## two may end at the same time ##
    unlink $new;
    write_new_file( $new, CORE::time() . "\n" );
    rename $new, "$dir/restored"
        or refuse( 'cannot write %s : %s', "$dir/restored", $OS_ERROR );
    return;
}

sub _intact {
    my ( $cfg, $dir, $set, $piece ) = @ARG;
    foreach my $from ( $dir,
        grep {defined}
        map  { $cfg->{'holder'}{$ARG}{'path'} }
        sort keys $cfg->{'holder'}->%* ) {
        my $bytes = read_file("$from/$set/$piece") // next;
        return $bytes
            if index( $piece, '-' . piece_id($bytes) . '.' ) == 17;
    }
    return undef;
}

## kept short and plain : it ends up in a log line ##
sub _reason {
    my ( $report, $name, $error ) = @ARG;
    $error =~ s{\An7fs : |\s+\z}{}g;
    $error =~ s{[^\x21-\x7e]+}{-}g;
    $report->{"reason.$name"} = substr $error, 0, 89;
    return;
}

sub backup_status {
    my $cfg = shift;
    my %status
        = ( read_file("$cfg->{'dir'}/status") // '' ) =~ m{^(\S+) = (.*)$}mg;
    return \%status;
}

##[ RESTORE ]#################################################################

sub _restore_file {
    my ( $dir, $target, $opt, $set, @parts ) = @ARG;
    refuse('its beginning is missing') if $parts[0][1] ne 'whole';
    make_dirs( $target =~ s|/[^/]+\z||r, 0700 );
    my ( $fields, $last_length );
    foreach my $part (@parts) {
        my $record = piece_open(
            read_file("$dir/$part->[2]"),
            'set'     => $set,
            'secret'  => $opt->{'secret'},
            'signers' => $opt->{'signers'}
        );
        $fields = $record->{'fields'};
        my $bytes
            = $fields->{'pack'}
            ? _unpack( $record->{'content'}, $fields->{'pack'} )
            : $record->{'content'};
        $last_length = length $bytes;
        if ( $part->[1] eq 'whole' ) {
            write_new_file( $target, $bytes );
            next;
        }
        ## a range sent twice starts before the end : the later one counts ##
        refuse('a part is missing') if $fields->{'offset'} > -s $target;
        truncate $target, $fields->{'offset'}
            or refuse( 'cannot write : %s', $OS_ERROR );
        open( my $fh, '>>:raw', $target )
            or refuse( 'cannot write : %s', $OS_ERROR );
        print {$fh} $bytes or refuse( 'cannot write : %s', $OS_ERROR );
        close $fh          or refuse( 'cannot write : %s', $OS_ERROR );
    }
    ## a lost last part leaves no gap : only the size tells. pieces made  ##
    ## before 2026-12-17 carry none, there a full last part is suspicious ##
    refuse('its end is missing')
        if defined $fields->{'size'} and -s $target != $fields->{'size'};
    refuse('its end may be missing')
        if not defined $fields->{'size'} and $last_length == FILE_LIMIT;
    chmod oct( $fields->{'mode'} // '0600' ) & 0777, $target;
    utime $fields->{'mtime'}, $fields->{'mtime'}, $target
        if defined $fields->{'mtime'};
    return TRUE;
}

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
    foreach my $set ( holder_sets($from) ) {
        next if defined $opt{'set'} and $set ne $opt{'set'};
        foreach my $name ( holder_pieces( $from, $set ) ) {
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
            my $fields = $record->{'fields'};
            push $latest{$set}{ $fields->{'path'} }->@*,
                [ $record->{'ntime'}, $fields->{'kind'}, $name ];
        }
    }
    make_dirs( $to, 0700 );
    foreach my $set ( sort keys %latest ) {
        foreach my $path ( sort keys $latest{$set}->%* ) {
            ## from the last whole one on, its ranges in order ##
            my @parts;
            foreach my $part ( sort { $a->[0] <=> $b->[0] }
                $latest{$set}{$path}->@* ) {
                @parts = () if $part->[1] ne 'range';
                push @parts, $part;
            }
            if ( $parts[0][1] eq 'gone' ) { $report{'gone'}++; next }
            my $target = "$to/$set$path";
            my $done   = eval {
                _restore_file( "$from/$set", $target, \%opt, $set, @parts );
            };
            if ($done) { $report{'files'}++; next }
            my $error = $EVAL_ERROR;
            ## what is there may help, but never under the real name ##
            rename $target, "$target.incomplete" if -f $target;
            $report{'refused'}++;
            push $report{'why'}->@*,
                "$set, one file is not whole : "
                . ( $error =~ s{\An7fs : |\s+\z}{}gr );
        }
    }
    return \%report;
}

1;

#,,.,,.,.,,,.,..,,.,.,..,,,.,,...,..,,,,,,.,.,..,,...,..,,.,,,,..,,,.,,,,,,,,,
#5GWPVH3N3ILBOSRDAWD46KYAFRIMN6K7ERWZCHBM3UYMIY6KAMLJZUDYOSV4YRQD4WP3JWD42WYSI
#\\\|EHOC66LK7ZKJPISEPRWLO4VQCUGO7B3EJ6L4QMDCFODHHGDIJCN \ / AMOS7 \ YOURUM ::
#\[7]RUTBQTJOXH3YJG7P3QH3BKLZRZYBNGINCT6VQE5E4DGDXIPCXYBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
