#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;

## proxy P3 visit log : compiles the real proxy.outbound.connect_or_use,   ##
## its connect handlers, proxy.handler.connect_ready, client.close and     ##
## proxy.log.visit, and drives them with a small select based fake event   ##
## loop. a refused loopback port must log connect-refused with the exit, a ##
## slow connect [ unroutable address ] must not block the loop. no zenka   ##
## started, restarted or reloaded.                                         ##

use File::Spec;
use File::Temp qw| tempdir |;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;
use Socket     qw| SOCK_STREAM |;
use IO::Socket::IP;
use IO::Select;
use Time::HiRes qw| time |;
use YAML::XS    ();
use File::Path  ();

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

## fake event loop ##
package FakeW {
    sub new       { my ( $c, %a ) = @_; bless { active => 1, %a }, $c }
    sub w         { $_[0] }
    sub data      { $_[0]{data} }
    sub cancel    { $_[0]{active} = 0 }
    sub is_active { $_[0]{active} }
}
my @watchers;
$code{'event.add_io'} = sub {
    my $a = shift;
    my $w = FakeW->new( %$a, kind => 'io' );
    push @watchers, $w;
    return $w;
};
$code{'event.add_timer'} = sub {
    my $a = shift;
    my $w = FakeW->new( %$a, kind => 'timer', at => time + $a->{after} );
    push @watchers, $w;
    return $w;
};

