#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;

## brief 64 : host name lookups off the zenka loop  compiles the real       ##
## base.net.resolve_async \ cancel \ deliver \ handlers and drives them on  ##
## a small select loop : the blocking lookup [ base.net.resolve.lookup ] is ##
## a stub that sleeps like a slow or dead resolver, the child is a real     ##
## fork. then external.cmd.connect-orbital with a queued stub resolver. no  ##
## zenka started, no network beyond a localhost lookup.                     ##

use File::Spec;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;
use Socket  qw| AF_UNIX SOCK_STREAM PF_UNSPEC |;
use IO::Select;
use IO::Handle;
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
our $call;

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

## small select loop : io + timer watchers ##
package FakeW {
    sub new       { my ( $c, %a ) = @_; bless { active => 1, %a }, $c }
    sub w         { $_[0] }
    sub data      { $_[0]{data} }
    sub cancel    { $_[0]{active} = 0 }
    sub is_active { $_[0]{active} }
}

package main;

my @watchers;
$code{'event.add_io'} = sub {
    my $w = FakeW->new( %{ shift() }, kind => 'io' );
    push @watchers, $w;
    return $w;
};
$code{'event.add_timer'} = sub {
    my $a = shift;
    my $w = FakeW->new(
        %$a,
        kind => 'timer',
        at   => Time::HiRes::time() + $a->{after}
    );
    push @watchers, $w;
    return $w;
};

