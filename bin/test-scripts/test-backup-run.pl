#!/usr/bin/env perl

use v5.32.0;
use strict;
use English;
use warnings;

## p7-backup with AMOS7::Backup::Run in a temporary directory : own files, own
## key, own holders. reads nothing of the user.

use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;
use lib "$RealBin/../../data/lib-path/pm";
use AMOS7::N7FS          qw| b32 |;
use AMOS7::N7FS::Sign    qw| new_seed seed_signer |;
use AMOS7::Backup::Piece qw| recovery_keypair |;
use AMOS7::Backup::Run   qw| config_read base_key_signer holder_init
    backup_pass restore_pieces |;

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
holder.one = $box/one
holder.two = $box/two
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

holder_init("$box/one");
$r = $run->();
ok( $r->{'sealed'} == 0 && $r->{'delivered'} == 4 && $r->{'spool'} == 4,
    'one holder has them, the spool waits for the other' );
ok( $r->{'holder.two'} eq 'away', 'the missing holder is named' );
holder_init("$box/two");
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
    65 * 1024 * 1024;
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

## the program itself ##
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

#,,..,,.,,,.,,,.,,,,.,..,,.,.,,..,,,,,,,.,..,,..,,...,...,,.,,.,.,,,.,...,,,.,
#EXQLSCKABRJZONI6XWEK4UHJ3UVUJWPS4NGJ6Q7JDAZGIHIGXY2CBRQZKRGDL3BJYLKJWSPEXFDHO
#\\\|KQZXZPGCI34DLUAFZHCEFGL3Q4YHZ3H6PHFEMIPTHSPVQ22GOOE \ / AMOS7 \ YOURUM ::
#\[7]OOYDD4K7L3CJIIQG632AIBBGEWAODXHYINIVPHOOTQ76MVGIKGCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
