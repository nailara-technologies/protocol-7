#!/usr/bin/env perl

use v5.32.0;
use strict;
use English;
use warnings;

## p7-backup with AMOS7::Backup::Run in a temporary directory : own files, own
## key, own holders. reads nothing of the user.

use FindBin     qw| $RealBin |;
use File::Temp  qw| tempdir |;
use Digest::BMW ();
use lib "$RealBin/../../data/lib-path/pm";
use AMOS7::N7FS          qw| b32 unb32 |;
use AMOS7::N7FS::Sign    qw| new_seed seed_signer |;
use AMOS7::Backup::Piece qw| recovery_keypair |;
use AMOS7::Backup::Run   qw| config_read base_key_signer backup_pass
    backup_status restore_pieces |;
use AMOS7::Backup::Holder qw| holder_init holder_id holder_open holder_put
    holder_have holder_close |;

umask 0077;
my ( $pass, $fail ) = ( 0, 0 );

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $cond ? $pass++ : $fail++;
    say $cond ? 'ok   - ' : 'FAIL - ', $label;
}

my $box = tempdir( 'p7-backup-test-XXXXXX', 'TMPDIR' => 1, 'CLEANUP' => 1 );

sub put {
    my ( $path, $text ) = @ARG;
    open my $fh, '>:raw', "$box/$path" or die "$path : $OS_ERROR";
    print {$fh} $text;
    close $fh;
}

sub get {
    open my $fh, '<:raw', shift or return undef;
    local $INPUT_RECORD_SEPARATOR;
    return scalar <$fh>;
}
mkdir "$box/$ARG" foreach qw| home home/notes home/notes/sub b a one two |;
put( 'home/notes/plan.md',       "first\n" );
put( "home/notes/\xc3\xa4 b.md", "umlaut\n" );
put( 'home/notes/sub/empty',     '' );
put( 'home/notes/x.tmp.12',      'left out' );
put( 'home/login',               'token-1' );
chmod 0600, "$box/home/login";
symlink '/etc/passwd', "$box/home/notes/link";

my %id = map { $ARG => holder_init("$box/$ARG") } qw| one two |;
rename "$box/$ARG/.p7-backup-holder", "$box/mark-$ARG" foreach qw| one two |;

sub back { rename "$box/mark-$ARG[0]", "$box/$ARG[0]/.p7-backup-holder" }
my $seed = new_seed();
put( 'key', b32("U:$seed") . "\n" );
my ( $secret, $public ) = recovery_keypair();

sub config {
    my $settle = shift;
    put( 'b/config', <<"EOT" . join '', map {"$ARG\n"} @ARG );
# test
settle = $settle
source = test-host
recovery_public = @{[ b32($public) ]}
set.memory = ~/notes
skip.memory = *.tmp.*
set.logins = ~/login
holder.one = $box/one $id{'one'}
holder.two = $box/two $id{'two'}
EOT
    return config_read( "$box/b", "$box/home" );
}
my $cfg    = config(0);
my $signer = base_key_signer("$box/key");
my $run    = sub { return backup_pass( $cfg, $signer ) };
my $count  = sub {
    my @found = glob "$box/$ARG[0]/*.p7bk";
    return scalar @found;
};
my $restores = 0;
my $restore  = sub {
    my $to = "$box/restored-" . ++$restores;
    return (
        $to,
        restore_pieces(
            'from'    => shift,
            'to'      => $to,
            'secret'  => $secret,
            'signers' => [ $signer->public ],
            @ARG
        )
    );
};

## holders without their mark are away ##
my $r = $run->();
ok( $r->{'sealed'} == 4 && $r->{'delivered'} == 0 && $r->{'spool'} == 4,
    'four files sealed, no marked holder : all stay in the spool'
);
ok( !-e "$box/one/memory", 'nothing is written to an unmarked directory' );

back('one');
$r = $run->();
ok( $r->{'sealed'} == 0 && $r->{'delivered'} == 4 && $r->{'spool'} == 4,
    'one holder has them, the spool waits for the other' );
ok( $r->{'holder.two'} eq 'away', 'the missing holder is named' );
back('two');
$r = $run->();
ok( $r->{'delivered'} == 4 && $r->{'spool'} == 0,
    'the second holder catches up, the spool is empty'
);
ok( !glob("$box/b/spool/*/*"), 'no left-over marks in the spool' );
$r = $run->();
ok( !$r->{'sealed'} && !$r->{'delivered'}, 'nothing changed, nothing sent' );
ok( $count->('one/memory') == 3 && $count->('one/logins') == 1,
    'sets are apart' );

## changes ##
put( 'home/notes/plan.md', "second\n" );
utime undef, undef, "$box/home/notes/sub/empty";
$r = $run->();
ok( $r->{'sealed'} == 1, 'a changed file is sealed, a touched one is not' );
chmod 0640, "$box/home/notes/plan.md";
$r = $run->();
ok( $r->{'sealed'} == 1, 'a changed mode counts as a change' );
$cfg = config(100);
put( 'home/login', 'token-2' );
$r = $run->();
ok( $r->{'waiting'} == 1 && !$r->{'sealed'}, 'a fresh change has to settle' );
$cfg = config(0);
$r   = $run->();
ok( $r->{'sealed'} == 1, 'and is taken afterwards' );

## restore ##
my ( $to, $back ) = $restore->("$box/two");
ok( $back->{'files'} == 4 && !$back->{'refused'}, 'four files come back' );
ok( get("$to/memory$box/home/notes/plan.md") eq "second\n",
    'the newest version' );
ok( get("$to/memory$box/home/notes/\xc3\xa4 b.md") eq "umlaut\n",
    'a name with an umlaut' );
ok( get("$to/memory$box/home/notes/sub/empty") eq '', 'an empty file' );
ok( get("$to/logins$box/home/login") eq 'token-2',    'the newest login' );
ok( ( ( stat "$to/logins$box/home/login" )[2] & 0777 ) == 0600,
    'a login is for its owner only' );
ok( !-e "$to/memory$box/home/notes/x.tmp.12"
        && !-l "$to/memory$box/home/notes/link",
    'skipped files and links are not in it'
);
( $to, $back ) = $restore->( "$box/two", 'set' => 'memory' );
ok( $back->{'files'} == 3 && !-e "$to/logins",
    'a restore of one set does not touch the logins'
);
ok( !eval {
        restore_pieces( 'from' => "$box/two", 'to' => "$box/home" );
        1;
    }
        && $EVAL_ERROR =~ m|new or empty|,
    'never into a directory with files'
);

