#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use bytes;

use File::Spec;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;
use JSON::XS   ();

BEGIN {
    my $up_dir    = File::Spec->updir;
    my $root_path = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir( $RealBin, $up_dir, $up_dir, $up_dir )
        )
    );
    my $local_lib_path
        = File::Spec->catdir( $root_path, qw| data lib-path pm | );
    die "not found : $local_lib_path" if !-d $local_lib_path;
    unshift @INC, $local_lib_path;
    $main::root_path = $root_path;
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

use constant TRUE  => 5;
use constant FALSE => 0;

our %code;
our %data;

$OUTPUT_AUTOFLUSH = 1;
my $fail_count = 0;
my $pass_count = 0;

sub ok {
    my ( $cond, $label ) = @ARG;
    if ($cond) { $pass_count++; say "  ok   : $label"; return }
    $fail_count++;
    say "  FAIL : $label";
    return;
}

my $runtime_pragmas = q{no bytes; use English; use File::stat; use File::Spec;
    use File::Spec::Functions qw| catfile |; use YAML::XS ();
    use open qw| :encoding(UTF-8) |;};
my $module_prefix = q{use constant TRUE => 5; use constant FALSE => 0;};

sub compile_module {
    my ( $module_name, $prefix ) = @ARG;
    $prefix //= $module_prefix;
    my $src_path
        = File::Spec->catfile( $main::root_path, 'src', $module_name );
    open my $fh, '<', $src_path or die "cannot read $src_path : $!";
    my $src = join '', <$fh>;
    close $fh;
    my $translated = p7_syntax__translate($src);
    my $cref
        = eval "$runtime_pragmas sub {\n$prefix\n# "
        . "line 1 \"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR" if !defined $cref;
    $code{$module_name} = $cref;
    return $cref;
}

my @logged;
my $ntime_counter = 1000;
my $prng_counter  = 0;

$code{'base.logs'} = sub { push @logged, [@ARG]; return };
$code{'base.log'}  = sub { push @logged, [@ARG]; return };
$code{'base.s_warn'}
    = sub { push @logged, [ 'warn', sprintf shift, @ARG ]; return };
$code{'base.time'}                  = sub { return time };
$code{'base.ntime.b32'}             = sub { return 'N' . ++$ntime_counter };
$code{'base.ntime.epoch_timestamp'} = sub { return time };
$code{'base.str.os_err'}            = sub { return $OS_ERROR };
$code{'base.cnt_s'}                 = sub { return '' };
$code{'base.prng.bytes'}            = sub {
    my $amount = shift // 32;
    $prng_counter++;
    return join '',
        map { chr( ( $prng_counter + $ARG ) % 256 ) } 0 .. $amount - 1;
};
$code{'file.make_path'} = sub {
    my $dir = shift;
    require File::Path;
    File::Path::make_path($dir);
    return -d $dir ? TRUE : FALSE;
};
$code{'chk-sum.bmw.L13-str'} = sub {
    my $in   = join '', map { defined $ARG ? $ARG : '' } @ARG;
    my $hash = 0;
    $hash = ( $hash * 33 + $ARG ) % 10000000000000 for unpack 'C*', $in;
    return sprintf '%013d', $hash;
};
$code{'plugin.web.auth.admit.gate'}   = sub { return ( 0, undef, [] ) };
$code{'plugin.web.auth.admit.record'} = sub { return TRUE };

compile_module(qw| format.yaml.load_file |);
compile_module( qw| base.file.open |,
    "$module_prefix\nuse Fcntl qw| O_CREAT |;" );
$code{'file.open'} = $code{'base.file.open'};
$data{'format'}{'yaml'} = {
    'loader'  => \&YAML::XS::LoadFile,
    'backend' => qw| YAML::XS |,
};

compile_module($_) for qw|
    plugin.web.auth.session.path
    plugin.web.auth.session.read
    plugin.web.auth.session.write
    plugin.web.auth.session.cfg
    plugin.web.auth.session.prune
    plugin.web.auth.store.group
    plugin.web.auth.destroy_session
    plugin.web.auth.create_session
    plugin.web.auth.verify_session
    plugin.web.auth.rotate_session
    plugin.web.auth.ui_session.begin
    plugin.web.auth.ui_session.info
    plugin.web.auth.admit.renew
    plugin.web.auth.admit.status
    |;

my $tmp = tempdir( 'p7-web-ui-rolling-XXXXXXXX', TMPDIR => 1, CLEANUP => 1 );
$data{'system'}{'path'}{'zenka-dirs'} = { 'var_P7' => $tmp };
$data{'system'}{'node'}{'name'}       = qw| test-node |;
$data{'system'}{'amos-zenka-user'}    = qw| test-user |;
$data{'plugin.web.auth'}{'cfg'}       = {
    'secret'  => qw| test-secret |,
    'session' => { 'prune_after_epochs' => 7 },
};

