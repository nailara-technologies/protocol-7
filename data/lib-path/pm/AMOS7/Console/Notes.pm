## [:< ##

package AMOS7::Console::Notes;    ###########################################

## console notes : marks in the combined console that carry a text and outlive
## their console. one note = an ntime-b32 id, a name, a dotted branch
## [ notes.<name> by default ], the console id + byte position it marks, the
## caller and an optional one line text. closing a note archives it
## [ notes.archive.<kind>.<its branch> ], nothing is ever deleted.
##
## the store is plain native lines, one record line + optional text lines per
## note, written by v7-zenki only
## [ src/v7-zenki.cmd.console-note \ console-notes ]. never read it with the
## p7 config loader : free text stays data. pure functions here, no state, no
## json.
##
## <id> name=<name> branch=<branch> console=<id> pos=<n> caller=<word>
## [ closed=<ntime-b32> kind=<kind> origin=<branch> ]  <id> text <one line>
## <id> resolution <one line>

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

our $VERSION = qw| AMOS7::Console::Notes-VERSION.YT4445Y |;

@EXPORT_OK = qw|
    parse_store format_store clean_text valid_name valid_branch
    add_note find_note select_notes archive_note branch_note render_note
    |;

our $TEXT_MAX = 377;    ## characters of a text \ resolution line ##
our @KINDS    = qw| bug-fixed completed superseded dropped obsolete |;
our %RESERVED = map { $ARG => TRUE } qw| archive branch notes |;

my @FIELDS = qw| name branch console pos caller closed kind origin |;

##[ store ]###################################################################

## store text -> notes [ file order = oldest first ] ##
sub parse_store {
    my $text = shift // '';
    my ( @notes, %by_id );
    foreach my $line ( split( m|\n|, $text ) ) {
        next if $line !~ m|^([A-Z2-7]{4,26}) (.*)\z|;
        my ( $id, $rest ) = ( $1, $2 );
        if ( $rest =~ m{^(text|resolution) (.*)\z} ) {
            my $note = $by_id{$id} // next;
            $note->{$1} = $2;
            next;
        }
        my %note = ( id => $id );
        foreach my $pair ( split( m| |, $rest ) ) {
            next           if $pair !~ m|^([a-z]+)=(\S*)$|;
            $note{$1} = $2 if grep { $ARG eq $1 } @FIELDS;
        }
        next if not defined $note{'branch'};
        if ( my $old = $by_id{$id} ) {    ## a later record line wins ##
            %{$old} = ( %{$old}, %note );
            next;
        }
        $by_id{$id} = \%note;
        push( @notes, \%note );
    }
    return \@notes;
}

