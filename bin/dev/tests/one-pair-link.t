#!/usr/bin/env perl

## brief 114 : one link per host pair -- the access masks of the tracked   ##
## cfg through the real mask compiler, one 'link input' record serving     ##
## input-router and vnc-adapter over external.<peer>, routed replies and a ##
## refused route [ stubs : no zenka, no ssh, no network ]                  ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;
use Test::More;
use List::Util qw| uniq |;

sub encode_b32r { return unpack( qw| H* |, $ARG[0] // q|| ) }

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

sub slurp {
    my $path = catfile( $root, @ARG );
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    local $RS = undef;
    return scalar <$fh>;
}

sub load_module {
    my ( $name, $as ) = @ARG;
    my $cref
        = eval "sub {\n"
        . p7_syntax__translate( slurp( 'src', $name ) ) . "\n}";
    die "$name : $EVAL_ERROR" if $EVAL_ERROR or ref $cref ne qw| CODE |;
    $code{ $as // $name } = $cref;
}

## 1. access masks : the tracked cfg through the real compiler ############

load_module($ARG) for qw| base.parser.access_conf base.has_access |;
$code{'base.log'}                     = $code{'base.logs'} = sub {TRUE};
$code{'base.cfg_bool'}                = sub { $ARG[0] ? TRUE : FALSE };
$code{'base.code.exists'}             = sub {FALSE};
$code{'base.access.special-user-map'} = sub { $ARG[0] };
$code{'base.eval.comp_regex'}         = sub {qr{$ARG[0]}};
$code{'base.reverse-sort'}            = sub {
    my @list = ref $ARG[0] eq qw| HASH | ? keys $ARG[0]->%* : @ARG;
    return reverse sort @list;
};
$data{'regex'}{'base'}{'usr_str'}               = qr{[\w\-.<>]};
$data{'regex'}{'base'}{'cmdrp'}                 = qr{[\w\-.]};
$data{'system'}{'access'}{'wildcards'}{'allow'} = TRUE;

sub masks_from {
    my $config = shift;
    $config =~ s|\s*\\\n\s*| |g;
    $data{'access'} = {};
    foreach my $line ( split m|\n|, $config ) {
        next if $line !~ m|^\s*access\.cmd\.usr\.(\S+)\s*=\s*(.+)$|;
        my ( $user, $mask ) = ( $1, $2 );
        $mask =~ s|\s*#.*$||;
        $data{'access'}{'cmd'}{'usr'}{$user} = $mask;
    }
    $code{'base.parser.access_conf'}->();
}
my $may = sub { $code{'base.has_access'}->(@ARG) ? TRUE : FALSE };

## local cube : the callers on the initiator ##
masks_from( slurp(qw| cfg zenki cube access.zenki |) );
ok( $may->( 'input-router', "external.host-b.input-router.frame" ),
    'cube : input-router may route a frame over the external link'
);
ok( $may->( 'vnc-adapter', "external.host-b.vnc-adapter.$ARG" ),
    "cube : vnc-adapter may route $ARG over the external link"
) for qw| share share-secret stop status |;
ok( !$may->( 'input-router', 'external.host-b.v7-zenki.restart' ),
    'cube : input-router may not route anything else'
);
ok( !$may->( 'vnc-adapter', 'external.host-b.v7-zenki.restart' ),
    'cube : vnc-adapter may not route anything else'
);
ok( !$may->( 'vnc-adapter', 'external.host-b.input-router.frame' ),
    'cube : vnc-adapter may not send input frames' );

## external : what may be forwarded over a link [ user cube ] ##
masks_from( slurp(qw| cfg zenki external zenka.v7 |) );
ok( $may->( 'cube', 'host-b.input-router.frame' ),
    'external : a frame is forwarded over the link'
);
ok( $may->( 'cube', "host-b.vnc-adapter.$ARG" ),
    "external : vnc-adapter.$ARG is forwarded over the link" )
    for qw| share share-secret stop status |;
ok( !$may->( 'cube', 'host-b.v7-zenki.restart' ),
    'external : other commands are not forwarded'
);
ok( $may->( 'cube', 'host-b.site-yaml.import' ),
    'external : the existing site-yaml grant still holds'
);

## the peer cube : the one narrow grant the pairing doc names ##
my ($grant)
    = slurp(qw| data md design INPUT-ROUTER-PAIRING.md |)
    =~ m|^\s*(access\.cmd\.usr\.wsl-link = .+)$|m;
ok( defined $grant, 'pairing doc names the one grant line' );
masks_from( $grant // '' );
ok( $may->( 'wsl-link', $ARG ), "peer cube : the link label may $ARG" )
    for qw| link-upgrade input-router.frame vnc-adapter.share
    vnc-adapter.share-secret vnc-adapter.stop vnc-adapter.status |;
ok( !$may->( 'wsl-link', 'v7-zenki.restart' ),
    'peer cube : nothing beyond the grant'
);
unlike( $grant // '', qr/\*/, 'the grant has no wildcard' );

## the link heartbeat : a bare 'heart' to the peer cube, for the label with ##
## only the narrow grant [ the global access.cmd.usr.* set ]                ##
masks_from(
    slurp(qw| cfg zenki cube access.zenki |) . "\n" . ( $grant // '' ) );
ok( $may->( 'wsl-link', 'heart' ), 'peer cube : the link heartbeat passes' );
ok( $may->( 'wsl-link', 'input-router.frame' ),
    'peer cube : the grant beside the global set'
);

## 2. one record, both users ##############################################

my $tmp = tempdir( CLEANUP => 1 );
mkdir "$tmp/host-edit" or die;
my ( @logs, @ssh, @route, @local, @timers, @shutdown, @killed, @fence );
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
    link.records.list link.record.cube_port vnc-adapter.connect.route
    input-router.link.open input-router.link.send input-router.handler.reply
    input-router.link.retry_down input-router.handler.route-probe
    input-router.handler.route-wait |;

my ( $env, $why )
    = $code{'host-edit.record.link_envelope'}
    ->( 'host-b', 'host-b-ssh', 42, undef, 'BAD LABEL' );
ok( !defined $env && $why =~ m|link user|, 'invalid link user refused' );
( $env, $why )
    = $code{'host-edit.record.link_envelope'}
    ->( 'host-b', 'host-b-ssh', 42, undef, 'host-a-link' );
ok( ref $env eq 'HASH', 'pair record built' ) or diag $why;
is( $env->{'fields'}{'link_user'},
    'host-a-link', 'link_user written for the external link' );
my ( $written, $error ) = $code{'host-edit.record.write'}->( 'host-b', $env );
ok( $written, 'pair record written' ) or diag $error;
my $read = $code{'host-edit.record.read'}->('host-b');
my ($env2)
    = $code{'host-edit.record.link_envelope'}
    ->( 'host-b', 'host-b-ssh', 42, $read );
is( $env2->{'fields'}{'link_user'},
    'host-a-link', 'a re-run without link user keeps it' );

my ($by_link)
    = grep { $ARG->{'name'} eq 'host-b' }
    @{ $code{'link.records.list'}->('link') };
my ($by_input)
    = grep { $ARG->{'name'} eq 'host-b' }
    @{ $code{'link.records.list'}->('input') };
ok( $by_link,  'the external supervisor lists the record [ role link ]' );
ok( $by_input, 'input-router lists the same record [ role input ]' );

## input-router on the initiator ##
$data{'input-router'}{'cfg'} = {
    'local-host'     => 'host-a',
    'peer-host'      => 'host-b',
    'link-initiator' => 'host-a',
    'link-user'      => 'host-a-link',
};
$code{'link.transport.ssh-w.open'} = sub { push @ssh, $ARG[0]; return };
$code{'base.open'} = sub { die 'no tcp dial for a routed pair' };
$code{'input-router.timer.arm'}
    = sub { push @timers, $ARG[0]{'name'}; return TRUE };
$code{'input-router.timer.cancel'} = sub { return TRUE };
$code{'base.session.shutdown'}     = sub { push @shutdown, $ARG[0]; TRUE };
$code{'link.supervisor.kill_transport'}
    = sub { push @killed, $ARG[0]; TRUE };
$code{'protocol-7.route-send'} = sub { push @route, $ARG[0]; TRUE };
$code{'protocol-7.command.send.local'}
    = sub { push @local, $ARG[0]; TRUE };
my @published;
$code{'input-router.desktop.publish'} = sub {
    push @published, join( ' ', grep { !ref } @ARG );
    TRUE;
};

ok( $code{'input-router.link.open'}->(), 'link open : probing the route' );
is( scalar @ssh, 0, 'no ssh opened by input-router' );
is( $data{'input-router'}{'link'}{'state'},
    'connecting', 'state connecting until the probe answers' );
is( $data{'input-router'}{'link'}{'route'},
    'external.host-b', 'route over the external link of the pair' );
is( scalar @route, 1, 'one probe sent' );
is( $route[0]{'command'},
    'external.host-b.input-router.frame',
    'probe over the frame command [ no extra grant ]'
);
ok( !defined $route[0]{'call_args'}{'param'}{'seq'},
    'probe has no seq : the peer refuses it before any state change' );
is( $route[0]{'reply'}{'handler'},
    'input-router.handler.route-probe',
    'probe has its own reply handler'
);
is_deeply( \@timers, ['route-wait'], 'probe wait bounded by a timer' );
ok( !$code{'input-router.link.send'}->( { 'seq' => 1 } ),
    'no frame while the route is unproven' );
is( scalar @route, 1, 'nothing sent while probing' );
ok( $code{'input-router.link.open'}->(), 'a second open while probing' );
is( scalar @route, 1, 'no second probe' );

## the peer input-router answers the probe [ refused invalid-frame ] ##
@fence = ();
ok( $code{'input-router.handler.route-probe'}->(
        {   'sid'       => 1,
            'cmd'       => 'TRUE',
            'call_args' => {
                      'args' => 'status=refused epoch=probe '
                    . 'reason=invalid-frame'
            }
        }
    ),
    'probe answered'
);
is( $data{'input-router'}{'link'}{'state'}, 'routed', 'state routed' );
ok( !defined $data{'input-router'}{'link'}{'last-detail'},
    'the probe refusal itself is no detail' );
is( scalar @fence, 0, 'a probe reply never fences' );
ok( $code{'input-router.link.open'}->(), 'a second open stays routed' );
is( scalar @ssh, 0, 'still no ssh' );
@route = ();

## vnc-adapter on the same host ##
is( $code{'vnc-adapter.connect.route'}->('host-b'),
    'external.host-b.vnc-adapter',
    'vnc-adapter routes over the same external link'
);
$data{'vnc-adapter'}{'cfg'}{'route'}{'host-b-ssh'}
    = 'external.host-b.vnc-adapter';
is( $code{'vnc-adapter.connect.route'}->('host-b-ssh'),
    'external.host-b.vnc-adapter',
    'an ssh alias maps to the record name by cfg' );

## a frame over the routed link ##
ok( $code{'input-router.link.send'}
        ->( { 'kind' => 'move', 'epoch' => 3, 'seq' => 7, 'x' => 13 } ),
    'frame sent'
);
is( scalar @route, 1, 'frame went through route-send' );
is( scalar @local, 0, 'no link session send' );
is( $route[0]{'command'},
    'external.host-b.input-router.frame',
    'frame command routed over external.<peer>'
);
is( $route[0]{'call_args'}{'param'}{'x'}, '13', 'frame params kept' );
is( $route[0]{'reply'}{'handler'},
    'input-router.handler.reply', 'reply handler set' );

## routed replies arrive on the cube session ##
{

    package StubSession;
    sub source_reply { return 5 }
    sub fence        { push @fence, $_[1] }
    sub link_loss    { push @fence, 'link_loss' }
}
$data{'input-router'}{'session'} = bless {}, 'StubSession';
$data{'session'}{1}              = { 'user' => 'cube' };
ok( $code{'input-router.handler.reply'}->(
        {   'sid'       => 1,
            'cmd'       => 'TRUE',
            'call_args' => { 'args' => 'status=active seq=7' }
        }
    ),
    'a routed reply on the cube session is accepted'
);

## the remote input-router refuses : fence, the link stays routed ##
@fence = ();
$code{'input-router.handler.reply'}->(
    {   'sid'       => 1,
        'cmd'       => 'FALSE',
        'call_args' => { 'args' => 'status=refused reason=no-grant' }
    }
);
is_deeply( \@fence, ['control-reply-refused'], 'remote refusal fences' );
is( $data{'input-router'}{'link'}{'state'},
    'routed', 'a remote refusal keeps the route' );

## the route refuses [ external link down ] : fence, down, retry ##
@fence = @timers = ();
$code{'input-router.handler.reply'}->(
    {   'sid'       => 1,
        'cmd'       => 'FALSE',
        'call_args' => { 'args' => 'client not present' }
    }
);
is( $fence[0], 'control-reply-refused', 'route refusal fences' );
ok( grep( { $ARG eq 'link_loss' } @fence ), 'input released on link loss' );
is( $data{'input-router'}{'link'}{'state'}, 'down', 'state down' );
is( $data{'input-router'}{'link'}{'last-failure'},
    'route-refused', 'failure named' );
is( $data{'input-router'}{'link'}{'last-detail'},
    'client not present',
    'detail kept for pair-check'
);
ok( !defined $data{'input-router'}{'link'}{'mode'}, 'routed mode cleared' );
is( scalar @shutdown, 0, 'the cube session is never shut down' );
ok( exists $data{'session'}{1}, 'cube session still there' );
is_deeply( \@timers, ['link-retry'], 'retry rhythm armed' );
ok( !$code{'input-router.link.send'}->( { 'seq' => 8 } ),
    'no send while down' );

is( scalar( grep {m{control link-down}} @published ),
    1, 'link-down published once for a routed link' );

## the retry probes again : no reply in time -> down, retry ##
@route = @timers = @published = ();
ok( $code{'input-router.link.open'}->(), 'retry : probing again' );
is( $data{'input-router'}{'link'}{'state'}, 'connecting', 'connecting' );
is( scalar @route,                          1,            'a new probe' );
$code{'input-router.handler.route-wait'}->();
is( $data{'input-router'}{'link'}{'state'}, 'down', 'no probe reply : down' );
is( $data{'input-router'}{'link'}{'last-failure'},
    'no-route-reply', 'failure named' );
is( scalar @published, 0, 'no link-down record : it was never up' );
ok( grep( { $ARG eq 'link-retry' } @timers ), 'retry rhythm armed' );
ok( !$code{'input-router.handler.route-probe'}->(
        { 'cmd' => 'TRUE', 'call_args' => { 'args' => 'status=refused' } }
    ),
    'a late probe reply after the wait is ignored'
);
is( $data{'input-router'}{'link'}{'state'}, 'down', 'still down' );

## the external link refuses the probe : down, detail kept ##
@route = ();
$code{'input-router.link.open'}->();
$code{'input-router.handler.route-probe'}->(
    { 'cmd' => 'FALSE', 'call_args' => { 'args' => 'client not present' } } );
is( $data{'input-router'}{'link'}{'last-failure'},
    'route-refused', 'refused probe : route-refused' );
is( $data{'input-router'}{'link'}{'last-detail'},
    'client not present',
    'refused probe : detail kept'
);

## a probe answered with no-grant : routed, the reason kept ##
$code{'input-router.link.open'}->();
$code{'input-router.handler.route-probe'}->(
    {   'cmd'       => 'FALSE',
        'call_args' => { 'args' => 'status=refused reason=no-grant' }
    }
);
is( $data{'input-router'}{'link'}{'state'}, 'routed', 'path proven' );
is( $data{'input-router'}{'link'}{'last-detail'},
    'peer answered no-grant',
    'the peer refusal is shown'
);
is( scalar @ssh, 0, 'never an ssh of its own' );

## pair-check on a shared record ##
$code{'base.host.config_dir'}    = sub {"$tmp/etc"};
$code{'base.get_homedir'}        = sub {"$tmp/home"};
$data{'system'}{'zenka'}{'name'} = 'input-router';
load_module('input-router.cmd.pair-check');
my $out = $code{'input-router.cmd.pair-check'}->()->{'data'};
like( $out, qr/^record : ok : .* - roles link input/m,
    'check : roles shown' );
like(
    $out,
    qr/^vnc : ok : external\.host-b\.vnc-adapter/m,
    'check : vnc over the same link once routed'
);
like(
    $out,
    qr/^link : ok : routed over external\.host-b/m,
    'check : link routed'
);
like(
    $out,
    qr/^pin : note : .*external zenka/m,
    'check : the pin is the external zenka\'s'
);
like(
    $out,
    qr/^link-user : missing : placeholder host-a-link/m,
    'check : the record link user is read [ a repo placeholder here ]'
);
$data{'input-router'}{'link'}{'state'} = 'connecting';
$out = $code{'input-router.cmd.pair-check'}->()->{'data'};
like(
    $out,
    qr/^vnc : missing : external\.host-b not answering/m,
    'check : no vnc ok while the route is unproven'
);
like(
    $out,
    qr/^link : missing : state connecting/m,
    'check : link connecting'
);
unlike(
    $out,
    qr/p7-host-edit| ; /,
    'check : no stale command, no semicolons'
);

unlike( join( "\n", @logs ), qr/ ; /, 'no semicolon separators in logs' );

done_testing();

#,,..,,,,,.,,,.,,,,.,,...,.,,,,,,,...,,,,,.,,,..,,...,...,,..,,,,,.,,,,,.,.,,,
#7BO5PFBB6G3TTCSPK7J43A6UDUNAC37GDPGN3XCYTWXTQKUKWRCKBTLLOJZRMFLJD4Y77ZWG2WTPI
#\\\|G4DZFZCM4ACWN4LS2TAWHDRE5O72W27KLX4AGIY5SAUD7YNISNN \ / AMOS7 \ YOURUM ::
#\[7]VHZNLLRM2J5K5P2G6DO7SIBXDTT5IJPXKI2WXGVO4UEPOHQQXQCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