## deleted, left out, unreadable ##
unlink "$box/home/notes/sub/empty";
$r = $run->();
ok( $r->{'gone'} == 1, 'a deleted file is recorded' );
( $to, $back ) = $restore->("$box/one");
ok( $back->{'files'} == 3 && $back->{'gone'} == 1, 'and stays deleted' );
$cfg = config( 0, 'skip.memory = plan.*' );
$r   = $run->();
ok( !$r->{'gone'}, 'a file left out from now on is not called deleted' );
$cfg = config(0);
$run->();
rename "$box/home/notes", "$box/home/away";
$r = $run->();
ok( !$r->{'gone'}, 'a missing directory is no deletion of its files' );
rename "$box/home/away", "$box/home/notes";

if ($EUID) {
    put( 'home/notes/sub/in', 'x' );
    $run->();
    chmod 0000, "$box/home/notes/sub";
    $r = $run->();
    ok( !$r->{'gone'} && $r->{'failed'} == 1,
        'an unreadable directory is reported, not called deleted' );
    chmod 0700, "$box/home/notes/sub";
}

## large files : reported, not lost silently ##
truncate do { put( 'home/notes/big', '' ); "$box/home/notes/big" },
    1025 * 1024 * 1024;
$r = $run->();
ok( $r->{'too_large'} == 1, 'a file over the limit is reported' );
unlink "$box/home/notes/big";

## damage at a holder ##
my ($victim) = glob "$box/one/logins/*.p7bk";
my $piece = get($victim);
substr( $piece, 300, 1 ) ^.= "\x01";
chmod 0600, $victim;
put( $victim =~ s|^\Q$box\E/||r, $piece );
( $to, $back ) = $restore->("$box/one");
ok( $back->{'refused'} == 1, 'a damaged piece is refused and counted' );
put( 'home/login', 'token-3' );
$cfg = config(0);
rename "$box/one/logins", "$box/one/logins-away";
put( 'one/logins', 'a file in the way' );
$r = $run->();
ok( $r->{'holder.one'} eq 'failing'
        && $r->{'spool'} == 1
        && $r->{'holder.two'} eq 'present',
    'a failing holder keeps the piece in the spool, the other has it'
);
unlink "$box/one/logins";
rename "$box/one/logins-away", "$box/one/logins";
$r = $run->();
ok( $r->{'spool'} == 0 && $r->{'delivered'} == 1, 'it catches up later' );

## keys ##
put( 'key2', b32( '.:' . $seed ) . "\n" );
ok( !eval { base_key_signer("$box/key2"); 1 } && $EVAL_ERROR =~ m|passphrase|,
    'a key with a passphrase is refused'
);
chmod 0644, "$box/key2";
ok( !eval { base_key_signer("$box/key2"); 1 }
        && $EVAL_ERROR =~ m|readable by others|,
    'a key others can read is refused'
);
ok( $signer->public eq seed_signer($seed)->public, 'the key is read right' );