## notes -> store text ##
sub format_store {
    my $notes = shift // [];
    my $out   = '';
    foreach my $note ( @{$notes} ) {
        $out .= join( ' ',
            $note->{'id'},
            map {"$ARG=$note->{$ARG}"}
                grep { length( $note->{$ARG} // '' ) } @FIELDS ) . "\n";
        foreach my $key (qw| text resolution |) {
            $out .= "$note->{'id'} $key $note->{$key}\n"
                if length( $note->{$key} // '' );
        }
    }
    return $out;
}

##[ words ]###################################################################

## one line, no escapes \ control characters, bounded ##
sub clean_text {
    my $text = shift // return '';
    $text =~ s|\e\[[0-9;?]*[\x40-\x7e]||g;
    $text =~ s|[\x00-\x1f\x7f]| |g;
    $text =~ s|\s+| |g;
    $text =~ s|^ ||;
    $text =~ s| $||;
    $text = substr( $text, 0, $TEXT_MAX ) if length $text > $TEXT_MAX;
    return $text;
}

## a note name : lowercase [ never an ntime-b32 id ], not reserved ##
sub valid_name {
    my $name = shift // return FALSE;
    return FALSE if $name !~ m|^[a-z][a-z0-9_-]{0,47}$|;
    return FALSE if $RESERVED{$name};
    return TRUE;
}

sub valid_branch {
    my $branch = shift // return FALSE;
    return FALSE if $branch !~ m|^notes(\.[a-z0-9][a-z0-9_-]{0,47}){1,13}$|;
    return FALSE if $branch =~ m|^notes\.archive(\.\|$)|;
    return TRUE;
}

##[ changes ]#################################################################

## add a note  fields : id, name, console, pos, caller, text ##
sub add_note {
    my ( $notes, %field ) = @ARG;
    return ( undef, 'not a note name' ) if not valid_name( $field{'name'} );
    return ( undef, 'no id' )
        if ( $field{'id'} // '' ) !~ m|^[A-Z2-7]{4,26}$|;
    return ( undef, 'id exists' ) if find_note( $notes, $field{'id'} );
    my %note = (
        id      => $field{'id'},
        name    => $field{'name'},
        branch  => "notes.$field{'name'}",
        console => $field{'console'} // '-',
        pos     => $field{'pos'}     // 0,
        caller  => _word( $field{'caller'} ),
        text    => clean_text( $field{'text'} ),
    );
    push( @{$notes}, \%note );
    return ( \%note, undef );
}

sub _word {
    my $word = shift // return '-';
    $word =~ s|[^\w.:@-]|_|g;
    return length $word ? substr( $word, 0, 96 ) : '-';
}

sub find_note {
    my ( $notes, $id ) = @ARG;
    return undef if not defined $id;
    foreach my $note ( @{ $notes // [] } ) {
        return $note if $note->{'id'} eq $id;
    }
    return undef;
}

## close a note : archived under notes.archive.<kind>.<its branch> ##
sub archive_note {
    my ( $notes, $id, $kind, $closed, $resolution, $kinds ) = @ARG;
    my %known = map { $ARG => TRUE } @{ $kinds // \@KINDS };
    my $note  = find_note( $notes, $id ) // return ( undef, 'no such note' );
    return ( undef, 'already archived' ) if defined $note->{'closed'};
    return ( undef,
        'unknown kind : ' . join( ' \ ', @{ $kinds // \@KINDS } ) )
        if not defined $kind
        or not $known{$kind};
    ( my $rest = $note->{'branch'} ) =~ s|^notes\.||;
    $note->{'origin'}     = $note->{'branch'};
    $note->{'branch'}     = "notes.archive.$kind.$rest";
    $note->{'closed'}     = $closed;
    $note->{'kind'}       = $kind;
    $note->{'resolution'} = clean_text($resolution)
        if length( $resolution // '' );
    return ( $note, undef );
}

## move a note under another branch [ its id stays ] ##
sub branch_note {
    my ( $notes, $id, $branch ) = @ARG;
    my $note = find_note( $notes, $id ) // return ( undef, 'no such note' );
    return ( undef, 'archived notes keep their branch' )
        if defined $note->{'closed'};
    return ( undef, 'not a branch [ notes.<word>.. ]' )
        if not valid_branch($branch);
    $note->{'branch'} = $branch;
    return ( $note, undef );
}

##[ listing ]#################################################################

## notes newest first  opt : selector                                    ##
## [ a name, an id, a branch, 'archive', 'archive.<kind>' ], begin [     ##
## ntime-b32 : that one and newer, needs a numeric order : ntime_of code ##
## ref ], words [ text search, case free ], all [ archived notes too ]   ##
sub select_notes {
    my ( $notes, %opt ) = @ARG;
    my $selector = $opt{'selector'} // '';
    my $archive  = $selector =~ m|^archive(\.\|$)| ? TRUE : FALSE;
    $selector = "notes.$selector" if $archive;
    my $begin;
    if ( length( $opt{'begin'} // '' )
        and ref $opt{'ntime_of'} eq qw| CODE | ) {
        $begin = $opt{'ntime_of'}->( $opt{'begin'} )
            // return ( undef, 'begin : not an ntime-b32' );
    }
    my @words = map {lc} grep {length} split( m|\s+|, $opt{'words'} // '' );

    my @out;
    foreach my $note ( reverse @{ $notes // [] } ) {
        my $closed = defined $note->{'closed'};
        ## an exact id finds its note wherever it is, archived too ##
        if ( length $selector and $selector eq $note->{'id'} ) {
            push( @out, $note );
            next;
        }
        if ($archive) {
            next if not $closed;
            next
                if $note->{'branch'} ne $selector
                and index( $note->{'branch'}, "$selector." ) != 0;
        } elsif ( length $selector ) {
            next if $closed and not $opt{'all'};
            next
                if $selector ne $note->{'id'}
                and $selector ne ( $note->{'name'} // '' )
                and $selector ne $note->{'branch'}
                and index( $note->{'branch'}, "$selector." ) != 0;
        } else {
            next if $closed and not $opt{'all'};
        }
        next
            if defined $begin
            and ( $opt{'ntime_of'}->( $note->{'id'} ) // 0 ) < $begin;
        if (@words) {
            my $hay = lc join( ' ',
                map { $note->{$ARG} // '' }
                    qw| name branch text resolution | );
            next if grep { index( $hay, $ARG ) < 0 } @words;
        }
        push( @out, $note );
    }
    return ( \@out, undef );
}

## fixed-shape listing line : id, branch, console [ gone ], caller, text ##
sub render_note {
    my ( $note, %opt ) = @ARG;
    my $console = $note->{'console'} // '-';
    $console .= ' [ gone ]'
        if defined $opt{'live'} and $console ne $opt{'live'};
    my $line = sprintf(
        ': %s : %s : %s : %s : %s',
        $note->{'id'}, $note->{'branch'}, $console,
        $note->{'caller'} // '-',
        length( $note->{'text'} // '' ) ? $note->{'text'} : '-'
    );
    $line .= sprintf(
        ' : closed %s %s%s',
        $note->{'closed'},
        $note->{'kind'} // '-',
        length( $note->{'resolution'} // '' )
        ? " : $note->{'resolution'}"
        : ''
    ) if defined $note->{'closed'};
    return $line;
}

1;

#,,..,,..,...,,..,.,.,.,,,.,.,..,,...,.,.,,..,..,,...,...,..,,...,.,,,.,.,.,.,
#C6HNQTSXEGWMCCIOLU2EDYESHNW6OLBUP4KYFUKZLNM7XKSUGLMWXZVYMM6ANIEXCPKEBWD5UTHYE
#\\\|GJMQGE7YDEABKDT4PO6FTOYK6SO76I6IL5TZ3CABDUJPLWHE7TK \ / AMOS7 \ YOURUM ::
#\[7]2FZYIMKKUAJO6UHX4T67QNKNWKSK4K7VKVIM33WOWUB2KYMNBMAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
