## [:< ##

package AMOS7::Console::Resolve;    #########################################

## ntime-b32 as the correlation id : one stamp -> what the sources hold at
## that time. console notes [ any branch, archive included ], the console
## lines at that time and p7-log lines of the same ntime
## [ plain files and the xz containment streams ]. bounded reads only : one
## byte budget and one file cap across all sources, each hit reported. pure
## functions, no state between calls, no json : bin/todo, bin/console-search
## and v7-zenki share it.
##
## stamps are never compared as strings : the precision differs
## [ todo 10 characters, p7-log 15 ] and ascii order is not base32 order. they
## are decoded to ntime [ AMOS7::NTIME ], equal = the same decoded ntime.
##
## a result record : source [ note \ console \ p7-log ], file, position
## [ a branch, a byte position, an xz line number ], place, text, time
## [ ntime-b32 of the line, when it has one ]. places :
##   note          the note with that id
##   note-line     the visible note line in the console
##   log-text      a console line with the text of a matched p7-log line
##   nearest-note  around the nearest visible note line [ approximate ]
##   window        a console line around one of the above
##   exact         a p7-log line stamped with the same ntime
##   mention       a p7-log line near that time naming the stamp in its text
##   near          a p7-log line within the drift [ seconds ]

use v5.32.0;
use utf8;
use strict;
use warnings;
use English;

use Exporter;
use base qw| Exporter |;
use vars qw| @EXPORT_OK $VERSION |;

use constant TRUE  => 5;
use constant FALSE => 0;

our $VERSION = qw| AMOS7::Console::Resolve-VERSION.4ZGZFIQ |;

@EXPORT_OK = qw|
    resolve valid_stamp stamp_ntime render_record header_line
    paths_from_env
    |;

use Encode                qw| decode FB_DEFAULT |;
use Fcntl                 qw| SEEK_SET |;
use File::Spec::Functions qw| catfile |;

use AMOS7::NTIME             qw| b32_to_ntime ntime_to_unix |;
use AMOS7::Console::Search   ();
use AMOS7::Console::Notes    ();
use AMOS7::Console::TimeMaps ();

## defaults ##
our $NOTES_PATH   = qw| /var/protocol-7/v7-zenki/notes/console-notes |;
our $LOG_DIR      = qw| /var/log/protocol-7 |;
our $BUDGET_BYTES = 8 * 1024 * 1024;    ## all sources together ##
our $FILE_CAP     = 233;                ## files opened, all sources ##
our $DRIFT        = 1.3;                ## seconds around the stamp ##
our $PER_FILE     = 13;                 ## near lines kept per log file ##
our $WINDOW       = 3;                  ## console lines around a place ##
our $XZ_LEAD      = 233;    ## seconds an xz stream may predate its name ##
our $XZ_BYTES     = 4 * 1024 * 1024;    ## decompressed, per xz file ##
our $SCAN_BYTES   = 64 * 1024;          ## forward scan, per log file ##
our $PROBE_BYTES  = 4096;

## the plausible range of a reference : 2002-06-05 .. 2100 ##
my $UNIX_TOP = 4102444800;

##[ stamps ]##################################################################

## ntime-b32 -> decimal ntime, or undef ##
sub stamp_ntime {
    my $stamp = shift // return undef;
    return undef if $stamp !~ m|^[A-Z2-7]{4,26}$|;
    return b32_to_ntime($stamp);
}

## a reference : decodes, lands in a plausible time ##
sub valid_stamp {
    my $ntime = stamp_ntime(shift) // return FALSE;
    my $unix  = ntime_to_unix($ntime);
    return ( $unix > 1023228000 and $unix < $UNIX_TOP ) ? TRUE : FALSE;
}

## a p7-log line -> ( ntime, stamp, instance, level, text ) or () ##
sub _log_fields {
    my $line = shift // return ();
    return () if $line !~ m|^([A-Z2-7]{4,26}) (\d+) (\d+) (.*)\z|s;
    my ( $stamp, $instance, $level, $text ) = ( $1, $2, $3, $4 );
    my $ntime = b32_to_ntime($stamp) // return ();
    return ( $ntime, $stamp, $instance, $level, $text );
}

