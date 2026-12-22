#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## compile the real learn \ mark commands, block table, normalizer and
## site-yaml backoff \ fetch.state. fake names, tempdir table, no zenka.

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
compile_module( 'proxy.cmd.mark',  'my $call = shift;' );
compile_module( 'proxy.cmd.learn', 'my $call = shift;' );
compile_module('site-yaml.fetch.backoff');
compile_module('site-yaml.fetch.state');

## the real interval helper and rhythm, proxy zenka.v7 values, no jitter
$code{'base.log'} = sub {return};
compile_module('base.interval.next');
compile_module('base.interval.rhythm.non-linear');
$data{'base'}{'interval'}{'cfg'}{'type'}{'proxy-suspect'}
    = { 'start' => 780, 'factor' => 1.5, 'cap' => 11700, 'cap_jitter' => 0 };
$data{'base'}{'interval'}{'cfg'}{'type'}{'site-yaml-fetch'}
    = { 'start' => 1.5, 'factor' => 1.75, 'cap' => 10, 'cap_jitter' => 0 };
compile_module('base.format.inline-nested.encode');
compile_module('base.format.inline-nested.decode');
$code{'format.inline-nested.encode'}
    = $code{ 'base.format.inli' . 'ne-nested.encode' };
$code{'format.inline-nested.decode'}
    = $code{ 'base.format.inli' . 'ne-nested.decode' };

my @sent;
$code{'protocol-7.route-send'} = sub {
    my $m = shift;
    push @sent, join ' ', $m->{'command'}, $m->{'call_args'}{'args'} // '-';
};

my $dir  = tempdir( CLEANUP => 1 );
my $path = File::Spec->catfile( $dir, 'block-table' );
$data{'proxy'}{'cfg'}{'block_table'} = $path;
my $now = $code{'base.ntime'}->();

sub learn { $code{'proxy.cmd.learn'}->( { 'args' => shift } ) }

say 'normalizer';
my $n = $code{'base.net.site_group'};
ok( $n->('https://user@WWW.Site-A.example:8443/p?q#f') eq 'site-a.example',
    'url, userinfo, www, case and port fold to the host' );
ok( $n->('site-a.example.') eq 'site-a.example',     'trailing dot folds' );
ok( !defined $n->('bad!group') && !defined $n->(''), 'junk gives undef' );
my ($pg) = $code{'proxy.block.group'}->('https://www.Site-A.example/x');
ok( $pg eq $n->('site-a.example'), 'proxy group equals the shared key' );
$data{'transport'}{'exit_groups'}
    = { 'site-b' => { 'example' => 'exit-1' } };
my ( $sg, $exit ) = $code{'proxy.block.group'}->('cdn.site-b.example');
ok( $sg eq 'site-b.example' && $exit eq 'exit-1',
    'a marked suffix group wins over the bare host'
);
delete $data{'transport'};

say 'refusal -> suspect';
my $r = learn('https://site-a.example/job/1 refused http-403 class=c1');
ok( $r->{'mode'} eq 'true', 'a refusal is accepted' );
my $v = $code{'proxy.block.verdict'}->( 'site-a.example', 'c1' );
ok( ref $v eq 'HASH'
        && $v->{'verdict'} eq 'suspect'
        && $v->{'source'} eq 'learned',
    'a learned suspect record is written'
);
ok( $v->{'soft'}, 'suspect comes back as a soft verdict' );
my $first = $v->{'expires'};
ok( abs( $first - ( $now + 780 * 4200 ) ) < 4200 * 13,
    'the first expiry is about 13 minutes ahead'
);

learn('site-a.example refused http-429 class=c1');
$v = $code{'proxy.block.verdict'}->( 'site-a.example', 'c1' );
ok( $v->{'expires'} > $first, 'a repeated refusal widens the expiry' );
ok( scalar @{ $code{'proxy.block.read'}->()->{'site-a.example'}{'c1'} } == 1,
    'one learned suspect record per pair'
);

