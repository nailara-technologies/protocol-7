#!/usr/bin/env perl
use v5.32;
use strict;
use warnings;
use English;
use File::Spec;
use FindBin    qw| $RealBin |;
use Cwd        qw| abs_path |;
use File::Temp qw| tempdir |;

BEGIN {
    my $root
        = abs_path(
        File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir )
        );
    $main::root_path = $root;
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use constant { TRUE => 5, FALSE => 0 };

our ( %data, %code, $call, $ARG, @ARG );
my ( $checks, $failed ) = ( 0, 0 );
my $ntime = 1000;

## x sockets of the test : plain files owned by the running user ##
my $me         = ( getpwuid($REAL_USER_ID) )[0];
my $socket_dir = tempdir( CLEANUP => 1 );
foreach my $number (qw| 0 113 114 115 116 |) {
    open my $fh, '>', "$socket_dir/X$number" or die "socket stub : $OS_ERROR";
    close $fh;
}

sub ok {
    my ( $condition, $label ) = @ARG;
    $checks++;
    $failed++ if not $condition;
    say $condition ? "ok   : $label" : "FAIL : $label";
}

sub compile_module {
    my ($name) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open my $fh, '<:raw', $path or die "cannot read $name : $OS_ERROR";
    my $source = do { local $RS = undef; <$fh> };
    close $fh;
    $source = "my \$call = shift;\n$source" if $name =~ m|\.cmd\.|;
    my $compiled = eval 'sub { ' . p7_syntax__translate($source) . ' }';
    die "$name compile : $EVAL_ERROR" if not $compiled;
    return $code{$name} = $compiled;
}

compile_module($ARG) for qw|
    cube.display.normalize cube.display.grant_parse cube.display.grant_match
    cube.display.has_grant cube.display.register cube.display.forget
    cube.display.init_code cube.display.session_close cube.display.invalidate
    cube.cmd.display-register cube.cmd.display-release cube.cmd.display-check
    cube.cmd.display-list cube.cmd.display-grant cube.cmd.display-revoke
    base.has_access base.handler.command.route_to_target
    base.display.caller base.display.allowed base.display.handler.check
    base.cmd.display-invalidate base.reply.mode_text
    |;

## cube pushes and consumer sends, recorded ##
my ( @pushes, @sends, @replies );
$code{'protocol-7.command.send.local'} = sub { push @pushes,  $_[0]; TRUE };
$code{'protocol-7.route-send'}         = sub { push @sends,   $_[0]; TRUE };
$code{'base.callback.cmd_reply'}       = sub { push @replies, [@_];  TRUE };
$code{'base.ntime.delta_seconds'}      = sub { return $ntime - $_[0] };

$code{'base.ntime'} = sub { return ++$ntime };
$code{'base.logs'}  = $code{'base.log'} = $code{'base.logt'} = sub {TRUE};
$code{'base.zenki.ondemand_registered'} = sub {FALSE};
$code{'base.zenki.resolve_routing_sids'}
    = sub { return $_[2]->@* };
$code{'base.handler.cmd_filter_hooks'} = sub {undef};
$code{'base.cfg_bool'}                 = sub {TRUE};
$code{'base.route.add'}                = sub {
    return { 'target' => { 'cmd_id' => 77 } };
};
$code{'base.sprint_t'} = sub { return join ' ', @ARG };

sub session {
    my ( $sid, $user ) = @ARG;
    $data{'session'}{$sid} = {
        'user'          => $user,
        'mode'          => qw| client |,
        'initialized'   => TRUE,
        'authenticated' => TRUE,
        'buffer'        => { 'output' => '' },
    };
    $data{'user'}{$user}{'session'}{$sid} = TRUE;
}

