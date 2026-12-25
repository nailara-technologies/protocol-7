#!/usr/bin/env perl

use v5.32.0;
use strict;
use warnings;
use utf8;
use bytes;
use English    qw| -no_match_vars |;
use Cwd        qw| abs_path |;
use File::Copy qw| copy |;
use File::Path qw| make_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use IO::Select;
use IO::Socket::UNIX;
use POSIX  qw| WNOHANG |;
use Socket qw| SOCK_STREAM |;

BEGIN {
    my $root = abs_path( File::Spec->catdir( $RealBin, qw| .. .. .. .. | ) );
    die "cannot resolve project root\n" if not defined $root;
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
    $main::root_path = $root;
}

use AMOS7::C25519;
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use Crypt::Curve25519;
use Crypt::Ed25519;
use Crypt::Misc qw| encode_b32r decode_b32r |;
use Digest::BMW;

use constant TRUE  => 5;
use constant FALSE => 0;

our %code;
our %data;
our %keys;

my $username = 'link-test';
my $verbose  = 0;
foreach my $arg (@ARGV) {
    if ( $arg eq qw| --verbose | ) {
        $verbose = 1;
    } elsif ( $arg eq qw| --help | ) {
        say "usage: $PROGRAM_NAME [--verbose]";
        exit 0;
    } else {
        die "unknown option: $arg\n";
    }
}

my $work = tempdir( 'p7-link-upgrade-XXXXXXXX', TMPDIR => 1, CLEANUP => 1 );
chmod 0700, $work or die "cannot protect $work: $OS_ERROR\n";
my $home     = "$work/home";
my $log_path = "$work/cube.log";
my $socket   = "$work/cube.sock";
my $runtime  = "$work/runtime";
make_path( $home, "$runtime/bin", "$runtime/src", { mode => 0700 } );

sub note {
    return if not $verbose;
    my $text = shift;
    say $text;
    return;
}

sub fail {
    my $text = shift;
    if ( $verbose and open my $log_fh, '<', $log_path ) {
        print STDERR join '', <$log_fh>;
        close $log_fh;
    }
    die "$text\n";
}

sub write_private {
    my ( $path, $bytes ) = @ARG;
    open my $fh, '>:raw', $path or fail "cannot write $path: $OS_ERROR";
    print {$fh} encode_b32r( 'U:' . $bytes ), "\n";
    close $fh or fail "cannot close $path: $OS_ERROR";
    chmod 0600, $path or fail "cannot protect $path: $OS_ERROR";
    return;
}

sub write_public {
    my ( $path, $bytes ) = @ARG;
    open my $fh, '>:raw', $path or fail "cannot write $path: $OS_ERROR";
    print {$fh} encode_b32r($bytes), "\n";
    close $fh or fail "cannot close $path: $OS_ERROR";
    chmod 0600, $path or fail "cannot protect $path: $OS_ERROR";
    return;
}

sub compile_module {
    my $name = shift;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open my $fh, '<', $path or fail "cannot read $path: $OS_ERROR";
    my $source = join '', <$fh>;
    close $fh;
    my $translated = p7_syntax__translate($source);
    my $code_ref   = eval "sub {\n# line 1 \"$name\"\n$translated\n}";
    fail "cannot compile $name: $EVAL_ERROR" if not defined $code_ref;
    $code{$name} = $code_ref;
    return $code_ref;
}

$code{'base.log'}  = sub {return};
$code{'base.logs'} = sub {
    shift;
    my $format = shift;
    note( @ARG ? sprintf( $format, @ARG ) : $format ) if $verbose;
    return;
};

compile_module('trust.statement');
compile_module('trust.verify');
compile_module('trust.chain');
compile_module('trust.pin_decide');
compile_module('trust.key_id');
compile_module('auth.client.owner_pins');
compile_module('auth.client.distrust_list');
compile_module('auth.client.server_pin.check');
compile_module('auth.binding.message');
compile_module('protocol.protocol-7.link-upgrade.handshake');
compile_module('base.interval.next');
compile_module('base.interval.rhythm.non-linear');
$data{'base'}{'interval'}{'cfg'}{'type'}{'cube-ready'} = {
    start      => 0.013,
    factor     => 1.2,
    cap        => 0.377,
    cap_jitter => 0.013,
};

my ( $client_pub, $client_priv ) = Crypt::Ed25519::generate_keypair();
my $server_seed = Crypt::Misc::random_bytes(32);
my ( $server_pub, $server_priv )
    = Crypt::Ed25519::generate_keypair($server_seed);
my ( $host_pub, $host_priv ) = Crypt::Ed25519::generate_keypair();

my $key_name = 'link-test.base';
my $key_dir  = "$home/.n/user-keys";
my $auth_dir = "$home/.n/remote-keys/authorized/cube";
make_path( $key_dir, $auth_dir, { mode => 0700 } );
write_private( "$key_dir/$key_name.secret",  $server_seed );
write_private( "$key_dir/$key_name.private", $server_priv );
write_public( "$key_dir/$key_name.public",  $server_pub );
write_public( "$auth_dir/$username.public", $client_pub );

