package AMOS7::Prompt::Editor;
our $VERSION = qw| AMOS7::Prompt::Editor-VERSION.232TANA |;

## the gtk-free part of bin/p7-prompt : resolve answers, prompt assembly, ##
## the invoke-web.generate line, reply \ queue parsing, render states and ##
## the native prompt history per model base                               ##

use v5.32;
use strict;
use warnings;
use utf8;
use English;
use Encode     qw| encode decode |;
use File::Path qw| make_path |;

use Exporter;
use base qw| Exporter |;

our @EXPORT_OK = qw|
    parse_resolve assemble flat same_as_resolved generate_line
    parse_generate_reply parse_queue item_state new_seed next_interval
    derive_body valid_base valid_name history_path history_read
    history_add history_write history_set default_sections
    edit_body flat_body
    |;

use constant { TRUE => 5, FALSE => 0 };

## the sections of the owner's qwen prompts : a new prompt starts here ##
sub default_sections {
    return qw| style quality scene character composition |;
}

sub valid_base {
    my $base = shift // '';
    return $base =~ m|\A[a-z0-9][a-z0-9._-]{0,60}\z| ? TRUE : FALSE;
}

## the prompt-template.valid_name shape [ dotted, lowercase ] ##
sub valid_name {
    my $name = shift // '';
    return $name =~ m|\A[a-z0-9][a-z0-9_-]*(?:\.[a-z0-9][a-z0-9_-]*)*\z|
        && length $name <= 120 ? TRUE : FALSE;
}

