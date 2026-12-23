#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;

## user-gone \ session-close callback stacks : base.callbacks.run walked by
## the real base.session.check.close, and the cube presence notifier with
## subscribe-presence \ unsubscribe-presence on top of it

use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up = File::Spec->updir;
    $main::root_path = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    unshift @INC,
        File::Spec->catdir( $main::root_path, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our ( %data, %code, $ARG, @ARG, $call );
my ( $checks, $failed ) = ( 0, 0 );

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $checks++;
    $failed++ if not $cond;
    say $cond ? "ok   : $label" : "FAIL : $label";
}

sub slurp {
    my $path = File::Spec->catfile( $main::root_path, @ARG );
    open( my $fh, '<:encoding(UTF-8)', $path ) or die "cannot read $path";
    local $RS = undef;
    return scalar <$fh>;
}

foreach my $name (
    qw| base.callbacks.run base.session.check.close cube.presence.init_code
    cube.presence.notify cube.presence.match cube.cmd.subscribe-presence
    cube.cmd.unsubscribe-presence channels.client.presence_subscribe
    channels.client.presence_reply channels.client.presence_apply |
) {
    my $src = slurp( 'src', $name );
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;    ## signature block off ##
    $code{$name} = eval 'sub { ' . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
}

## stubs : what the zenka runtime gives ##
my ( @logs, @calls, @sent, $remaining );
my $now = 4200 * 1000;
$data{'system'}{'node'}{'name'} = 'host-a';
$code{'base.logs'} = sub {
    my ( $level, $format, @args ) = @ARG;
    ( $level, $format ) = ( 1, $level ) if not defined $format;
    push @logs, [ $level, sprintf $format, @args ];
};
$code{'base.ntime'} = sub {$now};
$code{'base.encode_ntime_to_B32'}
    = sub { my $v = shift; $v =~ tr|0-9|A-J|; $v };
$code{'base.ntime_BASE32_to_numerical'}
    = sub { my $v = shift; $v =~ tr|A-J|0-9|; 0 + $v };
$code{'base.session.cancel_route'}         = sub { };
$code{'base.session.cancel_source_routes'} = sub { };
$code{'base.code.call_expected'}           = sub { };
$code{'base.mod.exists'}                   = sub {FALSE};
$code{'base.clean_hashref'}                = sub { };
$code{'base.session.check_remaining'}      = sub { $remaining++ };
$code{'protocol-7.command.send.local'}     = sub { push @sent, $ARG[0] };

for my $name (qw| a b c |) {
    $code{"cb.$name"} = sub { push @calls, [ $name, @ARG ] };
}
$code{'cb.dies'} = sub { push @calls, ['dies']; die "broken on purpose\n" };

package W {
    sub new       { bless { 'data' => $ARG[1] }, $ARG[0] }
    sub w         { $ARG[0] }
    sub data      { $ARG[0]{'data'} }
    sub is_active {0}
    sub cancel    { }
}

my $sid_seq = 20;
my $open    = sub {    ## a client session of a user ##
    my $user = shift;
    my $sid  = ++$sid_seq;
    open( my $handle, '<', File::Spec->devnull ) or die 'no devnull';
    $data{'session'}{$sid} = {
        'mode'    => 'client',
        'user'    => $user,
        'route'   => {},
        'watcher' => {},
        'handle'  => $handle,
    };
    $data{'user'}{$user}{'session'}{$sid} = { 'mode' => 'client' };
    $data{'user'}{$user}{'connected_since'} //= $now;
    return $sid;
};
my $close = sub {
    my $sid = shift;
    $remaining = 0;
    $code{'base.session.check.close'}->( W->new($sid) );
};
my $logged = sub {
    my ( $level, $re ) = @ARG;
    return scalar grep { $ARG->[0] eq $level and $ARG->[1] =~ $re } @logs;
};

## stack order and args ##
$data{'callbacks'}{'user_gone'} = [qw| cb.a cb.b cb.c |];
my $sid = $open->('alice');
$close->($sid);
ok( join( ',', map { $ARG->[0] } @calls ) eq 'c,b,a',
    'user_gone walked last pushed first' );
