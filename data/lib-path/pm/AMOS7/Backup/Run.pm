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

our $VERSION = qw| AMOS7::Backup::Run-VERSION.TF43VFA |;

@EXPORT_OK = qw| config_read base_key_signer backup_pass backup_status
    restore_pieces |;

use Fcntl       qw| :flock O_RDONLY O_NOFOLLOW O_NONBLOCK S_ISREG S_ISDIR |;
use Time::HiRes ();
use AMOS7::N7FS qw| b32 unb32 refuse read_file write_new_file
    make_dirs sync_dir ntime_now |;
use AMOS7::N7FS::Sign     qw| seed_signer |;
use AMOS7::N7FS::Sum      qw| bmw384_bytes bmw_b32 |;
use AMOS7::Backup::Piece  qw| piece_seal piece_open piece_id |;
use AMOS7::Backup::Holder qw| holder_open holder_have holder_put holder_close
    holder_pieces holder_sets |;

use constant FILE_LIMIT => 64 * 1024 * 1024;

my $NAME_RE = qr{[a-z][a-z0-9-]{0,31}};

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
    my %only;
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
    make_dirs( "$dir/$ARG", 0700 ) foreach qw| spool known holders |;

    open( my $lock, '>>', "$dir/lock" )
        or refuse( 'backup lock : %s', $OS_ERROR );
    flock( $lock, LOCK_EX | LOCK_NB )
        or return { 'busy' => TRUE };

    my %report = map { $ARG => 0 }
        qw| sealed gone waiting too_large failed special delivered spool
        damaged |;
    _start_over($cfg);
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

## a holder is 'filled' once it has every older piece : from then on the ##
## spool brings it all that is new                                       ##
sub _filled {
    my ( $cfg, $name, $set ) = @ARG;
    my $path = "$cfg->{'dir'}/holders/$name";
    my $id   = $cfg->{'holder'}{$name}{'id'};
    my $sets = join ' ', sort grep { _wants( $cfg, $name, $ARG ) }
        keys $cfg->{'set'}->%*;
    _replace( $path, "$id $sets\n" ) if $set;
    return ( read_file($path) // '' ) eq "$id $sets\n";
}

sub _wants {
    my ( $cfg, $name, $set ) = @ARG;
    my $only = $cfg->{'holder'}{$name}{'sets'};
    return ( not $only or $only->{$set} ) ? TRUE : FALSE;
}

## no configured holder has the older pieces : everything is sealed anew ##
sub _start_over {
    my $cfg   = shift;
    my @names = keys $cfg->{'holder'}->%*;
    return if grep { _filled( $cfg, $ARG ) } @names;
    unlink "$cfg->{'dir'}/known/$ARG" foreach keys $cfg->{'set'}->%*;
    _filled( $cfg, $ARG, TRUE ) foreach @names;
    return;
}

## what a holder still needs : [ directory, set, name ], from the spool ##
## and, while it is not filled, from a directory that is                ##
sub _needs {
    my ( $cfg, $holder ) = @ARG;
    my $spool = "$cfg->{'dir'}/spool";
    my @needs;
    my $source;
    if ( not _filled( $cfg, $holder ) ) {
        foreach my $other ( sort keys $cfg->{'holder'}->%* ) {
            next if $other eq $holder or not _filled( $cfg, $other );
            my $link = eval { holder_open( $cfg->{'holder'}{$other} ) }
                if defined $cfg->{'holder'}{$other}{'path'};
            next if not $link;
            $source = $link->{'path'};
            last if not $cfg->{'holder'}{$other}{'sets'};
        }
        return ( undef, 'not-filled' ) if not defined $source;
    }
    foreach my $dir ( grep {defined} $source, $spool ) {
        foreach my $set ( holder_sets($dir) ) {
            next if not _wants( $cfg, $holder, $set );
            push @needs, map { [ $dir, $set, $ARG ] }
                grep { not -e "$spool/$set/$ARG.$holder" }
                holder_pieces( $dir, $set );
        }
    }
    return ( \@needs, 'present' );
}

sub _deliver {
    my ( $cfg, $report ) = @ARG;
    my $spool   = "$cfg->{'dir'}/spool";
    my %holders = $cfg->{'holder'}->%*;

    ## directories first : a slow line must not hold them up ##
    foreach my $name (
        sort {
            defined $holders{$a}{'ssh'} <=> defined $holders{$b}{'ssh'}
                or $a cmp $b
        } keys %holders
    ) {
        my ( $needs, $state ) = _needs( $cfg, $name );
        $report->{"holder.$name"} = $state;
        next if not defined $needs;
        ## another machine is asked only when there is something for it ##
        if ( defined $holders{$name}{'ssh'} and not $needs->@* ) {
            $report->{"holder.$name"} = 'up-to-date';
            _filled( $cfg, $name, TRUE ) if not _filled( $cfg, $name );
            next;
        }
        my $link = eval { holder_open( $holders{$name} ) };
        if ( not $link ) {
            $report->{"holder.$name"} = $EVAL_ERROR ? 'failing' : 'away';
            _reason( $report, $name, $EVAL_ERROR ) if $EVAL_ERROR;
            next;
        }
        my $done = eval {
            foreach my $need ( $needs->@* ) {
                my ( $dir, $set, $piece ) = $need->@*;
                my $spooled = $dir eq $spool;
                next
                    if not $spooled
                    and holder_have( $link, $set, $piece );
                my $bytes = _intact( $cfg, $dir, $set, $piece );
                if ( not defined $bytes ) {    ## the others still go ##
                    $report->{'damaged'}++;
                    next;
                }
                holder_put( $link, $set, $piece, \$bytes );
                write_new_file( "$dir/$set/$piece.$name", '' ) if $spooled;
                $report->{'delivered'}++;
            }
            _filled( $cfg, $name, TRUE );
        };
        my $error = $EVAL_ERROR;
        holder_close($link);
        if ( not $done ) {
            $report->{"holder.$name"} = 'failing';
            _reason( $report, $name, $error );
        } elsif ( defined $holders{$name}{'ssh'} ) {
            $report->{"holder.$name"} = 'up-to-date';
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

#,,,,,..,,..,,,,,,,,,,.,.,..,,.,.,,,,,.,.,.,,,..,,...,..,,.,.,.,.,,,,,..,,,..,
#CY5OEKWD3ZTXEPRUNRX5AIPBK53DJLQABZWZ5EXDRKPMQZIDPJOUTNF2RABGDW4ZHMSNCEKQBMGL4
#\\\|5BDN4P5KLDO26JRSSSMMCNTS4DXIS6PZKNRZONQBV6FI3R7F3ZY \ / AMOS7 \ YOURUM ::
#\[7]UZMMUR57J6C6KPHR4476AAHOF33754VPSI6ONYN7RQOMDJMQOWBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
