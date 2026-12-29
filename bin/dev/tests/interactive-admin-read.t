#!/usr/bin/env perl

## an interactive admin read counts as work [ brief 116 ] : a declared read ##
## from a session that set 'select-strm-mode interactive' and is a user     ##
## session of the AMOS user starts the stopped on-demand zenka, the reply   ##
## carries a note. scripts [ no marker ], other users and zenka sessions    ##
## [ forged marker ] stay readers. a hold is refused for all                ##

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

my %routes;
my $route_n = 0;
$code{'base.route.add'} = sub {
    my $p = shift;
    my $r = {
        'source' => $p->{'source'},
        'target' => { 'sid' => $p->{'target'}{'sid'}, 'cmd_id' => ++$route_n }
    };
    $routes{ $p->{'source'}{'sid'} } = $r;
    return $r;
};

load_module($ARG) for qw|
    base.regex
    base.handler.command.route_to_target
    cube.route.interactive_admin
    base.zenki.ondemand.handler.startup_reply
    base.handler.ondemand_startup
    |;
load_module( 'base.cmd.ondemand-zenka',   $cmd_header );
load_module( 'cube.cmd.select-strm-mode', $cmd_header );
$data{'system'}{'AMOS-user'} = 'taeki';

$data{'regex'}{'base'} = $code{'base.regex'}->();
$data{'user'}{'v7-zenki'}{'session'} = { 200 => 1 };

sub cube_cmd { $code{'base.cmd.ondemand-zenka'}->( { 'args' => shift } ) }

sub reset_state {
    @logs                     = ();
    @sent                     = ();
    @routed                   = ();
    $timers                   = 0;
    $data{'zenki'}{'virtual'} = {};
    %routes                   = ();
    cube_cmd('add settings');
    cube_cmd('intent settings read get subscribe');
    $data{'session'} = {
        100 => { 'user' => 'unix-taeki', 'auth' => { 'method' => 'unix' } },
        101 => { 'user' => 'unix-guest', 'auth' => { 'method' => 'unix' } },
        102 => { 'user' => 'taeki',      'auth' => { 'method' => 'zenka' } },
        103 => { 'user' => 'unix-taeki', 'auth' => { 'method' => 'unix' } },
        300 => { 'user' => 'settings',   'auth' => { 'method' => 'zenka' } },
    };
}

sub call {
    my ( $sid, $cmd ) = @ARG;
    my $output = '';
    $code{'base.handler.command.route_to_target'}->(
        {   'session'      => $data{'session'}{$sid},
            'id'           => $sid,
            'user'         => $data{'session'}{$sid}{'user'},
            'cmd'          => "settings.$cmd",
            'cmd_id'       => 9,
            'cmd_id_str'   => '(9)',
            'cmd_usr_str'  => "settings.$cmd",
            'call_args'    => { 'args' => undef },
            'args_orig'    => undef,
            'command_mode' => 1,
            'output'       => \$output
        }
    );
    return $output;
}

sub mark {
    my $sid = shift;
    return $code{'cube.cmd.select-strm-mode'}
        ->( { 'session_id' => $sid, 'args' => 'interactive' } );
}

sub entry {
    my $id = $code{'base.zenki.ondemand_registered'}->(shift);
    return $data{'zenki'}{'virtual'}{$id};
}

sub started {
    scalar grep { $_->{'command'} eq 'v7-zenki.start_once' } @sent;
}

my $not_present
    = "(9)FALSE not present [ read call, 'settings' is not running ]\n";

##[ the marker ]##############################################################

reset_state();
my $r = mark(100);
is( $r->{'data'}, 'interactive', 'AMOS user unix session : marker kept' );
ok( $data{'session'}{100}{'interactive'}, '  :.. session flagged' );
is( $data{'session'}{100}{'strm-mode-locking'},
    undef, '  :.. strm-mode untouched' );
$r = mark(101);
is( $r->{'mode'}, 'true', 'other user : TRUE answer' );
ok( !$data{'session'}{101}{'interactive'}, '  :.. marker ignored' );
mark(102);
ok( !$data{'session'}{102}{'interactive'},
    'zenka session named as the AMOS user : forged marker ignored' );
$data{'session'}{104}
    = { 'user' => 'unix-taeki', 'auth' => { 'method' => 'unix' } };
$data{'session'}{104}{'user'} = 'unix-taeki[nshell]';
mark(104);
ok( $data{'session'}{104}{'interactive'},
    "'unix-taeki[nshell]' subname : still the AMOS user" );
$data{'system'}{'AMOS-user'} = undef;
mark(103);
ok( !$data{'session'}{103}{'interactive'},
    'no AMOS user configured : ignored'
);
$data{'system'}{'AMOS-user'} = 'taeki';

##[ interactive admin read : work ]###########################################

