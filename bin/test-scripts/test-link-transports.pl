#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;

## managed links                                                            ##
## [ 2026-10-23, stage 1 of  data/md/design/LINK-ZENKI-AND-TRANSPORTS.md ]  ##
## compiles the real link.* modules and drives them with stubs :            ##
## link.session.open's auth \ handshake \ session collaborators are         ##
## scripted recorders, link.transport.ssh-w.open runs a FAKE ssh [ a script ##
## on PATH that records its argv, then pumps stdin -> stdout like ssh -W ], ##
## link.pin.migrate runs against a throwaway ~/.n in a tempdir, and the     ##
## supervisor's event.add_timer / send.local are captured and fired by      ##
## hand. no zenka started, restarted or reloaded, no network, no real ssh,  ##
## no real pin dirs touched.                                                ##

use bytes;

use File::Spec;
use File::Temp  qw| tempdir |;
use Cwd         qw| abs_path |;
use FindBin     qw| $RealBin |;
use Socket      qw| AF_UNIX SOCK_STREAM PF_UNSPEC |;
use Time::HiRes ();

BEGIN {
    my $up_dir    = File::Spec->updir;
    my $root_path = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir( $RealBin, $up_dir, $up_dir )
        )
    );
    my $local_lib_path
        = File::Spec->catdir( $root_path, qw| data lib-path pm | );
    die "not found : $local_lib_path" if !-d $local_lib_path;
    unshift( @INC, $local_lib_path );
    $main::root_path = $root_path;
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

use constant TRUE  => 5;
use constant FALSE => 0;

our %code;
our %data;

my $fail_count = 0;
my $pass_count = 0;

sub ok ($;$) {
    my ( $cond, $label ) = @ARG;
    if ($cond) { $pass_count++; say "  ok   : $label"; return }
    $fail_count++;
    say "  FAIL : $label";
    return;
}

sub compile_module {
    my ( $module_name, $prefix ) = @ARG;
    $prefix //= '';
    my $src_path
        = File::Spec->catfile( $main::root_path, 'src', $module_name );
    open( my $fh, '<', $src_path ) or die "cannot read $src_path : $!";
    my $src = join( '', <$fh> );
    close($fh);
    my $translated = p7_syntax__translate($src);
    my $cref
        = eval "sub {\n$prefix\n# line 1 \"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR"
        if not defined $cref;
    $code{$module_name} = $cref;
    return $cref;
}

