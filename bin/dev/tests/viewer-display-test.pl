#!/usr/bin/perl
## [:< ##
## standalone viewer display tests : -display option, access, one child per ##
## extra display, routing by session id, reap \ close cleanup [ no gtk ]    ##

use v5.32;
use strict;
use warnings;
use English qw| -no_match_vars |;
use open    qw| :encoding(UTF-8) |;
use Cwd     qw| abs_path |;
use FindBin qw| $Bin |;
use IO::Socket::UNIX;
use POSIX       qw| WNOHANG |;
use Time::HiRes qw| sleep |;
use YAML::XS    qw| Load Dump |;
## as bin/Protocol-7 ##
use constant { TRUE => 5, FALSE => 0, UNKNOWN => 2 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
unshift @INC, "$root/data/lib-path/pm";
require AMOS7::CHKSUM;

my ( %code, %data );
my $ntime = 2455747200000;
my @logs;
$code{'base.ntime'} = sub { return ++$ntime };
$code{'base.logs'}
    = sub { push @logs, sprintf( $_[1], @_[ 2 .. $#_ ] ); TRUE };
$code{'format.yaml.load_str'} = sub {
    my $value = eval { Load( $_[0] ) };
    return wantarray ? ( undef, $EVAL_ERROR ) : undef if length $EVAL_ERROR;
    return wantarray ? ( $value, undef ) : $value;
};

sub load_module {
    my ( $name, $source_name ) = @_;
    $source_name //= $name;
    my $path = "$root/src/$source_name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    $src = "my \$call = shift;\n" . $src if $name =~ m|\.cmd\.|;
    my $cref = eval "sub {\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
    return $cref;
}

load_module( 'chk-sum.amos', 'base.chk-sum.amos' );
load_module($ARG) for qw|
    viewer.display.option
    viewer.display.access
    viewer.display.start
    viewer.display.stop
    viewer.display.fork
    base.display.caller
    base.display.allowed
    base.display.handler.check
    viewer.parent.send
    viewer.parent.replay
    viewer.parent.cmd.child-ready
    viewer.child.reaped
    viewer.child.start
    viewer.child.retry
    viewer.child.schedule-restart
    viewer.window.open
    viewer.window.close
    viewer.attach
    viewer.detach
    viewer.cmd.params
    viewer.cmd.open
    |;

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @_;
    if   ($condition) { $pass++; print "ok     - $label\n" }
    else              { $fail++; print "NOT OK - $label\n" }
}

## stubs : the zenka runtime around the viewer parent ##
my ( @sent, @placed, @ensured, @started, @restarts, @pushed, @replies );
my $start_result = TRUE;
$code{'protocol-7.command.send.local'} = sub { push @sent, $_[0]; 1 };
$code{'protocol-7.route-send'}         = sub { push @sent, $_[0]; 1 };
$code{'viewer.window.place'}           = sub {
    push @placed, $_[0];
    return { 'mode' => 'true', 'data' => 'placement requested' };
};
$code{'viewer.window.ensure'} = sub { push @ensured, 1; TRUE };
$code{'viewer.display.start'} = sub {
    push @started, $_[0];
    return $start_result;
};
$code{'viewer.parent.push-session'} = sub { push @pushed, $_[0]; TRUE };
$code{'base.zenki.pause_ondemand_timeout'}  = sub {TRUE};
$code{'base.zenki.resume_ondemand_timeout'} = sub {TRUE};
$code{'viewer.follow.stop'}                 = sub {TRUE};
$code{'viewer.session.cleanup-temp'}        = sub {TRUE};
$code{'base.interval.next'}                 = sub { push @restarts, 1; 1.3 };
$code{'event.add_timer'}                    = sub { return FakeTimer->new };
$code{'base.time.steady'}                   = sub { return 1000 };
$code{'base.callback.cmd_reply'} = sub { push @replies, [@_]; TRUE };
$code{'base.reply.mode_text'}    = sub {
    my $reply = shift;
    return ( lc( $reply->{'cmd'} // '' ), $reply->{'data'} // '' );
};

my $real_start = load_module(qw| viewer.display.start |);
$code{'viewer.display.start'} = sub {
    push @started, $_[0];
    return $start_result;
};

$ENV{'DISPLAY'} = ':0';

##[ option parsing ]##########################################################

my $option = $code{'viewer.display.option'};
my $parsed = $option->( { 'args' => '-display :99 /a/b.png /c.png' } );
ok( $parsed->{'mode'} eq 'true'
        && $parsed->{'data'}{'display'} eq ':99'
        && $parsed->{'data'}{'args'} eq '/a/b.png /c.png',
    '-display :N is taken out of the args'
);
$parsed = $option->( { 'args' => '--display=:42.0 x' } );
ok( $parsed->{'data'}{'display'} eq ':42',
    '--display=:N.0 normalizes to :N' );
$parsed = $option->( { 'args' => '', 'params' => { 'display' => ':7' } } );
ok( $parsed->{'data'}{'display'} eq ':7', 'a yaml display is read' );
$parsed = $option->( { 'args' => '/x.png' } );
ok( $parsed->{'mode'} eq 'true' && !defined $parsed->{'data'}{'display'},
    'no option means the main display' );
$parsed = $option->( { 'args' => '-display :0 /x.png' } );
ok( !defined $parsed->{'data'}{'display'},
    'the zenka display itself is the main child'
);

foreach my $bad (
    'remote:1', 'localhost:0', 'unix/:3',    ':1.1',
    '1',        ':x',          'tcp/host:1', ':123456'
) {
    ok( $option->( { 'args' => "-display $bad /x" } )->{'mode'} eq 'false',
        "display '$bad' is refused" );
}
ok( $option->( { 'args' => '-display' } )->{'mode'} eq 'false',
    '-display without a value is refused' );

##[ access ]##################################################################

my $access = $code{'viewer.display.access'};
my $free   = 97000 + $PID % 2000;
$free++ while -e "/tmp/.X11-unix/X$free";
ok( $access->(":$free")->{'mode'} eq 'false',
    'a display without an x socket is refused'
);
ok( $access->('host:1')->{'mode'} eq 'false', 'a non-local name is refused' );

SKIP: {
    last SKIP if not -d '/tmp/.X11-unix' or not -w _;
    my $path = "/tmp/.X11-unix/X$free";
    my $sock = IO::Socket::UNIX->new( 'Local' => $path, 'Listen' => 1 )
        or last SKIP;
    ok( $access->(":$free")->{'mode'} eq 'true',
        'an in-process open on a real x socket needs no cube check' );
    @sent = ();
    my $net = {
        'args'        => "-display :$free /a.png",
        'cube_caller' => { 'sid' => 4, 'kind' => 'user', 'name' => 'u' },
        'reply_id'    => 30
    };
    $code{'viewer.cmd.fake'} = sub { return { 'mode' => 'true' } };
    my $asked = $access->( ":$free", $net, 'viewer.cmd.fake' );
    ok( $asked->{'mode'} eq 'deferred'
            && $sent[-1]{'command'} eq 'display-check'
            && $sent[-1]{'call_args'}{'args'} eq "4 display.draw.$free",
        'a network open asks cube for the '
            . 'caller draw grant, not the socket owner'
    );
    close $sock;
    unlink $path;
    symlink( '/dev/null', $path ) or last SKIP;
    ok( $access->(":$free")->{'mode'} eq 'false',
        'a link in place of the x socket is refused'
    );
    unlink $path;
}

## the cube answer : a grant re-runs the command, a refusal answers ##
my @reruns;
$code{'viewer.cmd.fake'} = sub {
    push @reruns, $_[0]->{'display-granted'};
    return { 'mode' => 'true', 'data' => 'viewer : RERUN' };
};
my $handler = $code{'base.display.handler.check'};
$handler->(
    {   'cmd'       => 'TRUE',
        'call_args' => { 'args' => 'granted' },
        'params'    => {
            'call'   => { 'reply_id' => 31 },
            'key'    => '4 display.draw.12',
            'module' => 'viewer.cmd.fake'
        }
    }
);
ok( @reruns == 1
        && $reruns[0]{'4 display.draw.12'}
        && $replies[-1][0] == 31
        && $replies[-1][1]{'mode'} eq 'true',
    'a granted display re-runs the waiting command'
);
$handler->(
    {   'cmd'    => 'FALSE',
        'data'   => 'display draw grant required for :99',
        'params' => {
            'call'   => { 'reply_id' => 32 },
            'key'    => '4 display.draw.99',
            'module' => 'viewer.cmd.fake'
        }
    }
);
ok( @reruns == 1
        && $replies[-1][0] == 32
        && $replies[-1][1]{'mode'} eq 'false'
        && scalar( $replies[-1][1]{'data'} =~ m{grant required} ),
    'a refused display answers the caller'
);

##[ one child per display : routing ]#########################################

sub reset_state {
    %data                            = ();
    $data{'viewer.child.pid'}        = 321;
    $data{'viewer.child.ready'}      = TRUE;
    $data{'viewer.child.session-id'} = 7;
    $data{'session'}                 = { 7 => {}, 9 => {} };
    $data{'viewer.displays'}
        = { ':99' => { 'pid' => 555, 'session-id' => 9, 'ready' => TRUE } };
    $data{'viewer.sessions'} = {
        'MAINAAA' => { 'id' => 'MAINAAA', 'window-wanted' => TRUE },
        'VSCRAAA' => {
            'id'            => 'VSCRAAA',
            'window-wanted' => TRUE,
            'display'       => ':99',
            'open-session'  => TRUE
        },
    };
    @sent = @placed = @ensured = @started = @restarts = @pushed = ();
}

reset_state();
my $send = $code{'viewer.parent.send'};
$send->( 'session.update', { 'param' => { 'id' => 'VSCRAAA' } } );
ok( @sent == 1 && $sent[0]{'command'} eq '9.session-update',
    'an extra display session goes to its child by session id'
);
$send->( 'window.close', { 'args' => 'MAINAAA' } );
ok( @sent == 2 && $sent[1]{'command'} eq 'child.window-close',
    'a main session goes to the main child as before'
);
$send->( 'avatar.show', { 'param' => { 'path' => '/x' } } );
ok( @sent == 3 && $sent[2]{'command'} eq 'child.avatar-show',
    'session-less commands go to the main child'
);
$data{'viewer.displays'}{':99'}{'ready'} = FALSE;
ok( !$send->( 'session.update', { 'param' => { 'id' => 'VSCRAAA' } } )
        && @sent == 3,
    'nothing is sent before the extra child is ready'
);
$data{'viewer.child.ready'} = FALSE;
$data{'viewer.displays'}{':99'}{'ready'} = TRUE;
ok( $send->( 'session.update', { 'param' => { 'id' => 'VSCRAAA' } } ),
    'an extra child works while the main child is down'
);

##[ child-ready ]#############################################################

reset_state();
$data{'viewer.displays'}{':99'}{'ready'} = FALSE;
$data{'viewer.child.ready'} = FALSE;
my $ready = $code{'viewer.parent.cmd.child-ready'}->( { 'session_id' => 9 } );
ok( $data{'viewer.displays'}{':99'}{'ready'}
        && !$data{'viewer.child.ready'}
        && "@pushed" eq 'VSCRAAA'
        && !@placed,
    'extra child-ready replays only its sessions, without placement'
);
@pushed = ();
$code{'viewer.parent.cmd.child-ready'}->( { 'session_id' => 7 } );
ok( $data{'viewer.child.ready'}
        && "@pushed" eq 'MAINAAA'
        && "@placed" eq 'MAINAAA',
    'main child-ready replays only main sessions'
);

##[ main child start ignores extra display sessions ]#########################

reset_state();
delete $data{'viewer.child.pid'};
delete $data{'viewer.sessions'}{'MAINAAA'};
my $forks = 0;
$code{'viewer.child.fork'}          = sub { $forks++; 999 };
$code{'viewer.child.display-probe'} = sub {TRUE};
$code{'viewer.child.start'}->();
ok( $forks == 0, 'an extra display session never starts the main child' );
ok( !$code{'viewer.child.schedule-restart'}->(),
    'nor schedules a main child restart'
);

##[ reaping ]#################################################################

reset_state();
my @detached;
my $detach = $code{'viewer.detach'};
$code{'viewer.detach'}        = sub { push @detached, $_[0]; $detach->(@_) };
$data{'viewer.open.displays'} = { ':99' => 'VSCRAAA' };
$code{'viewer.child.reaped'}->(555);
ok( !exists $data{'viewer.displays'}{':99'}
        && "@detached" eq 'VSCRAAA'
        && !exists $data{'viewer.sessions'}{'VSCRAAA'}
        && !exists $data{'viewer.open.displays'}{':99'},
    'an ended extra child closes its sessions and its registry entry'
);
ok( $data{'viewer.child.pid'} == 321
        && $data{'viewer.child.ready'}
        && exists $data{'viewer.sessions'}{'MAINAAA'}
        && !@restarts,
    'the main child is untouched and no restart is scheduled'
);
$code{'viewer.detach'} = $detach;

reset_state();
$data{'viewer.sessions'}{'VSCRAAA'}{'window-shown'} = TRUE;
$code{'viewer.child.reaped'}->(321);
ok( !defined $data{'viewer.child.pid'}
        && $data{'viewer.displays'}{':99'}{'pid'} == 555
        && $data{'viewer.sessions'}{'VSCRAAA'}{'window-shown'},
    'a lost main child leaves the extra display alone'
);
reset_state();
ok( !$code{'viewer.child.reaped'}->(4711) && $data{'viewer.child.pid'} == 321,
    'an unknown pid is ignored'
);

##[ last window closes : its child ends ]#####################################

reset_state();
my $child = fork() // die "fork : $OS_ERROR";
if ( not $child ) { sleep 30; POSIX::_exit(0) }
$data{'viewer.displays'}{':99'}{'pid'} = $child;
$data{'viewer.sessions'}{'VSCRBBB'} = {
    'id'            => 'VSCRBBB',
    'window-wanted' => TRUE,
    'display'       => ':99'
};
$code{'viewer.window.close'}->('VSCRAAA');
ok( kill( 0, $child ), 'a second window on the display keeps its child' );
$code{'viewer.window.close'}->('VSCRBBB');
my $gone;

for ( 1 .. 50 ) {
    last if $gone = waitpid( $child, WNOHANG ) == $child;
    sleep 0.05;
}
ok( $gone, 'the last window of a display ends its child' );
ok( $data{'viewer.child.pid'} == 321, 'the main child stays' );
kill 'KILL', $child if not $gone;
ok( !exists $data{'viewer.displays'}{':99'},
    'a stopped display leaves the registry before its reap' );
my @reap_detached;
my $keep_detach = $code{'viewer.detach'};
$code{'viewer.detach'} = sub { push @reap_detached, $_[0]; TRUE };
$data{'viewer.displays'}{':99'} = { 'pid' => 6060, 'session-id' => 9 };
$data{'viewer.sessions'}{'VSCRNEW'}
    = { 'id' => 'VSCRNEW', 'window-wanted' => TRUE, 'display' => ':99' };
$code{'viewer.child.reaped'}->($child);
ok( !@reap_detached && $data{'viewer.displays'}{':99'}{'pid'} == 6060,
    'the late reap of a stopped child spares a reopened display'
);
$code{'viewer.detach'} = $keep_detach;

##[ attach \ window.open on an extra display ]################################

reset_state();
my $attached = $code{'viewer.attach'}
    ->( 'open', 'viewer.open.action', undef, undef, { 'display' => ':99' } );
my $id = $attached->{'data'};
ok( $attached->{'mode'} eq 'true'
        && $data{'viewer.sessions'}{$id}{'display'} eq ':99'
        && "@started" eq ':99'
        && !@placed
        && !@ensured,
    'an attach on a display starts its child, no window-place, no main child'
);
ok( "@pushed" eq $id, 'a ready display child gets the new session' );
reset_state();
$start_result = FALSE;
$attached     = $code{'viewer.attach'}
    ->( 'open', 'viewer.open.action', undef, undef, { 'display' => ':99' } );
ok( $attached->{'mode'} eq 'false' && $attached->{'data'} =~ m|not reachable|,
    'an unreachable display fails the attach'
);
$start_result = TRUE;

##[ snapshots of a virtual session with the main child down ]#################

load_module(qw| viewer.window.snapshot |);
reset_state();
$data{'viewer.child.ready'} = FALSE;
my $snap = $code{'viewer.window.snapshot'}->( 'VSCRAAA', '/tmp/x.png', 77 );
ok( $snap->{'mode'} eq 'deferred'
        && $sent[-1]{'command'} eq '9.window-snapshot',
    'a virtual session snapshots through its child while the main one is down'
);
$snap = $code{'viewer.window.snapshot'}->( 'MAINAAA', '/tmp/x.png', 78 );
ok( $snap->{'mode'} eq 'false', 'a main session still needs the main child' );

##[ display.start : probe once, never retry ]#################################

reset_state();
delete $data{'viewer.displays'};
my ( $probed, $forked ) = ( 0, 0 );
$code{'viewer.child.display-probe'} = sub { $probed++; return FALSE };
$code{'viewer.child.fork'}          = sub { $forked++; 4242 };
ok( !$real_start->(':55') && $probed == 1 && !$forked && !@restarts,
    'a failed probe ends the start without a retry timer'
);
$code{'viewer.child.display-probe'} = sub { $probed++; return TRUE };
my @armed;
$code{'event.add_timer'} = sub { push @armed, $_[0]; return FakeTimer->new };
ok( $real_start->(':55') && !$forked && @armed == 1,
    'a probed display arms its fork, never forks inside the caller' );
ok( $data{'viewer.displays'}{':55'}{'pending'}
        && !$data{'viewer.displays'}{':55'}{'ready'}
        && $armed[0]{'handler'} eq 'viewer.display.fork'
        && $armed[0]{'data'}{'display'} eq ':55'
        && !$armed[0]{'repeat'},
    'the pending entry waits for a one-shot fork timer'
);
ok( $real_start->(':55') && @armed == 1 && !$forked,
    'a second image before the fork arms nothing again'
);
my $fork_now = $code{'viewer.display.fork'};
ok( $fork_now->( { 'display' => ':55' } ) && $forked == 1,
    'the timer forks the display child' );
ok( !$fork_now->( { 'display' => ':55' } ) && $forked == 1,
    'a timer without a pending entry forks nothing'
);
delete $data{'viewer.displays'};
$real_start->(':57');
$code{'viewer.display.stop'}->(':57');
ok( !$fork_now->( { 'display' => ':57' } ) && $forked == 1,
    'a display stopped before its timer is never forked'
);
my @fail_detached;
my $hold_detach = $code{'viewer.detach'};
$code{'viewer.detach'}     = sub { push @fail_detached, $_[0]; TRUE };
$code{'viewer.child.fork'} = sub { $forked++;                  undef };
$data{'viewer.sessions'}{'VSCRFAIL'}
    = { 'id' => 'VSCRFAIL', 'window-wanted' => TRUE, 'display' => ':58' };
$real_start->(':58');
ok( !$fork_now->( { 'display' => ':58' } )
        && "@fail_detached" eq 'VSCRFAIL'
        && !exists $data{'viewer.displays'}{':58'},
    'a failed deferred fork closes the sessions of that display'
);
$code{'viewer.detach'}          = $hold_detach;
$code{'viewer.child.fork'}      = sub { $forked++; 4242 };
$code{'event.add_timer'}        = sub { return FakeTimer->new };
$forked                         = 1;
$data{'viewer.displays'}{':55'} = { 'pid' => 4242 };

ok( $real_start->(':55') && $forked == 1,
    'a running child is not forked again'
);

##[ cmd.open : the reused window is per display ]#############################

reset_state();
delete $data{'viewer.sessions'};
$code{'viewer.display.access'} = sub {
    return { 'mode' => 'true', 'data' => $_[0] };
};
$code{'viewer.open.image-info'} = sub { return { 'path' => $_[0] } };
$code{'viewer.session.set-items'}
    = sub { return { 'mode' => 'true', 'data' => 'set' } };
$code{'viewer.session.light-reset'} = sub {TRUE};
my @images = ( "$root/bin/p7-view", "$root/bin/p7-vscr" );
my $open   = $code{'viewer.cmd.open'};
my $first  = $open->( { 'param' => { 'paths' => [@images] } } );
my $second
    = $open->( { 'param' => { 'paths' => [@images], 'display' => ':99' } } );
my $third
    = $open->( { 'args' => join( ' ', '-display', ':99', @images ) } );
my ($main_id) = $first->{'data'}           =~ m|: (\w+)|;
my ($vscr_id) = $second->{'data'}          =~ m|: (\w+)|;
my ($again)   = ( $third->{'data'} // '' ) =~ m|: (\w+)|;
ok( defined $main_id && defined $vscr_id && $main_id ne $vscr_id,
    'a display open never reuses the desktop window'
);
ok( ( $again // '' ) eq $vscr_id,
    'a second open on the same display reuses its window [ args form ]' );
ok( $data{'viewer.open.session'} eq $main_id
        && $data{'viewer.open.displays'}{':99'} eq $vscr_id,
    'reused windows are kept per display'
);

printf "\n%d passed, %d failed\n", $pass, $fail;
exit( $fail ? 1 : 0 );

package FakeTimer;
sub new       { return bless {}, shift }
sub is_active {0}
sub cancel    {1}

#,,,,,.,,,..,,...,,.,,,..,,,.,..,,,..,.,,,,,.,..,,...,...,...,,.,,,,,,,,.,.,.,
#AUOS7WN6Q4XSPTIVV5XL7BH5DSBK3XD3MINSTAVITHCCFLV6M23R6QFWMQUNDLH5QDN5RD5X4KKR6
#\\\|ZYXBYVI7RC67HSP7RNMILYDN2GBIY35NARP7YPJOYJFDGWECHSF \ / AMOS7 \ YOURUM ::
#\[7]DG2MCP7XRBXYGMBRUP6M5ZFRQOVPSQL2GHF32LAR75GWYDCOQOCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
