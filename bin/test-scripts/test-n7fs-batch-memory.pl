#!/usr/bin/perl
use v5.32.0;
use strict;
use English;
use warnings;

## holder batch uploads : peak rss stays bounded for receiver and tar paths

use FindBin;
BEGIN { unshift @INC, "$FindBin::RealBin/../../data/lib-path/pm" }
use AMOS7::N7FS         qw| make_dirs read_file |;
use AMOS7::N7FS::Sum    qw| bmw384_bytes bmw384_fh bmw_b32 |;
use AMOS7::N7FS::Holder qw| holder_put_batch |;

## the sandbox writes ~10 GB : on a tmpfs TMPDIR that is RAM, and the host ##
## memory guard kills the largest process                                  ##
## [ 2026-12-03 : a render in invoke.ai was lost ] -- move to a disk       ##
## directory, never tmpfs                                                  ##
BEGIN {
    my $tmp  = $ENV{'TMPDIR'}                                     // '/tmp';
    my $type = qx{findmnt -no FSTYPE --target "$tmp" 2>/dev/null} // '';
    if ( $type =~ m|^tmpfs| ) {
        my $disk = ( $ENV{'HOME'} // '' ) . '/.cache/n7fs-test-tmp';
        mkdir $disk, 0700 if not -d $disk;
        die "TMPDIR $tmp is tmpfs and $disk is not usable\n" if not -d $disk;
        $ENV{'TMPDIR'} = $disk;
    }
}
require "$FindBin::RealBin/fixtures/n7fs/helpers.pl";

## quick by default [ ~45 s ] : 24 blobs of 16 MiB through a 32 MiB window  ##
## -- twelve windows, the limit below the batch size, so a batch held whole ##
## fails. P7_TEST_FULL=1 : 300 blobs [ ~10 GB of writes, past 15 min ], the ##
## default 256 MiB window and a 2 GiB limit                                 ##
my $full  = $ENV{'P7_TEST_FULL'}          // '';
my $count = $ENV{'N7FS_TEST_BATCH_COUNT'} // ( $full ? 300 : 24 );
my $bytes = $ENV{'N7FS_TEST_BATCH_BYTES'} // 16 * 1024**2;
$ENV{'N7FS_BATCH_WINDOW_BYTES'} //= 32 * 1024**2 if not $full;
my $limit = $ENV{'N7FS_TEST_BATCH_RSS_LIMIT'}
    // ( $full ? 2 * 1024 * 1024 : int( $count * $bytes / 1024 * 3 / 4 ) );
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
        ## written in 1 MiB pieces : a large blob must not be built in ##
        ## memory here, the peak measures the upload only              ##
        my $piece   = 1024**2;
        my $repeats = int( $piece / length($fill) ) + 1;
        my $chunk   = substr( $fill x $repeats, 0, $piece );
        my $temp    = "$spool/blob.$index";
        open( my $out, '>:raw', $temp ) or die $OS_ERROR;
        print {$out} pack( 'Q>', $index );
        my $left = $bytes - 8;

        while ( $left > 0 ) {
            my $take = $left < $piece ? $left : $piece;
            print {$out} substr( $chunk, 0, $take );
            $left -= $take;
        }
        close $out                         or die $OS_ERROR;
        open( my $sum_in, '<:raw', $temp ) or die $OS_ERROR;
        my $name = bmw_b32( bmw384_fh($sum_in) );
        close $sum_in;
        rename $temp, "$spool/$name" or die $OS_ERROR;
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
    my ( $base, $mode, $env, $limit_kib ) = @ARG;
    $limit_kib //= $limit;
    my $out = "$base/$mode.out";
    my $pid = fork // die "fork : $OS_ERROR";
    if ( $pid == 0 ) {
        open( STDOUT, '>:raw', $out )     or exit 98;
        open( STDERR, '>&',    \*STDOUT ) or exit 98;
        $ENV{$ARG} = $env->{$ARG} for keys %{ $env // {} };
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
    ok( defined $peak && $peak < $limit_kib,
        "$mode peak rss stays below $limit_kib KiB [ measured "
            . ( $peak // 'unknown' )
            . ' KiB ]'
    );
    return;
}

my $box = sandbox();
run_mode( $box->{'base'}, $ARG ) for qw| receiver tar |;

## one blob larger than the session window streams instead of being read ##
## whole [ 2026-12-03 : a place worker reached 11.5 GB on one blob ]     ##
my $large = 192 * 1024**2;
run_mode(
    $box->{'base'},
    qw| receiver |,
    {   'N7FS_TEST_BATCH_COUNT'   => 1,
        'N7FS_TEST_BATCH_BYTES'   => $large,
        'N7FS_BATCH_WINDOW_BYTES' => 16 * 1024**2,
    },
    int( $large / 1024 / 2 )
);

done();

#,,.,,.,.,,,,,,.,,,,,,,,.,..,,.,,,..,,...,.,.,..,,...,...,...,..,,.,,,,.,,.,,,
#3N7JDWQRET2JBSUSLUFI2EO6BXUMAMJULXARFEC42QK22GQSVWNBFO3DYRAGUEBQISRSK7XSEAGDK
#\\\|MCP7U54Y4GQM4LMAYS6X3O7UGIFKD7UPK6UHZSB5KKNXRTPZGZG \ / AMOS7 \ YOURUM ::
#\[7]LRT2NPRFJ47RVWS2M2M6Y7O6H65T2RFAZ7XLQJEAEAS2RCO7NYCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
