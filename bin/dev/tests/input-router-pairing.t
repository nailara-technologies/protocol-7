#!/usr/bin/env perl

## brief 112 : input-router pairing -- host overlay precedence, the native ##
## add-link record writer, link.records.list, the ssh-w link open and      ##
## input-router.pair-check [ stubs : no zenka, no ssh, no network ]        ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our %data;
our %code;
our $call;

sub load_module {
    my ( $name, $as ) = @ARG;
    my $path = catfile( $root, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    my $cref = eval "sub {\n" . p7_syntax__translate($src) . "\n}";
    die "$name : $EVAL_ERROR" if $EVAL_ERROR or ref $cref ne qw| CODE |;
    $code{ $as // $name } = $cref;
}

my $tmp = tempdir( CLEANUP => 1 );
mkdir "$tmp/host-edit" or die;    ## host-edit.init_code makes its var dir ##
my @logs;
my $ntime = 1000;

$code{'base.logs'} = sub {
    my ( $lvl, $fmt, @a ) = @ARG;
    push @logs, sprintf( $fmt, @a );
    return TRUE;
};
$code{'base.log'}             = sub { push @logs, $ARG[1]; return TRUE };
$code{'base.ntime'}           = sub { return ++$ntime };
$code{'base.str.os_err'}      = sub { return "$OS_ERROR" };
$code{'base.prng.chars-anum'} = sub { return 'x' x ( $ARG[0] // 8 ) };
$code{'base.path.resolve_keywords'} = sub {
    my $p = shift // return undef;
    $p =~ s|\[VAR_P7\]|$tmp/host-edit|;
    return $p;
};
$code{'format.json.decode'} = sub {
    require JSON::PP;    ## test only : the legacy record fallback ##
    return eval { JSON::PP::decode_json( $ARG[0] ) };
};
$data{'system'}{'path'}{'zenka-dirs'} = { 'var_P7' => $tmp };
$data{'system'}{'amos-zenka-user'} = getpwuid($EUID);

load_module( 'base.format.inli' . 'ne-nested.encode',
    'format.inline-nested.encode' );
load_module( 'base.format.inli' . 'ne-nested.decode',
    'format.inline-nested.decode' );
load_module($ARG) for qw|
    host-edit.record.name_valid host-edit.record.name_is_host
    host-edit.record.path host-edit.record.encode host-edit.record.decode
    host-edit.record.read host-edit.record.write host-edit.record.default_fields
    host-edit.record.field_names host-edit.record.link_envelope
    link.records.list link.record.cube_port |;

## 1. the record writer ##################################################

my ( $env, $why )
    = $code{'host-edit.record.link_envelope'}
    ->( 'host-b', '-oProxyCommand=x', 42, undef );
ok( !defined $env && $why =~ m|ssh alias|, 'alias with a leading - refused' );
( $env, $why )
    = $code{'host-edit.record.link_envelope'}
    ->( 'Host_B', 'host-b-ssh', 42, undef );
ok( !defined $env && $why =~ m|host name|, 'invalid record name refused' );
( $env, $why )
    = $code{'host-edit.record.link_envelope'}
    ->( 'host-b', 'host-b-ssh', 70000, undef );
ok( !defined $env && $why =~ m|port|, 'cube port out of range refused' );

( $env, $why )
    = $code{'host-edit.record.link_envelope'}
    ->( 'host-b', 'host-b-ssh', 4243, undef );
ok( ref $env eq 'HASH', 'link envelope built' ) or diag $why;
is_deeply( $env->{'fields'}{'transports'},
    ['ssh-w'], 'transports ssh-w only' );
is_deeply( $env->{'fields'}{'roles'},
    [qw| link input |], 'roles link input : one link per pair' );
is( $env->{'fields'}{'addresses'}[0],
    'host-b-ssh:4243', 'address carries the cube port' );

my ( $ok, $err ) = $code{'host-edit.record.write'}->( 'host-b', $env );
ok( $ok, 'record written' ) or diag $err;
my $native = "$tmp/host-edit/hosts/host-b.p7";
ok( -f $native,                             'native .p7 record on disk' );
ok( !-e "$tmp/host-edit/hosts/host-b.json", 'no json written' );
is( ( stat $native )[2] & 07777, 0640, 'record mode 0640' );
open my $rfh, '<', $native or die;
my $text = do { local $RS; <$rfh> };
close $rfh;
like( $text, qr/host-edit\.record/, 'record is inline-nested native text' );
unlike( $text, qr/^\s*\{/, 'record is not json' );

## an update keeps created, other fields and roles ##
my $read = $code{'host-edit.record.read'}->('host-b');
$read->{'fields'}{'link_user'} = 'host-a-link';
push @{ $read->{'fields'}{'roles'} }, 'fetch';
my ($env2)
    = $code{'host-edit.record.link_envelope'}
    ->( 'host-b', 'user@host-b-ssh', undef, $read );
is( $env2->{'created'}, $read->{'created'}, 'created kept on update' );
is( $env2->{'fields'}{'link_user'},
    'host-a-link', 'link_user kept on update' );
is_deeply( $env2->{'fields'}{'roles'},
    [qw| link input fetch |], 'roles kept, link \\ input not doubled' );
is( $env2->{'fields'}{'addresses'}[0],
    'host-b-ssh:42', 'default cube port 42' );

## 2. link.records.list reads native, json only as fallback ################

my $list = $code{'link.records.list'}->('input');
is( scalar @{$list},    1,        'native record listed by role input' );
is( $list->[0]{'name'}, 'host-b', 'record name from the file name' );
is( ( $code{'link.record.cube_port'}->( $list->[0]{'fields'} ) )[1],
    4243, 'cube port read back' );
is_deeply( $list->[0]{'fields'}{'transports'},
    ['ssh-w'], 'list field read back' );
is( $code{'link.records.list'}->('link')->@*,
    1, 'the same record is listed by role link [ external dials it ]' );

sub write_json {
    my ( $name, $roles, $port ) = @ARG;
    open my $fh, '>', "$tmp/host-edit/hosts/$name.json" or die;
    printf {$fh} '{"name":"%s","fields":{"roles":[%s],"addresses":["x:%d"],'
        . '"transports":["tcp"],"link_user":""}}',
        $name, join( ',', map {"\"$_\""} @{$roles} ), $port;
    close $fh;
}
write_json( 'host-b', ['input'], 9 );     ## stale legacy twin ##
write_json( 'host-c', ['input'], 77 );    ## legacy only ##
$list = $code{'link.records.list'}->('input');
my %by = map { $_->{'name'} => $_ } @{$list};
is( scalar @{$list}, 2, 'native + legacy-only record, no duplicate' );
is( ( $code{'link.record.cube_port'}->( $by{'host-b'}{'fields'} ) )[1],
    4243, 'native wins over its json twin' );
is( ( $code{'link.record.cube_port'}->( $by{'host-c'}{'fields'} ) )[1],
    77, 'legacy json still read where no native record exists' );
unlink "$tmp/host-edit/hosts/host-b.json", "$tmp/host-edit/hosts/host-c.json";

## 3. overlay precedence ##################################################

## the zenka.v7 order : cfg keys, then [load_host_config], then modules ##
open my $zfh, '<', "$root/cfg/zenki/input-router/zenka.v7" or die;
my @zlines = <$zfh>;
close $zfh;
my ($i_key)
    = grep { $zlines[$_] =~ m|^input-router\.cfg\.edge\.ba\.layout-rev| }
    0 .. $#zlines;
my ($i_host) = grep { $zlines[$_] =~ m|^\[load_host_config\]| } 0 .. $#zlines;
my ($i_mods) = grep { $zlines[$_] =~ m|^\[load_modules:| } 0 .. $#zlines;
ok( defined $i_host && $i_key < $i_host && $i_host < $i_mods,
    'zenka.v7 : [load_host_config] after the cfg keys, before load_modules'
);

## a 'key = value' merge in file order [ the real loader is the zenka's ] ##
sub apply_cfg {
    my @lines  = @ARG;
    my $joined = join '', @lines;
    $joined =~ s|\\\n\s*| |g;
    foreach my $line ( split m|\n|, $joined ) {
        next if $line !~ m|^(input-router\.cfg\.[\w.-]+)\s*=\s*(.*?)\s*$|;
        my ( $key, $value ) = ( $1, $2 );
        my @path = split m|\.|, $key;
        my $leaf = pop @path;
        my $h    = \%data;
        $h = $h->{$_} //= {} for @path;
        $h->{$leaf} = $value;
    }
}
apply_cfg( @zlines[ 0 .. $i_host ] );
$data{'system'}{'AMOS-user'}                          = 'amos-user';
$data{'input-router'}{'cfg'}{'grant'}{'session-user'} = 'amos-user';
$data{'system'}{'zenka-user'}{'current'}              = 'amos-user';
is( $data{'input-router'}{'cfg'}{'peer-host'},
    'host-b', 'repo placeholder before the overlay' );

my $overlay = <<'EOF';
input-router.cfg.local-host = wsl-host
input-router.cfg.peer-host = laptop-one
input-router.cfg.link-initiator = wsl-host
input-router.cfg.link-user = wsl-link
input-router.cfg.edge.wl.source-host = wsl-host
input-router.cfg.edge.wl.target-host = laptop-one
input-router.cfg.edge.wl.source-interval = 0..1079
input-router.cfg.edge.wl.target-interval = 0..767
input-router.cfg.edge.lw.source-host = laptop-one
input-router.cfg.edge.lw.target-host = wsl-host
input-router.cfg.edge.lw.source-interval = 0..767
input-router.cfg.edge.lw.target-interval = 0..1079
input-router.cfg.edge.lt.source-host = laptop-one
input-router.cfg.edge.lt.target-host = laptop-two
input-router.cfg.edge.lt.source-interval = 0..767
input-router.cfg.edge.lt.target-interval = 0..767
EOF
apply_cfg($overlay);
is( $data{'input-router'}{'cfg'}{'peer-host'},
    'laptop-one', 'overlay overrides peer-host' );
is( $data{'input-router'}{'cfg'}{'take-back'},
    'Scroll_Lock', 'keys the overlay leaves keep the repo value' );

## session.create keeps only the edges of this pair ##
{

    package AMOS7::InputRouter;
    our $last;
    sub new { $last = $_[1]; return bless {}, $_[0] }
}
$data{'input-router'}{'backend'}{'display'} = 1;
$code{'base.prng.chars-anum'} = sub {'e'};
load_module('input-router.session.create');
ok( $code{'input-router.session.create'}->(), 'session created' );
my @edges = sort map {"$_->{source_host}>$_->{target_host}"}
    @{ $AMOS7::InputRouter::last->{'links'} };
is_deeply(
    \@edges,
    [ 'laptop-one>wsl-host', 'wsl-host>laptop-one' ],
    'placeholder ab \ ba and the third-host edge dropped'
);
ok( $AMOS7::InputRouter::last->{'controller'},
    'the initiator controls the pair'
);

## 4. input-router.link.open : ssh-w through the record ##################

( $env, $why )
    = $code{'host-edit.record.link_envelope'}
    ->( 'laptop-one', 'laptop-one-ssh', 4243, undef );
## an older role 'input' only record : input-router keeps its own link ##
$env->{'fields'}{'roles'} = ['input'];
$code{'host-edit.record.write'}->( 'laptop-one', $env );

my ( @ssh, @timers, @io, @sessions, @killed, @retry );
$code{'link.transport.ssh-w.open'} = sub {
    push @ssh, $ARG[0];
    pipe( my $r, my $w ) or die;
    return ( $r, { 'pid' => 4242, 'keep' => $w } );
};
$code{'event.add_io'}
    = sub { push @io, $ARG[0]; return bless {}, 'StubWatcher' };
{

    package StubWatcher;
    sub cancel { $_[0]{'cancelled'} = 1 }
}
$code{'input-router.timer.arm'}
    = sub { push @timers, $ARG[0]{'name'}; return TRUE };
$code{'input-router.timer.cancel'} = sub { return TRUE };
$code{'link.supervisor.kill_transport'}
    = sub { push @killed, $ARG[0]; return TRUE };
$code{'input-router.link.retry_down'}
    = sub { push @retry, $ARG[0]; return TRUE };
$code{'link.session.open'} = sub {
    push @sessions, $ARG[0];
    return { 'mode' => 'true', 'data' => 31 };
};
$code{'base.open'} = sub {
    die 'tcp must not be dialled for an ssh-w record';
};
load_module($ARG) for qw| input-router.link.open input-router.link.session
    input-router.handler.link-banner input-router.handler.link-wait |;

## the record has no link_user : the cfg link-user is used [ was '' ] ##
ok( $code{'input-router.link.open'}->(), 'link open armed a banner wait' );
is( scalar @ssh,     1,            'ssh-w transport opened once' );
is( $ssh[0]{'name'}, 'laptop-one', 'ssh-w gets the peer record' );
is( $data{'input-router'}{'link'}{'state'},
    'connecting', 'state connecting while ssh connects' );
is_deeply( \@timers, ['link-wait'],
    'banner wait bounded by a link-wait timer' );
is( scalar @io, 1, 'io watcher on the ssh stream' );
ok( $code{'input-router.link.open'}->(),
    'second open while pending : no second ssh'
);
is( scalar @ssh, 1, 'still one ssh child' );

$data{'session'}{31} = {};
ok( $code{ 'input-router.han' . 'dler.link-banner' }->(),
    'banner : session opened' );
is( $sessions[0]{'pin_host'}, 'laptop-one', 'pin named after the record' );
is( $sessions[0]{'pin_port'}, 4243,         'pin port = the peer cube port' );
is( $sessions[0]{'as_user'},
    'wsl-link', 'empty record link_user falls back to the cfg' );
is( $data{'input-router'}{'link'}{'state'}, 'up', 'link up' );
is( $data{'input-router'}{'link'}{'transport'}{'pid'},
    4242, 'ssh child kept for retry_down' );

## a banner that never comes : stream dropped, child stopped, retry ##
delete $data{'input-router'}{'link'}{'sid'};
@killed = @retry = ();
$code{'input-router.link.open'}->();
$code{'input-router.handler.link-wait'}->();
ok( !defined $data{'input-router'}{'link'}{'pending'},
    'pending cleared on timeout' );
is( $killed[0]{'pid'}, 4242, 'ssh child stopped on timeout' );
is_deeply( \@retry, ['no-banner'], 'retry rhythm after no banner' );

## 5. pair-check ###########################################################

$code{'base.host.config_dir'}    = sub {"$tmp/etc/host-config"};
$code{'base.get_homedir'}        = sub {"$tmp/home"};
$data{'system'}{'zenka'}{'name'} = 'input-router';
load_module('input-router.cmd.pair-check');

$data{'system'}{'host_config'}{'applied'}     = TRUE;
$data{'input-router'}{'link'}{'state'}        = 'down';
$data{'input-router'}{'link'}{'last-failure'} = 'no-banner';
my $out = $code{'input-router.cmd.pair-check'}->()->{'data'};
like( $out, qr/^overlay : ok/m, 'pair-check : overlay ok' );
like(
    $out,
    qr/^names : ok : local wsl-host - peer laptop-one/m,
    'pair-check : names ok'
);
like(
    $out,
    qr/^initiator : ok : this host starts/m,
    'pair-check : initiator'
);
like(
    $out,
    qr/^edges : ok : out wl - back lw/m,
    'pair-check : edges of the pair'
);
like(
    $out,
    qr/^record : ok : transports ssh-w - ssh laptop-one-ssh - cube port 4243/m,
    'pair-check : record'
);
like( $out, qr/^link-user : ok : wsl-link/m, 'pair-check : link user' );
like(
    $out,
    qr/^vnc : missing : role link absent/m,
    'pair-check : an input only record has no vnc route'
);
like(
    $out,
    qr/^pin : note : laptop-one_4243/m,
    'pair-check : pin taken on first connect'
);
like(
    $out,
    qr/^link : missing : state down - last no-banner/m,
    'pair-check : reachability from the last result'
);
unlike( $out, qr/ ; /, 'no semicolon separators' );

## the passive laptop with the repo placeholders and no overlay ##
my %saved = %{ $data{'input-router'}{'cfg'} };
apply_cfg( @zlines[ 0 .. $i_host ] );
$data{'input-router'}{'cfg'}{'edge'}
    = { map { $_ => $saved{'edge'}{$_} } qw| ab ba | };
$data{'input-router'}{'cfg'}{'local-host'}            = 'host-b';
$data{'input-router'}{'cfg'}{'peer-host'}             = 'host-a';
$data{'input-router'}{'cfg'}{'grant'}{'session-user'} = 'amos-user';
$data{'system'}{'host_config'}{'applied'}             = FALSE;
$out = $code{'input-router.cmd.pair-check'}->()->{'data'};
like(
    $out,
    qr/^overlay : missing : .*input-router\.cfg absent/m,
    'placeholder host : overlay missing'
);
like(
    $out,
    qr/^names : missing : placeholders still set/m,
    'placeholder host : placeholders named'
);
like(
    $out,
    qr/^grant : ok : host-a-to-host-b/m,
    'receiving side checks the grant'
);
like(
    $out,
    qr/^link : wait : waiting for host-a/m,
    'receiving side waits for the initiator'
);
like( $out, qr/^pair host-b - host-a : \d+ missing/, 'summary line first' );

## 6. failure paths ########################################################

## back to the initiator cfg of section 3 ##
$data{'input-router'}{'cfg'} = {%saved};

## a handshake that dies : no die up the stack, retry, child stopped ##
@killed = @retry = ();
delete $data{'input-router'}{'link'}{'sid'};
$code{'link.session.open'} = sub { die "eof on banner read\n" };
$code{'input-router.link.open'}->();
my $r = eval { $code{'input-router.handler.link-banner'}->() };
ok( !$EVAL_ERROR, 'a dying handshake does not die out of the handler' )
    or diag $EVAL_ERROR;
ok( !$r, 'banner handler returns false' );
is_deeply( \@retry, ['handshake-died'],
    'retry rhythm after a died handshake' );
is( $killed[0]{'pid'}, 4242, 'ssh child stopped after a died handshake' );
is( $data{'input-router'}{'link'}{'last-detail'},
    'eof on banner read',
    'detail kept for pair-check'
);

## the real ssh-w open with an ssh that exits 255, the real kill \ reap ##
my $fake_ssh = "$tmp/fake-ssh";
open my $sfh, '>', $fake_ssh or die;
print {$sfh} "#!/bin/sh\nexit 255\n";
close $sfh;
chmod 0755, $fake_ssh;
$data{'link'}{'cfg'}{'ssh_bin'} = $fake_ssh;
load_module($ARG)
    for qw| link.transport.ssh-w.open link.supervisor.kill_transport |;
@retry = ();
$code{'link.session.open'} = sub {
    return {
        'mode'  => 'false',
        'data'  => 'eof before the banner',
        'class' => 'transport'
    };
};
$code{'input-router.link.open'}->();
my $child = $data{'input-router'}{'link'}{'pending'}{'info'}{'pid'};
ok( $child && $child != 4242, 'a real ssh child forked' );
sleep 1;    ## the fake ssh exits at once : the stream reads eof ##
$code{'input-router.handler.link-banner'}->();
is_deeply( \@retry, ['authentication-failed'],
    'failed session : retry rhythm' );
ok( !kill( 0, $child ), 'the ssh child is reaped, no zombie left' );

## the real retry_down : input released before the transport is stopped ##
my @order;
{

    package StubSession;
    sub link_loss { push @order, 'link_loss' }
}
$data{'input-router'}{'session'} = bless {}, 'StubSession';
$code{'link.supervisor.kill_transport'}
    = sub { push @order, 'kill'; return TRUE };
$code{'input-router.timer.cancel'}
    = sub { push @order, 'cancel'; return TRUE };
$code{'input-router.timer.arm'} = sub { push @order, 'arm'; return TRUE };
$code{'base.session.shutdown'}  = sub { push @order, 'shutdown' };
load_module('input-router.link.retry_down');
$data{'input-router'}{'link'}{'transport'} = { 'pid' => 1 };
$data{'input-router'}{'link'}{'state'}     = 'up';
$code{'input-router.link.retry_down'}->( 'session-closed', FALSE );
my %at = map { $order[$_] => $_ } reverse 0 .. $#order;
ok( $at{'link_loss'} < $at{'kill'} && $at{'cancel'} < $at{'kill'},
    'retry_down : link_loss and timer cancel before the transport kill'
) or diag "@order";
ok( !defined $data{'input-router'}{'link'}{'transport'},
    'transport cleared' );
is( $data{'input-router'}{'link'}{'last-failure'},
    'session-closed', 'last failure kept' );

done_testing();

#,,,.,.,.,,,,,...,,..,.,.,,.,,..,,,,.,...,,..,..,,...,..,,,..,,,.,..,,,..,..,,
#43NDE3GJJ7RTWYXWHGQRUCAVFQAFTUPAJ62SGQ5WMZWRBHYHO57DAE4YZQDRAXVPWHL2DV5EITG7M
#\\\|67FESEBDGQRYUQQZCFNVU35644IGSE3VFO6U5B6YWNUNJDQ5E7W \ / AMOS7 \ YOURUM ::
#\[7]MC7RDGX3NALLWEQ2TXD7V5HMH4T4RAOKLRT5QV6SX26ZZPUEQODI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
