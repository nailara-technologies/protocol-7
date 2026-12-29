#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;
use open qw| :encoding(UTF-8) |;
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;

## protocol-7-menu -> settings forward, the whole chain on real modules :   ##
## hue-set -> notify_online reply in the shape process_reply hands it ->    ##
## settings-forward -> the cube alias rewrite cut from base.handler.command ##
## with the aliases of cfg/zenki/cube/command_aliases -> settings.requester ##
## -> settings.cmd.set. sessions, file io and the wire are stubs            ##

use constant { TRUE => 5, FALSE => 0, UNKNOWN => 2 };

BEGIN {
    my $up = File::Spec->updir;
    $main::root_path = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    unshift @INC,
        File::Spec->catdir( $main::root_path, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use AMOS7::B32                ();
use Digest::BMW               ();
no warnings qw| once |;
*main::encode_b32r = \&AMOS7::B32::encode_b32r;

our %data;
our %code;
our %keys;
our $call;
our $ARG;
our @ARG;

my $checks = 0;
my $failed = 0;

sub ok {
    my ( $cond, $label ) = @ARG;
    $checks++;
    $failed++ if not $cond;
    say $cond ? "ok   : $label" : "FAIL : $label";
    return $cond;
}

sub load_module {
    my ($name) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open( my $fh, '<', $path ) or die "cannot read $path";
    local $RS = undef;
    my $src = <$fh>;
    close $fh;
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;
    $code{$name}
        = eval "sub {\n#line 1 $name\n" . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
    return;
}

sub read_src {
    my ($rel) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, split m|/|, $rel );
    open( my $fh, '<', $path ) or die "cannot read $path";
    local $RS = undef;
    my $src = <$fh>;
    close $fh;
    return $src;
}

load_module($ARG) for qw|
    settings.init_code settings.keys settings.requester settings.record
    settings.apply settings.plugins.run settings.plugin.display
    settings.notify settings.diff settings.publish settings.route_send
    settings.sync settings.cmd.set settings.cmd.get
    protocol-7-menu.hue-color protocol-7-menu.hue-settings
    protocol-7-menu.hue-pending protocol-7-menu.cmd.hue-set
    protocol-7-menu.handler.settings-forward
    base.alias.setup_source_zenka
    |;
ok( TRUE, 'chain modules compile' );

##  the reply handler argument shape, read from process_reply itself  ##
my $process_reply = read_src('src/base.handler.command.process_reply');
my ($handler_hash)
    = $process_reply
    =~ m|calling reply handler  ##\s*\$call_reply_handler->\(.*?(\{.*?\})\s*\);|s;
ok( defined $handler_hash
        and $handler_hash =~ m|'call_args'|
        and $handler_hash !~ m|'data'|,
    'process_reply hands reply handlers call_args, no data key'
);

##  the alias rewrite cut from base.handler.command  ##
my $handler_src = read_src('src/base.handler.command');
my ($rewrite)
    = $handler_src
    =~ m{(if \( defined \$alias_to and length \$alias_to \) \{.*?\n\})\n}s;
ok( defined $rewrite, 'alias rewrite block found in base.handler.command' );
my $alias_rewrite
    = eval 'sub { my ( $cmd, $alias_to, $call_args, '
    . '$session, $id, $user ) = @ARG;' . "\n"
    . p7_syntax__translate($rewrite)
    . "\n return \$cmd; }"
    or die "alias rewrite compile : $EVAL_ERROR";

##  real command aliases from the cube config  ##
my $aliases_cfg = read_src('cfg/zenki/cube/command_aliases');
$aliases_cfg =~ s|\\\n| |g;
foreach my $line ( split m|\n|, $aliases_cfg ) {
    next if $line !~ m|\A\s*(setup\.aliases\.\S+)\s*=\s*(.*?)\s*\z|;
    my @path = split m|\.|, $1;
    $data{ $path[0] }{ $path[1] }{ $path[2] } = $2;
}
$data{'alias'}     = {};
$code{'base.logs'} = sub {1};
$code{'base.alias.setup_source_zenka'}->();
ok( ( $data{'alias'}{'settings.set'} // '' ) eq
        'settings.set SOURCE_ZENKA SOURCE_KIND',
    'settings.set carries the source_zenka_kind alias'
);

##  menu grant for settings.set and get-instance-ids  ##
my $access = read_src('cfg/zenki/cube/access.zenki') =~ s|\\\n| |gr;
my ($menu_grant)
    = $access =~ m|^\s*access\.cmd\.usr\.protocol-7-menu\s*=\s*(.*)$|m;
ok( defined $menu_grant
        and " $menu_grant " =~ m| settings\.set |
        and " $menu_grant " =~ m| v7-zenki\.get-instance-ids |,
    'the menu is granted settings.set and v7-zenki.get-instance-ids'
);

##  settings trusted_callers by the alias name  ##
my ($trusted)
    = read_src('cfg/zenki/settings/zenka.v7')
    =~ m|^settings\.cfg\.trusted_callers\s*=\s*(.*?)\s*$|m;
ok( " $trusted " =~ m| protocol-7-menu |,
    'protocol-7-menu is a trusted caller by its cube user name' );

##  stubs  ##
my ( %files, @logs, @menu_routes );
$code{'base.logs'}  = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
$code{'base.log'}   = $code{'base.logs'};
$code{'base.ntime'} = sub {1_000_000_000_000};
$code{'base.ntime.b32'}        = sub {1};
$code{"base.perlmod.autoload"} = sub { eval "require $ARG[0]; 1" };
$code{'base.path-set-up.check-zenka-paths'} = sub {TRUE};
$code{'file.zenka_dir.load'}                = sub {
    exists $files{ $ARG[0] } ? \( my $copy = $files{ $ARG[0] } ) : undef;
};
$code{'file.zenka_dir.write'} = sub {
    $files{ $ARG[0] } = ${ $ARG[1] };
    length ${ $ARG[1] };
};
$code{'base.session.user'}
    = sub { $data{'test'}{'session'}{ $ARG[0] } // '' };
$data{'test'}{'session'}{1}                = 'alice'; ## menu user session ##
$data{'test'}{'session'}{2}                = 'cube';  ## settings cube link ##
$data{'system'}{'node'}{'name'}            = 'host-a';
$data{'settings'}{'test'}{'route_send'}    = sub {1};
$data{'protocol-7-menu'}{'menu-structure'} = {};
$code{'protocol-7-menu.hue-provider'} = sub {TRUE};
$code{'protocol-7-menu.hue-changed'}  = sub {TRUE};
$code{'protocol-7-menu.style.update'} = sub {TRUE};
$code{'protocol-7.route-send'}        = sub { push @menu_routes, $ARG[0]; 1 };
$code{'settings.init_code'}->();

##  1 hue-set  ##
$call = { 'args' => 'hue 77', 'session_id' => 1 };
my $reply = $code{'protocol-7-menu.cmd.hue-set'}->();
ok( $reply->{'mode'} eq 'true' and @menu_routes == 1,
    'hue-set saves and asks for the settings instance'
);
ok( $menu_routes[0]{'command'} eq 'v7-zenki.notify_online'
        and $menu_routes[0]{'call_args'}{'args'} eq 'settings',
    '  :.. read while present : notify_online settings, '
        . 'no :start: [ a stopping instance is no presence ]'
);
$call = { 'args' => 'hue 78', 'session_id' => 1 };
$code{'protocol-7-menu.cmd.hue-set'}->();
ok( @menu_routes == 1,
    '  :.. a second change while the wait is open adds no waiter' );
$call = { 'args' => 'hue 77', 'session_id' => 1 };
$code{'protocol-7-menu.cmd.hue-set'}->();

##  2 the instance reply as process_reply delivers it  ##
my $route = shift @menu_routes;
$data{'protocol-7-menu'}{'style'}{'settings-active'} = TRUE;
$code{ $route->{'reply'}{'handler'} }->(
    {   'sid'       => 7,
        'cmd'       => 'TRUE',
        'call_args' => { 'args' => "zenka 'settings' already online., [7]" },
        'params'    => $route->{'reply'}{'params'}
    }
);
ok( @menu_routes == 1 and $menu_routes[0]{'command'} eq 'settings.set',
    'the instance reply in call_args forwards settings.set'
);
ok( !exists $data{'protocol-7-menu'}{'style'}{'forward-inflight'},
    '  :.. the reply ends the wait' );

##  3 the cube alias rewrite for the menu zenka session  ##
my $set_call = shift @menu_routes;
my $cmd      = $alias_rewrite->(
    'settings.set',
    $data{'alias'}{'settings.set'},
    $set_call->{'call_args'},
    { 'auth' => { 'method' => 'zenka' } },
    41, 'protocol-7-menu'
);
ok( $cmd eq 'settings.set'
        and $set_call->{'call_args'}{'args'} eq
        'protocol-7-menu kind:zenka user=alice display.hue 77',
    "alias rewrite : '$set_call->{'call_args'}{'args'}'"
);

##  4 settings.set on the cube link  ##
$call  = { 'args' => $set_call->{'call_args'}{'args'}, 'session_id' => 2 };
$reply = $code{'settings.cmd.set'}->();
ok( $reply->{'mode'} eq 'true'
        and $reply->{'data'} =~ m|display\.hue = 77 for alice|,
    "settings.set accepts the forward : $reply->{'data'}"
);
$call  = { 'args' => 'display.hue', 'session_id' => 1 };
$reply = $code{'settings.cmd.get'}->();
ok( $reply->{'data'} =~ m|77|, 'settings.get display.hue reads 77' );

##  active settings receives changes without an optimistic local write  ##
my $fallback_before = $files{'data/color-hue.p7'};
@menu_routes = ();
$call        = { 'args' => 'hue 88', 'session_id' => 1 };
$reply       = $code{'protocol-7-menu.cmd.hue-set'}->();
ok( $reply->{'mode'} eq 'true'
        and @menu_routes == 1
        and $menu_routes[0]{'command'} eq 'settings.set'
        and $menu_routes[0]{'call_args'}{'args'} eq
        'user=alice display.hue 88'
        and $files{'data/color-hue.p7'} eq $fallback_before,
    'active hue-set goes to settings and leaves the fallback mirror alone'
);

##  a first contact reads the authoritative record before forwarding  ##
@menu_routes = ();
$data{'protocol-7-menu'}{'style'}{'settings-active'} = FALSE;
$code{'protocol-7-menu.handler.settings-forward'}->(
    {   'cmd'       => 'TRUE',
        'call_args' => { 'args' => '3390554' },
        'params'    => $route->{'reply'}{'params'},
    }
);
ok( @menu_routes == 1 and $menu_routes[0]{'command'} eq 'settings.get',
    'an unmigrated first contact becomes settings.get' );
$data{'protocol-7-menu'}{'style'}{'settings-active'} = TRUE;

##  5 refusals and skips log one line each  ##
@logs = ();
$code{'protocol-7-menu.handler.settings-forward'}->(
    {   'cmd'       => 'FALSE',
        'call_args' => { 'args' => 'no matches found' },
        'params'    => $route->{'reply'}{'params'}
    }
);
ok( @logs == 1 && $logs[0] =~ m|not running|,
    'settings absent : one log line'
);
@logs = ();
$code{'protocol-7-menu.handler.settings-forward'}->(
    {   'cmd'       => 'TRUE',
        'call_args' => {},
        'params'    => $route->{'reply'}{'params'}
    }
);
ok( @logs == 1 && $logs[0] =~ m|empty|,
    'empty instance reply : one log line'
);
@logs = ();
$code{'protocol-7-menu.handler.settings-forward'}->(
    {   'cmd'       => 'TRUE',
        'call_args' => { 'args' => '1' },
        'params'    => { 'user' => 'A B' }
    }
);
ok( @logs == 1 && $logs[0] =~ m|refused|, 'bad params : one log line' );
@logs = ();
$call = { 'args' => 'user=alice display.hue 5', 'session_id' => 2 };
$code{'settings.cmd.set'}->();
ok( @logs == 1 && $logs[0] =~ m|cube alias missing|,
    'no alias : one log line' );
@logs = ();
$call = {
    'args'       => 'bob kind:user user=alice display.hue 5',
    'session_id' => 2
};
$code{'settings.cmd.set'}->();
ok( @logs == 1 && $logs[0] =~ m|trusted caller|,
    'untrusted user= : one log line' );
@logs = ();
$call = {
    'args'       => 'protocol-7-menu kind:zenka user=alice display.hue 999',
    'session_id' => 2
};
$code{'settings.cmd.set'}->();
ok( @logs == 1 && $logs[0] =~ m|refused for alice : display\.hue|,
    'bad value : one log line' );
@logs = ();
{
    local $code{'protocol-7.route-send'};
    delete $code{'protocol-7.route-send'};
    $call = { 'args' => 'hue 12', 'session_id' => 1 };
    $code{'protocol-7-menu.cmd.hue-set'}->();
}
ok( 1 == grep( {m|no route-send|} @logs ), 'no route-send : one log line' );

say '';
say sprintf ':: %d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,,.,,..,...,,,,,..,,,..,..,,,,,,...,,,,,...,..,,...,...,.,,,,,.,,.,,,..,..,,
#G5SFJOTQTSQKXNWABHH4LETR5ZD4XBOS6BTYFZ7PZIT5VEVUFNIUCW3W5NIWH22CKRGX4GU3YXASO
#\\\|YVU3Z25MG3I5RSGHE4MZJEPNDFZR5TMKXXMWVKW2DDCLUEGTQ7V \ / AMOS7 \ YOURUM ::
#\[7]S3LGXTWYMBIDPJRSHA4LY7HJKV4N2QO5COBDI2D7ABKY5QEVSIBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
