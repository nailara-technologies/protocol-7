#!/usr/bin/env perl

## console search, brief 124 : log levels by the palette table, windows,    ##
## start \ note anchors, notes                                              ##
## [ store, newest, by name, by id, archive, branch ], tail over a growing, ##
## a trimmed and a replaced file                                            ##

use v5.32;
use utf8;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;
use Test::More;

our ( %data, %code, %colors );
use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Console::Palette   ();
use AMOS7::Console::Search    ();
use AMOS7::Console::Notes     ();
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

binmode( Test::More->builder->$ARG, ':encoding(UTF-8)' )
    for qw| output failure_output todo_output |;

sub compile_module {
    my $name = shift;
    open( my $fh, '<:encoding(UTF-8)', "$root/src/$name" ) or die $OS_ERROR;
    my $src = join( '', <$fh> );
    close($fh);
    my $perl = p7_syntax__translate($src);
    $code{$name} = eval "no bytes; sub {\n# line 1 \"$name\"\n$perl\n}"
        // die "compile $name : $EVAL_ERROR";
}

##[ palette ]#################################################################

## %colors as bin/Protocol-7 builds it ##
%colors = (
    (   map { $ARG => AMOS7::Console::Palette::sgr($ARG) }
            AMOS7::Console::Palette::names()
    ),
    bold  => "\e[1m",
    reset => "\e[0m",
);
is( $colors{'B02'},        "\e[48;2;9;5;42m",    'B02 as before' );
is( $colors{'p7_fg_0003'}, "\e[38;2;9;170;94m",  'level 0 fg as before' );
is( $colors{'p7_fg_0004'}, "\e[38;2;6;71;195m",  'level 1 fg as before' );
is( $colors{'p7_fg_0001'}, "\e[38;2;38;46;153m", 'level 2 fg as before' );
is( $colors{'p7_fg_0000'}, "\e[38;2;68;39;172m", 'level 3 fg as before' );

## the real base.log.format_entry writes the fixture lines ##
compile_module('base.log.format_entry');

sub prefix {
    my $zenka = shift;
    return sprintf( "%s%s. %s.%-9s .%s",
        $colors{'B02'}, $colors{'p7_fg_0000'}, 'host-a', $zenka,
        $colors{'B00'} );
}

sub entry {
    my ( $level, $zenka, $text ) = @ARG;
    return $code{'base.log.format_entry'}->( $level, $text, prefix($zenka) )
        . "\n";
}

sub early {
    my ( $level, $zenka, $text ) = @ARG;
    return
          prefix($zenka) . ' '
        . $colors{ AMOS7::Console::Palette::early_fg($level) }
        . $text
        . $colors{'reset'} . "\n";
}

foreach my $level ( 0 .. 3, 7 ) {
    my $record = AMOS7::Console::Search::parse_line(
        entry( $level, 'cube', "level $level line" ), 0 );
    is( $record->{'level'},
        $level > 3 ? 3 : $level,
        "level $level read back"
    );
    is( $record->{'text'}, "level $level line", "level $level text" );
}
is( AMOS7::Console::Search::parse_line(
        early( 0, 'cube', 'early error' ), 0
    )->{'level'},
    0,
    'early level 0 line'
);
is( AMOS7::Console::Search::parse_line( early( 1, 'cube', 'early info' ), 0 )
        ->{'level'},
    undef,
    'early level 1 line : unknown'
);
is( AMOS7::Console::Search::parse_line(
        "\e[48;2;9;5;42m\e[38;2;68;39;172m\\ banner \r\n", 0 )->{'level'},
    undef,
    'banner : unknown'
);

is_deeply( AMOS7::Console::Search::level_range('0'), [ 0, 0 ], 'level 0' );
is_deeply( AMOS7::Console::Search::level_range('<=1'), [ 0, 1 ],
    'level <=1' );
is_deeply( AMOS7::Console::Search::level_range('0-1'), [ 0, 1 ],
    'level 0-1' );
is_deeply( AMOS7::Console::Search::level_range('2-'), [ 2, 99 ], 'level 2-' );
is( AMOS7::Console::Search::level_range('x'), undef, 'bad level' );

