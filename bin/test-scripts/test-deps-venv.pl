#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## AMOS7::deps::venv with a fake interpreter and uv : no packages, network ##
## or real venv is touched. covers read-only probes, pins, runtime         ##
## environment, per-group indexes, create \ rebuild \ rollback and         ##
## bin/p7-deps dispatch                                                    ##

use File::Spec;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;
use File::Path qw| make_path |;
use File::Copy qw| copy |;

BEGIN {
    my $root = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir(
                $RealBin, File::Spec->updir, File::Spec->updir
            )
        )
    );
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
    $main::root_path = $root;
}

use AMOS7::deps::venv qw| probe_venv install_venv |;

if ( $EUID == 0 ) {
    print "skip : run the per-user venv tests as a non-root user\n";
    exit 0;
}

my $root_path = $main::root_path;
my $sandbox   = tempdir( CLEANUP => 1 );
my $user      = ( CORE::getpwuid($EUID) )[0];
my $home      = ( CORE::getpwuid($EUID) )[7];
my ( $pass_count, $fail_count ) = ( 0, 0 );

sub check {
    my ( $label, $condition ) = @_;
    if ($condition) {
        $pass_count++;
        print "ok   : $label\n";
    } else {
        $fail_count++;
        print "FAIL : $label\n";
    }
    return $condition;
}

sub write_file {
    my ( $path, $content ) = @_;
    open my $fh, '>', $path or die "cannot write $path : $OS_ERROR";
    print {$fh} $content;
    close $fh;
    return 1;
}

sub slurp {
    my ($path) = @_;
    open my $fh, '<', $path or return '';
    my $content = do { local $INPUT_RECORD_SEPARATOR; <$fh> }
        // '';
    close $fh;
    return $content;
}

sub run_capture {
    my (@cmd) = @_;
    my $pid = open( my $fh, '-|' ) // die "fork failed : $OS_ERROR";
    if ( $pid == 0 ) {
        open( STDERR, '>&', \*STDOUT );
        exec(@cmd) or exit 127;
    }
    my $output = do { local $INPUT_RECORD_SEPARATOR; <$fh> }
        // '';
    close $fh;
    return ( $CHILD_ERROR >> 8, $output );
}

my $fake_python = File::Spec->catfile( $sandbox, 'fake-python' );
my $run_log     = File::Spec->catfile( $sandbox, 'python.log' );
my $package_db  = File::Spec->catfile( $sandbox, 'packages' );
$ENV{'P7_VENV_TEST_LOG'}      = $run_log;
$ENV{'P7_VENV_TEST_PACKAGES'} = $package_db;
$ENV{'P7_VENV_TEST_VERSION'}  = '3.13.12';
$ENV{'P7_VENV_TEST_CHECK'}    = '0';

