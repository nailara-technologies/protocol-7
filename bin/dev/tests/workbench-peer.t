#!/usr/bin/env perl

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

## workbenches between two hosts : records, mirrors, handover, the forced ##
## command. ssh is a script that starts the serving side directly         ##

use Test::More;
use FindBin    qw| $RealBin |;
use File::Path qw| make_path |;
use File::Temp qw| tempdir |;
use lib "$RealBin/../../../data/lib-path/pm";
use AMOS7::Workbench::Peer qw| record_read record_write verdict |;

my $program = "$RealBin/../../p7-workbench-peer";
my $box     = tempdir( 'CLEANUP' => 1 );

sub put {
    my ( $path, $text ) = @ARG;
    make_path( $path =~ s|/[^/]+\z||r );
    open( my $fh, '>', $path ) or die "$path : $OS_ERROR";
    print {$fh} $text;
    close $fh;
}

sub get {
    open( my $fh, '<', shift ) or return undef;
    local $INPUT_RECORD_SEPARATOR = undef;
    return scalar <$fh>;
}

## near reaches far, not the other way round ##
put( "$box/ssh", <<"SCRIPT" );
#!/bin/sh
while [ \$# -gt 0 ]; do
  case "\$1" in -o|-i) shift 2;; -*) shift;; *) break;; esac
done
shift
export SSH_ORIGINAL_COMMAND="\$*"
export P7_WORKBENCH_DIR=$box/far P7_WORKBENCH_SYNC_DIR=$box/far-sync
[ -e $box/line-down ] && exit 255
exec $program serve far near
SCRIPT
chmod 0755, "$box/ssh";
make_path( "$box/near", "$box/far" );

sub run_pass {
    local $ENV{'P7_WORKBENCH_DIR'}      = "$box/near";
    local $ENV{'P7_WORKBENCH_SYNC_DIR'} = "$box/near-sync";
    local $ENV{'P7_WORKBENCH_SSH'}      = "$box/ssh";
    my $out = qx|$program pass near far far-address 2>$box/err|;
    return ( $CHILD_ERROR >> 8, $out );
}

## verdicts ##
my $r
    = sub { return { 'host' => $_[0], 'serial' => $_[1], 'from' => $_[2] } };
foreach my $case (
    [ 'skip',     undef,             undef ],
    [ 'mirror',   undef,             $r->( 'far',  0 ) ],
    [ 'skip',     undef,             $r->( 'else', 0 ) ],
    [ 'take',     undef,             $r->( 'near', 1, 'far' ) ],
    [ 'skip',     undef,             $r->( 'near', 1, 'else' ) ],
    [ 'skip',     $r->( 'near', 0 ), $r->( 'near', 0 ) ],
    [ 'conflict', $r->( 'near', 0 ), $r->( 'far', 0 ) ],
    [ 'conflict', $r->( 'near', 0 ), $r->( 'far', 3 ) ],
    [ 'take',     $r->( 'far', 0 ),  $r->( 'near', 1, 'far' ) ],
    [ 'skip',     $r->( 'far', 0 ),  $r->( 'near', 1, 'else' ) ],
    [ 'skip',     $r->( 'far', 1 ),  $r->( 'near', 0 ) ],
    [ 'mirror',   $r->( 'far', 1 ),  $r->( 'far', 1 ) ],
) {
    my ( $want, $here, $there ) = $case->@*;
    is( verdict( 'near', 'far', $here, $there ),
        $want, join ' ', $want,
        map { $ARG ? $ARG->@{qw| host serial |} : '-' } $here, $there );
}

## both directions in one pass ##
put( "$box/near/claude/00000/ready/a.md", "from near ä\n" );
put( "$box/far/claude/00005/b.md",        "from far\n" );
my ( $rc, $out ) = run_pass();
is( $rc,  0, 'a pass' ) or diag get("$box/err");
is( $out, "conflict 0 : mirror 1 : take 0\n",                 'its report' );
is( get("$box/far/claude/00000/ready/a.md"), "from near ä\n", 'near -> far' );
is( get("$box/near/claude/00005/b.md"),      "from far\n",    'far -> near' );
is( record_read("$box/far/claude/00000/.record")->{'host'},
    'near', 'the mirror names its holder' );
ok( -e "$box/near-sync/seen.far" && -e "$box/far-sync/seen.near",
    'both know that the other one was seen' );

## a change in a mirror does not travel, one of the holder does ##
put( "$box/far/claude/00000/ready/a.md", "changed in the mirror\n" );
put( "$box/near/claude/00000/c.md",      "new\n" );
unlink "$box/far/claude/00005/b.md";
( $rc, $out ) = run_pass();
is( $rc, 0, 'a second pass' ) or diag get("$box/err");
is( get( "$box/near/claude" . "/00000/ready/a.md" ),
    "from near ä\n",
    'holder kept'
);
is( get("$box/far/claude/00000/ready/a.md"),
    "from near ä\n",
    'the mirror follows again'
);
is( get("$box/far/claude/00000/c.md"), "new\n", 'a new item arrives' );
ok( !-e "$box/near/claude/00005/b.md", 'a removed item goes' );

