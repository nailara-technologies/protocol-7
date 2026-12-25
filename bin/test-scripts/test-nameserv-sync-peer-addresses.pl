#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;

## nameserv sync peer address fallback : one shared resolver, ordered       ##
## address lists [ ipv6 first ], a connect timeout per address, fallback to ##
## the next address, remembering the address that worked and one log line   ##
## per peer and family [ 2026-10-12, todo YJP ]. it compiles the real       ##
## src/nameserv.sync.* modules and drives them with stubs : base.logs,      ##
## base.str.os_err, event.add_io, event.add_timer, base.callback.cmd_reply, ##
## base.code.call_optional, a fake  io.socket.ip and a fake getaddrinfo. no ##
## zenka started.                                                           ##

use File::Spec;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;

BEGIN {
    my $root_path = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir(
                $RealBin, File::Spec->updir, File::Spec->updir
            )
        )
    );
    $main::root_path = $root_path;
}

use constant { TRUE => 5, FALSE => 0, UNKNOWN => 2 };

my $root_path = $main::root_path;

## state ##

our %data;
our %code;

$data{'nameserv'}{'sync'}{'peers'}                  = {};
$data{'nameserv'}{'sync'}{'client'}{'pending'}      = {};
$data{'nameserv'}{'cfg'}{'sync'}{'connect_timeout'} = 7;
$data{'nameserv'}{'cfg'}{'sync'}{'idle_timeout'}    = 390;

my @log_lines;         ## rendered base.logs output ##
my @io_watches;        ## event.add_io registrations ##
my @timers;            ## event.add_timer registrations ##
my $os_err = '';       ## base.str.os_err source ##
my %replies;           ## cmd_reply results by reply id ##
my @optional_calls;    ## on_done calls ##

$code{'base.logs'} = sub {
    my $level = shift;
    my $fmt   = shift;
    push @log_lines, sprintf $fmt, @ARG;
    return 1;
};
$code{'base.s_warn'}     = sub { return 1 };
$code{'base.str.os_err'} = sub { return $os_err };

$code{'event.add_io'} = sub {
    my $params = shift;
    my $w      = TestWatcher->new($params);
    push @io_watches, $w;
    return $w;
};
$code{'event.add_timer'} = sub {
    my $params = shift;
    my $w      = TestWatcher->new($params);
    push @timers, $w;
    return $w;
};
$code{'base.callback.cmd_reply'} = sub {
    my $reply_id = shift;
    my $result   = shift;
    $replies{$reply_id} = $result;
    return 1;
};
$code{'base.code.call_optional'} = sub {
    my $name   = shift;
    my $state  = shift;
    my $result = shift;
    push @optional_calls, [ $name, $result ];
    return 1;
};

package TestWatcher {

    sub new {
        my $class = shift;
        return bless { active => 1, params => shift }, $class;
    }
    sub is_active { return shift->{'active'} }
    sub cancel    { shift->{'active'} = 0; return 1 }
}

package FakeSock {
    use overload '*{}' => sub { shift->{'fh'} };

    sub new {
        my $class = shift;
        my %opt   = @_;
        open my $fh, '>', File::Spec->devnull or die $!;
        return bless {
            fh             => $fh,
            connected      => $opt{'connected'}      // 0,
            connect_result => $opt{'connect_result'} // 0,
            err            => $opt{'err'}            // 'inprogress'
        }, $class;
    }
    sub connected { return shift->{'connected'} }

    sub connect {
        my $self = shift;
        require Errno;
        if ( $self->{'err'} eq 'refused' ) {
            $! = Errno::ECONNREFUSED();
        } elsif ( $self->{'err'} eq 'inprogress' ) {
            $! = Errno::EINPROGRESS();
        }
        return $self->{'connect_result'};
    }
}

package FakeEvent {

    sub new {
        my $class = shift;
        return bless { w => FakeW->new(shift) }, $class;
    }
    sub w { return shift->{'w'} }
}

package FakeW {
    sub new  { my $class = shift; return bless { data => shift }, $class }
    sub data { return shift->{'data'} }
}

package main;

## fake io.socket.ip : the plan per peer host drives the behaviour ##
my %sock_plan;

