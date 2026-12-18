#!/usr/bin/perl
require File::Temp;
use v5.32.0;
use strict;
use English;
use warnings;

use FindBin;
use File::Copy qw| copy |;
use File::Path qw| remove_tree |;
use IPC::Open3 qw| open3 |;
use Symbol     qw| gensym |;

$^F = 100;

BEGIN { unshift @INC, "$FindBin::RealBin/../../data/lib-path/pm" }
use JSON::PP;
use AMOS7::N7FS        qw| make_dirs read_file |;
use AMOS7::N7FS::Disk  qw| disk_init disk_attach |;
use AMOS7::N7FS::Store qw| assimilate |;
use AMOS7::N7FS::Keys  qw| root_open |;
use AMOS7::N7FS::Seal;
use AMOS7::N7FS::Drill
    qw| drill_records drill_latest drill_status drill_write |;

require "$FindBin::RealBin/fixtures/n7fs/helpers.pl";

$ENV{'N7FS_TEST_PACK_LIMIT'} = 0;

my $box  = sandbox();
my $base = $box->{'base'};
make_dirs("$base/tmp");
$ENV{'TMPDIR'} = "$base/tmp";
my $key      = "$base/root.key";
my $passfile = "$base/pass";
write_file( $passfile, "drill pass\ndrill pass\n" );

my $signal_log = "$base/signals";
make_dirs("$base/bin");
write_file(
    "$base/bin/p7c",
    <<'P7C_STUB'
#!/usr/bin/perl
use strict;
use warnings;
open my $log, '>>', $ENV{'N7FS_TEST_SIGNAL_LOG'} or die $!;
print {$log} join( "\t", @ARGV ) . "\n";
close $log or die $!;
P7C_STUB
);
chmod 0755, "$base/bin/p7c" or die $OS_ERROR;
$ENV{'PATH'}                 = "$base/bin:$ENV{'PATH'}";
$ENV{'N7FS_TEST_SIGNAL_LOG'} = $signal_log;

sub signal_count {
    return scalar grep {m|\Aevents\.signal\tdrill\.complete\t|}
        split m|\n|, read_file($signal_log) // '';
}

sub cli {
    my @args = @ARG;
    open( my $pass, '<:raw', $passfile ) or die $OS_ERROR;
    my ( $in, $out, $err ) = ( undef, undef, gensym );
    my $pid
        = open3( $in, $out, $err, $EXECUTABLE_NAME,
        "$FindBin::RealBin/../n7fs", '-pass-fd', fileno($pass), @args );
    close $in;
    my $stdout = do { local $INPUT_RECORD_SEPARATOR; <$out> }
        // '';
    my $stderr = do { local $INPUT_RECORD_SEPARATOR; <$err> }
        // '';
    waitpid $pid, 0;
    return ( $CHILD_ERROR >> 8, $stdout . $stderr );
}

sub open_root {
    my $path = shift;
    open( my $pass, '<:raw', $passfile ) or die $OS_ERROR;
    return root_open( qw| path | => $path, qw| pass_fd | => fileno($pass) );
}

my ( $rc, $out )
    = cli( 'root', 'init', $key, '-argon-m', 1024, '-argon-t', 1 );
ok( $rc == 0, 'root key created' ) or say $out;

my $host_signer
    = AMOS7::N7FS::Sign::key_file_write("$box->{'host'}/host.key");
my $disk = disk_init(
    qw| root |     => $box->{'root'},
    qw| host_dir | => $box->{'host'},
    qw| parent |   => test_signer(),
    qw| name |     => 'drill-test',
    qw| intent |   => 'stage 7',
);
disk_attach(
    qw| root |     => $box->{'root'},
    qw| host_dir | => $box->{'host'},
    qw| disk |     => $disk,
    qw| host |     => $host_signer,
);
my $src = "$box->{'src'}/tree";
make_dirs("$src/nested");
make_dirs("$src/empty");
write_file( "$src/nested/file", "sealed drill contents\n" );
write_file( "$src/second",      "second file\n" );
link "$src/second", "$src/hardlink" or die $OS_ERROR;
symlink 'nested/file', "$src/link" or die $OS_ERROR;
chmod 0640, "$src/nested/file" or die $OS_ERROR;
utime 123456789, 123456789, "$src/nested/file" or die $OS_ERROR;