## runs the loop for a while, returns the max gap between turns ##
sub run_loop {
    my $until = shift;
    my $end   = Time::HiRes::time() + $until;
    my ( $last, $max ) = ( Time::HiRes::time(), 0 );
    while ( Time::HiRes::time() < $end ) {
        @watchers = grep { $_->{active} } @watchers;
        my $r = IO::Select->new;
        $r->add( $_->{fd} ) for grep { $_->{kind} eq 'io' } @watchers;
        my @ready = $r->count ? $r->can_read(0.02) : ();
        Time::HiRes::sleep(0.02) if not $r->count;
        my %ready = map { ( fileno($_) // -1 ) => 1 } @ready;
        for my $w (@watchers) {
            next if not $w->{active};
            my $fire
                = $w->{kind} eq 'timer'
                ? Time::HiRes::time() >= $w->{at}
                : $ready{ fileno( $w->{fd} ) // -2 };
            next             if not $fire;
            $w->{active} = 0 if $w->{kind} eq 'timer';
            $code{ $w->{handler} }->($w);
        }
        my $now = Time::HiRes::time();
        $max  = $now - $last if $now - $last > $max;
        $last = $now;
    }
    return $max;
}

## stubs ##
my @logged;
$code{'base.logs'} = sub { push @logged, sprintf( $_[1], @_[ 2 .. $#_ ] ) };
$code{'base.log'}  = sub { push @logged, $_[1] };
my $wait = 0.4;
my @interval_types;
$code{'base.interval.next'} = sub {
    push @interval_types, $_[0]{type};
    return $wait;
};
my $forks = 0;
$code{'base.fork'} = sub { $forks++; return CORE::fork };

my ( $lookup_sleep, @lookup_answer ) = ( 0, '127.0.0.1' );
my @lookup_args;
$code{'base.net.resolve.lookup'} = sub {
    @lookup_args = @ARG;
    Time::HiRes::sleep($lookup_sleep) if $lookup_sleep;
    return @lookup_answer;
};

compile_module($_) for qw|
    base.net.resolve_async base.net.resolve.cancel base.net.resolve.deliver
    base.net.resolve.handler.literal base.net.resolve.handler.result
    base.net.resolve.handler.timeout base.net.resolve.is_literal
    |;

my $resolve = $code{'base.net.resolve_async'};
my @got;
my $handler = sub { push @got, shift };

say 'base.net.resolve_async : a slow lookup';
( $lookup_sleep, @lookup_answer ) = ( 0.3, '2001:db8::5', '192.0.2.5' );
@got   = ();
$forks = 0;
my $t0 = Time::HiRes::time();
my $id = $resolve->(
    { host => 'slow.invalid', port => 42, handler => $handler } );
my $took = Time::HiRes::time() - $t0;
ok( defined $id && $took < 0.1 && !@got && $forks == 1,
    sprintf 'returns an id at once, nothing delivered yet [ %.3f s ]',
    $took );
my $gap = run_loop(0.7);
ok( @got == 1
        && $got[0]{'ok'}
        && "@{ $got[0]{'addresses'} }" eq '2001:db8::5 192.0.2.5'
        && $got[0]{'id'} == $id
        && $got[0]{'host'} eq 'slow.invalid',
    'the handler gets the addresses once, in order'
);
ok( $gap < 0.15,
    sprintf 'the loop ran during the lookup [ max gap %.3f s ]', $gap );
ok( !%{ $data{'base'}{'net'}{'resolve'}{'pending'} },
    'nothing pending afterwards' );
ok( grep( { $_ eq 'net-resolve-wait' } @interval_types ),
    'the wait comes from base.interval.next [ net-resolve-wait ]'
);
ok( ref $data{'base'}{'interval'}{'cfg'}{'type'}{'net-resolve-wait'} eq 'HASH'
        && $data{'base'}{'interval'}{'cfg'}{'type'}{'net-resolve-wait'}
        {'cap'},
    'net-resolve-wait gets its defaults'
);

say 'base.net.resolve_async : a code name handler, a failed lookup';
my @named;
$code{'test.resolved'} = sub { push @named, shift };
( $lookup_sleep, @lookup_answer )
    = ( 0.05, undef, 'name lookup of x failed [ stub ]' );
$resolve->(
    {   host    => 'fail.invalid',
        handler => 'test.resolved',
        params  => { 'k' => 'v' }
    }
);
run_loop(0.3);
ok( @named == 1
        && !$named[0]{'ok'}
        && $named[0]{'why'} =~ m{failed \[ stub \]}
        && $named[0]{'params'}{'k'} eq 'v',
    "a failed lookup : ok false, the why, the params [ $named[0]{'why'} ]"
);

say 'base.net.resolve_async : a dead resolver';
( $lookup_sleep, @lookup_answer ) = ( 5, '127.0.0.1' );
@got = ();
$id  = $resolve->( { host => 'dead.invalid', handler => $handler } );
my $pid = $data{'base'}{'net'}{'resolve'}{'pending'}{$id}{'pid'};
$gap = run_loop(0.8);
ok( @got == 1 && !$got[0]{'ok'} && $got[0]{'why'} =~ m{no name lookup answer},
    'at the wait : a failure [ ' . ( $got[0]{'why'} // '?' ) . ' ]'
);
ok( $gap < 0.15, sprintf 'no stall [ max gap %.3f s ]', $gap );
ok( defined $pid && !kill( 0, $pid ), 'the child is killed and reaped' );

say 'base.net.resolve_async : an ip literal';
@got   = ();
$forks = 0;
$id    = $resolve->( { host => '[2001:db8::9]', handler => $handler } );
ok( !@got && $forks == 0, 'no child, nothing delivered inside the call' );
run_loop(0.1);
ok( @got == 1
        && $got[0]{'ok'}
        && "@{ $got[0]{'addresses'} }" eq '2001:db8::9',
    'delivered on the next round, brackets gone'
);

say 'base.net.resolve.cancel';
( $lookup_sleep, @lookup_answer ) = ( 5, '127.0.0.1' );
@got = ();
$id  = $resolve->( { host => 'cancel.invalid', handler => $handler } );
$pid = $data{'base'}{'net'}{'resolve'}{'pending'}{$id}{'pid'};
my $gone = $code{'base.net.resolve.cancel'}->($id);
run_loop(0.6);
ok( ref $gone eq 'HASH' && !@got && !kill( 0, $pid ),
    'cancel : no call back, the child gone'
);
ok( !defined $code{'base.net.resolve.cancel'}->($id),
    'cancel twice : undef' );

say 'base.net.resolve_async : the child holds no inherited socket';
socketpair( my $near, my $far, AF_UNIX, SOCK_STREAM, PF_UNSPEC ) or die $!;
( $lookup_sleep, @lookup_answer ) = ( 2, '127.0.0.1' );
$id = $resolve->( { host => 'fd.invalid', handler => sub {return} } );
Time::HiRes::sleep(0.2);    ## the child closed its copies by now ##
close($near);
my $sel = IO::Select->new($far);
my $eof = 0;
if ( $sel->can_read(0.5) ) { $eof = ( sysread( $far, my $b, 1 ) // -1 ) == 0 }
ok( $eof,
          'a socket the parent closes sees '
        . 'eof at once, not at the child end' );
$code{'base.net.resolve.cancel'}->($id);

say 'base.net.resolve.lookup : a real localhost lookup';
{
    local $code{'base.net.resolve.lookup'};
    compile_module('base.net.resolve.lookup');
    my $literal = $code{'base.net.resolve.is_literal'};
    my @found   = $code{'base.net.resolve.lookup'}->( 'localhost', 42 );
    ok( defined $found[0] && !grep( { !$literal->($_) } @found ),
        "localhost resolves to literals [ @{[ map { $_ // '?' } @found ]} ]"
    );
    @found = $code{'base.net.resolve.lookup'}
        ->( 'localhost', undef, { socktype => 'dgram', addrconfig => 0 } );
    ok( defined $found[0], 'dgram \ no addrconfig : still literals' );
    my ( $none, $why ) = $code{'base.net.resolve.lookup'}->('');
    ok( !defined $none && $why eq 'host required', 'empty host refused' );
    ok( $literal->('192.0.2.1')
            && $literal->('[::1]')
            && !$literal->('a.example')
            && !$literal->('1.2.3'),
        'is_literal : v4, bracketed v6, names, partial addresses'
    );
}

## ---------------------------------------------------------------- ##
say 'external.cmd.connect-orbital';
my ( @lookups, @sends, @replies, @retries );
$code{'base.net.resolve_async'} = sub {
    my $args = shift;
    push @lookups, $args;
    return scalar @lookups;
};
$code{'base.perlmod.load'} = sub {
    my $module = shift;
    eval "require $module; 1" or die $EVAL_ERROR;
    return TRUE;
};
$code{'protocol-7.route-send'}   = sub { push @sends,   shift; return TRUE };
$code{'base.callback.cmd_reply'} = sub { push @replies, [@ARG] };
$code{'external.orbital.push_update'}    = sub {return};
$code{'external.orbital.schedule_retry'} = sub { push @retries, shift };

compile_module($_) for qw|
    external.cmd.connect-orbital external.orbital.connect_ip
    external.orbital.resolved
    |;

sub answer {
    my ( $ok, @addresses ) = @ARG;
    my $req = shift @lookups;
    return $code{ $req->{'handler'} }->(
        {   ok        => $ok,
            id        => 1,
            host      => $req->{'host'},
            addresses => $ok ? \@addresses : [],
            why       => $ok ? undef       : 'name lookup failed [ stub ]',
            params    => $req->{'params'}
        }
    );
}

sub reset_orbital {
    ( @lookups, @sends, @replies, @retries ) = ();
    $data{'external'}{'connections'}                = {};
    $data{'nodes'}{'local-network'}{'online-hosts'} = {};
    $data{'discover'}{'orbital'}{'known'}           = {
        'n1' => {
            'p7ref'    => 'NODE:n1:x',
            'hostname' => 'node-one.example',
            'pkey'     => "\x01" x 32
        },
        'n2' => {
            'p7ref'    => 'NODE:n2:x',
            'hostname' => '192.0.2.44',
            'pkey'     => "\x02" x 32
        },
    };
}
my $orbital = $code{'external.cmd.connect-orbital'};

reset_orbital();
$data{'nodes'}{'local-network'}{'online-hosts'}{'node-one.example'}
    = { 'ip_addr' => '192.0.2.10' };
$call = { 'args' => 'NODE:n1:x', 'reply_id' => 7 };
my $reply = $orbital->();
ok( !@lookups
        && ( $reply->{'mode'} // '' ) eq 'true'
        && $sends[0]{'call_args'}{'args'}
        =~ m{^node-one\.example 192\.0\.2\.10 },
    'a known online ip : no lookup, connects at once'
);

reset_orbital();
$call  = { 'args' => 'NODE:n2:x', 'reply_id' => 7 };
$reply = $orbital->();
ok( !@lookups
        && ( $reply->{'mode'} // '' ) eq 'true'
        && $sends[0]{'call_args'}{'args'} =~ m{ 192\.0\.2\.44 },
    'an ipv4 literal host : no lookup'
);

reset_orbital();
$call  = { 'args' => 'NODE:n1:x', 'reply_id' => 8 };
$reply = $orbital->();
ok( @lookups == 1 && !@sends && ( $reply->{'mode'} // '' ) eq 'deferred',
    'a host name : one lookup, a deferred reply, nothing sent yet'
);
answer( TRUE, '2001:db8::1', '192.0.2.11' );
ok( @sends == 1
        && $sends[0]{'call_args'}{'args'} =~ m{ 192\.0\.2\.11 }
        && @replies == 1
        && $replies[0][0] == 8
        && $replies[0][1]{'mode'} eq 'true',
    'the answer : the first ipv4 address [ '
        . 'v6 first in the list ], the reply follows'
);
ok( ( $data{'external'}{'connections'}{'node-one.example'}{'ip'} // '' ) eq
        '192.0.2.11',
    'the connection state holds the resolved ip'
);

reset_orbital();
$call = { 'args' => 'NODE:n1:x', 'reply_id' => 9 };
$orbital->();
answer( TRUE, '2001:db8::1' );
ok( !@sends
        && @replies == 1
        && $replies[0][1]{'mode'} eq 'false'
        && $replies[0][1]{'data'} =~ m{could not resolve ip for node-one},
    'only ipv6 addresses : could not resolve ip, as with gethostbyname'
);

reset_orbital();
$call = { 'args' => 'NODE:n1:x', 'reply_id' => 10 };
$orbital->();
answer(FALSE);
ok( !@sends
        && !@retries
        && @replies == 1
        && $replies[0][1]{'data'} =~ m{could not resolve ip},
    'a failed lookup : the old false reply, no retry scheduled'
);

## the retry timer path : no reply, a removed connection drops the retry ##
reset_orbital();
$call = { 'args' => 'stale', 'reply_id' => 99 };    ## a stale $call ##
my $ev = FakeW->new( data => { 'args' => 'NODE:n1:x node-one.example' } );
$data{'external'}{'connections'}{'node-one.example'}
    = { 'status' => 'error' };
$reply = $orbital->($ev);
ok( @lookups == 1
        && ( $reply->{'mode'} // '' ) eq 'true'
        && $lookups[0]{'params'}{'reply_id'} eq '',
    'timer path : a lookup, no reply route taken from a stale $call'
);
delete $data{'external'}{'connections'}{'node-one.example'};
answer( TRUE, '192.0.2.12' );
ok( !@sends && !@replies,
    'timer path : disconnected during the lookup -> the retry is dropped' );

reset_orbital();
$data{'external'}{'connections'}{'node-one.example'}
    = { 'status' => 'error' };
$orbital->($ev);
answer( TRUE, '192.0.2.12' );
ok( @sends == 1 && !@replies, 'timer path : resolved, connects, no reply' );

say '';
say "passed : $pass_count  failed : $fail_count";
exit( $fail_count ? 1 : 0 );

#,,,.,,,.,,,,,..,,...,,..,,,,,,,.,,..,.,,,.,.,..,,...,.,.,.,.,.,,,..,,..,,.,,,
#DIO2PEAC7I4ZI3S3WR5AVE7TBSBR34QOPNZH2LZPWZY666PHEN4UIY2AVWSMLTCRDE2IRZAHAE4FM
#\\\|CB5YKNNNNJM76GKFSCM2XCXHZGALHBVKFZTH2EWN3IOOEHOOB3L \ / AMOS7 \ YOURUM ::
#\[7]2Z2H5ELJ2T5SNASKWBRJTPNU7NWXAZGBWJ5VU3BAY5UWZAGH7WDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