my $statement = $code{'trust.statement'}->(
    'build',
    {   issuer_pub  => $host_pub,
        subject_pub => $server_pub,
        name        => 'link-test.cube',
        not_before  => time - 60,
        not_after   => time + 3600,
        scope       => '',
    }
);
fail 'cannot build delegation' if not defined $statement;
my $signature = Crypt::Ed25519::sign( $statement, $host_pub, $host_priv );
my $wire      = $code{'trust.statement'}->( 'wire', $statement, $signature );
open my $dlg_fh, '>:raw', "$home/.n/user-keys/$key_name.dlg"
    or fail "cannot write delegation: $OS_ERROR";
print {$dlg_fh} "$wire\n";
close $dlg_fh;
chmod 0600, "$home/.n/user-keys/$key_name.dlg";

opendir my $source_dh, "$main::root_path/src"
    or fail "cannot list source directory: $OS_ERROR";
foreach my $entry ( readdir $source_dh ) {
    next if $entry =~ m|^\.\.?$|;
    symlink "$main::root_path/src/$entry", "$runtime/src/$entry"
        or fail "cannot link test source $entry: $OS_ERROR";
}
closedir $source_dh;

unlink "$runtime/src/base.get_homedir";
open my $home_fh, '>', "$runtime/src/base.get_homedir"
    or fail "cannot create home override: $OS_ERROR";
print {$home_fh} "return '$home';\n1;\n";
close $home_fh;

unlink "$runtime/src/cube.post_init";
open my $post_fh, '>', "$runtime/src/cube.post_init"
    or fail "cannot create cube socket setup: $OS_ERROR";
print {$post_fh} <<"END_POST_INIT";
<unix.owner> = <system.amos-zenka-user>;
<unix.path> = '$socket';
<unix.sock> = <[base.open]>->( qw| unix input |, <unix.path>, 0700,
    <unix.owner> ) // return FALSE;
<cube.server_sid.unix> = <[base.protocol.bind]>->( <unix.sock>,
    qw| protocol-7| ) // return FALSE;
return TRUE;
1;
END_POST_INIT
close $post_fh;

unlink "$runtime/src/cube.init_code";
open my $init_fh, '>', "$runtime/src/cube.init_code"
    or fail "cannot create unprivileged cube init: $OS_ERROR";
print {$init_fh} "<cube.is_v7_child> //= FALSE;\nreturn FALSE;\n1;\n";
close $init_fh;

copy( "$main::root_path/bin/Protocol-7", "$runtime/bin/Protocol-7" )
    or fail "cannot copy runtime launcher: $OS_ERROR";
chmod 0700, "$runtime/bin/Protocol-7";
symlink "$main::root_path/cfg",  "$runtime/cfg"  or fail "cannot link cfg";
symlink "$main::root_path/data", "$runtime/data" or fail "cannot link data";

my $current_user = $ENV{'USER'} // getpwuid $EUID;
my $config       = <<"END_CONFIG";
[load_config_file:'shared-params']
system.zenka.name = cube
system.zenka.type = cube
system.amos-zenka-user = $current_user
system.unix-admin = $current_user
system.admin-user = $current_user
system.zenka.verbosity.console = 2
system.zenka.verbosity.buffer = 2
crypt.C25519.base_key_name = $key_name
crypt.C25519.key_usr_home = $home
crypt.C25519.autocreate-user-key = no
auth.setup.usr.$username = :auth-keypair:
access.cmd.usr.$username = link-upgrade commands
modules.load = auth auth.client net protocol cube crypt.C25519 trust io.unix
plugins.load = plugin.auth
auth.supported_methods = auth-keypair
net.auth.timeout = 13
cube.set-up.use_unix_socket = yes
cube.set-up.use_ip_socket = no
[load_modules:<modules.load>]
[load_plugins:<plugins.load>]
[init_modules]
[plugin.auth.auth-keypair.load-authorized-users]
[zenka.loop]
END_CONFIG

pipe my $config_read, my $config_write or fail "cannot create config pipe";
my $server_pid = fork;
fail "cannot fork cube: $OS_ERROR" if not defined $server_pid;
if ( $server_pid == 0 ) {
    close $config_write;
    open STDIN,  '<&', $config_read or die "config stdin: $OS_ERROR";
    open STDOUT, '>',  $log_path    or die "cube log: $OS_ERROR";
    open STDERR, '>&', STDOUT       or die "cube log: $OS_ERROR";
    chdir $runtime or die "test runtime: $OS_ERROR";
    exec $EXECUTABLE_NAME, 'bin/Protocol-7', '-nc', '-nb';
    die "cannot exec cube: $OS_ERROR";
}
close $config_read;
print {$config_write} $config or fail "cannot send cube configuration";
close $config_write           or fail "cannot close cube configuration";

END {
    my $status = $?;
    if ( defined $server_pid ) {
        kill 'TERM', $server_pid;
        waitpid $server_pid, 0;
    }
    $? = $status;
}

