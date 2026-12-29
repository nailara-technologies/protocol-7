#!/usr/bin/env perl

## brief 125 : ntime-b32 as the correlation id. AMOS7::Console::Resolve   ##
## over fixture sources [ notes store, console, p7-log plain + xz ],      ##
## bin/todo add -reference \ reference \ unreference \ show \ list marker ##
## and bin/console-search -stamp                                          ##

use v5.32;
use utf8;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempdir |;
use File::Copy            qw| copy |;
use FindBin               qw| $RealBin |;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::NTIME            qw| ntime_to_b32 b32_to_ntime |;
use AMOS7::Console::Resolve ();

binmode( Test::More->builder->$ARG, ':encoding(UTF-8)' )
    for qw| output failure_output todo_output |;

my $fixture = catfile( $root, qw| bin dev tests data console-resolve | );
my $base    = 3300000000000;
my $n1      = ntime_to_b32("$base.5123");                      ## open note ##
my $n2      = ntime_to_b32( ( $base - 4200 * 600 ) . '.25' );  ## archived ##
my $exact   = ntime_to_b32( ( $base + 4200 * 120 ) . '.75' );
my $integer = ntime_to_b32( $base + 4200 * 240 );
my $missing = ntime_to_b32( $base + 4200 * 86400 * 13 );
is( $n1, '4CC3VT6QACCMU4Y', 'fixture stamps as generated' );

## the fixture times lie ahead : log mtimes must not end before them ##
my $tmp  = tempdir( CLEANUP => 1 );
my $logs = catfile( $tmp, 'logs' );
mkdir($logs) or die $OS_ERROR;
my $future = int( AMOS7::NTIME::ntime_to_unix( $base + 4200 * 86400 * 30 ) );
foreach my $name (qw| host-a.v7-zenki.zenka.log host-b.tts.zenka.log |) {
    copy( catfile( $fixture, $name ), catfile( $logs, $name ) ) or die;
    utime( $future, $future, catfile( $logs, $name ) );
}

my %src = (
    notes_path   => catfile( $fixture, 'console-notes' ),
    console_path => catfile( $fixture, 'HOSTAAA' ),
    log_dir      => $logs,
);

sub places {
    my ( $result, $source ) = @ARG;
    return [
        map  { $ARG->{'place'} }
        grep { $ARG->{'source'} eq $source } @{ $result->{'records'} }
    ];
}

##[ stamps ]##################################################################

ok( AMOS7::Console::Resolve::valid_stamp($n1),      'a note id is a stamp' );
ok( AMOS7::Console::Resolve::valid_stamp($integer), 'a 10 char stamp too' );
ok( !AMOS7::Console::Resolve::valid_stamp('ABC'),   'a word is not' );
ok( !AMOS7::Console::Resolve::valid_stamp('HELLO'),
    'a decodable word outside the time range is not'
);

##[ resolve : open note ]#####################################################

my $r = AMOS7::Console::Resolve::resolve( %src, stamp => $n1, window => 1 );
ok( !defined $r->{'error'}, 'resolves' );
is_deeply( places( $r, 'note' ), ['note'], 'the note found' );
is_deeply(
    places( $r, 'console' ),
    [qw| window note-line window |],
    'console : note line + window 1'
);
my ($line) = grep { $ARG->{'place'} eq 'note-line' } @{ $r->{'records'} };
like( $line->{'text'}, qr|^note fixture \Q$n1\E|, 'by its visible line' );
my @log = grep { $ARG->{'source'} eq 'p7-log' } @{ $r->{'records'} };
is( $log[0]{'place'}, 'mention', 'p7-log : the note line names the id' );
ok(
    (   grep { $ARG->{'place'} eq 'near' and $ARG->{'text'} =~ m|near line| }
            @log
    ),
    'p7-log : a near line within the drift'
);
ok( !( grep { $ARG->{'text'} =~ m|filler| } @log ),
    'filler lines outside the drift left out'
);
like(
    AMOS7::Console::Resolve::render_record($line),
    qr|^: console HOSTAAA : \d+ : note-line : host-a\.v7-zenki : note |,
    'plain face'
);

##[ archived note, its console gone ]#########################################