foreach my $tree (qw| tree-old tree-new |) {
    assimilate(
        qw| root |           => $box->{'root'},
        qw| host_dir |       => $box->{'host'},
        qw| disk |           => $disk,
        qw| host |           => $host_signer,
        qw| paths |          => [$src],
        qw| tree |           => $tree,
        qw| remove |         => 0,
        qw| category_rules | => [],
        qw| protect |        => [],
    );
}
my $holder = "$base/holder";
( $rc, $out )
    = cli( 'seal', $disk, '-root-key', $key, '-out', $holder, '-all-trees' );
ok( $rc == 0, 'two trees sealed to one sandbox holder' ) or say $out;

my $clean = "$base/offline";
make_dirs($clean);
copy( $key, "$clean/root.key" ) or die $OS_ERROR;
chmod 0600, "$clean/root.key";
( $rc, $out ) = cli( 'heads', '-root-key', $key, $holder, '-anchor' );
my ($anchor_line) = $out =~ m|^([A-Z2-7]{7} \d+ \d+)$|m;
ok( $rc == 0 && defined $anchor_line, 'the offline anchor line is recorded' )
    or say $out;
write_file( "$clean/root.key.anchor", "$anchor_line\n" );
chmod 0500, $clean or die $OS_ERROR;
my $before = snapshot($clean);
my $target = "$base/recovered";
( $rc, $out ) = cli(
    '-host-dir',       "$base/clean-host",
    'seal-recover',    '-root-key',
    "$clean/root.key", '-from',
    $holder,           '-tree',
    'tree-old',        $target
);
ok( $rc == 0, 'named-tree recovery works with a key in a 0500 directory' )
    or say $out;
ok( snap_equal( $before, snapshot($clean) ) && !-e "$clean/root.key.state",
    'clean recovery writes nothing beside the offline key' );
ok( read_file("$target/nested/file") eq "sealed drill contents\n"
        && readlink("$target/link") eq 'nested/file',
    'clean recovery restores contents and links'
);

my $state = "$base/explicit-state";
( $rc, $out ) = cli(
    '-host-dir',       "$base/clean-host",
    'seal-recover',    '-root-key',
    "$clean/root.key", '-from',
    $holder,           '-state-dir',
    $state,            '-import-holders'
);
ok( $rc == 0 && -f "$state/registry" && !-e "$clean/root.key.state",
    '-state-dir receives the imported registry instead of the key directory'
) or say $out;

( $rc, $out ) = cli(
    'holder',  'add',  'yourum',    $holder, '-role', 'durable',
    '-domain', 'test', '-root-key', $key
);
ok( $rc == 0, 'the drill holder is registered by name' ) or say $out;
( $rc, $out )
    = cli( '-host-dir', $box->{'host'}, 'drill', $key, '-from', 'yourum' );
ok( $rc == 0
        && $out =~ m|restored tree-new|
        && $out =~ m|verified : contents, manifest, metadata|
        && $out =~ m|drill passed|,
    'drill resolves a registered holder name and verifies the newest tree'
) or say $out;

ok( signal_count() == 1,
    'a drill that started raises one completion signal' );
ok( snap_equal( $before, snapshot($clean) ),
    'a successful drill also leaves the read-only key directory unchanged' );

( $rc, $out ) = cli('drill');
ok( $rc != 0 && $out =~ m|drill needs <root-key>|,
    'a drill without its root key is an argument error'
);
ok( signal_count() == 1,
    'a drill argument error raises no completion signal' );
