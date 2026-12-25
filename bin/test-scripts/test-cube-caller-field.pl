#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## brief 81 : cube carries the caller of a routed command as a field       ##
## [ 'CALLER <cmd_id> <sid> <kind> <name>' in front of the command ], not  ##
## as text in the args. the real base.handler.command runs on both sides : ##
## cube's output buffer is fed into a zenka-side session. no zenka is      ##
## started, no network                                                     ##

use File::Spec;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;

BEGIN {
    my $up = File::Spec->updir;
    my $root
        = abs_path(
        File::Spec->rel2abs( File::Spec->catdir( $RealBin, $up, $up ) ) );
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
    $main::root_path = $root;
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use List::Util                qw| max |;
use constant TRUE  => 5;
use constant FALSE => 0;

our %code;
our %data;

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $cond, $name ) = @ARG;
    if   ($cond) { $pass++; say "  ok   : $name" }
    else         { $fail++; say "  FAIL : $name" }
    return $cond;
}

my $runtime_pragmas
    = q{no bytes; use File::stat; use open qw| :encoding(UTF-8) |;};

sub compile_module {
    my $name = shift;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open my $fh, '<', $path or die "cannot read $path : $OS_ERROR";
    my $src = join '', <$fh>;
    close $fh;
    my $cref
        = eval "$runtime_pragmas sub {\n# line 1 \"$name\"\n"
        . p7_syntax__translate($src) . "\n}";
    die "compile error in $name : $EVAL_ERROR" if not defined $cref;
    return $code{$name} = $cref;
}

package FakeWatcher {
    sub new       { my ( $c, $id ) = @_; return bless { id => $id }, $c }
    sub data      { return $_[0]{id} }
    sub stop      {return}
    sub start     {return}
    sub cancel    {return}
    sub is_active { return 1 }
    sub w         { return $_[0] }
}

package FakeTimer {
    sub new    { bless {}, shift }
    sub cancel { }
}

package main;

## generic stubs ##
my @logged;
$code{'base.logs'}     = sub { push @logged, [@ARG]; return TRUE };
$code{'base.log'}      = sub { push @logged, [@ARG]; return TRUE };
$code{'base.logt'}     = sub { push @logged, [@ARG]; return TRUE };
$code{'base.s_warn'}   = sub {return};
$code{'base.caller'}   = sub { return '[ test ]' };
$code{'base.ntime'}    = sub {1};
$code{'base.sprint_t'} = sub { return "$_[1]FALSE $_[0]\n" };
$code{'base.session.user'}
    = sub { return $data{'session'}{ $ARG[0] }{'user'} };
$code{'base.session.calc_cmd_stats'}   = sub {return};
$code{'base.has_access'}               = sub { return TRUE };
$code{'base.cfg_bool'}                 = sub { return $_[0] ? TRUE : FALSE };
$code{'base.handler.cmd_filter_hooks'} = sub {return};
$code{'base.handler.hooks.has_hooks'}  = sub {return};
$code{'base.zenki.resolve_routing_sids'} = sub { return @{ $ARG[2] } };
$code{'base.zenki.ondemand_registered'}
    = sub { return $_[0] eq 'viewer' && !$data{'viewer_up'} ? 1 : 0 };
$code{'event.add_timer'}               = sub { FakeTimer->new };
$code{'protocol-7.command.send.local'} = sub { return TRUE };
my $next_route = 76;
$code{'base.route.add'}
    = sub { return { 'target' => { 'cmd_id' => ++$next_route } } };
$code{'base.gen_id'}       = sub { return 4242 };
$code{'base.reverse-sort'} = sub { return sort keys %{ $_[0] } };

compile_module($ARG) for qw|
    base.regex base.handler.command base.handler.command.route_to_target
    base.format.multiline_command cube.route.caller_line
    base.zenki.ondemand.handler.startup_reply base.display.caller
    base.handler.command.process_reply
    |;
$data{'regex'}{'base'}                = $code{'base.regex'}->();
$data{'size'}{'buffer'}{'input'}      = 242707;
$data{'system'}{'zenka'}{'verbosity'} = { 'console' => 0, 'buffer' => 0 };
$data{'base'}{'session'}{'uname'}
    = { 'server' => '<server>', 'client' => '<client>' };
$data{'log'}{'level'}{'cmd-offset'} = {};