## invoke-web.prompt-resolve output -> { text name revision order chain ##
## sections } | { error }                                               ##
sub parse_resolve {
    my ( $mode, $text ) = @ARG;
    $text //= '';
    if ( ( $mode // '' ) !~ m{\A(?:true|size)\z} ) {
        $text =~ s{\s+}{ }g;
        $text =~ s{\A\s+|\s+\z}{}g;
        return { 'error' => length $text ? $text : 'no answer' };
    }
    my ( $prompt, $rest ) = split m{\n\n(?=template : )}, $text, 2;
    return { 'error' => 'no template line in the answer' }
        if not defined $rest;
    my %r = (
        'text'     => $prompt,
        'order'    => [],
        'chain'    => [],
        'sections' => {},
        'vars'     => {}
    );
    foreach my $line ( split m{\r?\n}, $rest ) {
        if ( $line =~ m{\Atemplate : (\S+)\@(\S+)\s*\z} ) {
            @r{qw| name revision |} = ( $1, $2 );
        } elsif ( $line =~ m{\Achain\s+: (\S+)\s*\z} ) {
            push $r{'chain'}->@*, $1;
        } elsif ( $line =~ m{\Asection\.([^\s=]+) = ?(.*)\z} ) {
            push $r{'order'}->@*, $1;
            $r{'sections'}->{$1} = $2;
        } elsif ( $line =~ m{\Avar\.([^\s=]+) = ?(.*)\z} ) {
            $r{'vars'}->{$1} = $2;
        }
    }
    return { 'error' => 'no template line in the answer' }
        if not defined $r{'name'};
    return \%r;
}

## sections in order, {var} filled in one pass, empty parts left out, ##
## joined with ', ' [ as prompt-template.resolve ]                    ##
sub assemble {
    my ( $order, $sections, $vars ) = @ARG;
    $vars //= {};
    my ( @parts, @missing, %seen );
    foreach my $s (@$order) {
        my $part = $sections->{$s} // '';
        $part =~ s{\A\s+|\s+\z}{}g;
        $part =~ s{\{([a-z][a-z0-9_-]*)\}}{
            exists $vars->{$1} ? $vars->{$1}
                : do { push @missing, $1 if not $seen{$1}++ ; "{$1}" }
        }ge;
        push @parts, $part if length $part;
    }
    return ( join( ', ', @parts ), \@missing );
}

## one line for the wire : invoke-web.generate takes the rest of the line ##
## as prompt, a linebreak would turn the p7c call into a body             ##
sub flat {
    my $text = shift // '';
    $text =~ s{\s+}{ }g;
    $text =~ s{\A | \z}{}g;
    return $text;
}

## the edited sections still are the resolved template : only then a render ##
## may name template=<name>@<revision>                                      ##
sub same_as_resolved {
    my ( $resolved, $order, $sections ) = @ARG;
    return FALSE
        if ref $resolved ne qw| HASH |
        or not defined $resolved->{'name'};
    my @want = grep { length flat( $resolved->{'sections'}->{$ARG} ) }
        $resolved->{'order'}->@*;
    my @have = grep { length flat( $sections->{$ARG} ) } @$order;
    return FALSE if "@want" ne "@have";
    foreach my $s (@want) {
        return FALSE
            if flat( $resolved->{'sections'}->{$s} ) ne
            flat( $sections->{$s} );
    }
    return TRUE;
}

## { base key hash name width height steps seed template prompt } -> ( line ##
## ) | ( undef, error )                                                     ##
sub generate_line {
    my $p = shift;
    return ( undef, 'invalid model base' ) if not valid_base( $p->{'base'} );
    my $prompt = flat( $p->{'prompt'} );
    return ( undef, 'empty prompt' ) if not length $prompt;
    my @args = ("base=$p->{'base'}");
    if ( length( $p->{'key'} // '' ) ) {
        foreach my $k (qw| key hash name |) {
            my $v = $p->{$k} // '';
            return ( undef, "model $k missing or holds spaces" )
                if $v !~ m|\A\S{1,200}\z|;
            push @args, "$k=$v";
        }
    }
    foreach my $k (qw| width height steps seed |) {
        next if not defined $p->{$k} or not length $p->{$k};
        return ( undef, "invalid $k" ) if $p->{$k} !~ m|\A\d{1,10}\z|;
        push @args, "$k=$p->{$k}";
    }
    if ( defined $p->{'template'} ) {
        return ( undef, 'invalid template reference' )
            if $p->{'template'}
            !~ m|\A[a-z0-9][a-z0-9_.-]{0,119}\@[A-Za-z0-9]{1,80}\z|;
        push @args, "template=$p->{'template'}";
    }
    return ( join( ' ', @args ) . " prompt=$prompt" );
}

## generate answer -> { state => queued, item, batch } | { state => unknown ##
## } | { state => failed }, always with a one-line text                     ##
sub parse_generate_reply {
    my ( $mode, $text ) = @ARG;
    $text = flat($text);
    if ( ( $mode // '' ) =~ m{\A(?:true|size)\z}
        and $text =~ m{queued \[item:(\d+)(?:\s+batch:([\w-]+))?\]} ) {
        return {
            'state' => qw| queued |,
            'item'  => $1,
            'batch' => $2 // '-',
            'text'  => $text
        };
    }
    ## submit unknown : the enqueue may have happened, the same line again  ##
    ## is adopted by invoke-web's fingerprint, a new seed would queue twice ##
    return { 'state' => qw| unknown |, 'text' => $text }
        if $text =~ m{\A(?:submit failed : )?submit unknown};
    return {
        'state' => qw| failed |,
        'text'  => length $text ? $text : 'no answer'
    };
}

## invoke-web.queue output -> { processor processing pending running item } ##
sub parse_queue {
    my $text = shift // '';
    my %q;
    $q{'processor'} = $1 if $text =~ m{^processor : (\w+)}m;
    $q{'processing'}
        = $text =~ m{^processor : \w+ \[ processing \]}m ? TRUE : FALSE;
    $q{'pending'} = $1 if $text =~ m{^pending\s+: (\d+)}m;
    ( $q{'running'}, $q{'item'} ) = ( $1, $2 )
        if $text =~ m{^running\s+: (\d+) \[ item (\S+) \]}m;
    $q{'item'} = undef if defined $q{'item'} and $q{'item'} !~ m{\A\d+\z};
    return defined $q{'processor'} ? \%q : undef;
}

## the state of one queued item from a queue snapshot : rendering \ queued  ##
## \ paused \ ended [ the queue went empty without a done line ] -- ended   ##
## needs two snapshots in a row, never one, and a late done line still wins ##
## in the caller                                                            ##
sub item_state {
    my ( $item, $q, $track ) = @ARG;
    $track //= {};
    return qw| unknown | if ref $q ne qw| HASH |;
    if ( defined $q->{'item'} and $q->{'item'} == $item ) {
        $track->{'gone'} = 0;
        return $q->{'processor'} eq qw| paused |
            ? qw| paused |
            : qw| rendering |;
    }
    ## item ids are no execution order [ queue-front \ queue-order ] : gone ##
    ## only when nothing runs and nothing waits                             ##
    my $gone = ( not defined $q->{'item'} and not $q->{'pending'} );
    if ( not $gone ) {
        $track->{'gone'} = 0;
        return $q->{'processor'} eq qw| paused |
            ? qw| paused |
            : qw| queued |;
    }
    return ++$track->{'gone'} >= 2 ? qw| ended | : qw| queued |;
}

## always an explicit seed : a render is reproducible from history ##
sub new_seed { return int rand 4294967296 }

## the non-linear rhythm of base.interval.next                             ##
## [ base.interval.rhythm .non-linear ] for a standalone script : start, x ##
## factor, jittered cap, never a round 10 minutes                          ##
sub next_interval {
    my ( $state, $cfg, $reset ) = @ARG;
    $cfg //= {};
    my $start  = $cfg->{'start'}      // 0.77;
    my $factor = $cfg->{'factor'}     // 1.2;
    my $cap    = $cfg->{'cap'}        // 40;
    my $jitter = $cfg->{'cap_jitter'} // 4;
    $factor = 1.01 if $factor <= 1;
    if ( $reset or not defined $state->{'current'} ) {
        $state->{'current'}   = $start;
        $state->{'cap_value'} = $cap + rand $jitter;
    }
    my $value = $state->{'current'};
    $value = $state->{'cap_value'} if $value > $state->{'cap_value'};
    my $grown = $state->{'current'} * $factor;
    $state->{'current'}
        = $grown > $state->{'cap_value'} ? $state->{'cap_value'} : $grown;
    $value = 780 if abs( $value - 600 ) < 0.0005;
    $state->{'last'} = $value;
    return $value;
}

## a derived template : parent + the sections that differ + order ##
sub derive_body {
    my ( $parent, $resolved, $order, $sections, $descr ) = @ARG;
    my @lines;
    push @lines, 'descr = ' . flat($descr) if length flat($descr);
    push @lines, "parent = $parent";
    my %from = ref $resolved eq qw| HASH | ? $resolved->{'sections'}->%* : ();
    my @kept = grep { length flat( $sections->{$ARG} ) } @$order;
    push @lines, "order = @kept" if @kept;
    foreach my $s (@kept) {
        next
            if exists $from{$s}
            and flat( $from{$s} ) eq flat( $sections->{$s} );
        push @lines, "section.$s = " . flat( $sections->{$s} );
    }
    ## a parent section emptied here : an empty own section wins ##
    foreach my $s ( sort keys %from ) {
        next if grep { $ARG eq $s } @kept;
        push @lines, "section.$s =" if length flat( $from{$s} );
    }
    return join( "\n", @lines ) . "\n";
}

## history : one native file per base in the user's state dir ##
sub history_path {
    my ( $dir, $base ) = @ARG;
    return undef if not valid_base($base) or not length( $dir // '' );
    return "$dir/history.$base.p7";
}

my $escape = sub {
    my $v = shift // '';
    $v =~ s{\\}{\\\\}g;
    $v =~ s{\r?\n}{\\n}g;
    $v =~ s{\t}{\\t}g;
    return $v;
};
my $unescape = sub {
    my $v = shift // '';
    $v =~ s{\\(\\|n|t)}{ $1 eq 'n' ? "\n" : $1 eq 't' ? "\t" : '\\' }ge;
    return $v;
};

my @SCALAR_KEYS
    = qw| at template seed seed_mode steps width height model item vars |;

## entries oldest first, each { at template seed .. order => [ ] sections ##
## => { } } a damaged line is skipped, never the whole file               ##
sub history_read {
    my $path = shift;
    my @entries;
    return \@entries if not defined $path or not -f $path;
    open( my $fh, '<:raw', $path )        or return \@entries;
    my $current;
    while ( my $line = <$fh> ) {
        $line = eval { decode( 'UTF-8', $line, Encode::FB_CROAK ) } // next;
        $line =~ s{\r?\n\z}{};
        next if $line =~ m{\A\s*(?:#|\z)};
        if ( $line =~ m{\Aentry = (\d+)\s*\z} ) {
            push @entries, $current if defined $current;
            $current = { 'at' => $1, 'order' => [], 'sections' => {} };
            next;
        }
        next if not defined $current;
        if ( $line =~ m|\Asection\.([a-z][a-z0-9_-]{0,40}) = ?(.*)\z| ) {
            push $current->{'order'}->@*, $1
                if not exists $current->{'sections'}->{$1};
            $current->{'sections'}->{$1} = $unescape->($2);
        } elsif ( $line =~ m{\A([a-z_]+) = ?(.*)\z}
            and grep { $ARG eq $1 } @SCALAR_KEYS ) {
            $current->{$1} = $unescape->($2) if $1 ne 'at';
        }
    }
    push @entries, $current if defined $current;
    close $fh;
    return \@entries;
}

sub history_write {
    my ( $path, $entries ) = @ARG;
    return FALSE if not defined $path;
    ( my $dir = $path ) =~ s{/[^/]+\z}{};
    eval { make_path( $dir, { 'mode' => 0700 } ) } if not -d $dir;
    my $text = "## p7-prompt history [ newest last ] ##\n";
    foreach my $e (@$entries) {
        $text .= sprintf "entry = %s\n", $e->{'at'} // 0;
        foreach my $k ( grep { $ARG ne 'at' } @SCALAR_KEYS ) {
            next if not defined $e->{$k} or not length $e->{$k};
            $text .= sprintf "%s = %s\n", $k, $escape->( $e->{$k} );
        }
        foreach my $s ( $e->{'order'}->@* ) {
            next if $s !~ m|\A[a-z][a-z0-9_-]{0,40}\z|;
            $text .= sprintf "section.%s = %s\n", $s,
                $escape->( $e->{'sections'}->{$s} );
        }
    }
    my $temporary = "$path.$PID.new";
    open( my $fh, '>:raw', $temporary ) or return FALSE;
    my $ok = print {$fh} encode( 'UTF-8', $text );
    $ok = close($fh) && $ok;
    if ( not $ok or not rename $temporary, $path ) {
        unlink $temporary;
        return FALSE;
    }
    return TRUE;
}

## append an entry [ the same prompt again only moves the time ], keep the ##
## newest $cap                                                             ##
sub history_add {
    my ( $path, $entry, $cap ) = @ARG;
    $cap //= 377;
    my $entries = history_read($path);
    my $key     = sub {
        my $e = shift;
        return join "\x1f",
            map { $ARG . '=' . ( $e->{'sections'}->{$ARG} // '' ) }
            $e->{'order'}->@*;
    };
    my $last = $entries->[-1];
    if (    defined $last
        and $key->($last) eq $key->($entry)
        and ( $last->{'seed'} // '' ) eq ( $entry->{'seed'} // '' )
        and not length( $last->{'item'} // '' ) ) {
        pop @$entries;
    }
    push @$entries, $entry;
    splice @$entries, 0, @$entries - $cap if @$entries > $cap;
    return history_write( $path, $entries ) ? $entries : undef;
}

## fill a key of the entry written at <at> [ the item once queued ] ##
sub history_set {
    my ( $path, $at, $key, $value ) = @ARG;
    return FALSE if not grep { $ARG eq $key } @SCALAR_KEYS or $key eq 'at';
    my $entries = history_read($path);
    my ($entry) = grep { ( $ARG->{'at'} // '' ) eq $at } reverse @$entries;
    return FALSE if not defined $entry;
    $entry->{$key} = $value;
    return history_write( $path, $entries );
}

## a whole template from the editor : order, sections, var defaults ##
sub flat_body {
    my ( $order, $sections, $vars, $descr ) = @ARG;
    my @kept  = grep { length flat( $sections->{$ARG} ) } @$order;
    my @lines = ( length flat($descr) ? ( 'descr = ' . flat($descr) ) : () );
    push @lines, "order = @kept" if @kept;
    push @lines, "section.$ARG = " . flat( $sections->{$ARG} ) for @kept;
    push @lines, "var.$ARG = " . flat( $vars->{$ARG} )
        for sort grep {m{\A[a-z][a-z0-9_-]*\z}} keys %{ $vars // {} };
    return join( "\n", @lines ) . "\n";
}

## save over the loaded template itself : its own file text keeps descr \ ##
## parent \ include \ var \ comments, only changed section lines are      ##
## replaced [ continuations included ], inherited ones changed here are   ##
## appended as own sections, order follows                                ##
sub edit_body {
    my ( $file_text, $resolved, $order, $sections ) = @ARG;
    my @units;    ## logical lines : [ raw text, key ] ##
    my $raw = '';
    foreach my $line ( split m{\n}, $file_text // '' ) {
        $raw .= ( length $raw ? "\n" : '' ) . $line;
        next if $line =~ m{\\[ \t]*\r?\z};
        my ($key) = $raw =~ m{\A\s*([a-z][a-z0-9_.-]*)\s*=};
        $key = undef if $raw =~ m{\A\s*#};
        push @units, [ $raw, $key ];
        $raw = '';
    }
    push @units, [ $raw, undef ] if length $raw;
    my %from = $resolved->{'sections'}->%*;
    my @kept = grep { length flat( $sections->{$ARG} ) } @$order;
    my %want = map  { $ARG => flat( $sections->{$ARG} ) } @kept;
    my ( %done, $order_seen );
    my $same_order = "@kept" eq join ' ',
        grep { length flat( $from{$ARG} ) } $resolved->{'order'}->@*;
    foreach my $u (@units) {
        my $key = $u->[1] // next;
        if ( $key =~ m{\Asection\.([a-z][a-z0-9_-]*)\z} ) {
            my $s = $1;
            $done{$s} = 1;
            my $now = $want{$s} // '';
            next if $now eq flat( $from{$s} );
            $u->[0] = length $now ? "section.$s = $now" : "section.$s =";
        } elsif ( $key eq 'order' ) {
            $order_seen = 1;
            $u->[0] = "order = @kept" if not $same_order;
        }
    }
    my @add;
    push @add, "order = @kept"
        if not $order_seen
        and not $same_order
        and @kept;
    foreach my $s (@kept) {
        next if $done{$s} or $want{$s} eq flat( $from{$s} );
        push @add, "section.$s = $want{$s}";
    }
    foreach my $s ( sort keys %from ) {
        next if $done{$s} or exists $want{$s} or not length flat( $from{$s} );
        push @add, "section.$s =";
    }
    return join( "\n", ( map { $ARG->[0] } @units ), @add ) . "\n";
}

1;

#,,,.,,.,,,..,.,,,...,.,,,..,,..,,,..,.,,,,,,,..,,...,...,,..,.,,,..,,.,.,.,,,
#LOFWF7HTFEIKDT4ZL35L75STNNR53SHIKONIINZE5REYKY7JZQNAYTCGZ2WOWQCYPQPYPFJOYV7J4
#\\\|4ILK2ZRMD672IGEDXMFZMN3RNQDTAXXI4KL5XFTTDBOHYTZW4J4 \ / AMOS7 \ YOURUM ::
#\[7]G2BMMDI6X3OOZSOUG2GIFAV7T46GRHK6E3N7TR52HZWVRFCA3YBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