write_file( $fake_python, sprintf <<'EOF', $EXECUTABLE_NAME );
#!%s
use strict;
use warnings;
open my $log, '>>', $ENV{'P7_VENV_TEST_LOG'} or die $!;
my @shown = map { my $v = $_ // ''; $v =~ s/\s+/ /g; $v } @ARGV;
print {$log} join(' ', @shown), "\n";
print {$log} "BYTECODE=$ENV{'PYTHONDONTWRITEBYTECODE'} LD=$ENV{'LD_LIBRARY_PATH'} CUSTOM=$ENV{'P7_VENV_TEST_CUSTOM'}\n";
close $log;
my ($code_at) = grep { $ARGV[$_] eq '-c' } 0 .. $#ARGV;
exit 0 if not defined $code_at;
my $code = $ARGV[$code_at + 1] // '';
if ( $code =~ /importlib[.]metadata/ ) {
    print "python\t$ENV{'P7_VENV_TEST_VERSION'}\n";
    open my $db, '<', $ENV{'P7_VENV_TEST_PACKAGES'} or die $!;
    my %%versions = map { chomp; split /\t/, $_, 2 } <$db>;
    close $db;
    for my $spec ( @ARGV[ $code_at + 2 .. $#ARGV ] ) {
        my ($name) = $spec =~ /^\s*([A-Za-z0-9][A-Za-z0-9._-]*)/;
        $name = lc $name;
        $name =~ s/[-_.]+/-/g;
        if ( defined $versions{$name} and length $versions{$name} ) {
            print "package\t$name\t$versions{$name}\n";
        } else {
            print "missing\t$name\n";
        }
    }
    exit 0;
}
print STDERR "stub check failed\n" if $ENV{'P7_VENV_TEST_CHECK'};
exit $ENV{'P7_VENV_TEST_CHECK'} // 0;
EOF
chmod 0755, $fake_python;

write_file( $package_db, <<'EOF' );
torch	2.11.0+cu128
openai-whisper	20250625
faster-whisper	1.2.1
av	15.1.0
httpx	0.28.5
EOF

sub fake_venv {
    my ($path) = @_;
    make_path( "$path/bin",
        "$path/lib/python3.13/site" . "-packages/nvidia/cudnn/lib" );
    copy( $fake_python, "$path/bin/python" ) or die "copy python : $OS_ERROR";
    chmod 0755, "$path/bin/python";
    write_file( "$path/pyvenv.cfg", "home = /stub\n" );
    return $path;
}

sub entry_for {
    my ($path) = @_;
    return {
        'path'   => $path,
        'user'   => $user,
        'python' => '3.13.12',
        'env'    => { 'P7_VENV_TEST_CUSTOM' => '<venv>/lib' },
        'groups' => [
            {   'index'    => 'https://packages.invalid/cuda',
                'packages' => ['torch==2.11.0+cu128'],
            },
            {   'packages' => [
                    'openai-whisper', 'faster-whisper==1.2.1',
                    'av<16',          'httpx[socks]',
                ],
            },
        ],
        'check' => 'pass',
    };
}

my $missing = entry_for("$sandbox/missing");
my $state   = probe_venv($missing);
check 'missing venv is pending create',
    ( not $state->{'ok'}
        and grep { $ARG eq 'create' } @{ $state->{'pending'} } );

my $venv  = fake_venv("$sandbox/probe");
my $entry = entry_for($venv);
$state = probe_venv($entry);
check 'healthy venv passes version, pins and runtime check', $state->{'ok'};
check 'healthy venv has no pending work', not @{ $state->{'pending'} };
my $logged = slurp($run_log);
check 'probe uses -B and disables bytecode writes',
    ( $logged =~ m|-B -c| and $logged =~ m|BYTECODE=1| );
check 'probe supplies venv cuda libraries and expands env',
    (       $logged =~ m|LD=\S*nvidia/cudnn/lib|
        and $logged =~ m|CUSTOM=\Q$venv\E/lib| );

{
    local $ENV{'P7_VENV_TEST_VERSION'} = '3.14.0';
    $state = probe_venv($entry);
    check 'python mismatch is broken and pending rebuild',
        ( $state->{'broken'}
            and grep { $ARG eq 'rebuild' } @{ $state->{'pending'} } );
}

write_file( $package_db, <<'EOF' );
torch	2.11.0+cu128
openai-whisper	20250625
faster-whisper	1.2.1
av	16.0.0
httpx	0.28.5
EOF
$state = probe_venv($entry);
check 'version bound mismatch is pending package install',
    ( not $state->{'ok'}
        and grep { $ARG eq 'packages' } @{ $state->{'pending'} } );
write_file( $package_db, <<'EOF' );
torch	2.11.0+cu128
openai-whisper	20250625
faster-whisper	1.2.1
av	15.1.0
httpx	0.28.5
EOF

{
    local $ENV{'P7_VENV_TEST_CHECK'} = '7';
    $state = probe_venv($entry);
    check 'failed check line is pending check',
        ( not $state->{'ok'}
            and grep { $ARG eq 'check' } @{ $state->{'pending'} } );
}

rename( "$venv/bin/python", "$venv/bin/python-away" )
    or die "rename : $OS_ERROR";
$state = probe_venv($entry);
check 'unavailable interpreter is broken and pending rebuild',
    ( $state->{'broken'}
        and grep { $ARG eq 'rebuild' } @{ $state->{'pending'} } );
rename( "$venv/bin/python-away", "$venv/bin/python" )
    or die "restore : $OS_ERROR";

my $placeholder = probe_venv(
    {   'path'   => '~<desktop>/p7-venv-probe-only',
        'python' => '3.13',
    },
    { 'users' => { 'desktop' => $user } }
);
check 'named user placeholder resolves without creating the path',
    ( $placeholder->{'path'} eq "$home/p7-venv-probe-only"
        and not -e $placeholder->{'path'} );

my $root_refused = probe_venv(
    {   'path'   => "$sandbox/root-target",
        'user'   => 'root',
        'python' => '3.13'
    }
);
check 'root target is refused',
    ( not $root_refused->{'ok'}
        and $root_refused->{'detail'} =~ m|root-owned| );

my $uv     = File::Spec->catfile( $sandbox, 'uv' );
my $uv_log = File::Spec->catfile( $sandbox, 'uv.log' );
$ENV{'P7_VENV_TEST_UV_LOG'} = $uv_log;
$ENV{'P7_VENV_TEST_PYTHON'} = $fake_python;
write_file( $uv, sprintf <<'EOF', $EXECUTABLE_NAME );
#!%s
use strict;
use warnings;
use File::Path qw| make_path |;
use File::Copy qw| copy |;
open my $log, '>>', $ENV{'P7_VENV_TEST_UV_LOG'} or die $!;
print {$log} join(' ', @ARGV), "\n";
close $log;
if ( ( $ARGV[0] // '' ) eq 'venv' ) {
    my $target = $ARGV[-1];
    make_path("$target/bin");
    copy( $ENV{'P7_VENV_TEST_PYTHON'}, "$target/bin/python" ) or die $!;
    chmod 0755, "$target/bin/python";
}
exit 0;
EOF
chmod 0755, $uv;

my $install_path = "$sandbox/install";
my $installed    = install_venv( entry_for($install_path), { 'uv' => $uv } );
check 'stub install creates a complete venv',
    ( $installed->{'ok'} and $installed->{'installed'} );
my $uv_calls = slurp($uv_log);
check 'install requests the pinned managed interpreter',
    (       $uv_calls =~ m|python install 3[.]13[.]12|
        and $uv_calls
        =~ m|venv --python 3[.]13[.]12 --python-preference only-managed| );
check 'install passes each group index and package pins',
    ( $uv_calls
        =~ m|--extra-index-url https://packages[.]invalid/cuda torch==2[.]11[.]0\+cu128|
        and $uv_calls =~ m|faster-whisper==1[.]2[.]1 av<16 httpx\[socks\]| );

my $rebuild_path = fake_venv("$sandbox/rebuild");
write_file( "$rebuild_path/old-marker", 'old' );
my $rebuild_entry = entry_for($rebuild_path);
{
    local $ENV{'P7_VENV_TEST_VERSION'} = '3.14.0';
    $state = probe_venv($rebuild_entry);
}
my $rebuilt = install_venv( $state, { 'uv' => $uv } );
check 'successful rebuild removes the old environment after its check',
    (       $rebuilt->{'ok'}
        and not -e "$rebuild_path/old-marker"
        and not glob("$rebuild_path.p7-deps-old-*") );

my $rollback_path = fake_venv("$sandbox/rollback");
write_file( "$rollback_path/old-marker", 'old' );
my $rollback_entry = entry_for($rollback_path);
{
    local $ENV{'P7_VENV_TEST_VERSION'} = '3.14.0';
    $state = probe_venv($rollback_entry);
    my $rolled_back = install_venv( $state, { 'uv' => $uv } );
    check 'failed replacement restores the old environment',
        (       not $rolled_back->{'ok'}
            and -e "$rollback_path/old-marker"
            and not glob("$rollback_path.p7-deps-old-*") );
}

## the real profile parser and check dispatch in a temporary tree ##
my $tree = "$sandbox/tree";
make_path( "$tree/bin", "$tree/.deps", "$tree/data/lib-path" );
copy( "$root_path/bin/p7-deps", "$tree/bin/p7-deps" )
    or die "copy : $OS_ERROR";
symlink( "$root_path/data/lib-path/pm", "$tree/data/lib-path/pm" )
    or die "symlink : $OS_ERROR";
write_file( "$tree/.deps/profiles.yaml", <<"EOF" );
profiles:
  venv-test:
    description: "venv parser test"
    venv:
      - path: $venv
        user: $user
        python: "3.13.12"
        env:
          P7_VENV_TEST_CUSTOM: <venv>/lib
        groups:
          - index: https://packages.invalid/cuda
            packages: [ torch==2.11.0+cu128 ]
          - packages: [ openai-whisper, faster-whisper==1.2.1, "av<16", "httpx[socks]" ]
        check: pass
EOF
my ( $exit, $output )
    = run_capture( $EXECUTABLE_NAME, "$tree/bin/p7-deps", qw| list | );
check 'p7-deps list reports the venv entry',
    ( $exit == 0 and $output =~ m|venv-test .*1 venv| );
( $exit, $output )
    = run_capture( $EXECUTABLE_NAME, "$tree/bin/p7-deps",
    qw| check venv-test | );
check 'p7-deps check dispatches the structured venv entry',
    (       $exit == 0
        and $output
        =~ m|\Q$venv\E .*installed \[ venv : python 3[.]13[.]12| );

my $dispatch_install = "$sandbox/dispatch-install";
my $profile_text     = slurp("$tree/.deps/profiles.yaml");
$profile_text =~ s|path: \Q$venv\E|path: $dispatch_install|;
write_file( "$tree/.deps/profiles.yaml", $profile_text );
{
    local $ENV{'P7_DEPS_UV'} = $uv;
    ( $exit, $output )
        = run_capture( $EXECUTABLE_NAME,
        "$tree/bin/p7-deps", qw| install venv-test | );
}
check 'p7-deps install dispatches into the scratch target',
    (       $exit == 0
        and -x "$dispatch_install/bin/python"
        and $output =~ m|installation complete| );

print "\n: $pass_count checks passed, $fail_count failed\n";
exit( $fail_count ? 1 : 0 );

#,,..,,.,,.,,,,.,,..,,,,.,,,,,,..,.,,,.,.,..,,..,,...,...,...,..,,.,,,,,.,.,,,
#WUU74UT6JHZCY5PQ4WYUTVYVDQ6VWQB4Y4QU7JRGJH7ZWGCW2VJE62TAQ7ZFM52KG7QZNVABN5UIO
#\\\|ECP5LD7WG53TBEVIO5ATGCDZCBW7D72MJH6HD4NHOYSOQJN27TX \ / AMOS7 \ YOURUM ::
#\[7]OMATUF4XZ2RHWA7OZSMWPHVMV2AR6FYUY3JW62KD46TMNEO3Z2AY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