sub reset_state {
    %data = ();
    session( 1, $me );
    session( 2, qw| unix-p7 | );
    session( 3, qw| stranger | );
    session( 4, qw| permanent | );
    session( 5, qw| admin | );
    session( 9, qw| viewer | );
    $data{'access'}{'cmd'}{'regex'}{'usr'} = {
        'permanent' => qr{^display\.grab\.[^.]+$},
        'admin'     => qr{^display\.own\.\*$},
    };
    $data{'base'}{'session'}{'uname'}{'server'}      = qw| server |;
    $data{'base'}{'session'}{'uname'}{'client'}      = qw| client |;
    $data{'system'}{'zenka'}{'mode'}                 = qw| cube |;
    $data{'system'}{'zenka'}{'verbosity'}{'console'} = 0;
    $data{'system'}{'zenka'}{'verbosity'}{'buffer'}  = 0;
    $data{'regex'}{'base'}                           = {
        'sid_str'      => qr{\d+},
        'usr_str'      => qr{[A-Za-z][\w-]*},
        'usr_subn_str' => qr{[A-Za-z][\w-]*(?:\[[\w-]+\])?},
        'cmd_str'      => qr{[\w-]+},
        'sid'          => qr{^\d+$},
        'subname'      => qr{[\w-]+},
    };
    $data{'cube'}{'display'}{'cfg'}{'socket_dir'} = $socket_dir;
    $code{'cube.display.init_code'}->();
}

sub command {
    my ( $name, $sid, $args ) = @ARG;
    return $code{$name}->( { 'session_id' => $sid, 'args' => $args } );
}

reset_state();
my $parsed = $code{'cube.display.grant_parse'}->('display.draw.:113');
ok( $parsed->{'kind'} eq qw| draw | && $parsed->{'id'} eq ':113',
    'grant parse accepts a colon display id' );
ok( $code{'cube.display.grant_parse'}->('display.input.*')->{'id'} eq '*',
    'grant parse accepts a per-kind wildcard' );
ok( !defined $code{'cube.display.grant_parse'}->('display.draw'),
    'grant parse refuses a missing id' );
ok( !defined $code{'cube.display.grant_parse'}->('display.exec.113'),
    'grant parse refuses an unknown kind' );

my $registered
    = command( 'cube.cmd.display-register', 1, ':113 xvfb x-vscr' );
ok( $registered->{'mode'} eq qw| true |
        && $data{'cube'}{'displays'}{':113'}{'owner'} == 1,
    'display-register binds the display to the calling session'
);
ok( command( 'cube.cmd.display-register', 2, ':113 xvfb' )->{'mode'} eq
        qw| false |,
    'another session cannot take a registered display'
);
ok( $code{'cube.display.normalize'}->('113.0') eq ':113',
    'display normalization accepts a bare number and screen zero'
);
ok( $code{'cube.display.normalize'}->('x-vscr') eq ':113',
    'a registered x-label resolves to its display'
);
ok( $code{'cube.display.grant_match'}->( 'display.draw.*', qw| draw :113 | ),
    'wildcard grant matching works'
);
ok( $code{'cube.display.grant_match'}
        ->( 'display.draw.x-vscr', qw| draw :113 | ),
    'label grant matching works'
);
ok( !$code{'cube.display.grant_match'}
        ->( 'display.grab.113', qw| draw :113 | ),
    'grant kinds do not bleed into each other'
);
ok( $code{'cube.display.has_grant'}->( 1, qw| own :113 | ),
    'the owner has every display right' );
ok( !$code{'cube.display.has_grant'}->( 2, qw| draw :113 | ),
    'an ungranted session has no display right' );

session( 6, qw| viewer | );
my $granted
    = command( 'cube.cmd.display-grant', 1, 'viewer display.draw.113' );
ok( $granted->{'mode'} eq qw| false |,
    'a user name is refused when it has several sessions' );
delete $data{'session'}{6};
delete $data{'user'}{'viewer'}{'session'}{6};
$granted = command( 'cube.cmd.display-grant', 1, '2 display.draw.113' );
ok( $granted->{'mode'} eq qw| true |
        && $code{'cube.display.has_grant'}->( 2, qw| draw :113 | ),
    'display-grant creates a dynamic session grant'
);
ok( !$code{'cube.display.has_grant'}->( 2, qw| grab :113 | ),
    'a draw grant does not permit screenshots' );
ok( command( 'cube.cmd.display-grant', 3, '2 display.input.113' )->{'mode'}
        eq qw| false |,
    'a session without display.own cannot grant'
);
ok( $code{'cube.display.has_grant'}->( 4, qw| grab :113 | ),
    'a configured permanent wildcard grant is checked'
);
ok( !$code{'cube.display.has_grant'}->( 4, qw| draw :113 | ),
    'a permanent grant remains limited to its kind'
);
ok( command( 'cube.cmd.display-register', 3, ':0 host' )->{'mode'} eq
        qw| false |,
    'a primary display cannot be claimed without display.own.*'
);
ok( command( 'cube.cmd.display-register', 5, ':0 host' )->{'mode'} eq
        qw| true |,
    'the configured display administrator can register the primary display'
);
command( 'cube.cmd.display-release', 5, ':0' );
ok( command( 'cube.cmd.display-grant', 1, 'nobody display.draw.113' )
        ->{'mode'} eq qw| false |,
    'a missing target user is refused without autovivifying a session'
);