##[ fixture ]#################################################################

my $dir        = tempdir( CLEANUP => 1 );
my $console_id = 'ABCDEFG';
my $file       = catfile( $dir, $console_id );

my @lines = (
    "\e[48;2;9;5;42m\\ protocol-7 \r\n",                        #  0 banner
    entry( 1, 'tts',      '< awaiting init-code on stdin' ),    #  1 old start
    entry( 0, 'tts',      'old error' ),                        #  2
    entry( 2, 'v7-zenki', 'tts zenka started [ pid : 41 ]' ),   #  3 start
    entry( 1, 'tts',      '< awaiting init-code on stdin' ),    #  4 own start
    early( 0, 'tts', 'early init error' ),                      #  5
    entry( 1, 'cube',     'cube line a' ),                           #  6
    entry( 0, 'tts',      'new error one' ),                         #  7
    entry( 2, 'cube',     'cube line b' ),                           #  8
    entry( 1, 'v7-zenki', 'note look-here 7AAAAAAA first look' ),    #  9
    entry( 3, 'tts',      'tts debug' ),                             # 10
    entry( 1, 'cube',     'cube line c' ),                           # 11
    entry( 1, 'cube',     'cube line d' ),                           # 12
    entry( 0, 'tts',      'new error two' ),                         # 13
    entry( 1, 'v7-zenki', 'note look-here 7BBBBBBB second' ),        # 14
    entry( 1, 'v7-zenki', 'note other 7CCCCCCC' ),                   # 15
    entry( 1, 'tts',      'tts tail line' ),                         # 16
);

sub write_file {
    my ( $path, @content ) = @ARG;
    open( my $fh, '>:raw', $path ) or die $OS_ERROR;
    print {$fh} map { Encode::encode( 'UTF-8', $ARG ) } @content;
    close($fh);
}
require Encode;
write_file( $file, @lines );

my %pos;
{
    my $at = 0;
    foreach my $index ( 0 .. $#lines ) {
        $pos{$index} = $at;
        $at += length Encode::encode( 'UTF-8', $lines[$index] );
    }
}

sub texts {
    [ map { $ARG->{'text'} } @{ shift->{'records'} } ]
}

my $zero = AMOS7::Console::Search::search(
    path  => $file,
    level => '0',
    last  => 50
);
is_deeply(
    texts($zero),
    [ 'old error', 'early init error', 'new error one', 'new error two' ],
    'level=0 : every level 0 line, early ones too'
);
my $upto = AMOS7::Console::Search::search(
    path  => $file,
    level => '<=1',
    zenka => 'cube',
    last  => 50
);
is_deeply(
    texts($upto),
    [ 'cube line a', 'cube line c', 'cube line d' ],
    'level<=1 with a zenka glob'
);

##[ anchors ]#################################################################

my $start = AMOS7::Console::Search::resolve_anchor(
    path => $file,
    spec => 'zenka-start:tts'
);
is( $start->{'pos'}, $pos{4}, 'zenka-start : the newest start line' );

my $after = AMOS7::Console::Search::search(
    path  => $file,
    level => '0',
    zenka => 'tts',
    from  => 'zenka-start:tts',
    last  => 233
);
is_deeply(
    texts($after),
    [ 'early init error', 'new error one', 'new error two' ],
    'all level 0 after a zenka start'
);

my $missing = AMOS7::Console::Search::resolve_anchor(
    path => $file,
    spec => 'zenka-start:nowhere'
);
like( $missing->{'error'}, qr|not in this console|, 'no start : an error' );

{
    my $fallback_file = catfile( $dir, 'HIJKLMN' );
    write_file(
        $fallback_file,
        entry( 1, 'calc', 'instance verification [KEY:ABC]' ),
        entry( 0, 'calc', 'after verify' )
    );
    my $fb = AMOS7::Console::Search::resolve_anchor(
        path => $fallback_file,
        spec => 'zenka-start:calc'
    );
    is( $fb->{'pos'}, 0, 'fallback : instance verification' );
    like( $fb->{'notice'}, qr|instance verification|, 'fallback named' );
}