## a restart forgets the rhythm state : the next refusal still widens
delete $data{'proxy'}{'learn_state'};
my $before = $v->{'expires'};
learn('site-a.example refused http-403 class=c1');
$v = $code{'proxy.block.verdict'}->( 'site-a.example', 'c1' );
ok( $v->{'expires'} >= $before, 'after lost state the expiry never shrinks' );

say 'success clears';
$r = learn('site-a.example ok class=c1');
ok( $r->{'mode'} eq 'true' && $r->{'data'} =~ m|cleared|, 'ok clears' );
ok( !defined $code{'proxy.block.verdict'}->( 'site-a.example', 'c1' ),
    'no verdict after the success' );
ok( !exists $data{'proxy'}{'learn_state'}{'site-a.example'},
    'the widening state is dropped' );
$r = learn('site-a.example ok class=c1');
ok( $r->{'data'} =~ m|nothing learned|, 'a second ok writes nothing' );

say 'owner mark wins';
$code{'proxy.cmd.mark'}->( { 'args' => 'WWW.site-c.example c2 allowed' } );
$r = learn('https://site-c.example/ refused http-403 class=c2');
ok( $r->{'data'} =~ m|owner mark kept|,
    'a refusal never overrides an owner mark'
);
$v = $code{'proxy.block.verdict'}->( 'site-c.example', 'c2' );
ok( $v->{'source'} eq 'owner' && $v->{'verdict'} eq 'allowed',
    'the owner verdict stands' );
ok( !grep( { $_->{'source'} eq 'learned' }
        @{ $code{'proxy.block.read'}->()->{'site-c.example'}{'c2'} } ),
    'no learned record beside the owner mark'
);

say 'expired and hard verdicts';
open( my $seed_fh, '>>', $path ) or die $OS_ERROR;
print {$seed_fh} <<"SEED";
block.90.group = site-d.example
block.90.class = c3
block.90.verdict = suspect
block.90.source = learned
block.90.expires = 69000000000000
block.91.group = site-e.example
block.91.class = c3
block.91.verdict = suspect
block.91.source = learned
block.91.expires = 90000000000000
block.92.group = site-e.example
block.92.class = c3
block.92.verdict = blocked
block.92.source = learned
block.92.expires = 80000000000000
SEED
close($seed_fh);
ok( !defined $code{'proxy.block.verdict'}->( 'site-d.example', 'c3' ),
    'an expired suspect is no verdict' );
$v = $code{'proxy.block.verdict'}->( 'site-e.example', 'c3' );
ok( $v->{'verdict'} eq 'blocked' && !$v->{'soft'},
    'a hard learned verdict outranks a longer suspect'
);

say 'default class and usage';
learn('site-f.example refused');
ok( ref $code{'proxy.block.verdict'}->( 'site-f.example', 'direct' ) eq
        'HASH',
    'no exit and no class : class direct'
);
foreach my $bad (
    '',
    'site-a.example',
    'site-a.example maybe',
    'bad!g refused',
    'site-a.example refused a/b'
) {
    ok( learn($bad)->{'mode'} eq 'false', "refused : '$bad'" );
}
ok( !-e "$path.new", 'no temporary file is left behind' );

say 'site-yaml side';
@sent = ();
$code{'site-yaml.fetch.backoff'}
    ->( 'error', 'https://www.Site-G.exa' . 'mple:443/j', 'http-403' );
ok( @sent == 1 && $sent[0] eq 'proxy.learn site-g.example refused http-403',
    'a refusal routes proxy.learn with the shared key' );
$code{'site-yaml.fetch.backoff'}->( 'success', 'https://site-g.example/j' );
ok( @sent == 2 && $sent[1] eq 'proxy.learn site-g.example ok',
    'the first success after it sends ok' );
$code{'site-yaml.fetch.backoff'}->( 'success', 'https://site-g.example/j' );
ok( @sent == 2, 'later successes send nothing' );
say 'only a real answer clears';
$code{'site-yaml.fetch.backoff'}
    ->( 'error', 'https://site-k.example/j', 'http-403' );
