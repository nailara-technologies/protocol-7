## [:< ##

package AMOS7::Console::TimeMaps;    ########################################

## sparse ntime-b32 checkpoints for plain p7-log files and xz streams. the
## native map has source identity, prefix segments and line-start offsets.
## writers keep their state in the caller, readers can rebuild old logs.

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

our $VERSION = qw| AMOS7::Console::TimeMaps-VERSION.W74OIPQ |;

@EXPORT_OK = qw|
    map_path parse_map read_map validate_source writer_state append_entry
    build_map
    |;

use Fcntl                 qw| SEEK_SET |;
use File::Basename        qw| basename dirname |;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempfile |;

use AMOS7::NTIME qw| b32_to_ntime |;

our $SECONDS = 1;
our $BYTES   = 64 * 1024;

sub map_path { return shift . qw| .time-map | }

sub _parts {
    my $stamp = shift // return ();
    return () if $stamp !~ m|^[A-Z2-7]{4,26}$|;
    my $ntime = b32_to_ntime($stamp) // return ();
    my $cut   = length($stamp) > 4 ? length($stamp) - 4 : 1;
    return ( substr( $stamp, 0, $cut ), substr( $stamp, $cut ), $ntime );
}

## incomplete final lines are ignored, complete malformed lines are not ##
sub parse_map {
    my $text  = shift // '';
    my @lines = split( m|\n|, $text, -1 );
    pop @lines;    ## the empty end or an incomplete append ##
    my ( $prefix, $dev, $ino );
    my @entries;
    foreach my $line (@lines) {
        if ( $line =~ m|^source (\d+) (\d+)$| ) {
            return { error => 'duplicate source' }     if defined $dev;
            return { error => 'source after entries' } if @entries;
            ( $dev, $ino ) = ( $1, $2 );
            next;
        }
        if ( $line =~ m|^prefix ([A-Z2-7]+)$| ) {
            $prefix = $1;
            next;
        }
        return { error => 'entry before prefix' }
            if not defined $prefix;
        return { error => "bad map line : $line" }
            if $line !~ m|^([A-Z2-7]+) (\d+) ([\d-]+)$|;
        my ( $tail, $offset, $number ) = ( $1, $2, $3 );
        return { error => "bad map line : $line" }
            if $number ne qw| - | and $number !~ m|^\d+$|;
        my $stamp = $prefix . $tail;
        my ( undef, undef, $ntime ) = _parts($stamp);
        return { error => "bad stamp : $stamp" } if not defined $ntime;
        return { error => 'line numbers go backwards' }
            if @entries
            and $number ne qw| - |
            and $entries[-1]{'line'} ne qw| - |
            and $number <= $entries[-1]{'line'};
        return { error => 'offsets go backwards' }
            if @entries and $offset <= $entries[-1]{'offset'};
        push(
            @entries,
            {   stamp  => $stamp,
                ntime  => $ntime,
                offset => $offset,
                line   => $number,
            }
        );
    }
    return { error => 'no source' }  if not defined $dev;
    return { error => 'no entries' } if not @entries;
    return { error => 'no prefix' }  if not defined $prefix;
    return {
        source_dev => $dev,
        source_ino => $ino,
        prefix     => $prefix,
        entries    => \@entries,
    };
}

