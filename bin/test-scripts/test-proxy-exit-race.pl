#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## compile the real exit race, exit choice, verdict lookup, select wrapper,
## connect watch and visit log memory rule. real local listening sockets, stub
## event loop driven by hand, no zenka.

use File::Spec;
use File::Temp qw| tempdir |;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;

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
    my $cref       = eval "sub {\n$prefix\n# line 1 "
        . "\"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR" if not defined $cref;
    $code{$module_name} = $cref;
    return $cref;
}

$code{'base.logs'} = sub {return};
use IO::Socket::IP;
use Socket qw| SOCK_STREAM |;

$code{'base.logs'}     = sub {return};
$code{'base.log'}      = sub {return};
$code{'base.ntime'}    = sub { return 70000000000000 };
$code{'base.cfg_bool'} = sub {
    return ( shift // '' ) =~ m{^(y(es)?|1|5|true|on)$}i ? TRUE : FALSE;
};

## the head start comes from the interval helper : record each call ##
my @interval_calls;
$code{'base.interval.next'} = sub {
    my $args = shift;
    push @interval_calls, $args->{'type'};
    return $args->{'type'} eq 'proxy-exit-race' ? 0.21 : 6.5;
};

## stub event loop : watchers kept, fired by hand ##
package FakeWatcher {
    sub new       { my ( $c, %a ) = @_; return bless { active => 1, %a }, $c }
    sub cancel    { $_[0]{active} = 0; return }
    sub is_active { return $_[0]{active} }
    sub w         { return $_[0] }
    sub data      { return $_[0]{data} }
}
my ( @timers, @ios );
$code{'event.add_timer'} = sub {
    my $w = FakeWatcher->new( %{ shift() } );
    push @timers, $w;
    return $w;
};
$code{'event.add_io'} = sub {
    my $w = FakeWatcher->new( %{ shift() } );
    push @ios, $w;
    return $w;
};

sub fire {
    my $w = shift;
    return           if not $w->{active};
    $w->{active} = 0 if exists $w->{after};
    $code{ $w->{handler} }->($w);
}

sub active_timers {
    return
        grep { $_->{active} and ( $_->{handler} // '' ) =~ m{race} } @timers;
}

## memory feed recorded ##
my @memory;
$code{'proxy.exit.memory.record'} = sub { push @memory, [@_]; return TRUE };

compile_module($_) for qw|
    base.net.site_group proxy.block.group proxy.block.verdict proxy.exit.choose
    proxy.transport.select proxy.outbound.watch_connect
    proxy.outbound.cancel_connect proxy.handler.outbound_connect
    proxy.handler.outbound_connect_timeout proxy.exit.race.eligible
    proxy.exit.race.endpoint proxy.exit.race.start proxy.exit.race.live
    proxy.exit.race.arm proxy.exit.race.handler.head_start
    proxy.exit.race.launch proxy.exit.race.result proxy.exit.race.finish
    proxy.log.visit proxy.outbound.open_addresses base.net.resolve.is_literal
    |;

## the name lookup child [ base.net.resolve_async ] : queued, answered by ##
## hand -- never inside the caller                                        ##
my ( @lookups, @lookup_cancelled );
my $lookup_seq = 0;
$code{'base.net.resolve_async'} = sub {
    my $args = shift;
    push @lookups, { %$args, 'id' => ++$lookup_seq };
    return $lookup_seq;
};
$code{'base.net.resolve.cancel'} = sub {
    my $id = shift;
    push @lookup_cancelled, $id;
    @lookups = grep { $_->{'id'} != $id } @lookups;
    return;
};

sub answer_lookups {
    my @answer = @_;         ## addresses, or ( undef, why ) : a failure ##
    my @now    = @lookups;
    @lookups = ();
    foreach my $req (@now) {
        my $ok = defined $answer[0];
        $req->{'handler'}->(
            {   'ok'        => $ok ? TRUE : FALSE,
                'id'        => $req->{'id'},
                'host'      => $req->{'host'},
                'addresses' => $ok ? [@answer] : [],
                'why'       => $ok ? undef     : $answer[1],
                'params'    => $req->{'params'} // {}
            }
        );
    }
    return scalar @now;
}
$code{'proxy.block.read'} = sub { return {} };

## three local listeners stand for three exits ##
my @listen = map {
    IO::Socket::IP->new(
        LocalHost => '127.0.0.1',
        LocalPort => 0,
        Listen    => 8,
        ReuseAddr => 1
        )
        or die "listen : $!"
} 1 .. 3;
@listen = sort { "127.0.0.1:" . $a->sockport cmp "127.0.0.1:" . $b->sockport }
    @listen;
my @exit        = map { "127.0.0.1:" . $_->sockport } @listen;
my $closed_port = do {
    my $s = IO::Socket::IP->new(
        LocalHost => '127.0.0.1',
        LocalPort => 0,
        Listen    => 1
    );
    my $p = $s->sockport;
    close $s;
    $p;
};
my $dead = "127.0.0.1:$closed_port";

my %profile_type;

sub set_exits {
    my @e = @_;
    $data{'transport'}{'exit_groups'} = {
        'site-a' => { 'example' => $e[0] },
        map { ( "site-$_" => { 'example' => $e[$_] } ) } 1 .. $#e,
    };
}
$code{'transport.profile.match'} = sub { return 'race' };
$code{'transport.profile.load'}  = sub {
    my @e
        = map { values %{$_} } values %{ $data{'transport'}{'exit_groups'} };
    return {
        'transports' => [
            map {
                {   'type'     => $profile_type{$_} // 'direct-tcp',
                    'endpoint' => $_
                }
            } @e
        ]
    };
};
my $select_calls = 0;
$code{'transport.select'} = sub {
    my ( $c, $reply ) = @_;
    $select_calls++;
    $c->{'transport'}{'exit'} = 'single';
    $reply->( { 'type' => 'single' } ) if ref $reply eq 'CODE';
};

$data{'proxy'}{'cfg'}{'exit_race'}
    = { 'enabled' => 'yes', 'width' => 2, 'group_cap' => 4 };

sub ctx {
    my %o = @_;
    return {
        'request' => {
            'method'  => $o{method} // 'GET',
            'url'     => 'http://www.site-a.example/',
            'domain'  => 'www.site-a.example',
            'headers' => $o{headers} // { 'Accept' => '*/*' },
        },
        'session'   => $o{session} // {},
        'transport' => {},
        ( $o{auth} ? ( 'auth' => $o{auth} ) : () ),
    };
}

sub reset_all {
    @timers                      = ();
    @ios                         = ();
    @memory                      = ();
    @interval_calls              = ();
    $select_calls                = 0;
    $data{'proxy'}{'exit_races'} = {};
}

sub accept_peer {
    my $l = shift;
    $l->blocking(0);
    my $peer = $l->accept;
    $l->blocking(1);
    return $peer;
}

sub peer_bytes {    ## bytes the exit side got before eof, undef if open ##
    my $peer = shift // return undef;
    $peer->blocking(1);
    my $rin = '';
    vec( $rin, fileno $peer, 1 ) = 1;
    return undef if not select( my $r = $rin, undef, undef, 1 );
    my $n = sysread( $peer, my $buf, 4096 );
    return $n // -1;
}

## run a context through the wrapper, return the delivered handle list ##
sub run {
    my $c = shift;
    my @got;
    $code{'proxy.transport.select'}->( $c, sub { push @got, shift } );
    return \@got;
}

sub io_for {
    my $port = shift;
    my ($w)
        = grep { $_->{active} and ( $_->{desc} // '' ) =~ m{:\Q$port\E \]} }
        @ios;
    return $w;
}

## -------------------------------------------------------------------- ##
say 'eligibility';
set_exits(@exit);
my $E = \&{ $code{'proxy.exit.race.eligible'} };
my @r;
@r = $E->( ctx(), 'site-a.example' );
ok( $r[0], 'plain GET without login is eligible' );
@r = $E->( ctx( method => 'HEAD' ), 'site-a.example' );
ok( $r[0], 'HEAD is eligible' );
@r = $E->( ctx( method => 'CONNECT' ), 'site-a.example' );
ok( $r[0], 'CONNECT without a known session is eligible' );
@r = $E->( ctx( method => 'POST' ), 'site-a.example' );
ok( !$r[0] && $r[1] eq 'method', 'POST is one exit' );
@r = $E->( ctx( headers => { 'COOKIE' => 'a=1' } ), 'site-a.example' );
ok( !$r[0] && $r[1] eq 'login-header', 'a cookie header is one exit' );
@r = $E->( ctx( headers => { 'authorization' => 'x' } ), 'site-a.example' );
ok( !$r[0], 'an authorization header is one exit' );
@r = $E->(
    ctx(auth => {
            'slots' =>
                { 's' => { 'data' => { 'inject_header' => { 'X' => 1 } } } }
        }
    ),
    'site-a.example'
);
ok( !$r[0] && $r[1] eq 'credential', 'an injected credential is one exit' );
@r = $E->(
    ctx( method => 'CONNECT', auth => { 'has_session' => TRUE } ),
    'site-a.example'
);
ok( !$r[0] && $r[1] eq 'known-session',
    'CONNECT with a known session is one exit'
);
@r = $E->( ctx( session => { 'exit' => $exit[1] } ), 'site-a.example' );
ok( !$r[0] && $r[1] eq 'bound-session',
    'a session bound to an exit is one exit'
);

say 'disabled group \ switch';
$data{'proxy'}{'cfg'}{'exit_race'}{'off_groups'}
    = 'other.example site-a.example';
@r = $E->( ctx(), 'site-a.example' );
ok( !$r[0] && $r[1] eq 'group-off', 'a group in off_groups is one exit' );
reset_all();
my $got = run( ctx() );
ok( $select_calls == 1 && !@ios,
    'off group : transport.select as today, no race connect' );
$data{'proxy'}{'cfg'}{'exit_race'}{'off_groups'} = '';
$data{'proxy'}{'cfg'}{'exit_race'}{'enabled'}    = 'no';
reset_all();
run( ctx() );
ok( $select_calls == 1 && !@ios, 'racing switched off : one exit' );
$data{'proxy'}{'cfg'}{'exit_race'}{'enabled'} = 'yes';
reset_all();
run( ctx( method => 'POST' ) );
ok( $select_calls == 1 && !@ios, 'not eligible : one exit' );
$profile_type{ $exit[1] } = 'socks5';
reset_all();
run( ctx() );
ok( $select_calls == 1 && !@ios,
    'a non direct-tcp exit never races, one exit' );
delete $profile_type{ $exit[1] };

say 'head start, first clean wins';
reset_all();
my $c = ctx();
$got = run($c);
ok( $select_calls == 0,          'race : transport.select not run' );
ok( @ios == 1 || ( @$got == 1 ), 'first racer starts at once' );
ok( ( grep { $_ eq 'proxy-exit-race' } @interval_calls ) == 1,
    'the head start comes from base.interval.next [ proxy-exit-race ]'
);
my ($head) = active_timers();
ok( defined $head && $head->{after} == 0.21,
    'head start timer armed with the helper delay'
);
my $peer0 = accept_peer( $listen[0] );
fire($head);
my $peer1 = accept_peer( $listen[1] );
ok( defined io_for( $listen[1]->sockport ),
    'second racer started after the head start'
);
## the second exit answers first ##
fire( io_for( $listen[1]->sockport ) ) for 1 .. 3;
ok( @$got == 1 && ref $got->[0] eq 'HASH' && $got->[0]{race},
    'one handle delivered once' );
ok( $c->{'transport'}{'exit'} eq $exit[1],
    'the context names the winning exit'
);
ok( ( $c->{'transport'}{'race'}{'status'}{ $exit[0] } // '' ) eq 'cut-off',
    'the slower racer is cut off' );
my $pb = peer_bytes($peer0);
ok( ( $pb // -2 ) == 0,
    'the loser was closed before any byte was sent [ peer sees eof, 0 bytes ]'
);
ok( !io_for( $listen[0]->sockport ) && !active_timers(),
    'no watcher or timer left' );
ok( !%{ $data{'proxy'}{'exit_races'} }, 'the race table is empty again' );

say 'memory feed';
ok( @memory == 1 && $memory[0][1] eq $exit[1] && $memory[0][2],
    'winner counted once as a success, cut off loser not counted'
);
## visit log : the race marker keeps it from counting a second time ##
my $vdir = tempdir( CLEANUP => 1 );
$data{'system'}{'root_path'} = $vdir;
$data{'proxy'}{'cfg'}{'visit_log'} = "$vdir/visit-log.yaml";
my $written;
$code{'file.slurp'}           = sub { my $s = ''; return \$s };
$code{'format.yaml.load_str'} = sub { return {} };
$code{'file.zenka_dir.write'}
    = sub { $written //= ${ $_[1] } if $_[0] =~ m{visit}; return 1 };
$c->{'outcome'}{'connect'} = 'connected';
@memory = ();
my $entry = $code{'proxy.log.visit'}->( $c, 'passthrough' );
ok( !@memory, 'proxy.log.visit does not count a raced visit again' );
ok( ( $entry->{'last_race'} // '' ) =~ m{race won by \Q$exit[1]\E}
        && $entry->{'last_exit'} eq $exit[1],
    'visit log names the winner and the race'
);
my $plain = ctx();
$plain->{'transport'}{'exit'}  = $exit[0];
$plain->{'outcome'}{'connect'} = 'connected';
$code{'proxy.log.visit'}->( $plain, 'passthrough' );
ok( @memory == 1, 'a non raced visit is still counted by proxy.log.visit' );

say 'failure counts, next starts at once';
set_exits( $dead, @exit[ 1, 2 ] );
reset_all();
$c   = ctx();
$got = run($c);
if ( my $w = io_for($closed_port) ) { fire($w) for 1 .. 3 }
ok( ( grep { $_->[1] eq $dead && !$_->[2] } @memory ) == 1,
    'a refused connect counts as a failure' );
my $w1 = io_for( $listen[1]->sockport );
ok( defined $w1,
    'the next racer started without waiting for the head start' );
accept_peer( $listen[1] );
if ($w1) { fire($w1) for 1 .. 3 }
ok( @$got == 1 && $c->{'transport'}{'exit'} eq $exit[1],
    'the next racer won' );

say 'no winner';
set_exits( $dead, "127.0.0.1:$closed_port" . '0' x 0 );
$data{'transport'}{'exit_groups'}{'site-b'} = { 'example' => '127.0.0.1:1' };
reset_all();
$c   = ctx();
$got = run($c);
for ( 1 .. 4 ) {
    fire($_) for grep { $_->{active} } @ios;
    fire($_) for active_timers();
}
ok( @$got == 1 && !defined $got->[0],
    'every racer failed : undef delivered once' );
ok( !defined $c->{'transport'}{'exit'}
        && ref $c->{'transport'}{'race'} eq 'HASH',
    'no exit named, the race marker set [ '
        . 'no direct fallback success counted ]'
);

say 'cap fallback';
set_exits(@exit);
reset_all();
$data{'proxy'}{'cfg'}{'exit_race'}{'group_cap'} = 3;
my $c1 = ctx();
run($c1);                        ## one racer connecting ##
fire($_) for active_timers();    ## two connecting ##
$select_calls = 0;
my $c2 = ctx();
run($c2);
ok( $select_calls == 1, 'cap reached : the next request uses one exit' );
## the cap frees up when the race settles ##
fire($_) for grep {
    $_->{active} and $_->{desc} =~ m|:\Q@{[$listen[0]->sockport]}\E \]|
} @ios;
fire($_) for grep {
    $_->{active} and $_->{desc} =~ m|:\Q@{[$listen[0]->sockport]}\E \]|
} @ios;
ok( $code{'proxy.exit.race.live'}->('site-a.example') == 0,
    'the cap is released when the race settles'
);
## a delayed racer respects the cap too ##
reset_all();
$data{'proxy'}{'cfg'}{'exit_race'}{'group_cap'} = 2;
$data{'proxy'}{'exit_races'}{99} = {
    'group'   => 'site-a.example',
    'settled' => FALSE,
    'racers'  => [ { 'status' => 'connecting' } ],
};
$select_calls = 0;
run( ctx() );
ok( $select_calls == 1, 'cap 2 with one connecting : one exit' );
$data{'proxy'}{'cfg'}{'exit_race'}{'group_cap'} = 4;

say 'late result, delayed racer capped';
reset_all();
my $late = IO::Socket::IP->new(
    PeerHost => '127.0.0.1',
    PeerPort => $listen[2]->sockport
);
my $late_peer = accept_peer( $listen[2] );
$code{'proxy.exit.race.result'}
    ->( 4242, 0, { 'socket' => $late }, 'connected' );
ok( !@memory && ( peer_bytes($late_peer) // -2 ) == 0,
    'a result after the race settled is closed and not counted'
);
$data{'proxy'}{'cfg'}{'exit_race'}{'width'}     = 3;
$data{'proxy'}{'cfg'}{'exit_race'}{'group_cap'} = 3;
$data{'proxy'}{'exit_races'}{98}                = {
    'group'   => 'site-a.example',
    'settled' => FALSE,
    'racers'  => [ { 'status' => 'connecting' } ],
};
$c   = ctx();
$got = run($c);
fire($_) for active_timers();    ## second racer : 3 connecting ##
fire($_) for active_timers();    ## third racer : over the cap ##
my ($race)
    = grep { $_->{'ctx'} && $_->{'ctx'} == $c }
    values %{ $data{'proxy'}{'exit_races'} };
ok( $race && $race->{'racers'}[2]{'status'} eq 'capped',
    'a delayed racer is not started over the cap'
);
$data{'proxy'}{'cfg'}{'exit_race'}{'width'}     = 2;
$data{'proxy'}{'cfg'}{'exit_race'}{'group_cap'} = 4;

say 'host names : the lookup runs in a child';
{
    my @named
        = map { 'exit-' . $_ . '.example:' . $listen[$_]->sockport } 0 .. 2;
    set_exits(@named);
    reset_all();
    @lookups = ();
    my $c   = ctx();
    my $got = run($c);
    ok( @lookups == 1 && !@ios && !@$got,
        'a host name exit : one lookup, no socket yet, nothing delivered' );
    my ($race)
        = grep { $_->{'ctx'} && $_->{'ctx'} == $c }
        values %{ $data{'proxy'}{'exit_races'} };
    ok( $race && $race->{'racers'}[0]{'status'} eq 'connecting',
        'the racer is connecting during its lookup [ counts for the cap ]'
    );
    answer_lookups('127.0.0.1');
    accept_peer( $listen[0] );
    my $w = io_for( $listen[0]->sockport );
    ok( defined $w, 'the answer starts the connect to the resolved address' );
    if ($w) { fire($w) for 1 .. 3 }
    ok( @$got == 1 && ( $c->{'transport'}{'exit'} // '' ) eq $named[0],
        'the resolved racer wins' );

    ## a failed lookup : resolve-failed, not counted against the exit ##
    reset_all();
    @lookups = ();
    $c       = ctx();
    $got     = run($c);
    ($race)
        = grep { $_->{'ctx'} && $_->{'ctx'} == $c }
        values %{ $data{'proxy'}{'exit_races'} };
    answer_lookups( undef, 'name lookup of exit-0.example failed [ stub ]' );
    ok( !@memory
            && $race
            && $race->{'racers'}[0]{'status'} eq 'resolve-failed',
        'a failed lookup : resolve-failed, no exit blamed'
    );
    ok( @lookups == 1, 'the next racer starts its lookup at once' );

    ## the race settles while a racer still resolves : its lookup goes ##
    reset_all();
    @lookups          = ();
    @lookup_cancelled = ();
    set_exits( $exit[0], $named[1] );
    $c   = ctx();
    $got = run($c);
    accept_peer( $listen[0] );
    fire($_) for active_timers();    ## second racer : a lookup ##
    ok( @lookups == 1, 'the delayed racer waits in its lookup' );
    my @late = @lookups;
    fire( io_for( $listen[0]->sockport ) ) for 1 .. 3;
    ok( @$got == 1 && @lookup_cancelled == 1,
        'the race settled : the pending lookup is cancelled' );
    @lookups = @late;
    my $ios_before = scalar @ios;
    answer_lookups('127.0.0.1');
    ok( @ios == $ios_before && @$got == 1,
        'a late answer opens no socket, delivers nothing' );
    set_exits(@exit);
}

say "\n$pass_count passed, $fail_count failed";
exit( $fail_count ? 1 : 0 );

#,,..,.,,,.,,,,,,,...,,.,,.,.,,.,,..,,...,.,.,..,,...,...,...,,.,,..,,,..,.,.,
#GI7RGNKCEMDRV63UZITOX635A7JG6HW254V6ENIZIWDOK2AXV5GUSFLW3HEJPZYR3MF77X6YLLSOK
#\\\|7ULGSWV2647PZ24WI4QZAXZIXKKHNP73O26Z56AAP3A4KC72AW3 \ / AMOS7 \ YOURUM ::
#\[7]VPPW26P65ECB7M2A6PUKNPNG2LBJHWJYPMLTZGPHHHGONDVRJICA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
