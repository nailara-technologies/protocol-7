#!/usr/bin/env perl

## a command to 'name[subname]' : one session by default, every one of them ##
## when the group mode was declared for that subname                        ##

use v5.32;
use strict;
use warnings;
use English;
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;

BEGIN {
    my $root
        = abs_path(
        File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir )
        );
    $main::root_path = $root;
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use constant { TRUE => 5, FALSE => 0 };

our ( %data, %code, $call, $ARG, @ARG );
my ( $checks, $failed, $route_id ) = ( 0, 0, 70 );

sub ok {
    my ( $condition, $label ) = @ARG;
    $checks++;
    $failed++ if not $condition;
    say $condition ? "ok   : $label" : "FAIL : $label";
    return;
}

sub compile_module {
    my ($name) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open my $fh, '<:raw', $path or die "cannot read $name : $OS_ERROR";
    my $source = do { local $RS = undef; <$fh> };
    close $fh;
    $source = "my \$call = shift;\n$source" if $name =~ m|\.cmd\.|;
    my $compiled = eval 'sub { ' . p7_syntax__translate($source) . ' }';
    die "$name compile : $EVAL_ERROR" if not $compiled;
    return $code{$name} = $compiled;
}

compile_module($ARG) for qw|
    base.zenki.resolve_routing_sids cube.cmd.set-routing-mode
    base.handler.command.route_to_target
    cube.cmd.session-groups
    |;

$code{$ARG} = sub {TRUE}
    for qw| base.log base.logs base.logt base.cfg_bool |;
$code{'base.ntime'}                     = sub {1000};
$code{'base.zenki.ondemand_registered'} = sub {FALSE};
$code{'base.handler.cmd_filter_hooks'}  = sub {undef};
$code{'base.sprint_t'}                  = sub { return join ' ', @ARG };
$code{'base.route.add'}
    = sub { return { 'target' => { 'cmd_id' => ++$route_id } } };

## player sessions : two in 'wall', one in 'single', one without a subname ##
my $started = 0;
foreach my $at (
    [ 1,   'caller' ],
    [ 121, 'mpv', 'wall' ],
    [ 122, 'mpv', 'wall' ],
    [ 123, 'mpv', 'single' ],
    [ 124, 'mpv' ]
) {
    my ( $sid, $user, $subname ) = $at->@*;
    $data{'session'}{$sid} = {
        'user'          => $user,
        'mode'          => qw| client |,
        'initialized'   => TRUE,
        'authenticated' => TRUE,
        'start_time'    => ++$started,
        'buffer'        => { 'output' => '' },
        ( defined $subname ? ( 'subname' => $subname ) : () )
    };
    $data{'user'}{$user}{'session'}{$sid} = TRUE;
    $data{'user'}{$user}{'subname'}{$subname}{$sid} = TRUE
        if defined $subname;
}
$data{'base'}{'session'}{'uname'} = { 'server' => 's-', 'client' => 'c-' };
$data{'system'}{'zenka'} = {
    'mode'      => qw| cube |,
    'verbosity' => { 'console' => 0, 'buffer' => 0 }
};
## the real patterns ##
compile_module('base.regex');
$data{'regex'}{'base'} = $code{'base.regex'}->();
my $re = $data{'regex'}{'base'};

## the sessions a command arrives at ##
sub reached {
    my ($target) = @ARG;
    my $output = '';
    $data{'session'}{$ARG}{'buffer'}{'output'} = '' for 121 .. 124;
    $code{'base.handler.command.route_to_target'}->(
        {   'session'      => $data{'session'}{1},
            'id'           => 1,
            'user'         => 'caller',
            'cmd'          => "$target.follow",
            'cmd_id'       => 0,
            'cmd_id_str'   => '',
            'call_args'    => { 'args' => 'line' },
            'command_mode' => 1,
            'output'       => \$output
        }
    );
    return join ' ', grep {
        $data{'session'}{$ARG}{'buffer'}{'output'} =~ m|follow line\n|
    } 121 .. 124;
}

sub set_mode {
    return $code{'cube.cmd.set-routing-mode'}->( { 'args' => $ARG[0] } )
        ->{'mode'};
}

ok( reached('mpv[wall]') eq '121', 'no mode declared : the oldest one only' );
ok( set_mode('mpv group') eq 'true',       'mode for the bare name' );
ok( reached('mpv') eq '121 122 123 124',   'bare name reaches them all' );
ok( reached('mpv[wall]') eq '121',         '.. and widens no subname' );
ok( set_mode('mpv') eq 'true',             'bare name reset' );
ok( set_mode('mpv[wall] group') eq 'true', 'mode for one subname' );
ok( reached('mpv[wall]') eq '121 122',     'the group reaches its two' );
ok( reached('mpv[single]') eq '123',       'another subname is untouched' );
ok( reached('mpv') eq '121',               'the bare name is untouched' );
ok( reached('122') eq '122',               'a session id stays one' );
ok( set_mode('mpv[wall] newest-first') eq 'true', 'other modes as well' );
ok( reached('mpv[wall]') eq '122',     'newest one of the subname' );
ok( set_mode('mpv[wall]') eq 'true',   'mode of the subname reset' );
ok( reached('mpv[wall]') eq '121',     'the oldest one again' );
ok( set_mode("$ARG group") eq 'false', "refused : '$ARG'" )
    for 'mpv[wall', 'mpv[]', '[wall]', 'mpv[a][b]';