$r = AMOS7::Console::Resolve::resolve( %src, stamp => $n2 );
my ($note) = grep { $ARG->{'source'} eq 'note' } @{ $r->{'records'} };
like(
    $note->{'text'},
    qr|closed \Q$n1\E completed : done in the fixture|,
    'archived note found by its id'
);
is( $note->{'position'}, 'notes.archive.completed.older', 'its branch' );
ok( ( grep {m|its console GONEAAA is gone|} @{ $r->{'notices'} } ),
    'its console is gone : said' );
ok( ( grep {m|approximate, nearest note line|} @{ $r->{'notices'} } ),
    'console placed by the nearest note line, marked approximate'
);
ok( ( grep {m|not bracketed|} @{ $r->{'notices'} } ),
    'not bracketed : said' );

##[ exact p7-log stamp -> console by text ]###################################

$r = AMOS7::Console::Resolve::resolve( %src, stamp => $exact, window => 0 );
is_deeply( places( $r, 'note' ), [], 'no note' );
is( ( grep { $ARG->{'source'} eq 'p7-log' } @{ $r->{'records'} } )
        [0]{'place'},
    'exact',
    'an exact p7-log stamp'
);
is_deeply( places( $r, 'console' ),
    ['log-text'], 'console placed by the log text' );

$r = AMOS7::Console::Resolve::resolve( %src, stamp => $integer );
ok(
    (   grep { $ARG->{'place'} eq 'exact' and $ARG->{'text'} =~ m|integer| }
            @{ $r->{'records'} }
    ),
    'a 10 char stamp matches its line'
);

##[ no match ]################################################################

$r = AMOS7::Console::Resolve::resolve( %src, stamp => $missing );
is_deeply( [ grep { $ARG->{'source'} ne 'console' } @{ $r->{'records'} } ],
    [], 'an id with no note and no log line' );

##[ store not readable \ missing ]############################################

$r = AMOS7::Console::Resolve::resolve(
    %src,
    stamp      => $n1,
    notes_path => catfile( $tmp, 'none' )
);
ok( ( grep {m|notes : no store|} @{ $r->{'notices'} } ), 'missing store' );
SKIP: {
    skip 'root reads every file', 1 if $EUID == 0;
    my $locked = catfile( $tmp, 'locked' );
    copy( $src{'notes_path'}, $locked );
    chmod( 0000, $locked );
    $r = AMOS7::Console::Resolve::resolve(
        %src,
        stamp      => $n1,
        notes_path => $locked
    );
    ok( ( grep {m|store not readable|} @{ $r->{'notices'} } ),
        'unreadable store : its own notice, not a no match'
    );
}

##[ xz containment ]##########################################################

SKIP: {
    skip 'no IO::Compress::Xz', 2
        if not eval { require IO::Compress::Xz; TRUE };
    my $open = int( AMOS7::NTIME::ntime_to_unix($base) );
    my $name = "host-b.tts.zenka.containment.$open.4242.1.xz";
    my $xz   = IO::Compress::Xz->new( catfile( $logs, $name ) ) or die;
    $xz->print( ntime_to_b32( ( $base + 4200 * 600 ) . '.5' )
            . " 7654321 1 . contained $ARG\n" )
        for 1 .. 3;
    my $hit = ntime_to_b32( ( $base + 4200 * 601 ) . '.5' );
    $xz->print("$hit 7654321 1 . contained hit\n");
    $xz->close;
    utime( $future, $future, catfile( $logs, $name ) );
    $r = AMOS7::Console::Resolve::resolve( %src, stamp => $hit );
    my ($got) = grep { $ARG->{'place'} eq 'exact' } @{ $r->{'records'} };
    is( $got->{'file'},     $name, 'xz : found in the containment stream' );
    is( $got->{'position'}, 4,     'xz : its line number' );
}

##[ budget ]##################################################################

$r = AMOS7::Console::Resolve::resolve( %src, stamp => $n1, budget => 64 );
ok( $r->{'budget_hit'}, 'budget reached' );
like(
    AMOS7::Console::Resolve::header_line($r),
    qr|\[ budget reached \]|,
    'header says so'
);
$r = AMOS7::Console::Resolve::resolve( %src, stamp => $n1, files => 1 );
ok( $r->{'file_cap_hit'}, 'file cap reached' );