sub validate_source {
    my ( $map, $fh, $check_offsets ) = @ARG;
    $check_offsets //= TRUE;
    return FALSE if ref $map ne qw| HASH | or defined $map->{'error'};
    my @stat = CORE::stat($fh);
    return FALSE if not @stat;
    return FALSE
        if $map->{'source_dev'} != $stat[0]
        or $map->{'source_ino'} != $stat[1];
    if ($check_offsets) {
        foreach my $entry ( @{ $map->{'entries'} // [] } ) {
            return FALSE if $entry->{'offset'} >= $stat[7];
        }
    }
    return TRUE;
}

sub read_map {
    my ( $source_path, %opt ) = @ARG;
    return { error => 'no source path' } if not defined $source_path;
    my $map_path = map_path($source_path);
    open( my $map_fh, '<:raw', $map_path )
        or return { error => 'not readable' };
    my $text = do { local $RS = undef; <$map_fh> };
    close($map_fh);
    my $map = parse_map($text);
    return $map if defined $map->{'error'};
    open( my $source_fh, '<:raw', $source_path )
        or return { error => 'source not readable' };
    my $valid = validate_source( $map, $source_fh, $opt{'check_offsets'} );
    close($source_fh);
    return { error => 'stale source' } if not $valid;
    return $map;
}

## new logs count from line 1. existing logs start at the current end with ##
## an unknown line number, avoiding any legacy-file read.                  ##
sub writer_state {
    my ( $source_path, %opt ) = @ARG;
    my @stat = CORE::stat($source_path);
    return undef if not @stat;
    if ( not -e map_path($source_path) ) {
        return {
            source_dev => $stat[0],
            source_ino => $stat[1],
            map_exists => FALSE,
            next_line  => $opt{'new'} || $stat[7] == 0 ? 1 : undef,
        };
    }
    my $map = read_map($source_path);
    return undef if defined $map->{'error'};
    my $last = $map->{'entries'}[-1];
    open( my $fh, '<:raw', $source_path )       or return undef;
    sysseek( $fh, $last->{'offset'}, SEEK_SET ) or return undef;
    my $line = <$fh>;
    close($fh), return undef if not defined $line;
    my ($stamp) = $line =~ m|^([A-Z2-7]{4,26}) |;
    my $ntime = b32_to_ntime( $stamp // '' );
    close($fh), return undef
        if not defined $ntime
        or $ntime != $last->{'ntime'};
    my $next_line;

    if ( $last->{'line'} ne qw| - | ) {
        my $newlines = $line =~ tr|\n||;
        while ( $line = <$fh> ) {
            $newlines += $line =~ tr|\n||;
        }
        $next_line = $last->{'line'} + $newlines;
    }
    close($fh);
    my ($prefix) = _parts( $last->{'stamp'} );
    return {
        source_dev  => $stat[0],
        source_ino  => $stat[1],
        map_exists  => TRUE,
        prefix      => $prefix,
        last_stamp  => $last->{'stamp'},
        last_ntime  => $last->{'ntime'},
        last_offset => $last->{'offset'},
        next_line   => $next_line,
    };
}

## append only when the time or byte threshold passes, or when forced ##
sub append_entry {
    my ( $state, $source_path, $stamp, $offset, $number, %opt ) = @ARG;
    return undef if ref $state ne qw| HASH |;
    my ( $prefix, $tail, $ntime ) = _parts($stamp);
    return undef if not defined $ntime;
    $number = qw| - | if not defined $number or $number !~ m|^\d+$|;
    my $seconds = $opt{'seconds'} // $SECONDS;
    my $bytes   = $opt{'bytes'}   // $BYTES;
    my $due
        = $opt{'force'}
        || !defined $state->{'last_ntime'}
        || $ntime - $state->{'last_ntime'} >= $seconds * 4200
        || $offset - $state->{'last_offset'} >= $bytes;
    return undef if not $due;

    my @stat = CORE::stat($source_path);
    return undef
        if not @stat
        or $state->{'source_dev'} != $stat[0]
        or $state->{'source_ino'} != $stat[1];
    my $map_path = map_path($source_path);
    open( my $fh, '>>:raw', $map_path ) or return undef;
    my $new_map = not $state->{'map_exists'};
    my $out     = '';
    $out .= sprintf( "source %d %d\n", @stat[ 0, 1 ] ) if $new_map;

    if ( $new_map or ( $state->{'prefix'} // '' ) ne $prefix ) {
        $out .= "prefix $prefix\n";
    }
    $out .= sprintf( "%s %d %s\n", $tail, $offset, $number );
    my $written = print {$fh} $out;
    $written &&= close($fh);
    chmod( 0640, $map_path ) if $new_map;
    return undef             if not $written;

    @{$state}{qw| map_exists prefix last_stamp last_ntime last_offset |}
        = ( TRUE, $prefix, $stamp, $ntime, $offset );
    return {
        stamp  => $stamp,
        ntime  => $ntime,
        offset => $offset,
        line   => $number,
    };
}

## reader-side construction for old logs, optionally on an already open fh ##
sub build_map {
    my ( $source_path, %opt ) = @ARG;
    my $fh = $opt{'fh'};
    if ( not defined $fh ) {
        open( $fh, '<:raw', $source_path )
            or return { error => 'source not readable', bytes => 0 };
    }
    my @before = CORE::stat($fh);
    return { error => 'no source stat', bytes => 0 } if not @before;
    sysseek( $fh, 0, SEEK_SET )
        or return { error => 'source seek failed', bytes => 0 };

    my $seconds = $opt{'seconds'} // $SECONDS;
    my $bytes   = $opt{'bytes'}   // $BYTES;
    my ( $prefix, $last_ntime, $last_offset );
    my ( $body, @entries );
    my $number = 0;
    my $spent  = 0;
    my $full   = TRUE;
    while (TRUE) {
        my $offset = tell($fh);
        my $line   = <$fh>;
        last if not defined $line;
        $number++;
        $spent += length $line;
        if ( defined $opt{'budget'} and $spent > $opt{'budget'} ) {
            $full = FALSE;
            last;
        }
        my ($stamp) = $line =~ m|^([A-Z2-7]{4,26}) |;
        my ( $next_prefix, $tail, $ntime ) = _parts( $stamp // '' );
        next if not defined $ntime;
        my $due
            = !defined $last_ntime
            || $ntime - $last_ntime >= $seconds * 4200
            || $offset - $last_offset >= $bytes;
        next if not $due;
        $body .= "prefix $next_prefix\n"
            if not defined $prefix or $prefix ne $next_prefix;
        $body .= sprintf( "%s %d %d\n", $tail, $offset, $number );
        push(
            @entries,
            {   stamp  => $stamp,
                ntime  => $ntime,
                offset => $offset,
                line   => $number,
            }
        );
        ( $prefix, $last_ntime, $last_offset )
            = ( $next_prefix, $ntime, $offset );
    }
    return { error => 'budget',           bytes => $spent } if not $full;
    return { error => 'no stamped lines', bytes => $spent } if not @entries;
    my @after = CORE::stat($fh);
    return { error => 'source replaced', bytes => $spent }
        if not @after
        or $before[0] != $after[0]
        or $before[1] != $after[1];

    my $template = basename($source_path) . qw| .time-map.XXXXXX |;
    my ( $map_fh, $tmp_path );
    eval {
        ( $map_fh, $tmp_path ) = tempfile(
            $template,
            DIR    => dirname($source_path),
            UNLINK => 0
        );
        1;
    } or return { error => 'map write failed', bytes => $spent };
    binmode($map_fh);
    my $content = sprintf( "source %d %d\n", @before[ 0, 1 ] ) . $body;
    my $written = print {$map_fh} $content;
    $written &&= close($map_fh);

    if ( not $written ) {
        close($map_fh);
        unlink($tmp_path);
        return { error => 'map write failed', bytes => $spent };
    }
    chmod( 0640, $tmp_path );
    if ( not rename( $tmp_path, map_path($source_path) ) ) {
        unlink($tmp_path);
        return { error => 'map rename failed', bytes => $spent };
    }
    return {
        source_dev => $before[0],
        source_ino => $before[1],
        prefix     => $prefix,
        entries    => \@entries,
        bytes      => $spent,
    };
}

1;

#,,,,,.,,,,.,,.,.,.,.,...,..,,,.,,,.,,,,,,,,,,..,,...,...,,..,.,,,.,,,,,,,,.,,
#2OYUZBJAWKBEMTERNQZWUIBUR4Y2WMZRQESOR65AGLFGJPAWFP2BHPXSK37JNYK5GJRPXCHCGNUN6
#\\\|HUUHX27OB6JHT6PSOJRMWKUDQ66J3BHOTLLO5QYRLWTQX5B2FGA \ / AMOS7 \ YOURUM ::
#\[7]7FTLHZPR3CAEQKPDQLL6XPAMH3MN4JJO6OCZIUQ3N5UPIC6CDQAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
