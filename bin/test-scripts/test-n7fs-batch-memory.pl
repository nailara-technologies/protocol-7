#!/usr/bin/perl
use v5.32.0;
use strict;
use English;
use warnings;

## holder batch uploads : peak rss stays bounded for receiver and tar paths

use FindBin;
BEGIN { unshift @INC, "$FindBin::RealBin/../../data/lib-path/pm" }
use AMOS7::N7FS         qw| make_dirs read_file |;
use AMOS7::N7FS::Sum    qw| bmw384_bytes bmw_b32 |;
use AMOS7::N7FS::Holder qw| holder_put_batch |;

require "$FindBin::RealBin/fixtures/n7fs/helpers.pl";

my $count = $ENV{'N7FS_TEST_BATCH_COUNT'}     // 300;
my $bytes = $ENV{'N7FS_TEST_BATCH_BYTES'}     // 16 * 1024**2;
my $limit = $ENV{'N7FS_TEST_BATCH_RSS_LIMIT'} // 2 * 1024 * 1024;
die 'batch count and blob size must be positive' if $count < 1 or $bytes < 8;

if ( @ARGV and $ARGV[0] eq qw| batch-child | ) {
    my $mode = $ARGV[1] // '';
    die 'unknown batch mode'
        if $mode ne qw| receiver | and $mode ne qw| tar |;
    my $box    = sandbox();
    my $base   = $box->{'base'};
    my $remote = "$base/remote";
    my $spool  = "$base/spool";
    make_dirs( $remote, 0700 );
    make_dirs( $spool,  0700 );
    $ENV{'N7FS_SSH_BACKOFF'} = '0,0,0,0,0';

    my $fill = 'bounded-holder-batch-' x 1024;
    my @items;
    foreach my $index ( 0 .. $count - 1 ) {
        my $repeats = int( $bytes / length($fill) ) + 1;
        my $content
            = substr( pack( 'Q>', $index ) . ( $fill x $repeats ), 0,
            $bytes );
        my $name = bmw_b32( bmw384_bytes($content) );
        write_file( "$spool/$name", $content );
        push @items, [ "$spool/$name", $name, qw| map | ];
    }

    my $spec;
    if ( $mode eq qw| receiver | ) {
        my $forced = "$base/forced-ssh.sh";
        copy_tree( "$FindBin::RealBin/fixtures/n7fs/forced-ssh.sh", $forced );
        chmod 0755, $forced or die $OS_ERROR;
        $ENV{'N7FS_SSH'}       = $forced;
        $ENV{'FORCED_PERL'}    = $EXECUTABLE_NAME;
        $ENV{'FORCED_RECEIVE'} = "$FindBin::RealBin/../n7fs-receive";
        $ENV{'FORCED_DIR'}     = $remote;
        $ENV{'FORCED_ARGS'}    = '';
        $spec                  = 'ssh-receiver:memory:/holder';
    } else {
        my $fake = "$base/fake-ssh.sh";
        copy_tree( "$FindBin::RealBin/fixtures/n7fs/fake-ssh.sh", $fake );
        chmod 0755, $fake or die $OS_ERROR;
        $ENV{'N7FS_SSH'}         = $fake;
        $ENV{'FAKE_SSH_LOG'}     = "$base/ssh.log";
        $ENV{'FAKE_HOLDER_ROOT'} = $remote;
        write_file( "$base/ssh.log", '' );
        $spec = 'ssh:memory:/holder';
    }

    my $ok     = eval { holder_put_batch( $spec, \@items ); 1 };
    my $error  = $EVAL_ERROR;
    my $status = read_file('/proc/self/status') // die 'no proc status';
    my ($peak) = $status =~ m|^VmHWM:\s+(\d+) kB|m;
    die 'no VmHWM' if not defined $peak;
    say "batch mode=$mode blobs=$count blob_bytes=$bytes peak_kib=$peak";
    die $error if not $ok;
    exit 0;
}

sub run_mode {
    my ( $base, $mode ) = @ARG;
    my $out = "$base/$mode.out";
    my $pid = fork // die "fork : $OS_ERROR";
    if ( $pid == 0 ) {
        open( STDOUT, '>:raw', $out )     or exit 98;
        open( STDERR, '>&',    \*STDOUT ) or exit 98;
        exec( $EXECUTABLE_NAME, $PROGRAM_NAME, 'batch-child', $mode )
            or exit 99;
    }
    waitpid $pid, 0;
    my $text = read_file($out) // '';
    say $text;
    my ($peak) = $text =~ m|peak_kib=(\d+)|;
    ok( $CHILD_ERROR == 0 && defined $peak,
        "$mode batch upload and readback complete"
    );
    ok( defined $peak && $peak < $limit,
        "$mode peak rss stays below $limit KiB [ measured "
            . ( $peak // 'unknown' )
            . ' KiB ]'
    );
    return;
}

my $box = sandbox();
run_mode( $box->{'base'}, $ARG ) for qw| receiver tar |;

done();

#,,,.,,,.,,.,,.,,,..,,.,.,,..,...,.,,,..,,,..,..,,...,...,.,.,..,,...,,.,,,,.,
#PDZBV2I2VPG66VT2OJUC5XSYWMEHRQ6BQAQQ6CVQ2J6ZRETFXJFRKFSVEUR57CWC2JZSCPGJ27RN4
#\\\|X2YCQFV6W4OK7ZKJX3YOD4EOLNHROVKXHUHH5QI3HHKBSHO7YOI \ / AMOS7 \ YOURUM ::
#\[7]34T6PXBBFARL7N5YN6JARGUF3ZBQKY7UOQDZ4KPDUDKGDRSCOCDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
