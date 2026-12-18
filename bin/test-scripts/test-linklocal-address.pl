#!/usr/bin/env perl
use v5.32.0;
use strict;
use English;
use warnings;

use File::Basename qw| basename |;
use File::Path     qw| make_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;

BEGIN {
    my $up_dir = File::Spec->updir;
    unshift @INC,
        File::Spec->catdir( $RealBin, $up_dir, $up_dir,
        qw| data lib-path pm | );
}

use AMOS7::Net::LinkLocal qw| linklocal_address linklocal_candidates |;
use AMOS7::Assert::Truth  qw| is_true |;

use constant TRUE  => 5;
use constant FALSE => 0;

my $pass_count = 0;
my $fail_count = 0;

sub check {
    my ( $label, $condition ) = @ARG;
    if ($condition) {
        $pass_count++;
        say "ok   : $label";
    } else {
        $fail_count++;
        say "FAIL : $label";
    }
    return $condition;
}

sub slurp {
    my ($path) = @ARG;
    open( my $fh, '<:raw', $path ) or return undef;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $content = <$fh>;
    close($fh);
    return $content // '';
}

sub spew {
    my ( $path, $content ) = @ARG;
    my ( undef, $dir )     = File::Spec->splitpath($path);
    make_path($dir) if length $dir and not -d $dir;
    open( my $fh, '>:raw', $path ) or die "cannot write $path : $OS_ERROR";
    print {$fh} $content;
    close($fh);
    return TRUE;
}

sub run_command {
    my ( $env, @cmd ) = @ARG;
    my $pid = open( my $pipe, '-|' ) // die "fork : $OS_ERROR";
    if ( $pid == 0 ) {
        %ENV = ( %ENV, %{$env} );
        open( STDERR, '>&', \*STDOUT );
        open( STDIN,  '<',  File::Spec->devnull );
        CORE::exec { $cmd[0] } @cmd;
        CORE::exit 127;
    }
    my $out = do { local $INPUT_RECORD_SEPARATOR = undef; <$pipe> }
        // '';
    close($pipe);
    return ( $CHILD_ERROR >> 8, $out );
}

my $mac   = '02:00:00:00:00:01';
my $first = linklocal_address($mac);
check( 'same mac gives the same address', $first eq linklocal_address($mac) );
check(
    'uppercase mac input is normalized',
    $first eq linklocal_address( uc $mac )
);

my @candidates = linklocal_candidates( $mac, 12 );
check( 'candidate sequence has the requested length', @candidates == 12 );
check(
    'empty candidate sequence is empty',
    0 == scalar linklocal_candidates( $mac, 0 )
);
check(
    'first candidate uses bmw bytes directly',
    $candidates[0] eq do {
        my ( $third, $fourth ) = unpack qw| CC |,
            Digest::BMW::bmw_256("p7-linklocal:$mac:0");
        join '.', qw| 169.254 |, 1 + $third % 254, $fourth;
    }
);

my @true_candidates = grep { is_true( \$ARG, 0 ) } @candidates;
check( 'selected address is the first true candidate',
    scalar(@true_candidates) > 0 && $first eq $true_candidates[0] );
my @probes;
my $second = linklocal_address(
    $mac,
    qw| taken | => sub {
        my ($addr) = @ARG;
        CORE::push @probes, $addr;
        return $addr eq $first;
    }
);
check(
    'taken callback moves to the next true candidate',
    @true_candidates > 1
        && $second eq $true_candidates[1]
        && join( ' ', @probes ) eq join( ' ', @true_candidates[ 0, 1 ] )
);

my $all_taken_count = 0;
my $all_taken_error = do {
    local $EVAL_ERROR;
    eval {
        linklocal_address( $mac,
            qw| taken | => sub { $all_taken_count++; return TRUE } );
    };
    $EVAL_ERROR;
};
check( 'all taken gives a clear bounded error',
    $all_taken_count == 64 && $all_taken_error =~ m|after 64 candidates| );

