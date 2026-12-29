#!/usr/bin/env perl

## vnc-adapter viewer side : share secret bound to the starting session, ##
## wiped after use, never logged \ argv clean \ cleanup on viewer exit   ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;
use Fcntl                 ();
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
    my $name = shift;
    my $path = catfile( $root, 'src', $name );
    open my $fh, qw| < |, $path or die "$path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    my $cref = eval "sub {\n" . p7_syntax__translate($src) . "\n}";
    die "$name : $EVAL_ERROR" if $EVAL_ERROR or ref $cref ne qw| CODE |;
    $code{$name} = $cref;
}

load_module("vnc-adapter.$ARG") foreach qw|
    args caller cmd.share cmd.share-secret cmd.connect cmd.disconnect cmd.status
    share.stop secret.arm secret.wipe handler.secret_window
    connect.args connect.viewer connect.passwd_file connect.route
    connect.listening connect.timer connect.start_viewer connect.close
    handler.connect_shared handler.connect_secret handler.tunnel_ready
    handler.passwd_unlink handler.viewer_gone handler.tunnel_gone
    connect.ask_secret handler.secret_retry handler.keepalive
    |;

{

    package P7TestTimer;
    sub new    { return bless { 'active' => 1 }, shift }
    sub cancel { $_[0]->{'active'} = 0 }
}
{

    package AMOS7::InputRouter::X11;
    sub p7ir_marker { return 1 }
}