## generic stubs ##
my @logged;
$code{'base.logs'}       = sub { push @logged, [@ARG]; return };
$code{'base.log'}        = sub {return};
$code{'base.str.os_err'} = sub { return $ERRNO // 'unknown error' };
$code{'base.s_warn'}
    = sub { push @logged, [ 0, sprintf( shift, @ARG ) ]; return };

sub logs_containing {
    my $pattern = shift;
    return grep { $ARG->[1] =~ $pattern } @logged;
}

## fake event + watcher [ the shapes base.session.check.close and ##
## base.event.add_timer hand to handlers : w->data ]              ##
package FakeW {
    sub new       { bless { data => $_[1], active => 1 }, $_[0] }
    sub data      { $_[0]->{'data'} }
    sub is_active { $_[0]->{'active'} }
    sub cancel    { $_[0]->{'active'} = 0 }
}

package FakeEvent {
    sub new { bless { w => FakeW->new( $_[1] ) }, $_[0] }
    sub w   { $_[0]->{'w'} }
}

package main;

## ---- link.session.open ---- ##
say 'link.session.open';
my %script;
my @calls;
my @socks;
my $next_sid = 8000;

sub reset_script {
    %script = (
        'auth'      => 'ok',
        'handshake' => 'ok',
        'init'      => 'ok',
        'activate'  => 'ok',
    );
    @calls = ();
    @socks = ();
    %{ $data{'session'} } = ();
    return;
}

$code{'crypt.C25519.role_key'}                 = sub { return 'test-login' };
$code{'auth.client.auth-keypair.authenticate'} = sub {
    push @calls, [ 'auth', @ARG ];
    if ( $script{'auth'} ne 'ok' ) {
        my $result_out = $ARG[5];
        $result_out->{'class'} = $script{'auth'}
            if ref $result_out eq qw| HASH |;
        return undef;
    }
    return { 'server_pub' => 'stub-binding' };
};
$code{'protocol.protocol-7.link-upgrade.handshake'} = sub {
    push @calls, [ 'handshake', @ARG ];
    return ( 0, { 'error' => $script{'handshake_error'} // 'bad' } )
        if $script{'handshake'} eq 'fail';
    return ( 1, { 'key' => 'stub-link' } );
};
$code{'base.session.init'} = sub {
    push @calls, [ 'session.init', @ARG ];
    return if $script{'init'} eq 'undef';
    my $id = $next_sid++;
    $data{'session'}{$id} = { 'name' => $ARG[3] };
    return $id;
};
$code{'base.session.init_state'} = sub {
    push @calls, [ 'init_state', @ARG ];
    return;
};
$code{'protocol.protocol-7.link-upgrade.client_activate'} = sub {
    push @calls, [ 'activate', @ARG ];
    return $script{'activate'} eq 'ok' ? TRUE : FALSE;
};
$code{'base.session.shutdown'} = sub {
    push @calls, [ 'shutdown', @ARG ];
    delete $data{'session'}{ $ARG[0] };
    return;
};

compile_module('link.session.open');
compile_module('link.session.handshake');
compile_module('link.session.activate');
compile_module('link.session.handshake_class');
my $session_open = $code{'link.session.open'};

sub sock_closed { my $s = shift; return not defined fileno($s) }

sub is_false {
    my ($res) = @ARG;
    return ref $res eq 'HASH' && $res->{'mode'} eq 'false';
}

reset_script();
{
    my $res = $session_open->(
        {   'fd'       => 'x',
            'pin_host' => 'delta',
            'pin_port' => 42,
            'as_user'  => 'remote-fetch'
        }
    );
    ok( $res->{'mode'} eq qw| true | && $res->{'data'} =~ m{^\d+$},
        'success -> ( true, sid )' );
    my @a = grep { $ARG->[0] eq 'auth' } @calls;
    ok( $a[0][5]{'host'} eq 'delta' && $a[0][5]{'port'} == 42,
        'the pin is checked under the record name + cube port'
    );
    my $sid = $res->{'data'};
    ok( $data{'session'}{$sid}{'authenticated'} eq 'yes',
        'session marked authenticated = yes' );
    my @s = grep { $ARG->[0] eq 'session.init' } @calls;
    ok( $s[0][4] eq 'delta', 'the session is named after the record' );
}

reset_script();
$script{'auth'} = 'transport';
{
    my $res = $session_open->(
        {   'fd'       => 'x',
            'pin_host' => 'delta',
            'pin_port' => 42,
            'as_user'  => 'remote-fetch'
        }
    );
    ok( is_false($res) && $res->{'class'} eq qw| transport |,
        'auth failure class transport -> passed through'
    );
}

reset_script();
$script{'auth'} = 'trust';
{
    my $res = $session_open->(
        {   'fd'       => 'x',
            'pin_host' => 'delta',
            'pin_port' => 42,
            'as_user'  => 'remote-fetch'
        }
    );
    ok( is_false($res) && $res->{'class'} eq qw| trust |,
        'auth failure class trust -> passed through'
    );
}

for my $case (
    [ 'no link-upgrade answer',                          qw| transport | ],
    [ 'no link-complete answer',                         qw| transport | ],
    [ 'send failed : broken pipe',                       qw| transport | ],
    [ 'link-upgrade refused : x',                        qw| trust | ],
    [ 'link-complete refused : x',                       qw| trust | ],
    [ 'server_bind_sig NOT valid [ server not proven ]', qw| trust | ],
    [ 'dh failed',                                       qw| trust | ],
) {
    reset_script();
    $script{'handshake'}       = 'fail';
    $script{'handshake_error'} = $case->[0];
    my $res = $session_open->(
        {   'fd'       => 'x',
            'pin_host' => 'delta',
            'pin_port' => 42,
            'as_user'  => 'remote-fetch'
        }
    );
    ok( is_false($res) && $res->{'class'} eq $case->[1],
        "handshake '$case->[0]' -> class $case->[1]"
    );
}

reset_script();
{
    my $res = $session_open->(
        {   'pin_host' => 'delta',
            'pin_port' => 42,
            'as_user'  => 'u'
        }
    );
    ok( is_false($res) && $res->{'class'} eq qw| trust |,
        'missing fd -> false, class trust [ never retry a caller bug ]' );
}

## ---- link.transport.ssh-w.open ---- ##
say 'link.transport.ssh-w.open';

my $tmp_dir  = tempdir( CLEANUP => 1 );
my $log_file = "$tmp_dir/ssh-argv.log";

## the fake ssh : records argv, then pumps stdin -> stdout [ ssh -W shape ] ##
## so an eof on the socketpair end ends it -- the no-orphan rule            ##
{
    open( my $fh, '>', "$tmp_dir/ssh" ) or die $ERRNO;
    print {$fh} <<'FAKE_SSH';
#!/bin/sh
printf '%s\n' "$@" > "$P7_FAKE_SSH_LOG"
exec cat
FAKE_SSH
    close($fh);
    chmod 0755, "$tmp_dir/ssh";
}
$ENV{'PATH'}            = "$tmp_dir:$ENV{'PATH'}";
$ENV{'P7_FAKE_SSH_LOG'} = $log_file;

compile_module('link.record.cube_port');
compile_module('link.transport.ssh-w.open');
my $ssh_w_open = $code{'link.transport.ssh-w.open'};

sub read_argv_log {
    return () if not -f $log_file;
    open( my $fh, '<', $log_file ) or return ();
    my @lines = map { chomp; $_ } <$fh>;
    close($fh);
    return @lines;
}

sub wait_for_argv_log {    ## the child records its argv right after fork ##
    foreach my $try ( 1 .. 40 ) {
        my @lines = read_argv_log();
        return @lines if @lines >= 4;
        select( undef, undef, undef, 0.05 );
    }
    return read_argv_log();
}

sub fake_record {
    my (%over) = @ARG;
    my %fields = (
        'addresses'  => ['delta.example:42'],
        'ssh'        => 'p7user@delta.example',
        'ssh_port'   => 2222,
        'transports' => ['ssh-w'],
        'af'         => '4',
        'link_user'  => 'remote-fetch',
        'roles'      => ['link'],
        %over,
    );
    return { 'name' => 'delta', 'fields' => \%fields };
}

unlink $log_file if -e $log_file;
my ( $w_fd, $w_info ) = $ssh_w_open->( fake_record() );
ok( defined $w_fd, 'ssh-w : stream fd returned' );
ok( ref $w_info eq 'HASH' && $w_info->{'pid'} > 0,
    'ssh-w : child pid tracked' );
my @argv_lines = wait_for_argv_log();
ok( ( grep { $_ eq '-W' } @argv_lines ) && $argv_lines[1] eq '127.0.0.1:42',
    'ssh-w : -W 127.0.0.1:<cube port> first' );
ok( ( grep { $_ eq 'BatchMode=yes' } @argv_lines ), 'ssh-w : BatchMode=yes' );
ok( ( grep { $_ =~ m{^ConnectTimeout=\d+$} } @argv_lines ),
    'ssh-w : ConnectTimeout set' );
ok( ( grep { $_ =~ m{^ServerAliveInterval=\d+$} } @argv_lines ),
    'ssh-w : ServerAliveInterval set' );
ok( ( grep { $_ =~ m{^ServerAliveCountMax=\d+$} } @argv_lines ),
    'ssh-w : ServerAliveCountMax set' );
ok( ( grep { $_ eq '-4' } @argv_lines ), 'ssh-w : af 4 adds -4' );
ok( ( grep { $_ eq '-p' } @argv_lines )
        && $argv_lines[-1] eq 'p7user@delta.example',
    'ssh-w : -p <ssh port> then the target LAST [ no option injection ]'
);

{
    my $bad = fake_record( 'ssh' => '-evil' );
    my ( $fd, $why ) = $ssh_w_open->($bad);
    ok( !defined $fd && length $why,
        'ssh-w : target starting with - refused' );
    my $bad_port = fake_record( 'ssh_port' => 99999 );
    ( $fd, $why ) = $ssh_w_open->($bad_port);
    ok( !defined $fd && length $why,
        'ssh-w : out-of-range ssh port refused' );
}

{
    unlink $log_file if -e $log_file;
    my ( $fd, $info ) = $ssh_w_open->( fake_record( 'af' => '6' ) );
    my @lines = wait_for_argv_log();
    ok( defined $fd
            && ( grep { $_ eq '-6' } @lines )
            && !( grep { $_ eq '-4' } @lines ),
        'ssh-w : af 6 adds -6, not -4'
    );
    kill qw| TERM |, $info->{'pid'};    ## cleanup : not under test ##

    unlink $log_file if -e $log_file;
    ( $fd, $info ) = $ssh_w_open->( fake_record( 'af' => 'auto' ) );
    @lines = wait_for_argv_log();
    ok( defined $fd && !( grep { $_ eq '-4' || $_ eq '-6' } @lines ),
        'ssh-w : af auto adds neither -4 nor -6' );
    kill qw| TERM |, $info->{'pid'};

    unlink $log_file if -e $log_file;
    $data{'protocol-7'}{'remote'}{'default-port'} = 4242;
    ( $fd, $info )
        = $ssh_w_open->( fake_record( 'addresses' => ['delta.example'] ) );
    @lines = wait_for_argv_log();
    ok( defined $fd && $lines[1] eq '127.0.0.1:4242',
        'ssh-w : port //= protocol-7.remote.default-port'
    );
    kill qw| TERM |, $info->{'pid'};
    delete $data{'protocol-7'};
}

## no orphans : closing the stream end gives the child eof and it exits ##
{
    unlink $log_file if -e $log_file;
    my ( $fd, $info ) = $ssh_w_open->( fake_record() );
    my $pid = $info->{'pid'};
    close($fd);
    my $gone = 0;
    foreach my $try ( 1 .. 40 ) {
        my $reaped = waitpid( $pid, 1 );
        if ( $reaped == $pid ) { $gone = 1; last }
        select( undef, undef, undef, 0.05 );
    }
    ok( $gone,
              'ssh-w : eof on the socketpair end '
            . '-> the child exits [ no orphan ]' );
}

## ---- link.pin.migrate ---- ##
say 'link.pin.migrate';

my $home_dir = "$tmp_dir/home";
my $pin_dir  = "$home_dir/.n/remote-keys/servers";
$code{'base.get_homedir'} = sub { return $home_dir };

sub write_pin {
    my ( $name, $id ) = @ARG;
    File::Path::make_path($pin_dir) if not -d $pin_dir;
    open( my $fh, '>', "$pin_dir/$name" ) or die $ERRNO;
    print {$fh} "$id\n";
    close($fh);
    return;
}

compile_module('link.pin.migrate');
my $pin_migrate = $code{'link.pin.migrate'};

sub reset_pins {
    if ( -d $pin_dir ) {
        unlink glob "$pin_dir/*";
    }
    return;
}

reset_pins();
write_pin( '127.0.0.1_4243.public', 'KEY-ID-ALPHA' );
{
    my ( $ok, $why ) = $pin_migrate->( 'delta', 42 );
    ok( $ok, 'pin.migrate : no pin_from -> true' );
    ok( -f "$pin_dir/127.0.0.1_4243.public" && !-e "$pin_dir/delta_42.public",
        'pin.migrate : no pin_from -> nothing moves [ never guessed ]'
    );
}

{
    my ( $ok, $why ) = $pin_migrate->( 'delta', 42, '127.0.0.1_4243' );
    ok( $ok, 'pin.migrate : pin_from named -> moved' );
    ok( !-e "$pin_dir/127.0.0.1_4243.public" && -f "$pin_dir/delta_42.public",
        'pin.migrate : renamed onto the record name'
    );
    open( my $fh, '<', "$pin_dir/delta_42.public" );
    my $first = <$fh>;
    close($fh);
    ok( $first eq "KEY-ID-ALPHA\n",
        'pin.migrate : the key id is kept [ no new TOFU ]' );
    ok( logs_containing(qr{moved}), 'pin.migrate : the move is logged' );
    ( $ok, $why ) = $pin_migrate->( 'delta', 42, '127.0.0.1_4243' );
    ok( $ok, 'pin.migrate : pin_from gone [ moved already ] -> true' );
}

reset_pins();
write_pin( 'delta_42.public',       'KEY-ID-ALPHA' );
write_pin( '127.0.0.1_4243.public', 'KEY-ID-ALPHA' );
write_pin( '127.0.0.1_5151.public', 'KEY-ID-BRAVO' );
{
    my ( $ok, $why ) = $pin_migrate->( 'delta', 42, '127.0.0.1_4243' );
    ok( $ok, 'pin.migrate : both pins, equal ids -> true, left alone' );
    ok( -f "$pin_dir/127.0.0.1_4243.public",
        'pin.migrate : the by-hand pin stays'
    );
    ( $ok, $why ) = $pin_migrate->( 'delta', 42 );
    ok( $ok, 'pin.migrate : an unrelated by-hand pin never blocks a record' );
}

reset_pins();
write_pin( 'delta_42.public',       'KEY-ID-ALPHA' );
write_pin( '127.0.0.1_4243.public', 'KEY-ID-BRAVO' );
{
    my ( $ok, $why ) = $pin_migrate->( 'delta', 42, '127.0.0.1_4243' );
    ok( !$ok && length $why, 'pin.migrate : differing ids -> refused' );
    ok( -f "$pin_dir/delta_42.public" && -f "$pin_dir/127.0.0.1_4243.public",
        'pin.migrate : refusal changes nothing on disk'
    );
    ok( logs_containing(qr{contradicts}),
        'pin.migrate : the stop is logged' );
}

{
    my ( $ok, $why ) = $pin_migrate->( 'delta', 42, '../etc_42' );
    ok( !$ok, 'pin.migrate : pin_from with a path refused' );
}

{
    my ( $ok, $why ) = $pin_migrate->( 'bad/name', 42 );
    ok( !$ok, 'pin.migrate : bad record name refused' );
    ( $ok, $why ) = $pin_migrate->( 'delta', 70000 );
    ok( !$ok, 'pin.migrate : bad port refused' );
}

## ---- the supervisor ---- ##
say 'link supervisor : failure classes and backoff';

compile_module('link.records.list');
{
    local $data{'system'} = { 'path' => { 'zenka-dirs' => {} } };
    ok( !defined $code{'link.records.list'}->(qw| link |),
        'records.list : missing record root -> list failure'
    );

    my $empty_root = tempdir( CLEANUP => 1 );
    $data{'system'}{'path'}{'zenka-dirs'}{'var_P7'} = $empty_root;
    my $empty = $code{'link.records.list'}->(qw| link |);
    ok( ref $empty eq qw| ARRAY | && !@{$empty},
        'records.list : no record directory -> empty list'
    );
}

my @records;
$code{'link.records.list'} = sub { return \@records };

my $pin_migrate_script = TRUE;
$code{'link.pin.migrate'} = sub {
    return $pin_migrate_script ? TRUE : ( FALSE, 'pin contradiction' );
};
my $ssh_w_script = 'ok';
$code{'link.transport.ssh-w.open'} = sub {
    return ( undef, { 'why' => 'ssh failed' } ) if $ssh_w_script eq 'fail';
    socketpair( my $a, my $b, AF_UNIX, SOCK_STREAM, PF_UNSPEC )
        or die $ERRNO;
    return ( $a, { 'pid' => 424242 } );
};
my $session_script = { 'mode' => 'true', 'data' => 8001 };
$code{'link.session.open'} = sub {
    push @calls, [ 'session.open', @ARG ];
    return $session_script;
};
## the handshake child, synchronous here : the scripted session result goes ##
## where link.handler.handshake_result would send it                        ##
$code{'link.session.handshake_fork'} = sub {
    my ( $name, $args ) = @ARG;
    my $result = $code{'link.session.open'}->($args);
    if ( $result->{'mode'} eq 'true' ) {
        $code{'link.supervisor.handshake_done'}->( $name, $result->{'data'} );
    } else {
        $code{'link.supervisor.transport_failed'}
            ->( $name, $result->{'class'}, $result->{'data'} );
    }
    return TRUE;
};
$code{'link.transport.tcp.open'} = sub {
    return if $ssh_w_script eq 'fail';
    socketpair( my $a, my $b, AF_UNIX, SOCK_STREAM, PF_UNSPEC )
        or die $ERRNO;
    return $a;
};

## the name lookup child, synchronous here : the record's host resolves at ##
## once [ the real child runs in the event loop section below ]            ##
compile_module($ARG)
    for qw| base.net.resolve.is_literal link.transport.tcp.is_literal |;
$code{'link.transport.tcp.resolve_fork'} = sub {
    my $name  = shift;
    my $cycle = $data{'external'}{'links'}{$name}{'cycle'};
    $cycle->{'resolved'}{ $cycle->{'cube_host'} } = ['192.0.2.9'];
    return $code{'link.supervisor.transport_next'}->($name);
};

my @timers;
my @sends;
$code{'base.interval.next'} = sub {
    my $args = shift;
    return 30 if $args->{'type'} eq qw| link-supervisor-trust |;
    my $state = $args->{'state'};
    $state->{'test_delay'} //= 0.5;
    my $delay = $state->{'test_delay'};
    $state->{'test_delay'} *= 2;
    return $delay;
};
$code{'event.add_timer'} = sub {
    push @timers, $ARG[0];
    return FakeW->new( $ARG[0]{'data'} );
};
my @io_watchers;
$code{'event.add_io'} = sub {
    my $watcher = FakeW->new( $ARG[0]{'data'} );
    push @io_watchers, { %{ $ARG[0] }, 'watcher' => $watcher };
    return $watcher;
};
$code{'protocol-7.command.send.local'} = sub {
    push @sends, $ARG[0];
    return 1;
};

## one pretended clock : ours, seconds ##
my $our_time = 700000000;
$code{'base.time.steady'} = sub { return $our_time };
$code{'base.ntime'}     = sub { return sprintf qw| %.4f |, $our_time * 4200 };
$code{'base.ntime.b32'} = sub { return 'NTIME' };
compile_module('link.clock.start');
compile_module('link.clock.ask');
compile_module('link.clock.answer');

compile_module('link.supervisor.teardown');
compile_module('link.supervisor.kill_transport');
compile_module('link.supervisor.retry');
compile_module('link.supervisor.link_down');
compile_module('link.supervisor.connect');
compile_module('link.supervisor.heartbeat_send');
compile_module('link.handler.heartbeat_reply');
compile_module('link.handler.heartbeat_timeout');
compile_module('link.handler.session_rip');
compile_module('link.supervisor.start');
compile_module('link.access.back');
compile_module('link.supervisor.transport_next');
compile_module('link.supervisor.transport_failed');
compile_module('link.supervisor.cycle_failed');
compile_module('link.supervisor.wait_cancel');
compile_module('link.supervisor.handshake_done');
compile_module('link.handler.handshake_ready');
compile_module('link.handler.handshake_timeout');
compile_module('link.supervisor.child_reap');

## the banner arrives : fire the io watchers armed for <name> by hand ##
sub fire_banner {
    my $name  = shift;
    my @ready = grep {
                ( $ARG->{'data'}{'name'} // '' ) eq $name
            and $ARG->{'handler'} eq 'link.handler.handshake_ready'
            and $ARG->{'watcher'}->is_active
    } @io_watchers;
    @io_watchers
        = grep { ( $ARG->{'data'}{'name'} // '' ) ne $name } @io_watchers;
    $code{'link.handler.handshake_ready'}
        ->( FakeEvent->new( $ARG->{'data'} ) )
        foreach @ready;
    return scalar @ready;
}

## what the other end of a link may send back : nothing without the role ##
my $parsed = 0;
$code{'base.parser.access_conf'} = sub { $parsed++ };
{
    local $data{'link'}{'cfg'}{'back'}
        = {   'follow' => "cube.mpv.follow-time\n  "
            . "cube.mpv[audio-0].follow-time" };
    local $data{'access'}{'cmd'}{'usr'}
        = { 'cube' => 'heart', 'host-own' => 'heart' };
    my $usr    = $data{'access'}{'cmd'}{'usr'};
    my $record = sub {
        my ( $name, @roles ) = @ARG;
        return { 'name' => $name, 'fields' => { 'roles' => [@roles] } };
    };
    local $data{'user'}{'cube'}    = { 'session' => { 4711 => TRUE } };
    local $data{'session'}{'4711'} = { 'user'    => 'cube' };
    my $back = $code{'link.access.back'};
    $back->( [ $record->( 'host-b', 'link', 'input' ) ] );
    ok( !exists $usr->{'host-b'} && !$parsed,
        'way back : a plain link gets nothing'
    );
    ok( !$data{'session'}{'4711'}{'authenticated'},
        'way back : .. and our cube is not opened for it'
    );
    $back->(
        [   map { $record->( $ARG, 'link', 'follow' ) }
                qw| host-b cube host-own |
        ]
    );
    ok( ( $usr->{'host-b'} // '' ) eq
            'cube.mpv.follow-time cube.mpv[audio-0].follow-time'
            && $parsed == 1,
        'way back : the role opens its list, no more'
    );
    ok( ( $data{'session'}{'4711'}{'authenticated'} // '' ) eq 'yes',
        'way back : our cube takes what is let through'
    );
    ok( $usr->{'cube'} eq 'heart' && $usr->{'host-own'} eq 'heart',
        'way back : own cube and configured lists stay as they are'
    );
    $back->( [ $record->( 'host-b', 'link' ) ] );
    ok( !exists $usr->{'host-b'} && $parsed == 2,
        'way back : role gone, grant gone'
    );
}

## connect + the banner at once : the old synchronous shape for the failure ##
## class tests -- TRUE when the link ends up                                ##
my $connect_cycle = $code{'link.supervisor.connect'};
my $connect       = sub {
    my $name = shift;
    $connect_cycle->($name);
    fire_banner($name);
    my $e = $data{'external'}{'links'}{$name} // {};
    return ( $e->{'state'} // '' ) eq qw| up | ? TRUE : FALSE;
};

sub reset_supervisor {
    @records            = ();
    @timers             = ();
    @sends              = ();
    @calls              = ();
    @logged             = ();
    @io_watchers        = ();
    $pin_migrate_script = TRUE;
    $ssh_w_script       = 'ok';
    $session_script     = { 'mode'  => 'true', 'data' => 8001 };
    $data{'external'}   = { 'links' => {}, 'cfg'  => {} };
    $data{'link'}       = { 'cfg'   => {}, 'sids' => {}, 'supervisor' => {} };
    $data{'session'}    = {};
    return;
}

sub link_entry { return $data{'external'}{'links'}{'delta'} }

sub timer_named {
    my $desc = shift;
    return grep { ( $ARG->{'desc'} // '' ) =~ $desc } @timers;
}

reset_supervisor();
push( @records,
    fake_record( 'link_user' => 'task-worker', 'transports' => ['ssh-w'] ) );
{
    my $ok = $connect->('delta');
    ok( $ok, 'supervisor : connect succeeds' );
    my $e = link_entry();
    ok( $e->{'state'} eq qw| up | && $e->{'sid'} == 8001,
        'supervisor : state up with the session id'
    );
    my @so = grep { $ARG->[0] eq 'session.open' } @calls;
    ok( $so[0][1]{'pin_host'} eq 'delta' && $so[0][1]{'pin_port'} == 42,
        'supervisor : the pin is the record name + cube port'
    );
    ok( $so[0][1]{'as_user'} eq 'task-worker',
        'supervisor : link_user from the record'
    );
    ok( $data{'session'}{8001}{'rip_handler'} eq 'link.handler.session_rip',
        'supervisor : rip_handler armed for fast death detection'
    );
    ok( $data{'link'}{'sids'}{8001} eq 'delta', 'supervisor : sid mapped' );
    ok( scalar timer_named(qr{heartbeat}), 'supervisor : heartbeat armed' );
    ok( scalar @sends == 1 && $sends[0]{'command'} eq '8001.heart',
        'supervisor : the first heartbeat goes out with the connect'
    );
}

reset_supervisor();
push( @records, fake_record() );
$session_script = {
    'mode'  => 'false',
    'data'  => 'pin mismatch',
    'class' => 'trust'
};
{
    my $ok = $connect->('delta');
    ok( !$ok, 'supervisor : trust failure -> connect false' );
    my $e = link_entry();
    ok( $e->{'state'} eq qw| refused |,
        'supervisor : trust failure -> state refused' );
    my ($retry) = timer_named(qr{retry});
    ok( $retry && $retry->{'after'} >= 30,
        'supervisor : trust failure retries only at the 30 s cap' );
}

reset_supervisor();
push( @records, fake_record() );
$session_script = {
    'mode'  => 'false',
    'data'  => 'no answer',
    'class' => 'transport'
};
{
    $connect->('delta');
    my ($retry) = timer_named(qr{retry});
    ok( link_entry()->{'state'} eq qw| down |
            && $retry
            && $retry->{'after'} >= 0.5
            && $retry->{'after'} < 3,
        'supervisor : transport failure -> backoff from 0.5 s'
    );
    $connect->('delta');    ## second cycle doubles ##
    my ($retry2) = ( timer_named(qr{retry}) )[-1];
    ok( link_entry()->{'attempts'} == 2
            && $retry2->{'after'} >= 1
            && $retry2->{'after'} < 4,
        'supervisor : backoff doubles per attempt'
    );
}

reset_supervisor();
push( @records, fake_record() );
{
    $connect->('delta');
    link_entry()->{'attempts'} = 2;
    $code{'link.handler.heartbeat_reply'}
        ->( { 'params' => { 'name' => 'delta' } } );
    ok( link_entry()->{'attempts'} == 0,
        'supervisor : a heartbeat reply resets the backoff' );
}

## the clock of the other host : 0.143 s ahead, one way takes longer ##
reset_supervisor();
push( @records, fake_record() );
{
    my $answer = sub {    ## the last question, [ there, back ] seconds ##
        my ( $there, $back, $cmd, $jump ) = @ARG;
        my $question
            = ( grep { $ARG->{'command'} =~ m|ntime-dec| } @sends )[-1];
        $our_time += $there;
        my $theirs = sprintf qw| %.4f |, ( $our_time + 0.143 ) * 4200;
        $our_time += $back;
        $code{'link.clock.answer'}->(
            {   'cmd'       => $cmd // qw| TRUE |,
                'call_args' => { 'args' => $theirs },
                'params'    => $question->{'reply'}{'params'}
            }
        );
    };
    my $asked = sub {
        scalar grep { $ARG->{'command'} =~ m|ntime-dec| } @sends;
    };
    $connect->('delta');
    my $before = $asked->();
    my $beat   = sub {
        $our_time += 0.021;
        $code{'link.handler.heartbeat_reply'}
            ->( { 'params' => { 'name' => 'delta' } } );
    };
    $beat->();
    ok( abs( link_entry()->{'last_rtt'} - 0.021 ) < 0.001,
        'clock : the round trip of a heartbeat has fractions'
    );
    ok( $asked->() == $before + 1, '.. and the first beat asks the time' );
    $beat->();
    ok( $asked->() == $before + 1, '.. the next one does not' );

    $answer->( 0.010, 0.050 ) for 1 .. 10;
    $answer->( 0.002, 0.003 );
    $answer->( 0.040, 0.010 ) for 1 .. 10;
    my $clock = link_entry()->{'clock'};
    ok( $asked->() == $before + 21, 'clock : 21 questions, one at a time' );
    ok( abs( $clock->{'delta'} - 0.143 ) < 0.0006,
        sprintf '.. the fastest counts, %.2f ms',
        1000 * $clock->{'delta'}
    );
    ok( abs( $clock->{'error'} - 0.0025 ) < 0.0001
            && abs( $clock->{'delta'} - 0.143 ) <= $clock->{'error'},
        '.. and the truth is within its error'
    );
    $code{'link.clock.start'}->('delta');
    $answer->( 0.002, 0.003, qw| FALSE | );
    my $after = $asked->();
    ok( $after == $before + 22, 'clock : who tells no time is not asked on' );
    ok( defined link_entry()->{'clock'}, '.. the last value stays' );
}

reset_supervisor();
push( @records, fake_record() );
{
    $connect->('delta');
    my $pid = fork;
    if ( $pid == 0 ) { sleep 30; CORE::exit 0 }
    link_entry()->{'transport_pid'} = $pid;
    my @shuts0 = grep { $ARG->[0] eq 'shutdown' } @calls;
    $code{'link.handler.heartbeat_timeout'}
        ->( FakeEvent->new( { 'name' => 'delta' } ) );
    my $e = link_entry();
    ok( $e->{'state'} eq qw| down |,
        'supervisor : heartbeat timeout -> link down' );
    my @shuts = grep { $ARG->[0] eq 'shutdown' } @calls;
    ok( @shuts == @shuts0 + 1 && $shuts[-1][1] == 8001,
        'supervisor : the session is shut down with the link'
    );
    my $reaped = waitpid( $pid, 1 );
    ok( $reaped == $pid || ( kill 0, $pid ) == 0,
        'supervisor : the transport child is gone [ no orphan ]' );
    ok( scalar timer_named(qr{retry}),
        'supervisor : the reconnect is scheduled' );
}

reset_supervisor();
push( @records, fake_record() );
{
    $connect->('delta');
    $code{'link.handler.session_rip'}->( FakeEvent->new(8001) )
        ;    ## base.session.check.close shape ##
    ok( link_entry()->{'state'} eq qw| down |,
        'supervisor : session rip -> link down + reconnect' );
    ok( !exists $data{'link'}{'sids'}{8001},
        'supervisor : the rip detaches the sid map'
    );
}

reset_supervisor();
push( @records, fake_record( 'link_user' => '' ) );
{
    $connect->('delta');
    ok( link_entry()->{'state'} eq qw| refused |,
        'supervisor : no link identity -> refused, not a retry spin' );
}

reset_supervisor();
push( @records, fake_record( 'transports' => ['carrier-pigeon'] ) );
{
    $connect->('delta');
    ok( link_entry()->{'state'} eq qw| refused |,
        'supervisor : unknown transport -> refused'
    );
}

reset_supervisor();
{
    $connect->('delta');
    ok( link_entry()->{'state'} eq qw| refused |,
        'supervisor : record gone -> supervision stops'
    );
    ok( !timer_named(qr{retry}), 'supervisor : record gone -> no retry' );
}

reset_supervisor();
$code{'link.records.list'} = sub { return undef };
{
    $connect->('delta');
    my $e = link_entry();
    ok( $e->{'state'} eq qw| error |
            && $e->{'supervised'}
            && $e->{'fail_why'} =~ qr{cannot list link records},
        'supervisor : unreadable records -> supervised error with reason'
    );
    ok( scalar timer_named(qr{retry}),
        'supervisor : unreadable records -> reconnect scheduled' );
    my @loud = grep { $ARG->[0] == 0 } @logged;
    $connect->('delta');
    my @loud_after = grep { $ARG->[0] == 0 } @logged;
    ok( @loud == 1 && @loud_after == 1,
        'supervisor : record list failure logs once per state change' );
}
$code{'link.records.list'} = sub { return \@records };

reset_supervisor();
$pin_migrate_script = FALSE;
push( @records, fake_record() );
{
    $connect->('delta');
    ok( link_entry()->{'state'} eq qw| refused |,
        'supervisor : pin contradiction -> refused, never a new TOFU' );
    ok( logs_containing(qr{pin continuity refused}),
        'supervisor : the pin stop is logged'
    );
}

reset_supervisor();
push( @records, fake_record() );
$records[0]{'name'} = 'host-a.example.net';
{
    $connect->('host-a.example.net');
    ok( $data{'external'}{'links'}{'host-a.example.net'}{'state'} eq
            qw| refused | && !timer_named(qr{retry}),
        'supervisor : a dotted record name is refused, no retry'
    );
    ok( !grep( { $ARG->[0] eq 'session.open' } @calls ),
        'supervisor : a dotted name opens no session'
    );
}

reset_supervisor();
push( @records, fake_record(), fake_record( 'name' => 'us-east-1' ) );
$records[1]{'name'} = 'us-east-1';
{
    my $n = $code{'link.supervisor.start'}->();
    ok( $n == 2, 'supervisor.start : one cycle per link record' );
    ok( !grep( { $ARG->[0] eq 'session.open' } @calls )
            && !@io_watchers
            && scalar timer_named(qr{first connect}) == 2,
        'supervisor.start : no link work inline, a first-connect timer each'
    );
    foreach my $timer ( timer_named(qr{first connect}) ) {
        $code{ $timer->{'handler'} }->( FakeEvent->new( $timer->{'data'} ) );
    }
    fire_banner($ARG) foreach qw| delta us-east-1 |;
    ok( $data{'external'}{'links'}{'delta'}{'state'} eq qw| up |
            && $data{'external'}{'links'}{'us-east-1'}{'state'} eq qw| up |,
        'supervisor.start : both links up'
    );
}

say 'link supervisor : a silent peer never holds the loop';

reset_supervisor();
push( @records, fake_record() );
{
    my $armed = $connect_cycle->('delta');
    ok( $armed, 'silent peer : connect arms a banner wait' );
    ok( !grep( { $ARG->[0] eq 'session.open' } @calls ),
        'silent peer : no handshake read before the banner'
    );
    my ($io) = @io_watchers;
    ok( $io && $io->{'poll'} eq 'r' && !$io->{'repeat'},
        'silent peer : one-shot read watcher on the stream'
    );
    my ($wait) = timer_named(qr{banner timeout});
    ok( $wait && $wait->{'after'} > 0,
        'silent peer : the wait is bounded by a timer' );
    my $fd = link_entry()->{'transport_fd'};
    $code{'link.handler.handshake_timeout'}
        ->( FakeEvent->new( $wait->{'data'} ) );
    my $e = link_entry();
    ok( $e->{'state'} eq qw| down | && $e->{'fail_why'} =~ m{no banner},
        'silent peer : timeout -> state down with the reason'
    );
    ok( !defined fileno($fd), 'silent peer : the stream is closed' );
    ok( !exists $e->{'cycle'} && !exists $e->{'transport_fd'},
        'silent peer : the cycle is gone' );
    ok( scalar timer_named(qr{retry}),
        'silent peer : the reconnect is scheduled' );
    ok( !fire_banner('delta'),
        'silent peer : the read watcher went with the timeout' );
}

reset_supervisor();
push( @records, fake_record( 'transports' => [ 'ssh-w', 'tcp' ] ) );
{
    $connect_cycle->('delta');
    my ($wait) = timer_named(qr{banner timeout});
    $code{'link.handler.handshake_timeout'}
        ->( FakeEvent->new( $wait->{'data'} ) );
    ok( scalar @io_watchers == 2
            && $data{'external'}{'links'}{'delta'}{'cycle'}{'index'} == 1,
        'silent peer : a timeout moves on to the next transport'
    );
    fire_banner('delta');
    ok( link_entry()->{'state'} eq qw| up |
            && link_entry()->{'transport'} eq 'tcp',
        'silent peer : the next transport can still bring the link up'
    );
}

reset_supervisor();
push( @records, fake_record() );
{
    $connect_cycle->('delta');
    my ($wait) = timer_named(qr{banner timeout});
    my $stale = { %{ $wait->{'data'} } };
    $connect_cycle->('delta');    ## a new cycle tears the old one down ##
    ok( !$code{'link.handler.handshake_timeout'}->( FakeEvent->new($stale) ),
        'silent peer : a stale timeout of an older cycle does nothing'
    );
    ok( defined link_entry()->{'cycle'},
        'silent peer : the current cycle is untouched' );
}

## the real Event loop : real tcp connect, real handshake child + pipe ##
## [ link.session.handshake stubbed with the same blocking reads ]     ##
compile_module('link.transport.tcp.open');
## the zenka compiles src/* under bin/Protocol-7's 'use open' : pipes and ##
## socketpairs get a utf8 layer there                                     ##
my $zenka_open = 'use open qw| :encoding(UTF-8) |;';
compile_module( 'link.session.handshake_fork',   $zenka_open );
compile_module( 'link.handler.handshake_result', $zenka_open );
compile_module( 'link.handler.handshake_ready',  $zenka_open );
SKIP_EVENT: {
    ## Event->import installs its hi-res clock : a bare require leaves its ##
    ## timers on whole seconds                                             ##
    if (not eval { require Event; Event->import; require IO::Socket::INET; 1 }
    ) {
        say '  skip : Event \ IO::Socket::INET not available';
        last SKIP_EVENT;
    }
    local $code{'base.fork'}          = sub { return CORE::fork };
    local $code{'base.interval.next'} = sub {
        my $args = shift;
        return 0.4  if $args->{'type'} eq qw| link-handshake-wait |;
        return 0.02 if $args->{'type'} eq qw| link-supervisor-first |;
        return 60;
    };
    local $code{'event.add_timer'} = sub {
        my $p  = shift;
        my $cb = $code{ $p->{'handler'} };
        return Event->timer(
            'after' => $p->{'after'},
            'data'  => $p->{'data'},
            'desc'  => $p->{'desc'},
            'cb'    => sub { $cb->(@ARG) }
        );
    };
    local $code{'event.add_io'} = sub {
        my $p  = shift;
        my $cb = $code{ $p->{'handler'} };
        return Event->io(
            'fd'     => $p->{'fd'},
            'poll'   => $p->{'poll'},
            'repeat' => $p->{'repeat'} // 1,
            'data'   => $p->{'data'},
            'desc'   => $p->{'desc'},
            'cb'     => sub { $cb->(@ARG) }
        );
    };
    ## the child's handshake : the real one's shape -- blocking readline ##
    local $code{'link.session.handshake'} = sub {
        my $args = shift;
        my $fd   = $args->{'fd'};
        $code{'base.logs'}->( 0, 'child says %s', 'hello' );
        die "result step died\n" if $ENV{'P7_T43_CHILD_DIE'};
        my $banner = readline($fd);
        return {
            'mode'  => 'false',
            'class' => 'transport',
            'data'  => 'nothing read'
            }
            if not defined $banner;
        print {$fd} "select auth-keypair\n";
        my $reply = readline($fd);
        return {
            'mode'  => 'false',
            'class' => 'trust',
            'data'  => 'select refused'
            }
            if ( $reply // '' ) ne "TRUE ok\n";
        return {
            'mode' => 'true',
            'data' => { 'shared_secret' => "\x07" x 32, 'nonce_sid' => 77 }
        };
    };
    my @activated;
    local $code{'link.session.activate'} = sub {
        push @activated, [@ARG];
        return { 'mode' => 'true', 'data' => 8123 };
    };
    local $code{'link.supervisor.heartbeat_send'} = sub { return TRUE };

    Event::loop(0.01);    ## Event caches its clock : start it once ##

    my $scenario = sub {
        my ( $peer, %opt ) = @ARG;
        my $listen = IO::Socket::INET->new(
            'LocalAddr' => '127.0.0.1',
            'LocalPort' => 0,
            'Listen'    => 5,
            'Proto'     => 'tcp',
            'ReuseAddr' => 1,
        ) or die "no listener [ $ERRNO ]";
        my $port = $opt{'port'} // $listen->sockport;
        my $host = $opt{'host'} // '127.0.0.1';
        reset_supervisor();
        @activated = ();
        push( @records,
            fake_record( 'transports' => [ $opt{'transport'} // 'tcp' ] ) );
        local $code{'link.record.cube_port'}
            = sub { return ( $host, $port ) };
        ## ssh-w : a socketpair under the zenka's utf8 default, the far end ##
        ## connects to the listener like ssh -W would                       ##
        my @relay;
        local $code{'link.transport.ssh-w.open'} = sub {
            my ( $near, $far );
            {
                use open qw| :encoding(UTF-8) |;
                socketpair( $near, $far, AF_UNIX, SOCK_STREAM, PF_UNSPEC )
                    or die $ERRNO;
            }
            my $up = IO::Socket::INET->new(
                'PeerAddr' => $host,
                'PeerPort' => $port,
                'Proto'    => 'tcp'
            ) or die $ERRNO;
            $near->autoflush(1);    ## as link.transport.ssh-w.open does ##
            binmode( $far, ':raw' );
            $far->autoflush(1);
            $up->autoflush(1);
            foreach my $pair ( [ $far, $up ], [ $up, $far ] ) {
                my ( $from, $to ) = @$pair;
                push @relay, Event->io(
                    'fd'   => $from,
                    'poll' => 'r',
                    'cb'   => sub {
                        my $n = sysread( $from, my $buf, 4096 );
                        if ( !$n ) { $ARG[0]->w->cancel; return }
                        syswrite( $to, $buf );
                    }
                );
            }
            push @relay, $far, $up;
            return ( $near, {} );
        };

        my @peer_socks;
        my @w;
        push @w, Event->io(
            'fd'   => $listen,
            'poll' => 'r',
            'cb'   => sub {
                my $c = $listen->accept or return;
                $c->autoflush(1);
                push @peer_socks, $c;
                return if $peer eq 'silent';
                print {$c} "PROTOCOL 7 banner\n";
                print {$c} "TRUE AB" if $peer eq 'partial';
                return if $peer ne 'answer';
                push @w, Event->io(
                    'fd'   => $c,
                    'poll' => 'r',
                    'cb'   => sub {
                        my $line = readline($c) // return;
                        print {$c} "TRUE ok\n" if $line =~ m{^select};
                    }
                );
            }
        ) if not $opt{'no_listen'};

        my $t0      = Time::HiRes::time();
        my $last    = $t0;
        my $max_gap = 0;
        my $ended_at;
        push @w, Event->timer(
            'interval' => 0.02,
            'cb'       => sub {
                my $now = Time::HiRes::time();
                $max_gap = $now - $last if $now - $last > $max_gap;
                $last    = $now;
                my $state = link_entry()->{'state'} // '';
                if (   $state eq 'up'
                    or $state eq 'down'
                    or $state eq 'refused' ) {
                    $ended_at //= $now - $t0;
                    Event::unloop();
                }
            }
        );
        push @w,
            Event->timer( 'after' => 3, 'cb' => sub { Event::unloop() } );
        my $start_took = Time::HiRes::time();
        $code{'link.supervisor.start'}->();
        $start_took = Time::HiRes::time() - $start_took;
        Event::loop();
        my $e = { %{ link_entry() } };
        $code{'link.supervisor.teardown'}->( 'delta', TRUE );
        $ARG->cancel foreach @w;

        foreach my $item (@relay) {
            ref $item eq 'Event::io' ? $item->cancel : close($item);
        }
        close($ARG) foreach @peer_socks;
        close($listen);
        return {
            %$e,
            'max_gap'    => $max_gap,
            'ended_at'   => $ended_at,
            'start_took' => $start_took
        };
    };

    my $r = $scenario->('silent');
    ok( $r->{'start_took'} < 0.05,
        sprintf( 'event loop : supervisor.start returns at once [ %.3f s ]',
            $r->{'start_took'} )
    );
    ok( $r->{'state'} eq 'down' && $r->{'fail_why'} =~ m{no banner},
        "event loop : a silent peer -> down [ $r->{'fail_why'} ]"
    );
    ok( $r->{'max_gap'} < 0.15,
        sprintf(
            'event loop : silent peer, the loop '
                . 'never stalls [ max gap %.3f s ]',
            $r->{'max_gap'}
        )
    );

    $r = $scenario->('banner');
    ok( $r->{'state'} eq 'down' && $r->{'fail_why'} =~ m{no handshake},
        "event loop : banner then a stall -> down [ $r->{'fail_why'} ]"
    );
    ok( $r->{'max_gap'} < 0.15,
        sprintf(
            'event loop : banner then a stall, no '
                . 'stall in the loop [ max gap %.3f s ]',
            $r->{'max_gap'}
        )
    );

    $r = $scenario->('partial');
    ok( $r->{'state'} eq 'down' && $r->{'fail_why'} =~ m{no handshake},
        "event loop : banner + a partial line -> down [ $r->{'fail_why'} ]"
    );
    ok( $r->{'max_gap'} < 0.15,
        sprintf(
            'event loop : a partial line, no '
                . 'stall in the loop [ max gap %.3f s ]',
            $r->{'max_gap'}
        )
    );

    $r = $scenario->('answer');
    ok( $r->{'state'} eq 'up' && $r->{'sid'} == 8123,
        'event loop : an answering peer -> up through the child'
    );
    ok( @activated == 1
            && $activated[0][2]{'shared_secret'} eq "\x07" x 32
            && $activated[0][2]{'nonce_sid'} == 77,
        'event loop : the child result reaches link.session.activate'
    );
    ok( $r->{'max_gap'} < 0.15,
        sprintf(
            'event loop : a full handshake, no '
                . 'stall in the loop [ max gap %.3f s ]',
            $r->{'max_gap'}
        )
    );

    ok( grep( { $ARG->[1] =~ m{child} && grep( {m|child says hello|} @$ARG ) }
            @logged ),
        'event loop : the child\'s log line is replayed by the zenka'
    );

    $r = $scenario->( 'silent', 'transport' => 'ssh-w' );
    ok( $r->{'state'} eq 'down'
            && $r->{'fail_why'} =~ m{no banner}
            && $r->{'max_gap'} < 0.15,
        sprintf(
            'event loop : ssh-w, a silent peer '
                . '-> down, no stall [ max gap %.3f s ]',
            $r->{'max_gap'}
        )
    );
    $r = $scenario->( 'banner', 'transport' => 'ssh-w' );
    ok( $r->{'state'} eq 'down'
            && $r->{'fail_why'} =~ m{no handshake}
            && $r->{'max_gap'} < 0.15,
        sprintf(
            'event loop : ssh-w, banner then a stall '
                . '-> down, no stall [ max gap %.3f s ]',
            $r->{'max_gap'}
        )
    );
    $r = $scenario->( 'answer', 'transport' => 'ssh-w' );
    ok( $r->{'state'} eq 'up' && $r->{'max_gap'} < 0.15,
        sprintf(
            'event loop : ssh-w [ utf8 socketpair ], an '
                . 'answering peer -> up [ max gap %.3f s %s ]',
            $r->{'max_gap'}, $r->{'state'} . ' ' . ( $r->{'fail_why'} // '' )
        )
    );

    {
        local $ENV{'P7_T43_CHILD_DIE'} = 1;
        my $parent_pid = $PID;
        $r = $scenario->('answer');
        ok( $PID == $parent_pid
                && $r->{'state'} eq 'down'
                && $r->{'fail_why'} =~ m{handshake died},
            "event loop : a dying child step ends "
                . "the child only [ $r->{'fail_why'} ]"
        );
    }

    ## a closed port : the non-blocking connect fails, no 7 s wait ##
    my $closed = IO::Socket::INET->new(
        'LocalAddr' => '127.0.0.1',
        'LocalPort' => 0,
        'Proto'     => 'tcp',
        'Listen'    => 1
    );
    my $closed_port = $closed->sockport;
    close($closed);
    $r = $scenario->( 'silent', 'port' => $closed_port, 'no_listen' => 1 );
    ok( $r->{'state'} eq 'down' && $r->{'ended_at'} < 0.3,
        "event loop : a refused tcp connect "
            . "-> down at once [ $r->{'fail_why'} ]"
    );

    ## a connect that never completes [ TEST-NET, dropped or unreachable ] ##
    $r = $scenario->(
        'silent',
        'host'      => '192.0.2.1',
        'port'      => 42,
        'no_listen' => 1
    );
    ok( $r->{'state'} eq 'down' && $r->{'max_gap'} < 0.15,
        sprintf(
            'event loop : an unreachable tcp host '
                . '-> down, no stall [ max gap %.3f s, %s ]',
            $r->{'max_gap'}, $r->{'fail_why'}
        )
    );

    ## ---- host names resolve in a child, never in the loop ---- the stub ##
    ## lookup sleeps like a dead resolver [ 2026-12-24 ]                   ##
    say 'link tcp : name lookup in a child';
    local $code{'link.transport.tcp.resolve_fork'};
    local $code{'link.handler.resolve_result'};
    compile_module( 'link.transport.tcp.resolve_fork', $zenka_open );
    compile_module( 'link.handler.resolve_result',     $zenka_open );
    my $real_resolve_fork = $code{'link.transport.tcp.resolve_fork'};
    my $forks             = 0;
    $code{'link.transport.tcp.resolve_fork'} = sub {
        $forks++;
        return $real_resolve_fork->(@ARG);
    };

    $r = $scenario->('answer');
    ok( $forks == 0 && $r->{'state'} eq 'up',
        "name lookup : an ip literal host starts no lookup child [ $forks ]"
    );
    my ( $lookup_sleep, @lookup_answer );
    local $code{'link.transport.tcp.lookup'} = sub {
        Time::HiRes::sleep($lookup_sleep);
        return @lookup_answer;
    };

    ( $lookup_sleep, @lookup_answer ) = ( 0.2, '127.0.0.1' );
    $r = $scenario->( 'answer', 'host' => 'link-test.invalid' );
    ok( $r->{'state'} eq 'up' && $r->{'max_gap'} < 0.15,
        sprintf(
            'name lookup : a slow resolver answers, the '
                . 'link comes up, no stall [ max gap %.3f s %s ]',
            $r->{'max_gap'}, $r->{'state'} . ' ' . ( $r->{'fail_why'} // '' )
        )
    );
    ok( grep( { grep( {m|127\.0\.0\.1|} @$ARG ) && $ARG->[1] =~ m{resolved} }
            @logged ),
        'name lookup : the child\'s address reaches the parent'
    );
    ok( $forks == 1,
        "name lookup : a host name starts one child [ $forks ]" );

    ## the first address fails at once : the next one is tried ##
    {
        my $real_tcp_open = $code{'link.transport.tcp.open'};
        my @tried;
        local $code{'link.transport.tcp.open'} = sub {
            push @tried, $ARG[0];
            return ( undef, 'no route' ) if $ARG[0] eq '192.0.2.99';
            return $real_tcp_open->(@ARG);
        };
        ( $lookup_sleep, @lookup_answer )
            = ( 0.05, '192.0.2.99', '127.0.0.1' );
        $r = $scenario->( 'answer', 'host' => 'link-test.invalid' );
        ok( $r->{'state'} eq 'up' && "@tried" eq '192.0.2.99 127.0.0.1',
            "name lookup : an address that "
                . "fails at once -> the next [ @tried ]"
        );
    }

    ( $lookup_sleep, @lookup_answer ) = ( 2, '127.0.0.1' );
    my $parent_pid = $PID;
    $r = $scenario->( 'answer', 'host' => 'link-test.invalid' );
    ok( $PID == $parent_pid
            && $r->{'state'} eq 'down'
            && ( $r->{'fail_why'} // '' ) =~ m{no name lookup}
            && $r->{'max_gap'} < 0.15
            && $r->{'ended_at'} < 1,
        sprintf(
            'name lookup : a dead resolver -> down at '
                . 'the wait, no stall [ max gap %.3f s, %s ]',
            $r->{'max_gap'}, $r->{'fail_why'} // '?'
        )
    );

    ( $lookup_sleep, @lookup_answer ) = ( 0.05, undef, 'no such host' );
    $r = $scenario->( 'answer', 'host' => 'link-test.invalid' );
    ok( $r->{'state'} eq 'down'
            && ( $r->{'fail_why'} // '' ) =~ m{no such host},
        "name lookup : a failed lookup -> down [ $r->{'fail_why'} ]"
    );

    ## a dead resolver on tcp, then ssh-w : the failover reaches ssh-w ##
    ( $lookup_sleep, @lookup_answer ) = ( 2, '127.0.0.1' );
    {
        my $two = sub {
            my $peer = shift;
            local $code{'link.records.list'} = sub {
                return [ fake_record( 'transports' => [ 'tcp', 'ssh-w' ] ) ];
            };
            return $scenario->( $peer, 'host' => 'localhost' );
        };
        $r = $two->('answer');
        ok( $r->{'state'} eq 'up' && $r->{'max_gap'} < 0.15,
            sprintf(
                'name lookup : dead resolver on tcp, '
                    . 'ssh-w comes up [ max gap %.3f s %s ]',
                $r->{'max_gap'}, $r->{'state'}
            )
        );
        $r = $two->('silent');
        ok( $r->{'state'} eq 'down'
                && ( $r->{'fail_why'} // '' ) =~ m{no name lookup}
                && grep( { grep( {m|no banner|} @$ARG ) } @logged ),
            "name lookup : dead resolver then a silent "
                . "ssh-w peer logs 'no banner' [ $r->{'fail_why'} ]"
        );
    }

    my $tcp_open = $code{'link.transport.tcp.open'};
    my ( $none, $why ) = $tcp_open->( 'link-test.invalid', 42 );
    ok( !defined $none && $why =~ m{not an ip literal},
        'name lookup : tcp.open refuses a host name [ no inline lookup ]' );
}

say 'link tcp : literal check + real lookup';
{
    my $literal = $code{'link.transport.tcp.is_literal'};
    ok( $literal->('192.0.2.1') && $literal->('::1') && $literal->('[::1]'),
        'is_literal : ipv4 \ ipv6 \ bracketed ipv6' );
    ok( !$literal->('delta.example')
            && !$literal->('')
            && !$literal->('1.2.3'),
        'is_literal : names and partial addresses are not literals'
    );
    compile_module($ARG)
        for qw| base.net.resolve.lookup link.transport.tcp.lookup |;
    my @found = $code{'link.transport.tcp.lookup'}->( 'localhost', 42 );
    ok( defined $found[0] && grep( { $literal->($ARG) } @found ),
        "lookup : localhost resolves to literals "
            . "[ @{[ map { $ARG // '?' } @found ]} ]"
    );
}

say 'external route : supervised offline log dedup';
{
    local $code{'base.sprint_t'}                  = sub { return '' };
    local $code{'base.zenki.ondemand_registered'} = sub { return FALSE };
    my @offline_logs;
    local $code{'base.logt'} = sub { push @offline_logs, [@ARG]; return };
    compile_module('base.handler.command.route_to_target');
    local $data{'regex'}{'base'} = {
        'sid_str'      => qr|\d+|,
        'usr_str'      => qr|[a-z][a-z0-9_-]*|,
        'usr_subn_str' => qr|[a-z][a-z0-9_-]*\[[a-z-]+\]|,
        'cmd_str'      => qr|[a-z][a-z0-9_.-]*|,
        'subname'      => qr|[a-z-]+|,
        'sid'          => qr|^\d+$|,
    };
    local $data{'external'}{'links'}{'delta'}
        = { 'supervised' => TRUE, 'state' => qw| error | };
    my $route = sub {
        my $output = '';
        $code{'base.handler.command.route_to_target'}->(
            {   'cmd'        => 'delta.task.next',
                'cmd_id_str' => 'test',
                'id'         => 42,
                'output'     => \$output,
            }
        );
    };
    $route->();
    $route->();
    ok( @offline_logs == 1,
        'route : repeated calls log once in one supervised link state' );
    $data{'external'}{'links'}{'delta'}{'state'} = qw| down |;
    $route->();
    ok( @offline_logs == 2, 'route : a link state change logs again' );
}

say '';
say "passed : $pass_count  failed : $fail_count";
exit( $fail_count ? 1 : 0 );

#,,.,,.,.,,,,,,,,,.,.,..,,,,,,.,.,..,,,..,,,.,..,,...,...,...,.,,,,.,,...,.,.,
#YUPSOKERVIL6JVJ2DTTSRTQDLMO43TE3GKPISUHICWHE4WNR3BC5NZPYZ4C4B3XWYOD2BDK6UWUYK
#\\\|UXLFXC5ROQ6I6ZUC7JFF76DVTU2MKQIRR6UBBBKZSE2CE7RQ22J \ / AMOS7 \ YOURUM ::
#\[7]HLAZFQUYETHI6BIBYCX2BUUJQ7DLN4B43CGDJ2D3WVTIATAHOCBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
