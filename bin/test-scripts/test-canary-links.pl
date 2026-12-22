#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use File::Temp  qw| tempdir |;
use FindBin     qw| $RealBin |;
use Cwd         qw| abs_path |;
use Time::HiRes ();

BEGIN {
    *CORE::GLOBAL::time = sub() {1_900_000_000}
}

## canary phase 3 : exact links on a dedicated vhost. the real http parser,
## request handler, route dispatcher, static miss, 404 writer and canary layer
## run here over a real private store. timers and the clock are driven by
## hand. network accepts, cube, notify and proxy are stub boundaries what only
## a live httpd or httpsd shows : see the report

use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up = File::Spec->updir;
    $main::root_path = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    unshift @INC,
        File::Spec->catdir( $main::root_path, qw| data lib-path pm | );
}
use bytes;
use HTTP::Date                qw| time2str |;
use HTTP::Request             ();
use URI                       ();
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use AMOS7::B32                ();
use Crypt::PRNG::Fortuna      ();
use Digest::BMW               ();

*main::encode_b32r = \&AMOS7::B32::encode_b32r;

our ( %data, %code, %keys );
my ( $checks, $failed ) = ( 0, 0 );

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $checks++;
    $failed++ if not $cond;
    say $cond ? "ok   : $label" : "FAIL : $label";
}

sub slurp_src {
    my $path = File::Spec->catfile( $main::root_path, @ARG );
    open( my $fh, '<:encoding(UTF-8)', $path ) or die "cannot read $path";
    local $RS = undef;
    return scalar <$fh>;
}

sub slurp_raw {
    return '' if not -f $ARG[0];
    open( my $fh, '<:raw', $ARG[0] ) or return '';
    local $RS = undef;
    return scalar(<$fh>) // '';
}

my @names = qw|
    base.interval.next base.interval.rhythm.non-linear
    base.chk-sum.bmw.512.B32 base.base32.encode
    httpd.request_handler httpsd.request_handler httpd.send_error_page
    httpd.send_raw_html httpd.new_header httpd.status_codes
    httpd.determine_host httpd.http_get httpd.http_head httpd.http_post
    httpd.route_dispatcher httpd.serve_static
    |;
{
    opendir( my $dh, File::Spec->catdir( $main::root_path, 'src' ) ) or die;
    push @names, sort grep {m{\Acanary\.}} readdir $dh;
}
foreach my $name (@names) {
    my $src = slurp_src( 'src', $name );
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;
    $code{$name}
        = eval "no bytes; use File::stat; use open qw| "
        . ":encoding(UTF-8) |; sub {\n# line 1 \"$name\"\n"
        . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
}

my $base  = tempdir( CLEANUP => 1 );
my $site  = tempdir( CLEANUP => 1 );
my $priv  = "$base/canary-private";
my $clock = 1_900_000_000;
my $ntime = sub { ( $clock - 1_023_228_000 ) * 4200 };
my $rng   = Crypt::PRNG::Fortuna->new;
my ( @logs,          @sent,           @timers,       @captures );
my ( $observe_calls, $dispatch_calls, $static_calls, $proxy_calls )
    = ( 0, 0, 0, 0 );