my $tmp = tempdir( CLEANUP => 1 );
my ( @timers, @logs, @sent, @started, @stopped );
$code{'event.add_timer'} = sub {
    my $t = P7TestTimer->new;
    push @timers, { 'args' => shift, 'timer' => $t };
    return $t;
};
$code{'base.interval.next'} = sub { return 0.13 };
$code{'base.log'}           = sub { push @logs, join ' ', @ARG; return TRUE };
$code{'base.logs'}          = sub {
    my ( $level, $fmt, @a ) = @ARG;
    push @logs, sprintf $fmt, @a;
    return TRUE;
};
$code{'base.reply.mode_text'} = sub {
    my $c = shift;
    return ( lc( $c->{'mode'} // '' ), $c->{'data'} // '' );
};
$code{'base.prng.chars-anum'} = sub {
    my $n = shift;
    return join '',
        map { ( 'A' .. 'Z', 'a' .. 'z', 0 .. 9 )[ rand 62 ] } 1 .. $n;
};
$code{'file.zenka_dir.run_path'}   = sub { return $tmp };
$code{'vnc-adapter.backend.open'}  = sub { return TRUE };
$code{'vnc-adapter.backend.close'} = sub { return TRUE };
$code{'vnc-adapter.timer.arm'}     = sub { return TRUE };
$code{'vnc-adapter.timer.cancel'}  = sub { return TRUE };
$code{'stream_child.start'}        = sub {
    my $in     = shift;
    my $handle = { 'cmd' => $in->{'cmd'}, 'in' => $in };
    push @started, $handle;
    return { 'ok' => TRUE, 'handle' => $handle };
};
$code{'stream_child.stop'} = sub { push @stopped, shift; return TRUE };
my $route_reply = sub { return TRUE };
$code{'protocol-7.route-send'} = sub {
    my $msg = shift;
    push @sent, $msg;
    return $route_reply->($msg);
};

## --- sharing host : the secret stays in memory, bound to the session --- ##
## every routed caller arrives on the one cube session C : the cube writes ##
## its CALLER field [ cube_caller ], the args never name the caller        ##
$data{'session'}{'C'}{'user'}         = 'cube';
$data{'vnc-adapter'}{'cfg'}{'port'}   = 5900;
$data{'vnc-adapter'}{'cfg'}{'x11vnc'} = 'x11vnc';
my $x11vnc_listening = TRUE;
$code{'vnc-adapter.connect.listening'} = sub { return $x11vnc_listening };
$code{'base.buffer.erase_secure'}      = sub {
    my $ref = shift;
    my $len = length $ref->$*;
    substr( $ref->$*, 0, $len, "\0" x $len );
    $ref->$* = '';
    return $len;
};

sub via_cube {
    my ( $who, $csid, $args ) = @ARG;
    return {
        'session_id'  => 'C',
        'args'        => $args,
        'cube_caller' => {
            'cmd_id' => 1,
            'sid'    => $csid,
            'kind'   => 'zenka',
            'name'   => $who
        },
    };
}
local $call = via_cube( 'host-b-link', 7, ':13 view-only' );
my $r = $code{'vnc-adapter.cmd.share'}->();
is( $r->{'mode'}, 'true', 'share starts' );
my $share  = $data{'vnc-adapter'}{'share'};
my $secret = $share->{'secret'}{'value'};
like( $secret, qr{^[A-Za-z0-9]{32}$}, 'password kept in zenka memory' );
unlike( $r->{'data'}, qr{\Q$secret\E}, 'share reply has no password' );
my ($pass_file) = $r->{'data'} =~ m{password-file=(\S+)};
is( ( stat $pass_file )[2] & 07777, 0600, 'x11vnc password file is 0600' );
ok( !grep( { $_ eq $secret } @{ $started[0]{'cmd'} } ),
    'x11vnc argv has no password' );
ok( scalar( grep { $_->{'args'}{'handler'} =~ m{secret_window} } @timers ),
    'secret window timer armed' );

is( $share->{'peer'}, 'host-b-link',
    'share peer is the alias origin, not cube' );
local $call = via_cube( 'host-c-link', 9, '' );
$r = $code{'vnc-adapter.cmd.share-secret'}->();
is( $r->{'mode'}, 'false', 'other origin over the same cube link refused' );
local $call = via_cube( 'host-b-link', 8, '' );
$r = $code{'vnc-adapter.cmd.share-secret'}->();
is( $r->{'mode'}, 'false', 'same origin on another cube session refused' );
local $call = {
    'session_id' => 'C',
    'args'       => 'host-b-link kind:zenka sid:7'
};
$r = $code{'vnc-adapter.cmd.share-secret'}->();
is( $r->{'mode'}, 'false', 'a cube call without the caller field refused' );
local $call = via_cube( 'host-c-link', 9, 'host-b-link kind:zenka sid:7' );
$r = $code{'vnc-adapter.cmd.share-secret'}->();
is( $r->{'mode'}, 'false', 'a full forged prefix in the args refused' );
local $call = via_cube( 'host-b-link', 7, '' );
$x11vnc_listening = FALSE;
$r                = $code{'vnc-adapter.cmd.share-secret'}->();
is( $r->{'data'}, 'share not ready', 'x11vnc not listening : not ready' );
ok( exists $share->{'secret'}, 'not ready keeps the secret' );
$x11vnc_listening = TRUE;
$r                = $code{'vnc-adapter.cmd.share-secret'}->();
is( $r->{'mode'}, 'true',  'starting session gets the secret' );
is( $r->{'data'}, $secret, 'secret is the share password' );
ok( !exists $share->{'secret'}, 'secret wiped after the hand-out' );
$r = $code{'vnc-adapter.cmd.share-secret'}->();
is( $r->{'mode'}, 'false', 'second fetch refused' );

## window expiry wipes an untaken secret ##
$share->{'secret'} = { 'value' => 'X' x 32, 'sid' => 'S1', 'peer' => 'p' };
my $held = $share->{'secret'};
$code{'vnc-adapter.handler.secret_window'}->();
ok( !exists $share->{'secret'}, 'window close wipes the secret' );
unlike( $held->{'value'} // '', qr{X}, 'held value overwritten' );

## stop wipes it too ##
$share->{'secret'} = { 'value' => 'Y' x 32, 'sid' => 'S1', 'peer' => 'p' };
$code{'vnc-adapter.share.stop'}->('test');
ok( !defined $data{'vnc-adapter'}{'share'},    'share stopped' );
ok( !grep( {m{\Q$secret\E|YYYY|XXXX}} @logs ), 'no secret in any log line' );
unlink $pass_file;

## --- argument builders --- ##
my $ssh = $code{'vnc-adapter.connect.args'}->(
    {   'kind'        => 'ssh',
        'alias'       => 'host-a',
        'local_port'  => 40001,
        'remote_port' => 5900
    }
);
is_deeply(
    $ssh,
    [   qw| ssh -N -o BatchMode=yes -o ExitOnForwardFailure=yes -L |,
        '127.0.0.1:40001:127.0.0.1:5900',
        '--', 'host-a'
    ],
    'ssh forward argv'
);

foreach my $bad ( 'host.a.example', '-oProxyCommand=x', 'a b', '' ) {
    ok( !defined $code{'vnc-adapter.connect.args'}->(
            {   'kind'        => 'ssh',
                'alias'       => $bad,
                'local_port'  => 40001,
                'remote_port' => 5900
            }
        ),
        "alias '$bad' refused"
    );
}
my $view = $code{'vnc-adapter.connect.args'}->(
    {   'kind'        => 'viewer',
        'viewer'      => '/usr/bin/xtigervncviewer',
        'local_port'  => 40001,
        'passwd_file' => "$tmp/v.pass",
        'view_only'   => TRUE,
    }
);
is_deeply(
    $view,
    [   '/usr/bin/xtigervncviewer', '-passwd',
        "$tmp/v.pass",              '-ViewOnly',
        '127.0.0.1::40001'
    ],
    'viewer argv : file path only'
);
ok( !defined $code{'vnc-adapter.connect.args'}->(
        {   'kind'        => 'viewer',
            'viewer'      => 'gvncviewer',
            'flavour'     => 'gvnc',
            'local_port'  => 40001,
            'passwd_file' => "$tmp/v.pass"
        }
    ),
    'gvncviewer refused [ no password file option ]'
);

## --- vncpasswd -f gets the password on stdin, never in argv --- ##
my $argv_log = "$tmp/vncpasswd.argv";
my $fake     = "$tmp/fake-vncpasswd";
open my $ffh, '>', $fake or die;
print {$ffh} <<"PL";
#!$EXECUTABLE_NAME
open my \$a, '>', '$argv_log'; print {\$a} join( ' ', \@ARGV ); close \$a;
my \$in = <STDIN>; chomp \$in; print substr( reverse(\$in) . 'zzzzzzzz', 0, 8 );
PL
close $ffh;
chmod 0700, $fake;
$data{'vnc-adapter'}{'cfg'}{'vncpasswd'} = $fake;
my $pw = 'Q' x 20 . 'abc';
my $pf = $code{'vnc-adapter.connect.passwd_file'}->( $pw, $tmp );
ok( defined $pf && -f $pf, 'viewer password file made' );
is( ( stat $pf )[2] & 07777, 0600, 'viewer password file is 0600' );
open my $afh, '<', $argv_log or die;
my $argv = <$afh> // '';
close $afh;
is( $argv, '-f', 'vncpasswd argv is only -f' );
unlink $pf;

## --- listening probe reads the kernel table, no connect --- ##
my $table = "$tmp/tcp";
open my $tfh, '>', $table or die;
print {$tfh} "  sl  local_address rem_address   st\n";
printf {$tfh} "   0: 0100007F:%04X 00000000:0000 0A\n", 40001;
close $tfh;
my $stub_listening = $code{'vnc-adapter.connect.listening'};
load_module('vnc-adapter.connect.listening');
ok( $code{'vnc-adapter.connect.listening'}->( 40001, $table ),
    'listening forward seen' );
ok( !$code{'vnc-adapter.connect.listening'}->( 40002, $table ),
    'absent port not seen' );
$code{'vnc-adapter.connect.listening'} = $stub_listening;

## --- full connect flow with a stub remote, then viewer exit --- ##
$data{'x11'}{'display'} = ':0';
my %holds;
$code{'base.zenki.pause_ondemand_timeout'} = sub { $holds{ shift() } = 1 };
$code{ 'base.zenki.resume' . '_ondemand_timeout' }
    = sub { delete $holds{ shift() } };
@sent = @started = @stopped = @timers = @logs = ();
$data{'vnc-adapter'}{'cfg'}{'viewer'} = $fake;    ## any executable path ##
my $remote_secret = 'R' x 32;
my $not_ready     = 2;
my @replies;
$route_reply = sub {
    my $msg = shift;
    if ( $msg->{'command'} eq 'external.host-a.vnc-adapter.share' ) {
        push @replies,
            [ $msg, 'true', 'display=:13 host=127.0.0.1 port=5900' ];
    } elsif (
        $msg->{'command'} eq 'external.host-a.vnc-' . 'adapter.share-secret' )
    {
        $not_ready-- > 0
            ? push @replies, [ $msg, 'false', 'share not ready' ]
            : push @replies, [ $msg, 'true', $remote_secret ];
    }
    return TRUE;
};
my $deliver = sub {
    while ( my $r = shift @replies ) {
        my ( $msg, $mode, $text ) = @{$r};
        $code{ $msg->{'reply'}{'handler'} }->(
            {   'mode'   => $mode,
                'data'   => $text,
                'params' => $msg->{'reply'}{'params'}
            }
        );
    }
};
local $call = { 'args' => 'host-a :13 view-only', 'session_id' => 'L' };
$r = $code{'vnc-adapter.cmd.connect'}->();
is( $r->{'mode'}, 'true', 'connect requested' );
$deliver->();
my $conn    = $data{'vnc-adapter'}{'connect'};
my $retry_n = 0;
while ( $conn->{'state'} eq 'secret' and $retry_n++ < 5 ) {
    my ($t) = grep {
        $_->{'args'}{'handler'} =~ m{secret_retry} and $_->{'timer'}{'active'}
    } @timers;
    last if not $t;
    $t->{'timer'}->cancel;
    $code{ $t->{'args'}{'handler'} }->();
    $deliver->();
}
is( $conn->{'state'}, 'tunnel', 'forward started after not-ready retries' );
my ($ask) = grep { $_->{'command'} =~ m{share-secret$} } @sent;
ok( $ask->{'reply'}{'params'}{'secret'},
    'share-secret route carries the secret flag'
);
my $ssh_h = $started[0];
is( $ssh_h->{'cmd'}[0], 'ssh', 'first child is ssh' );
my ($ready) = grep { $_->{'args'}{'handler'} =~ m{tunnel_ready} } @timers;
$code{ $ready->{'args'}{'handler'} }->();
is( $conn->{'state'}, 'viewing', 'viewer started' );
is( $started[1]{'in'}{'env'}{'DISPLAY'},
    ':0', 'viewer on the caller display' );
ok( $holds{'vnc-viewer'}, 'on-demand idle paused while viewing' );
ok( scalar( grep { $_->{'args'}{'handler'} =~ m{keepalive} } @timers ),
    'remote keepalive armed' );
my $viewer_h = $started[1];
my $vpf      = $conn->{'passwd_file'};
ok( -f $vpf, 'viewer password file present while it connects' );

foreach my $h ( $ssh_h, $viewer_h ) {
    ok( !grep( {m{\Q$remote_secret\E}} @{ $h->{'cmd'} } ),
        "$h->{'cmd'}[0] argv has no password" );
}
ok( !grep( {m{\Q$remote_secret\E}} @logs ), 'no secret in viewer logs' );
$code{'vnc-adapter.handler.viewer_gone'}->( 'exit', $viewer_h );
ok( !defined $data{'vnc-adapter'}{'connect'},
    'connection closed on viewer exit'
);
ok( scalar( grep { $_ == $ssh_h } @stopped ), 'ssh forward stopped' );
ok( !-e $vpf,              'viewer password file removed' );
ok( !$holds{'vnc-viewer'}, 'on-demand idle resumed' );
ok( scalar(
        grep { $_->{'command'} eq 'external.host-a.' . 'vnc-adapter.stop' }
            @sent
    ),
    'remote stop sent'
);

## refused remote share : no remote stop ##
@sent        = ();
$route_reply = sub {
    my $msg = shift;
    push @replies, [ $msg, 'false', 'a share is already active' ]
        if $msg->{'command'} =~ m{\.share$};
    return TRUE;
};
$r = $code{'vnc-adapter.cmd.connect'}->();
$deliver->();
ok( !defined $data{'vnc-adapter'}{'connect'}, 'refused share closes' );
ok( !grep( { $_->{'command'} =~ m{\.stop$} } @sent ),
    'no stop for a share someone else holds'
);

## disconnect while the share reply is out : no stop now, stop on late TRUE ##
@sent        = ();
$route_reply = sub {
    my $msg = shift;
    push @replies, [ $msg, 'true', 'port=5900' ]
        if $msg->{'command'} =~ m{\.share$};
    return TRUE;
};
$code{'vnc-adapter.cmd.connect'}->();
$code{'vnc-adapter.cmd.disconnect'}->();
ok( !grep( { $_->{'command'} =~ m{\.stop$} } @sent ),
    'no stop before the share is confirmed'
);
$deliver->();
ok( scalar(
        grep { $_->{'command'} eq 'external.host-a.' . 'vnc-adapter.stop' }
            @sent
    ),
    'late share TRUE is stopped'
);

## disconnect closes a live tunnel ##
@stopped     = ();
$route_reply = sub {
    my $msg = shift;
    push @replies, [ $msg, 'true', 'port=5900' ]
        if $msg->{'command'} =~ m{\.share$};
    push @replies, [ $msg, 'true', $remote_secret ]
        if $msg->{'command'} =~ m{share-secret$};
    return TRUE;
};
$code{'vnc-adapter.cmd.connect'}->();
$deliver->();
my $tun = $data{'vnc-adapter'}{'connect'}{'tunnel'};
$r = $code{'vnc-adapter.cmd.disconnect'}->();
is( $r->{'mode'}, 'true', 'disconnect' );
ok( scalar( grep { $_ == $tun } @stopped ), 'disconnect stops the forward' );

done_testing();

#,,,,,,,.,,.,,.,.,.,,,.,.,..,,,..,,.,,,,,,..,,..,,...,...,.,.,.,,,.,,,,,,,.,,,
#GJFH26XID5VYFB2FWJXUVU5SVNPCGOSY3HNUMXVPI7EB3CFQX2IL7A43LRL3UD44LFL4YCQUBIGCG
#\\\|YQRK7ZQFLGO6DVHT23KIURSNVHIOJMZBGILMWM46D2HLM6PDYIR \ / AMOS7 \ YOURUM ::
#\[7]U6P34MXZYIWKS4GKOTF65ITVBWXMPI6N5N3XN2WLYOHEEIE4BKAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