## holder ids ##
ok( holder_init("$box/one") eq $id{'one'}, 'a second mark keeps the id' );
rename "$box/two/.p7-backup-holder", "$box/mark-two";
mkdir "$box/stranger";
holder_init("$box/stranger");
system 'cp', "$box/stranger/.p7-backup-holder", "$box/two/";
put( 'home/login', 'token-3b' );
$r = $run->();
ok( $r->{'holder.two'} eq 'failing'
        && $r->{'reason.two'} =~ m|another|
        && $r->{'spool'} == 1,
    'a disk with another id gets nothing'
);
back('two');
$r = $run->();
ok( $r->{'spool'} == 0, 'the right one is served again' );
put( 'old/.p7-backup-holder', "p7 backup holder v1\n" ) if mkdir "$box/old";
ok( holder_init("$box/old") eq ( holder_id("$box/old") // '' ),
    'an older mark without an id gets one' );

## another machine : ssh replaced by a script that runs the forced command ##
mkdir "$box/far";
my $far  = holder_init("$box/far");
my $pub  = b32( $signer->public );
my $recv = "$RealBin/../p7-backup-receive";
my $fake = sub {
    my ( $file, $key ) = @ARG;
    put( $file,
              "#!/bin/sh\necho \"\$@\" >> "
            . "$box/ssh-calls\nexec $recv $box/far $key\n" );
    chmod 0700, "$box/$file";
    $ENV{'P7_BACKUP_SSH'} = "$box/$file";
};
$fake->( 'ssh', $pub );
my $pieces = $count->('one/memory') + $count->('one/logins');
my @remote = ("holder.far = ssh:far-host $far");
$cfg = config( 0, @remote );
$r   = $run->();
ok( $r->{'holder.far'} eq 'up-to-date'
        && $r->{'delivered'} == $pieces
        && !$r->{'damaged'},
    'a new machine gets every older piece, the damaged one from disk two'
    )
    or say "       $r->{'holder.far'} $r->{'delivered'} of $pieces "
    . ( $r->{'reason.far'} // '' );

my $calls  = sub { return scalar( () = get("$box/ssh-calls") =~ m|\n|g ) };
my $before = $calls->();
$r = $run->();
ok( $r->{'holder.far'} eq 'up-to-date' && $calls->() == $before,
    'without news there is no connection' );
put( 'home/login', 'token-3c' );
$r = $run->();
ok( $r->{'delivered'} == 3 && $r->{'spool'} == 0 && $calls->() == $before + 1,
    'a change goes to all three'
);
( $to, $back ) = $restore->("$box/far");
ok( !$back->{'refused'} && get("$to/logins$box/home/login") eq 'token-3c',
    'a restore from the other machine works' );

put( 'ssh-dead', "#!/bin/sh\nexit 255\n" );
chmod 0700, "$box/ssh-dead";
$ENV{'P7_BACKUP_SSH'} = "$box/ssh-dead";
put( 'home/login', 'token-3d' );
$r = $run->();
ok( $r->{'holder.far'} eq 'away'
        && $r->{'spool'} == 1
        && $r->{'delivered'} == 2,
    'a machine that is off : the piece waits'
);
$fake->( 'ssh', b32( seed_signer( new_seed() )->public ) );
$r = $run->();
ok( $r->{'holder.far'} eq 'failing' && $r->{'reason.far'} =~ m|not-accepted|,
    'a receiver that does not know the sender refuses'
);
$fake->( 'ssh', $pub );
$r = $run->();
ok( $r->{'spool'} == 0, 'it catches up' );

## only some sets ##
$cfg = config( 0, "holder.far = ssh:far-host $far",
    'holder.far.sets = logins' );
put( 'home/notes/plan.md', "third\n" );
$r = $run->();
ok( $r->{'delivered'} == 2 && $r->{'spool'} == 0,
    'a holder gets its own sets only, the spool does not wait for it' );
$cfg = config( 0, @remote );
$r   = $run->();
ok( $r->{'delivered'} == 1 && $r->{'holder.far'} eq 'up-to-date',
    'with more sets it is filled again' );

$cfg = config(0);
put( 'home/login', 'token-3e' );
$run->();
$cfg = config( 0, @remote );
$r   = $run->();
ok( $r->{'delivered'} == 1 && $r->{'holder.far'} eq 'up-to-date',
    'a holder taken out and put back gets what it missed'
);

## a hostile sender with the ssh key, but without the signing key ##
my $talk = sub {
    my $input = shift;
    put( 'talk', $input );
    my $out = `$recv $box/far $pub < $box/talk 2>/dev/null`;
    return $out =~ s|\A[^\n]*\n||r;
};
my ($good) = glob "$box/far/logins/*.p7bk";
my $name   = $good =~ s|.*/||r;
my $bytes  = get($good);
my $files  = sub { my @all = glob "$box/far/*/*"; return scalar @all };
my $had    = $files->();
my $evil   = AMOS7::Backup::Piece::piece_seal(
    'set'             => 'logins',
    'fields'          => { 'kind' => 'gone', 'path' => '/x' },
    'recovery_public' => $public,
    'signer'          => seed_signer( new_seed() )
);
my $evil_name
    = '00000000000000001-' . AMOS7::Backup::Piece::piece_id($evil) . '.p7bk';
ok( $talk->( "put logins $evil_name " . length($evil) . "\n$evil" )
        =~ m|^refused .*not accepted|,
    'a foreign signature is refused'
);
ok( $talk->("put logins $name 5\nhello") =~ m|^refused |
        && get($good) eq $bytes,
    'an existing piece cannot be replaced'
);
ok( $talk->( "put memory $name " . length($bytes) . "\n$bytes" )
        =~ m|^refused .*expected memory|,
    'nor moved into another set'
);

foreach my $line (
    "put ../logins $name 5",
    "put logins ../../x 5",
    'delete logins',
    "put logins $name 999999999",
    'have logins *',
    ''
) {
    ok( $talk->("$line\nhello") eq "refused not understood\n",
        "refused : '" . substr( $line, 0, 30 ) . q|'|
    );
}
ok( $talk->( "put logins $name " . length($bytes) . "\nhalf" ) eq '',
    'a cut connection leaves nothing' );
ok( $files->() == $had && get($good) eq $bytes && !-e "$box/x",
    'after all that the directory is unchanged' );

## every holder lost : all is sealed anew ##
mkdir "$box/fresh";
my $fresh = holder_init("$box/fresh");
put( 'b/config',
    get("$box/b/config")
        =~ s|^holder\..*\n||mgr . "holder.new = $box/fresh $fresh\n" );
$cfg = config_read( "$box/b", "$box/home" );
$r   = $run->();
( $to, $back ) = $restore->("$box/fresh");
ok( $back->{'files'} == 4 && $r->{'holder.new'} eq 'present',
    'only a new holder is left : it gets everything'
) or say "       $back->{'files'} $r->{'holder.new'}";
mkdir "$box/late";
my $late = holder_init("$box/late");
put( 'b/config', get("$box/b/config") . "holder.late = $box/late $late\n" );
$cfg = config_read( "$box/b", "$box/home" );
($victim) = glob "$box/fresh/logins/*.p7bk";
put( $victim =~ s|^\Q$box\E/||r, 'broken' );
$r = $run->();
ok( $r->{'damaged'} == 1 && $r->{'delivered'} == 3,
    'a piece with no intact copy is reported, the others go'
);
$cfg = config( 0, @remote );

## growing files, a set added later ##
{
    mkdir "$box/$ARG" foreach qw| chats g near wide |;
    my %gid  = map { $ARG => holder_init("$box/$ARG") } qw| near wide |;
    my $gcfg = sub {
        my ( $grow, @more ) = @ARG;
        put( 'g/config', <<"EOT" . join '', map {"$ARG\n"} @more );
settle = 100
recovery_public = @{[ b32($public) ]}
set.chats = $box/chats
grow.chats = $grow
holder.near = $box/near $gid{'near'}
EOT
        return config_read( "$box/g", "$box/home" );
    };
    my $gcount = sub {
        my @all = glob "$box/$ARG[0]/chats/*.p7bk";
        return scalar @all;
    };
    my $text = join '',
        map {"line $ARG of a chat that repeats itself\n"} 1 .. 5000;
    my $half = "$box/chats/live.jsonl";
    my $add  = sub {
        open my $fh, '>>:raw', $half or die;
        print {$fh} shift;
        close $fh;
    };
    put( 'chats/live.jsonl', $text . 'half a li' );
    my $c = $gcfg->(0);
    my $g = backup_pass( $c, $signer );
    ok( $g->{'sealed'} == 1 && !$g->{'waiting'},
        'a file still being written is taken in a growing set' );
    my ($first) = glob "$box/near/chats/*.p7bk";
    ok( -s $first < 0.2 * length $text, 'it is packed' );
    ( $to, $back ) = $restore->("$box/near");
    ok( get("$to/chats$half") eq $text, 'up to its last whole line' );

    $add->("ne\nmore\n");
    $g = backup_pass( $c, $signer );
    my ($second) = grep { $ARG ne $first } glob "$box/near/chats/*.p7bk";
    ok( $g->{'sealed'} == 1 && -s $second < 700, 'then only what was added' );
    $g = backup_pass( $c, $signer );
    ok( !$g->{'sealed'}, 'and nothing when nothing was added' );
    ( $to, $back ) = $restore->("$box/near");
    ok( get("$to/chats$half") eq get($half),
        'put together again, identical' );

    $add->("slow\n");
    $g = backup_pass( $gcfg->(500), $signer );
    ok( $g->{'growing'} == 1 && !$g->{'sealed'},
        'not more often than the config says'
    );

    ## a pass cut off after sealing : the same range again, and longer ##
    my $known = get("$box/g/known/chats");
    backup_pass( $c, $signer );
    $add->("after the cut\n");
    put( 'g/known/chats', $known );
    backup_pass( $c, $signer );
    ( $to, $back ) = $restore->("$box/near");
    ok( !$back->{'refused'} && get("$to/chats$half") eq get($half),
        'a range sealed twice does no harm' );

    ## changed in the middle : whole again ##
    my $changed = get($half);
    substr( $changed, 5, 1 ) = 'X';
    put( 'chats/live.jsonl', $changed . "end\n" );
    $g = backup_pass( $c, $signer );
    ( $to, $back ) = $restore->("$box/near");
    ok( get("$to/chats$half") eq get($half),
        'a rewritten file is sent whole'
    );
    $add->("a\n");
    backup_pass( $c, $signer );
    $add->("b\n");
    backup_pass( $c, $signer );

    ## a missing part is named, not glossed over ##
    my @all = glob "$box/near/chats/*.p7bk";
    rename $all[-2], "$box/kept";
    ( $to, $back ) = $restore->("$box/near");
    ok( $back->{'refused'} == 1 && $back->{'why'}[0] =~ m|part is missing|,
        'a missing part is reported' );
    rename "$box/kept", $all[-2];

    ## a database in use ##
    require DBI;
    my $db = DBI->connect( "dbi:SQLite:$box/chats/x.sqlite",
        '', '', { 'RaiseError' => 1 } );
    $db->do('pragma journal_mode = wal');
    $db->do('create table t ( a )');
    $db->do("insert into t values ( 'in the wal only' )");
    backup_pass( $c, $signer );
    ( $to, $back ) = $restore->("$box/near");
    my $copy = DBI->connect( "dbi:SQLite:$to/chats$box/chats/x.sqlite",
        '', '', { 'RaiseError' => 1 } );
    ok( $copy->selectrow_array('select a from t') eq 'in the wal only',
        'a database in use is copied with its newest rows'
    );
    $copy->disconnect;
    ok( !-e "$to/chats$box/chats/x.sqlite-wal", 'without its side files' );

    ## settled, then a row that reaches only the -wal file ##
    my $calm = $gcfg->( 0, 'settle = 0' );
    backup_pass( $calm, $signer );
    my $same = join ',', ( stat "$box/chats/x.sqlite" )[ 7, 9 ];
    $db->do("insert into t values ( 'later' )");
    ok( $same eq join( ',', ( stat "$box/chats/x.sqlite" )[ 7, 9 ] ),
        'the database file itself did not change' );
    backup_pass( $calm, $signer );
    ( $to, $back ) = $restore->("$box/near");
    $copy = DBI->connect( "dbi:SQLite:$to/chats$box/chats/x.sqlite",
        '', '', { 'RaiseError' => 1 } );
    ok( $copy->selectrow_array('select count(*) from t') == 2,
        'its new row is in the backup all the same'
    );
    $copy->disconnect;
    $db->disconnect;

    ## larger than one piece, poorly packable ##
    my $large = '';
    $large .= AMOS7::N7FS::random_bytes(1024) . "\n" foreach 1 .. 66000;
    put( 'chats/large.jsonl', $large );
    $g = backup_pass( $c, $signer );
    ( $to, $back ) = $restore->("$box/near");
    ok( !$g->{'too_large'}
            && get( "$to/chats$box/c" . "hats/large.jsonl" ) eq $large,
        'a file over 64 MiB goes in parts'
    );

    ## its last part lost : there is no gap, only the size tells ##
    @all = glob "$box/near/chats/*.p7bk";
    rename $all[-1], "$box/kept";
    ( $to, $back ) = $restore->("$box/near");
    my $cut = "$to/chats$box/chats/large.jsonl";
    ok( $back->{'refused'} == 1 && $back->{'why'}[0] =~ m|end is missing|,
        'a missing last part is reported' );
    ok( !-e $cut && -s "$cut.incomplete" == 64 * 1024 * 1024,
        'what is there does not carry the real name'
    );
    rename "$box/kept", $all[-1];

    ## pieces from before the size was written ##
    require AMOS7::Backup::Piece;
    foreach my $size ( 64 * 1024 * 1024, 5 ) {
        my $piece = AMOS7::Backup::Piece::piece_seal(
            'set'             => 'chats',
            'ntime'           => 5,
            'fields'          => { 'kind' => 'whole', 'path' => '/old' },
            'content'         => substr( $large, 0, $size ),
            'recovery_public' => $public,
            'signer'          => $signer
        );
        system 'rm', '-rf', "$box/old";
        mkdir $ARG foreach "$box/old", "$box/old/chats";
        put(sprintf(
                'old/chats/%017d-%s.p7bk',
                5, AMOS7::Backup::Piece::piece_id($piece)
            ),
            $piece
        );
        ( $to, $back ) = $restore->("$box/old");
        ok( $size > 5 ? $back->{'refused'} == 1
                && $back->{'why'}[0] =~ m|end may be missing|
            : $back->{'files'} == 1 && !$back->{'refused'},
            $size > 5 ? 'an old full part without a next one is named'
            : 'a small old piece is fine'
        );
    }

    ## both ways of packing, and what is not whole ##
    my $plain = join '', map {"$ARG, a line that packs well\n"} 1 .. 9000;
    foreach my $how ( 'xz', 'zlib' ) {
        my $packed
            = $how eq 'xz'
            ? AMOS7::Backup::Run::_xz( \$plain )
            : AMOS7::Backup::Run::_zlib( \$plain );
        my $open = sub { AMOS7::Backup::Run::_unpack( shift, $how ) };
        ok( $open->( my $copy = $packed ) eq $plain, "$how : and back" );
        foreach my $bad ( substr( $packed, 0, -3 ), $packed . 'x', 'junk' ) {
            ok( !defined eval { $open->( my $copy = $bad ) },
                "$how : damaged is refused" );
        }
    }
    my ( undef, $how ) = AMOS7::Backup::Run::_pack( \$plain );
    ok( $how eq 'xz', 'new pieces use xz' );
    my $zeros   = "\0" x ( 65 * 1024 * 1024 );
    my $xz_bomb = AMOS7::Backup::Run::_xz( \$zeros );
    ok( !defined eval { AMOS7::Backup::Run::_unpack( $xz_bomb, 'xz' ) },
        'a small piece that unpacks to more than 64 MiB is refused'
    );

    ## a second set, a second holder, little time ##
    mkdir "$box/extra";
    put( 'extra/one', "1\n" );
    backup_pass( $gcfg->( 0, 'settle = 0' ), $signer );
    my $n     = $gcount->('near');
    my @extra = ( "set.extra = $box/extra", 'settle = 0' );
    $g = backup_pass( $gcfg->( 0, @extra ), $signer );
    ok( $g->{'sealed'} == 1 && $gcount->('near') == $n,
        'a new set does not seal the others again'
    );
    $c = $gcfg->( 0, @extra, "holder.wide = $box/wide $gid{'wide'}" );
    $c->{'line_time'} = -1;
    $g = backup_pass( $c, $signer );
    ok( $g->{'holder.wide'} eq 'catching-up-' . ( $n + 1 ),
        'a long fill stops when its time is over and says how much is left' );
    delete $c->{'line_time'};

    ## what was confirmed is not asked for again, the rest still goes ##
    my ( $asked, $broken ) = ( 0, 0 );
    {
        no warnings qw| redefine |;
        my $put = \&AMOS7::Backup::Run::holder_put;
        local *AMOS7::Backup::Run::holder_put = sub {
            die "line lost\n" if $_[1] ne 'extra' and $broken++ == 1;
            return $put->(@_);
        };
        $g = backup_pass( $c, $signer );
        ok( $g->{'holder.wide'} eq 'failing', 'a fill breaks off' );
    }
    my $noted = () = get("$c->{'dir'}/filling/wide") =~ m|/|g;
    ok( $noted >= 1 && $noted < $n + 1, 'what arrived is noted' );
    {
        no warnings qw| redefine |;
        my $have = \&AMOS7::Backup::Run::holder_have;
        local *AMOS7::Backup::Run::holder_have
            = sub { $asked++; return $have->(@_) };
        $c->{'audit_every'} = 1e11;
        $g = backup_pass( $c, $signer );
    }
    ok( $g->{'holder.wide'} eq 'present' && $gcount->('wide') == $n,
        'and goes on in the next pass' );
    ok( $asked <= $n + 1 - $noted, 'confirmed pieces are not asked again' );
    ok( !-e "$c->{'dir'}/filling/wide", 'a filled holder needs no notes' );

    ## packed bytes that lie about their size ##
    my $bomb = AMOS7::Backup::Run::_zlib( \( 'x' x ( 70 * 1024 * 1024 ) ) );
    ok( !eval { AMOS7::Backup::Run::_unpack( $bomb, 'zlib' ); 1 }
            && $EVAL_ERROR =~ m|too large|,
        'a packed bomb is refused'
    );
    ok( !eval { AMOS7::Backup::Run::_unpack( substr $bomb, 0, -9 ); 1 },
        'a cut packed piece is refused' );
}

## watching the backup ##
{
    mkdir "$box/$ARG" foreach qw| w data-w one two |;
    my %wid = map { $ARG => holder_init("$box/$ARG") } qw| one two |;
    $fake->( 'ssh-two', $pub );
    my $talk = get("$box/ssh-two") =~ s|$box/far |$box/two |gr;
    unlink "$box/ssh-two";
    put( 'ssh-two', $talk );
    chmod 0700, "$box/ssh-two";
    $ENV{'P7_BACKUP_SSH'} = "$box/ssh-two";
    my $wcfg = sub {
        put( 'w/config', <<"EOT" . join '', map {"$ARG\n"} @ARG );
settle = 0
recovery_public = @{[ b32($public) ]}
set.data = $box/data-w
holder.one = $box/one $wid{'one'}
holder.two = ssh:two-host $wid{'two'}
EOT
        my $c = config_read( "$box/w", "$box/home" );
        $c->{'audit_every'} = 0;
        return $c;
    };
    my $set_watch = sub {
        my ( $key, $value ) = @ARG;
        my $text = get("$box/w/watch");
        $text =~ s{^\Q$key\E = .*\n}{}m;
        put( 'w/watch', "$text$key = $value\n" );
    };
    my $there = sub { my @all = glob "$box/two/data/*.p7bk"; return @all };
    put( "data-w/f$ARG", "content $ARG\n" ) foreach 1 .. 34;
    my $c = $wcfg->();
    my $w = backup_pass( $c, $signer );
    ok( $there->() == 34 && !grep( {m|^alarm|} keys %$w ),
        'all delivered, no alarm' );

    ## a copy disappears there ##
    unlink( ( $there->() )[21] );
    $w = backup_pass( $c, $signer );
    ok( $w->{'repaired'} == 1 && $there->() == 34,
        'a lost copy is noticed and sent again'
    );

    ## a damaged one is never replaced there, so it has to be told ##
    my $broken = ( $there->() )[3];
    my $whole  = get($broken);
    chmod 0600, $broken;
    open my $fh, '>:raw', $broken or die;
    print {$fh} substr( $whole, 0, -5 ), 'xxxxx';
    close $fh;
    backup_pass( $c, $signer );
    $c->{'audit_count'} = 5;
    $w = backup_pass( $c, $signer );
    ok( ( $w->{'alarm.damaged.two'} // 0 ) == 1, 'a damaged copy alarms' );
    open $fh, '>:raw', $broken or die;
    print {$fh} $whole;
    close $fh;
    $w = backup_pass( $c, $signer );
    ok( !$w->{'alarm.damaged.two'}, 'until it is whole again' );

    ## a few at a time, all of them in the end ##
    unlink( ( $there->() )[33] );
    backup_pass( $c, $signer );
    my $rounds = 1;
    $rounds++, backup_pass( $c, $signer )
        while $there->() < 34
        and $rounds < 13;
    ok( $there->() == 34 && $rounds > 1, 'small looks reach every piece' );

    ## emptied : not a few at a time ##
    delete $c->{'audit_count'};
    unlink $ARG foreach $there->();
    backup_pass( $c, $signer ) foreach 1 .. 2;
    ok( $there->() == 34, 'an emptied holder is filled again' );

    ## nobody answers ##
    $ENV{'P7_BACKUP_SSH'} = "$box/ssh-dead";
    $w = backup_pass( $c, $signer );
    ok( $w->{'holder.two'} eq 'away' && !$w->{'alarm.holder.two'},
        'away for a moment is no alarm' );
    $set_watch->( 'contact.two', time - 27 * 3600 );
    $w = backup_pass( $c, $signer );
    ok( $w->{'alarm.holder.two'} == 27 && !$w->{'alarm.holder.one'},
        'for more than a day it is' );
    $w = backup_pass( $wcfg->('holder.two.alarm = 0'), $signer );
    ok( !$w->{'alarm.holder.two'}, 'not for one that is often off' );
    $w = backup_pass( $wcfg->('holder.two.alarm = 30'), $signer );
    ok( !$w->{'alarm.holder.two'}, 'or that may be away longer' );
    $ENV{'P7_BACKUP_SSH'} = "$box/ssh-two";
    $w = backup_pass( $wcfg->(), $signer );
    ok( !$w->{'alarm.holder.two'}, 'and it ends when it answers' );
    ok( !eval { $wcfg->('holder.no.alarm = 3'); 1 },
        'an alarm time without its holder is refused'
    );

    ## the speed limit : on the line only, and only where it is set ##
    my $random
        = sub { open my $r, '<:raw', '/dev/urandom'; read $r, my $b, 3e6; $b };
    my $bytes = $random->();
    my $send  = sub {
        my $link = holder_open( { %{ $c->{'holder'}{'two'} }, @ARG } );
        my $from = Time::HiRes::time();
        my $said = eval {
            holder_put( $link, 'memory', '1' x 17 . '-' . 'X' x 77 . '.p7bk',
                \$bytes );
        };
        holder_close($link);
        return Time::HiRes::time() - $from;
    };
    my ( $free, $paced ) = ( $send->(), $send->( 'rate' => 1 ) );
    ok( $paced > 2.5 && $paced < 12 && $free < $paced - 1,
        sprintf 'a speed limit holds [ %.1f s, %.1f s without ]',
        $paced, $free
    );
    ok( $wcfg->('holder.two.rate = 4')->{'holder'}{'two'}{'rate'} == 4,
        'it is read from the config' );
    ok( !eval { $wcfg->('holder.one.rate = 4'); 1 },
        'and refused for a directory' );
    ok( !eval { $wcfg->('holder.two.rate = 0'); 1 }, 'or as zero' );

    ## without anything new it is asked from time to time only ##
    my $asked = sub { return scalar( () = get("$box/ssh-calls") =~ m|\n|g ) };
    my $calm  = $wcfg->();
    delete $calm->{'audit_every'};
    my $had_asked = $asked->();
    backup_pass( $calm, $signer );
    ok( $asked->() == $had_asked, 'not asked in every pass' );
    $set_watch->( 'audit.two', time - 14 * 3600 );
    backup_pass( $calm, $signer );
    ok( $asked->() == $had_asked + 1, 'but twice a day' );

    ## a directory is not its own list ##
    my $mine = sub { my @all = glob "$box/one/data/*.p7bk"; return @all };
    $w = backup_pass( $wcfg->(), $signer );
    my $lost = ( $mine->() )[7];
    rename $lost, "$box/w/kept";
    $w = backup_pass( $wcfg->(), $signer );
    ok( ( $w->{'alarm.damaged.one'} // 0 ) == 1,
        'a piece lost from the only directory alarms'
    );
    mkdir "$box/three";
    my @three = ( "holder.three = $box/three " . holder_init("$box/three") );
    rename "$box/w/kept", $lost;
    backup_pass( $wcfg->(@three), $signer ) foreach 1 .. 2;
    unlink $lost;
    $w = backup_pass( $wcfg->(@three), $signer );
    ok( -e $lost && !$w->{'alarm.damaged.one'},
        'another directory gives it back'
    );

    ## other machines only ##
    my $alone = $wcfg->();
    delete $alone->{'holder'}{'one'};
    my $gone = ( $there->() )[9];
    my $keep = get($gone);
    unlink $gone;
    $w = backup_pass( $alone, $signer );
    ok( ( $w->{'alarm.damaged.two'} // 0 ) == 1,
        'a loss there is noticed without any directory'
    );
    put( substr( $gone, 1 + length $box ), $keep );
    backup_pass( $wcfg->(), $signer ) foreach 1 .. 2;

    ## cut off between sealing and listing ##
    my $list = get("$box/w/pieces/data");
    put( 'data-w/late', "late\n" );
    $ENV{'P7_BACKUP_SSH'} = "$box/ssh-dead";
    backup_pass( $wcfg->(), $signer );
    put( 'w/pieces/data', $list );
    $ENV{'P7_BACKUP_SSH'} = "$box/ssh-two";
    backup_pass( $wcfg->(), $signer );
    ok( length get("$box/w/pieces/data") > length $list,
        'a sealed piece is listed even when its pass was cut off'
    );

    ## no intact copy : an away holder does not end that ##
    $ENV{'P7_BACKUP_SSH'} = "$box/ssh-dead";
    put( 'data-w/bad', "bad\n" );
    backup_pass( $wcfg->(), $signer );
    my ($spooled) = glob "$box/w/spool/data/*.p7bk";
    my $name      = $spooled =~ s|.*/||r;
    my %whole     = map { $ARG => get($ARG) } $spooled, "$box/one/data/$name";
    foreach my $path ( keys %whole ) {
        chmod 0600, $path;
        open my $out, '>:raw', $path or die;
        print {$out} 'broken';
        close $out;
    }
    $ENV{'P7_BACKUP_SSH'} = "$box/ssh-two";
    backup_pass( $wcfg->(), $signer );
    $set_watch->( 'since.no-copy', time - 3 * 3600 );
    $ENV{'P7_BACKUP_SSH'} = "$box/ssh-dead";
    $w = backup_pass( $wcfg->(), $signer );
    ok( ( $w->{'alarm.no-copy'} // 0 ) == 1,
        'a piece without an intact copy alarms, also while a holder is away'
    );
    foreach my $path ( keys %whole ) {
        open my $out, '>:raw', $path or die;
        print {$out} $whole{$path};
        close $out;
    }
    $ENV{'P7_BACKUP_SSH'} = "$box/ssh-two";
    $w = backup_pass( $wcfg->(), $signer );
    ok( !$w->{'alarm.no-copy'} && !$w->{'spool'}, 'until it has one' );

    ## no time left is no look ##
    my $late = $wcfg->();
    $late->{'line_time'} = -1;
    $set_watch->( 'audit.two', 123 );
    backup_pass( $late, $signer );
    ok( get("$box/w/watch") =~ m|^audit\.two = 123$|m,
        'a look that had no time is still due'
    );

    ## a full disk there is a failing holder, no damage ##
    unlink( ( $there->() )[2] );
    {
        no warnings 'redefine';
        local *AMOS7::Backup::Run::holder_put
            = sub { die "n7fs : no space left for backups\n" };
        $w = backup_pass( $wcfg->(), $signer );
    }
    ok( $w->{'holder.two'} eq 'failing' && !$w->{'alarm.damaged.two'},
        'a full holder fails, its copies are not called damaged'
    );
    backup_pass( $wcfg->(), $signer ) foreach 1 .. 2;

    ## asleep for days, and a clock set back ##
    $ENV{'P7_BACKUP_SSH'} = "$box/ssh-dead";
    $set_watch->( 'contact.two', time - 50 * 3600 );
    $set_watch->( 'pass',        time - 49 * 3600 );
    $w = backup_pass( $wcfg->(), $signer );
    ok( !$w->{'alarm.holder.two'}, 'no alarm right after waking up' );
    $set_watch->( 'woke', time - 3600 );
    $w = backup_pass( $wcfg->(), $signer );
    ok( $w->{'alarm.holder.two'} == 50, 'but when it stays away' );
    $set_watch->( 'contact.two', time + 86400 );
    backup_pass( $wcfg->(), $signer );
    my ($at) = get("$box/w/watch") =~ m|^contact\.two = (\d+)$|m;
    ok( $at <= time, 'a time in the future counts as now' );
    $ENV{'P7_BACKUP_SSH'} = "$box/ssh-two";

    ## its own notes are broken ##
    put( 'w/watch', "contact.two = soon\n" );
    $w = backup_pass( $wcfg->(), $signer );
    ok( $w->{'alarm.state-lost'} && -e "$box/w/watch.broken",
        'a broken watch file is put aside and told'
    );
    unlink "$box/w/watch.broken";
    $w = backup_pass( $calm, $signer );
    ok( !$w->{'alarm.state-lost'}, 'until it was looked at' );

    ## the restore test ##
    $set_watch->( 'since.first-pass', time - 90 * 86400 );
    $w = backup_pass( $calm, $signer );
    ok( $w->{'alarm.restore-test'} == 90, 'reminds of the restore test' );
    AMOS7::Backup::Run::restore_done("$box/w");
    $w = backup_pass( $calm, $signer );
    ok( !$w->{'alarm.restore-test'}, 'until one was done' );
}

## names that claim the BMW-224 of their content ##
{
    mkdir "$box/$ARG" foreach qw| n data-n name-one |;
    my $nid      = holder_init("$box/name-one");
    my $name_for = sub {
        my ( $bytes, $ext ) = @ARG;
        return b32( Digest::BMW->new(224)->add($bytes)->digest )
            . ( $ext // '' );
    };
    my $ncfg = sub {
        put( 'n/config', <<"EOT" );
settle = 0
recovery_public = @{[ b32($public) ]}
set.data = $box/data-n
holder.name = $box/name-one $nid
EOT
        return config_read( "$box/n", "$box/home" );
    };
    my $bad_paths = sub {
        my ($items) = get("$box/n/watch") =~ m|^name-mismatch = (.*)$|m;
        return map { unb32($ARG) } split m|\s+|, $items // '';
    };
    my $good     = $name_for->( "right\n",  '.md' );
    my $bad      = $name_for->( "wanted\n", '.dat' );
    my $bad_path = "$box/data-n/$bad";
    put( "data-n/$good",             "right\n" );
    put( "data-n/$bad",              "other\n" );
    put( 'data-n/' . 'A' x 44,       "short\n" );
    put( 'data-n/' . 'A' x 46,       "long\n" );
    put( 'data-n/' . lc($good),      "lower\n" );
    put( 'data-n/' . 'A' x 44 . 'B', "not canonical\n" );
    my $read_settled = \&AMOS7::Backup::Run::_read_settled;
    my $reads        = 0;
    my $c            = $ncfg->();
    my $n;
    {
        no warnings 'redefine';
        local *AMOS7::Backup::Run::_read_settled = sub {
            $reads++;
            return $read_settled->(@ARG);
        };
        $n = backup_pass( $c, $signer );
    }
    ok( $n->{'sealed'} == 6 && $n->{'name_mismatch'} == 1 && $reads == 6,
        'a wrong checksum name is counted and sealing reads content once'
    );
    ( $to, $back ) = $restore->("$box/name-one");
    ok( $n->{'name_mismatch'} == 1
            && $back->{'files'} == 6
            && get("$to/data$bad_path") eq "other\n",
        'the mismatched file is still sealed and restored unchanged'
    );
    ok( get("$box/n/watch") =~ m|^name-mismatch = .*\Q@{[b32($bad_path)]}\E|m,
        'the mismatch is kept in the watch file by its encoded path'
    );
    my $watch = get("$box/n/watch");
    put( 'n/watch',
              "$watch"
            . 'since.name-mismatch ' . '= '
            . ( time - 3 * 3600 )
            . "\n" );
    $n = backup_pass( $c, $signer );
    ok( ( $n->{'alarm.name-mismatch'} // 0 ) == 1
            && backup_status($c)->{'name_mismatch'} == 1,
        'a lasting mismatch alarms and is in the saved status'
    );

    put( "data-n/$bad", "wanted\n" );
    $n = backup_pass( $c, $signer );
    ok( defined $n->{'name_mismatch'}
            && !$n->{'name_mismatch'}
            && !$n->{'alarm.name-mismatch'},
        'the alarm ends when the content is right again'
    );
    put( "data-n/$bad", "other\n" );
    backup_pass( $c, $signer );
    rename $bad_path, "$box/data-n/ordinary.dat";
    $n = backup_pass( $c, $signer );
    ok( defined $n->{'name_mismatch'}
            && !$n->{'name_mismatch'}
            && !$n->{'alarm.name-mismatch'},
        'renaming the file ends its mismatch'
    );
    rename "$box/data-n/ordinary.dat", $bad_path;
    backup_pass( $c, $signer );
    rename "$box/data-n", "$box/data-n.away";
    $n = backup_pass( $c, $signer );
    ok( $n->{'name_mismatch'} == 1,
        'a missing directory does not end the mismatch of its files' );
    rename "$box/data-n.away", "$box/data-n";
    ## killed after the sealing : the finding is already on the disk ##
    unlink "$box/n/names", "$box/n/known/data";
    {
        no warnings 'redefine';
        local *AMOS7::Backup::Run::_deliver = sub { die "killed\n" };
        eval { backup_pass( $c, $signer ) };
    }
    $n = backup_pass( $c, $signer );
    ok( $n->{'name_mismatch'} == 1, 'a killed pass loses no mismatch' );

    ## a directory inside another one of the set ##
    mkdir "$box/data-n/sub";
    rename $bad_path, "$box/data-n/sub/$bad";
    my $both = $ncfg->();
    push $both->{'set'}{'data'}->@*, "$box/data-n/sub";
    $n = backup_pass( $both, $signer );
    my $inside = $n->{'name_mismatch'};
    rename "$box/data-n/sub/$bad", $bad_path;
    rmdir "$box/data-n/sub";
    unlink $bad_path;
    $n = backup_pass( $both, $signer );
    ok( $inside == 1 && $n->{'name_mismatch'} == 0,
        'a file is gone when the directory above was read completely' );

    ## more than the list in watch keeps ##
    my @many = map { $name_for->( "many-$ARG\n", '.x' ) } 1 .. 100;
    put( "data-n/$ARG", "bad\n" ) foreach @many;
    backup_pass( $c, $signer );
    $n = backup_pass( $c, $signer );
    ok( $n->{'name_mismatch'} == 100,
        'none of many mismatches is forgotten' );
    unlink "$box/data-n/$ARG" foreach @many;
    put( "data-n/$bad", "other\n" );
    backup_pass( $c, $signer );

    if ( $EUID != 0 ) {
        chmod 0000, "$box/data-n";
        $n = backup_pass( $c, $signer );
        chmod 0700, "$box/data-n";
        ok( $n->{'name_mismatch'} == 1, 'nor does an unreadable one' );
    }
    unlink $bad_path;
    $n = backup_pass( $c, $signer );
    ok( defined $n->{'name_mismatch'}
            && !$n->{'name_mismatch'}
            && !$n->{'alarm.name-mismatch'},
        'a removed file no longer mismatches, nor do near-shaped names'
    );

    my @slow;
    foreach my $i ( 0 .. 2 ) {
        my $name = $name_for->( "slow-$i\n", '.bin' );
        put( "data-n/$name", "slow-$i\n" );
        push @slow, "$box/data-n/$name";
    }
    $n = backup_pass( $ncfg->(), $signer );
    ok( defined $n->{'name_mismatch'}
            && !$n->{'name_mismatch'}
            && -e "$box/n/names",
        'good names pass and have a plain last-check state file'
    );

    ## an unsettled read is no verdict, even when its check is due ##
    my $last = AMOS7::Backup::Run::_names_read("$box/n/names")->{'last'};
    $last->{ $slow[0] } = 0;
    AMOS7::Backup::Run::_names_write(
        { 'path' => "$box/n/names", 'last' => $last, 'bad' => {} } );
    $c = $ncfg->();
    @{$c}{qw| name_every name_count |} = ( 0, 1 );
    {
        no warnings 'redefine';
        local *AMOS7::Backup::Run::_read_settled = sub { return undef };
        $n = backup_pass( $c, $signer );
    }
    ok( defined $n->{'name_mismatch'}
            && !$n->{'name_mismatch'}
            && AMOS7::Backup::Run::_names_read("$box/n/names")
            ->{'last'}{ $slow[0] } == 0,
        'an undef read in a race is no mismatch and stays due'
    );

    ## damage with the known stamp made current : only the slow look sees ##
    ## it                                                                 ##
    my $known = AMOS7::Backup::Run::_known_read("$box/n/known/data");
    foreach my $i ( 0 .. 2 ) {
        put( substr( $slow[$i], length("$box/") ), "evil-$i\n" );
        $known->{ $slow[$i] }[0]
            = AMOS7::Backup::Run::_stamp( Time::HiRes::stat( $slow[$i] ) );
        $last->{ $slow[$i] } = 1000 + $i;
    }
    AMOS7::Backup::Run::_known_write( "$box/n/known/data", $known );
    AMOS7::Backup::Run::_names_write(
        { 'path' => "$box/n/names", 'last' => $last, 'bad' => {} } );
    $c = $ncfg->();
    @{$c}{qw| name_every name_count name_time |} = ( 0, 13, -1 );
    $n = backup_pass( $c, $signer );
    ok( defined $n->{'name_mismatch'}
            && !$n->{'name_mismatch'}
            && !$n->{'sealed'},
        'the unchanged-check time budget can leave every file for later'
    );
    $c = $ncfg->();
    @{$c}{qw| name_every name_count |} = ( 0, 1 );
    my %seen;

    foreach my $i ( 1 .. 3 ) {
        $n = backup_pass( $c, $signer );
        my @bad = $bad_paths->();
        $seen{$ARG}++ foreach @bad;
        ok( @bad == $i
                && keys %seen == $i
                && !$n->{'sealed'}
                && $seen{ $slow[ $i - 1 ] },
            "one unchanged file per pass, oldest first [ $i ]"
        );
    }

    $c    = $ncfg->();
    $last = AMOS7::Backup::Run::_names_read("$box/n/names")->{'last'};
    my $checked = $last->{ $slow[0] };
    backup_pass( $c, $signer );
    $last = AMOS7::Backup::Run::_names_read("$box/n/names")->{'last'};
    ok( $last->{ $slow[0] } == $checked,
        'an unchanged file is not read again before four weeks' );
    my $due = time - 4 * 7 * 86400 - 1;
    $last->{ $slow[0] } = $due;
    AMOS7::Backup::Run::_names_write(
        { 'path' => "$box/n/names", 'last' => $last, 'bad' => {} } );
    backup_pass( $c, $signer );
    my $again = AMOS7::Backup::Run::_names_read("$box/n/names")
        ->{'last'}{ $slow[0] };
    ok( $again > $due && $again >= $checked,
        'its turn comes again after four weeks'
    );

    ## growing files, databases and oversized files make no name claim ##
    mkdir "$box/$ARG"
        foreach qw| ns data-grow data-db data-large special-one |;
    my $sid  = holder_init("$box/special-one");
    my $scfg = sub {
        my ( $settle, @more ) = @ARG;
        put( 'ns/config', <<"EOT" . join '', map {"$ARG\n"} @more );
settle = $settle
recovery_public = @{[ b32($public) ]}
set.grow = $box/data-grow
grow.grow = 0
holder.special = $box/special-one $sid
EOT
        return config_read( "$box/ns", "$box/home" );
    };
    put( 'data-grow/' . 'A' x 45 . '.log', "growing\n" );
    $n = backup_pass( $scfg->(100), $signer );
    ok( defined $n->{'name_mismatch'}
            && !$n->{'name_mismatch'}
            && $n->{'sealed'} == 1,
        'a growing file with a wrong checksum name raises no false alarm'
    );
    my $database = "$box/data-db/" . 'A' x 45 . '.sqlite';
    require DBI;
    my $db = DBI->connect( "dbi:SQLite:$database", '', '',
        { 'RaiseError' => 1 } );
    $db->do('create table t ( a )');
    $db->disconnect;
    truncate do {
        put( 'data-large/' . 'A' x 45 . '.bin', '' );
        "$box/data-large/" . 'A' x 45 . '.bin';
    }, 1025 * 1024 * 1024;
    $n = backup_pass(
        $scfg->( 0, "set.db = $box/data-db", "set.large = $box/data-large" ),
        $signer
    );
    ok( defined $n->{'name_mismatch'}
            && !$n->{'name_mismatch'}
            && $n->{'too_large'} == 1
            && !$n->{'alarm.name-mismatch'},
        'sqlite and over-limit files never raise checksum-name alarms'
    );
}

## the program itself ##
$run->();
$ENV{'P7_BACKUP_DIR'}      = "$box/b";
$ENV{'P7_BACKUP_SIGN_KEY'} = "$box/key";
put( 'home/login', 'token-4' );
utime undef, undef, "$box/home/login";
my $conf = get("$box/b/config") =~ s|~/|$box/home/|gr;
put( 'b/config', $conf );
my $tool = "$RealBin/../p7-backup";
my $out  = `$tool run 2>&1`;
ok( $CHILD_ERROR == 0 && $out =~ m|sealed 1|, 'p7-backup run' );
$out = `$tool status 2>&1`;
ok( $CHILD_ERROR == 0 && $out =~ m|^sealed +1$|m, 'p7-backup status' );
$out = `$tool bogus 2>&1`;
ok( $CHILD_ERROR >> 8 == 2, 'an unknown command is an error' );

say "backup run tests : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,.,,..,,,.,,.,.,,,,,,..,,,.,...,,.,,,..,..,,..,,...,...,..,,.,.,.,,,,,,,...,
#3RPQY2M6MJY5M62HNXGV4RDSTF3ZIPNKNESEG7CNB4IDBTW6MRCYNL4OLZSTSHLZNQ3CCBPBHU7XA
#\\\|XOW7EWM4TUEWHMQ4ZURP4A2FPE4YD6WM2FE7C4DP3GWDDG7VK7V \ / AMOS7 \ YOURUM ::
#\[7]ZLMLYV4FSNFDAKGYYN5NVBILJD3XIWTYXGATV6N6EIKSDW3ASSAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
