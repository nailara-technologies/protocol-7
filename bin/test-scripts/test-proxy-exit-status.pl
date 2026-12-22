#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;

## proxy.cmd.exit-status  compiles the real proxy.cmd.exit-status and    ##
## transport.profile.match and drives them with a fake exit group table, ##
## fake profiles [ names in a tempdir, bodies from a stub profile.load ] ##
## and a fake registry. the connect handle holds a socketpair end, so no ##
## network is used. no zenka started, restarted or reloaded.             ##

use File::Spec;
use File::Temp qw| tempdir |;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;
use Socket     qw| AF_UNIX SOCK_STREAM PF_UNSPEC |;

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

## stubs ##
$code{'base.logs'} = sub {return};
$code{'base.log'}  = sub {return};

my $dir     = tempdir( CLEANUP => 1 );
my %profile = (
    'default' => { 'transports' => [ { 'type' => 'direct-tcp' } ] },
    'exit-a'  => {
        'transports' => [
            {   'type'     => 'quic-hysteria',
                'endpoint' => 'exit-a',
            },
            { 'type' => 'direct-tcp', 'endpoint' => 'other' },
        ],
    },
);
for my $name ( keys %profile ) {
    open my $fh, '>', "$dir/$name.yaml" or die $OS_ERROR;
    close $fh;
}
$code{'transport.profile.dirs'} = sub { return ($dir) };
$code{'transport.profile.load'} = sub { return $profile{ $ARG[0] } };

compile_module('transport.profile.match');
compile_module( 'proxy.cmd.exit-status', 'my $call = shift;' );

sub run_cmd {
    my ($args) = @ARG;
    return $code{'proxy.cmd.exit-status'}->( { 'args' => $args } );
}

## the fake exit group table : nested in label order ##
## [ example.net is marked ]                         ##
$data{'transport'}{'exit_groups'} = { 'example' => { 'net' => 'exit-a' } };
$data{'transport'}{'registry'}    = {};

say 'usage';
{
    my $res = run_cmd('');
    ok( $res->{'mode'} eq 'false' && $res->{'data'} =~ m|usage|,
        'no domain -> false with usage' );
}

say 'unmarked domain';
{
    my $res = run_cmd('plain.example.org');
    ok( $res->{'mode'} eq 'size', 'unmarked -> size reply' );
    ok( $res->{'data'} =~ m|marked exit : none|, 'no marked exit' );
    ok( $res->{'data'} =~ m|site group : none|,  'no site group' );
    ok( $res->{'data'} =~ m|goes direct|,        'route says direct' );
}

say 'marked group, no registry state yet';
{
    my $res = run_cmd('www.example.net');
    my $d   = $res->{'data'};
    ok( $d =~ m|site group : example\.net|, 'group is the marked suffix' );
    ok( $d =~ m|marked exit : exit-a|,      'marked exit shown' );
    ok( $d =~ m|profile : exit-a|,          'profile chosen' );
    ok( $d =~ m|type quic-hysteria endpoint exit-a|, 'profile entry shown' );
    ok( $d !~ m|endpoint other|,   'other entries not shown' );
    ok( $d =~ m|not demoted|,      'not demoted' );
    ok( $d =~ m|no data yet|,      'no quality yet' );
    ok( $d =~ m|none since start|, 'no connect yet' );
}

say 'marked group, active socket in the registry';
socketpair( my $a, my $b, AF_UNIX, SOCK_STREAM, PF_UNSPEC ) or die $OS_ERROR;
my $dest = 'www.example.net';
$data{'transport'}{'registry'} = {
    'active' => {
        $dest => {
            'exit-a' => {
                'type'    => 'quic-hysteria',
                'handle'  => { 'type' => 'quic-hysteria', 'socket' => $a },
                'started' => 'T1',
            },
        },
    },
    'quality' => {
        'exit-a' => {
            'quic-hysteria' => {
                $dest => {
                    'loss_rate'            => 0.1,
                    'rtt_ms'               => 40,
                    'consecutive_failures' => 0,
                },
            },
        },
    },
};
{
    my $d = run_cmd($dest)->{'data'};
    ok( $d =~ m|last connect : quic-hysteria started T1|,
        'last connect shown' );
    ok( $d =~ m|socket open, connect_or_use would use it|,
        'open socket reported' );
    ok( $d =~ m|loss 0\.1 rtt 40 ms|, 'quality shown' );
    ok( $d !~ m|; |, 'no semicolon separators in the reply' );
}

say 'marked group, handle without socket and a demotion';
$data{'transport'}{'registry'}{'active'}{$dest}{'exit-a'}{'handle'}
    = { 'type' => 'quic-hysteria', 'proxy_url' => 'x' };
$data{'transport'}{'registry'}{'demoted'}{$dest}{'exit-a'}{'quic-hysteria'}
    = 'T2';
{
    my $d = run_cmd($dest)->{'data'};
    ok( $d =~ m|no socket, connect_or_use falls back to direct|,
        'handle without socket named as the gap' );
    ok( $d =~ m|demoted since T2|, 'demotion shown' );
}

say 'closed socket';
$data{'transport'}{'registry'}{'active'}{$dest}{'exit-a'}{'handle'}
    = { 'type' => 'quic-hysteria', 'socket' => $b };
close $b;
{
    my $d = run_cmd($dest)->{'data'};
    ok( $d =~ m|socket closed|, 'closed socket reported' );
}

say 'marked exit without a profile entry';
$data{'transport'}{'exit_groups'}{'lost'} = { 'org' => 'exit-z' };
{
    my $d = run_cmd('lost.org')->{'data'};
    ok( $d =~ m|site group : lost\.org| && $d =~ m|exit-z has no entry|,
        'missing entry named' );
}

say '';
say "passed $pass_count, failed $fail_count";
exit( $fail_count ? 1 : 0 );

#,,.,,,..,.,.,,,,,.,,,,,,,,,,,.,,,...,,,.,,.,,..,,...,...,..,,,,,,,,,,,,.,.,,,
#KD7GUORX5GT5YKTL66KSL7DQAVGDBHTAVC2BFELMKLD7UHRARL5JIMEJT7OEPXTMA7YN4O554QSZ4
#\\\|5BL4MUAB3JN2YAHJDWQLUZ2EY6AAUXSOSGP5XYK5IUGCJ5YIDVE \ / AMOS7 \ YOURUM ::
#\[7]TZPGLAIW3E2N7CQH2RSNNMODQKI3UBT6HH6FBNL3QLVRDPWCC2BA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