ok( "@{ $calls[0] }[1..3]" eq "alice $now $sid", 'args : user ntime sid' );
ok( $data{'user'}{'alice'}{'last_seen'} == $now, 'last_seen written' );
ok( !exists $data{'session'}{$sid},              'session removed' );
ok( $remaining,                                  'close completed' );

## not the last session : no user_gone ##
@calls = ();
my $s1 = $open->('bob');
my $s2 = $open->('bob');
$close->($s1);
ok( !@calls, 'user_gone waits for the last session' );
$close->($s2);
ok( scalar @calls == 3, 'user_gone on the last session' );

## session_close per session ##
@calls                              = ();
$data{'callbacks'}{'session_close'} = [qw| cb.a |];
$data{'callbacks'}{'user_gone'}     = [];
$s1                                 = $open->('carol');
$s2                                 = $open->('carol');
$close->($s1);
$close->($s2);
ok( ( grep { $ARG->[0] eq 'a' } @calls ) == 2, 'session_close per session' );
ok( $calls[0][3] == $s1,                       'session_close gets the sid' );
delete $data{'callbacks'}{'session_close'};

## empty \ undefined \ CODE \ missing names logged, failing one contained ##
@calls = @logs = ();
$data{'callbacks'}{'user_gone'}
    = [ 'cb.a', '', undef, sub { }, 'cb.missing', 'cb.dies', 'cb.b' ];
$sid = $open->('dave');
$close->($sid);
ok( $logged->( 0, qr|pushed user_gone callback was empty string| ),
    'empty name logged at 0' );
ok( $logged->( 0, qr|pushed user_gone callback was undefined| ),
    'undefined name logged at 0' );
ok( $logged->( 0, qr|CODEREF not expected as user_gone| ),
    'CODE ref logged at 0' );
ok( $logged->( 0, qr|user_gone callback 'cb.missing' does not exist| ),
    'missing name logged at 0' );
ok( $logged->(
        0, qr|user_gone callback 'cb.dies' failed : broken on purpose|
    ),
    'failing callback logged at 0'
);
ok( join( ',', map { $ARG->[0] } @calls ) eq 'b,dies,a',
    'callbacks after a failing one still run'
);
ok( !exists $data{'session'}{$sid} && $remaining,
    'failing callback does not stop the close'
);
ok( $code{'base.callbacks.run'}->('nothing-here') == 0,
    'unknown stack is a no-op' );

## cube presence : init pushes the notifier once ##
$data{'callbacks'}{'user_gone'} = [];
$code{'cube.presence.init_code'}->() for 1 .. 2;
ok( "@{ $data{'callbacks'}{'user_gone'} }" eq 'cube.presence.notify',
    'notifier pushed once' );

my $as = sub {    ## a cube command from a session ##
    my ( $name, $from, $args ) = @ARG;
    local $call = { 'session_id' => $from, 'args' => $args };
    return $code{"cube.cmd.$name"}->();
};
my $cm  = $open->('cred-mesh');
my $usr = $open->('unix-admin');
$data{'user'}{'old'}{'last_seen'} = $now - 4200;

my $r = $as->( 'subscribe-presence', $cm, 'unix-admin old nobody prox*' );
ok( $r->{'mode'} eq 'size' && $r->{'data'} =~ m|\n\z|,
    'snapshot rows : multi-line size reply'
);
ok( ( () = $r->{'data'} =~ m|\n|g ) == 3, 'one row per exact name' );
ok( $r->{'data'} =~ m|^present unix-admin [A-J]+$|m, 'snapshot : present' );
ok( $r->{'data'} =~ m|^gone old [A-J]+$|m,           'snapshot : gone' );
ok( $r->{'data'} =~ m|^unknown nobody$|m,            'snapshot : unknown' );
ok( exists $data{'cube'}{'presence'}{'subscribers'}{'cred-mesh'}{'prox*'},
    'subscriber is the session user' );
$r = $as->( 'subscribe-presence', $cm, 'prox*' );
ok( $r->{'mode'} eq 'true' && $r->{'data'} eq 'subscribed',
    'pattern only : single-line true' );
$r = $as->( 'subscribe-presence', $cm, 'a(b)' );
ok( $r->{'mode'} eq 'false', 'raw regex refused' );
$r = $as->( 'subscribe-presence', 999, 'x' );
ok( $r->{'mode'} eq 'false', 'unknown session refused' );