reset_state();
mark(100);
my $out = call( 100, 'get' );
is( $out, '', 'interactive admin read : no immediate reply' );
is( scalar entry('settings')->{'queue'}->@*, 1, '  :.. queued' );
ok( entry('settings')->{'queue'}[0]{'read_started'},
    '  :.. marked read_started' );
is( started(), 1, '  :.. start_once sent' );
ok( entry('settings')->{'starting'}, '  :.. marked starting' );

## the zenka comes up : replay + note ##
$code{'base.zenki.ondemand.handler.startup_reply'}->(
    {   'cmd'       => 'TRUE',
        'call_args' => { 'args' => "zenka 'settings' is online [300]" },
        'params'    => {
            'v_id' => $code{'base.zenki.ondemand_registered'}->('settings')
        }
    }
);
like( $data{'session'}{300}{'buffer'}{'output'} // '',
    qr{^\(1\)get\n\z}, 'replayed to the arrived zenka' );
my $hook = $routes{100}{'hook_data'};
ok( ref $hook eq 'HASH', '  :.. route carries the note hook' );
my $args = 'blue';
$hook->{'handler'}
    ->( { 'mode' => 'TRUE', 'args' => \$args, 'data' => $hook->{'data'} } );
is( $args,
    "blue [ 'settings' started for your read ]",
    '  :.. note appended'
);
ok( 'TRUE'         =~ $hook->{'mode'}
        && 'FALSE' =~ $hook->{'mode'}
        && 'STRM'  !~ $hook->{'mode'},
    '  :.. TRUE \ FALSE, never STRM'
);
unlike( $args, qr{ ; }, '  :.. no semicolon separator' );
my $body = "colour = blue\n";
$hook->{'handler'}
    ->( { 'mode' => 'SIZE', 'args' => \$body, 'data' => $hook->{'data'} } );
is( $body,
    "colour = blue\n[ 'settings' started for your read ]\n",
    '  :.. SIZE body [ settings.get ] : note on its own line'
);
ok( 'SIZE' =~ $hook->{'mode'}, '  :.. SIZE matched' );

## a work call already started it : the read is queued, no note ##
reset_state();
mark(100);
call( 103, 'set' );
call( 100, 'get' );
is( scalar entry('settings')->{'queue'}->@*,
    2, 'read behind a work start : queued' );
ok( !entry('settings')->{'queue'}[1]{'read_started'},
    '  :.. no note, the read did not start it'
);
is( started(), 1, '  :.. one start_once' );

##[ the same read without the marker : reader ]###############################

reset_state();
is( call( 103, 'get' ), $not_present, 'script [ no marker ] : not present' );
is( started(),          0,            '  :.. nothing started' );

reset_state();
mark(101);
is( call( 101, 'get' ), $not_present, 'non-admin interactive : not present' );
is( started(),          0,            '  :.. nothing started' );

reset_state();
mark(102);
$data{'session'}{102}{'interactive'} = TRUE;    ## forged past select ##
is( call( 102, 'get' ),
    $not_present, 'zenka session with a forged flag : not present' );
is( started(), 0, '  :.. nothing started' );

reset_state();
mark(100);
call( 100, 'set' );
ok( !entry('settings')->{'queue'}[0]{'read_started'},
    'interactive work call : no note marker'
);

##[ hold : refused for all ]##################################################

reset_state();
mark(100);
call( 100, 'get' );
$code{'base.handler.ondemand_startup'}->(
    {   'cmd'       => 'FALSE',
        'call_args' => {
                  'args' => "blocked : zenka 'settings' is on hold [ until "
                . "released \\ 'v7-zenki.start settings' "
                . "ends it ]"
        },
        'params' => {
            'v_id' => $code{'base.zenki.ondemand_registered'}->('settings')
        }
    }
);
is( $data{'session'}{100}{'buffer'}{'output'},
    "(9)FALSE zenka 'settings' is on hold [ until "
        . "released \\ 'v7-zenki.start settings' ends it ]\n",
    'held zenka : interactive admin read refused, names v7-zenki.start'
);
reset_state();
is( call( 103, 'get' ), $not_present, 'held zenka, script : not present' );

done_testing();

#,,..,..,,,..,.,,,.,.,,,,,.,,,,..,.,,,,,,,,,,,..,,...,...,,..,..,,...,.,.,,,.,
#TYIBMEEI5P7VZ7Z6IQ7TGXVFYA4XRO3ZS6YCLSRIJYWGLC5HPAFXD2WVHVQ6243VMPLB4SUMLJK26
#\\\|VXFOFO6NL5RDB5PM4ZFVCELF2MFTJ2SUPI46AG73WBYPDIKXPGN \ / AMOS7 \ YOURUM ::
#\[7]JOBPPUBELQOXKLTZTYFEDP33WIUJZ7EH4RE77J2STQBZ3Q62DGDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