## source paths from the environment [ tests, other hosts ] : P7_NOTES_PATH ##
## P7_LOG_DIR P7_CONSOLE_DIR P7_CONSOLE_PATH                                ##
sub paths_from_env {
    my %path;
    my %env = (
        P7_NOTES_PATH   => qw| notes_path |,
        P7_LOG_DIR      => qw| log_dir |,
        P7_CONSOLE_DIR  => qw| console_dir |,
        P7_CONSOLE_PATH => qw| console_path |,
    );
    foreach my $name ( sort keys %env ) {
        $path{ $env{$name} } = $ENV{$name} if length( $ENV{$name} // '' );
    }
    return %path;
}

##[ resolve ]#################################################################

## opt : stamp, notes [ records ] or notes_path, console_path             ##
## [ undef = the newest console ], console_dir, log_dir, window, drift,   ##
## budget, files -> { stamp, ntime, unix, records, notices, bytes, files, ##
## budget_hit, file_cap_hit } or { error }                                ##
sub resolve {
    my %opt   = @ARG;
    my $stamp = $opt{'stamp'} // return { error => 'no stamp' };
    my $ntime = stamp_ntime($stamp)
        // return { error => "not an ntime-b32 : $stamp" };
    return { error => "not a plausible time : $stamp" }
        if not valid_stamp($stamp);

    my %run = (
        stamp   => $stamp,
        ntime   => $ntime,
        unix    => ntime_to_unix($ntime),
        records => [],
        notices => [],
        bytes   => 0,
        files   => 0,
        budget  => _count( $opt{'budget'}, $BUDGET_BYTES ),
        cap     => _count( $opt{'files'},  $FILE_CAP ),
        drift   => ( $opt{'drift'} // '' ) =~ m|^\d+(\.\d+)?$| ? $opt{'drift'}
        : $DRIFT,
        window => ( $opt{'window'} // '' ) =~ m|^\d+$| ? $opt{'window'}
        : $WINDOW,
    );

    my $note = _resolve_note( \%run, %opt );
    my @log  = _resolve_logs( \%run, %opt );
    _resolve_console( \%run, $note, \@log, %opt );
    push( @{ $run{'records'} }, @log );

    $run{'budget_hit'}   //= FALSE;
    $run{'file_cap_hit'} //= FALSE;
    delete @run{qw| budget cap drift window |};
    return \%run;
}

sub _count {
    my ( $value, $default ) = @ARG;
    return ( $value // '' ) =~ m|^\d+$| && $value > 0 ? $value : $default;
}

sub _notice { push( @{ $ARG[0]{'notices'} }, $ARG[1] ) }

## budget \ file cap : TRUE when there is room for one more read ##
sub _room {
    my $run = shift;
    if ( $run->{'bytes'} >= $run->{'budget'} ) {
        $run->{'budget_hit'} = TRUE;
        return FALSE;
    }
    return TRUE;
}

sub _open_file {
    my ( $run, $path, $layer ) = @ARG;
    if ( $run->{'files'} >= $run->{'cap'} ) {
        $run->{'file_cap_hit'} = TRUE;
        return undef;
    }
    open( my $fh, $layer // '<:raw', $path ) or return undef;
    $run->{'files'}++;
    return $fh;
}

##[ notes ]###################################################################

sub _resolve_note {
    my ( $run, %opt ) = @ARG;
    my $notes = $opt{'notes'};
    if ( ref $notes ne qw| ARRAY | ) {
        my $path = $opt{'notes_path'} // $NOTES_PATH;
        if ( not -e $path ) {
            _notice( $run, "notes : no store at $path" );
            return undef;
        }
        my $fh = _open_file( $run, $path, '<:encoding(UTF-8)' ) // do {
            _notice( $run,
                "notes : store not readable [ $path : $OS_ERROR ]" );
            return undef;
        };
        my $text = '';
        while ( my $line = <$fh> ) {
            last if not _room($run);
            $run->{'bytes'} += length $line;
            $text .= $line;
        }
        close($fh);
        $notes = AMOS7::Console::Notes::parse_store($text);
    }

    ## an exact id finds its note on any branch, archived too ##
    my $note = AMOS7::Console::Notes::find_note( $notes, $run->{'stamp'} );
    if ( not defined $note ) {
        ## the same ntime written with another precision ##
        foreach my $candidate ( @{$notes} ) {
            my $other = stamp_ntime( $candidate->{'id'} ) // next;
            next if $other ne $run->{'ntime'};
            $note = $candidate;
            last;
        }
    }
    return undef if not defined $note;

    my $text = sprintf( '%s : %s',
        $note->{'name'} // '-',
        length( $note->{'text'} // '' ) ? $note->{'text'} : '-' );
    $text .= sprintf(
        ' : closed %s %s%s',
        $note->{'closed'},
        $note->{'kind'} // '-',
        length( $note->{'resolution'} // '' )
        ? " : $note->{'resolution'}"
        : ''
    ) if defined $note->{'closed'};
    push(
        @{ $run->{'records'} },
        {   source   => qw| note |,
            file     => $note->{'console'} // '-',
            position => $note->{'branch'},
            place    => qw| note |,
            time     => $note->{'id'},
            text     => $text,
            note     => $note,
        }
    );
    return $note;
}

##[ console ]#################################################################

sub _resolve_console {
    my ( $run, $note, $log, %opt ) = @ARG;
    my $path = $opt{'console_path'};
    if ( not defined $path ) {
        my $dir = $opt{'console_dir'}
            // AMOS7::Console::Search::console_dir();
        my ($id) = AMOS7::Console::Search::console_ids($dir);
        if ( not defined $id ) {
            _notice( $run, 'console : no console file' );
            return;
        }
        $path = AMOS7::Console::Search::console_path( $id, $dir );
    }
    if ( not -r $path ) {
        _notice( $run, "console : not readable [ $path ]" );
        return;
    }
    my ($console_id) = $path =~ m|([A-Z2-7]{7})$|;
    $console_id //= $path;
    my $stamp = $run->{'stamp'};

    ## 1. the visible note line with that id                ##
    ## [ never the stored pos : ring trims move positions ] ##
    my $note_id = defined $note ? $note->{'id'} : $stamp;
    my $placed  = _console_window(
        $run, $path,
        $console_id,
        qw| note-line |,
        sub {
            my $record = shift;
            return FALSE if ( $record->{'zenka'} // '' ) ne qw| v7-zenki |;
            return $record->{'text'} =~ m|^note \S+ \Q$note_id\E\b|
                ? TRUE
                : FALSE;
        }
    );
    return if $placed;
    _notice(
        $run,
        "console : note $note_id not in console $console_id"
            . (
            ( $note->{'console'} // $console_id ) ne $console_id
            ? " [ its console $note->{'console'} is gone ]"
            : ' [ trimmed from the ring ]'
            )
    ) if defined $note;

    ## 2. the text of a matched p7-log line, found in the console ##
    foreach
        my $line ( grep { $ARG->{'place'} =~ m{^(exact|mention)$} } @{$log} )
    {
        my ( $host, $zenka )
            = ( $line->{'file'} // '' )
            =~ m|^([^.]+)\.(.+?)\.zenka\.log(?:\.containment\..*)?$|
            or next;
        ( my $text = $line->{'text'} // '' ) =~ s|^\. ||;
        $text =~ s|\s+\z||;
        next if not length $text;
        $placed = _console_window(
            $run, $path,
            $console_id,
            qw| log-text |,
            sub {
                my $record = shift;
                return FALSE if ( $record->{'zenka'} // '' ) ne $zenka;
                return FALSE if ( $record->{'host'}  // '' ) ne $host;
                ( my $have = $record->{'text'} ) =~ s|^\. ||;
                return $have eq $text ? TRUE : FALSE;
            }
        );
        return if $placed;
    }

    ## 3. the nearest visible note line [ its id is its time ] ##
    my $found = AMOS7::Console::Search::search(
        path   => $path,
        last   => 233,
        budget => _left($run),
        want   => sub {
            my $record = shift;
            return FALSE if ( $record->{'zenka'} // '' ) ne qw| v7-zenki |;
            return $record->{'text'} =~ m|^note \S+ [A-Z2-7]{4,26}\b|
                ? TRUE
                : FALSE;
        }
    );
    _charge( $run, $found );
    my ( $best, $best_gap, $before, $after );
    foreach my $record ( @{ $found->{'records'} // [] } ) {
        my ($id)  = $record->{'text'} =~ m|^note \S+ ([A-Z2-7]{4,26})|;
        my $other = stamp_ntime($id) // next;
        my $gap   = $other - $run->{'ntime'};
        $before = TRUE if $gap <= 0;
        $after  = TRUE if $gap >= 0;
        next if defined $best_gap and abs($gap) >= abs($best_gap);
        ( $best, $best_gap ) = ( $record, $gap );
    }
    if ( not defined $best ) {
        _notice( $run,
            "console : nothing places $stamp in console $console_id" );
        return;
    }
    my $seconds = sprintf( '%+.1f', $best_gap / 4200 );
    _notice(
        $run,
        sprintf(
            'console : approximate, nearest note line %s s%s',
            $seconds,
            $before && $after ? '' : ' [ not bracketed : outside the notes ]'
        )
    );
    my $pos = $best->{'pos'};
    _console_window(
        $run, $path, $console_id,
        qw| nearest-note |,
        sub { $ARG[0]{'pos'} == $pos ? TRUE : FALSE }
    );
    return;
}

sub _left {
    my $run  = shift;
    my $left = $run->{'budget'} - $run->{'bytes'};
    return $left > 0 ? $left : 1;
}

sub _charge {
    my ( $run, $result ) = @ARG;
    $run->{'bytes'} += $result->{'bytes'} // 0;
    $run->{'budget_hit'} = TRUE if $result->{'budget_hit'};
    return;
}

## a placed console line + its window -> records, TRUE when placed ##
sub _console_window {
    my ( $run, $path, $console_id, $place, $want ) = @ARG;
    return FALSE if not _room($run);
    if ( $run->{'files'} >= $run->{'cap'} ) {
        $run->{'file_cap_hit'} = TRUE;
        return FALSE;
    }
    $run->{'files'}++;
    my $found = AMOS7::Console::Search::search(
        path   => $path,
        want   => $want,
        last   => 1,
        window => $run->{'window'},
        budget => _left($run),
    );
    _charge( $run, $found );
    if ( defined $found->{'error'} ) {
        _notice( $run, "console : $found->{'error'}" );
        return FALSE;
    }
    return FALSE if not $found->{'matches'};
    foreach my $record ( @{ $found->{'records'} } ) {
        push(
            @{ $run->{'records'} },
            {   %{$record},
                source   => qw| console |,
                file     => $console_id,
                position => $record->{'pos'},
                place    => $record->{'context'} ? qw| window | : $place,
            }
        );
    }
    return TRUE;
}

##[ p7-log ]##################################################################

## p7-log lines : '<ntime-b32> <instance> <level> <text>'                 ##
## [ p7-log.add_line, p7-log.containment ], files                         ##
## <host>.<zenka>.<kind>.log, containment streams <log>.containment.<unix ##
## open time>.<pid>.<n>.xz                                                ##
sub _resolve_logs {
    my ( $run, %opt ) = @ARG;
    my $dir = $opt{'log_dir'} // $LOG_DIR;
    opendir( my $dh, $dir ) or do {
        _notice( $run, "p7-log : $dir not readable [ $OS_ERROR ]" );
        return ();
    };
    my @names = sort grep { not m|^\.| } readdir($dh);
    closedir($dh);

    my $low  = $run->{'unix'} - $run->{'drift'};
    my $high = $run->{'unix'} + $run->{'drift'};
    my @out;
    foreach my $name (@names) {
        my $path  = catfile( $dir, $name );
        my $mtime = ( CORE::stat($path) )[9] // next;
        next if not -f _;
        next if $mtime < $low;    ## ended before the stamp ##
        if ( $name =~ m|\.log$| ) {
            push( @out,
                _scan_log( $run, $path, $name, $opt{'time_map'} // TRUE ) );
        } elsif ( $name =~ m|\.containment\.(\d+)\.\d+\.\d+\.xz$| ) {
            next if $1 - $XZ_LEAD > $high;
            push( @out,
                _scan_xz( $run, $path, $name, $opt{'time_map'} // TRUE ) );
        }
        last if $run->{'budget_hit'} or $run->{'file_cap_hit'};
    }
    my %rank = ( exact => 0, mention => 1, near => 2 );
    return sort {
               $rank{ $a->{'place'} } <=> $rank{ $b->{'place'} }
            or $a->{'gap'} <=> $b->{'gap'}
            or $a->{'file'} cmp $b->{'file'}
            or $a->{'position'} <=> $b->{'position'}
    } @out;
}

## a log line within the drift -> a record, or undef ##
sub _log_record {
    my ( $run, $line, $name, $position ) = @ARG;
    my ( $ntime, $stamp, $instance, $level, $text ) = _log_fields($line);
    return undef if not defined $ntime;
    my $gap = abs( $ntime - $run->{'ntime'} ) / 4200;
    return undef if $gap > $run->{'drift'};
    my $place
        = $ntime eq $run->{'ntime'}            ? qw| exact |
        : index( $text, $run->{'stamp'} ) >= 0 ? qw| mention |
        :                                        qw| near |;
    $text =~ s|\s+\z||;
    return {
        source   => qw| p7-log |,
        file     => $name,
        position => $position,
        place    => $place,
        time     => $stamp,
        instance => $instance,
        level    => $level,
        text     => $text,
        gap      => $gap,
    };
}

## keep exact \ mention lines, the nearest PER_FILE others ##
sub _keep {
    my @records = @ARG;
    my @strong  = grep { $ARG->{'place'} ne qw| near | } @records;
    my @near    = sort { $a->{'gap'} <=> $b->{'gap'} }
        grep { $ARG->{'place'} eq qw| near | } @records;
    splice( @near, $PER_FILE ) if @near > $PER_FILE;
    return ( @strong, @near );
}

## the first stamped line at or after a byte offset -> ( pos, ntime ) ##
sub _probe {
    my ( $run, $fh, $offset, $size ) = @ARG;
    my $pos = $offset;
    while ( $pos < $size and _room($run) ) {
        sysseek( $fh, $pos, SEEK_SET ) or return ();
        my $block = '';
        my $got   = sysread( $fh, $block, $PROBE_BYTES ) // return ();
        return () if not $got;
        $run->{'bytes'} += $got;
        my $at = $pos;
        if ( $pos > 0 ) {    ## drop the cut line ##
            my $nl = index( $block, "\n" );
            if ( $nl < 0 ) { $pos += $got; next }
            $at += $nl + 1;
            substr( $block, 0, $nl + 1, '' );
        }
        foreach my $line ( split( m|\n|, $block, -1 ) ) {
            last if $at + length($line) >= $pos + $got;   ## cut at the end ##
            my ($ntime) = _log_fields($line);
            return ( $at, $ntime ) if defined $ntime;
            $at += length($line) + 1;
        }
        $pos    = $at > $pos ? $at - 1 : $pos + $got;
        $offset = 0;
    }
    return ();
}

## a reader-side build reads the whole log : only when its map can be     ##
## cached [ the next call reuses it ] and the log fits in half of what is ##
## left -- otherwise bisection is the cheaper path [ live 2026-12-30 :    ##
## unwritable log dirs rebuilt every call and spent the whole budget ]    ##
sub _map_build_pays {
    my ( $run, $path, $map_path ) = @ARG;
    my $size = -s $path // return 0;
    ( my $dir = $map_path ) =~ s{/[^/]*\z}{};
    return 0 if not -w ( length $dir ? $dir : q{.} );
    return $size <= _left($run) / 2 ? 1 : 0;
}

## read and validate a map, or build one for an old plain log ##
sub _time_map {
    my ( $run, $path, $source_fh, $build, $plain ) = @ARG;
    my $map_path = AMOS7::Console::TimeMaps::map_path($path);
    my $map;
    if ( -e $map_path ) {
        my $map_fh = _open_file( $run, $map_path ) // return undef;
        my $text   = '';
        while ( _room($run) ) {
            my $block = '';
            my $got   = sysread( $map_fh, $block, 65536 ) // last;
            last if not $got;
            $text .= $block;
            $run->{'bytes'} += $got;
        }
        close($map_fh);
        $map = AMOS7::Console::TimeMaps::parse_map($text);
        return undef if defined $map->{'error'};
    } elsif ( $build and _map_build_pays( $run, $path, $map_path ) ) {
        $map = AMOS7::Console::TimeMaps::build_map(
            $path,
            fh     => $source_fh,
            budget => _left($run),
        );
        $run->{'bytes'} += $map->{'bytes'} // 0;
        return undef if defined $map->{'error'};
    } else {
        return undef;
    }
    if ( defined $source_fh ) {
        return undef
            if
            not AMOS7::Console::TimeMaps::validate_source( $map, $source_fh,
            $plain );
        return $map;
    }
    my @stat = CORE::stat($path);
    return undef
        if not @stat
        or $map->{'source_dev'} != $stat[0]
        or $map->{'source_ino'} != $stat[1];
    return $map;
}

## the last checkpoint before low, and the next one as a scan bound ##
sub _time_map_start {
    my ( $run, $path, $fh, $low, $plain ) = @ARG;
    my $map     = _time_map( $run, $path, $fh, $plain, $plain ) // return ();
    my $entries = $map->{'entries'};
    my $entry   = $entries->[0];
    my $next;
    foreach my $index ( 1 .. $#{$entries} ) {
        last if $entries->[$index]{'ntime'} > $low;
        $entry = $entries->[$index];
    }
    my ($entry_index)
        = grep { $entries->[$ARG] eq $entry } 0 .. $#{$entries};
    $next = $entries->[ $entry_index + 1 ]
        if $entry_index < $#{$entries};
    sysseek( $fh, $entry->{'offset'}, SEEK_SET ) or return ();
    my $block = '';
    my $got   = sysread( $fh, $block, 128 ) // return ();
    return () if not $got;
    $run->{'bytes'} += $got;
    my ($ntime) = _log_fields($block);
    return () if not defined $ntime or $ntime != $entry->{'ntime'};
    return (
        $entry->{'offset'},
        $entries->[0]{'ntime'},
        $next ? $next->{'offset'} - $entry->{'offset'} : 0
    );
}

## a plain log file : map seek or bisection, then a bounded forward scan ##
sub _scan_log {
    my ( $run, $path, $name, $use_map ) = @ARG;
    return () if not _room($run);
    my $fh   = _open_file( $run, $path ) // return ();
    my $size = ( CORE::stat($fh) )[7]    // 0;
    my $low  = $run->{'ntime'} - $run->{'drift'} * 4200;
    my $high = $run->{'ntime'} + $run->{'drift'} * 4200;
    my ( $lo, $hi, $map_span ) = ( 0, $size, 0 );

    my ( $map_pos, $map_first, $next_span )
        = $use_map
        ? _time_map_start( $run, $path, $fh, $low, TRUE )
        : ();
    if ( defined $map_pos ) {
        if ( $map_first > $high ) {
            close($fh);
            return ();
        }
        ( $lo, $map_span ) = ( $map_pos, $next_span );
    } else {
        my ( $first_pos, $first ) = _probe( $run, $fh, 0, $size );
        if ( not defined $first or $first > $high ) {
            close($fh);
            return ();
        }

        ## the last offset whose next stamped line is still before low ##
        while ( $hi - $lo > $PROBE_BYTES and _room($run) ) {
            my $mid = int( ( $lo + $hi ) / 2 );
            my ( undef, $ntime ) = _probe( $run, $fh, $mid, $size );
            if   ( defined $ntime and $ntime < $low ) { $lo = $mid }
            else                                      { $hi = $mid }
        }
    }

    ## forward scan [ order is near monotonic : stop well past high ] ##
    my @records;
    my $pos      = $lo;
    my $carry    = '';
    my $start    = $lo;
    my $spent    = 0;
    my $past     = 0;
    my $scan_cap = $SCAN_BYTES > $map_span ? $SCAN_BYTES : $map_span;
    sysseek( $fh, $pos, SEEK_SET );
SCAN: while ( $spent < $scan_cap and _room($run) ) {
        my $block = '';
        my $got   = sysread( $fh, $block, $PROBE_BYTES ) // last;
        last if not $got;
        $run->{'bytes'} += $got;
        $spent += $got;
        my @lines = split( m|\n|, $carry . $block, -1 );
        $carry = pop(@lines);
        foreach my $line (@lines) {
            my $at = $start;
            $start += length($line) + 1;
            ## a cut first line does not decode : skipped below ##
            my $record
                = _log_record( $run, decode( 'UTF-8', $line, FB_DEFAULT ),
                $name, $at );
            if ( defined $record ) {
                push( @records, $record );
                next;
            }
            my ($ntime) = _log_fields($line);
            next      if not defined $ntime or $ntime <= $high;
            last SCAN if ++$past > 34;    ## past high for a while ##
        }
    }
    close($fh);
    return _keep(@records);
}

## an xz containment stream : map skip or capped decompressed streaming ##
sub _scan_xz {
    my ( $run, $path, $name, $use_map ) = @ARG;
    return () if not _room($run);
    state $loaded = eval { require IO::Uncompress::UnXz; TRUE } // FALSE;
    if ( not $loaded ) {
        state $told = 0;
        _notice( $run, 'p7-log : IO::Uncompress::UnXz missing, xz skipped' )
            if not $told++;
        return ();
    }
    my $high = $run->{'ntime'} + $run->{'drift'} * 4200;
    if ($use_map) {
        my $map = _time_map( $run, $path, undef, FALSE, FALSE );
        return ()
            if defined $map
            and $map->{'entries'}[0]{'ntime'} > $high + 4200 * 13;
    }
    if ( $run->{'files'} >= $run->{'cap'} ) {
        $run->{'file_cap_hit'} = TRUE;
        return ();
    }
    my $xz = IO::Uncompress::UnXz->new( $path, 'Strict' => 0 ) // do {
        _notice( $run, "p7-log : $name not readable" );
        return ();
    };
    $run->{'files'}++;
    my ( @records, $number, $spent );
    while ( defined( my $line = eval { $xz->getline } ) ) {
        $number++;
        $spent += length $line;
        $run->{'bytes'} += length $line;
        if ( $spent > $XZ_BYTES or not _room($run) ) {
            _notice( $run, "p7-log : $name read in part" );
            last;
        }
        $line =~ s|\n\z||;
        my $record = _log_record( $run, decode( 'UTF-8', $line, FB_DEFAULT ),
            $name, $number );
        if ( defined $record ) {
            push( @records, $record );
            next;
        }
        my ($ntime) = _log_fields($line);
        last if defined $ntime and $ntime > $high + 4200 * 13;
    }
    eval { $xz->close };
    return _keep(@records);
}

##[ faces ]###################################################################

## one plain line : ': <source> <file> : <position> : <place> : <text>' ##
sub render_record {
    my $record = shift;
    my @fields = (
        join( ' ', $record->{'source'}, $record->{'file'} // '-' ),
        $record->{'position'} // '-',
        $record->{'place'},
    );
    push( @fields, $record->{'time'} )
        if defined $record->{'time'} and $record->{'source'} ne qw| note |;
    if ( $record->{'source'} eq qw| console | ) {
        push( @fields,
            defined $record->{'zenka'}
            ? join( '.', $record->{'host'}, $record->{'zenka'} )
            : '-' );
    }
    my $text = $record->{'text'} // '';
    $text =~ s|[\x00-\x1f\x7f]| |g;
    return ': ' . join( ' : ', @fields, $text );
}

## fixed-shape header : stamp, local time, counts, then signal only ##
sub header_line {
    my ( $result, %opt ) = @ARG;
    my $label = $opt{'label'} // qw| resolve |;
    return sprintf( ': %s : %s', $label, $result->{'error'} )
        if defined $result->{'error'};
    my %count;
    $count{ $ARG->{'source'} }++ foreach @{ $result->{'records'} };
    my @time = localtime( int $result->{'unix'} );
    my $line = sprintf(
        ': %s : %s : %04d-%02d-%02d %02d:%02d:%02d : %s',
        $label,
        $result->{'stamp'},
        $time[5] + 1900,
        $time[4] + 1,
        @time[ 3, 2, 1, 0 ],
        join( ' ',
            map { sprintf( '%s %d', $ARG, $count{$ARG} // 0 ) }
                qw| note console p7-log | )
    );
    $line .= ' [ budget reached ]'   if $result->{'budget_hit'};
    $line .= ' [ file cap reached ]' if $result->{'file_cap_hit'};
    return $line;
}

1;

#,,,.,...,,.,,..,,,..,,,.,.,,,.,,,...,,..,,.,,..,,...,...,.,,,...,,.,,...,.,,,
#ZSB2YQKNJLBK377AC7QHD44S4R2DFIWREDIMWVY4ADXMW4P7RNO3IJ7QMQOFV4NRGXNDC3BZTWVO4
#\\\|S7KKXJOWSLNHT67H5D5HR7Q3URZQHYDEVYUYVQIIC6NZN2CO3C2 \ / AMOS7 \ YOURUM ::
#\[7]6TEID7PR6YLBGMWEQT5V3LYHKQ6XFYTNLQMYZ3RUSS2JZHO276BI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