ok( set_mode('mpv[wall] all') eq 'false', 'refused : unknown mode' );
ok( set_mode('') eq 'false',              'refused : no name' );

## groups : a list of the session itself, never mixed with subnames ##
sub groups {
    my ( $sid, $list ) = @ARG;
    return $code{'cube.cmd.session-groups'}
        ->( { 'session_id' => $sid, 'args' => $list } );
}

ok( groups( 121, '' )->{'mode'} eq 'false',      'in no group at first' );
ok( reached('mpv[.:decks:.]') eq '',             'an unknown one is nobody' );
ok( groups( 121, 'decks' )->{'data'} eq 'decks', 'one session joins' );
ok( reached('mpv[.:decks:.]') eq '121',          'a group of one' );
ok( groups( 124, 'film decks decks' )->{'data'} eq 'decks film',
    'another one joins two, named twice counts once'
);
ok( reached('mpv[.:decks:.]') eq '121 124', 'the group reaches both' );
ok( reached('mpv[.:film:.]') eq '124',      'the other one just its own' );
ok( reached('mpv[decks]') eq '',            'a group is no subname' );
ok( reached('mpv[.:single:.]') eq '',       'a subname is no group' );
ok( reached('mpv') eq '121',                'the bare name untouched' );
ok( reached('mpv[.:deck:.]') eq '',         'a part of a name is none' );

## a group called like the subname of another one gets nothing of it ##
groups( 124, 'single decks' );
ok( reached('mpv[single]') eq '123', 'a subname stays with its session' );
my $away = delete $data{'session'}{123};
delete $data{'user'}{'mpv'}{'session'}{123};
delete $data{'user'}{'mpv'}{'subname'}{'single'};
ok( reached('mpv[single]') eq '', '.. also while that one is away' );
$data{'session'}{123}                          = $away;
$data{'user'}{'mpv'}{'session'}{123}           = TRUE;
$data{'user'}{'mpv'}{'subname'}{'single'}{123} = TRUE;

groups( 1, 'decks' );
ok( reached('mpv[.:decks:.]') eq '121 124',
    'a member of another name stays out'
);
$data{'session'}{124}{'initialized'} = FALSE;
ok( reached('mpv[.:decks:.]') eq '121', 'one not ready is left out' );
$data{'session'}{124}{'initialized'} = TRUE;

## a group without members never starts an on-demand zenka ##
my $asked = 0;
$code{'base.zenki.ondemand_registered'} = sub { $asked++; return FALSE };
reached('mpv[.:nobody:.]');
ok( $asked == 0, 'an empty group starts nothing' );
reached('mpv[nobody]');
ok( $asked == 1, '.. a missing subname asks as before' );

delete $data{'session'}{121};
delete $data{'user'}{'mpv'}{'session'}{121};
ok( reached('mpv[.:decks:.]') eq '124', 'one that is gone is no member' );
ok( groups( 124, ':none:' )->{'mode'} eq 'true', 'leaving all groups' );
ok( reached('mpv[.:decks:.]') eq '',          'the group is gone with it' );
ok( reached('mpv[wall]') eq '122',            'the subname is as before' );
ok( groups( 124, $ARG )->{'mode'} eq 'false', "refused : '$ARG'" )
    for 'a.b', 'a[b]', ':x', '-x', 'a' x 18, join ' ', 'a' .. 'n';

## what may be a subname, and what the reader takes as a command path ##
ok( $ARG =~ m|^$re->{'subname'}$|, "a subname : '$ARG'" )
    for qw| audio-0 screen:0 cache-local a 7 childfilm.x a+b _x |;
ok( $ARG !~ m|^$re->{'subname'}$|, "no subname : '$ARG'" )
    for qw| .:film:. :.mux.: :film: ::film:: .film film. : . a(b a?b a^b |,
    'a[b';
ok( "$ARG.pos" =~ m|^$re->{'cmdrp'}$|, "read : '$ARG.pos'" )
    for qw| mpv mpv[wall] mpv[.:film:.] mpv[:.mux.:] 7517070
    host.mpv[.:film:.] mpv[.:a:.].b[.:c:.] |;
ok( "$ARG.pos" !~ m|^$re->{'cmdrp'}$|, "not read : '$ARG.pos'" )
    for qw| mpv:x mpv[:film:] mpv[::film::] mpv[.:film.:] mpv[.:a:b:.]
    .:film:. mpv[.::.] |;
ok( reached('mpv[:.decks.:]') eq '', 'the inward form reaches nobody' );

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,..,,,,,..,,.,.,.,,,,.,,.,.,,..,,..,,,,,,,,,..,,...,...,.,,,.,.,,..,.,.,,,.,
#6RZD7DKAKEY3PDVTAHRL4SPYVH7SFTPNWNEA2KWAYCX4V7MO52GFJ532P46CJO6CPFWRYYMN45DNO
#\\\|Q5LY2ICBM4AHCK3SBKGE6RJYPTBIWQQYHSKCQMBY7HBJJBTUW5I \ / AMOS7 \ YOURUM ::
#\[7]EBL5GPM7JZXJAIPJ75VU6OTHP4GWFJFQ4UPV3U5AV3A4PGC6RIAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
