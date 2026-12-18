#!/usr/bin/perl
use v5.32.0;
use strict;
use English;
use warnings;

use FindBin;
BEGIN { unshift @INC, "$FindBin::RealBin/../../data/lib-path/pm" }

use AMOS7::N7FS        qw| read_file make_dirs |;
use AMOS7::N7FS::Disk  qw| disk_init disk_attach |;
use AMOS7::N7FS::Store qw| assimilate |;
use AMOS7::N7FS::Keys  qw| root_init root_open |;
use AMOS7::N7FS::Seal;
use AMOS7::N7FS::Drill qw| drill_run |;
use AMOS7::N7FS::Holder;

require "$FindBin::RealBin/fixtures/n7fs/helpers.pl";

$ENV{'N7FS_TEST_PACK_LIMIT'}       = 0;
$ENV{'N7FS_TEST_MANIFEST_ENTRIES'} = 1;
my $box  = sandbox();
my $base = $box->{'base'};
make_dirs("$base/tmp");
$ENV{'TMPDIR'} = "$base/tmp";
my $pass = "$base/pass";
write_file( $pass, "pw\npw\n" );
open( my $pass_in, '<:raw', $pass ) or die $OS_ERROR;
root_init(
    qw| path |    => "$base/root.key",
    qw| pass_fd | => fileno($pass_in),
    qw| m |       => 1024,
    qw| t |       => 1,
    qw| p |       => 1,
);
seek $pass_in, 0, 0 or die $OS_ERROR;
my $root = root_open(
    qw| path |    => "$base/root.key",
    qw| pass_fd | => fileno($pass_in)
);
$root->{'host_dir'} = $box->{'host'};
my $signer = test_signer();
my $disk   = disk_init(
    qw| root |     => $box->{'root'},
    qw| host_dir | => $box->{'host'},
    qw| parent |   => test_signer(),
    qw| name |     => 'batch-fetch',
    qw| intent |   => 'fixture only',
);
disk_attach(
    qw| root |     => $box->{'root'},
    qw| host_dir | => $box->{'host'},
    qw| disk |     => $disk,
    qw| host |     => $signer,
);
my $src = "$box->{'src'}/tree";
make_dirs($src);
write_file( "$src/file.$ARG", "fixture file $ARG\n" ) for 1 .. 31;
assimilate(
    qw| root |           => $box->{'root'},
    qw| host_dir |       => $box->{'host'},
    qw| disk |           => $disk,
    qw| host |           => $signer,
    qw| paths |          => [$src],
    qw| tree |           => 'tree',
    qw| remove |         => 0,
    qw| category_rules | => [],
    qw| protect |        => [],
);
my $holder = "$base/holder";
AMOS7::N7FS::Seal::seal_nodes(
    qw| root |      => $root,
    qw| holder |    => $holder,
    qw| disk |      => $disk,
    qw| disk_root | => $box->{'root'},
    qw| host_dir |  => $box->{'host'},
    qw| addresses | => [],
    qw| trees |     => ['tree'],
);
my ( undef, undef, $local_map, $local_base )
    = AMOS7::N7FS::Seal::_context( $root, $holder, 1 );
my $tree = $local_map->{'trees'}{'tree'};
my $index
    = AMOS7::N7FS::Seal::_manifest_index_read( $root, $local_base, undef,
    $tree );
my $chunks = scalar $index->{'chunks'}->@*;
ok( $chunks == 32, 'the fixture has 32 manifest chunks' );

my $forced = "$base/forced-ssh.sh";
copy_tree( "$FindBin::RealBin/fixtures/n7fs/forced-ssh.sh", $forced );
chmod 0755, $forced or die $OS_ERROR;
my $log = "$base/receiver.log";
write_file( $log, '' );
$ENV{'N7FS_SSH'}         = $forced;
$ENV{'N7FS_SSH_BACKOFF'} = '0,0,0,0,0';
$ENV{'FORCED_PERL'}      = $EXECUTABLE_NAME;
$ENV{'FORCED_RECEIVE'}   = "$FindBin::RealBin/../n7fs-receive";
$ENV{'FORCED_DIR'}       = $holder;
$ENV{'FORCED_ARGS'}      = '';
$ENV{'FORCED_LOG'}       = $log;

sub counted_drill {
    my ( $spec, $name ) = @ARG;
    my ( $requests, $pre, $context, $restoring ) = ( 0, 0, 0, 0 );
    my $original_context = \&AMOS7::N7FS::Seal::_context;
    my $original_restore = \&AMOS7::N7FS::Seal::_restore_node;
    my $result;
    {
        no warnings qw| redefine |;
        local $AMOS7::N7FS::Holder::TEST_REQUEST = sub {
            $requests++;
            $pre++ if not $restoring;
            return;
        };
        local *AMOS7::N7FS::Seal::_context = sub {
            my @got = $original_context->(@ARG);
            $context = $requests;
            return @got;
        };
        local *AMOS7::N7FS::Seal::_restore_node = sub {
            $restoring = 1;
            return $original_restore->(@ARG);
        };
        $result = drill_run(
            qw| root |      => $root,
            qw| holder |    => $spec,
            qw| tree |      => 'tree',
            qw| max_bytes | => 1024 * 1024,
            qw| host_dir |  => $box->{'host'},
        );
    }
    say ": $name : pre=$pre context=$context manifest=" . ( $pre - $context );
    return ( $result, $pre, $context );
}

my ( $new, $new_pre, $new_context )
    = counted_drill( 'ssh-receiver:batch:/holder', 'new receiver' );
ok( $new->{'files'} == 31 && $new->{'result'} eq 'passed',
    'the batched fixture drill restores and verifies every file'
);
ok( $new_pre - $new_context == 1 + int( ( $chunks + 63 ) / 64 ),
    'two manifest reads take one index fetch and one chunk window'
);

write_file( $log, '' );
$ENV{'FORCED_NO_SESSION'} = 1;
my ( $old, $old_pre, $old_context )
    = counted_drill( 'ssh-receiver:old:/holder', 'old receiver' );
delete $ENV{'FORCED_NO_SESSION'};
ok( $old->{'files'} == 31 && $old->{'result'} eq 'passed',
    'an old receiver completes the same verified drill'
);
ok( $old_pre - $old_context == 2,
    'the old receiver uses one multi-get for each manifest level' );
my @commands = grep {length} split m|\n|, read_file($log) // '';
ok( scalar( grep { $ARG eq 'session' } @commands ) == 1,
    'session refusal is detected once for the old receiver'
);
ok( scalar( grep {m|\Aget \S+ \S+|} @commands ) >= 2,
    'the fallback uses multi-item get commands'
);

done();

#,,,,,,.,,.,.,,,,,,,.,.,.,,,,,..,,.,,,.,,,.,,,..,,...,...,...,.,.,.,,,...,,..,
#R3UZV6C6DHVSAR4JPBWM3U6PQK3ASSWGE2DELCXIYCTCRGFBVLZ54PM7KBZFOFE7R2JXJOMUFMJ6I
#\\\|FIMK7HVKVLA4K24ZWUNVQBX7CXMSGJAPHAWZKUSN52KDK5PDVTD \ / AMOS7 \ YOURUM ::
#\[7]UWIPN2WUDGJB22K5BXXZYYHTIEAXO6UGS7KFAUMJ5EUICDDWUYBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