@sent = ();
$code{'site-yaml.fetch.backoff'}
    ->( 'success', 'https://site-k.example/j', $_ )
    for qw| http-0 http-503 http-599 |;
ok( !@sent && $data{'site-yaml'}{'fetch_group'}{'site-k.example'}{'learned'},
    'liveness 0 \ 5xx successes send nothing and keep the flag'
);
$code{'site-yaml.fetch.backoff'}
    ->( 'success', 'https://site-k.example/j', 'http-404' );
ok( @sent == 1 && $sent[0] eq 'proxy.learn site-k.example ok',
    'a 404 answer clears' );

$data{'site-yaml'}{'proxy_learn'} = 'no';
@sent = ();
$code{'site-yaml.fetch.backoff'}->( 'error', 'https://site-g.example/j' );
ok( !@sent, 'proxy_learn = no keeps it local' );
delete $data{'site-yaml'}{'proxy_learn'};

say 'state round trip';
require YAML::XS;
my %store;
$code{'file.zenka_dir.write'} = sub { $store{ $_[0] } = ${ $_[1] }; 1 };
$code{'file.zenka_dir.load'}  = sub {
    exists $store{ $_[0] } ? \$store{ $_[0] } : undef;
};
$code{'format.yaml.load_str'} = sub {
    my $v = eval { YAML::XS::Load( $_[0] ) };
    return ( $v, $EVAL_ERROR || undef );
};
$code{'site-yaml.fetch.backoff'}
    ->( 'error', 'https://site-h.example/1', 'http-429' );
my $saved = { %{ $data{'site-yaml'}{'fetch_group'}{'site-h.example'} } };
ok( $code{'site-yaml.fetch.state'}->('save') == TRUE, 'state saved' );
ok( defined $store{'fetch-groups'}
        && $store{'fetch-groups'} =~ m|group\.0\.name\s+:\s+site-|
        && $store{'fetch-groups'} !~ m|^\s*[\{\[]|,
    'groups go to the native inline-nested file'
);
ok( $store{'fetch-state.yaml'} !~ m|groups|, 'the queue file has no groups' );
$data{'site-yaml'}{'fetch_group'} = {};
ok( $code{'site-yaml.fetch.state'}->('load') == TRUE, 'state loaded' );
ok( keys %{ $data{'site-yaml'}{'fetch_group'} } >= 3,
    'every group came back' );
my $back = $data{'site-yaml'}{'fetch_group'}{'site-h.example'};
ok( ref $back eq 'HASH'
        && $back->{'delay'} == $saved->{'delay'}
        && $back->{'errors'} == $saved->{'errors'}
        && $back->{'learned'}
        && $back->{'interval'}{'current'} == $saved->{'interval'}{'current'},
    'per group delay, counters, learned flag and rhythm survive'
);
@sent = ();
$code{'site-yaml.fetch.backoff'}->( 'success', 'https://site-h.example/2' );
ok( @sent == 1 && $sent[0] =~ m|ok\z|,
    'after a load the clearing ok still goes out' );

delete $store{'fetch-groups'};
$code{'site-yaml.fetch.state'}->('load_groups');
ok( ref $data{'site-yaml'}{'fetch_group'} eq 'HASH'
        && !%{ $data{'site-yaml'}{'fetch_group'} },
    'a missing groups file loads as no groups'
);

say '';
say "passed $pass_count, failed $fail_count";
exit( $fail_count ? 1 : 0 );

#,,..,,.,,.,.,,,,,.,.,.,,,,,.,..,,,.,,.,.,,,.,..,,...,...,..,,,,,,,,,,.,,,,,,,
#NMCCXWUI4OE76NADZ6PNYCZQBYEQXKTHLP37JAJQ7PPPS2DVVH2K5VMVCFN2GSX4ZVP5INIUANNAA
#\\\|LWOHEVVB6I6Z7PPP2XWA2I27OAEQ775QTXWX7AGB5J5TXHPAC2P \ / AMOS7 \ YOURUM ::
#\[7]CYKQJSFQJ5QZLVYHAFP3LDUBSQDCINPO2EXHLIJSJQXB3QBK6WAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