( $rc, $out ) = cli( 'drill', $key, '-from', 'nosuch' );
ok( $rc != 0
        && $out =~ m|no holder named nosuch ; known : yourum|
        && $out !~ m|no sealed head|,
    'an unknown holder name reports the registered names, not a local path'
) or say $out;
ok( signal_count() == 1, 'an unknown holder raises no completion signal' );

my $root    = open_root($key);
my $records = drill_records( $box->{'host'}, $root );
my $record  = $records->[-1];
ok( @{$records} == 1
        && $record->{'result'} eq 'passed'
        && $record->{'tree'} eq 'tree-new'
        && $record->{'files'} == 3
        && $record->{'bytes'} == 34
        && $record->{'holder_id'} =~ m|\A[A-Z2-7]{26}\z|
        && $record->{'head_version'} >= 1,
    'the passing drill record verifies and carries its required counts'
);
my $drill_path = "$box->{'host'}/receipts/$root->{'root_id'}/drills.json";
ok( -f $drill_path && ( ( CORE::stat $drill_path )[2] & 0777 ) == 0600,
    'the drill record is stored with the root receipts at mode 0600'
);
ok( drill_latest( $box->{'host'}, $root, $holder )->{'tree'} eq 'tree-new',
    'the latest passing drill can be read back by holder' );

my $holder2 = "$base/holder-two";
( $rc, $out )
    = cli( 'seal', $disk, '-root-key', $key, '-out', $holder2, '-all-trees' );
ok( $rc == 0, 'a second holder receives a refreshed head' ) or say $out;
my ( $head2, undef ) = AMOS7::N7FS::Seal::_head_locate( $root, $holder2 );
my ($peer) = grep { ref $head2->{'peers'}{$ARG}{'d'} eq 'HASH' }
    keys $head2->{'peers'}->%*;
ok( defined $peer
        && $head2->{'peers'}{$peer}{'d'}{'tr'} eq 'tree-new'
        && $head2->{'peers'}{$peer}{'d'}{'f'} == 3
        && $head2->{'peers'}{$peer}{'d'}{'b'} == 34,
    'the next head summarizes the last passing drill in its peers'
);

( $rc, $out )
    = cli( '-host-dir', $box->{'host'}, 'drill', '-offline',
    "$clean/root.key", '-from', $holder );