## handover to the other host and back ##
record_write( "$box/near/claude/00000/.record",
    { 'host' => 'far', 'serial' => 1, 'from' => 'near' } );
( $rc, $out ) = run_pass();
is( $rc, 0, 'handover' ) or diag get("$box/err");
is( record_read("$box/far/claude/00000/.record")->{'host'},
    'far', 'far holds it now' );
put( "$box/far/claude/00000/d.md", "written on far\n" );
( $rc, $out ) = run_pass();
is( get("$box/near/claude/00000/d.md"),
    "written on far\n",
    'near is the mirror now'
);
record_write( "$box/far/claude/00000/.record",
    { 'host' => 'near', 'serial' => 2, 'from' => 'far' } );
put( "$box/far/claude/00005/late.md", "x\n" );
( $rc, $out ) = run_pass();
is( $out, "conflict 0 : mirror 1 : take 1\n", 'and back again' );
is( record_read("$box/near/claude/00000/.record")->{'serial'},
    2, 'with the next serial' );

## two hosts claim one number : nothing is changed ##
put( "$box/near/kimi/00001/n.md", "near\n" );
put( "$box/far/kimi/00001/f.md",  "far\n" );
( $rc, $out ) = run_pass();
like( $out, qr|\Aconflict 1 |, 'a conflict is reported' );
ok( -e "$box/near/kimi/00001/n.md"
        && !-e "$box/near/kimi/00001/f.md"
        && !-e "$box/far/kimi/00001/n.md",
    'and both stay as they are'
);

## links are not followed or copied ##
put( "$box/secret", "secret\n" );
symlink "$box/secret", "$box/far/claude/00005/link";
( $rc, $out ) = run_pass();
is( $rc, 0, 'a pass with a link' ) or diag get("$box/err");
ok( !-l "$box/near/claude/00005/link" && !-e "$box/near/claude/00005/link",
    'a link does not travel' );

## the scratch shelf : an unreadable or a large file stops nothing ##
my $near = "$box/near/claude/00000";
put( "$near/scratch/12/deep/s.txt", "work\n" );
put( "$near/scratch/12/closed",     "x\n" );
put( "$near/scratch/12/large",      'x' x 14_000_000 );
put( "$near/after.md",              "after\n" );
chmod 0000, "$near/scratch/12/closed";
( $rc, $out ) = run_pass();
is( $rc, 0, 'a pass with an unreadable scratch file' )
    or diag get("$box/err");
my $far = "$box/far/claude/00000";
is( get("$far/scratch/12/deep/s.txt"), "work\n", 'scratch files arrive' );
is( get("$far/after.md"), "after\n", 'and so do the other items' );
ok( !-e "$far/scratch/12/large", 'a large one stays here' );
unlink "$near/scratch/12/deep/s.txt", "$near/scratch/12/closed";
put( "$near/scratch/12/next", "n\n" );
( $rc, $out ) = run_pass();
ok( -e "$far/scratch/12/next" && !-e "$far/scratch/12/deep/s.txt",
    'a removed scratch file goes' );
( $rc, $out ) = run_pass();
is( get("$far/scratch/12/next"), "n\n", 'and the next pass keeps the shelf' );

## the line fails : an error, nothing lost ##
put( "$box/line-down", '' );
( $rc, $out ) = run_pass();
is( $rc,                                1, 'line down is an error' );
is( get("$box/near/claude/00000/d.md"), "written on far\n", 'nothing lost' );
unlink "$box/line-down";

## a first copy that broke off is no workbench of this host ##
make_path("$box/near/claude/00007");
record_write( "$box/near/claude/00007/.record",
    { 'host' => 'far', 'serial' => 0 } );
put( "$box/far/claude/00007/x.md", "whole\n" );
( $rc, $out ) = run_pass();
is( get("$box/near/claude/00007/x.md"), "whole\n", 'it is completed' );

## the forced command does nothing else ##
foreach my $command (
    '', 'id',
    'rsync --version',
    'rsync --server ../../../etc/ .',
    'rsync --server --sender -logDtpre.iLsfxCIvu . ../far-sync/',
) {
    local $ENV{'SSH_ORIGINAL_COMMAND'}  = $command;
    local $ENV{'P7_WORKBENCH_DIR'}      = "$box/far";
    local $ENV{'P7_WORKBENCH_SYNC_DIR'} = "$box/far-sync";
    my $said = qx|$program serve far near </dev/null 2>/dev/null|;
    ok( $CHILD_ERROR != 0, "refused : '$command'" );
    unlike( $said, qr{uid=|key|lock}, 'and tells nothing' );
}

done_testing();

#,,..,.,,,..,,,,,,...,...,,,.,..,,,,.,.,.,,,,,..,,...,...,.,,,.,,,.,,,.,,,,,.,
#NM6MSH6BVC2ZHDJENYBA7N5KJIA3F4STOARQKXJS5QXPOWN5GEK4QEJBBE44OELBCYEVH3GKWA3GW
#\\\|MBUUQYWG647RCOIHFP4BLKXNHXE4RDBRPIU54HERIQII7FNPR5H \ / AMOS7 \ YOURUM ::
#\[7]DAAOPOQQCPS2FEBNEXA2H23EVJYOH4VOHPGDSQKW5FO6NDAPYQAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
