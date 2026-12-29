## [:< ##

package AMOS7::Console::Search;    ##########################################

## console search engine : one parser for the combined zenka console
## [ /dev/shm/.7/STDOUT/<cube-id> ] and later p7-log files. sources -> bounded
## reads from the end -> native records -> filters -> faces
## [ colour with a confined match highlight, plain for models ].  no json, no
## state between calls : zenki and standalone scripts share it.

use v5.32.0;
use utf8;
use strict;
use warnings;

use Exporter;
use base qw| Exporter |;
use vars qw| @EXPORT_OK $VERSION |;

use constant TRUE  => 5;
use constant FALSE => 0;

our $VERSION = qw| AMOS7::Console::Search-VERSION.X64K4YY |;

@EXPORT_OK = qw|
    console_dir console_ids console_path
    parse_line plain_text search render_colour render_plain header_line
    |;

use English;
use Encode qw| decode FB_DEFAULT |;
use Fcntl  qw| SEEK_SET |;

## defaults [ the console is a 256k \ 128k ring, one budget covers it ] ##
our $CONSOLE_DIR  = qw| /dev/shm/.7/STDOUT |;
our $BUDGET_BYTES = 1024 * 1024;
our $BLOCK_BYTES  = 64 * 1024;
our $LAST_DEFAULT = 13;
our $HL_BG        = "\e[48;2;121;76;0m";        ## amber match background ##

##[ sources ]#################################################################

sub console_dir { return $CONSOLE_DIR }