sub run_loop {
    my $until = shift;           ## seconds ##
    my $end   = time + $until;
    my $turns = 0;
    while ( time < $end ) {
        @watchers = grep { $_->{active} } @watchers;
        last if not @watchers;
        $turns++;
        my ( $r, $wr ) = ( IO::Select->new, IO::Select->new );
        for my $w ( grep { $_->{kind} eq 'io' } @watchers ) {
            ( $w->{poll} eq 'w' ? $wr : $r )->add( $w->{fd} );
        }
        my ( $rr, $ww ) = IO::Select->select( $r, $wr, undef, 0.05 );
        my %ready = map { ( fileno($_) // -1 ) => 1 } @{ $rr // [] },
            @{ $ww // [] };
        for my $w (@watchers) {
            next if not $w->{active};
            my $fire
                = $w->{kind} eq 'timer'
                ? time >= $w->{at}
                : $ready{ fileno( $w->{fd} ) // -2 };
            next             if not $fire;
            $w->{active} = 0 if $w->{kind} eq 'timer';
            $code{ $w->{handler} }->($w);
        }
    }
    return $turns;
}

## stubs ##
my @log_lines;
$code{'base.logs'} = sub {
    my ( $lvl, $fmt, @a ) = @_;
    push @log_lines, sprintf $fmt, @a;
    return;
};
$code{'base.log'}   = sub { push @log_lines, $_[1]; return };
$code{'base.ntime'} = sub {'NTIME'};
my @interval_types;
$code{'base.interval.next'} = sub {
    push @interval_types, $_[0]{type};
    return 0.4;
};
my %written;
$code{'file.zenka_dir.write'} = sub {
    my ( $rel, $ref ) = @_;
    $written{$rel} = $$ref;
    ## a real file too : log.visit tests -f before reading ##
    my $path = "$data{'system'}{'root_path'}/$rel";
    ( my $d = $path ) =~ s|/[^/]+\z||;
    File::Path::make_path($d);
    open( my $fh, '>', $path ) or die "write $path : $!";
    print {$fh} $$ref;
    close $fh;
    return TRUE;
};
$code{'file.slurp'} = sub { my $p = shift; my $s = $written{$p} // ''; \$s };
$code{'format.yaml.load_str'}
    = sub { my $y = shift; return {} if not length $y; YAML::XS::Load($y) };

my $dir = tempdir( CLEANUP => 1 );
$data{'system'}{'root_path'} = $dir;
$data{'proxy'}{'cfg'}{'visit_log'} = 'data/yaml/web-proxy/visit-log.yaml';

compile_module($_) for qw|
    proxy.outbound.connect_or_use proxy.handler.outbound_connect
    proxy.handler.outbound_connect_timeout proxy.handler.connect_ready
    proxy.template.passthrough.connect proxy.client.close
    proxy.log.visit proxy.client.send_error
    proxy.outbound.watch_connect proxy.outbound.open_addresses
    base.net.resolve_async base.net.resolve.is_literal
    base.net.resolve.cancel base.net.resolve.deliver
    base.net.resolve.handler.literal base.net.resolve.handler.result
    base.net.resolve.handler.timeout
    |;
$code{'base.s_write'} = sub { length ${ $_[1] } };
$data{'protocol'}{'http'}{'status_codes'} = { 502 => 'Bad Gateway' };

## the log is read back through the absolute path : map it to the write key ##
my $abs_log = "$dir/data/yaml/web-proxy/visit-log.yaml";
$code{'file.slurp'} = sub {
    my $p = shift;
    ( my $rel = $p ) =~ s|\A\Q$dir\E/||;
    my $s = $written{$rel} // '';
    return \$s;
};
$code{'proxy.handler.tunnel_client_to_target'} = sub {return};
$code{'proxy.handler.tunnel_target_to_client'} = sub {return};

sub fake_client {
    my ( $id, $url, $exit ) = @_;
    my ($host) = split m|:|, $url;
    my $ctx    = {
        'request' =>
            { 'method' => 'CONNECT', 'url' => $url, 'domain' => $host },
        'transport' => { 'exit'  => $exit },
        'session'   => { 'ntime' => 'NTIME' },
        'template'  => 'passthrough',
    };
    open( my $null, '>', '/dev/null' ) or die;
    $data{'proxy'}{'clients'}{$id} = { 'sock' => $null, 'context' => $ctx };
    return $ctx;
}

say ':: refused target';
my $probe = IO::Socket::IP->new(
    LocalHost => '127.0.0.1',
    LocalPort => 0,
    Listen    => 1
) or die "listen : $!";
my $port = $probe->sockport;
$probe->close;

my $ctx = fake_client( 'c1', "127.0.0.1:$port", 'exit-a' );
$code{'proxy.template.passthrough.connect'}->( 'c1', $ctx );
run_loop(3);
ok( ( $ctx->{'outcome'}{'connect'} // '' ) eq 'connect-refused',
    'refused port gives connect-refused [ '
        . ( $ctx->{'outcome'}{'connect'} // 'undef' ) . ' ]'
);
ok( not( exists $data{'proxy'}{'clients'}{'c1'} ),
    'client closed after the 502' );
my $log
    = YAML::XS::Load( $written{ 'data/yaml/web-pro' . 'xy/visit-log.yaml' }
        // "--- {}\n" );
my $e = $log->{'127.0.0.1'} // {};
ok( ( $e->{'last_connect'} // '' ) eq 'connect-refused',
    'visit log : last_connect connect-refused'
);
ok( ( $e->{'last_exit'} // '' ) eq 'exit-a', 'visit log : exit recorded' );
ok( ( $e->{'outcomes'}{'exit-a'}{'connect-refused'} // 0 ) == 1,
    'visit log : outcome count per exit' );
ok( ( $e->{'last_status'} // '' ) eq 'tunnel', 'visit log : tunnel status' );
ok( not( exists $e->{'extraction_quality'} ),  'quality stub gone' );

say ':: connected target';
my $srv = IO::Socket::IP->new(
    LocalHost => '127.0.0.1',
    LocalPort => 0,
    Listen    => 5
) or die "listen : $!";
$ctx = fake_client( 'c2', '127.0.0.1:' . $srv->sockport, undef );
$code{'proxy.template.passthrough.connect'}->( 'c2', $ctx );
run_loop(1);
ok( ( $ctx->{'outcome'}{'connect'} // '' ) eq 'connected',
    'listening port gives connected' );
ok( ( $data{'proxy'}{'clients'}{'c2'}{'state'} // '' ) eq 'tunneling',
    'tunnel set up' );
$code{'proxy.client.close'}->('c2');
$log = YAML::XS::Load( $written{'data/yaml/web-proxy/visit-log.yaml'} );
ok( ( $log->{'127.0.0.1'}{'last_exit'} // '' ) eq 'direct',
    'no exit marked logs direct' );
ok( ( $log->{'127.0.0.1'}{'visit_count'} // 0 ) == 2,
    'second visit counted' );
$code{'proxy.client.close'}->('c2');
$log = YAML::XS::Load( $written{'data/yaml/web-proxy/visit-log.yaml'} );
ok( ( $log->{'127.0.0.1'}{'visit_count'} // 0 ) == 2,
    'a visit is logged once' );

say ':: slow connect does not block the loop';
@interval_types = ();
$ctx            = fake_client( 'c3', '10.255.255.1:81', 'exit-b' );
my $t0 = time;
$code{'proxy.template.passthrough.connect'}->( 'c3', $ctx );
my $call_time = time - $t0;
if ( defined $ctx->{'outcome'}{'connect'} ) {
    say "  skip : unroutable address answered at once [ "
        . "$ctx->{'outcome'}{'connect'} ], no slow path here";
} else {
    ok( $call_time < 0.3,
        sprintf 'connect call returns at once [ %.3f s ]', $call_time );
    my $ticks = 0;
    $code{'test.tick'} = sub {
        $ticks++;
        $code{'event.add_timer'}
            ->( { after => 0.05, handler => 'test.tick' } )
            if $ticks < 5;
    };
    $code{'event.add_timer'}->( { after => 0.05, handler => 'test.tick' } );
    run_loop(2);
    ok( $ticks >= 5, "other timers ran during the connect [ $ticks ]" );
    ok( ( $ctx->{'outcome'}{'connect'} // '' ) eq 'connect-timeout',
        'pending connect ends in connect-timeout' );
    ok( ( grep { $_ eq 'proxy-connect' } @interval_types ) == 1,
        'timeout from base.interval.next type proxy-connect'
    );
    $log = YAML::XS::Load( $written{'data/yaml/web-proxy/visit-log.yaml'} );
    ok( ( $log->{'10.255.255.1'}{'last_exit'} // '' ) eq 'exit-b',
        'timeout visit logged with exit' );
}

say ':: host names resolve in a child [ base.net.resolve_async ]';
{
    my $forks = 0;
    local $code{'base.fork'} = sub { $forks++; return CORE::fork };
    my ( $lookup_sleep, @lookup_answer );
    local $code{'base.net.resolve.lookup'} = sub {
        Time::HiRes::sleep($lookup_sleep);
        return @lookup_answer;
    };
    my $gap_run = sub {    ## loop with a 0.02 s tick, returns the max gap ##
        my $seconds = shift;
        my ( $last, $max ) = ( Time::HiRes::time(), 0 );
        my $stop = Time::HiRes::time() + $seconds;
        $code{'test.gap'} = sub {
            my $now = Time::HiRes::time();
            $max  = $now - $last if $now - $last > $max;
            $last = $now;
            $code{'event.add_timer'}
                ->( { after => 0.02, handler => 'test.gap' } )
                if $now < $stop;
        };
        $code{'event.add_timer'}
            ->( { after => 0.02, handler => 'test.gap' } );
        run_loop( $seconds + 0.3 );
        return $max;
    };

    my $srv2 = IO::Socket::IP->new(
        LocalHost => '127.0.0.1',
        LocalPort => 0,
        Listen    => 5
    ) or die "listen : $!";
    ( $lookup_sleep, @lookup_answer ) = ( 0.3, '127.0.0.1' );
    $ctx = fake_client( 'c4', 'site-n.invalid:' . $srv2->sockport, 'exit-n' );
    my $t0 = Time::HiRes::time();
    $code{'proxy.template.passthrough.connect'}->( 'c4', $ctx );
    my $took = Time::HiRes::time() - $t0;
    my $gap  = $gap_run->(0.8);
    ok( $took < 0.1 && $gap < 0.15 && $forks == 1,
        sprintf 'slow lookup : the call returns at once, the loop '
            . 'runs [ call %.3f s, max gap %.3f s, forks %d ]',
        $took,
        $gap,
        $forks
    );
    ok( ( $ctx->{'outcome'}{'connect'} // '' ) eq 'connected',
        'slow lookup : the resolved address connects [ '
            . ( $ctx->{'outcome'}{'connect'} // 'undef' ) . ' ]'
    );
    $code{'proxy.client.close'}->('c4');

    ( $lookup_sleep, @lookup_answer )
        = ( 0.05, undef, 'name lookup of site-f.invalid failed [ stub ]' );
    @log_lines = ();
    $ctx       = fake_client( 'c5', 'site-f.invalid:443', 'exit-f' );
    $code{'proxy.template.passthrough.connect'}->( 'c5', $ctx );
    $gap_run->(0.4);
    ok( ( $ctx->{'outcome'}{'connect'} // '' ) eq 'resolve-failed'
            && grep( {m{direct tcp to site-f\.invalid:443 : resolve-failed}}
            @log_lines ),
        'failed lookup : resolve-failed with the old log line [ '
            . ( $ctx->{'outcome'}{'connect'} // 'undef' ) . ' ]'
    );

    ( $lookup_sleep, @lookup_answer ) = ( 3, '127.0.0.1' );
    $ctx = fake_client( 'c6', 'site-d.invalid:443', 'exit-d' );
    $t0  = Time::HiRes::time();
    $code{'proxy.template.passthrough.connect'}->( 'c6', $ctx );
    $gap = $gap_run->(0.8);
    ok( ( $ctx->{'outcome'}{'connect'} // '' ) eq 'resolve-failed'
            && ( $ctx->{'outcome'}{'connect_detail'} // '' )
            =~ m{no name lookup answer}
            && $gap < 0.15,
        sprintf 'dead resolver : resolve-failed at the '
            . 'wait, no stall [ max gap %.3f s, %s ]',
        $gap,
        $ctx->{'outcome'}{'connect_detail'} // 'undef'
    );

    $forks = 0;
    $ctx   = fake_client( 'c7', '127.0.0.1:' . $srv2->sockport, undef );
    $code{'proxy.template.passthrough.connect'}->( 'c7', $ctx );
    run_loop(0.3);
    ok( $forks == 0 && ( $ctx->{'outcome'}{'connect'} // '' ) eq 'connected',
        "an ip literal starts no lookup child [ forks $forks ]"
    );
    $code{'proxy.client.close'}->('c7');
}

say '';
say sprintf ':: %d passed, %d failed', $pass_count, $fail_count;
exit( $fail_count ? 1 : 0 );

#,,,,,,,,,.,,,...,,,.,,..,,,,,,,,,,,,,,..,,,,,..,,...,...,..,,,,,,,..,,,,,.,,,
#62CVW3EPJQ5EFDWZHBFVWK36GXJKZ3LT2E55TIYMLGUZBB5T5L4CA44A2A7GHY4JLPUVDJOUXWK7S
#\\\|MDZVX53RMGQKKTP5AOFMZPXYBNKV6BGCONV65G2GV4ANMAGZLUC \ / AMOS7 \ YOURUM ::
#\[7]WFNNL7STM2EAFAWYROQGTGTTHL5P6HARVZ4TYTBH77LJTYB7MGBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
