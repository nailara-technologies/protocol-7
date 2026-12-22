#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## compile the real mark command, block table reader and site-yaml backoff.
## all names are fake and the table lives in a tempdir. no zenka runs.

use File::Spec;
use File::Temp qw| tempdir |;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;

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

$code{'base.logs'}       = sub {return};
$code{'base.str.os_err'} = sub { return $OS_ERROR };
$code{'base.ntime'}      = sub { return 70000000000000 };

## the interval helper : a real growing delay per state, no jitter
$code{'base.interval.next'} = sub {
    my $arg   = shift;
    my $state = $arg->{'state'};
    if ( $arg->{'reset'} ) { %{$state} = (); return 1.5 }
    $state->{'current'}
        = defined $state->{'current'}
        ? $state->{'current'} * 1.75
        : 1.5;
    return $state->{'current'};
};

$code{'protocol-7.route-send'} = sub {return};

compile_module('base.net.site_group');
compile_module('proxy.block.group');
compile_module('proxy.block.write');
compile_module('proxy.block.read');
compile_module('proxy.block.verdict');
compile_module( 'proxy.cmd.mark', 'my $call = shift;' );
compile_module('site-yaml.fetch.backoff');

my $dir  = tempdir( CLEANUP => 1 );
my $path = File::Spec->catfile( $dir, 'block-table' );
$data{'proxy'}{'cfg'}{'block_table'} = $path;

say 'mark command';
my $reply
    = $code{'proxy.cmd.mark'}->( { 'args' => 'site-a class-1 blocked' } );
ok( $reply->{'mode'} eq 'true', 'a mark on an absent table succeeds' );
my $entry = $code{'proxy.block.verdict'}->( 'site-a', 'class-1' );
ok( ref $entry eq 'HASH' && $entry->{'verdict'} eq 'blocked',
    'the verdict reads back blocked' );
ok( $entry->{'source'} eq 'owner' && $entry->{'expires'} eq '0',
    'an owner mark never expires' );

$code{'proxy.cmd.mark'}->( { 'args' => 'site-a class-2 allowed' } );
$code{'proxy.cmd.mark'}->( { 'args' => 'site-a class-1 allowed' } );
$entry = $code{'proxy.block.verdict'}->( 'site-a', 'class-1' );
ok( $entry->{'verdict'} eq 'allowed', 'a second mark replaces the first' );
ok( scalar @{ $code{'proxy.block.read'}->()->{'site-a'}{'class-1'} } == 1,
    'one owner record per pair' );
ok( $code{'proxy.block.verdict'}->( 'site-a', 'class-2' )->{'verdict'} eq
        'allowed',
    'another class of the group is kept'
);

open( my $seed_fh, '>>', $path ) or die $OS_ERROR;
print {$seed_fh} <<'SEED';
block.9.group = video-b
block.9.class = class-3
block.9.verdict = suspect
block.9.source = learned
block.9.expires = 80000000000000
SEED
close($seed_fh);
$code{'proxy.cmd.mark'}->( { 'args' => 'site-a class-3 blocked' } );
ok( ref $code{'proxy.block.verdict'}->( 'video-b', 'class-3' ) eq 'HASH',
    'a learned record of another group survives a mark' );

foreach my $bad (
    '',
    'site-a class-1',
    'site-a class-1 maybe',
    'a b c d',
    'bad!group class-1 blocked'
) {
    my $r = $code{'proxy.cmd.mark'}->( { 'args' => $bad } );
    ok( $r->{'mode'} eq 'false' && $r->{'data'} =~ m|usage|,
        "refused : '$bad'" );
}
ok( !-e "$path.new",           'no temporary file is left behind' );
ok( $reply->{'data'} !~ m|; |, 'no semicolon separators in the reply' );

say 'per group backoff';
$data{'site-yaml'}{'fetch_delay'} = 1.5;
my $base = $data{'site-yaml'}{'fetch_delay'};
my $other_before
    = $code{'site-yaml.fetch.backoff'}
    ->( 'success', 'https://b.example.org/x' );
my $refused;
$refused
    = $code{'site-yaml.fetch.backoff'}
    ->( 'error', 'https://a.example.net/job/1' )
    for 1 .. 3;
my $other_after
    = $code{'site-yaml.fetch.backoff'}
    ->( 'success', 'https://b.example.org/y' );

ok( $refused > $base, 'the refused group delay grows' );
ok( $other_after == $other_before,
    'the other group delay is unchanged by the refusals' );
ok( $data{'site-yaml'}{'fetch_delay'} == $base,
    'the shared delay is untouched by grouped calls'
);
ok( $data{'site-yaml'}{'fetch_group'}{'a.example.net'}{'errors'} == 3
        && $data{'site-yaml'}{'fetch_group'}{'b.example.org'}{'errors'} == 0,
    'errors are counted per group'
);

my $www = $code{'site-yaml.fetch.backoff'}
    ->( 'error', 'https://WWW.a.example.net:8443/p?q=1' );
ok( exists $data{'site-yaml'}{'fetch_group'}{'a.example.net'}
        && keys %{ $data{'site-yaml'}{'fetch_group'} } == 2,
    'host case, www and port fold into one group'
);
my $shared = $code{'site-yaml.fetch.backoff'}->('error');
ok( $shared > $base && $data{'site-yaml'}{'fetch_errors'} == 1,
    'a call without a group still moves the shared delay'
);

say '';
say "passed $pass_count, failed $fail_count";
exit( $fail_count ? 1 : 0 );

#,,..,.,,,,..,,..,..,,...,,,,,..,,...,,.,,...,..,,...,.,.,,,,,.,.,.,.,,,.,...,
#E7WLKPTFQWOEXPZNA3XVF5KARQ2A23HUVRONTDJW6HJP46JBNEPR2RRG37AWJEPK6MGMRUJHDOVYI
#\\\|67V7SBHJAXD72C7FA6NU7DO653EMDTUEPVGMMWVHBDVAD3HN5UZ \ / AMOS7 \ YOURUM ::
#\[7]GLYLQSO34P6BDAQO7HAQUK3RVECJBMPL3RMBQ6K4TRBYQZF4D4CI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
