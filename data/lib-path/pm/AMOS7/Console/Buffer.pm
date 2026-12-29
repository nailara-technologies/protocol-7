## [:< ##

package AMOS7::Console::Buffer;    ###########################################

## ram log buffer queries : the console-search option grammar over native ##
## '<ntime-b32> <level> <message>' lines. ranges use decoded ntime values ##
## and level specs come from the console engine itself                    ##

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

our $VERSION = qw| AMOS7::Console::Buffer-VERSION.ZY6EV5Y |;

@EXPORT_OK = qw| parse_args parse_match_limit select_lines |;

use AMOS7::NTIME           qw| b32_to_ntime |;
use AMOS7::Console::Search ();

##[ arguments ]###############################################################

sub _stamp_ntime {
    my $stamp = shift // return undef;
    return undef if $stamp !~ m|^[A-Z2-7]{4,26}$|;
    return b32_to_ntime($stamp);
}

## ':<n>:' at the start -> [ match count, remaining pattern, error ]        ##
sub parse_match_limit {
    my $text = shift // '';
    return ( undef, $text, undef ) if $text !~ s|^:(\d+):||;
    my $last = $1;
    return ( undef, undef, 'match count must be greater than zero' )
        if $last < 1;
    $text =~ s|^\s+||;
    return ( $last, $text, undef );
}

## console-search words -> options, the remaining words are the pattern     ##
sub parse_args {
    my $text  = shift // '';
    my %known = map { $ARG => TRUE } qw| from to around window level |;
    my ( %opt, @words );
    my $peel = TRUE;

    foreach my $word ( split( m| |, $text ) ) {
        if ( $peel and $word eq '--' ) {
            $peel = FALSE;
            next;
        }
        if ( $peel and $word =~ m|^:(\d+):(.*)$|s ) {
            $opt{'last'} = $1;
            push( @words, $2 ) if length $2;
            next;
        }
        if ( $peel and $word =~ m{^(level)([<>]=.*)$} ) {
            $opt{$1} = $2;
            next;
        }
        if ( $peel and $word =~ m|^([a-z][a-z-]*)=(.*)$| and $known{$1} ) {
            $opt{$1} = $2;
            next;
        }
        push( @words, $word );
    }
    my $pattern = join( ' ', @words );
    $pattern =~ s|^\s+||;
    $pattern =~ s|\s+$||;
    $opt{'pattern'} = $pattern;

    return { error => 'match count must be greater than zero' }
        if defined $opt{'last'} and $opt{'last'} < 1;
    return { error => 'window= needs around=' }
        if defined $opt{'window'} and not defined $opt{'around'};
    return { error => 'around= cannot be combined with from= or to=' }
        if defined $opt{'around'}
        and grep { defined $opt{$ARG} } qw| from to |;
    return { error => 'window must be a non-negative integer' }
        if defined $opt{'window'} and $opt{'window'} !~ m|^\d+$|;
    $opt{'window'} //= 3;

    foreach my $edge (qw| from to around |) {
        my $stamp = $opt{$edge} // next;
        $opt{"${edge}_ntime"} = _stamp_ntime($stamp)
            // return { error => "not an ntime-b32 : $stamp" };
    }
    if ( length( $opt{'level'} // '' ) ) {
        $opt{'level_range'}
            = AMOS7::Console::Search::level_range( $opt{'level'} )
            // return { error => "invalid level : $opt{'level'}" };
    } elsif ( defined $opt{'level'} ) {
        return { error => 'invalid level : empty specification' };
    }
    return \%opt;
}

##[ selection ]###############################################################

sub _record {
    my $line = shift // '';
    my ( $stamp, $level ) = $line =~ m{^(\S+) (\d+)(?:\s|$)};
    return {
        line  => $line,
        ntime => defined $stamp ? _stamp_ntime($stamp) : undef,
        level => $level,
    };
}

sub _lower_bound {
    my ( $records, $target ) = @ARG;
    my ( $low,     $high )   = ( 0, scalar @{$records} );
    while ( $low < $high ) {
        my $middle = int( ( $low + $high ) / 2 );
        my $ntime  = $records->[$middle]{'ntime'};
        if ( not defined $ntime or $ntime < $target ) { $low = $middle + 1 }
        else                                          { $high = $middle }
    }
    return $low;
}

## options from parse_args, plus pattern_re and overrun -> selected lines   ##
sub select_lines {
    my ( $lines, %opt ) = @ARG;
    return { error => 'buffer data must be an array' }
        if ref $lines ne qw| ARRAY |;
    my @records = map { _record($ARG) } @{$lines};
    my ( $first, $last ) = ( 0, $#records );
    my $before_oldest = FALSE;

    if ( defined $opt{'around_ntime'} and @records ) {
        my $target = $opt{'around_ntime'};
        my $center = _lower_bound( \@records, $target );
        if ( $center >= @records ) {
            $center = $#records;
        } elsif ( $records[$center]{'ntime'} > $target and $center > 0 ) {
            my $before = $records[ $center - 1 ]{'ntime'};
            $center--
                if not defined $records[$center]{'ntime'}
                or not defined $before
                or $target - $before <= $records[$center]{'ntime'} - $target;
        }
        $first         = $center - $opt{'window'};
        $last          = $center + $opt{'window'};
        $before_oldest = TRUE      if $first < 0;
        $first         = 0         if $first < 0;
        $last          = $#records if $last > $#records;
    } else {
        $first = _lower_bound( \@records, $opt{'from_ntime'} )
            if defined $opt{'from_ntime'};
        $last = _lower_bound( \@records, $opt{'to_ntime'} ) - 1
            if defined $opt{'to_ntime'};
        $before_oldest = TRUE
            if defined $opt{'from_ntime'}
            and @records
            and defined $records[0]{'ntime'}
            and $opt{'from_ntime'} < $records[0]{'ntime'};
    }

    my @selected;
    if ( $first <= $last ) {
        foreach my $record ( @records[ $first .. $last ] ) {
            if ( defined $opt{'level_range'} ) {
                my $range = $opt{'level_range'};
                next
                    if not defined $record->{'level'}
                    or $record->{'level'} < $range->[0]
                    or $record->{'level'} > $range->[1];
            }
            next
                if defined $opt{'pattern_re'}
                and $record->{'line'} !~ $opt{'pattern_re'};
            push( @selected, $record->{'line'} );
        }
    }
    splice( @selected, 0, @selected - $opt{'last'} )
        if defined $opt{'last'} and @selected > $opt{'last'};

    return {
        lines         => \@selected,
        before_oldest => $before_oldest,
        overrun       => $opt{'overrun'} // 0,
    };
}

1;

#,,..,...,..,,.,,,,,,,.,.,...,.,,,.,,,..,,...,..,,...,...,.,,,,,.,,.,,,..,,,.,
#F64WE7JXE37W7SNX7KCOP5N6AV5OXIH76SZFOXWP6UO7QHM67UTQZ6OA4LO72BAT7B75G7VU6DNQO
#\\\|JJ3NLLDLYF7DIKZM2ZYT5BOC67J7M6LWOYVUAIBZPTTOEZDJYBD \ / AMOS7 \ YOURUM ::
#\[7]S6YIXOWCZPFQDEAC7SHIB2BC5HRQZV72AOA3DICNVX6K73BMMCAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
