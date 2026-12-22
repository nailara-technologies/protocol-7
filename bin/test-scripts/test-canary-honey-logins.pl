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

## canary phase 2 : honey logins. the real auth path of cube runs here :
## base.handler.auth with the real plugins auth-keypair
## [ real ed25519 verify ], unix, pwd [ real auth.pwd.success ] and zenka, the
## real canary.auth.* observer and forwarder, the real cred-mesh side [
## canary.login.* , cred-mesh.cmd.canary-login-hit , phase 1 writer + alarm ]
## over a real private store on a temp dir [ real modes ].  stubs : the cube
## send [ send.local ], the timers [ fired by hand ], the clock, TOFU
## [ counted ], session init. both zenki share one %data here.  what only a
## live zenka shows : see the report

use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up = File::Spec->updir;
    $main::root_path = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    unshift @INC,
        File::Spec->catdir( $main::root_path, qw| data lib-path pm | );
}
use bytes;
use AMOS7::Protocol::P7Syntax  qw| p7_syntax__translate |;
use AMOS7::B32                 ();
use AMOS7::C25519              ();
use Crypt::Misc                ();
use Crypt::Ed25519             ();
use Crypt::PRNG::Fortuna       ();
use Crypt::Digest::BLAKE2b_384 qw| blake2b_384_b64 |;
use Digest::BMW                ();

*main::encode_b32r = \&AMOS7::B32::encode_b32r;
*main::decode_b32r = \&AMOS7::B32::decode_b32r;

our ( %data, %code, %keys, $call );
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

my $cmd_header = 'my $call = ref $ARG[0] eq q|HASH| ? $ARG[0] : $main::call;';

## the real modules ##
my @names = (
    qw| base.interval.next base.interval.rhythm.non-linear
        base.chk-sum.bmw.512.B32 base.base32.encode base.regex base.cfg_bool
        base.handler.auth base.session.split_subname auth.binding.message
        auth.pwd.success plugin.auth.pwd plugin.auth.unix plugin.auth.zenka
        plugin.auth.auth-keypair plugin.auth.auth-keypair.accepted-keys
        plugin.auth.auth-keypair.succession-scope
        plugin.auth.auth-keypair.succession-tell
        base.session.register_authenticated
        cred-mesh.cmd.canary-login-hit |
);
{
    opendir( my $dh, File::Spec->catdir( $main::root_path, 'src' ) ) or die;
    push @names, sort grep {m{\Acanary\.}} readdir $dh;
}
foreach my $name (@names) {
    my $src = slurp_src( 'src', $name );
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;
    my $head = $name =~ m{\.cmd\.} ? $cmd_header : '';
    $code{$name}
        = eval "no bytes; use File::stat; use open qw| "
        . ":encoding(UTF-8) |; sub { $head\n# line 1 \"$name\"\n"
        . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
}

## stubs : what the zenka runtime gives ##
my $base  = tempdir( CLEANUP => 1 );
my $priv  = "$base/canary-private";
my $clock = 1_900_000_000;
my $ntime = sub { ( $clock - 1_023_228_000 ) * 4200 };
my ( @logs, @warns, @sent, @routed, @timers, $send_rc, $observe_calls );
my $fortuna = Crypt::PRNG::Fortuna->new;