is( AMOS7::Console::Search::resolve_anchor( path => $file, spec => 'note' )
        ->{'pos'},
    $pos{15},
    'note : the newest mark'
);
is( AMOS7::Console::Search::resolve_anchor(
        path => $file,
        spec => 'note:look-here'
    )->{'pos'},
    $pos{14},
    'note:<name> : the newest of that name'
);
is( AMOS7::Console::Search::resolve_anchor(
        path => $file,
        spec => 'note:7AAAAAAA'
    )->{'pos'},
    $pos{9},
    'note:<ntime-b32> : that one'
);
my $between = AMOS7::Console::Search::search(
    path => $file,
    from => 'note:7AAAAAAA',
    to   => 'note:7BBBBBBB',
    last => 50
);
is( $between->{'records'}[0]{'text'},
    'note look-here 7AAAAAAA first look',
    'from= keeps the note line'
);
is( $between->{'records'}[-1]{'text'}, 'new error two',
    'to= ends before it' );

## a note no longer in the ring : the store decides ##
my @stored = (
    {   id      => '7DDDDDDD',
        name    => 'gone',
        console => $console_id,
        branch  => 'notes.gone'
    },
    {   id      => '7EEEEEEE',
        name    => 'away',
        console => 'QQQQQQQ',
        branch  => 'notes.away'
    },
);
my $trimmed = AMOS7::Console::Search::resolve_anchor(
    path  => $file,
    spec  => 'note:gone',
    notes => \@stored
);
is( $trimmed->{'pos'}, 0, 'trimmed note : from the start' );
like( $trimmed->{'notice'}, qr|trimmed|, 'trimmed note : named' );
like(
    AMOS7::Console::Search::resolve_anchor(
        path  => $file,
        spec  => 'note:away',
        notes => \@stored
    )->{'error'},
    qr|console QQQQQQQ is gone|,
    'note of a gone console : refused'
);

##[ window ]##################################################################

my $win = AMOS7::Console::Search::search(
    path    => $file,
    pattern => 'cube line',
    window  => 1,
    last    => 50
);
is( $win->{'matches'}, 4, 'window : matches count only matches' );
is_deeply(
    [ map { $ARG->{'pos'} } @{ $win->{'records'} } ],
    [ map { $pos{$ARG} } 5 .. 9, 10 .. 13 ],
    'window : overlapping windows merge'
);
is( scalar( grep { $ARG->{'gap_before'} } @{ $win->{'records'} } ),
    0, 'touching windows : one group' );

my $two = AMOS7::Console::Search::search(
    path    => $file,
    pattern => 'error',
    level   => '0',
    window  => 0 + 1,
    last    => 2
);
is( $two->{'matches'}, 2, 'last applies to matches' );
is( scalar( grep { $ARG->{'gap_before'} } @{ $two->{'records'} } ),
    1, 'separate windows : a separator' );
ok( $two->{'last_reached'}, 'last reached is signalled' );
like(
    AMOS7::Console::Search::header_line( $two, last_signal => TRUE ),
    qr|\[ limit 2 reached \]|,
    'limit named in the header'
);

my $zwin = AMOS7::Console::Search::search(
    path         => $file,
    pattern      => 'new error one',
    window       => 1,
    window_zenka => TRUE,
);
is_deeply(
    texts($zwin),
    [ 'early init error', 'new error one', 'tts debug' ],
    'window-zenka : context from the same zenka'
);
ok( $zwin->{'records'}[0]{'context'}, 'context lines marked' );

##[ notes store ]#############################################################

my $notes = [];
my ( $n1, $e1 ) = AMOS7::Console::Notes::add_note(
    $notes,
    id      => '7FFFFFFA',
    name    => 'findings',
    console => $console_id,
    pos     => 13,
    caller  => 'cube:agent:claude',
    text    => "line one\e[1m\nwith : colon"
);
is( $e1,           undef,                   'note added' );
is( $n1->{'text'}, 'line one with : colon', 'text : one clean line' );
my ( undef, $dup ) = AMOS7::Console::Notes::add_note(
    $notes,
    id   => '7FFFFFFA',
    name => 'other'
);
is( $dup, 'id exists', 'ids are unique' );
my ( undef, $bad ) = AMOS7::Console::Notes::add_note(
    $notes,
    id   => '7FFFFFFB',
    name => 'ARCHIVE'
);
ok( defined $bad, 'upper case name refused' );
ok( !AMOS7::Console::Notes::valid_name('archive'), 'reserved name refused' );
AMOS7::Console::Notes::add_note(
    $notes,
    id      => '7FFFFFFC',
    name    => 'findings',
    console => 'ZZZZZZZ',
    text    => 'second'
);