##[ bin/todo ]################################################################

my $todo_file = catfile( $tmp, 'todo.yaml' );
local $ENV{'P7_NOTES_PATH'}   = $src{'notes_path'};
local $ENV{'P7_CONSOLE_PATH'} = $src{'console_path'};
local $ENV{'P7_LOG_DIR'}      = $logs;

sub run_todo {
    my $cmd = join( ' ', map {"'$ARG'"} @ARG );
    my $out = `$^X $root/bin/todo -file $todo_file $cmd 2>&1`;
    utf8::decode($out);
    return ( $CHILD_ERROR >> 8, $out );
}

my ( $rc, $out ) = run_todo(qw| add plain old item |);
is( $rc, 0, 'todo add without references' );
( $rc, $out ) = run_todo( 'add', '-reference', "$n1,$n2", 'referenced item' );
is( $rc, 0, 'todo add -reference' );
( $rc, $out ) = run_todo( 'add', '-reference', 'HELLO', 'bad' );
isnt( $rc, 0, 'a bad reference refused' );

open( my $fh, '<:encoding(UTF-8)', $todo_file ) or die;
my $yaml = join( '', <$fh> );
close($fh);
like(
    $yaml,
    qr|references:\s*\n\s*- \Q$n1\E\s*\n\s*- \Q$n2\E|,
    'stored as a references list'
);
is( () = $yaml =~ m|references|g, 1, 'old item stays without the field' );

( $rc, $out ) = run_todo('list');
my ($id) = $out =~ m|(\S+)\s+·\s+referenced item|;
ok( defined $id, 'listed' );
like( $out, qr|referenced item.*⌖|, 'list marker' );
unlike( $out, qr|plain old item.*⌖|, 'no marker without references' );

( $rc, $out ) = run_todo( 'reference', $id, $exact, $n1 );
is( $rc, 0, 'todo reference' );
( $rc, $out ) = run_todo( 'show', $id );
is( $rc, 0, 'todo show' );
like(
    $out,
    qr|: console HOSTAAA : \d+ : note-line|,
    'show resolves the note line'
);
like( $out, qr|notes\.archive\.completed\.older|,
    'show : the archived note' );
like(
    $out,
    qr|: p7-log host-b\.tts\.zenka\.log : \d+ : exact|,
    'show : the exact log line'
);
is( () = $out =~ m|: resolve : \Q$n1\E|g, 1, 'a reference is stored once' );

( $rc, $out ) = run_todo( 'unreference', $id, $n1, $n2, $exact );
is( $rc, 0, 'todo unreference' );
( $rc, $out ) = run_todo('list');
unlike( $out, qr|⌖|, 'no references left, no marker' );
( $rc, $out ) = run_todo( 'unreference', $id, $n1 );
isnt( $rc, 0, 'unreference of a missing reference fails' );

##[ bin/console-search -stamp ]###############################################

$out
    = `$^X $root/bin/console-search -file $src{'console_path'} -stamp $n1 2>&1`;
is( $CHILD_ERROR >> 8, 0, 'console-search -stamp' );
like( $out, qr|^: console-search : \Q$n1\E : |, 'its header' );
like( $out, qr|note-line|,                      'its note line' );
`$^X $root/bin/console-search -stamp ABC 2>&1`;
is( $CHILD_ERROR >> 8, 2, 'a bad stamp : exit 2' );

done_testing();

#,,..,,,.,.,.,,,,,...,...,,,,,,,.,.,.,,,,,..,,..,,...,..,,...,,..,,..,,,,,,..,
#B2PLPT4ANDC2UYJT4N7VY3NODGTPXCKLGOE5E5RXZUK42GAG6V7DRDSSOMNUQKDAKFTI2BRRW6U7W
#\\\|CQSX6GSZZJGXMOKJTTBX62LE6Z5X5H7FXK5YH5IHS5JWDAFDW6O \ / AMOS7 \ YOURUM ::
#\[7]AEW6Q5FCLILPR65DRKSBI2PWQ53GHYSAPMKVJ62P3UY32FJTFUAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