## cube ids with a console file [ sorted, newest first by mtime ] ##
sub console_ids {
    my $dir = shift // $CONSOLE_DIR;
    opendir( my $dh, $dir ) or return ();
    my @ids = grep { m|^[A-Z2-7]{7}$| and -f "$dir/$ARG" } readdir($dh);
    closedir($dh);
    my %mtime = map { $ARG => ( ( CORE::stat("$dir/$ARG") )[9] // 0 ) } @ids;
    return sort { $mtime{$b} <=> $mtime{$a} or $a cmp $b } @ids;
}

sub console_path {
    my $id  = shift // return undef;
    my $dir = shift // $CONSOLE_DIR;
    return undef if $id !~ m|^[A-Z2-7]{7}$|;
    return "$dir/$id";
}

##[ parse ]###################################################################

## one sgr parameter list -> state changes [ bold, fg, bg as 'r;g;b' or ##
## '5;n' palette strings, undef = terminal default ]                    ##
sub _apply_sgr {
    my ( $state, $params ) = @ARG;
    my @p = length $params ? split( m|;|, $params, -1 ) : (0);
    while (@p) {
        my $n = shift(@p);
        $n = 0 if not length $n;
        if ( $n == 0 ) {
            @{$state}{qw| bold fg bg |} = ( FALSE, undef, undef );
        } elsif ( $n == 1 ) {
            $state->{'bold'} = TRUE;
        } elsif ( $n == 22 ) {
            $state->{'bold'} = FALSE;
        } elsif ( $n == 39 ) {
            $state->{'fg'} = undef;
        } elsif ( $n == 49 ) {
            $state->{'bg'} = undef;
        } elsif ( $n == 38 or $n == 48 ) {
            my $key  = $n == 38 ? qw| fg | : qw| bg |;
            my $kind = shift(@p) // '';
            if ( $kind eq '2' and @p >= 3 ) {
                $state->{$key} = join( ';', 2, splice( @p, 0, 3 ) );
            } elsif ( $kind eq '5' and @p ) {
                $state->{$key} = '5;' . shift(@p);
            }
        } elsif ( 30 <= $n <= 37 or 90 <= $n <= 97 ) {
            $state->{'fg'} = "c;$n";
        } elsif ( 40 <= $n <= 47 or 100 <= $n <= 107 ) {
            $state->{'bg'} = "c;$n";
        }
    }
    return $state;
}

## state -> escape sequence that recreates it after a reset ##
sub _state_seq {
    my $state = shift;
    my $seq   = "\e[0m";
    $seq .= "\e[1m" if $state->{'bold'};
    foreach my $key (qw| fg bg |) {
        my $value = $state->{$key} // next;
        my $base  = $key eq qw| fg | ? 38 : 48;
        $seq
            .= $value =~ m|^c;(\d+)$|
            ? "\e[$1m"
            : "\e[$base;$value" . 'm';
    }
    return $seq;
}

## raw line -> tokens [ [ esc => seq, params-or-undef ] \ [ chr => c ] ] ##
sub _tokens {
    my $raw = shift // '';
    my @tokens;
    while ( length $raw ) {
        if ( $raw =~ s|^(\e\[([0-9;]*)m)|| ) {
            push( @tokens, [ qw| esc |, $1, $2 ] );
        } elsif ( $raw =~ s|^(\e\[[0-9;?]*[\x40-\x7e])|| ) {
            push( @tokens, [ qw| esc |, $1, undef ] );    ## not sgr ##
        } elsif ( $raw =~ s|^\r|| ) {
            next;                                         ## banner ends ##
        } else {
            $raw =~ s|^(.)||s;
            push( @tokens, [ qw| chr |, $1 ] );
        }
    }
    return \@tokens;
}

## strip escapes : the plain text of a raw line ##
sub plain_text {
    my $raw = shift // '';
    return join( '',
        map { $ARG->[1] }
        grep { $ARG->[0] eq qw| chr | } @{ _tokens($raw) } );
}

## raw console line -> record  record : pos, host, zenka, text, plain, raw, ##
## spans, time [ undef on console lines, p7-log lines carry one ], instance ##
## [ p7-log only ] spans  : [ start, end, fg, bg, bold ] over plain, end    ##
## exclusive                                                                ##
sub parse_line {
    my ( $raw, $pos ) = @ARG;
    $raw //= '';
    $raw =~ s|\n\z||;

    my %state = ( bold => FALSE, fg => undef, bg => undef );
    my ( $plain, @spans ) = ('');
    my $span_key = '';
    foreach my $token ( @{ _tokens($raw) } ) {
        if ( $token->[0] eq qw| esc | ) {
            _apply_sgr( \%state, $token->[2] ) if defined $token->[2];
            next;
        }
        my $key = join( '|',
            $state{'fg'} // '',
            $state{'bg'} // '',
            $state{'bold'} );
        if ( not @spans or $key ne $span_key ) {
            push(
                @spans,
                [   length($plain), length($plain),
                    $state{'fg'},   $state{'bg'},
                    $state{'bold'}
                ]
            );
            $span_key = $key;
        }
        $plain .= $token->[1];
        $spans[-1][1] = length($plain);
    }

    my %record = (
        pos   => $pos,
        raw   => $raw,
        plain => $plain,
        spans => \@spans,
        host  => undef,
        zenka => undef,
        time  => undef,
        text  => $plain,
    );

    ## '. <host>.<zenka><pad> .' then ' ' or ':' starts the text ##
    if ( $plain =~ m|^\. ([^.\s]+)\.(\S+) +\.(.*)\z|s ) {
        @record{qw| host zenka text |} = ( $1, $2, $3 );
        $record{'text'} =~ s|^ ||;
    }
    $record{'text'} =~ s|\s+\z||;
    return \%record;
}

##[ filters ]#################################################################

sub _glob_re {
    my $glob = shift // return undef;
    my $re   = join( '',
        map { $ARG eq '*' ? '.*' : $ARG eq '?' ? '.' : quotemeta($ARG) }
            split( m|([*?])|, $glob ) );
    return qr|\A$re\z|;
}

## pattern -> compiled regex [ literal unless regex => TRUE ] ##
sub _pattern_re {
    my %opt     = @ARG;
    my $pattern = $opt{'pattern'} // '';
    return undef if not length $pattern;
    my $body = $opt{'regex'} ? $pattern : quotemeta($pattern);
    my $re   = eval { $opt{'nocase'} ? qr|$body|i : qr|$body| };
    return $re;
}

## match ranges of a regex over plain text [ zero-length skipped ] ##
sub _hits {
    my ( $re, $text ) = @ARG;
    my @hits;
    while ( $text =~ m|$re|g ) {
        my ( $start, $end ) = ( $LAST_MATCH_START[0], $LAST_MATCH_END[0] );
        if ( $end == $start ) {
            last if $end >= length $text;
            pos($text) = $end + 1;
            next;
        }
        push( @hits, [ $start, $end ] );
    }
    return \@hits;
}

##[ bounded read from the end ]###############################################

## search a source  opt : path, pattern, regex, nocase, zenka [ glob ],  ##
## host [ glob ], last [ newest N matching records ], budget             ##
## [ bytes scanned ], from \ to                                          ##
## [ byte positions : the console lines carry no time ] result : records ##
## [ oldest first ], matches, lines, bytes, budget_hit size, path, error ##
sub search {
    my %opt    = @ARG;
    my $path   = $opt{'path'} // return { error => 'no source path' };
    my %result = (
        path       => $path,
        records    => [],
        lines      => 0,
        bytes      => 0,
        budget_hit => FALSE,
        size       => 0,
        matches    => 0
    );

    my $pattern_re = _pattern_re(%opt);
    return { %result, error => 'invalid pattern' }
        if length( $opt{'pattern'} // '' )
        and not defined $pattern_re;
    my $zenka_re = _glob_re( $opt{'zenka'} );
    my $host_re  = _glob_re( $opt{'host'} );
    my $last     = $opt{'last'}   // $LAST_DEFAULT;
    my $budget   = $opt{'budget'} // $BUDGET_BYTES;
    $last   = $LAST_DEFAULT if $last   !~ m|^\d+$| or $last < 1;
    $budget = $BUDGET_BYTES if $budget !~ m|^\d+$| or $budget < 1;

    open( my $fh, '<:raw', $path )
        or return { %result, error => "cannot read : $OS_ERROR" };
    my $size = ( CORE::stat($fh) )[7] // 0;
    $result{'size'} = $size;

    my $floor = $opt{'from'} // 0;
    my $top   = $opt{'to'}   // $size;
    $floor = 0     if $floor !~ m|^\d+$|;
    $top   = $size if $top   !~ m|^\d+$| or $top > $size;
    $floor = $top  if $floor > $top;

    my ( @found, $carry );
    my $pos = $top;
    $carry = '';

    ## newest line first : a record is complete once a newline precedes it ##
    my $take = sub {
        my ( $line, $line_pos ) = @ARG;
        $result{'lines'}++;
        my $record
            = parse_line( decode( 'UTF-8', $line, FB_DEFAULT ), $line_pos );
        return FALSE
            if defined $zenka_re
            and ( not defined $record->{'zenka'}
            or $record->{'zenka'} !~ $zenka_re );
        return FALSE
            if defined $host_re
            and ( not defined $record->{'host'}
            or $record->{'host'} !~ $host_re );
        if ( defined $pattern_re ) {
            my $hits = _hits( $pattern_re, $record->{'plain'} );
            return FALSE if not @{$hits};
            $record->{'hits'} = $hits;
        } else {
            $record->{'hits'} = [];
        }
        push( @found, $record );
        return @found >= $last ? TRUE : FALSE;
    };

    my $done = FALSE;
    while ( not $done and $pos > $floor ) {
        if ( $result{'bytes'} >= $budget ) {
            $result{'budget_hit'} = TRUE;
            last;
        }
        my $len = $pos - $floor;
        $len = $BLOCK_BYTES if $len > $BLOCK_BYTES;
        $len = $budget - $result{'bytes'}
            if $len > $budget - $result{'bytes'};
        $pos -= $len;
        sysseek( $fh, $pos, SEEK_SET ) or last;
        my $block = '';
        my $got   = sysread( $fh, $block, $len ) // last;
        last if $got != $len;
        $result{'bytes'} += $got;

        my $buffer = $block . $carry;
        my @lines  = split( m|\n|, $buffer, -1 );
        ## may continue in the previous block ##
        $carry = shift(@lines);

        ## offsets of the complete lines after the carry ##
        my $line_pos = $pos + length($carry) + 1;
        my @positioned;
        foreach my $line (@lines) {
            push( @positioned, [ $line, $line_pos ] );
            $line_pos += length($line) + 1;
        }
        foreach my $entry ( reverse @positioned ) {
            next if not length $entry->[0];
            if ( $take->( $entry->[0], $entry->[1] ) ) {
                $done = TRUE;
                last;
            }
        }
    }

    ## the carry is a whole line only at the file start ##
    if ( not $done and $pos == 0 and length $carry ) {
        $take->( $carry, 0 );
    } elsif ( not $done and $pos > 0 and $pos == $floor and length $carry ) {
        ## a from= position on a line start keeps that line ##
        my $before = '';
        sysseek( $fh, $pos - 1, SEEK_SET ) and sysread( $fh, $before, 1 );
        if ( $before eq "\n" ) { $take->( $carry, $pos ) }
        else                   { $result{'partial_first'} = TRUE }
    }
    close($fh);

    $result{'records'} = [ reverse @found ];
    $result{'matches'} = scalar @found;
    return \%result;
}

##[ faces ]###################################################################

## colour face : original escapes kept, a background on each match only,   ##
## the state before it restored right after [ console-highlight-confined ] ##
sub render_colour {
    my ( $record, %opt ) = @ARG;
    my $hl   = $opt{'highlight'} // $HL_BG;
    my @hits = @{ $record->{'hits'} // [] };
    return $record->{'raw'} if not @hits;

    my %state = ( bold => FALSE, fg => undef, bg => undef );
    my ( $out, $index, $in_hit ) = ( '', 0, FALSE );
    foreach my $token ( @{ _tokens( $record->{'raw'} ) } ) {
        if ( $token->[0] eq qw| esc | ) {
            _apply_sgr( \%state, $token->[2] ) if defined $token->[2];
            $out .= $token->[1];
            $out .= $hl if $in_hit;    ## a colour change inside the match ##
            next;
        }
        if ( @hits and $index == $hits[0][0] ) {
            $out .= $hl;
            $in_hit = TRUE;
        }
        $out .= $token->[1];
        $index++;
        if ( $in_hit and $index == $hits[0][1] ) {
            $out .= _state_seq( \%state );
            $in_hit = FALSE;
            shift(@hits);
        }
    }
    $out .= _state_seq( \%state ) if $in_hit;
    return $out;
}

## plain face : one line per record, no escapes, project framing ##
sub render_plain {
    my $record = shift;
    my $name
        = defined $record->{'zenka'}
        ? join( '.', $record->{'host'}, $record->{'zenka'} )
        : '-';
    my @fields = ( $record->{'pos'} // '-' );
    push( @fields, $record->{'time'} ) if defined $record->{'time'};
    my $text = $record->{'text'} // '';
    $text =~ s|[\x00-\x1f\x7f]| |g;
    return ': ' . join( ' : ', @fields, $name, $text );
}

## fixed-shape header : detail only when it carries signal ##
sub header_line {
    my ( $result, %opt ) = @ARG;
    my $label = $opt{'label'} // qw| console-search |;
    return sprintf( ': %s : %s', $label, $result->{'error'} )
        if defined $result->{'error'};
    my $line = sprintf( ': %s : %d match%s',
        $label, $result->{'matches'}, $result->{'matches'} == 1 ? '' : 'es' );
    $line .= sprintf( " : '%s'", $opt{'pattern'} )
        if length( $opt{'pattern'} // '' );
    $line .= ' [ budget reached ]' if $result->{'budget_hit'};
    return $line;
}

1;

#,,.,,,.,,.,.,.,.,.,.,,..,...,,,.,,,,,,..,,,,,..,,...,...,,.,,.,.,,,,,..,,,.,,
#3B5CXG4FOV5KFPSVVQB4HYL7NXTKUTE3ELL2ZGGKZ57DER2N26H4E7DVS37VC3KIC63NVV4BH7VOI
#\\\|TOXOTENIQIQUJOOGLN5MDBOIWF6JVMAUGOF767KYDDUUJ2YFPWE \ / AMOS7 \ YOURUM ::
#\[7]VEUJGNPOMOXHLD6UDGXHBOSDD6P6OMTBNZFZO7AZZUOEN5QLQUBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
