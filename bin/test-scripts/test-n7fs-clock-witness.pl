#!/usr/bin/perl
use v5.32.0;
use strict;
use English;
use warnings;

use FindBin;
BEGIN { unshift @INC, "$FindBin::RealBin/../../data/lib-path/pm" }
use AMOS7::N7FS qw| make_dirs read_file |;
use AMOS7::N7FS::Placement;

require "$FindBin::RealBin/fixtures/n7fs/helpers.pl";

my $box     = sandbox();
my $hdir    = $box->{'host'};
my $root_id = 'clock-witness-root';
make_dirs( "$hdir/clock-floor", 0700 );
my $path      = "$hdir/clock-floor/$root_id";
my $boot_path = "$path.boot";

my $boot_id  = 'boot-a';
my $boottime = 1000;
local $AMOS7::N7FS::Placement::BOOT_ID  = sub { return $boot_id };
local $AMOS7::N7FS::Placement::BOOTTIME = sub { return $boottime };

my $floor = 10_000_000;
write_file( $path, "$floor\n" );
ok( AMOS7::N7FS::Placement::n7fs_now( $hdir, $root_id, $floor, 0 ) == $floor
        && !-e $boot_path,
    'an old one-line floor without a boot witness is still read'
);

my $pause = 14 * 86400 * 4200;
my $now   = $floor + $pause;
$boottime += $pause / 4200;
write_file( $boot_path, "$boot_id 1000\n" );
my $confirm_calls = 0;
my @warnings;
my $accepted;
{
    local $SIG{'__WARN__'} = sub { push @warnings, @_ };
    $accepted = AMOS7::N7FS::Placement::n7fs_now( $hdir, $root_id, $now, 1, 0,
        sub { $confirm_calls++; return () } );
}
ok( $accepted == $now, 'the same boot accepts a pause matching boottime' );
ok( read_file($path) eq "$now\n", 'the accepted pause updates the floor' );
ok( read_file($boot_path) eq "$boot_id $boottime\n",
    'the accepted pause updates the boot witness'
);
ok( $confirm_calls == 0, 'a same-boot witness needs no holder query' );
ok( grep( {m|\An7fs : clock step \Q$pause\E accepted : same boot\n\z|}
        @warnings ),
    'the same-boot acceptance is reported on stderr'
);

$boottime += 60;
$now      += $pause;
$confirm_calls = 0;
refused(
    sub {
        AMOS7::N7FS::Placement::n7fs_now( $hdir, $root_id, $now, 1, 0,
            sub { $confirm_calls++; return $now } );
    },
    qr|clock step .* exceeds 1Y2|,
    'the same boot refuses a step far beyond elapsed boottime'
);
ok( $confirm_calls == 0,
    'a failed same-boot witness does not fall back to a holder query' );
ok( read_file($path) eq $now - $pause . "\n",
    'a refused boot witness leaves the floor unchanged'
);

$boot_id = 'boot-b';
$now += $pause;
@warnings = ();
{
    local $SIG{'__WARN__'} = sub { push @warnings, @_ };
    $accepted = AMOS7::N7FS::Placement::n7fs_now( $hdir, $root_id, $now, 1, 0,
        sub { return $now } );
}
ok( $accepted == $now
        && grep( {m|accepted : holder clock agrees|} @warnings ),
    'another boot accepts an agreeing holder clock'
);

$boot_id = 'boot-c';
$now += $pause;
refused(
    sub {
        AMOS7::N7FS::Placement::n7fs_now(
            $hdir, $root_id, $now, 1, 0,
            sub {
                return $now + $AMOS7::N7FS::Placement::CLOCK_WARN_SKEW + 1;
            }
        );
    },
    qr|clock step .* exceeds 1Y2|,
    'another boot refuses a holder clock beyond 1Y4'
);

$now += $pause;
refused(
    sub {
        AMOS7::N7FS::Placement::n7fs_now(
            $hdir, $root_id, $now, 1, 0,
            sub {
                return ( $now,
                    $now - $AMOS7::N7FS::Placement::CLOCK_WARN_SKEW - 1 );
            }
        );
    },
    qr|clock step .* exceeds 1Y2|,
    'one disagreeing holder clock defeats the witness'
);