$code{'base.logs'} = sub {
    my @a = @ARG;
    shift @a if @a > 1 and defined $a[0] and $a[0] =~ m{\A[\d:]+\z};
    no warnings;
    push @logs, sprintf( shift(@a) // '', @a );
};
$code{'base.log'} = $code{'base.logs'};
$code{'base.s_warn'}
    = sub { push @logs, sprintf $ARG[0], @ARG[ 1 .. $#ARG ] };
$code{'base.ntime'} = $ntime;
$code{'base.ntime.b32'}
    = sub { encode_b32r( sprintf '%d', $ntime->() ) };
$code{'base.time'}           = sub { Time::HiRes::time() };
$code{'base.prng.bytes'}     = sub { $rng->bytes( $ARG[0] ) };
$code{'base.perlmod.load'}   = sub { eval "require $ARG[0]; 1" };
$code{'base.perlmod.loaded'} = sub {
    ( my $f = "$ARG[0].pm" ) =~ s|::|/|g;
    exists $INC{$f};
};
$code{'chk-sum.bmw.512.B32'}        = $code{'base.chk-sum.bmw.512.B32'};
$code{'base32.encode'}              = $code{'base.base32.encode'};
$code{'base.sort'}                  = sub { sort @ARG };
$code{'base.context.list'}          = sub {@ARG};
$code{'base.parser.ellipse_center'} = sub {
    my ( $text, $max ) = @ARG;
    return substr( $text, 0, $max // 80 );
};
$code{'base.session.calc_cmd_stats'}   = sub { length ${ $ARG[1] } };
$code{'httpd.vhost_template_resolver'} = sub {undef};
$code{'canary.session.ask'}            = sub {TRUE};
$code{'proxy.log.visit'}               = sub { $proxy_calls++; TRUE };
$code{'httpsd.request_capture.write'} = sub { push @captures, $ARG[0]; TRUE };
$code{'protocol-7.route-send'}        = sub { push @sent,     $ARG[0]; TRUE };

{

    package T;
    sub cancel { $_[0]{'live'} = 0 }
}
$code{'event.add_timer'} = sub {
    my $t = bless { 'p' => $ARG[0], 'live' => 1 }, 'T';
    push @timers, $t;
    return $t;
};
my $fire_h = sub {
    my $want = shift;
    my @due  = grep {
        $ARG->{'live'} and ( $ARG->{'p'}{'handler'} // '' ) eq $want
    } @timers;
    foreach my $t (@due) {
        $t->{'live'} = 0;
        $code{ $t->{'p'}{'handler'} }->(undef);
    }
    return scalar @due;
};
my $flush = sub {
    $ARG->{'live'} = 0
        foreach
        grep { ( $ARG->{'p'}{'handler'} // '' ) eq 'canary.writer.flush' }
        @timers;
    delete $data{'canary'}{'writer'}{'timer'};
    $code{'canary.writer.flush'}->(undef);
};

$data{'system'}{'zenka'}{'name'}          = 'httpd';
$data{'protocol'}{'http'}{'status_codes'} = $code{'httpd.status_codes'}->();
$data{'http'}{'handler'}                  = {
    'get'  => 'httpd.http_get',
    'head' => 'httpd.http_head',
    'post' => 'httpd.http_post',
    'put'  => 'httpd.http_get',
};
$data{'httpd'}{'site_dir'} = $site;
$data{'httpd'}{'cfg'}{'hostnames'} = {
    'canary-a.test' => "$site/empty",
    'default'       => "$site/default",
};
mkdir "$site/empty";
mkdir "$site/default";
$data{'httpd'}{'cfg'}{'default_site_name'} = 'default';
$data{'canary'}{'cfg'}{'private_dir'}      = $priv;
$data{'canary'}{'cfg'}{'owner'}            = 'owner';
$data{'canary'}{'cfg'}{'batch_seconds'}    = 30;
$data{'canary'}{'cfg'}{'queue_max'}        = 4096;

foreach my $type (
    [ 'canary-writer',         0.21, 1.3, 89 ],
    [ 'canary-alarm-summary',  89,   1.3, 987 ],
    [ 'canary-alarm-retry',    3,    1.4, 377 ],
    [ 'canary-presence-retry', 8,    1.2, 377 ],
    [ 'canary-link-index',     13,   1.3, 233 ],
) {
    $data{'base'}{'interval'}{'cfg'}{'type'}{ $type->[0] } = {
        'start'      => $type->[1],
        'factor'     => $type->[2],
        'cap'        => $type->[3],
        'cap_jitter' => 1,
    };
}

my $real_observe = $code{'canary.http.observe'};
$code{'canary.http.observe'} = sub {
    $observe_calls++;
    $real_observe->(@ARG);
};
my $real_dispatch = $code{'httpd.route_dispatcher'};
$code{'httpd.route_dispatcher'} = sub {
    $dispatch_calls++;
    $real_dispatch->(@ARG);
};
my $real_static = $code{'httpd.serve_static'};
$code{'httpd.serve_static'} = sub {
    $static_calls++;
    $real_static->(@ARG);
};

my $next_id = 100;

sub request {
    my (%o)          = @ARG;
    my $saved_canary = delete $data{'canary'} if $o{'without_canary'};
    my $id           = $next_id++;
    my $method       = $o{'method'} // 'GET';
    my $uri          = $o{'uri'}    // '/missing';
    my $host         = $o{'host'}   // 'canary-a.test';
    my $fh           = "FH$id";
    my %header       = ( 'Host' => $host, %{ $o{'headers'} // {} } );
    my $raw          = "$method $uri HTTP/1.1\r\n";
    $raw .= join '', map {"$_: $header{$_}\r\n"} sort keys %header;
    $raw .= "\r\n";
    $data{'session'}{$id} = {
        'handle'     => $fh,
        'start_time' => $clock,
        'buffer'     => { 'input'  => $raw, 'output' => '' },
        'response'   => { 'params' => {} },
    };
    $data{'handle'}{$fh} = {
        'peerhost' => $o{'peer'} // '192.0.2.20',
        'peerport' => $o{'port'} // 41000,
    };
    my $handler
        = $o{'https'} ? 'httpsd.request_handler' : 'httpd.request_handler';
    my $rc = $code{$handler}->( FakeWatcher->new($id) );
    $data{'canary'} = $saved_canary if $o{'without_canary'};
    return {
        'id'   => $id,
        'rc'   => $rc,
        'out'  => $data{'session'}{$id}{'buffer'}{'output'},
        'time' => $o{'elapsed'} // 0,
    };
}

sub timed_request {
    my (%o)   = @ARG;
    my $start = Time::HiRes::time();
    my $r     = request(%o);
    $r->{'time'} = Time::HiRes::time() - $start;
    return $r;
}

my $best_ratio = sub {
    my ($with) = @_;
    my $best;
    foreach my $round ( 1 .. 4 ) {
        my ( $a, $b ) = ( 0, 0 );
        foreach my $n ( 1 .. 80 ) {
            my $x
                = timed_request( 'uri' => '/missing', 'without_canary' => 1 );
            my $y = timed_request( 'uri' => '/missing' );
            $a += $x->{'time'};
            $b += $y->{'time'};
        }
        my $ratio = $a ? $b / $a : 99;
        $best = $ratio if not defined $best or $ratio < $best;
    }
    return $best;
};

package FakeWatcher {
    sub new   { my ( $c, $id ) = @_; return bless { id => $id }, $c }
    sub data  { return $_[0]{'id'} }
    sub stop  {return}
    sub start {return}
    sub w     { return $_[0] }
}

package main;

my $queue = sub { $data{'canary'}{'queue'} // [] };
my $hits  = sub {
    my ( $frames, $torn, $why ) = $code{'canary.store.read'}->('hits');
    return $frames ? grep { $ARG->{'fields'}{'type'} eq 'hit' } @$frames : ();
};
my $mode_of = sub { my @s = CORE::stat( $ARG[0] ); @s ? $s[2] & 07777 : -1 };

say ': 1 : no links : no observer, timer, route or measurable request cost';
my $idle_before = scalar @timers;
my $idle        = request();
ok( $idle->{'out'} =~ m{\AHTTP/1\.1 404 Not Found\r\n},
    'idle : an ordinary missing path is 404'
);
ok( $observe_calls == 0 && !exists $data{'canary'}{'http_routes'},
    'idle : no observer call and no route autovivification'
);
ok( @timers == $idle_before, 'idle : the request creates no timer' );
my $idle_ratio = $best_ratio->();
ok( $idle_ratio < 1.35,
    sprintf 'idle : guarded and absent-canary timing ratio %.3f',
    $idle_ratio );

$code{'canary.init_code'}->();
my $status_codes = delete $data{'protocol'}{'http'}{'status_codes'};
$code{'canary.http.init_code'}->();
$data{'protocol'}{'http'}{'status_codes'} = $status_codes;
ok( $data{'canary'}{'http'}{'reply_body'} =~ m{404 Not Found},
    'init : the fixture is complete before httpd status initialization'
);
ok( !-e $priv, 'init : no private file before drop_privs' );
ok( ( $data{'canary'}{'cfg'}{'link_reply'} // '' ) eq 'not-found',
    'init : one cfg key selects the small not-found reply'
);
ok( $fire_h->('canary.http.index.load') == 1
        && !exists $data{'canary'}{'http_routes'},
    'index : no file means no routes'
);
my $initialized_timers = scalar @timers;
request();
ok( $observe_calls == 0 && @timers == $initialized_timers,
    'initialized idle : no observer call or request timer without links'
);

say ': 2 : private placement and exact route index';
my $placed = $code{'canary.link.place'}->(
    {   'vhost'      => 'canary-a.test',
        'label'      => 'private link place',
        'host_label' => 'host-a',
        'zenka'      => 'httpd',
    }
);
ok( ( $placed->{'mode'} // '' ) eq 'true', 'place : true' );
my ($link_id)
    = grep { ( $data{'canary'}{'placements'}{$ARG}{'kind'} // '' ) eq 'link' }
    keys %{ $data{'canary'}{'placements'} };
ok( defined $link_id && $link_id =~ m|\Acanary\.link\.[A-Z2-7]{32,64}\z|,
    'place : native random link id' );
my ($token) = $link_id =~ m{([A-Z2-7]+)\z};
my $link_path = "/$token";
ok( $data{'canary'}{'placements'}{$link_id}{'locator'} eq
        "http://canary-a.test$link_path",
    'place : the full URL stays in the private locator'
);
ok( $mode_of->("$priv/link-index") == 0600,
    'index : private route index mode 0600'
);
my $index_text = slurp_raw("$priv/link-index");
ok( $index_text
        =~ m{\Alink\.httpd\.canary-a\.test\.$token = \Q$link_id\E\n\z},
    'index : exact zenka, vhost and random path token'
);
ok( $index_text !~ m{private link place|host-a},
    'index : private labels stay out of the route index'
);
ok( $code{'canary.link.template'}->() =~ m{<vhost-a>}
        && $code{'canary.link.template'}->() =~ m{<random-path>},
    'template : placeholders only'
);
ok( $code{'canary.http.index.load'}->() == 1,
    'index : one exact route loaded'
);

say ': 3 : exact host and path for GET, HEAD and another method';
my $get = request(
    'uri'     => $link_path,
    'headers' => { 'User-Agent' => 'probe-a' }
);
my $head = request( 'method' => 'HEAD', 'uri' => $link_path );
my $put  = request( 'method' => 'PUT',  'uri' => $link_path );
ok( @{ $queue->() } == 3, 'hits : GET, HEAD and PUT each queue one hit' );
my ( $get_ev, $head_ev, $put_ev ) = @{ $queue->() };
ok( ( $get_ev->{'method'} // '' ) eq 'GET'
        && ( $head_ev->{'method'} // '' ) eq 'HEAD'
        && ( $put_ev->{'method'}  // '' ) eq 'PUT',
    'hits : methods retained'
);
ok( ( $get_ev->{'peer_host'} // '' ) eq '192.0.2.20'
        && ( $get_ev->{'peer_port'} // '' ) == 41000
        && length( $get_ev->{'observed'} // '' ),
    'hits : time and accepted socket peer retained'
);
ok( ( $get_ev->{'vhost'} // '' ) eq 'canary-a.test'
        && ( $get_ev->{'user_agent'} // '' ) eq 'probe-a'
        && length( $get_ev->{'session'} // '' ),
    'hits : vhost, agent and session retained'
);
ok( ( $get_ev->{'path_id'} // '' ) eq $token,
    'hits : path token identifies the private placement' );
my $before_wrong = scalar @{ $queue->() };
request( 'uri' => $link_path, 'host' => 'wrong.test' );
request( 'uri' => "$link_path-wrong" );
request( 'uri' => $link_path, 'host' => 'unknown.test' );
ok( @{ $queue->() } == $before_wrong,
    'misses : wrong host, path and default fallback do not hit' );

say ': 4 : bounded agents and private query checksums';
request( 'uri' => $link_path );
request(
    'uri'     => $link_path,
    'headers' => { 'User-Agent' => 'A' x 600 },
);
my $secret_query = 'token=private-query-value';
request(
    'uri'     => "$link_path?$secret_query",
    'headers' => { 'User-Agent' => "agent\twith\x01control\x7f" },
);
my ( $missing_agent, $long_agent, $query_ev ) = @{ $queue->() }[ -3, -2, -1 ];
ok( ( $missing_agent->{'user_agent'} // '' ) eq 'none',
    'agent : a missing field is explicit' );
ok( length( $long_agent->{'user_agent'} // '' ) <= 96,
    'agent : a very long field is bounded'
);
ok( length( $query_ev->{'event_id'} // '' )
        && ( $query_ev->{'user_agent'} // '' ) !~ m{[[:cntrl:]]},
    'agent : controls are sanitized without losing the event id'
);
ok( ( $query_ev->{'canary_id'} // '' ) eq $link_id,
    'query : identity does not change' );
my $expected_sum = $code{'chk-sum.bmw.512.B32'}->( \"$secret_query" );
ok( ( $query_ev->{'query_sum'} // '' ) eq $expected_sum,
    'query : only its BMW-512 checksum is retained'
);
ok(
    (   not grep { index( join( ' ', values %$ARG ), $secret_query ) >= 0 }
            @{ $queue->() }
    ),
    'query : raw query text is absent from every queued hit'
);

say ': 5 : byte-identical ordinary 404 and non-interference';
@logs     = ();
@captures = ();
my $plain_get  = request( 'uri'    => '/missing' );
my $plain_head = request( 'method' => 'HEAD', 'uri' => '/missing' );
my $plain_put  = request( 'method' => 'PUT',  'uri' => '/missing' );
ok( $get->{'out'} eq $plain_get->{'out'},
    'reply : canary GET bytes and headers equal a plain 404' );
ok( $head->{'out'} eq $plain_head->{'out'},
    'reply : canary HEAD bytes and headers equal a plain 404' );
ok( $put->{'out'} eq $plain_put->{'out'},
    'reply : another method gets the same plain 404 fixture' );
my $canary_ratio;

foreach my $round ( 1 .. 4 ) {
    my ( $plain_time, $canary_time ) = ( 0, 0 );
    foreach my $n ( 1 .. 40 ) {
        $plain_time  += timed_request( 'uri' => '/missing' )->{'time'};
        $canary_time += timed_request( 'uri' => $link_path )->{'time'};
    }
    my $ratio = $plain_time ? $canary_time / $plain_time : 99;
    $canary_ratio = $ratio
        if not defined $canary_ratio or $ratio < $canary_ratio;
}
ok( $canary_ratio < 1.35,
    sprintf 'reply : canary and plain 404 timing ratio %.3f',
    $canary_ratio
);
ok( $get->{'out'} !~ m{\r\nLocation:}i && $get->{'out'} =~ m{404 Not Found},
    'reply : small not-found with no redirect' );
ok( ( not grep { index( $ARG, $token ) >= 0 } @logs ),
    'logs : the canary URL stays out of ordinary request logs'
);
ok( ( not grep { index( $ARG->{'uri'} // '', $token ) >= 0 } @captures ),
    'capture : the canary URL stays out of HTTPS crash capture'
);

my $dispatch_before = $dispatch_calls;
my $static_before   = $static_calls;
my $sent_before     = scalar @sent;
my $proxy_before    = $proxy_calls;
my $base_out        = request( 'uri' => $link_path )->{'out'};
ok( $dispatch_calls == $dispatch_before && $static_calls == $static_before,
    'reply : no route dispatch, file lookup or outbound fetch'
);
ok( @sent == $sent_before && $proxy_calls == $proxy_before,
    'reply : no synchronous notify or proxy visit work'
);
{
    local $code{'canary.hit.record'} = sub { die "forensics absent\n" };
    ok( request( 'uri' => $link_path )->{'out'} eq $base_out,
        'reply : absent forensics leaves identical bytes'
    );
}
{
    local $code{'canary.writer.arm'} = sub { die "writer absent\n" };
    ok( request( 'uri' => $link_path )->{'out'} eq $base_out,
        'reply : absent writer leaves identical bytes'
    );
}
{
    local $code{'protocol-7.route-send'}
        = sub { Time::HiRes::sleep(0.02); die };
    ok( request( 'uri' => $link_path )->{'out'} eq $base_out,
        'reply : slow absent notify is not in the request path'
    );
}

say ': 6 : direct and proxy-traversed provenance and the common writer';
my $direct  = request( 'uri' => $link_path, 'peer' => '198.51.100.44' );
my $proxied = request(
    'uri'     => $link_path,
    'peer'    => '192.0.2.254',
    'headers' => { 'X-Forwarded-For' => '203.0.113.99' },
);
my ( $direct_ev, $proxy_ev ) = @{ $queue->() }[ -2, -1 ];
ok( ( $direct_ev->{'peer_host'} // '' ) eq '198.51.100.44'
        && ( $proxy_ev->{'peer_host'} // '' ) eq '192.0.2.254',
    'provenance : direct and proxy requests retain the accepted peer'
);
ok( $proxy_ev->{'peer_host'} ne '203.0.113.99',
    'provenance : forwarding headers never replace the socket peer' );
ok( $proxy_calls == 0, 'proxy : visit summaries remain correlation only' );
my $https = request( 'uri' => $link_path, 'https' => 1 );
ok( $data{'session'}{ $https->{'id'} }{'is_https'},
    'https : the shared request hook covers the httpsd bridge'
);
ok( ( $queue->()->[-1]{'link'} // '' ) eq 'https'
        && ( $queue->()->[-1]{'peer_host'} // '' ) eq '192.0.2.20',
    'https : scheme and socket peer reach the same event path'
);
ok( ( not grep { index( $ARG->{'uri'} // '', $token ) >= 0 } @captures ),
    'https : an exact hit bypasses ordinary request capture'
);

$data{'canary'}{'presence'}{'owner'}{'state'} = 'present';
my $queued_before_flush = scalar @{ $queue->() };
$flush->();
my @journal = $hits->();
ok( @journal == $queued_before_flush,
    'journal : queued exact hits reached the common writer' );
ok( $code{'canary.chain.verify'}->('hits')->{'ok'},
    'journal : the BMW chain verifies' );
ok( $code{'canary.chain.verify'}->('lifecycle')->{'ok'},
    'lifecycle : the BMW chain verifies' );
ok(
    (   not grep {
            index( join( ' ', values %{ $ARG->{'fields'} } ), $secret_query )
                >= 0
        } @journal
    ),
    'journal : raw query text is absent from the private hit stream'
);
ok( scalar(
        grep {
                   ( $ARG->{'fields'}{'placement'} // '' ) eq 'joined'
                && ( $ARG->{'fields'}{'kind'} // '' ) eq 'link'
        } @journal
    ) >= 10,
    'journal : hits join the private link placement'
);
ok( scalar(
        grep {
            index(
                $ARG->{'call_args'}{'args'} // '',
                'canary link host-a http at'
                )
                >= 0
        } @sent
    ),
    'alarm : the existing non-blocking alarm names only kind and generic host'
);

say ': 7 : rotation, retired old route and removal without history loss';
my $rotated = $code{'canary.link.rotate'}->( { 'canary_id' => $link_id } );
ok( ( $rotated->{'mode'} // '' ) eq 'true', 'rotate : true' );
my ($new_id) = grep {
    $ARG ne $link_id
        && ( $data{'canary'}{'placements'}{$ARG}{'kind'} // '' ) eq 'link'
} keys %{ $data{'canary'}{'placements'} };
ok( defined $new_id && $new_id ne $link_id,
    'rotate : a fresh canary id is used'
);
my ($new_token) = $new_id =~ m{([A-Z2-7]+)\z};
ok( defined $new_token && $new_token ne $token,
    'rotate : the old URL token is never reused'
);
$code{'canary.http.index.load'}->();
ok( ( $data{'canary'}{'placements'}{$link_id}{'state'} // '' ) eq 'retired'
        && $code{'canary.http.index.load'}->() == 2,
    'rotate : old route remains detect-only beside the new route'
);
my $old_before
    = scalar grep { $ARG->{'fields'}{'canary_id'} eq $link_id } $hits->();
request( 'uri' => $link_path );
$flush->();
my $old_after
    = scalar grep { $ARG->{'fields'}{'canary_id'} eq $link_id } $hits->();
ok( $old_after == $old_before + 1,
    'retired : the old route still records after rotation' );
my $removed = $code{'canary.link.remove'}->($link_id);
ok( ( $removed->{'mode'} // '' ) eq 'true'
        && $code{'canary.http.index.load'}->() == 1,
    'remove : only the retired old route leaves the index'
);
my $history_before = scalar $hits->();
my $queue_before   = scalar @{ $queue->() };
my $removed_reply  = request( 'uri' => $link_path );
ok( @{ $queue->() } == $queue_before
        && $removed_reply->{'out'} eq $plain_get->{'out'},
    'remove : the old URL is an ordinary 404 without a hit'
);
ok( scalar( $hits->() ) == $history_before,
    'remove : old hit frames are preserved'
);
my $new_reply = request( 'uri' => "/$new_token" );
ok( $new_reply->{'out'} eq $plain_get->{'out'}
        && ( $queue->()->[-1]{'canary_id'} // '' ) eq $new_id,
    'rotate : the fresh URL hits with the identical 404'
);

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,..,..,,,,.,,,,,,,,,.,,,,,,,,.,,..,,,,.,...,..,,...,...,...,,,.,,,,,,,,,.,,,
#IFNPW7CD24UAGYTANKUCVK3OFWXSNDEIYO5C3323JLJKBWDU5B7V3RZEVKWH3EWHNFJK2J6Z2PUV4
#\\\|H733KE57SJ4IDJS7MPMY2YWAQGEUOYZZVFP2ITUN25ILCAYISVQ \ / AMOS7 \ YOURUM ::
#\[7]PI3M6NOQY5BYLZWNVCFFH3DEXQBTZCULWEK4JPHDMMLU3Z4JWQAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
