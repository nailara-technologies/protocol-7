#!/usr/bin/env perl

## call intent declared by the target [ brief 115 ] : a command the target ##
## lists in start.cfg 'command.intent.read' never starts a stopped         ##
## on-demand zenka -- cube answers at once, no queue entry, no start_once, ##
## no watchdog. work \ essential \ undeclared commands start it. v7-zenki  ##
## hands the lists to cube with the on-demand registration, a caller can   ##
## never upgrade a declared read [ strm.subscribe start => 1 ]             ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use FindBin               qw| $RealBin |;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our %data;
our %code;

## the compiled-in .cmd. header of bin/Protocol-7 ##
my $cmd_header = q{my $call = {}; if ( ref( $ARG[0] ) eq 'HASH' ) }
    . q{{ $call = $ARG[0] } else { $call->{'args'} = $ARG[0] }};

sub load_module {
    my ( $name, $prefix ) = @ARG;
    my $path = catfile( $root, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    my $cref
        = eval "sub {\n"
        . ( $prefix // '' ) . "\n"
        . p7_syntax__translate($src) . "\n}";
    die "$name : $EVAL_ERROR" if $EVAL_ERROR or ref $cref ne qw| CODE |;
    $code{$name} = $cref;
}

package FakeTimer {
    sub new    { bless {}, shift }
    sub cancel { }
}

package main;

my @logs;
my @sent;      ## protocol-7.command.send.local calls ##
my @routed;    ## protocol-7.route-send calls ##
my $timers = 0;
$code{'base.log'}                      = sub { };
$code{'base.logs'}                     = sub { push @logs, [@ARG] };
$code{'base.s_warn'}                   = sub { };
$code{'base.ntime'}                    = sub {1};
$code{'base.time'}                     = sub {time};
$code{'base.cnt_s'}                    = sub { $_[0] == 1 ? '' : 's' };
$code{'event.add_timer'}               = sub { $timers++; FakeTimer->new };
$code{'protocol-7.command.send.local'} = sub { push @sent, $_[0] };
$code{'protocol-7.route-send'}        = sub { push @routed, $_[0]; return 1 };
$code{'base.validate.composite_name'} = sub { return { 'valid' => 1 } };
$code{'base.list.element.add'}        = sub {
    my $p  = shift;
    my $id = 1 + scalar keys $p->{'key_ref'}->$*->%*;
    $p->{'key_ref'}->$*->{$id} = $p->{'val_ref'}->$*;
    return $id;
};
$code{'base.zenki.ondemand_registered'} = sub {
    my $name = shift;
    foreach my $id ( keys $data{'zenki'}{'virtual'}->%* ) {
        return $id if $data{'zenki'}{'virtual'}{$id}{'name'} eq $name;
    }
    return 0;
};
$code{'base.sprint_t'} = sub {"$_[1]FALSE $_[0]\n"};

load_module($ARG) for qw|
    base.regex
    base.handler.command.route_to_target
    v7-zenki.register_ondemand_zenki
    base.strm.subscribe.reply-handler
    base.strm.subscribe.wait-online
    |;
load_module( 'base.cmd.ondemand-zenka', $cmd_header );
$code{'strm.subscribe.wait-online'}
    = $code{ 'base.strm.subsc' . 'ribe.wait-online' };

$data{'regex'}{'base'} = $code{'base.regex'}->();
$data{'user'}{'v7-zenki'}{'session'} = { 200 => 1 };

sub cube_cmd { $code{'base.cmd.ondemand-zenka'}->( { 'args' => shift } ) }

sub reset_state {
    @logs                     = ();
    @sent                     = ();
    @routed                   = ();
    $timers                   = 0;
    $data{'zenki'}{'virtual'} = {};
    cube_cmd('add settings');
    cube_cmd('add weather');
}

sub call {
    my ( $target, $cmd ) = @ARG;
    my $output = '';
    $code{'base.handler.command.route_to_target'}->(
        {   'session'      => {},
            'id'           => 100,
            'user'         => 'unix-user',
            'cmd'          => "$target.$cmd",
            'cmd_id'       => 9,
            'cmd_id_str'   => '(9)',
            'cmd_usr_str'  => "$target.$cmd",
            'call_args'    => { 'args' => undef },
            'args_orig'    => undef,
            'command_mode' => 1,
            'output'       => \$output
        }
    );
    return $output;
}

sub entry {
    my $id = $code{'base.zenki.ondemand_registered'}->(shift);
    return $data{'zenki'}{'virtual'}{$id};
}

sub started {
    scalar grep { $_->{'command'} eq 'v7-zenki.start_once' } @sent;
}

##[ cube : ondemand-zenka intent ]############################################

reset_state();
my $r = cube_cmd('intent settings read get subscribe');
is( $r->{'mode'}, 'true', 'intent read set for a registered zenka' );
is_deeply( [ sort keys entry('settings')->{'intent_read'}->%* ],
    [qw| get subscribe |], '  :.. words stored in the virtual entry' );
$r = cube_cmd('intent nobody read get');
is( $r->{'mode'}, 'false', 'intent for an unregistered name : refused' );
cube_cmd('intent settings essential sync');
ok( entry('settings')->{'intent_essential'}{'sync'}, 'essential stored' );
cube_cmd('intent settings essential');
ok( !exists entry('settings')->{'intent_essential'},
    'no words : the list cleared' );
$r = cube_cmd('add settings');
is( $r->{'mode'}, 'false', "'add' unchanged : a second add still refused" );

##[ cube : route_to_target, on-demand branch ]################################

reset_state();
cube_cmd('intent settings read get subscribe');
cube_cmd('intent settings essential sync');
my $out = call( 'settings', 'get' );
is( $out,
    "(9)FALSE not present [ read call, 'settings' is not running ]\n",
    'read call to a stopped zenka : clear FALSE at once'
);
is( scalar entry('settings')->{'queue'}->@*, 0, '  :.. no queue entry' );
is( started(),                               0, '  :.. no start_once' );
is( $timers,                                 0, '  :.. no watchdog' );
ok( !exists entry('settings')->{'starting'}, '  :.. not marked starting' );
unlike( $out, qr{ ; }, '  :.. no semicolon separator' );

$out = call( 'settings', 'set' );
is( $out, '', 'work call [ declared lists, set unlisted ] : no reply yet' );
is( scalar entry('settings')->{'queue'}->@*, 1, '  :.. queued' );
is( started(),                               1, '  :.. start_once sent' );
is( $sent[-1]{'call_args'}{'args'}, 'settings', '  :.. for settings' );

reset_state();
cube_cmd('intent settings read get subscribe');
cube_cmd('intent settings essential sync');
call( 'settings', 'sync' );
is( started(), 1, 'essential call : starts' );

reset_state();
call( 'weather', 'temp' );
is( started(), 1, 'undeclared zenka : every call is work, starts' );

reset_state();
cube_cmd('intent settings read get');
call( 'settings', 'child.get' );
is( started(), 1, 'a deeper path is no declared read : starts' );

reset_state();
cube_cmd('intent settings read get');
call( 'settings', 'set' );
@sent = ();
$out  = call( 'settings', 'get' );
like( $out, qr{read call},
    'read call while the zenka is starting : refused' );

##[ v7-zenki : the lists go to cube with the registration ]###################

reset_state();
$data{'v7-zenki'}{'zenka'}{'instance'}
    = { 1 => { 'is-cube' => 1, 'root_sid' => 5 } };
$data{'v7-zenki'}{'registered_at_cube_seeded'}      = TRUE;
$data{'v7-zenki'}{'registered_at_cube'}             = {};
$data{'v7-zenki'}{'intent_at_cube'}                 = {};
$data{'v7-zenki'}{'start_setup'}{'zenki'}{'config'} = {
    'settings' => {
        'start'   => { 'on-demand' => 1 },
        'command' => { 'intent'    => { 'read' => 'get  subscribe' } }
    },
    'weather' => { 'start' => { 'on-demand' => 1 } },
    'plain'   => {}
};
@sent = ();
$code{'v7-zenki.register_ondemand_zenki'}->();
my @args = map { $_->{'call_args'}{'args'} } @sent;
is_deeply(
    \@args,
    [ 'add settings', 'add weather', 'intent settings read get subscribe' ],
    'register : add lines first, then the declared intent'
);
is( $data{'v7-zenki'}{'intent'}{'weather'}{'declared'},
    'UNDECLARED [ every command is work ]',
    'list intents : an undeclared on-demand zenka is marked'
);
is( $data{'v7-zenki'}{'intent'}{'settings'}{'list_read'},
    'get subscribe',
    'list intents : the read words'
);
ok( !exists $data{'v7-zenki'}{'intent'}{'plain'},
    'list intents : not on-demand, not listed'
);

@sent = ();
$code{'v7-zenki.register_ondemand_zenki'}->();
is( scalar @sent, 0, 'nothing new, nothing changed : nothing sent' );

$data{'v7-zenki'}{'start_setup'}{'zenki'}{'config'}{'weather'}{'command'}
    = { 'intent' => { 'read' => 'temp' } };
delete $data{'v7-zenki'}{'start_setup'}{'zenki'}{'config'}{'settings'}
    {'command'};
@sent = ();
$code{'v7-zenki.register_ondemand_zenki'}->();
@args = sort map { $_->{'call_args'}{'args'} } @sent;
is_deeply(
    \@args,
    [ 'intent settings read', 'intent weather read temp' ],
    'a changed declaration of known zenki '
        . ': pushed again, a dropped one cleared'
);

##[ caller upgrade refused : strm.subscribe start => 1 ]######################

$data{'base'}{'strm'}{'subscribe'}{'registry'}{'k1'} = {
    'publisher'    => 'settings',
    'start'        => TRUE,
    'backoff_n'    => 0,
    'last_attempt' => 0
};
@routed = ();
$code{'base.strm.subscribe.reply-handler'}->(
    {   'params'    => { 'key' => 'k1' },
        'cmd'       => 'FALSE',
        'call_args' => {
                  'args' => "not present [ read call, "
                . "'settings' is not running ]"
        }
    }
);
is( scalar @routed,        1, 'a read call refusal : the subscriber waits' );
is( $routed[0]{'command'}, 'v7-zenki.notify_online', '  :.. notify_online' );
is( $routed[0]{'call_args'}{'args'},
    'settings', '  :.. without :start: although start => 1' );

done_testing();

#,,.,,.,.,,,.,,,.,,,.,,,.,.,,,,.,,.,,,.,.,,,.,..,,...,...,..,,...,.,,,,.,,..,,
#4AMJWNQ6S3PW5NSDHAOKINYGB5XTKVH4SENPUOZUUZLF633TJBIVO7T3ZAANOPQZL6KDSMLNS76BC
#\\\|AD7SS6P6EVFZ3OSGT464C2ZIRD2TE3ROORYSFQJQ3CPVJGQR6U6 \ / AMOS7 \ YOURUM ::
#\[7]BTKN3GYQ5ST2EEZ43NH6NBDVFXN43OFGXC4KKINSFNGUWTVQUIDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