$now += $pause;
refused(
    sub {
        AMOS7::N7FS::Placement::n7fs_now( $hdir, $root_id, $now, 1 );
    },
    qr|clock step .* exceeds 1Y2|,
    'another boot without a holder witness is refused'
);
$accepted = AMOS7::N7FS::Placement::n7fs_now( $hdir, $root_id, $now, 1, 1 );
ok( $accepted == $now
        && read_file($path) eq "$now\n"
        && read_file($boot_path) eq "$boot_id $boottime\n",
    'accept-clock overrides a missing holder witness and updates both files'
);

my $old_root = 'clock-witness-old-root';
my $old_path = "$hdir/clock-floor/$old_root";
write_file( $old_path, "$floor\n" );
$now      = $floor + $pause;
$accepted = AMOS7::N7FS::Placement::n7fs_now( $hdir, $old_root, $now, 1, 0,
    sub { return $now } );
ok( $accepted == $now
        && read_file("$old_path.boot") eq "$boot_id $boottime\n",
    'a holder can witness an old floor without a boot file'
);

ok( AMOS7::N7FS::Placement::clock_floor_reset( $hdir, $root_id )
        && !-e $path
        && !-e $boot_path,
    'resetting a floor also resets its boot witness'
);

require AMOS7::N7FS::Holder;
require AMOS7::N7FS::Seal;
my $receipt_root  = 'receipt-witness-root';
my $receipt_floor = "$hdir/clock-floor/$receipt_root";
write_file( $receipt_floor, "$floor\n" );
$now = $floor + $pause;
my $holder_queries = 0;
my $receipt;
{
    local $AMOS7::N7FS::CLOCK              = sub { return $now };
    local *AMOS7::N7FS::Holder::holder_now = sub {
        $holder_queries++;
        return $now;
    };
    local *AMOS7::N7FS::Seal::receipt_record = sub {return};
    $receipt = AMOS7::N7FS::Placement::receipt_write(
        qw| host_dir | => $hdir,
        qw| root |     => {
            qw| signer |  => test_signer(),
            qw| root_id | => $receipt_root,
        },
        qw| spec |    => 'ssh:witness:/holder',
        qw| version | => 1,
        qw| nodes |   => 1,
        qw| samples | => 1,
    );
}
ok( $receipt->{'time'} == $now
        && $holder_queries == 1
        && read_file($receipt_floor) eq "$now\n",
    'a receipt write confirms a large step with its remote holder'
);

## no boot id [ no /proc ] : small steps still raise, nothing is refused ##
## for it                                                                ##
{
    my $plain_root = 'clock-witness-no-boot';
    my $plain      = "$hdir/clock-floor/$plain_root";
    write_file( $plain, "1000\n" );
    local $AMOS7::N7FS::Placement::BOOT_ID = sub { return undef };
    ok( AMOS7::N7FS::Placement::n7fs_now( $hdir, $plain_root, 2000, 1 )
            == 2000 && read_file($plain) eq "2000\n" && !-e "$plain.boot",
        'without a boot id a small step still raises the floor'
    );
    refused(
        sub {
            AMOS7::N7FS::Placement::n7fs_now( $hdir, $plain_root,
                2000 + $pause, 1 );
        },
        qr|clock step .* exceeds 1Y2|,
        'without a boot id a large unwitnessed step is refused'
    );
}

done();

#,,,.,,.,,.,.,,,,,...,.,,,,,,,,,,,,,,,..,,,,,,..,,...,...,.,.,.,.,,,,,.,,,..,,
#ILXVO2GGUVVPVDQYNREF3DKIQ3S5UNZRKDX7WVJCVTCH23WHHBNABZJVT35JWXRA7LPCSNST4AA64
#\\\|AKR6WHXK6U2CQ3E47BG2P7YORFFARD6JEVWZQ7W7BPUL6I7CKJR \ / AMOS7 \ YOURUM ::
#\[7]EH6UKKYRZKOJEHZMU3SUUKTZWSA32TFUEKTTWPV53EOIEYFA6EAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