note "temporary cube pid $server_pid";
my $cube;
my %ready_state;
foreach my $try ( 1 .. 100 ) {
    $cube = IO::Socket::UNIX->new( Type => SOCK_STREAM, Peer => $socket );
    last if defined $cube;
    my $done = waitpid $server_pid, WNOHANG;
    if ( $done == $server_pid ) {
        undef $server_pid;
        open my $log_fh, '<', $log_path;
        die join( '', <$log_fh> ), "temporary cube exited before startup\n";
    }
    my $delay = $code{'base.interval.next'}
        ->( { type => 'cube-ready', state => \%ready_state } );
    select undef, undef, undef, $delay;
}
if ( not defined $cube ) {
    open my $log_fh, '<', $log_path;
    my $startup_log = defined $log_fh ? join( '', <$log_fh> ) : 'no cube log';
    fail "temporary cube did not open its private socket\n$startup_log";
}
$cube->autoflush(1);
note "connected to temporary cube";

my $select = IO::Select->new($cube);

sub read_line {
    fail 'temporary cube reply timeout' if not $select->can_read(13);
    my $line = readline $cube;
    fail 'temporary cube closed the connection' if not defined $line;
    $line =~ s|\r?\n$||;
    note "server: $line";
    return $line;
}

sub send_line {
    my $line = shift;
    note "client: $line";
    print {$cube} "$line\n" or fail "cannot write to temporary cube";
    return;
}

my $banner = read_line();
fail "invalid protocol banner: $banner"
    if $banner !~ m|^\\\\PROTOCOL-7\\\\[A-Z2-7]+\\\\$|;
send_line('select auth-keypair');
my $selected = read_line();
my ( $server_pub_b32, $server_nonce_b32, $delegation )
    = $selected =~ m|^TRUE ([A-Z2-7]+) ([A-Z2-7]+) ([A-Z2-7.]+)$|;
fail "auth-keypair selection failed: $selected" if not defined $delegation;
my $selected_pub = decode_b32r($server_pub_b32);
my $server_nonce = decode_b32r($server_nonce_b32);

$code{'base.get_homedir'} = sub { return $home };
fail 'temporary server host-root delegation refused'
    if not $code{'auth.client.server_pin.check'}
    ->( 'link-test', 7, $selected_pub, $delegation );
fail 'temporary server key differs from generated key'
    if $selected_pub ne $server_pub;

my ( $session_pub, $session_priv ) = Crypt::Ed25519::generate_keypair();
my $auth_message = pack(
    'Z* a32 a32 a32 n/a*',
    'p7 auth-keypair v2',
    $server_nonce, $selected_pub, $session_pub, $username
);
my $auth_sig
    = Crypt::Ed25519::sign( $auth_message, $client_pub, $client_priv );
send_line(
    sprintf 'auth %s %s %s',   $username,
    encode_b32r($session_pub), encode_b32r($auth_sig)
);
my $auth_reply = read_line();
fail "authentication failed: $auth_reply" if $auth_reply ne 'AUTH_TRUE =)';
note 'auth-keypair wire v2 accepted';

$code{'crypt.C25519.sign_data'} = sub {
    my $message_ref = shift;
    return Crypt::Ed25519::sign( $message_ref->$*, $client_pub,
        $client_priv );
};
my ( $upgraded, $upgrade )
    = $code{ 'protocol.protocol-7.l' . 'ink-upgrade.handshake' }->(
    $cube,
    {   timeout => 13,
        binding => {
            server_nonce  => $server_nonce,
            server_pub    => $selected_pub,
            username      => $username,
            base_key_name => $key_name,
        },
    }
    );
fail 'link upgrade failed: ' . ( $upgrade->{'error'} // 'unknown error' )
    if not $upgraded;

note 'link binding and encrypted state transition accepted';
close $cube;
kill 'TERM', $server_pid;
waitpid $server_pid, 0;
undef $server_pid;

open my $log_fh, '<', $log_path or fail "cannot read cube log: $OS_ERROR";
my $log = join '', <$log_fh>;
close $log_fh;
fail 'server did not enter encrypted state 3'
    if $log !~ m|link-upgrade negotiation complete, transitioning to state 3|;
fail 'server did not verify link binding' if $log !~ m|link binding verified|;

say 'PASS: isolated cube, generated keys, auth-keypair '
    . 'v2, host-root pin, link binding, state 3';
exit 0;

#,,,,,,,.,,,,,,,.,,.,,,,.,,.,,..,,,.,,.,,,,..,..,,...,...,..,,,.,,..,,,..,.,.,
#AKIXQQWP7UKKGK34LAYOJPOQTVLAHOW3PEYDO7MIZQ7UBONK2S42B7EEAZ7BDUVPFZIDF6CTPHX2A
#\\\|YTQCVAKAPQNE2EZA7QQ6VB6HS57MHFJBGWBXDF3LBC6MQTZGLV5 \ / AMOS7 \ YOURUM ::
#\[7]UQF4VJPJ3Z5OF2D2UE4IM7KAVQFEWCMHMGYSZA3V4DCRGVBX44CQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
