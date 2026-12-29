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

our $VERSION = qw| AMOS7::Console::Search-VERSION.TZ235VY |;

@EXPORT_OK = qw|
    console_dir console_ids console_path
    parse_line plain_text search render_colour render_plain header_line
    level_range resolve_anchor separator_line
    tail_open tail_read tail_guard_bytes
    |;

use English;
use Encode qw| decode FB_DEFAULT |;
use Fcntl  qw| SEEK_SET |;

use AMOS7::Console::Palette ();

## defaults [ the console is a 256k \ 128k ring, one budget covers it ] ##
our $CONSOLE_DIR  = qw| /dev/shm/.7/STDOUT |;
our $BUDGET_BYTES = 1024 * 1024;
our $BLOCK_BYTES  = 64 * 1024;
our $LAST_DEFAULT = 13;
our $HL_BG        = "\e[48;2;121;76;0m";        ## amber match background ##
## tail : bytes before the cursor, checked each read ##
our $GUARD_BYTES = 377;
our $LEVEL_TOP   = 99;    ## 'level=2-' : open upper end ##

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
        level => undef,
    );

    ## '. <host>.<zenka><pad> .' then ' ' or ':' starts the text ##
    if ( $plain =~ m|^\. ([^.\s]+)\.(\S+) +\.(.*)\z|s ) {
        my $text_at = $LAST_MATCH_START[3];
        @record{qw| host zenka text |} = ( $1, $2, $3 );
        $text_at++ if $record{'text'} =~ s|^ ||;
        $record{'text_at'} = $text_at;

        ## the level is only in the colour of the first message character ##
        ## [ base.log.format_entry styles it from the palette table ]     ##
        foreach my $span (@spans) {
            next if $span->[1] <= $text_at;
            last if $span->[0] > $text_at;
            $record{'level'}
                = AMOS7::Console::Palette::level_of( @{$span}[ 2, 3, 4 ] );
            last;
        }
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

## level filter words -> [ min, max ] or undef  '0' \ '0-1' \ '<=1' \ '2-' ##
## [ open end ]                                                            ##
sub level_range {
    my $spec = shift // return undef;
    $spec =~ s|\s+||g;
    return [ $1, $1 ] if $spec =~ m|^(\d+)$|;
    return [ 0, $1 ]     if $spec =~ m|^<=(\d+)$|;
    return [ 0, $1 - 1 ] if $spec =~ m|^<(\d+)$| and $1 > 0;
    return [ $1, $LEVEL_TOP ] if $spec =~ m|^>=(\d+)$|;
    return [ $1, $LEVEL_TOP ] if $spec =~ m|^(\d+)-$|;
    return [ $1, $2 ]         if $spec =~ m|^(\d+)-(\d+)$| and $1 <= $2;
    return undef;
}

## one filter for every source [ search, tail ] : record -> TRUE \ FALSE, ##
## sets the record's hits  opt : pattern, regex, nocase, zenka, host,     ##
## level, want [ a code ref for internal anchors ]                        ##
sub _matcher {
    my %opt        = @ARG;
    my $pattern_re = _pattern_re(%opt);
    return ( undef, 'invalid pattern' )
        if length( $opt{'pattern'} // '' )
        and not defined $pattern_re;
    my $level;
    if ( length( $opt{'level'} // '' ) ) {
        $level = level_range( $opt{'level'} )
            // return ( undef, 'invalid level' );
    }
    my $zenka_re = _glob_re( $opt{'zenka'} );
    my $host_re  = _glob_re( $opt{'host'} );
    my $want     = $opt{'want'};

    my $match = sub {
        my $record = shift;
        return FALSE if defined $want and not $want->($record);
        return FALSE
            if defined $zenka_re
            and ( not defined $record->{'zenka'}
            or $record->{'zenka'} !~ $zenka_re );
        return FALSE
            if defined $host_re
            and ( not defined $record->{'host'}
            or $record->{'host'} !~ $host_re );
        ## unknown level : kept unless a level filter is given ##
        return FALSE
            if defined $level
            and ( not defined $record->{'level'}
            or $record->{'level'} < $level->[0]
            or $record->{'level'} > $level->[1] );
        if ( defined $pattern_re ) {
            my $hits = _hits( $pattern_re, $record->{'plain'} );
            return FALSE if not @{$hits};
            $record->{'hits'} = $hits;
        } else {
            $record->{'hits'} = [];
        }
        return TRUE;
    };
    return ( $match, undef );
}

##[ bounded read from the end ]###############################################

## lines of [ floor, top ) newest first : $take->( line bytes, pos ) ##
## returns TRUE to stop. a cut first line is left out                ##
sub _scan_back {
    my ( $fh, $floor, $top, $budget, $result, $take ) = @ARG;
    my $carry = '';
    my $pos   = $top;
    my $done  = FALSE;
    while ( not $done and $pos > $floor ) {
        if ( $result->{'bytes'} >= $budget ) {
            $result->{'budget_hit'} = TRUE;
            last;
        }
        my $len = $pos - $floor;
        $len = $BLOCK_BYTES if $len > $BLOCK_BYTES;
        $len = $budget - $result->{'bytes'}
            if $len > $budget - $result->{'bytes'};
        $pos -= $len;
        sysseek( $fh, $pos, SEEK_SET ) or last;
        my $block = '';
        my $got   = sysread( $fh, $block, $len ) // last;
        last if $got != $len;
        $result->{'bytes'} += $got;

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
        else                   { $result->{'partial_first'} = TRUE }
    }
    return $done;
}

## search a source  opt : path, pattern, regex, nocase, zenka [ glob ],     ##
## host [ glob ], level [ '0' \ '0-1' \ '<=1' ], last                       ##
## [ newest N matching records ], budget [ bytes scanned ], from \ to       ##
## [ byte positions or anchors : resolve_anchor ], window                   ##
## [ N lines around each match ], window_zenka                              ##
## [ the window from the same zenka only ] result : records [ oldest first, ##
## context lines marked 'context', 'gap_before' on the first record of each ##
## later group ], matches, lines, bytes, budget_hit, size, path, notice,    ##
## error                                                                    ##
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

    my ( $match, $match_error ) = _matcher(%opt);
    return { %result, error => $match_error } if defined $match_error;
    my $last   = $opt{'last'}   // $LAST_DEFAULT;
    my $budget = $opt{'budget'} // $BUDGET_BYTES;
    $last   = $LAST_DEFAULT if $last   !~ m|^\d+$| or $last < 1;
    $budget = $BUDGET_BYTES if $budget !~ m|^\d+$| or $budget < 1;
    my $window = $opt{'window'} // 0;
    $window = 0 if $window !~ m|^\d+$|;

    ## anchors -> positions [ one notice line carries what was decided ] ##
    my @notices;
    foreach my $edge (qw| from to |) {
        my $spec = $opt{$edge} // next;
        next if $spec =~ m|^\d+$|;
        my $anchor = resolve_anchor(
            path   => $path,
            spec   => $spec,
            notes  => $opt{'notes'},
            budget => $budget
        );
        return { %result, error => $anchor->{'error'} }
            if defined $anchor->{'error'};
        push( @notices, $anchor->{'notice'} ) if defined $anchor->{'notice'};
        $opt{$edge} = $anchor->{'pos'};
    }
    $result{'notice'} = join( ' : ', @notices ) if @notices;

    open( my $fh, '<:raw', $path )
        or return { %result, error => "cannot read : $OS_ERROR" };
    my $size = ( CORE::stat($fh) )[7] // 0;
    $result{'size'} = $size;

    my $floor = $opt{'from'} // 0;
    my $top   = $opt{'to'}   // $size;
    $floor = 0     if $floor !~ m|^\d+$|;
    $top   = $size if $top   !~ m|^\d+$| or $top > $size;
    $floor = $top  if $floor > $top;

    my @found;
    if ( not $window ) {
        ## newest line first : stop at the newest N matches ##
        _scan_back(
            $fh, $floor, $top, $budget,
            \%result,
            sub {
                my ( $line, $line_pos ) = @ARG;
                $result{'lines'}++;
                my $record = parse_line( decode( 'UTF-8', $line, FB_DEFAULT ),
                    $line_pos );
                return FALSE if not $match->($record);
                push( @found, $record );
                return FALSE if @found < $last;
                $result{'last_reached'} = TRUE;
                return TRUE;
            }
        );
        close($fh);
        $result{'records'} = [ reverse @found ];
        $result{'matches'} = scalar @found;
        return \%result;
    }

    ## window : the whole range is read [ the ring is small ], context ##
    ## lines bypass the filters, windows never cross from \ to         ##
    my @all;
    _scan_back(
        $fh, $floor, $top, $budget,
        \%result,
        sub {
            my ( $line, $line_pos ) = @ARG;
            $result{'lines'}++;
            push( @all,
                parse_line( decode( 'UTF-8', $line, FB_DEFAULT ), $line_pos )
            );
            return FALSE;
        }
    );
    close($fh);
    @all = reverse @all;

    my @hit_index = grep { $match->( $all[$ARG] ) } 0 .. $#all;
    if ( @hit_index > $last ) {
        splice( @hit_index, 0, @hit_index - $last );
        $result{'last_reached'} = TRUE;
    }
    my %is_hit = map { $ARG => TRUE } @hit_index;

    ## the sequence a window counts in : all lines or one zenka's lines ##
    my %sequence;
    my %seq_at;
    foreach my $index ( 0 .. $#all ) {
        my $key
            = $opt{'window_zenka'}
            ? join( '.',
            $all[$index]{'host'}  // '-',
            $all[$index]{'zenka'} // '-' )
            : '';
        $seq_at{$index} = [ $key, scalar @{ $sequence{$key} //= [] } ];
        push( @{ $sequence{$key} }, $index );
    }

    ## windows per sequence, merged when they overlap or touch ##
    my %ranges;
    foreach my $index (@hit_index) {
        my ( $key, $at ) = @{ $seq_at{$index} };
        my $list  = $sequence{$key};
        my $start = $at - $window;
        my $end   = $at + $window;
        $start = 0         if $start < 0;
        $end   = $#{$list} if $end > $#{$list};
        my $merged = $ranges{$key} //= [];
        if ( @{$merged} and $start <= $merged->[-1][1] + 1 ) {
            $merged->[-1][1] = $end if $end > $merged->[-1][1];
        } else {
            push( @{$merged}, [ $start, $end ] );
        }
    }
    my @groups;
    foreach my $key ( keys %ranges ) {
        foreach my $range ( @{ $ranges{$key} } ) {
            push( @groups,
                [ @{ $sequence{$key} }[ $range->[0] .. $range->[1] ] ] );
        }
    }
    @groups = sort { $a->[0] <=> $b->[0] } @groups;

    my $first_group = TRUE;
    foreach my $group (@groups) {
        my $first = TRUE;
        foreach my $index ( @{$group} ) {
            my $record = $all[$index];
            if ( not $is_hit{$index} ) {
                $record->{'context'} = TRUE;
                $record->{'hits'}    = [];
            }
            $record->{'gap_before'} = TRUE if $first and not $first_group;
            $first = $first_group = FALSE;
            push( @found, $record );
        }
    }
    $result{'records'} = \@found;
    $result{'matches'} = scalar @hit_index;
    return \%result;
}

##[ anchors ]#################################################################

## a zenka's start lines, newest wins :                                  ##
##   own   '< awaiting init-code on stdin'  [ bin/Protocol-7, the first  ##
##         line a new zenka process prints ]                             ##
##   v7    '<zenka> zenka started [ pid : N ]' [ v7-zenki.zenka.start ]  ##
## fallback, when neither is in the ring :                               ##
##   own   'instance verification [KEY:..]' [ base.cmd.verify-instance,  ##
##         after init : init lines come before it ]                      ##
sub _start_want {
    my ( $zenka, $fallback ) = @ARG;
    return sub {
        my $record = shift;
        my $name   = $record->{'zenka'} // return FALSE;
        my $text   = $record->{'text'};
        return (    $name eq $zenka
                and $text =~ m|^instance verification \[KEY:| )
            ? TRUE
            : FALSE
            if $fallback;
        return TRUE
            if $name eq $zenka and $text =~ m|^< awaiting init-code on stdin|;
        return TRUE
            if $name eq qw| v7-zenki |
            and $text =~ m|^\Q$zenka\E zenka started \[ pid : \d+ \]|;
        return FALSE;
    };
}

## the visible note line v7-zenki writes : 'note <name> <ntime-b32> ..' ##
sub _note_want {
    my $key = shift;    ## undef = any \ a name \ an ntime-b32 id ##
    return sub {
        my $record = shift;
        return FALSE if ( $record->{'zenka'} // '' ) ne qw| v7-zenki |;
        return FALSE
            if $record->{'text'} !~ m|^note ([a-z][\w-]*) ([A-Z2-7]{4,26})\b|;
        return TRUE if not defined $key;
        return ( $key eq $1 or $key eq $2 ) ? TRUE : FALSE;
    };
}

## anchor words -> a byte position  spec : <pos> \ zenka-start:<zenka> \   ##
## note \ note:<name> \ note:<ntime-b32>  notes : optional note records    ##
## [ AMOS7::Console::Notes, v7-zenki passes its store ] -> { pos, notice } ##
## or { error }. a note line no longer in the ring : the note's console id ##
## decides [ same console = trimmed : position 0 with a notice, another    ##
## console = refused ]                                                     ##
sub resolve_anchor {
    my %opt  = @ARG;
    my $spec = $opt{'spec'} // return { error => 'no anchor' };
    my $path = $opt{'path'} // return { error => 'no source path' };
    return { pos => $spec } if $spec =~ m|^\d+$|;

    my ( $want, $label, $fallback_want, $note_key );
    if ( $spec =~ m|^zenka-start:([\w.-]+)$| ) {
        my $zenka = $1;
        $want          = _start_want( $zenka, FALSE );
        $fallback_want = _start_want( $zenka, TRUE );
        $label         = "start of $zenka";
    } elsif ( $spec =~ m|^note(?::([\w-]+))?$| ) {
        $note_key = $1;
        $want     = _note_want($note_key);
        $label    = defined $note_key ? "note $note_key" : qw| note |;
    } else {
        return { error => "unknown anchor '$spec'" };
    }

    foreach my $try ( $want, $fallback_want ) {
        next if not defined $try;
        my $found = search(
            path   => $path,
            want   => $try,
            last   => 1,
            budget => $opt{'budget'}
        );
        return { error => $found->{'error'} } if defined $found->{'error'};
        next                                  if not @{ $found->{'records'} };
        my $notice;
        $notice
            = "$label : instance verification line [ init lines before it ]"
            if $try == ( $fallback_want // 0 );
        return { pos => $found->{'records'}[0]{'pos'}, notice => $notice };
    }

    ## a note not in the ring : decide by its stored console id ##
    if ( defined $note_key or $spec eq qw| note | ) {
        my $note = _pick_note( $opt{'notes'}, $note_key );
        if ( defined $note ) {
            my ($console) = $path =~ m|([A-Z2-7]{7})$|;
            return {
                error => sprintf(
                    'note %s : its console %s is gone',
                    $note->{'id'}, $note->{'console'} // '-'
                )
                }
                if not defined $console
                or ( $note->{'console'} // '' ) ne $console;
            return {
                pos    => 0,
                notice => "$label : trimmed from the ring, from its start"
            };
        }
    }
    return { error => "$label : not in this console" };
}

## newest note of a key [ undef = any, a name, an ntime-b32 id ] ##
sub _pick_note {
    my ( $notes, $key ) = @ARG;
    return undef if ref $notes ne qw| ARRAY |;
    foreach my $note ( reverse @{$notes} ) {
        ## an id finds an archived note too, a name only open ones ##
        return $note if defined $key and $key eq ( $note->{'id'} // '' );
        next         if defined $note->{'closed'};
        return $note if not defined $key;
        return $note if $key eq ( $note->{'name'} // '' );
    }
    return undef;
}

##[ tail ]####################################################################

## a tail cursor at the end of a source [ or at 'pos' ] ##
sub tail_open {
    my %opt  = @ARG;
    my $path = $opt{'path'} // return { error => 'no source path' };
    my @stat = CORE::stat($path);
    my $size = $stat[7]    // 0;
    my $pos  = $opt{'pos'} // $size;
    $pos = $size if $pos !~ m|^\d+$| or $pos > $size;
    my $cursor = {
        path    => $path,
        pos     => $pos,
        inode   => $stat[1],
        partial => '',
        guard   => ''
    };
    $cursor->{'guard'} = tail_guard_bytes( $path, $pos );
    return $cursor;
}

## up to GUARD_BYTES bytes before a position ##
sub tail_guard_bytes {
    my ( $path, $pos ) = @ARG;
    return '' if not $pos;
    open( my $fh, '<:raw', $path ) or return '';
    my $len   = $pos < $GUARD_BYTES ? $pos : $GUARD_BYTES;
    my $bytes = '';
    sysseek( $fh, $pos - $len, SEEK_SET ) and sysread( $fh, $bytes, $len );
    close($fh);
    return $bytes;
}

## new complete lines since the cursor, through the same filters as search. ##
## a ring trim [ the bytes before the cursor changed ] moves the cursor to  ##
## where those bytes are now, a replaced or vanished file [ another inode ] ##
## restarts at its start -- both with a notice result : records, lines,     ##
## notice, error                                                            ##
sub tail_read {
    my ( $cursor, %opt ) = @ARG;
    my %result = ( records => [], lines => 0 );
    my ( $match, $match_error ) = _matcher(%opt);
    return { %result, error => $match_error } if defined $match_error;
    my $path = $cursor->{'path'};

    my @stat = CORE::stat($path);
    return { %result, error => "cannot read : $OS_ERROR" } if not @stat;
    my $size = $stat[7];

    my @notices;
    if ( defined $cursor->{'inode'} and $stat[1] != $cursor->{'inode'} ) {
        push( @notices, 'console replaced, read from its start' );
        @{$cursor}{qw| pos partial guard inode |} = ( 0, '', '', $stat[1] );
    } elsif ( length $cursor->{'guard'}
        and tail_guard_bytes( $path, $cursor->{'pos'} ) ne $cursor->{'guard'}
    ) {
        ## ring trim : find the guard bytes in what is left ##
        my $all = '';
        if ( open( my $fh, '<:raw', $path ) ) {
            sysread( $fh, $all, $size );
            close($fh);
        }
        my $at = rindex( $all, $cursor->{'guard'} );
        if ( $at >= 0 ) {
            $cursor->{'pos'} = $at + length $cursor->{'guard'};
            push( @notices, 'ring trimmed, cursor moved' );
        } else {
            push( @notices, 'ring trimmed past the cursor, a gap' );
            @{$cursor}{qw| pos partial |} = ( 0, '' );
        }
    }
    $cursor->{'inode'} //= $stat[1];
    $result{'notice'} = join( ' : ', @notices ) if @notices;
    return \%result                             if $size <= $cursor->{'pos'};

    open( my $fh, '<:raw', $path )
        or return { %result, error => "cannot read : $OS_ERROR" };
    my $bytes = '';
    sysseek( $fh, $cursor->{'pos'}, SEEK_SET );
    my $got = sysread( $fh, $bytes, $size - $cursor->{'pos'} ) // 0;
    close($fh);
    return \%result if not $got;

    my $line_pos = $cursor->{'pos'} - length $cursor->{'partial'};
    my $buffer   = $cursor->{'partial'} . substr( $bytes, 0, $got );
    $cursor->{'pos'} += $got;
    my @lines = split( m|\n|, $buffer, -1 );
    ## an incomplete last line waits for its newline ##
    $cursor->{'partial'} = pop(@lines);
    foreach my $line (@lines) {
        my $at = $line_pos;
        $line_pos += length($line) + 1;
        next if not length $line;
        $result{'lines'}++;
        my $record = parse_line( decode( 'UTF-8', $line, FB_DEFAULT ), $at );
        push( @{ $result{'records'} }, $record ) if $match->($record);
    }
    $cursor->{'guard'} = tail_guard_bytes( $path, $cursor->{'pos'} );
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
    $line .= sprintf( ' [ limit %d reached ]', $result->{'matches'} )
        if $result->{'last_reached'} and $opt{'last_signal'};
    $line .= sprintf( ' : %s', $result->{'notice'} )
        if length( $result->{'notice'} // '' );
    return $line;
}

## the line between two context groups ##
sub separator_line { return ': --' }

1;

#,,.,,..,,.,,,..,,,.,,..,,.,,,,,,,,,,,..,,..,,..,,...,...,.,.,...,.,,,...,..,,
#LICYHWXWYCSLDXIIU5MRVVEIULO5T4XQ2EFZ3Q5ZKGHPZQBWFEDWMDFRRCG4WILUJRJ5PFGYRANVQ
#\\\|LWDMGR7BWT4BBOY62C4RTR3WEAHBBUEOGBRDZUO32KQEIIGKWQ3 \ / AMOS7 \ YOURUM ::
#\[7]2IXFG3D6KPQ3POSZ34VBLEBRFFVMKAHAGARWLZDDSETQDIJ7W4BI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