my $back = AMOS7::Console::Notes::parse_store(
    AMOS7::Console::Notes::format_store($notes) );
is_deeply( $back, $notes, 'store round trip' );

my ($newest) = AMOS7::Console::Notes::select_notes($back);
is( $newest->[0]{'id'}, '7FFFFFFC', 'listing : newest first' );
my ($by_text)
    = AMOS7::Console::Notes::select_notes( $back, words => 'COLON' );
is( scalar @{$by_text}, 1, 'text search' );

my ( $closed, $ce )
    = AMOS7::Console::Notes::archive_note( $back, '7FFFFFFA',
    'bug-fixed', '7GGGGGGG', 'fixed in 1234abcd' );
is( $ce, undef, 'archived' );
is( $closed->{'branch'},
    'notes.archive.bu' . 'g-fixed.findings',
    'archive branch'
);
is( $closed->{'origin'}, 'notes.findings', 'original branch kept' );
my ( undef, $kind_error )
    = AMOS7::Console::Notes::archive_note( $back,
    '7FFFFFFC', 'fixed', '7GGGGGGH' );
like( $kind_error, qr|unknown kind|, 'unknown kind refused' );
my ($by_id)
    = AMOS7::Console::Notes::select_notes( $back, selector => '7FFFFFFA' );
is( scalar @{$by_id}, 1, 'an archived note found by its id' );
my ($open) = AMOS7::Console::Notes::select_notes($back);
is( scalar @{$open}, 1, 'archived : out of the default list' );
my ($arch)
    = AMOS7::Console::Notes::select_notes( $back, selector => 'archive' );
is( scalar @{$arch}, 1, 'archive listing' );
my ($arch_kind)
    = AMOS7::Console::Notes::select_notes( $back,
    selector => 'archive.bug-fixed' );
is( scalar @{$arch_kind}, 1, 'archive.<kind> listing' );
my ($all_text) = AMOS7::Console::Notes::select_notes(
    $back,
    words => 'colon',
    all   => TRUE
);
is( scalar @{$all_text}, 1, 'text search includes the archive on request' );

my ( $moved, $me )
    = AMOS7::Console::Notes::branch_note( $back, '7FFFFFFC',
    'notes.zenka.tts.findings' );
is( $me, undef, 'branch : moved' );
is( AMOS7::Console::Notes::find_note( $back, '7FFFFFFC' )->{'branch'},
    'notes.zenka.tts.findings', 'found by id after the move' );
my ($branch_list)
    = AMOS7::Console::Notes::select_notes( $back, selector => 'notes.zenka' );
is( scalar @{$branch_list}, 1, 'a branch lists its notes' );
like(
    AMOS7::Console::Notes::render_note( $moved, live => $console_id ),
    qr|^: 7FFFFFFC : notes\.zenka\.tts\.findings : ZZZZZZZ \[ gone \] |,
    'listing line : fixed shape, gone console named'
);

##[ tail ]####################################################################

my $tail_file = catfile( $dir, 'TAILTST' );
write_file( $tail_file, map { entry( 2, 'cube', "filler $ARG" ) } 1 .. 34 );
my $cursor = AMOS7::Console::Search::tail_open( path => $tail_file );
open( my $append, '>>:raw', $tail_file ) or die;
$append->autoflush(1);
print {$append} Encode::encode( 'UTF-8', entry( 1, 'cube', 'grow one' ) );
my $half = Encode::encode( 'UTF-8', entry( 0, 'tts', 'grow two' ) );
print {$append} substr( $half, 0, 20 );
my $got = AMOS7::Console::Search::tail_read($cursor);
is_deeply( texts($got), ['grow one'], 'tail : new complete lines only' );
print {$append} substr( $half, 20 );
$got = AMOS7::Console::Search::tail_read( $cursor, level => '0' );
is_deeply( texts($got), ['grow two'], 'tail : the held line, filtered' );
close($append);