## display-check : asked by the consumer zenki, never by routing ##
my $check = command( 'cube.cmd.display-check', 9, '3 display.draw.113' );
ok( $check->{'mode'} eq qw| false |
        && scalar(
        $check->{'data'} =~ m{display draw grant required for :113} ),
    'display-check refuses a caller without a grant'
);
ok( command( 'cube.cmd.display-check', 9, '2 display.draw.113' )->{'mode'} eq
        qw| true |,
    'display-check accepts a caller with display.draw'
);
ok( command( 'cube.cmd.display-check', 9, 'self display.draw.113' )->{'mode'}
        eq qw| false |,
    'self checks the asking session [ viewer has no grant ]'
);
ok( command( 'cube.cmd.display-check', 9, '3 display.draw.116' )->{'data'} eq
        qw| unregistered |,
    'an unregistered display passes with its reason'
);
ok( command( 'cube.cmd.display-check', 9, '3 display.draw.*' )->{'mode'} eq
        qw| false |,
    'a wildcard is no display to check'
);
ok( command( 'cube.cmd.display-check', 9, '3' )->{'mode'} eq qw| false |,
    'display-check without a grant reports its usage' );
ok( $data{'cube'}{'display'}{'askers'}{9},
    'cube remembers the asking zenka for invalidation' );

my $revoked = command( 'cube.cmd.display-revoke', 1, '2 display.draw.113' );
ok( $revoked->{'mode'} eq qw| true |
        && !$code{'cube.display.has_grant'}->( 2, qw| draw :113 | ),
    'display-revoke removes the dynamic grant'
);
ok( command( 'cube.cmd.display-revoke', 1, '2 display.draw.113' )->{'mode'}
        eq qw| false |,
    'revoking an absent grant reports false'
);

ok( command( 'cube.cmd.display-grant', 5, '2 display.grab.*' )->{'mode'} eq
        qw| true | && $code{'cube.display.has_grant'}->( 2, qw| grab :113 | ),
    'permanent display.own.* can issue a dynamic wildcard grant'
);
ok( command( 'cube.cmd.display-grant', 1, '2 display.input.*' )->{'mode'} eq
        qw| false |,
    'a single-display owner cannot issue a wildcard grant'
);
ok( command( 'cube.cmd.display-revoke', 5, '2 display.grab.*' )->{'mode'} eq
        qw| true |,
    'a dynamic wildcard grant can be revoked'
);

## X-11 registers an xvfb for the session that started it : the parsed mask ##
## of 'display.own.*' [ base.parser.access_conf : * -> [^.]+ ]              ##
$data{'access'}{'cmd'}{'regex'}{'usr'}{'X-11'} = qr{^display\.own\.[^.]+$};
session( 20, qw| X-11 | );
ok( command( 'cube.cmd.display-register', 3, ':114 xvfb x-start owner:2' )
        ->{'mode'} eq qw| false |,
    'owner:<session> needs display.own.* of the caller'
);
ok( command( 'cube.cmd.display-register', 20, ':114 xvfb x-start owner:999' )
        ->{'mode'} eq qw| false |,
    'owner:<session> must name a live session'
);
my $reply
    = command( 'cube.cmd.display-register', 20, ':114 xvfb x-start owner:2' );
ok( $reply->{'mode'} eq qw| true |
        && $data{'cube'}{'displays'}{':114'}{'owner'} == 2
        && $data{'cube'}{'displays'}{':114'}{'label'} eq 'x-start',
    'X-11 registers an xvfb with the starting session as owner'
);
@pushes = ();
ok( command( 'cube.cmd.display-release', 20, ':114' )->{'mode'} eq qw| true |
        && !exists $data{'cube'}{'displays'}{':114'},
    'X-11 releases a stopped xvfb with its display.own.*'
);
ok( @pushes == 1 && $pushes[0]{'command'} eq '9.display-invalidate',
    'a released display tells the asking zenka to drop its cache'
);
delete $data{'session'}{20};
delete $data{'user'}{'X-11'};