sub session {
    my ( $id, $user, %extra ) = @ARG;
    $data{'session'}{$id} = {
        'user'          => $user,
        'mode'          => 'client',
        'authenticated' => 'yes',
        'initialized'   => 1,
        'buffer'        => { 'input' => '', 'output' => '' },
        %extra
    };
    $data{'user'}{$user}{'session'}{$id} = { 'mode' => 'client' };
    return $id;
}

## the two sides share %data : the zenka type decides which side runs ##
sub as_cube  { $data{'system'}{'zenka'}{'type'} = 'cube' }
sub as_zenka { $data{'system'}{'zenka'}{'type'} = 'viewer' }

sub feed {
    my ( $id, $input ) = @ARG;
    $data{'session'}{$id}{'buffer'}{'input'} .= $input;
    my $rc;
    my $guard = 0;
    do {
        $rc = $code{'base.handler.command'}->( FakeWatcher->new($id) );
    } while ( length $data{'session'}{$id}{'buffer'}{'input'}
        and $rc == 0
        and ++$guard < 13 );
    return $rc;
}

sub take_output {
    my $id  = shift;
    my $out = $data{'session'}{$id}{'buffer'}{'output'};
    $data{'session'}{$id}{'buffer'}{'output'} = '';
    return $out;
}

##[ cube side ]###############################################################

as_cube();
$data{'cube'}{'caller_field'}{'zenki'} = 'viewer X-11 screenshot';
my $caller_sid = session( 1001, 'unix-p7', 'auth' => { 'method' => 'unix' } );
my $tile_sid   = session( 1002, 'tile', 'auth' => { 'method' => 'zenka' } );
my $viewer_sid = session( 3001, 'viewer' );
my $other_sid  = session( 3002, 'weather' );

say ': cube writes the field';

feed( $caller_sid, "(31)viewer.open -display :3100 /a.png\n" );
my $wire = take_output($viewer_sid);
ok( $wire eq "CALLER 77 1001 user unix-p7\n(77)open -display :3100 /a.png\n",
    'single line : the field in front, the args untouched'
);

feed( $caller_sid, "viewer.open+\n\ndisplay: :3100\n.\n" );
$wire = take_output($viewer_sid);
ok( scalar $wire =~ m{\ACALLER 78 1001 user unix-p7\n\(78\)open\+\n},
    'multiline + : the field in front of the packet' );
my $multi_wire = $wire;

feed( $tile_sid, "(32)3001.open /b.png\n" );
$wire = take_output($viewer_sid);
ok( $wire eq "CALLER 79 1002 zenka tile\n(79)open /b.png\n",
    'session addressed <sid>.cmd : the field, kind zenka'
);

feed( $caller_sid, "(33)weather.desc\n" );
ok( take_output($other_sid) eq "(80)desc\n",
    'a zenka not in cube.caller_field.zenki gets the command as before' );

feed( $caller_sid,
    "(34)viewer.open unix-p7 kind:user sid:3001 -display :3100\n" );
$wire = take_output($viewer_sid);
ok( $wire eq "CALLER 81 1001 user unix-p7\n(81)open "
        . "unix-p7 kind:user sid:3001 -display :3100\n",
    'a caller-sent prefix stays in the args, the field names the real caller'
);
my $fake_wire = $wire;
my $tile_line;

## a client sending a CALLER line to cube : never taken ##
take_output($caller_sid);
feed( $caller_sid, "CALLER 82 3001 zenka viewer\n(35)viewer.open /c.png\n" );
my $back = take_output($caller_sid);
$wire = take_output($viewer_sid);
ok( $back =~ m{FALSE}
        && $wire eq "CALLER 82 1001 user unix-p7\n(82)open /c.png\n",
    'cube refuses a client-sent CALLER line, '
        . 'the routed command names the client'
);

## '*' : all zenki ##
$data{'cube'}{'caller_field'}{'zenki'} = '*';
feed( $caller_sid, "(36)weather.desc\n" );
ok( take_output($other_sid) eq "CALLER 83 1001 user unix-p7\n(83)desc\n",
    "'*' writes the field for every zenka" );
$data{'cube'}{'caller_field'}{'zenki'} = 'viewer X-11 screenshot';

## a non-cube zenka routing to its child never writes the field ##
as_zenka();
feed( $caller_sid, "(37)viewer.open /d.png\n" );
ok( take_output($viewer_sid) eq "(84)open /d.png\n",
    'only cube writes the field [ a parent routing to a child does not ]' );
as_cube();

say ': on-demand replay';