require IO::Socket::IP;
no warnings 'redefine', 'once';
*IO::Socket::IP::new = sub {
    my $class = shift;
    my %args  = @_;
    my $plan  = $sock_plan{ $args{'PeerHost'} } // 'connect';
    return undef if $plan eq 'fail';
    return FakeSock->new(
        connected      => $plan eq 'connected' ? 1 : 0,
        connect_result => $plan eq 'connected' ? 1 : 0,
        err            => $plan
    );
};

sub fake_event {    ## event.add_* handlers receive the event ##
    my $data = shift;
    return FakeEvent->new($data);
}

## fake getaddrinfo / getnameinfo : canned, no dns ##

my $gai_results = [];
my $gai_calls   = 0;

*Socket::getaddrinfo = sub {
    $gai_calls++;
    return '', @$gai_results;
};
*Socket::getnameinfo = sub {
    my $addr = shift;
    return '', $addr->{'host'}, 7753;
};

## canned lookup : v4 answer first on purpose, ordering must be fixed ##

$gai_results = [
    {   family => Socket::AF_INET(),
        addr   => { host => '203.0.113.6' }
    },
    {   family => Socket::AF_INET6(),
        addr   => { host => '2001:db8::1' }
    }
];

## module loader : translate p7 syntax, compile as anonymous sub ##

sub translate_code {
    my $code = shift;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>(?=->)}{chr(36).qq|code{'$1'}|}eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $code =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $code;
}