foreach my $bad ( undef, '', '02:00:00:00:00', '02-00-00-00-00-01',
    '02:00:00:00:00:gg', '02:00:00:00:00:01:02' ) {
    my $error = do {
        local $EVAL_ERROR;
        eval { linklocal_address($bad) };
        $EVAL_ERROR;
    };
    check(
        'bad mac refused [ ' . ( $bad // 'undef' ) . ' ]',
        $error =~ m|valid mac address expected|
    );
}

srand 13;
my $seeded_first      = linklocal_address($mac);
my @seeded_candidates = linklocal_candidates( $mac, 12 );
srand 987654;
check(
    'address does not depend on perl rand',
    $seeded_first eq linklocal_address($mac)
);
check(
    'candidate sequence does not depend on perl rand',
    join( ' ', @seeded_candidates ) eq
        join( ' ', linklocal_candidates( $mac, 12 ) )
);

my $true_space = 0;
foreach my $third ( 1 .. 254 ) {
    foreach my $fourth ( 0 .. 255 ) {
        my $addr = "169.254.$third.$fourth";
        $true_space++ if is_true( \$addr, 0 );
    }
}
check( 'truth-filtered address space is present', $true_space > 10000 );

srand 7007;
my %mac_seen;
my %address_seen;
my $spread_ok = TRUE;
while ( keys %mac_seen < 2000 ) {
    my $random_mac = join ':', map { sprintf '%02x', int rand 256 } 1 .. 6;
    next if $mac_seen{$random_mac}++;
    my $addr = linklocal_address($random_mac);
    $spread_ok = FALSE
        if $addr
        !~ m{\A169\.254\.(?:[1-9]|[1-9]\d|1\d\d|2[0-4]\d|25[0-4])\.\d{1,3}\z}
        or not is_true( \$addr, 0 );
    $address_seen{$addr}++;
}
my $collision_pairs = 0;
$collision_pairs += $ARG * ( $ARG - 1 ) / 2 for values %address_seen;
my $expected_pairs = 2000 * 1999 / ( 2 * $true_space );
my $birthday_bound = int( $expected_pairs + 6 * sqrt($expected_pairs) );
check( '2000 random macs all give true addresses in range', $spread_ok );
check(
    "2000 random macs stay within the birthday "
        . "bound [ $collision_pairs <= $birthday_bound ]",
    $collision_pairs <= $birthday_bound
);

my $show = File::Spec->catfile( $RealBin, File::Spec->updir,
    qw| admin show-generated-linklocal-addr | );
my ( $exit, $out ) = run_command( {}, $EXECUTABLE_NAME, $show, $mac );
check( 'show command prints the selected address',
    $exit == 0 && $out eq "$first\n" );
( $exit, $out )
    = run_command( {}, $EXECUTABLE_NAME, $show, $mac, qw| -candidates 12 | );
my @show_lines = grep {length} split m|\n|, $out;
check(
    'show command lists candidates with truth states',
    $exit == 0
        && @show_lines == 12
        && !grep {
        my $index = $ARG;
        my ( $addr, $truth ) = split ' ', $show_lines[$index];
        $addr ne $candidates[$index]
            or $truth ne ( is_true( \$addr, 0 ) ? 'true' : 'false' );
        } 0 .. 11
);

my $base = tempdir(
    qw| p7-linklocal-test-XXXXXX |,
    TMPDIR  => 1,
    CLEANUP => 1
);
my $fake = "$base/fake";
my $log  = "$base/commands.log";
spew( "$base/sys/class/net/enp0s3/address", uc($mac) . "\n" );
my $fake_source = <<'FAKE_EOF';
use strict;
use warnings;
use File::Basename qw| basename |;
my $name = basename($0);
open( my $fh, '>>', $ENV{'P7_TEST_LOG'} ) or die "no command log\n";
print {$fh} join( ' ', $name, @ARGV ), "\n";
close($fh);
if ( $name eq 'arping' ) {
    exit $ENV{'P7_TEST_ARPING_EXIT'} if defined $ENV{'P7_TEST_ARPING_EXIT'};
    exit 1 if defined $ENV{'P7_TEST_TAKEN'}
        and $ARGV[-1] eq $ENV{'P7_TEST_TAKEN'};
}
exit 0;
FAKE_EOF
spew( "$fake/fake", "#!$EXECUTABLE_NAME\n$fake_source" );
chmod 0755, "$fake/fake";
symlink( "$fake/fake", "$fake/$ARG" )
    or die "symlink : $OS_ERROR"
    foreach qw| ip arping |;
make_path("$base/no-arping");
symlink( "$fake/fake", "$base/no-arping/ip" ) or die "symlink : $OS_ERROR";

my $hook = File::Spec->catfile( $RealBin, File::Spec->updir,
    qw| admin linklocal-rand-address-if-up | );
my %hook_env = (
    qw| PATH |                  => $fake,
    qw| IFACE |                 => 'enp0s3:1',
    qw| ADDRFAM |               => 'inet',
    qw| METHOD |                => 'manual',
    qw| PHASE |                 => 'post-up',
    qw| VERBOSITY |             => 0,
    qw| P7_LINKLOCAL_SYS_ROOT | => "$base/sys",
    qw| P7_TEST_LOG |           => $log,
);
my $arping_first = "arping -D -q -c 2 -w 3 -I enp0s3 $first";
my $ip_first
    = "ip addr add $first/16 broadcast 169.254.255.255 dev enp0s3 "
    . 'label enp0s3:1';
( $exit, $out ) = run_command( \%hook_env, $EXECUTABLE_NAME, $hook );
check( 'if-up hook : right arping and ip command lines',
    $exit == 0 && ( slurp($log) // '' ) eq "$arping_first\n$ip_first\n" )
    or print $out;

spew( $log, '' );
my $arping_second = "arping -D -q -c 2 -w 3 -I enp0s3 $second";
my $ip_second
    = "ip addr add $second/16 broadcast 169.254.255.255 dev enp0s3 "
    . 'label enp0s3:1';
( $exit, $out ) = run_command( { %hook_env, qw| P7_TEST_TAKEN | => $first },
    $EXECUTABLE_NAME, $hook );
check(
    'if-up hook : taken address moves to the next true candidate',
    $exit == 0
        && ( slurp($log) // '' ) eq
        "$arping_first\n$arping_second\n$ip_second\n"
) or print $out;

spew( $log, '' );
( $exit, $out ) = run_command( { %hook_env, PATH => "$base/no-arping" },
    $EXECUTABLE_NAME, $hook );
check(
    'if-up hook : no arping warns once and does not check',
    $exit == 0
        && $out eq
        "[!] arping not found : configuring without a collision check\n"
        && ( slurp($log) // '' ) eq "$ip_first\n"
) or print $out;

foreach my $wrong ( [ IFACE => 'enp0s3' ], [ PHASE => 'pre-up' ] ) {
    unlink $log;
    ( $exit, $out ) = run_command( { %hook_env, $wrong->[0] => $wrong->[1] },
        $EXECUTABLE_NAME, $hook );
    check(
        "if-up hook : wrong $wrong->[0] exits quietly",
        $exit == 0 && $out eq '' && not -e $log
    );
}

spew( $log, '' );
( $exit, $out ) = run_command( { %hook_env, qw| P7_TEST_ARPING_EXIT | => 2 },
    $EXECUTABLE_NAME, $hook );
check(
    'if-up hook : arping errors do not configure an address',
    $exit != 0
        && $out =~ m|arping failed \[ exit 2 \]|
        && ( slurp($log) // '' ) eq "$arping_first\n"
);

say sprintf ':: %d passed, %d failed', $pass_count, $fail_count;
exit( $fail_count ? 1 : 0 );

#,,,.,,..,,,.,.,,,.,.,,..,,,.,.,.,,,,,..,,,,,,..,,...,...,.,.,.,,,,,.,.,.,.,.,
#JYPL4BFILO5GKAF3ZX727OZKSPWSUEA2JK2GE2HZYIQDCZT5RYTSNOOBSZU7XD5QCVUJW353S2K5M
#\\\|SYOUHFGR32AMTPMWEQW5OPU3GD4MWRONPW6I32LAV3WGKWLNKIN \ / AMOS7 \ YOURUM ::
#\[7]IAU4IW5ECFEJSUORSBG34FMLZ3GXCFTOQRDBY6LLW3OAZ6ISJWAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