$data{'session'}{$viewer_sid}{'mode'} = 'gone';
delete $data{'user'}{'viewer'};
$data{'zenki'}{'virtual'}
    = { 1 => { 'name' => 'viewer', 'type' => 'ondemand', 'queue' => [] } };
$data{'user'}{'v7-zenki'}{'session'} = { 2001 => 1 };
feed( $caller_sid, "(38)viewer.open /e.png\n" );
feed( $caller_sid, "(39)viewer.open+\n\ndisplay: :3100\n.\n" );
ok( @{ $data{'zenki'}{'virtual'}{1}{'queue'} } == 2,
    'two commands wait for the on-demand viewer'
);
my $new_viewer = session( 3003, 'viewer' );
$data{'viewer_up'} = 1;
$code{'base.zenki.ondemand.handler.startup_reply'}->(
    {   'params'    => { 'v_id' => 1 },
        'cmd'       => 'TRUE',
        'call_args' => { 'args' => q|zenka 'viewer' is online [3003]| }
    }
);
$wire = take_output($new_viewer);
ok( scalar $wire
        =~ m{\ACALLER 85 1001 user unix-p7\n\(85\)open /e\.png\nCALLER 86 1001 user unix-p7\n\(86\)open\+\n},
    'the replay carries the field, single line and multiline'
);
my $replay_wire = $wire;

## cube.<zenka>.cmd : the sending zenka's own send.local drops the cube ##
## hop, cube receives <zenka>.cmd from that zenka's link                ##
{
    my $route_was = $next_route;
    as_zenka();
    local $data{'system'}{'zenka'}{'name'} = 'tile';
    local $data{'session'} = {
        7001 => {
            'user'   => 'cube',
            'mode'   => 'client',
            'buffer' => { 'input' => '', 'output' => '' }
        }
    };
    local $data{'user'} = { 'cube' => { 'session' => { 7001 => {} } } };
    local $code{'protocol-7.command.send.local'};
    compile_module('base.protocol-7.command.send.local');
    $code{'base.protocol-7.command.send.local'}->(
        {   'command'   => 'cube.viewer.open',
            'call_args' => { 'args' => '/t.png' }
        }
    );
    $tile_line  = $data{'session'}{7001}{'buffer'}{'output'};
    $next_route = $route_was;
    as_cube();
}
$tile_line =~ s{\A\(\d+\)}{(40)};
feed( $tile_sid, $tile_line );
$wire = take_output($new_viewer);
my $tile_back = take_output($tile_sid);
ok( scalar $wire =~ m{\ACALLER \d+ 1002 zenka tile\n\(\d+\)open /t\.png\n\z},
    'cube.<zenka>.cmd : arrives at cube as <zenka>.cmd, the field in front'
) or say "    sent [$tile_line] wire [$wire] back [$tile_back]";

##[ zenka side ]##############################################################

say ': the zenka takes the field';

as_zenka();
%{ $data{'user'} } = ();
my $link = session( 5001, 'cube' );
$data{'protocol-7'}{'network'}{'parent_route'} = ['cube'];
my @calls;
$data{'base'}{'cmd'}{'open'} = 'test.cmd.open';
$code{'test.cmd.open'} = sub {
    my $call = shift;
    push @calls,
        {
        'caller' => $call->{'cube_caller'},
        'sid'    => $code{'base.display.caller'}->($call),
        'args'   => $call->{'args'},
        'data'   => $call->{'data'},
        };
    return { 'mode' => 'deferred' };
};

sub run_on_link {
    my ( $sid, $input ) = @ARG;
    @calls = ();
    feed( $sid, $input );
    return @calls;
}

my @got = run_on_link( $link,
    "CALLER 77 1001 user unix-p7\n(77)open -display :3100 /a.png\n" );
ok( @got == 1
        && $got[0]{'sid'} eq '1001'
        && $got[0]{'caller'}{'kind'} eq 'user'
        && $got[0]{'caller'}{'name'} eq 'unix-p7'
        && $got[0]{'args'} eq '-display :3100 /a.png',
    'single line : caller from the field, args as sent'
);

@got = run_on_link( $link, $multi_wire );
ok( @got == 1 && $got[0]{'sid'} eq '1001',
    'multiline + : caller from the field'
);

@got = run_on_link( $link, $fake_wire );
ok( @got == 1
        && $got[0]{'sid'} eq '1001'
        && $got[0]{'args'} eq 'unix-p7 kind:user sid:3001 -display :3100',
    'a faked prefix in the args is plain args'
);