ok( $rc == 0 && $out =~ m|drill passed \[ mode offline|,
    'the attended offline drill opens the copy and verifies its anchor' )
    or say $out;
$records = drill_records( $box->{'host'}, $root );
ok( $records->[-1]{'mode'} eq 'offline'
        && $records->[-1]{'result'} eq 'passed',
    'the offline drill writes a verified root-signed offline record'
);
ok( snap_equal( $before, snapshot($clean) ),
    'the offline drill writes nothing on the read-only key copy' );

chmod 0700, $clean or die $OS_ERROR;
my ( $tag, $version, $time ) = split ' ', $anchor_line;
my ($current_head) = AMOS7::N7FS::Seal::_head_locate( $root, $holder );
write_file( "$clean/root.key.anchor",
    join( ' ', $tag, $current_head->{'version'} + 1, $time ) . "\n" );
chmod 0500, $clean or die $OS_ERROR;
( $rc, $out )
    = cli( '-host-dir', $box->{'host'}, 'drill', '-offline',
    "$clean/root.key", '-from', $holder );
ok( $rc != 0 && $out =~ m|offline anchor mismatch.*below anchor|,
    'a wrong offline anchor is reported as rollback evidence'
) or say $out;
$records = drill_records( $box->{'host'}, $root );
ok( $records->[-1]{'mode'} eq 'offline'
        && $records->[-1]{'result'} eq 'failed',
    'a wrong anchor leaves a signed failed offline record'
);
chmod 0700, $clean or die $OS_ERROR;
write_file( "$clean/root.key.anchor", "$anchor_line\n" );
chmod 0500, $clean or die $OS_ERROR;

( $rc, $out )
    = cli( '-host-dir', $box->{'host'}, 'drill', $key,
    '-from', $holder, '-max-bytes', 10 );
$records = drill_records( $box->{'host'}, $root );
ok( $rc == 0
        && $records->[-1]{'mode'} eq 'sampled'
        && $records->[-1]{'max_bytes'} == 10
        && $records->[-1]{'bytes'} <= 10,
    'the attended main-root drill honours its byte budget'
) or say $out;

( $rc, $out ) = cli( 'key-copy-moved', $root->{'root_id'} );
ok( $rc == 0 && $out =~ m|offline-copy drill due now|,
    'key-copy-moved makes the offline drill due immediately'
) or say $out;
my $items = drill_status(
    qw| host_dir | => $box->{'host'},
    qw| root |     => $root,
);
my ($offline_item)
    = grep { $ARG->{'name'} eq 'offline-copy drill' } @{$items};
ok( $offline_item->{'movement_due'} && $offline_item->{'overdue'},
    'overdue reporting includes the key-copy movement event'
);
( $rc, $out )
    = cli( '-host-dir', $box->{'host'}, 'drill', '-offline',
    "$clean/root.key", '-from', $holder );
ok( $rc == 0, 'an offline drill clears the movement due event' ) or say $out;
$items = drill_status(
    qw| host_dir | => $box->{'host'},
    qw| root |     => $root,
);
($offline_item) = grep { $ARG->{'name'} eq 'offline-copy drill' } @{$items};
ok( !$offline_item->{'overdue'},
    'the offline cadence is current after a drill' );
$records = drill_records( $box->{'host'}, $root );
{
    local $ENV{'N7FS_TEST_NTIME'} = $records->[-1]{'time'};
    ( $rc, $out ) = cli( 'key-copy-moved', $root->{'root_id'} );
}
$items = drill_status(
    qw| host_dir | => $box->{'host'},
    qw| root |     => $root,
);
($offline_item) = grep { $ARG->{'name'} eq 'offline-copy drill' } @{$items};
ok( $offline_item->{'movement_due'},
    'a copy moved in the same ntime unit as its last drill is still due' );
{
    local $ENV{'N7FS_TEST_NTIME'} = $records->[-1]{'time'};
    ( $rc, $out )
        = cli( '-host-dir', $box->{'host'}, 'drill', '-offline',
        "$clean/root.key", '-from', $holder );
}
ok( $rc == 0, 'a same-ntime offline drill acknowledges the movement' )
    or say $out;
$items = drill_status(
    qw| host_dir | => $box->{'host'},
    qw| root |     => $root,
);
($offline_item) = grep { $ARG->{'name'} eq 'offline-copy drill' } @{$items};
ok( !$offline_item->{'movement_due'},
    'the same-ntime movement pending flag is cleared' );
$records = drill_records( $box->{'host'}, $root );
require AMOS7::NTIME;
my $later = $records->[-1]{'time'} + AMOS7::NTIME::parse_y_age('3Y1');
$items = drill_status(
    qw| host_dir | => $box->{'host'},
    qw| root |     => $root,
    qw| now |      => $later,
);
($offline_item) = grep { $ARG->{'name'} eq 'offline-copy drill' } @{$items};
ok( $offline_item->{'overdue'}, 'the offline drill is overdue after 3Y1' );
{
    local $ENV{'N7FS_TEST_NTIME'} = $later;
    ( $rc, $out )
        = cli( '-host-dir', $box->{'host'}, 'drill', '-offline',
        "$clean/root.key", '-from', $holder );
}
ok( $rc == 0, 'a later attended offline drill can clear the cadence' )
    or say $out;
$items = drill_status(
    qw| host_dir | => $box->{'host'},
    qw| root |     => $root,
    qw| now |      => $later,
);
($offline_item) = grep { $ARG->{'name'} eq 'offline-copy drill' } @{$items};
ok( !$offline_item->{'overdue'},
    'the 3Y1 overdue state clears after a drill' );
ok( snap_equal( $before, snapshot($clean) ),
    'all offline drill outcomes leave the key copy unchanged' );
( $rc, $out ) = cli( 'status', $disk );
ok( $rc == 0
        && $out =~ m|holder drill : overdue|
        && $out =~ m|attended main-root drill :|
        && $out =~ m|offline-copy drill : current|,
    'n7fs status shows all three drill schedules without opening the root'
) or say $out;

my $good_record = read_file($drill_path);
my $decoded     = JSON::PP::decode_json( [ split m|\n|, $good_record ]->[0] );
$decoded->{'drill'}{'files'}++;
open( my $forge, '>>:raw', $drill_path ) or die $OS_ERROR;
print {$forge} JSON::PP::encode_json($decoded) . "\n";
close $forge or die $OS_ERROR;
refused(
    sub { drill_records( $box->{'host'}, $root ) },
    qr|drill record signature does not verify|,
    'a forged drill record is refused'
);
write_file( $drill_path, $good_record );
chmod 0600, $drill_path;

my ( undef, undef, $map, $base_spec )
    = AMOS7::N7FS::Seal::_context( $root, $holder, 0 );
my ($address) = grep { exists $map->{'nodes'}{$ARG} }
    sort keys $map->{'nodes'}->%*;
my $entry     = $map->{'nodes'}{$address};
my $blob      = "$base_spec/$entry->{'blob'}";
my $good_blob = read_file($blob);
substr( $good_blob, -1, 1 ) = chr( ord( substr( $good_blob, -1, 1 ) ) ^ 1 );
write_file( $blob, $good_blob );
( $rc, $out )
    = cli( '-host-dir', $box->{'host'},
    'drill', "$clean/root.key", '-from', $holder, '-tree', 'tree-new' );
ok( $rc != 0
        && $out =~ m|drill FAILED|
        && $out =~ m|blob address mismatch|
        && $out =~ m{scratch (?:kept|was empty, removed) : \S*n7fs-drill-},
    'a damaged chunk fails precisely, non-zero, with its scratch path'
) or say $out;
my ($kept) = $out =~ m|scratch kept : (\S+)|;
remove_tree($kept) if defined $kept and $kept =~ m|\A\Q$base\E/tmp/|;
$records = drill_records( $box->{'host'}, $root );
ok( $records->[-1]{'result'} eq 'failed'
        && $records->[-1]{'error'} =~ m|blob address mismatch|,
    'the failed drill has its own verifiable signed record'
);
ok( snap_equal( $before, snapshot($clean) ),
    'a failed drill still writes nothing beside the key' );

## a drill that failed before reaching the sealed head has no holder id : ##
## its record must not make the whole record file unreadable [ 2026-12-03 ##
## place refused every holder on azurum because of one such record ]      ##
drill_write(
    qw| root |      => $root,
    qw| host_dir |  => $box->{'host'},
    qw| holder |    => $holder,
    qw| holder_id | => '',
    qw| result |    => qw| failed |,
    qw| error |     => 'no sealed head reached',
);
$records = eval { drill_records( $box->{'host'}, $root ) };
ok( ref $records eq 'ARRAY'
        && $records->[-1]{'result'} eq 'failed'
        && $records->[-1]{'holder_id'} eq '',
    'a failed drill record without a holder id stays readable'
) or say $EVAL_ERROR;
ok( !eval {
        drill_write(
            qw| root |      => $root,
            qw| host_dir |  => $box->{'host'},
            qw| holder |    => $holder,
            qw| holder_id | => '',
            qw| result |    => qw| passed |,
        );
        drill_records( $box->{'host'}, $root );
        1;
    },
    'a passed drill record still needs a valid holder id'
);

## free space : a restore that cannot fit is refused before it starts ##
{
    require AMOS7::N7FS::Drill;
    local $AMOS7::N7FS::Drill::FREE_BYTES = sub { return 100 * 1024**2 };
    my $err = eval {
        AMOS7::N7FS::Drill::_space_check( '/scratch', 500 * 1024**2 );
        1;
    } ? '' : $EVAL_ERROR;
    ok( $err
            =~ m|drill needs about 589\.0 MiB, the scratch filesystem has 100\.0 MiB free \[ /scratch \] ; use -scratch <dir>, a larger TMPDIR or -max-bytes \[ TMPDIR seen : |,
        'space : a tree larger than the scratch is refused with the sizes'
    );
    ok( eval {
            AMOS7::N7FS::Drill::_space_check( '/scratch', 10 * 1024**2 );
            1;
        },
        'space : a tree that fits passes'
    );
    local $AMOS7::N7FS::Drill::FREE_BYTES = sub { return undef };
    ok( eval {
            AMOS7::N7FS::Drill::_space_check( '/scratch', 9 * 1024**4 );
            1;
        },
        'space : unknown free space skips the check'
    );
}
ok( ( $AMOS7::N7FS::Drill::FREE_BYTES->( $box->{'host'} ) // '' )
        =~ m|\A\d+\z|,
    'space : df reports the free bytes of a real directory'
);
## -scratch : the restore goes where it is told, a missing folder is ##
## refused                                                           ##
{
    my $scratch = "$box->{'host'}/scratch-here";
    mkdir $scratch or die $OS_ERROR;
    ( $rc, $out )
        = cli( '-host-dir', $box->{'host'}, 'drill', $key, '-from',
        'yourum', '-scratch', $scratch );
    ok( $out =~ m|drill passed|
            || $out
            =~ m{scratch (?:kept|was empty, removed) : \Q$scratch\E/n7fs-drill-},
        '-scratch : the restore goes into the named folder'
    ) or say $out;
    ( $rc, $out )
        = cli( '-host-dir', $box->{'host'}, 'drill', $key, '-from',
        'yourum', '-scratch', "$scratch/missing" );
    ok( $rc != 0
            && $out =~ m|drill scratch .*missing is not a writable directory|,
        '-scratch : a missing folder is refused at the start'
    ) or say $out;
}

chmod 0700, $clean or die $OS_ERROR;

## empty leftovers of hard-stopped drills go, folders with files stay ##
{
    my $base = File::Temp::tempdir(
        'n7fs-leftover-XXXXXX',
        TMPDIR  => 1,
        CLEANUP => 1
    );
    mkdir "$base/n7fs-drill-AAAAAA"          or die $OS_ERROR;
    mkdir "$base/n7fs-recovery-state-BBBBBB" or die $OS_ERROR;
    mkdir "$base/n7fs-drill-CCCCCC"          or die $OS_ERROR;
    mkdir "$base/n7fs-drill-CCCCCC/tree"     or die $OS_ERROR;
    open my $fh, '>', "$base/n7fs-drill-CCCCCC/tree/kept" or die $OS_ERROR;
    close $fh;
    mkdir "$base/other-AAAAAA" or die $OS_ERROR;
    AMOS7::N7FS::Drill::_remove_empty_leftovers($base);
    ok( !-d "$base/n7fs-drill-AAAAAA"
            && !-d "$base/n7fs-recov" . "ery-state-BBBBBB",
        'empty drill leftovers are removed'
    );
    ok( -f "$base/n7fs-drill-CCCCCC/tree/kept",
        'a drill leftover with a file stays for inspection' );
    ok( -d "$base/other-AAAAAA", 'folders of other names stay' );
}

done();

#,,,.,,,.,,..,..,,...,,..,,..,...,..,,,.,,.,.,..,,...,...,,.,,,,.,,,,,...,..,,
#J7TR5QAKJQLL44SREENFAM674EC2YLPGGW35MQUK6PBD5EVWUZX32UE7REFC7MZ4A4SF76DTIP6EQ
#\\\|FKNPIZOIBBXXMQA4XKIJGDSXIFCJUQ3LUWA4VAJPGTK2NGIVQUY \ / AMOS7 \ YOURUM ::
#\[7]QKACNYXC4BHCF6HOPMKUMAX3CCIXVM7FXWYDRIOQ5OTW2TNUGQBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