## ring trim in place [ as v7-zenki.callback.stdout_log_rotate ] ##
{
    open( my $fh, '<:raw', $tail_file ) or die;
    local $INPUT_RECORD_SEPARATOR;
    my $all = <$fh>;
    close($fh);
    my $kept = substr( $all, length($all) - 1597 );    ## cut mid-line ##
    open( $fh, '>:raw', $tail_file ) or die;
    print {$fh} $kept,
        Encode::encode( 'UTF-8', entry( 1, 'cube', 'after trim' ) );
    close($fh);
}
$got = AMOS7::Console::Search::tail_read($cursor);
like( $got->{'notice'}, qr|cursor moved|, 'tail : ring trim noticed' );
is_deeply( texts($got), ['after trim'], 'tail : goes on after the trim' );

## trimmed past the cursor : a gap, read from the start ##
write_file( $tail_file,
          entry( 1, 'cube', 'all new a' )
        . entry( 1, 'cube', 'all new b' )
        . entry( 1, 'cube', 'all new c' )
        . entry( 1, 'cube', 'all new d' ) );
## [ write_file opens with '>' : the same inode, rewritten in place ] ##
$got = AMOS7::Console::Search::tail_read($cursor);
like( $got->{'notice'} // '', qr|gap\|replaced|, 'tail : lost cursor named' );
ok( scalar( grep { $ARG eq 'all new d' } @{ texts($got) } ),
    'tail : continues' );

## replaced file [ another inode ] ##
my $next = "$tail_file.new";
write_file( $next, entry( 1, 'cube', 'replaced one' ) );
rename( $next, $tail_file ) or die;
$got = AMOS7::Console::Search::tail_read($cursor);
like( $got->{'notice'}, qr|replaced|, 'tail : replaced file noticed' );
is_deeply( texts($got), ['replaced one'],
    'tail : the new file from its start' );

##[ interval ]################################################################

compile_module($ARG)
    for qw| base.interval.next base.interval.rhythm.non-linear |;
$code{'base.log'}      = sub {TRUE};
$code{'base.cfg_bool'} = sub {TRUE};
$data{'base'}{'interval'}{'cfg'}{'type'}{'console-tail-read'}
    = { start => 0.233, factor => 1.3, cap => 2.7, cap_jitter => 0.6 };
my %state;
my @delays = map {
    $code{'base.interval.next'}->(
        { type => 'console-tail-read', state => \%state, reset => $ARG == 0 }
    )
} 0 .. 13;
ok( $delays[0] < $delays[3],         'tail delay grows while quiet' );
ok( !grep( { $ARG > 3.3 } @delays ), 'tail delay stays under the cap' );

##[ v7-zenki commands, stubbed runtime ]######################################

{
    require AMOS7::NTIME;
    my $var = tempdir( CLEANUP => 1 );
    $data{'system'}{'path'}{'zenka-dirs'}{'var_P7'} = $var;
    $data{'system'}{'zenka'}{'name'}                = 'v7-zenki';
    $data{'v7-zenki'}{'stdout_log'}{'path'}         = $file;
    my @visible;
    $code{'base.perlmod.load'}   = sub { eval "require $ARG[0]"; TRUE };
    $code{'base.perlmod.loaded'} = sub {TRUE};
    $code{'base.path-set-up.check-zenka-paths'} = sub {
        mkdir("$var/v7-zenki");
        mkdir("$var/v7-zenki/$ARG[4]");
        return TRUE;
    };
    $code{'base.session.user'} = sub {'cube'};
    my $tick = 0;
    $code{'base.ntime.b32'}
        = sub { AMOS7::NTIME::ntime_to_b32( 1_000_000 + $tick++ ) };
    $code{'base.log.forced_console'} = sub {
        my ( $l, $f, @a ) = @ARG;
        push( @visible, sprintf( $f, @a ) );
    };
    $code{'base.logs'}       = sub {TRUE};
    $code{'base.str.os_err'} = sub {"$OS_ERROR"};

    foreach my $name (
        qw| v7-zenki.console-notes.store v7-zenki.cmd.console-note
        v7-zenki.cmd.console-notes |
    ) {
        open( my $fh, '<:encoding(UTF-8)', "$root/src/$name" ) or die;
        my $src = join( '', <$fh> );
        close($fh);
        my $perl = p7_syntax__translate($src);
        my $head
            = $name =~ m|\.cmd\.|
            ? 'my $call = ref $ARG[0] eq q|HASH| '
            . '? $ARG[0] : { args => $ARG[0] };'
            : '';
        $code{$name}
            = eval "no bytes; sub { $head\n# line 1 \"$name\"\n$perl\n}"
            // die "compile $name : $EVAL_ERROR";
    }

    my $r = $code{'v7-zenki.cmd.console-note'}->(
        {   args       => 'agent=claude findings the tts hold leaks',
            session_id => 'x'
        }
    );
    is( $r->{'mode'}, 'true', 'console-note : stored' );
    like(
        $visible[0],
        qr|^note findings [A-Z2-7]+ the tts hold leaks$|,
        'console-note : the visible line'
    );
    my ($id) = $r->{'data'} =~ m|^: note : ([A-Z2-7]+) :|;
    ok( -f "$var/v7-zenki/notes/console-notes", 'store file written' );
    is( $code{'v7-zenki.cmd.console-note'}->('Bad')->{'mode'},
        'false', 'console-note : a bad name refused' );
    $code{'v7-zenki.cmd.console-note'}->('other second note');
    my $plain = $code{'v7-zenki.cmd.console-note'}->('');
    like(
        $plain->{'data'},
        qr|: notes\.note :|,
        'console-note : the name is optional'
    );

    my $list = $code{'v7-zenki.cmd.console-notes'}->('');
    like(
        $list->{'data'},
        qr|^: console-notes : 3 notes\n: [A-Z2-7]+ : notes\.note |,
        'console-notes : newest first'
    );
    like(
        $list->{'data'},
        qr|: cube:agent:claude : the tts hold leaks|,
        'console-notes : caller + text'
    );
    my $arch = $code{'v7-zenki.cmd.console-notes'}
        ->("archive $id bug-fixed commit 1234abcd");
    is( $arch->{'mode'}, 'true', 'console-notes archive' );
    like(
        $code{'v7-zenki.cmd.console-notes'}->('archive')->{'data'},
        qr|notes\.archive\.bug-fixed\.findings .* closed [A-Z2-7]+ bug-fixed : commit 1234abcd|,
        'archive listing with the resolution'
    );
    is( $code{'v7-zenki.cmd.console-notes'}->("archive $id fixed")->{'mode'},
        'false', 'a second close refused'
    );
    my $moved
        = $code{'v7-zenki.cmd.console-notes'}->( 'branch '
            . ( $list->{'data'} =~ m|\n: ([A-Z2-7]+) : notes\.other| )[0]
            . ' notes.zenka.tts.other' );
    is( $moved->{'mode'}, 'true', 'console-notes branch' );
    like(
        $code{'v7-zenki.cmd.console-notes'}->('words=leaks all=1')->{'data'},
        qr|: 1 note\n|,
        'text search over the archive'
    );
}

done_testing();

#,,,,,,,.,,,,,,..,,.,,,..,,.,,.,,,.,,,,,.,,.,,..,,...,...,,,.,...,,,,,.,.,..,,
#YX2KRBWLUMXPKX5UXVJ73KZKZVMHVIMZOQQDZHRXIQ4UOYOP2H4OPME3EXPCRKZATZGL3Z5NCMCGU
#\\\|GMTI5ACTWB7UCSHT3HUE2UUI2TYJ4HKDBFR7MJQ5HOLSRQCSWKM \ / AMOS7 \ YOURUM ::
#\[7]OSLOUHCGZVOEJ3OS6YQG62R7OUVXP6PY2FXKRAVSSQOBYUI4JKDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