my @tokens;

sub mint_ui {
    my $ttl   = shift;
    my $param = { 'user_id' => qw| rolling-user | };
    $param->{'ttl'} = $ttl if defined $ttl;
    my $created = $code{'plugin.web.auth.create_session'}->($param);
    push @tokens, $created->{'token'};
    my $session = $code{'plugin.web.auth.ui_session.begin'}->(
        $code{'plugin.web.auth.verify_session'}->( $created->{'token'} ) );
    return ( $created->{'token'}, $session );
}

sub envelope {
    my $reply = shift // {};
    return eval { JSON::XS::decode_json( $reply->{'data'} ) } // {};
}

sub reply_body {
    my $env = shift // {};
    return eval { JSON::XS::decode_json( $env->{'body'} // '' ) } // {};
}

sub auth_call {
    my ( $module, $token ) = @ARG;
    return envelope(
        $code{$module}->(
            {   'param' => {
                    'peer_addr'     => qw| 192.0.2.44 |,
                    'peer_tls'      => 1,
                    'auth_header'   => '',
                    'cookie_header' => "p7_session=$token",
                },
            }
        )
    );
}

say "\n :. rolling defaults and rotation overlap";
my $cfg = $code{'plugin.web.auth.session.cfg'}->();
ok( $cfg->{'ttl_seconds'} == 93600
        and $cfg->{'idle_timeout_seconds'} == 0
        and $cfg->{'max_age_seconds'} == 0
        and $cfg->{'overlap_seconds'} == 30,
    '26-hour lease and optional bounds default as configured'
);
my ( $first_token, $first_session ) = mint_ui();
ok( $first_session->{'data'}{'ui'}{'max_expires_at_epoch'} == 0,
    'a default ui session has no absolute expiry' );
$first_session->{'data'}{'ui'}{'last_activity_epoch'} = time - 9999999;
$code{'plugin.web.auth.session.write'}
    ->( $first_session->{'token_hash'}, $first_session );
ok( defined $code{'plugin.web.auth.verify_session'}->($first_token),
    'idle and maximum-age bounds are off by default' );

my $first_env  = auth_call( qw| plugin.web.auth.admit.renew |, $first_token );
my $first_body = reply_body($first_env);
my ($second_token)
    = ( $first_env->{'set_cookie'} // '' ) =~ m|^p7_session=([^;]+)|;
push @tokens, $second_token if defined $second_token;
my ($cookie_age) = ( $first_env->{'set_cookie'} // '' ) =~ m|Max-Age=(\d+)|;
ok( ( $first_env->{'status'} // 0 ) == 200
        and defined $second_token
        and ( $first_body->{'session'}{'max_expires_at_epoch'} // -1 ) == 0,
    'renewal rolls the lease without a maximum age'
);
ok( defined $cookie_age and $cookie_age > 93590 and $cookie_age <= 93600,
    'cookie max-age follows the lease when no maximum exists'
);
ok( defined $code{'plugin.web.auth.verify_session'}->($first_token),
    'rotated token remains valid inside its overlap window'
);

my $second_env
    = auth_call( qw| plugin.web.auth.admit.renew |, $second_token );
my ($third_token)
    = ( $second_env->{'set_cookie'} // '' ) =~ m|^p7_session=([^;]+)|;
push @tokens, $third_token if defined $third_token;
ok( ( $second_env->{'status'} // 0 ) == 200 and defined $third_token,
    'a successor rotates into a longer session chain' );

say "\n :. reuse revokes the chain and leaves a prunable tombstone";
my $first_hash = $first_session->{'token_hash'};
my $first_old  = $code{'plugin.web.auth.session.read'}->($first_hash);
$first_old->{'expires_at_epoch'} = time - 1;
$code{'plugin.web.auth.session.write'}->( $first_hash, $first_old );
my $reuse_env  = auth_call( qw| plugin.web.auth.admit.renew |, $first_token );
my $reuse_body = reply_body($reuse_env);
ok( ( $reuse_env->{'status'} // 0 ) == 401
        and ( $reuse_body->{'error'} // '' ) eq qw| session_reused |,
    'renewal with a rotated token after overlap answers session_reused'
);
my $second_hash = $code{'chk-sum.bmw.L13-str'}->($second_token);
my $third_hash  = $code{'chk-sum.bmw.L13-str'}->($third_token);
ok( !defined $code{'plugin.web.auth.session.read'}->($first_hash)
        and !defined $code{'plugin.web.auth.session.read'}->($second_hash)
        and !defined $code{'plugin.web.auth.session.read'}->($third_hash),
    'reuse destroys the presented token and every active successor'
);
my ($tombstone_file) = glob "$tmp/shared/web-auth/expired/*/$first_hash.yaml";
my $tombstone = eval { YAML::XS::LoadFile($tombstone_file) } // {};
ok( ( $tombstone->{'rotation'}{'current_hash'} // '' ) eq $second_hash
        and ( $tombstone->{'user_id'} // '' ) eq qw| rolling-user |
        and ( $tombstone->{'rotation'}{'rotated_at_epoch'} // 0 ) > 0,
    'expired tombstone retains successor, user and rotation time'
);
my $repeat_env
    = auth_call( qw| plugin.web.auth.admit.status |, $first_token );
my $repeat_body = reply_body($repeat_env);
ok( ( $repeat_env->{'status'} // 0 ) == 401
        and ( $repeat_body->{'error'} // '' ) eq qw| session_reused |,
    'the expired tombstone preserves the reuse response'
);
my $reuse_log = grep {
            ( $ARG->[1] // '' ) =~ m|session token reuse|
        and ( $ARG->[2] // '' ) eq qw| rolling-user |
        and ( $ARG->[3] // '' ) eq qw| 192.0.2.44 |
} @logged;
ok( $reuse_log >= 2, 'reuse alerts log the user and peer' );

$data{'plugin.web.auth'}{'cfg'}{'session'}{'prune_after_epochs'} = 0;
$code{'plugin.web.auth.session.prune'}->();
ok( !-f $tombstone_file, 'tombstones share expired-session pruning' );
$data{'plugin.web.auth'}{'cfg'}{'session'}{'prune_after_epochs'} = 7;

say "\n :. lease expiry and opt-in bounds";
my ( $expired_token, $expired_session ) = mint_ui(30);
$expired_session->{'expires_at_epoch'} = time - 1;
$code{'plugin.web.auth.session.write'}
    ->( $expired_session->{'token_hash'}, $expired_session );
ok( !defined $code{'plugin.web.auth.verify_session'}->($expired_token)
        and ( $data{'plugin.web.auth'}{'verify_error'} // '' ) ne
        qw| session_reused |,
    'an unrenewed lease expires without a reuse alert'
);

$data{'web'}{'auth'}{'session'} = {
    'idle_timeout_seconds' => 0,
    'max_age_seconds'      => 120,
};
my ( $max_token, $max_session ) = mint_ui();
ok( $max_session->{'data'}{'ui'}{'max_expires_at_epoch'} > time,
    'a positive configured maximum age creates an absolute bound'
);
$max_session->{'data'}{'ui'}{'max_expires_at_epoch'} = time - 1;
$code{'plugin.web.auth.session.write'}
    ->( $max_session->{'token_hash'}, $max_session );
ok( !defined $code{'plugin.web.auth.verify_session'}->($max_token),
    'the configured maximum-age bound is enforced' );

$data{'web'}{'auth'}{'session'} = {
    'idle_timeout_seconds' => 60,
    'max_age_seconds'      => 0,
};
my ( $idle_token, $idle_session ) = mint_ui();
$idle_session->{'data'}{'ui'}{'last_activity_epoch'} = time - 61;
$code{'plugin.web.auth.session.write'}
    ->( $idle_session->{'token_hash'}, $idle_session );
ok( !defined $code{'plugin.web.auth.verify_session'}->($idle_token),
    'the configured idle bound is enforced' );

my $logged_text = join "\n", map { join ' ', @{$ARG} } @logged;
my $logged_tokens
    = grep { length and index( $logged_text, $ARG ) >= 0 } @tokens;
ok( $logged_tokens == 0, 'no clear token appears in logs' );

say sprintf "\n :. %d passed, %d failed\n", $pass_count, $fail_count;
exit( $fail_count ? 1 : 0 );

#,,,,,.,,,,.,,..,,,.,,.,.,,,.,..,,...,.,,,.,.,..,,...,...,..,,,,,,.,.,,,,,.,,,
#UDPINRMC66NFINAWSZHURVOMT6VEEW7WQ7I7OO5YLTQ75G7UMGVMOC4XT24TIED6FYDRIPJWZX564
#\\\|IRUXUMK6OOXST6J6VTWGYJ4CD6AEUA34LZ2A6DBQPF6EAOIZB7L \ / AMOS7 \ YOURUM ::
#\[7]LSHKPM6QLTD3KO3YVRM55KG4KXNPICNVV2AIYXN6OTPHLQFD7KAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