@got = run_on_link( $link, $replay_wire );
ok( @got == 2 && $got[0]{'sid'} eq '1001' && $got[1]{'sid'} eq '1001',
    'on-demand replay : both commands carry the caller'
);

@got = run_on_link( $link,
    "CALLER 90 1001 user unix-p7\n(90)open /x.png\n(91)open /y.png\n" );
ok( @got == 2
        && $got[0]{'sid'} eq '1001'
        && !defined $got[1]{'sid'}
        && !defined $got[1]{'caller'},
    'a command without the field after one with it has no caller'
);

@got = run_on_link( $link, "CALLER 92 1001 user unix-p7\n(93)open /z.png\n" );
ok( @got == 1 && !defined $got[0]{'sid'},
    'a field for another command id is never attached' );

## p7-vscr + on-demand viewer : the replayed open asks cube about the ##
## p7-vscr owner session [ 1001 ], not about the viewer's own session ##
{
    compile_module('base.display.allowed');
    my @asked;
    local $code{'protocol-7.route-send'} = sub { push @asked, shift; TRUE };
    local $code{'base.ntime.delta_seconds'} = sub {0};
    $code{'test.cmd.draw'} = sub { return { 'mode' => 'true' } };
    my ($replayed)
        = run_on_link( $link,
        "CALLER 85 1001 user unix-p7\n(85)open /e.png\n" );
    my $call = {
        'cube_caller' => $replayed->{'caller'},
        'reply_id'    => 5
    };
    my $r = $code{'base.display.allowed'}->(
        {   'call'    => $call,
            'module'  => 'test.cmd.draw',
            'sid'     => $code{'base.display.caller'}->($call),
            'kind'    => 'draw',
            'display' => ':3100'
        }
    );
    ok( $r->{'mode'} eq 'deferred'
            && @asked == 1
            && $asked[0]{'call_args'}{'args'} eq '1001 display.draw.3100',
        'p7-vscr + on-demand viewer : the check names the p7-vscr session'
    );
    @asked = ();
    my $none = $code{'base.display.allowed'}->(
        {   'call'    => { 'reply_id' => 6 },
            'module'  => 'test.cmd.draw',
            'sid'     => undef,
            'kind'    => 'draw',
            'display' => ':3100'
        }
    );
    ok( $none->{'mode'} eq 'false' && !@asked,
        'a network call without the field is refused, never asked as self' );
}

## split across reads ##
@calls = ();
feed( $link, "CALLER 94 1001 us" );
ok( !@calls, 'a half CALLER line waits' );
feed( $link, "er unix-p7\n(94)op" );
ok( !@calls, 'a half command after the field waits' );
feed( $link, "en /s.png\n" );
ok( @calls == 1 && $calls[0]{'sid'} eq '1001',
    'a field and command split across three reads still pair' );

## a CALLER line from anything but the cube link ##
my $child = session( 5002, 'viewer-child' );
@got
    = run_on_link( $child, "CALLER 95 1001 user unix-p7\n(95)open /q.png\n" );
my $child_out = take_output($child);
ok( @got == 1 && !defined $got[0]{'sid'} && $child_out =~ m{FALSE},
    'a CALLER line from a non-cube session is a protocol error, no caller'
);

## inside cube a CALLER line is never taken ##
as_cube();
$data{'base'}{'cmd'}{'open'} = 'test.cmd.open';
@got = run_on_link( $link, "CALLER 96 1001 user unix-p7\n(96)open /r.png\n" );
ok( !grep( { defined $ARG->{'sid'} } @got ),
    'cube never takes a CALLER line, even from a session named cube' );

say '';
say ":: @{[ $pass + $fail ]} checks, $fail failed";
exit( $fail ? 1 : 0 );

#,,.,,,,,,,,.,,,,,.,,,,,,,,..,,,.,,,,,...,..,,..,,...,...,..,,.,,,,.,,.,,,,..,
#S2IXP2EHSS6UAHDV7PPK2YJKWIPTKLFUH2U3YZ7G5HV67NEECK5CJWEMGIDJDH4BYH7SUFOTCRE2M
#\\\|SRZBOTIPPETMSEDU2ZXPCHQK7H6NH6MHRHFFKIMYPMHJDPDVNBQ \ / AMOS7 \ YOURUM ::
#\[7]VJAURYAC347VJ6QJOL6HMFQQTTAAT5K2QNC2OTN5KM2ROYSK7KCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