## a routed command never touches the display code : every display module ##
## dies, the router still carries the command unchanged                   ##
{
    my %saved;
    foreach
        my $name ( grep {m{^(?:cube|base)\.(?:cmd\.)?display}} keys %code ) {
        $saved{$name} = $code{$name};
        $code{$name}  = sub { die "display code touched : $name\n" };
    }
    $data{'session'}{9}{'buffer'}{'output'} = '';
    my $source_output = '';
    my $routed        = eval {
        $code{'base.handler.command.route_to_target'}->(
            {   'event'        => undef,
                'session'      => $data{'session'}{3},
                'id'           => 3,
                'user'         => qw| stranger |,
                'cmd'          => qw| viewer.open |,
                'cmd_id'       => 42,
                'cmd_id_str'   => '(42)',
                'cmd_usr_str'  => qw| viewer.open |,
                'call_args'    => { 'args' => '-display :113 /tmp/a.png' },
                'args_orig'    => '-display :113 /tmp/a.png',
                'command_mode' => 1,
                'output'       => \$source_output,
            }
        );
    };
    ok( !length $EVAL_ERROR
            && $data{'session'}{9}{'buffer'}{'output'} eq
            "(77)open -display :113 /tmp/a.png\n",
        'routing passes a display command untouched [ the viewer decides ]'
    );
    $code{$_} = $saved{$_} for keys %saved;
}
{
    my $path = File::Spec->catfile( $main::root_path,
        qw| src base.handler.command.route_to_target | );
    open my $fh, '<', $path or die "route_to_target : $OS_ERROR";
    my $source = do { local $RS = undef; <$fh> };
    close $fh;
    $source =~ s{\n#,,,.*\z}{}s;
    ok( scalar( $source !~ m{display}i ),
        'the router source names no display code at all' );
}

ok( command( 'cube.cmd.display-grant', 1, '2 display.own.113' )->{'mode'} eq
        qw| true |,
    'display.own can be passed to a successor session'
);
command( 'cube.cmd.display-grant', 1, '1 display.own.113' );
$code{'cube.display.session_close'}->( $me, ++$ntime, 1 );
ok( $data{'cube'}{'displays'}{':113'}{'owner'} == 2
        && $code{'cube.display.has_grant'}->( 2, qw| draw :113 | ),
    'owner session end hands the display to its display.own successor'
);
ok( !exists $data{'cube'}{'display'}{'grants'}{1},
    'handover removes grants issued by the ended owner'
);
$code{'cube.display.session_close'}->( qw| unix-p7 |, ++$ntime, 2 );
ok( !exists $data{'cube'}{'displays'}{':113'},
    'an owner session end without a successor releases the display' );

ok( command( 'cube.cmd.display-register', 9, ':115 local' )->{'mode'} eq
        qw| false |,
    'a session cannot register an x server its unix user does not run'
);
ok( command( 'cube.cmd.display-register', 1, ':115 local' )->{'mode'} eq
        qw| true |,
    'a user registers its own local x server'
);
command( 'cube.cmd.display-grant', 1, '3 display.draw.115' );
$code{'cube.display.session_close'}->( qw| stranger |, ++$ntime, 3 );
ok( !exists $data{'cube'}{'display'}{'grants'}{3}
        && exists $data{'cube'}{'displays'}{':115'},
    'target session end removes its grants but keeps the display'
);
my $listed = command( 'cube.cmd.display-list', 9, '' );
ok( $listed->{'mode'} eq qw| size |
        && scalar( $listed->{'data'} =~ m{^:115\tlocal\t1}m ),
    'display-list emits native tab-separated registry rows'
);
ok( command( 'cube.cmd.display-release', 3, ':115' )->{'mode'} eq qw| false |,
    'display-release refuses a session without display.own'
);
ok( command( 'cube.cmd.display-release', 1, ':115' )->{'mode'} eq qw| true |
        && !exists $data{'cube'}{'displays'}{':115'},
    'display-release removes an owned display'
);

##[ lockout cases : what the owner uses today keeps working ]#################

sub check_route {
    my ( $sid, $kind, $display ) = @ARG;
    my $reply = command( 'cube.cmd.display-check', 9,
        "$sid display.$kind.$display" );
    return $reply->{'mode'} eq qw| true | ? TRUE : FALSE;
}

reset_state();
## right after a cube reload : the running X-11 registered :0 before the ##
## registry existed, so nothing is registered                            ##
ok( check_route( 3, qw| draw 0 | ),
    'an unregistered display passes [ cube reload, :0 not registered yet ]' );
ok( check_route( 3, qw| grab 0 | ),
    'a grab on an unregistered display passes' );

## X-11 primary registers :0 after its next start ##
$data{'access'}{'cmd'}{'regex'}{'usr'}{'X-11'}       = qr{^display\.own\.\*$};
$data{'access'}{'cmd'}{'regex'}{'usr'}{'unix-admin'} = qr{^.+$};
session( 20, qw| X-11 | );
session( 21, qw| unix-admin | );
ok( command( 'cube.cmd.display-register', 20, ':0 host' )->{'mode'} eq
        qw| true |,
    'X-11 registers the real desktop with its configured display.own.*'
);
ok( check_route( 21, qw| draw 0 | ),
    'the owner admin [ ** ] keeps p7-view \ viewer.follow -display :0' );
ok( check_route( 21, qw| grab 0 | ),
    'the owner admin keeps X-11 \ screenshot capture on :0' );
ok( check_route( 20, qw| input 0 | ),
    'X-11 itself owns the desktop [ self checks of in-zenka calls ]' );
$data{'access'}{'cmd'}{'regex'}{'usr'}{'tile'} = qr{^display\.grab\.0$};
session( 23, qw| tile | );
ok( check_route( 23, qw| grab 0 | ) && !check_route( 23, qw| draw 0 | ),
    'tile keeps its screenshot region color with display.grab.0'
);
ok( !check_route( 3, qw| draw 0 | ),
    'a plain user without a grant is refused on the registered desktop' );

reset_state();
## squatting : a plain user cannot claim :0 before X-11 ##
ok( command( 'cube.cmd.display-register', 3, ':0 local' )->{'mode'} eq
        qw| false |,
    'a non-unix user cannot register :0 as a local display'
);
ok( command( 'cube.cmd.display-register', 1, ':0 local' )->{'mode'} eq
        qw| true |,
    'a user owning the :0 socket may register it as local'
);
$data{'access'}{'cmd'}{'regex'}{'usr'}{'X-11'} = qr{^display\.own\.\*$};
session( 20, qw| X-11 | );
ok( command( 'cube.cmd.display-register', 20, ':0 host' )->{'mode'} eq
        qw| true | && $data{'cube'}{'displays'}{':0'}{'owner'} == 20,
    'the X-11 primary registration takes :0 back from a local entry'
);
session( 22, qw| X-11 | );
ok( command( 'cube.cmd.display-register', 22, ':0 host' )->{'mode'} eq
        qw| true | && $data{'cube'}{'displays'}{':0'}{'owner'} == 22,
    'a restarted X-11 takes :0 over before its old session closed'
);
$code{'cube.display.session_close'}->( qw| X-11 |, ++$ntime, 20 );
ok( exists $data{'cube'}{'displays'}{':0'},
    'the old X-11 session close keeps the display of the new session' );

##[ consumer side : base.display.allowed in viewer \ X-11 \ screenshot ]######

compile_module($ARG) for qw|
    viewer.display.access X-11.display.grant screenshot.display.grant
    |;
%data = ();
$data{'base'}{'display'}{'cfg'}{'cache_seconds'} = 13;

## the caller comes from the cube caller field, never from the args ##
sub caller_of { return { 'sid' => $_[0], 'kind' => 'user', 'name' => 'u' } }
my $pcall = {
    'args'        => 'unix-x kind:user sid:7 0 0',
    'cube_caller' => caller_of(42),
    'reply_id'    => 1
};
ok( $code{'base.display.caller'}->($pcall) eq '42'
        && $pcall->{'args'} eq 'unix-x kind:user sid:7 0 0'
        && $pcall->{'display-caller'} eq '42',
    'the caller is the cube field, the args stay as sent'
);
my $fake = { 'args' => 'unix-p7 kind:user sid:7 0 0', 'reply_id' => 2 };
ok( !defined $code{'base.display.caller'}->($fake)
        && $fake->{'args'} eq 'unix-p7 kind:user sid:7 0 0',
    'a caller-sent prefix in the args is plain args, never a caller'
);
ok( !defined $code{'base.display.caller'}->( { 'args' => '0 0 10 10' } ),
    'a call without the field has no caller and keeps its args'
);

## a network call asks cube and defers ##
my $ran = 0;
$code{'test.cmd.grab'} = sub {
    my $c = shift;
    my $g = $code{'base.display.allowed'}->(
        {   'call'    => $c,
            'module'  => qw| test.cmd.grab |,
            'sid'     => $code{'base.display.caller'}->($c),
            'kind'    => qw| grab |,
            'display' => ':113',
        }
    );
    return $g if $g->{'mode'} ne qw| true |;
    $ran++;
    return { 'mode' => qw| true |, 'data' => 'grabbed' };
};
@sends = @replies = ();
my $net
    = { 'args' => '1 2', 'cube_caller' => caller_of(2), 'reply_id' => 77 };
my $first = $code{'test.cmd.grab'}->($net);
ok( $first->{'mode'} eq qw| deferred |
        && @sends == 1
        && $sends[0]{'command'} eq 'display-check'
        && $sends[0]{'call_args'}{'args'} eq '2 display.grab.113',
    'a network call asks cube display-check for its caller and defers'
);
$code{'base.display.handler.check'}->(
    {   'cmd'       => qw| TRUE |,
        'call_args' => { 'args' => 'granted' },
        'params'    => $sends[0]{'reply'}{'params'},
    }
);
ok( $ran == 1
        && @replies == 1
        && $replies[0][0] == 77
        && $replies[0][1]{'data'} eq 'grabbed',
    'a granted answer runs the command again and replies'
);
@sends = ();
$code{'test.cmd.grab'}->(
    {   'cube_caller' => caller_of(2),
        'reply_id'    => 78
    }
);
ok( @sends == 0 && $ran == 2,
    'a granted answer is cached for the same caller and grant' );
$ntime += 21;
$code{'test.cmd.grab'}->(
    {   'cube_caller' => caller_of(2),
        'reply_id'    => 79
    }
);
ok( @sends == 1, 'the cached answer ends after its short life' );
$code{'base.display.handler.check'}->(
    {   'cmd'       => qw| TRUE |,
        'call_args' => { 'args' => 'granted' },
        'params'    => $sends[0]{'reply'}{'params'}
    }
);
$code{'base.cmd.display-invalidate'}->( { 'args' => 'revoke 2' } );
@sends = ();
$code{'test.cmd.grab'}->(
    {   'cube_caller' => caller_of(2),
        'reply_id'    => 80
    }
);
ok( @sends == 1, 'cube display-invalidate drops the cache at once' );
@replies = ();
my $before = $ran;
$code{'base.display.handler.check'}->(
    {   'cmd'       => qw| FALSE |,
        'call_args' => { 'args' => 'display grab grant required for :113' },
        'params'    => $sends[0]{'reply'}{'params'},
    }
);
ok( $ran == $before
        && @replies == 1
        && $replies[0][1]{'mode'} eq qw| false |
        && scalar( $replies[0][1]{'data'} =~ m{grant required} ),
    'a refusal answers the caller, the command never runs'
);
@sends = ();
my $nocaller
    = $code{'test.cmd.grab'}->( { 'args' => '1 2', 'reply_id' => 81 } );
ok( !@sends
        && $nocaller->{'mode'} eq qw| false |
        && scalar( $nocaller->{'data'} =~ m{no caller field} ),
    'a network call without the caller field is refused, never self'
);
@sends = ();
ok( $code{'test.cmd.grab'}->( { 'args' => '1 2' } )->{'data'} eq 'grabbed'
        && !@sends,
    'an in-process call [ no reply id ] runs without a check'
);
$code{'protocol-7.route-send'} = sub {FALSE};
ok( $code{'test.cmd.grab'}->( { 'args' => '1', 'reply_id' => 82 } )->{'mode'}
        eq qw| false |,
    'an unreachable cube refuses instead of granting'
);
$code{'protocol-7.route-send'} = sub { push @sends, $_[0]; TRUE };

## X-11 : capture = grab on its own display, a non-local display passes ##
$data{'X-11'}{'mode'}    = qw| xorg |;
$data{'X-11'}{'display'} = { 'xorg' => ':0.0' };
@sends                   = ();
my $xcall = {
    'args'        => '0 0 9 9 /tmp/x.png',
    'cube_caller' => caller_of(5),
    'reply_id'    => 90
};
my $x = $code{'X-11.display.grant'}->( $xcall, qw| test.cmd.grab grab | );
ok( $x->{'mode'} eq qw| deferred |
        && $sends[0]{'call_args'}{'args'} eq '5 display.grab.0'
        && $xcall->{'args'} eq '0 0 9 9 /tmp/x.png',
    'X-11 capture asks a grab grant on :0 and leaves the plain args'
);
$data{'X-11'}{'display'} = { 'xorg' => 'localhost:10.0' };
ok( $code{'X-11.display.grant'}
        ->( { 'args' => 'a', 'reply_id' => 91 }, qw| test.cmd.grab grab | )
        ->{'mode'} eq qw| true |,
    'a tcp \ forwarded X-11 display has no registry and passes'
);

## screenshot : powershell passthrough has no x display ##
$data{'screenshot'}{'cfg'}{'use_powershell_passthrough'} = TRUE;
ok( $code{'screenshot.display.grant'}
        ->( { 'args' => '', 'reply_id' => 92 }, qw| test.cmd.grab | )
        ->{'mode'} eq qw| true |,
    'screenshot through powershell passes [ windows desktop ]'
);
delete $data{'screenshot'}{'cfg'}{'use_powershell_passthrough'};
{
    local $ENV{'DISPLAY'} = ':0';
    @sends = ();
    ok( $code{'screenshot.display.grant'}->(
            {   'args'        => '1 1 2 2',
                'cube_caller' => caller_of(8),
                'reply_id'    => 93
            },
            qw| test.cmd.grab |
            )->{'mode'} eq qw| deferred |
            && $sends[0]{'call_args'}{'args'} eq '8 display.grab.0',
        'screenshot asks a grab grant for its caller on its display'
    );
}

## viewer : socket probe kept, then the caller's draw grant ##
ok( scalar(
        $code{'viewer.display.access'}
            ->( ':65012', { 'reply_id' => 1 }, qw| test.cmd.grab | )->{'data'}
            =~ m{no local x socket}
    ),
    'viewer keeps the local x socket probe'
);
SKIP: {
    require IO::Socket::UNIX;
    my $path = '/tmp/.X11-unix/X65013';
    my $sock
        = -d '/tmp/.X11-unix' && -w _ && !-e $path
        ? IO::Socket::UNIX->new(
        'Type'   => IO::Socket::UNIX::SOCK_STREAM(),
        'Local'  => $path,
        'Listen' => 1
        )
        : undef;
    last SKIP if not $sock;
    @sends = ();
    my $v = $code{'viewer.display.access'}->(
        ':65013',
        {   'args'        => '-display :65013 /a.png',
            'cube_caller' => caller_of(4),
            'reply_id'    => 2
        },
        qw| test.cmd.grab |
    );
    ok( $v->{'mode'} eq qw| deferred |
            && $sends[0]{'call_args'}{'args'} eq '4 display.draw.65013',
        'viewer asks the caller draw grant, not the socket owner'
    );
    close $sock;
    unlink $path;
}

##[ invalidation corner cases ]###############################################

reset_state();
$data{'access'}{'cmd'}{'regex'}{'usr'}{'admin'} = qr{^.+$};
@pushes = ();
command( 'cube.cmd.display-register', 1, ':113 xvfb' );
command( 'cube.cmd.display-check',    9, '5 display.draw.113' );
ok( $data{'cube'}{'display'}{'granted'}{5},
    'a granted session is remembered for its end'
);
@pushes = ();
$code{'cube.display.session_close'}->( qw| admin |, ++$ntime, 5 );
ok( @pushes == 1 && $pushes[0]{'command'} eq '9.display-invalidate',
    'the end of a session with a cached permanent grant tells the askers'
);
@pushes = ();
$code{'cube.display.session_close'}->( qw| stranger |, ++$ntime, 3 );
ok( !@pushes, 'a session nobody cached ends without a push' );

## an unregistered pass is never cached ##
%{ $data{'base'}{'display'} } = ( 'cfg' => { 'cache_seconds' => 13 } );
@sends = ();
$code{'test.cmd.grab'}->(
    {   'cube_caller' => caller_of(3),
        'reply_id'    => 101
    }
);
$code{'base.display.handler.check'}->(
    {   'cmd'       => qw| TRUE |,
        'call_args' => { 'args' => 'unregistered' },
        'params'    => $sends[0]{'reply'}{'params'}
    }
);
@sends = ();
$code{'test.cmd.grab'}->(
    {   'cube_caller' => caller_of(3),
        'reply_id'    => 102
    }
);
ok( @sends == 1, 'an unregistered pass is asked again, never cached' );

##[ the shipped masks : real access.zenki lines, real access parser ]#########

{
    require List::Util;
    no strict 'refs';
    *{'main::uniq'}        = \&List::Util::uniq;
    *{'main::encode_b32r'} = sub { return 'X' x length( $_[0] // '' ) };
}
compile_module('base.parser.access_conf');
$code{'base.access.special-user-map'} = sub { return $_[0] };
$code{'base.reverse-sort'}            = sub {
    my @list = ref $_[0] eq 'HASH' ? keys $_[0]->%* : @_;
    return sort { length $b <=> length $a } reverse sort grep {defined} @list;
};
$code{'base.eval.comp_regex'} = sub {
    my $re = eval {qr{$_[0]}};
    $re;
};
$code{'base.code.exists'} = sub {FALSE};
my %masks;
{
    my $path = File::Spec->catfile( $main::root_path,
        qw| cfg zenki cube access.zenki | );
    open my $fh, '<', $path or die "access.zenki : $OS_ERROR";
    my $text = do { local $RS = undef; <$fh> };
    close $fh;
    $text =~ s{#[^\n]*}{}g;
    $text =~ s{\\\s*\n}{ }g;
    while ( $text =~ m{^\s*access\.cmd\.usr\.([\w*-]+)\s*=\s*([^\n]*)}mg ) {
        $masks{$1} = $2;
    }
}
%data = ();
$data{'access'}{'cmd'}{'usr'} = {
    (   map  { $_ => $masks{$_} }
        grep { defined $masks{$_} } qw| tile screenshot X-11 viewer |
    ),
    'unix-owner' => '** ..*.**',
};
$data{'regex'}{'base'}{'usr_str'}
    = qr|(?:unix-)?[0-9a-zA-Z][0-9a-zA-Z\-_]{0,31}|;
$data{'regex'}{'base'}{'cmdrp'} = qr|[0-9a-zA-Z\-_\[\]\.]{1,}|;
$data{'system'}{'access'}{'wildcards'}{'allow'} = 'yes';
$code{'base.cfg_bool'}
    = sub { return ( $_[0] // '' ) =~ m{^(?:yes|1|true)$}i ? TRUE : FALSE };
$code{'base.parser.access_conf'}->();
my $has = $code{'base.has_access'};
ok( defined $masks{'tile'}
        && $has->(qw| tile display.grab.0 |)
        && !$has->(qw| tile display.draw.0 |),
    'shipped tile mask : display.grab.0 only'
);
ok( $has->(qw| screenshot display.grab.0 |)
        && $has->(qw| screenshot display-check |),
    'shipped screenshot mask : display.grab.0 and display-check'
);
ok( $has->(qw| X-11 display.own.* |)
        && $has->(qw| X-11 display.own.114 |)
        && $has->(qw| X-11 display-check |),
    'shipped X-11 mask : display.own.* matches every display and itself'
);
ok( $has->(qw| viewer display-check |)
        && !$has->(qw| viewer display.draw.0 |),
    'shipped viewer mask : display-check, no permanent display right'
);
ok( $has->(qw| unix-owner display.draw.0 |)
        && $has->(qw| unix-owner display.grab.0 |)
        && $has->(qw| unix-owner display.input.0 |),
    'an owner ** entry matches every display grant'
);

say '';
say ":: $checks checks, $failed failed";
exit( $failed ? 1 : 0 );

#,,..,,,.,..,,..,,.,,,..,,.,,,,,.,,,,,,.,,,,,,..,,...,...,...,...,.,.,,..,..,,
#JBDKNYKKSK4CZVWSALPQABEN5LPMWDHFKRXOGCHWJDJ7VEVSYVT3WMTLYH3UIGSH6DIDL6Y4GVR4G
#\\\|GEVI2D2YDS3PHBGGUSOURLFDIRNAOASZCDQJX3JJ6JQPT4I4UVE \ / AMOS7 \ YOURUM ::
#\[7]GNRQFSYT33DUW2OH54VUUJ2ZS72X5UMDPF4HTW47GKZI5JKCL6BA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