$code{'base.logs'} = sub {
    my @a = @ARG;
    shift @a if @a > 1 and defined $a[0] and $a[0] =~ m{\A[\d:]+\z};
    no warnings;
    push @logs, sprintf( shift(@a) // '', @a );
};
$code{'base.log'} = $code{'base.logs'};
$code{'base.s_warn'}
    = sub { push @warns, sprintf $ARG[0], @ARG[ 1 .. $#ARG ] };
$code{'base.ntime'}        = sub { $ntime->() };
$code{'base.ntime.b32'}    = sub { encode_b32r( sprintf '%d', $ntime->() ) };
$code{'base.time'}         = sub { Time::HiRes::time() };
$code{'base.perlmod.load'} = sub { eval "require $ARG[0]; 1" };
$code{'base.perlmod.loaded'} = sub {
    ( my $f = "$ARG[0].pm" ) =~ s|::|/|g;
    exists $INC{$f};
};
$code{'base.prng.bytes'}               = sub { $fortuna->bytes( $ARG[0] ) };
$code{'chk-sum.bmw.512.B32'}           = $code{'base.chk-sum.bmw.512.B32'};
$code{'chk-sum.bmw.calculate_L13_sum'} = sub { unpack 'H*', $ARG[0] };
$code{'base32.encode'}                 = $code{'base.base32.encode'};
$code{'base.str.eval_error'}           = sub {"$EVAL_ERROR"};
$code{'base.clean_hashref'}            = sub {return};
$code{'base.code.exists'}              = sub { defined $code{ $ARG[0] } };
$code{'base.session.init_state'}       = sub {TRUE};
$code{'base.session.set_subname'}      = sub {TRUE};
$code{'base.access.special-user-map'}  = sub {undef};
$code{'base.is_defined_recursive'}     = sub {TRUE};
$code{'plugin.auth.zenka.no-keys-defined'} = sub {FALSE};
my %pwd_users;
$code{'base.resolve_key'} = sub {
    my ($name) = $ARG[0] =~ m{\Aauth\.setup\.usr\.(.+)\z};
    return
        defined $name && exists $pwd_users{$name}
        ? { 'r-type' => '', 'r-data' => $pwd_users{$name} }
        : undef;
};
$code{'chk-sum.bmw.B-32-56.TRUE'}
    = sub { $code{'base.chk-sum.bmw.512.B32'}->( \"$ARG[1]:$ARG[0]" ) };
my $tofu_calls = 0;
$code{'plugin.auth.auth-keypair.validate-incoming-tofu'}
    = sub { $tofu_calls++; return 0 };

$code{'protocol-7.command.send.local'} = sub {
    push @sent, $ARG[0];
    return $send_rc // 1;
};
$code{'protocol-7.route-send'} = sub { push @routed, $ARG[0]; TRUE };
{

    package T;
    sub cancel { $_[0]{live} = 0 }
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
my $live_timers = sub {
    scalar grep { $ARG->{'live'} } @timers;
};

## both zenki in one %data : cube auth server, cred-mesh journal ##
$data{'regex'}{'base'}                     = $code{'base.regex'}->();
$data{'system'}{'zenka'}{'name'}           = 'cube';
$data{'protocol'}{'protocol-7'}{'connect'} = {
    'banner'          => "B\n",
    'timeout'         => "T\n",
    'protocol_error'  => "PE\n",
    'auth_method_wrn' => "W\n",
    'auth_method_err' => "E\n",
};
$data{'auth'}{'supported_methods'} = 'zenka unix twofish auth-keypair';
$data{'base'}{'session'}{'uname'}
    = { 'client' => ':unauth:', 'server' => ':server:' };
$data{'canary'}{'cfg'}{'private_dir'}   = $priv;
$data{'canary'}{'cfg'}{'owner'}         = 'owner';
$data{'canary'}{'cfg'}{'batch_seconds'} = 30;
$data{'cred-mesh'}{'registry'}          = {};

foreach my $type (
    [ 'canary-writer',         0.21, 1.3, 89 ],
    [ 'canary-alarm-summary',  89,   1.3, 987 ],
    [ 'canary-alarm-retry',    3,    1.4, 377 ],
    [ 'canary-presence-retry', 8,    1.2, 377 ],
) {
    $data{'base'}{'interval'}{'cfg'}{'type'}{ $type->[0] } = {
        'start'      => $type->[1],
        'factor'     => $type->[2],
        'cap'        => $type->[3],
        'cap_jitter' => 1,
    };
}

my $b32 = sub { Crypt::Misc::encode_b32r(shift) };

## sessions : right after 'select', as base.handler.auth sees them ##
my $next_id = 100;
my ( $s_pub, $s_priv ) = Crypt::Ed25519::generate_keypair( "\x02" x 32 );

sub new_session {
    my (%o) = @ARG;
    my $id  = $next_id++;
    my $fh  = "FH$id";
    $data{'session'}{$id} = {
        'handle'          => $fh,
        'last-bytes-read' => 10,
        'buffer'          => { 'input' => $o{'line'}, 'output' => '' },
        'auth'            => {
            'method'          => $o{'method'},
            'server_nonce'    => "\x11" x 32,
            'server_pub'      => $s_pub,
            'server_key_name' => 'srv.base',
        },
    };
    $data{'handle'}{$fh}
        = ( $o{'link'} // 'ip.tcp' ) eq 'unix'
        ? { 'link' => 'unix', 'unix' => { 'uid' => $o{'uid'} // $UID } }
        : {
        'link'     => 'ip.tcp',
        'peerhost' => $o{'host'} // '203.0.113.7',
        'peerport' => $o{'port'} // 40001,
        };
    $data{'user'}{':unauth:'}{'session'}{$id} = {};
    return $id;
}

package FakeWatcher {
    sub new   { my ( $c, $id ) = @_; return bless { id => $id }, $c }
    sub data  { return $_[0]{id} }
    sub stop  {return}
    sub start {return}
    sub w     { return $_[0] }
}

package main;

## one auth attempt through the real handler : rc, output, session ##
sub attempt {
    my (%o) = @ARG;
    my $id  = new_session(%o);
    my $rc  = $code{'base.handler.auth'}->( FakeWatcher->new($id) );
    my $s   = $data{'session'}{$id};
    return {
        'id'     => $id,
        'rc'     => $rc,
        'out'    => $s->{'buffer'}{'output'},
        'auth'   => $s->{'authenticated'},
        'bind'   => $s->{'link_binding'},
        'user'   => $s->{'user'},
        'c25519' => exists $keys{'auth'}{'c25519-session'}{$id} ? 1 : 0,
    };
}

## an auth-keypair v2 line : signed with $priv for $user ##
sub kp_line {
    my ( $user, $pub, $priv, %o ) = @ARG;
    my $session_pub = $o{'session_pub'} // Crypt::Misc::random_bytes(32);
    my $msg         = $code{'auth.binding.message'}->(
        'auth',
        {   server_nonce => "\x11" x 32,
            server_pub   => $s_pub,
            session_pub  => $session_pub,
            username     => $user,
        }
    );
    my $sig = Crypt::Ed25519::sign( $msg, $pub, $priv );
    return (
        sprintf( "auth %s %s %s\n",
            $user, $b32->($session_pub), $b32->($sig) ),
        $b32->($session_pub),
        $b32->($sig)
    );
}

## a normal user with its real key [ authorized as before ] ##
my ( $u_pub, $u_priv ) = Crypt::Ed25519::generate_keypair( "\x05" x 32 );
my ( $x_pub, $x_priv ) = Crypt::Ed25519::generate_keypair( "\x06" x 32 );
$keys{'authorized-remote'}{'normal-user'}
    = { 'public' => $u_pub, 'public_b32' => $b32->($u_pub) };

## observe counted [ the real one behind ] ##
my $real_observe = $code{'canary.auth.observe'};
$code{'canary.auth.observe'}
    = sub { $observe_calls++; $real_observe->(@ARG) };

my $queue = sub { $data{'canary'}{'login'}{'queue'} // [] };

######################################################################
say ': 1 : no honey login placed : the hook costs nothing';

$code{'canary.auth.init_code'}->();
ok( !-e $priv, 'init : no store made before drop_privs' );
ok( scalar(
        grep {
                   $ARG->{'live'}
                && $ARG->{'p'}{'handler'} eq 'canary.auth.index.load'
        } @timers
    ) == 1,
    'init : one deferred index round armed'
);
ok( ( $data{'canary'}{'login'}{'index_state'}{'type'} // '' ) eq
        'canary-login-index',
    'init : the round asks base.interval.next [ canary-login-index ]'
);
{
    local $data{'auth'}{'supported_methods'} = '';
    my $before = scalar @timers;
    $code{'canary.auth.init_code'}->();
    ok( @timers == $before,
        'init : a zenka offering no auth method [ cred-mesh ] arms nothing' );
}
ok( $fire_h->('canary.auth.index.load') == 1
        && !exists $data{'canary'}{'login_names'},
    'index round : no index file, no names'
);
{
    $observe_calls = 0;
    my $timers_before = scalar @timers;
    my @r;
    push @r,
        attempt(
        'method' => 'auth-keypair',
        'line'   => ( kp_line( 'normal-user', $x_pub, $x_priv ) )[0]
        ) for 1 .. 50;
    push @r,
        attempt(
        'method' => 'unix',
        'link'   => 'unix',
        'line'   => "auth nobody-here\n"
        ) for 1 .. 50;
    ok( $observe_calls == 0,
        'no honey : observe never called [ 100 auths ]' );
    ok( @timers == $timers_before, 'no honey : no timer created' );
    ok( !grep( { $ARG->{'rc'} != 2 } @r ),
        'no honey : wrong logins refused' );

    ## no autovivification when the canary branch is absent ##
    my $saved = delete $data{'canary'};
    attempt( 'method' => 'unix', 'link' => 'unix', 'line' => "auth x\n" );
    ok( !exists $data{'canary'}, 'no canary data : the guard vivifies none' );
    $data{'canary'} = $saved;
}

######################################################################
say ': 2 : placement [ canary.login.place ]';

mkdir $base;
my $placed = $code{'canary.login.place'}->(
    {   'name'       => 'hny-backup',
        'label'      => 'private place one',
        'host_label' => 'host-a',
        'zenka'      => 'cube',
    }
);
ok( ( $placed->{'mode'} // '' ) eq 'true', 'place : true' );
my ($login_id)
    = grep { $data{'canary'}{'placements'}{$ARG}{'locator'} eq 'hny-backup' }
    keys %{ $data{'canary'}{'placements'} };
ok( defined $login_id && $login_id =~ m|\Acanary\.login\.[A-Z2-7]{32,}\z|,
    'place : canary.login.<base32> id' );
ok( $data{'canary'}{'placements'}{$login_id}{'state'} eq 'active',
    'place : placed record' );
my $staged  = "$priv/login-public/cube/hny-backup.public";
my $mode_of = sub { my @s = CORE::stat( $ARG[0] ); @s ? $s[2] & 07777 : -1 };
ok( -f $staged && $mode_of->($staged) == 0600,
    'place : public key staged 0600'
);
ok( $mode_of->("$priv/login-index") == 0600, 'place : login index 0600' );
ok( slurp_raw("$priv/login-index") eq "login.cube.hny-backup = $login_id\n",
    'place : index line names zenka, login and id' );

my ($decoy)
    = grep { $ARG->{'fields'}{'canary_id'} eq $login_id }
    @{ ( $code{'canary.store.read'}->('decoy') )[0] // [] };
my $decoy_seed = decode_b32r( $decoy->{'fields'}{'secret_seed'} // '' );
my $decoy_pass = $decoy->{'fields'}{'password'} // '';
ok( length($decoy_seed) == 32 && length $decoy_pass,
    'place : decoy seed + password in the private decoy record'
);
my ( $d_pub, $d_priv ) = Crypt::Ed25519::generate_keypair($decoy_seed);
( my $staged_b32 = slurp_raw($staged) ) =~ s{\s+}{}g;
my $staged_pub = Crypt::Misc::decode_b32r($staged_b32);
ok( length($staged_pub) == 32 && $staged_pub ne $d_pub,
    'place : the staged key is NOT the decoy key [ nobody holds its half ]' );
ok( index( join( ' ', values %$placed ), $decoy->{'fields'}{'secret_seed'} )
        == -1 && index( join( ' ', values %$placed ), $decoy_pass ) == -1,
    'place : reply carries no secret'
);
ok(
    (   $code{'canary.login.place'}->(
            {   'name'       => 'hny-backup',
                'label'      => 'x',
                'host_label' => 'host-a',
                'zenka'      => 'cube'
            }
        )->{'mode'} // ''
    ) eq 'false',
    'place : a name in use is refused'
);
{
    my $root = getpwuid(0) // 'root';
    ok(
        (   $code{'canary.login.place'}->(
                {   'name'       => $root,
                    'label'      => 'x',
                    'host_label' => 'host-a',
                    'zenka'      => 'cube'
                }
            )->{'mode'} // ''
        ) eq 'false',
        'place : a real unix account is refused'
    );
}
my $tmpl = $code{'canary.login.template'}->();
ok( $tmpl =~ m{<generated-at-placement>} && $tmpl !~ m{hny-backup},
    'template : placeholders only' );

## the owner installs the staged key into cube's registry ##
$keys{'authorized-remote'}{'hny-backup'}
    = { 'public' => $staged_pub, 'public_b32' => $staged_b32 };

## a unix honey name too ##
$code{'canary.login.place'}->(
    {   'name'       => 'hny-ops',
        'label'      => 'private place two',
        'host_label' => 'host-b',
        'zenka'      => 'cube'
    }
);
my ($ops_id)
    = grep { $data{'canary'}{'placements'}{$ARG}{'locator'} eq 'hny-ops' }
    keys %{ $data{'canary'}{'placements'} };

## cube reads the index on its round ##
delete $data{'canary'}{'login'}{'index_timer'};
my $n = $code{'canary.auth.index.load'}->();
ok( $n == 2 && $data{'canary'}{'login_names'}{'hny-backup'} eq $login_id,
    'cube : index read, 2 names' );
{
    chmod 0640, "$priv/login-index";
    delete $data{'canary'}{'login'}{'index_seen'};
    delete $data{'canary'}{'login'}{'index_timer'};
    $code{'canary.auth.index.load'}->();
    ok( grep( {m{login index not usable}} @logs ),
        'cube : a group readable index is refused, logged'
    );
    ok( $data{'canary'}{'login_names'}{'hny-backup'},
        'cube : refused index keeps the names it had'
    );
    chmod 0600, "$priv/login-index";
    delete $data{'canary'}{'login'}{'index_timer'};
    $code{'canary.auth.index.load'}->();
}

######################################################################
say ': 3 : attempts through the real handler and plugins';

@{ $queue->() } = ();
$observe_calls = 0;
$tofu_calls    = 0;

## auth-keypair ##
my %r;
$r{'honey_decoy'} = attempt(
    'method' => 'auth-keypair',
    'line'   => ( kp_line( 'hny-backup', $d_pub, $d_priv ) )[0]
);
$r{'honey_wrong'} = attempt(
    'method' => 'auth-keypair',
    'line'   => ( kp_line( 'hny-backup', $x_pub, $x_priv ) )[0]
);
$r{'normal_wrong'} = attempt(
    'method' => 'auth-keypair',
    'line'   => ( kp_line( 'normal-user', $x_pub, $x_priv ) )[0]
);
my $honey_tofu = $tofu_calls;
$r{'normal_ok'} = attempt(
    'method' => 'auth-keypair',
    'line'   => ( kp_line( 'normal-user', $u_pub, $u_priv ) )[0]
);
$r{'honey_badkey'} = attempt(
    'method' => 'auth-keypair',
    'line'   => "auth hny-backup NOTBASE32! ALSONOT!\n"
);
$r{'normal_badkey'} = attempt(
    'method' => 'auth-keypair',
    'line'   => "auth normal-user NOTBASE32! ALSONOT!\n"
);
$r{'honey_absent'} = attempt(
    'method' => 'auth-keypair',
    'line'   => "auth hny-backup\n"
);
$r{'normal_absent'} = attempt(
    'method' => 'auth-keypair',
    'line'   => "auth normal-user\n"
);

ok( $r{'honey_decoy'}{'rc'} == 2
        && $r{'honey_decoy'}{'out'} eq
        "AUTH_ERROR signature verification failed\n",
    'decoy key, valid signature : refused as a wrong signature'
);
foreach my $pair (
    [ 'honey_decoy',  'normal_wrong',  'decoy signature = wrong signature' ],
    [ 'honey_wrong',  'normal_wrong',  'wrong signature = wrong signature' ],
    [ 'honey_badkey', 'normal_badkey', 'malformed key = malformed key' ],
    [ 'honey_absent', 'normal_absent', 'no credential = no credential' ],
) {
    my ( $h, $o, $label ) = @$pair;
    ok( $r{$h}{'rc'} == $r{$o}{'rc'} && $r{$h}{'out'} eq $r{$o}{'out'},
        "same rc + reply bytes : $label" );
}
foreach my $k (qw| honey_decoy honey_wrong honey_badkey honey_absent |) {
    ok( !defined $r{$k}{'auth'}
            && !defined $r{$k}{'bind'}
            && !defined $r{$k}{'user'}
            && !$r{$k}{'c25519'}
            && !exists $data{'user'}{'hny-backup'},
        "$k : no session registered, no binding, no session key"
    );
}
ok( $honey_tofu == 0, 'honey attempts : TOFU never reached' );
ok( $tofu_calls == 1, 'normal valid login : TOFU reached as before' );
ok( $r{'normal_ok'}{'rc'} == 0
        && $r{'normal_ok'}{'out'} eq "AUTH_TRUE =)\n"
        && ( $r{'normal_ok'}{'bind'} // '' ) eq 'pending',
    'normal valid login : AUTH_TRUE + pending binding [ unchanged ]'
);
ok( $observe_calls == 8,         'observe called for every attempt [ 8 ]' );
ok( scalar @{ $queue->() } == 4, 'four honey attempts queued, none else' );

my $ev = $queue->()->[0];
ok( $ev->{'canary_id'} eq $login_id
        && $ev->{'auth_method'} eq 'auth-keypair'
        && $ev->{'session'} == $r{'honey_decoy'}{'id'}
        && $ev->{'peer_host'} eq '203.0.113.7'
        && $ev->{'peer_port'} == 40001
        && $ev->{'link'} eq 'ip.tcp'
        && $ev->{'zenka'} eq 'cube',
    'hit : canary id, method, session, tcp peer, zenka'
);
ok( $ev->{'key_sum'} eq 'pending' && length $ev->{'key_raw'},
    'hit : presented key waits for the forwarder, no checksum in the path'
);
ok( !exists $ev->{'claimed'}, 'hit : the claimed name stays out' );
ok( $queue->()->[2]{'presented'} eq 'credential'
        && $queue->()->[3]{'presented'} eq 'none'
        && $queue->()->[3]{'key_sum'} eq 'none',
    'hit : malformed and absent credentials recorded as such'
);

## unix + pwd + zenka ##
my $uname = getpwuid($UID);
$data{'auth'}{'setup'}{'usr'} = {};
$r{'unix_honey'} = attempt(
    'method' => 'unix',
    'link'   => 'unix',
    'uid'    => $UID,
    'line'   => "auth hny-ops\n"
);
$r{'unix_sub'} = attempt(
    'method' => 'unix',
    'link'   => 'unix',
    'uid'    => $UID,
    'line'   => "auth hny-ops[nshell]\n"
);
$r{'unix_other'} = attempt(
    'method' => 'unix',
    'link'   => 'unix',
    'uid'    => $UID,
    'line'   => "auth nobody-known\n"
);
ok( $r{'unix_honey'}{'rc'} == $r{'unix_other'}{'rc'}
        && $r{'unix_honey'}{'out'} eq $r{'unix_other'}{'out'}
        && $r{'unix_honey'}{'out'} eq "AUTH_ERROR `>:|\n",
    'unix claimed honey user : same refusal as an unknown user'
);
ok( $r{'unix_sub'}{'out'} eq "AUTH_ERROR `>:|\n",
    'unix [subname] form refused' );
my @unix_ev = grep { $ARG->{'auth_method'} eq 'unix' } @{ $queue->() };
ok( @unix_ev == 2
        && $unix_ev[0]{'canary_id'} eq $ops_id
        && $unix_ev[0]{'unix_uid'} == $UID
        && $unix_ev[0]{'link'} eq 'unix'
        && !exists $unix_ev[0]{'peer_host'},
    'unix hits : unix uid, [subname] stripped, no peer address'
);

$data{'auth'}{'supported_methods'} .= ' pwd';
$pwd_users{'normal-user'}
    = $code{'base.chk-sum.bmw.512.B32'}->( \"normal-user:good" );
$r{'pwd_honey_decoy'} = attempt(
    'method' => 'pwd',
    'line'   => "auth hny-backup $decoy_pass\n"
);
$r{'pwd_honey_wrong'} = attempt(
    'method' => 'pwd',
    'line'   => "auth hny-backup wrong-one\n"
);
$r{'pwd_normal_wrong'} = attempt(
    'method' => 'pwd',
    'line'   => "auth normal-user wrong-one\n"
);
$r{'pwd_normal_ok'} = attempt(
    'method' => 'pwd',
    'line'   => "auth normal-user good\n"
);
ok( $r{'pwd_honey_decoy'}{'out'} eq $r{'pwd_normal_wrong'}{'out'}
        && $r{'pwd_honey_wrong'}{'out'} eq $r{'pwd_normal_wrong'}{'out'}
        && $r{'pwd_honey_decoy'}{'rc'} == 2,
    'pwd : decoy and wrong password refused like a wrong password'
);
ok( $r{'pwd_normal_ok'}{'rc'} == 0
        && ( $r{'pwd_normal_ok'}{'auth'} // '' ) eq 'yes',
    'pwd : normal login authenticated [ unchanged ]'
);
delete $data{'user'}{'normal-user'};

$r{'zenka_honey'} = attempt(
    'method' => 'zenka',
    'link'   => 'unix',
    'line'   => "hny-backup SOMEKEY\n"
);
$r{'zenka_other'} = attempt(
    'method' => 'zenka',
    'link'   => 'unix',
    'line'   => "not-a-zenka SOMEKEY\n"
);
ok( $r{'zenka_honey'}{'out'} eq $r{'zenka_other'}{'out'}
        && $r{'zenka_honey'}{'rc'} == 2,
    'zenka method : honey name refused like an unknown zenka'
);
my @pwd_ev   = grep { $ARG->{'auth_method'} eq 'pwd' } @{ $queue->() };
my @zenka_ev = grep { $ARG->{'auth_method'} eq 'zenka' } @{ $queue->() };
ok( @pwd_ev == 2 && @zenka_ev == 1 && $zenka_ev[0]{'presented'} eq 'key',
    'pwd + zenka attempts recorded' );

######################################################################
say ': 4 : refusal holds without the hook';

foreach my $case (
    [ 'observe not loaded', sub { delete $code{'canary.auth.observe'} } ],
    [   'observe dies',
        sub {
            $code{'canary.auth.observe'} = sub { die "x\n" }
        }
    ],
    [ 'index gone', sub { delete $data{'canary'}{'login_names'} } ],
) {
    my ( $label, $break ) = @$case;
    my %saved_code = %code;
    my $names      = $data{'canary'}{'login_names'};
    $break->();
    my $h = attempt(
        'method' => 'auth-keypair',
        'line'   => ( kp_line( 'hny-backup', $d_pub, $d_priv ) )[0]
    );
    my $o = attempt(
        'method' => 'auth-keypair',
        'line'   => ( kp_line( 'normal-user', $x_pub, $x_priv ) )[0]
    );
    ok( $h->{'rc'} == 2
            && $h->{'out'} eq $o->{'out'}
            && !defined $h->{'bind'},
        "$label : decoy key still refused, same reply"
    );
    %code = %saved_code;
    $data{'canary'}{'login_names'} = $names;
}
$code{'canary.auth.observe'}
    = sub { $observe_calls++; $real_observe->(@ARG) };

######################################################################
say ': 5 : same path cost';

{
    my ( $line_h, $line_o );
    my $time = sub {
        my ( $user, $pub, $priv ) = @ARG;
        my @lines = map { ( kp_line( $user, $pub, $priv ) )[0] } 1 .. 150;
        my $t0    = Time::HiRes::time();
        attempt( 'method' => 'auth-keypair', 'line' => $ARG ) foreach @lines;
        return Time::HiRes::time() - $t0;
    };
    $time->( 'normal-user', $x_pub, $x_priv );    ## warm ##
    ## interleaved rounds, the best of each : scheduler noise out ##
    my ( $t_h, $t_o );
    foreach ( 1 .. 5 ) {
        my $h = $time->( 'hny-backup',  $d_pub, $d_priv );
        my $o = $time->( 'normal-user', $x_pub, $x_priv );
        $t_h = $h if not defined $t_h or $h < $t_h;
        $t_o = $o if not defined $t_o or $o < $t_o;
    }
    my $ratio = $t_o > 0 ? $t_h / $t_o : 1;
    printf "     honey %.4f s  wrong %.4f s "
        . " ratio %.2f [ best of 5 x 150 ]\n",
        $t_h, $t_o, $ratio;
    ok( $ratio < 1.5,
        'honey attempt within the cost class of a wrong login' );
    ok( ( $data{'canary'}{'login'}{'gap'} // 0 ) > 0,
        'a full queue [ 256 ] counts the lost hits as a gap'
    );
    splice( @{ $queue->() }, 12 );
    $data{'canary'}{'login'}{'gap'} = 0;
}
{
    my $before = scalar @{ $queue->() };
    my $id     = new_session(
        'method' => 'auth-keypair',
        'line'   => ( kp_line( 'hny-backup', $d_pub, $d_priv ) )[0]
    );
    $code{'base.handler.auth'}->( FakeWatcher->new($id) );
    ok( length $data{'session'}{$id}{'buffer'}{'output'},
        'reply written in the same call, no deferred answer'
    );
    ok( !exists $data{'session'}{$id}{'watcher'},
        'no session timer or watcher change'
    );
    ok( !grep(
            { $ARG->{'live'}
                    && ( $ARG->{'p'}{'handler'} // '' )
                    !~ m{\Acanary\.auth\.(?:forward|index\.load)\z} }
            @timers ),
        'only the async forward \ index timers are live'
    );
    pop @{ $queue->() } if @{ $queue->() } > $before;
}

######################################################################
say ': 6 : session close, reconnect';

{
    @{ $queue->() } = ();
    my $a1 = new_session(
        'method' => 'auth-keypair',
        'port'   => 50001,
        'line'   => ( kp_line( 'hny-backup', $d_pub, $d_priv ) )[0]
    );
    my $a2 = new_session(
        'method' => 'auth-keypair',
        'port'   => 50002,
        'host'   => '2001:db8::7',
        'line'   => ( kp_line( 'hny-backup', $x_pub, $x_priv ) )[0]
    );
    $code{'base.handler.auth'}->( FakeWatcher->new($a1) );
    delete $data{'session'}{$a1};    ## closed at once ##
    delete $data{'handle'}{"FH$a1"};
    $code{'base.handler.auth'}->( FakeWatcher->new($a2) );
    my @q = @{ $queue->() };
    ok( @q == 2
            && $q[0]{'session'} == $a1
            && $q[0]{'peer_port'} == 50001
            && $q[1]{'session'} == $a2
            && $q[1]{'peer_port'} == 50002,
        'closed session keeps its facts, reconnect is its own hit'
    );
    ok( $q[1]{'peer_host'} eq '2001:db8::7', 'ipv6 peer kept' );
}

######################################################################
say ': 7 : forward to cred-mesh, journal, alarm';

{
    @sent = ();
    $fire_h->('canary.auth.forward');
    my @calls
        = grep { $ARG->{'command'} eq 'cred-mesh.canary-login-hit' } @sent;
    ok( @calls == 2, 'forward : one send per queued hit' );
    my $args = join "\n", map { $ARG->{'call_args'}{'args'} } @calls;
    ok( $args !~ m{hny-backup} && $args =~ m{canary_id=\Q$login_id\E},
        'forward : the canary id, not the name' );
    ok( $args =~ m{peer_host=2001:db8::7},
        'forward : ipv6 survives the args'
    );
    ok( $args =~ m|key_sum=[A-Z2-7]{80,}| && $args !~ m{key_raw},
        'forward : presented key as BMW-512 checksum only'
    );
    ok( !grep( { exists $ARG->{'key_raw'} } @{ $queue->() } ),
        'forward : the raw key is gone from the queue'
    );

    ## no reply : sent again after the reply wait ##
    @sent = ();
    $fire_h->('canary.auth.forward');
    ok( !@sent, 'forward : in flight, not sent twice' );
    $clock += 90;
    $data{'canary'}{'login'}{'forward_timer'} = undef;
    delete $data{'canary'}{'login'}{'forward_timer'};
    $code{'canary.auth.forward'}->();
    ok( @sent == 2, 'forward : unanswered after the wait, sent again' );

    ## delivery to the real cred-mesh command ##
    $data{'system'}{'zenka'}{'name'} = 'cred-mesh';
    foreach my $c (@sent) {
        local $call = { 'args' => $c->{'call_args'}{'args'} };
        my $rep = $code{'cred-mesh.cmd.canary-login-hit'}->();
        ok( $rep->{'mode'} eq 'true', 'cred-mesh : hit recorded' );
        $code{'canary.auth.handler.forward_reply'}
            ->( { 'cmd' => 'TRUE', 'params' => $c->{'reply'}{'params'} } );
    }
    ok( !@{ $queue->() }, 'forward : true replies empty the queue' );
    {
        local $call
            = {   'args' => 'canary_id=canary.login.'
                . ( 'A' x 52 )
                . ' zenka=cube session=1' };
        ok( $code{'cred-mesh.cmd.canary-login-hit'}->()->{'mode'} eq 'false',
            'cred-mesh : unknown id refused'
        );
        local $call
            = { 'args' => "canary_id=$login_id zenka=other session=1" };
        ok( $code{'cred-mesh.cmd.canary-login-hit'}->()->{'mode'} eq 'false',
            'cred-mesh : another zenka for that placement refused'
        );
    }

    ## a permanent refusal drops the entry, any other answer keeps it ##
    {
        push @{ $queue->() }, { 'event' => 'E-perm' }, { 'event' => 'E-tmp' };
        $code{'canary.auth.handler.forward_reply'}->(
            {   'cmd'    => 'FALSE',
                'data'   => 'canary refused : not a login canary',
                'params' => { 'event' => 'E-perm' }
            }
        );
        $code{'canary.auth.handler.forward_reply'}->(
            {   'cmd'    => 'FALSE',
                'data'   => 'access denied',
                'params' => { 'event' => 'E-tmp' }
            }
        );
        my @ev = map { $ARG->{'event'} } @{ $queue->() };
        ok( "@ev" eq 'E-tmp',
            'reply : canary refused = dropped, access denied = kept' );
        ok( grep( {m{login hit dropped \[ not a login canary \]}} @logs ),
            'reply : the drop is logged' );
        @{ $queue->() } = ();
    }

    ## failed send : kept, retried ##
    $data{'system'}{'zenka'}{'name'} = 'cube';
    attempt(
        'method' => 'auth-keypair',
        'line'   => ( kp_line( 'hny-backup', $d_pub, $d_priv ) )[0]
    );
    $send_rc = -1;
    delete $data{'canary'}{'login'}{'forward_timer'};
    $code{'canary.auth.forward'}->();
    ok( @{ $queue->() } == 1 && !%{ $data{'canary'}{'login'}{'inflight'} },
        'forward : a failed send stays queued, not in flight'
    );
    ok( defined $data{'canary'}{'login'}{'forward_timer'},
        'forward : retry armed' );
    $send_rc = undef;
    @sent    = ();
    delete $data{'canary'}{'login'}{'forward_timer'};
    $code{'canary.auth.forward'}->();
    $data{'system'}{'zenka'}{'name'} = 'cred-mesh';
    {
        local $call = { 'args' => $sent[0]{'call_args'}{'args'} };
        $code{'cred-mesh.cmd.canary-login-hit'}->();
    }
    $code{'canary.auth.handler.forward_reply'}
        ->( { 'cmd' => 'TRUE', 'params' => $sent[0]{'reply'}{'params'} } );

    ## the phase 1 writer : alarm + journal ##
    delete $data{'canary'}{'writer'}{'timer'};
    $code{'canary.writer.flush'}->();
    my ($frames) = $code{'canary.store.read'}->('hits');
    my @hits = grep { $ARG->{'fields'}{'type'} eq 'hit' } @{ $frames // [] };
    ok( @hits == 3, 'journal : three login hits' );
    my $f = $hits[0]{'fields'};
    ok( $f->{'kind'} eq 'login'
            && $f->{'rule'} eq 'login.honey.auth'
            && $f->{'detector'} eq 'cube'
            && $f->{'outcome'} eq 'refused'
            && $f->{'label'} eq 'private place one'
            && $f->{'host_label'} eq 'host-a'
            && $f->{'source_event'} =~ m{\Acanary\.login\.}
            && length $f->{'source_time'}
            && $f->{'peer_port'} == 50001,
        'journal : joined placement, cube event + time kept apart, peer'
    );
    my @held = @{ $data{'canary'}{'held'} // [] };
    ok( @held >= 1
            && $held[0]{'text'} =~ m{\Acanary login host-a auth-keypair at },
        'alarm : kind, host label, method, time'
    );
    ok( $held[0]{'text'} !~ m{hny-backup|private place|canary\.login},
        'alarm : no name, label or id' );
}

######################################################################
say ': 8 : rotation, retirement, removal';

{
    $data{'system'}{'zenka'}{'name'} = 'cred-mesh';
    my $rot = $code{'canary.login.rotate'}
        ->( { 'canary_id' => $login_id, 'name' => 'hny-backup2' } );
    ok( $rot->{'mode'} eq 'true', 'rotate : true' );
    my ($new_id) = grep {
        $data{'canary'}{'placements'}{$ARG}{'locator'} eq 'hny-backup2'
        }
        keys %{ $data{'canary'}{'placements'} };
    ok( defined $new_id && $new_id ne $login_id, 'rotate : a new id' );
    ok( $data{'canary'}{'placements'}{$login_id}{'state'} eq 'retired',
        'rotate : old placement retired' );
    ok( !-e $staged && -f "$priv/login-public/cube/hny-backup2.public",
        'rotate : old staged key removed, new one staged'
    );
    my $idx = slurp_raw("$priv/login-index");
    ok( $idx =~ m{login\.cube\.hny-backup = \Q$login_id\E}
            && $idx =~ m{login\.cube\.hny-backup2 = \Q$new_id\E},
        'rotate : old name stays in the index [ detect-only ]'
    );

    $data{'system'}{'zenka'}{'name'} = 'cube';
    delete $data{'canary'}{'login'}{'index_timer'};
    $code{'canary.auth.index.load'}->();
    @{ $queue->() } = ();
    my $h = attempt(
        'method' => 'auth-keypair',
        'line'   => ( kp_line( 'hny-backup', $d_pub, $d_priv ) )[0]
    );
    ok( $h->{'rc'} == 2
            && @{ $queue->() } == 1
            && $queue->()->[0]{'canary_id'} eq $login_id,
        'retired login : refused and still recorded'
    );
    $data{'system'}{'zenka'}{'name'} = 'cred-mesh';
    {
        local $call
            = { 'args' => "canary_id=$login_id zenka=cube session=1" };
        ok( $code{'cred-mesh.cmd.canary-login-hit'}->()->{'mode'} eq 'true',
            'retired login : cred-mesh still records it' );
    }

    my $rm = $code{'canary.login.remove'}->($login_id);
    ok( $rm->{'mode'} eq 'true', 'remove : true after retire' );
    {
        local $call
            = { 'args' => "canary_id=$login_id zenka=cube session=2" };
        ok( $code{'cred-mesh.cmd.canary-login-hit'}->()->{'mode'} eq 'true',
            'removed login : a late hit [ cube '
                . 'index not yet re-read ] still records'
        );
    }
    {
        ## a store that cannot be read : recorded without placement ##
        my $loaded = delete $data{'canary'}{'placement_loaded'};
        my $places = delete $data{'canary'}{'placements'};
        chmod 0755, $priv;
        local $call
            = {   'args' => 'canary_id=canary.login.'
                . ( 'B' x 52 )
                . ' zenka=cube session=3' };
        my $before = scalar @{ $data{'canary'}{'queue'} // [] };
        my $rep    = $code{'cred-mesh.cmd.canary-login-hit'}->();
        ok( $rep->{'mode'} eq 'true'
                && scalar @{ $data{'canary'}{'queue'} // [] } == $before + 1,
            'store unreadable : the hit is recorded, not refused'
        );
        chmod 0700, $priv;
        $data{'canary'}{'placement_loaded'} = $loaded;
        $data{'canary'}{'placements'}       = $places;
        pop @{ $data{'canary'}{'queue'} };
    }
    ok( slurp_raw("$priv/login-index") !~ m{hny-backup =},
        'remove : out of the index' );
    my $again = $code{'canary.login.place'}->(
        {   'name'       => 'hny-backup',
            'label'      => 'again',
            'host_label' => 'host-a',
            'zenka'      => 'cube'
        }
    );
    my @ids = grep {
        $data{'canary'}{'placements'}{$ARG}{'locator'} eq 'hny-backup'
    } keys %{ $data{'canary'}{'placements'} };
    ok( $again->{'mode'} eq 'true'
            && @ids == 2
            && scalar( grep { $ARG eq $login_id } @ids ) == 1,
        'a name placed again gets a new id, the old one is never reused'
    );
    my ($frames) = $code{'canary.store.read'}->('lifecycle');
    ok( scalar( grep { $ARG->{'fields'}{'type'} eq 'removed' } @$frames )
            == 1,
        'lifecycle : removed frame'
    );
    foreach my $stream (qw| hits lifecycle decoy |) {
        my $v = $code{'canary.chain.verify'}->($stream);
        ok( $v->{'ok'} == TRUE && $v->{'frames'} > 0,
            "chain : $stream frames link and sum"
        );
    }
}

######################################################################
say ': 9 : no secret in hit, auth, notify records';

{
    my $all_hits = '';
    foreach my $stream (qw| hits held lifecycle |) {
        $all_hits .= slurp_raw($ARG) foreach glob "$priv/$stream.*";
    }
    my $sent_text = join "\n",
        map { $ARG->{'call_args'}{'args'} // '' } @sent,
        @routed;
    my $logs    = join "\n", @logs, @warns;
    my $q       = join "\n", map { join ' ', %$ARG } @{ $queue->() };
    my @secrets = (
        $decoy->{'fields'}{'secret_seed'},
        $decoy_pass, $b32->($d_priv), $b32->($x_priv),
    );
    foreach my $rec (
        [ 'journal', $all_hits ],
        [ 'sends',   $sent_text ],
        [ 'logs',    $logs ],
        [ 'queue',   $q ]
    ) {
        my ( $label, $text ) = @$rec;
        ok( !grep( { length $ARG and index( $text, $ARG ) != -1 } @secrets ),
            "$label : no seed, password or private key"
        );
    }
    my ( $line, $spub, $sig ) = kp_line( 'hny-backup2', $d_pub, $d_priv );
    @{ $queue->() } = ();
    $data{'system'}{'zenka'}{'name'} = 'cube';
    delete $data{'canary'}{'login'}{'index_timer'};
    $code{'canary.auth.index.load'}->();
    attempt( 'method' => 'auth-keypair', 'line' => $line );
    delete $data{'canary'}{'login'}{'forward_timer'};
    @sent = ();
    $code{'canary.auth.forward'}->();
    my $qt = join ' ', %{ $queue->()->[0] // {} },
        map { $ARG->{'call_args'}{'args'} } @sent;
    ok( index( $qt, $sig ) == -1 && index( $qt, $spub ) == -1,
        'queue + send after forward : neither the signature nor the raw key'
    );
    my $dir_mode = $mode_of->($priv);
    ok( $dir_mode == 0700, 'private store 0700' );
}

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,,.,.,,,.,,,,,.,,,,,.,.,.,,,..,,,,,,.,,,.,,,..,,...,..,,...,,..,...,,.,,.,.,
#ADH7X3IIPBUUEKT5DSFPPFSXHZL7FGPCFJ4TJIT4ESPSLQVOAWTG2PZEOMFWHI4DDFS5LZTPYUHSQ
#\\\|MPN7SUIH6QTN4VO63AEU627EQVJ2J4PQY4EBJ2O3ZBOWB6VGLWI \ / AMOS7 \ YOURUM ::
#\[7]USE3JVC2WTMITWU7K46OZHDR75LVKUZZEKSE7IHWPZ5IDW7HYYBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
