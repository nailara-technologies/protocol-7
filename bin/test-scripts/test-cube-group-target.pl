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
    [ 1,  'caller' ],
    [ 21, 'mpv', 'wall' ],
    [ 22, 'mpv', 'wall' ],
    [ 23, 'mpv', 'single' ],
    [ 24, 'mpv' ]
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
my $name = qr{[A-Za-z][\w-]*};
$data{'regex'}{'base'} = {
    'sid_str'      => qr{\d+},
    'usr_str'      => $name,
    'usr_subn_str' => qr{$name\[[\w-]+\]},
    'cmd_str'      => qr{[\w-]+},
    'sid'          => qr{^\d+$},
    'subname'      => qr{[\w-]+},
};

## the sessions a command arrives at ##
sub reached {
    my ($target) = @ARG;
    my $output = '';
    $data{'session'}{$ARG}{'buffer'}{'output'} = '' for 21 .. 24;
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
    } 21 .. 24;
}

sub set_mode {
    return $code{'cube.cmd.set-routing-mode'}->( { 'args' => $ARG[0] } )
        ->{'mode'};
}

ok( reached('mpv[wall]') eq '21', 'no mode declared : the oldest one only' );
ok( set_mode('mpv group') eq 'true',       'mode for the bare name' );
ok( reached('mpv') eq '21 22 23 24',       'bare name reaches them all' );
ok( reached('mpv[wall]') eq '21',          '.. and widens no subname' );
ok( set_mode('mpv') eq 'true',             'bare name reset' );
ok( set_mode('mpv[wall] group') eq 'true', 'mode for one subname' );
ok( reached('mpv[wall]') eq '21 22',       'the group reaches its two' );
ok( reached('mpv[single]') eq '23',        'another subname is untouched' );
ok( reached('mpv') eq '21',                'the bare name is untouched' );
ok( reached('22') eq '22',                 'a session id stays one' );
ok( set_mode('mpv[wall] newest-first') eq 'true', 'other modes as well' );
ok( reached('mpv[wall]') eq '22',      'newest one of the subname' );
ok( set_mode('mpv[wall]') eq 'true',   'mode of the subname reset' );
ok( reached('mpv[wall]') eq '21',      'the oldest one again' );
ok( set_mode("$ARG group") eq 'false', "refused : '$ARG'" )
    for 'mpv[wall', 'mpv[]', '[wall]', 'mpv[a][b]';
ok( set_mode('mpv[wall] all') eq 'false', 'refused : unknown mode' );
ok( set_mode('') eq 'false',              'refused : no name' );

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,,.,...,.,,,.,.,,,,,.,.,.,.,...,..,,,..,..,,..,,...,..,,..,,.,.,..,,,,,,,..,
#G4XAFYBMZ24DQSP3AHP4CMQZDH23747LIPNZS3Y7NI6IRUE7LZGDMXTI33DSBMOCEXTZJQG6X3KCY
#\\\|AB4SIUTQCSCN2HWFRPKQJPT43GSVOZNO3CFTSVHZGF3DOAQEC4Y \ / AMOS7 \ YOURUM ::
#\[7]HURTF5NCU5ROZ7TITIAOH7TVSF3GD6PKNZIO2GYPPTE2PHL7AKCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