sub load_module {
    my $name = shift;
    my $path = File::Spec->catfile( $root_path, 'src', $name );
    open my $fh, '<', $path or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $src = <$fh>;
    close $fh;

    ## drop signature block [ last 4 lines starting with # ] ##
    $src =~ s{\n#[^\n]*\z}{\n} while $src =~ m{\n#[,\[\\|:][^\n]*\z};

    ## split out strings and comments, translate code segments only ##
    my @seg = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $src, -1;
    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $translated = join '', @seg;
    warn qq|===== $name =====\n$translated\n| if $ENV{'P7_DEBUG'};

    my $sub = eval "sub { $translated }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
    return $sub;
}

for my $mod (
    qw|
    nameserv.sync.addresses
    nameserv.sync.peer.arm
    nameserv.sync.peer.next-addr
    nameserv.sync.peer.handler.connect
    nameserv.sync.peer.handler.timeout
    nameserv.sync.peer.connected
    nameserv.sync.peer.release
    nameserv.sync.peer.fail
    nameserv.sync.client.start
    nameserv.sync.client.next-addr
    nameserv.sync.client.handler.connect
    nameserv.sync.client.handler.connect-timeout
    nameserv.sync.client.connected
    nameserv.sync.client.finish
    nameserv.sync.client.order_worked
    nameserv.sync.client.resolved
    nameserv.sync.peer.connect_addrs
    nameserv.sync.peer.resolved
    base.net.resolve.is_literal
    |
) {
    load_module($mod);
}

## the name lookup child [ base.net.resolve_async ] : queued here, answered ##
## by run_lookups from the canned getaddrinfo -- never inside the caller    ##
my @lookups;
my $lookup_seq  = 0;
my %lookup_plan = ();    ## host -> 'fail' : the lookup answers false ##
my @cancelled;
$code{'base.net.resolve_async'} = sub {
    my $args = shift;
    push @lookups, { %$args, id => ++$lookup_seq };
    return $lookup_seq;
};
$code{'base.net.resolve.cancel'} = sub {
    my $id = shift;
    push @cancelled, $id;
    @lookups = grep { $ARG->{'id'} != $id } @lookups;
    return;
};

sub run_lookups {
    my @now = @lookups;
    @lookups = ();
    foreach my $req (@now) {
        my $fail = ( $lookup_plan{ $req->{'host'} } // '' ) eq 'fail';
        $code{ $req->{'handler'} }->(
            {   ok        => $fail ? 0 : 5,
                id        => $req->{'id'},
                host      => $req->{'host'},
                addresses => $fail
                ? []
                : [ map { $ARG->{'addr'}{'host'} } @$gai_results ],
                why    => $fail ? 'name lookup of x failed [ stub ]' : undef,
                params => $req->{'params'}
            }
        );
    }
    return scalar @now;
}

## assertion helpers ##

my $pass_count = 0;
my $fail_count = 0;

sub check {
    my ( $label, $cond ) = @_;
    if ($cond) {
        $pass_count++;
        printf "ok   : %s\n", $label;
    } else {
        $fail_count++;
        printf "FAIL : %s\n", $label;
    }
    return $cond;
}

sub timer_like {    ## last registered timer matching a handler name ##
    my $name = shift;
    my @hit  = grep { $ARG->{'params'}{'handler'} eq $name } @timers;
    return scalar @hit ? $hit[-1] : undef;
}

sub unreachable_lines {
    return scalar grep {m|unreachable, using|} @log_lines;
}

## --- the resolver : ordering and literals ---------------------------- ##

$gai_calls = 0;
my $list = $code{'nameserv.sync.addresses'}->( 'host-a.example.net', 7753 );
check 'name without a list is refused, no getaddrinfo',
    ( scalar @$list == 0 and $gai_calls == 0 );

$list = $code{'nameserv.sync.addresses'}->(
    'host-a.example.net', 7753,
    [ '203.0.113.6', '2001:db8::1', '203.0.113.6' ]
);

check 'name resolves to two addresses', scalar @$list == 2;
check 'ipv6 ordered first',
    (       $list->[0]{'family'} eq qw| ipv6 |
        and $list->[0]{'host'} eq '2001:db8::1' );
check 'ipv4 ordered second',
    (       $list->[1]{'family'} eq qw| ipv4 |
        and $list->[1]{'host'} eq '203.0.113.6' );

my $v4 = $code{'nameserv.sync.addresses'}->( '127.0.0.1', 7753 );
$gai_calls = 0;
$v4        = $code{'nameserv.sync.addresses'}->( '127.0.0.1', 7753 );
check 'ipv4 literal is a list of one',
    (       scalar @$v4 == 1
        and $v4->[0]{'family'} eq qw| ipv4 |
        and $v4->[0]{'host'} eq '127.0.0.1' );
check 'literal does not call getaddrinfo', $gai_calls == 0;

my $v6 = $code{'nameserv.sync.addresses'}->( '2001:db8::7', 7753 );
check 'ipv6 literal is a list of one',
    (       scalar @$v6 == 1
        and $v6->[0]{'family'} eq qw| ipv6 |
        and $v6->[0]{'host'} eq '2001:db8::7' );

## --- the peer side : timeout fallback, one-time log, failure path ---- ##

my $peers = $data{'nameserv'}{'sync'}{'peers'};
my $pkey  = 'host-a.example.net:7753';

$peers->{$pkey} = {
    host       => 'host-a.example.net',
    port       => 7753,
    ts         => 'ts0',
    backoff    => 13,
    state      => qw| idle |,
    sock       => undef,
    watcher    => undef,
    conn_timer => undef,
    timer      => undef,
    buf        => '',
};
my $peer = $peers->{$pkey};

%sock_plan = (
    '2001:db8::1' => 'connect',    ## stuck in syn-sent ##
    '203.0.113.6' => 'connect'
);

$gai_calls = 0;
$code{'nameserv.sync.peer.arm'}->($pkey);
check 'peer arm : a host name waits in its lookup, no inline getaddrinfo',
    (       $peer->{'state'} eq qw| resolving |
        and scalar @lookups == 1
        and $gai_calls == 0
        and not defined $peer->{'sock'} );
$code{'nameserv.sync.peer.arm'}->($pkey);
check 'peer arm : a second arm while resolving starts no second lookup',
    scalar @lookups == 1;
run_lookups();

check 'peer armed on the ipv6 address first',
    (       $peer->{'addr_idx'} == 0
        and $peer->{'addrs'}[0]{'family'} eq qw| ipv6 |
        and $peer->{'state'} eq qw| connecting |
        and ref $peer->{'sock'} eq qw| FakeSock | );

my $conn_watch = $io_watches[-1];
check 'connect watcher registered',
    ( ref $conn_watch
        and $conn_watch->{'params'}{'handler'} eq
        qw| nameserv.sync.peer.handler.connect |
        and $conn_watch->{'params'}{'data'} eq $pkey );

my $conn_timer = timer_like(qw| nameserv.sync.peer.handler.timeout |);
check 'connect timeout registered',
    (       ref $conn_timer
        and $conn_timer->{'params'}{'after'} == 7
        and $conn_timer->{'params'}{'data'} eq $pkey );

## simulate the connect timeout handler : ipv6 is dead, fall back ##

$code{'nameserv.sync.peer.handler.timeout'}->( fake_event($pkey) );

check 'timeout fell back to the ipv4 address',
    (       $peer->{'addr_idx'} == 1
        and $peer->{'addrs'}[1]{'family'} eq qw| ipv4 |
        and ref $peer->{'sock'} eq qw| FakeSock | );
check 'old connect watcher cancelled', not $conn_watch->{'active'};
check 'old connect timer cancelled',   not $conn_timer->{'active'};

check 'one fallback log line naming both addresses',
    ( unreachable_lines() == 1
        and $log_lines[-1] eq ': sync peer host-a.example.net:7753 : ipv6 '
        . '2001:db8::1 unreachable, using ipv4 '
        . '203.0.113.6' );

## the ipv4 connect times out as well : the existing failure path ##

$code{'nameserv.sync.peer.handler.timeout'}->( fake_event($pkey) );

check 'peer entered the failure path',
    (       $peer->{'state'} eq qw| idle |
        and not defined $peer->{'sock'}
        and scalar grep {m|sync peer host-a.example.net:7753 failed|}
        @log_lines );

my $retry_timer = timer_like(qw| nameserv.sync.peer.arm |);
check 'backoff retry timer registered',
    ( ref $retry_timer and $retry_timer->{'params'}{'after'} == 13 );

check 'fallback family still logged only once', unreachable_lines() == 1;

## the backoff timer delivers the event : arm takes data from it ##

@io_watches = ();
$code{'nameserv.sync.peer.arm'}->( fake_event($pkey) );
run_lookups();

check 're-armed through the event-delivered key',
    (       $peer->{'state'} eq qw| connecting |
        and $peer->{'addr_idx'} == 0
        and $peer->{'addrs'}[0]{'family'} eq qw| ipv6 |
        and scalar @io_watches == 1 );

## the remembered address is tried first next time ##

$peers->{$pkey}{'state'}       = qw| idle |;
$peers->{$pkey}{'addr_worked'} = '203.0.113.6';
$peers->{$pkey}{'conn_timer'}  = undef;
$peers->{$pkey}{'watcher'}     = undef;
$peers->{$pkey}{'sock'}        = undef;

$code{'nameserv.sync.peer.arm'}->($pkey);
run_lookups();

check 'remembered address tried first',
    (       $peer->{'addr_idx'} == 0
        and $peer->{'addrs'}[0]{'host'} eq '203.0.113.6' );

## --- the client side : fallback, finish with error, remembering ------ ##

%sock_plan = (
    '2001:db8::1' => 'connect',    ## stuck in syn-sent ##
    '203.0.113.6' => 'connect'
);

my $pending = $data{'nameserv'}{'sync'}{'client'}{'pending'};
my $id      = $code{'nameserv.sync.client.start'}->(
    {   host     => 'host-a.example.net',
        port     => 7754,
        zone     => undef,
        reply_id => 'reply-1'
    }
);
check 'client start : a host name returns its id before the lookup ends',
    (       defined $id
        and $pending->{$id}{'phase'} eq qw| resolve |
        and scalar @lookups == 1
        and ref timer_like(qw| nameserv.sync.client.timeout |) );
run_lookups();

check 'client start returned an id', defined $id;

my $state = $pending->{$id};
check 'client armed on the ipv6 address first',
    (       ref $state
        and $state->{'addr_idx'} == 0
        and $state->{'addrs'}[0]{'family'} eq qw| ipv6 |
        and ref $state->{'sock'} eq qw| FakeSock | );

my $c_conn_timer
    = timer_like(qw| nameserv.sync.client.handler.connect-timeout |);
check 'client connect timeout registered',
    (       ref $c_conn_timer
        and $c_conn_timer->{'params'}{'after'} == 7
        and $c_conn_timer->{'params'}{'data'} eq $id );

## simulate the connect timeout handler ##

$code{'nameserv.sync.client.handler.connect-timeout'}->( fake_event($id) );

check 'client timeout fell back to the ipv4 address',
    (       $state->{'addr_idx'} == 1
        and $state->{'addrs'}[1]{'family'} eq qw| ipv4 |
        and ref $state->{'sock'} eq qw| FakeSock | );

check 'client fallback log names host:port',
    ( unreachable_lines() == 2
        and $log_lines[-1] eq ': sync peer host-a.example.net:7754 : ipv6 '
        . '2001:db8::1 unreachable, using ipv4 '
        . '203.0.113.6' );

## the ipv4 attempt errors out : finish with an error, nothing left ##

$sock_plan{'203.0.113.6'} = 'refused';
$os_err = 'Connection refused';

$code{'nameserv.sync.client.handler.connect'}->( fake_event($id) );

check 'client connect failure reached the reply route',
    (       ref $replies{'reply-1'}
        and $replies{'reply-1'}{'mode'} eq qw| false |
        and $replies{'reply-1'}{'data'} eq
        'connect failed : Connection refused' );

check 'client pending cleaned up', not exists $pending->{$id};
check 'last address failure adds no fallback line', unreachable_lines() == 2;

## a literal first address that fails resolves nothing : start refuses ##

%sock_plan = (
    '2001:db8::1' => 'fail',        ## route dead at connect time ##
    '203.0.113.6' => 'connected'    ## immediate connect ##
);
$os_err = 'Network is unreachable';

my $id2 = $code{'nameserv.sync.client.start'}->(
    {   host     => 'host-a.example.net',
        port     => 7754,
        zone     => undef,
        reply_id => 'reply-2'
    }
);
run_lookups();

my $state2 = $pending->{$id2};
check 'client skipped the dead ipv6 literal',
    (       defined $id2
        and $state2->{'addr_idx'} == 1
        and $state2->{'phase'} eq qw| last-ts |
        and ref $state2->{'sock'} eq qw| FakeSock | );

check 'already-logged family stays silent', unreachable_lines() == 2;

## the working address is remembered : tried first next time ##

check 'client remembered the working address',
    ( $data{'nameserv'}{'sync'}{'client'}{'addr_worked'}
        {'host-a.example.net:7754'} eq '203.0.113.6' );

my $id3 = $code{'nameserv.sync.client.start'}->(
    {   host     => 'host-a.example.net',
        port     => 7754,
        zone     => undef,
        reply_id => 'reply-3'
    }
);
run_lookups();

check 'client start tries the remembered address first',
    (       defined $id3
        and $pending->{$id3}{'addr_idx'} == 0
        and $pending->{$id3}{'addrs'}[0]{'host'} eq '203.0.113.6' );

## --- a failed lookup takes the old failure paths ------------------- ##

$lookup_plan{'host-b.example.net'} = 'fail';
my $bkey = 'host-b.example.net:7753';
$peers->{$bkey} = {
    host    => 'host-b.example.net',
    port    => 7753,
    backoff => 13,
    state   => qw| idle |,
};
@log_lines = ();
$code{'nameserv.sync.peer.arm'}->($bkey);
run_lookups();
check 'peer : a failed lookup -> peer.fail with resolve : <why>', (
    $peers->{$bkey}{'state'} eq qw| idle |
        and scalar grep {
        m|sync peer host-b.example.net:7753 failed \[ resolve : name lookup|
        } @log_lines
);

my $id4 = $code{'nameserv.sync.client.start'}->(
    {   host     => 'host-b.example.net',
        port     => 7754,
        reply_id => 'reply-4'
    }
);
run_lookups();
check 'client : a failed lookup -> the old log line + connect failed reply',
    (       not exists $pending->{$id4}
        and ( $replies{'reply-4'}{'data'} // '' ) eq 'connect failed'
        and scalar
        grep {m|sync pull connect failed \[ host-b.example.net:7754 \]|}
        @log_lines );

my $id5 = $code{'nameserv.sync.client.start'}->(
    {   host    => 'host-b.example.net',
        port    => 7754,
        peer    => $bkey,
        on_done => 'test.on_done'
    }
);
my @done;
$code{'base.code.call_optional'} = sub {
    my $name = shift;
    push @done, [@ARG] if $name eq 'test.on_done';
    return;
    }
    if not defined $code{'base.code.call_optional'};
my $real_optional = $code{'base.code.call_optional'};
local $code{'base.code.call_optional'} = sub {
    my $name = shift;
    push @done, [@ARG] if $name eq 'test.on_done';
    return $real_optional->( $name, @ARG );
};
run_lookups();
check 'client : a peer pull whose lookup failed reports sync pull refused',
    ( scalar @done and ( $done[0][1]{'data'} // '' ) eq 'sync pull refused' );

## a pull that times out mid-lookup : the lookup is cancelled ##
@cancelled = ();
my $id6 = $code{'nameserv.sync.client.start'}->(
    {   host     => 'host-a.example.net',
        port     => 7754,
        reply_id => 'reply-6'
    }
);
$code{'nameserv.sync.client.timeout'} //= sub {
    my $tid = shift->w->data;
    $code{'nameserv.sync.client.finish'}->(
        $pending->{$tid}, { mode => 'false', data => 'sync pull timeout' }
    );
};
$code{'nameserv.sync.client.finish'}
    ->( $pending->{$id6}, { mode => 'false', data => 'sync pull timeout' } );
check 'client : a timeout mid-lookup cancels the lookup child',
    (       scalar @cancelled == 1
        and scalar @lookups == 0
        and not exists $pending->{$id6} );

## a resolved list with a scoped ipv6 address keeps it ##
my $scoped = $code{'nameserv.sync.addresses'}
    ->( 'host-c.example.net', 7753, [ '192.0.2.8', 'fe80::1%eth0' ] );
check 'a scoped ipv6 address from the child is kept, ipv6 first',
    (       scalar @$scoped == 2
        and $scoped->[0]{'family'} eq qw| ipv6 |
        and $scoped->[0]{'host'} eq 'fe80::1%eth0' );

## every resolved address refused at once : the old start texts ##
%sock_plan = ( '2001:db8::1' => 'fail', '203.0.113.6' => 'fail' );
my $id7 = $code{'nameserv.sync.client.start'}->(
    {   host     => 'host-a.example.net',
        port     => 7755,
        reply_id => 'reply-7'
    }
);
run_lookups();
check 'client : all resolved addresses refused '
    . '-> connect failed, no double text',
    ( not exists $pending->{$id7}
        and ( $replies{'reply-7'}{'data'} // '' ) eq 'connect failed' );
@done = ();
my $id8 = $code{'nameserv.sync.client.start'}->(
    {   host    => 'host-a.example.net',
        port    => 7755,
        peer    => $bkey,
        on_done => 'test.on_done'
    }
);
run_lookups();
check 'client : a peer pull with all addresses refused -> sync pull refused',
    ( scalar @done and ( $done[0][1]{'data'} // '' ) eq 'sync pull refused' );

## a released peer drops its lookup, a late answer is ignored ##
$lookup_plan{'host-b.example.net'} = '';
$peers->{$bkey}{'timer'} = undef;
$code{'nameserv.sync.peer.arm'}->($bkey);
my @late = @lookups;
$code{'nameserv.sync.peer.release'}->($bkey);
@lookups = @late;
run_lookups();
check 'peer : a release mid-lookup cancels it, a late answer is ignored',
    ( $peers->{$bkey}{'state'} eq qw| idle |
        and not defined $peers->{$bkey}{'sock'} );

say '';
say "passed : $pass_count  failed : $fail_count";
exit( $fail_count ? 1 : 0 );

#,,.,,,..,.,,,...,..,,,..,.,.,..,,,.,,...,,..,..,,...,...,...,.,,,.,.,,.,,,,,,
#2FC5ECB6XCGLCXHZZWDJ4EL4J77EHRDRGUSXJF5IMQJ4MDN73GBM2E6U54LZBKKYG5I2AIQR4F672
#\\\|MPOIIIA4RSAF6H7F4MU3QVDVF6Y7YENM26YY2GO4ZLEICV4WQXN \ / AMOS7 \ YOURUM ::
#\[7]NSFOJFERGIBSV7LOL4YPN4T7KNJIVZXYH2QSW5ZGZS3LRGPQBKAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