my @lane_subscriptions;
$code{'channels.client.subscribe'}
    = sub { push @lane_subscriptions, $ARG[0]; return TRUE };
my $client_arg = {
    'category' => 'speech',
    'channel'  => 'speech',
    'owner'    => 'unix-admin',
    'on_event' => 'test.event',
};
@sent = ();
ok( $code{'channels.client.presence_subscribe'}->($client_arg) == TRUE
        && @sent == 1
        && $sent[0]{'command'} eq 'cube.subscribe-presence'
        && $sent[0]{'call_args'}{'args'} eq 'unix-admin',
    'client routes its presence subscription through cube'
);
$r = $as->( 'subscribe-presence', $cm, 'unix-admin' );
my $client_reply = {
    'cmd'    => uc( $r->{'mode'} // '' ),
    'data'   => $r->{'data'},
    'params' => $sent[0]{'reply'}{'params'},
};
ok( $code{'channels.client.presence_reply'}->($client_reply) == TRUE
        && @lane_subscriptions == 1
        && $lane_subscriptions[0] == $client_arg,
    'client applies the real cube snapshot and opens its lane'
);
ok( @sent == 2
        && $sent[1]{'command'} eq 'cube.channels.presence'
        && $sent[1]{'call_args'}{'args'} eq
        "unix-admin host-a present $now host-a",
    'real snapshot row retains owner state and decoded timestamp'
);

@sent = ();
$close->($usr);
ok( scalar @sent == 1, 'gone notice sent' );
ok( $sent[0]{'command'} eq 'cred-mesh.presence-gone'
        && $sent[0]{'call_args'}{'args'} =~ m|^unix-admin [A-J]+$|,
    'notice : <subscriber>.presence-gone <user> <ntime-b32>'
);

@sent = ();
my $px = $open->('proxy');
$close->($px);
ok( scalar @sent == 1 && $sent[0]{'call_args'}{'args'} =~ m|^proxy |,
    'pattern subscription hears proxy' );

@sent = ();
my $other = $open->('weather');
$close->($other);
ok( !@sent, 'unsubscribed user sends nothing' );

## a subscriber without a live session is not sent to ##
my $w2 = $open->('watcher');
$as->( 'subscribe-presence', $w2, 'eve' );
my $eve = $open->('eve');
delete $data{'user'}{'watcher'}{'session'};    ## stale table entry ##
@sent = ();
$close->($eve);
ok( !( grep { $ARG->{'command'} =~ m|^watcher\.| } @sent ),
    'no send to a subscriber without a session'
);

## a gone subscriber is dropped, never sent to ##
my $u2 = $open->('unix-admin');
$as->( 'subscribe-presence', $u2, 'cred-mesh' );
@sent = ();
$close->($u2);
ok( !exists $data{'cube'}{'presence'}{'subscribers'}{'unix-admin'},
    'gone subscriber dropped' );
ok( !( grep { $ARG->{'command'} =~ m|^unix-admin\.| } @sent ),
    'gone subscriber not told' );

## unsubscribe ##
$r = $as->( 'unsubscribe-presence', $cm, 'all' );
ok( $r->{'mode'} eq 'true'
        && !exists $data{'cube'}{'presence'}{'subscribers'}{'cred-mesh'},
    'unsubscribe all'
);

say sprintf '%s : %d checks, %d failed', $failed ? 'FAIL' : 'ok', $checks,
    $failed;
exit( $failed ? 1 : 0 );

#,,,.,,.,,,,.,.,.,.,.,.,.,,,,,.,,,..,,,.,,,,,,..,,...,...,.,.,,..,,,,,,.,,.,.,
#5JUEY4FCQHR65BJFSDWVJSJCUA2UAYEE3OZBQWPR2EGRCOIU6TSNJOWIYFBQW3FQB4DD3TMQXJM72
#\\\|R4BWXR5KBHNN2XNEOEKOMWCG5FCQRPNAVBBC5IUO2TM4L5N5UBF \ / AMOS7 \ YOURUM ::
#\[7]2LHL3VO2IXQALUZCC7OGQNYALLVOYUSIAEK2SN2NZ5TORCJ65OAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
