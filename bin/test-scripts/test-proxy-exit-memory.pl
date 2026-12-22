#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## compile the real exit choice, verdict lookup, select wrapper,
## connect_or_use and site-yaml search page fetch. fake names, tempdir table,
## no zenka.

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

## ntime is a settable clock, 1 \ 4200 second per unit
my $clock = 70000000000000;
$code{'base.logs'}             = sub {return};
$code{'base.str.os_err'}       = sub { return $OS_ERROR };
$code{'base.ntime'}            = sub { return $clock };
$code{'protocol-7.route-send'} = sub {return};
$code{'base.cfg_bool'}         = sub { return 0 };
$code{'base.interval.next'}    = sub { return 1.5 };

## zenka dir stubs : one temp dir, atomic enough for the round trip
my $dir = tempdir( CLEANUP => 1 );
$code{'file.zenka_dir.write'} = $code{'base.file.zenka_dir.write'} = sub {
    my ( $rel, $sref ) = @ARG;
    open( my $o, '>:encoding(UTF-8)', "$dir/$rel" ) or return undef;
    print {$o} ${$sref};
    close $o;
    return 1;
};
$code{'file.zenka_dir.load'} = $code{'base.file.zenka_dir.load'} = sub {
    my ($rel) = @ARG;
    return undef if not -e "$dir/$rel";
    open( my $i, '<:encoding(UTF-8)', "$dir/$rel" ) or return undef;
    my $text = do { local $/; <$i> };
    return \$text;
};
my @timers;
$code{'event.add_timer'} = sub { push @timers, $ARG[0]; return $ARG[0] };

compile_module($ARG) for qw|
    base.net.site_group proxy.block.group proxy.block.read proxy.block.verdict
    proxy.exit.choose proxy.exit.memory.record proxy.exit.memory.order
    proxy.exit.memory.save proxy.exit.memory.load proxy.exit.memory.decay
    proxy.exit.memory.arm proxy.exit.memory.start proxy.end_code
    proxy.exit.memory.handler.decay proxy.exit.memory.handler.save
    proxy.log.visit |;

my $table = {};
$code{'proxy.block.read'} = sub { return $table };

sub put {
    my ( $group, $class, $verdict, $source ) = @ARG;
    push @{ $table->{$group}{$class} },
        {
        'verdict' => $verdict,
        'source'  => $source,
        'expires' => $clock + 100000
        };
}

$data{'transport'}{'exit_groups'} = {
    'site-a' => { 'example' => 'e1' },
    'site-b' => { 'example' => 'e2' },
    'site-c' => { 'example' => 'e3' },
};
my %class = ( 'e1' => 'c1', 'e2' => 'c2', 'e3' => 'c3' );
$code{'host-edit.record.read'}
    = sub { return { 'fields' => { 'range_class' => $class{ shift() } } } };

sub choose {
    return $code{'proxy.exit.choose'}
        ->( { 'request' => { 'domain' => shift }, 'transport' => {} } );
}
sub rec { $code{'proxy.exit.memory.record'}->(@ARG) }
my $G   = 'site-a.example';
my $min = 60 * 4200;

say 'no history : the marked exit, as before';
ok( choose($G)->{'exit'} eq 'e1', 'marked exit without memory' );

say 'ratio order';
rec( $G, 'e2', 0 ) for 1 .. 3;
rec( $G, 'e3', 1 ) for 1 .. 2;
rec( $G, 'e1', 0 ) for 1 .. 4;
$clock += 600 * $min;    ## successes are old : no recent lead
my @o = $code{'proxy.exit.memory.order'}->( $G, 'e1', qw| e1 e2 e3 | );
ok( "@o" eq 'e3 e2 e1', "ratio order e3 e2 e1 [ got @o ]" );
my $p = choose($G);
ok( $p->{'exit'} eq 'e3' && $p->{'domain'} eq 'site-c.example',
    'choose follows the ratio, domain leads to the exit'
);

say 'recent success first';
rec( $G, 'e2', 1 )
    ;    ## now, e2 has 1 ok 3 fail : ratio low, but the latest success
@o = $code{'proxy.exit.memory.order'}->( $G, 'e1', qw| e1 e2 e3 | );
ok( $o[0] eq 'e2', 'the last successful exit leads while recent' );
$clock += 14 * $min;    ## past the 13 minute span
@o = $code{'proxy.exit.memory.order'}->( $G, 'e1', qw| e1 e2 e3 | );
ok( $o[0] eq 'e3', 'past the span the ratio decides again' );
$data{'proxy'}{'cfg'}{'exit_memory'}{'recent_minutes'} = 30;
@o = $code{'proxy.exit.memory.order'}->( $G, 'e1', qw| e1 e2 e3 | );
ok( $o[0] eq 'e2', 'the span is configurable' );
delete $data{'proxy'}{'cfg'}{'exit_memory'};

say 'tie goes to the marked exit';
@o = $code{'proxy.exit.memory.order'}
    ->( 'site-z.example', 'e2', qw| e2 e1 e3 | );
ok( "@o" eq 'e2 e1 e3', "no memory : marked, then by name [ @o ]" );
%{ $data{'proxy'}{'exit_memory'} } = ();
rec( $G, 'e1', 1 );
rec( $G, 'e1', 0 );
rec( $G, 'e2', 1 );
rec( $G, 'e2', 0 );
$clock += 600 * $min;
@o = $code{'proxy.exit.memory.order'}->( $G, 'e2', qw| e1 e2 e3 | );
ok( "@o" eq 'e2 e1 e3', "equal ratios, marked e2 first [ @o ]" );
@o = $code{'proxy.exit.memory.order'}->( $G, 'e1', qw| e1 e2 e3 | );
ok( "@o" eq 'e1 e2 e3', 'equal ratios, marked e1 first' );

say 'verdict still overrides';
%{ $data{'proxy'}{'exit_memory'} } = ();
rec( $G, 'e2', 1 ) for 1 .. 5;
ok( choose($G)->{'exit'} eq 'e2', 'the remembered exit is chosen' );
put( $G, 'c2', 'blocked', 'learned' );
ok( choose($G)->{'exit'} eq 'e1',
    'a hard verdict skips the remembered exit' );
$table = {};
put( $G, 'c2', 'suspect', 'learned' );
ok( choose($G)->{'exit'} eq 'e1', 'a suspect remembered exit goes last' );
put( $G, 'c1', 'blocked', 'owner' );
put( $G, 'c3', 'blocked', 'owner' );
ok( choose($G)->{'exit'} eq 'e2',
    'a suspect exit alone is used, never refused' );
$table = {};

say 'decay and prune';
my $mem = $data{'proxy'}{'exit_memory'} = {};
$clock += 600 * $min;
rec( $G, 'e1', 1 ) for 1 .. 8;
rec( $G, 'e1', 0 ) for 1 .. 4;
rec( 'old.example', 'e1', 1 );
$mem->{'old.example'}{'e1'}{'seen'} = $clock - 30000 * $min;
my $dropped = $code{'proxy.exit.memory.decay'}->();
ok( $mem->{$G}{'e1'}{'ok'} == 4 && $mem->{$G}{'e1'}{'fail'} == 2,
    'counts halve' );
ok( !exists $mem->{'old.example'} && $dropped == 1,
    'a group not seen for long is pruned'
);
$code{'proxy.exit.memory.decay'}->() for 1 .. 6;
ok( !exists $mem->{$G}, 'faded counts are dropped' );
$data{'proxy'}{'cfg'}{'exit_memory'}{'max_groups'} = 3;
rec( "g$ARG.example", 'e1', 1 ), $clock += $min for 1 .. 6;
$code{'proxy.exit.memory.decay'}->();
ok( keys %{ $data{'proxy'}{'exit_memory'} } == 3, 'bounded to max_groups' );
ok( exists $data{'proxy'}{'exit_memory'}{'g6.example'}
        && !exists $data{'proxy'}{'exit_memory'}{'g1.example'},
    'the longest unseen go first'
);
delete $data{'proxy'}{'cfg'}{'exit_memory'};

say 'persistence round trip';
$data{'proxy'}{'exit_memory'} = {};
rec( $G, 'e1', 1 );
rec( $G, 'e1', 1 );
rec( $G, 'e2', 0 );
$data{'proxy'}{'exit_memory'}{$G}{'e1'}{'ok'} = 1.5;
my $before = { %{ $data{'proxy'}{'exit_memory'}{$G}{'e1'} } };
ok( $code{'proxy.exit.memory.save'}->(),  'saved' );
ok( !$data{'proxy'}{'exit_memory_dirty'}, 'dirty flag cleared' );
my $mtime = ( stat "$dir/exit-memory" )[9];
$data{'proxy'}{'exit_memory'} = {};
$code{'proxy.exit.memory.load'}->();
my $got = $data{'proxy'}{'exit_memory'}{$G};
ok( $got->{'e1'}{'ok'} == 1.5
        && $got->{'e1'}{'last_ok'} == $before->{'last_ok'}
        && $got->{'e2'}{'fail'} == 1
        && !exists $got->{'e2'}{'last_ok'},
    'loaded the same'
);
ok( !$data{'proxy'}{'exit_memory_dirty'}, 'a fresh load is not dirty' );
open( my $fh, '<', "$dir/exit-memory" );
my $raw = do { local $/; <$fh> };
ok( $raw =~ m|memory\.0\.group\s+= site-a\.example| && $raw !~ m|[{}]|,
    'native lines, no json' );
unlink "$dir/exit-memory";
$code{'proxy.exit.memory.load'}->();
ok( !%{ $data{'proxy'}{'exit_memory'} }, 'no file : empty memory' );
open( $fh, '>', "$dir/exit-memory" );
print {$fh} "memory.0.group = x\nmemory.0.exit = e1\nmemory.0.ok = "
    . "abc\nmemory.0.fail = 0\nmemory.0.last_ok = "
    . "0\nmemory.0.seen = 1\n";
close $fh;
$code{'proxy.exit.memory.load'}->();
ok( !%{ $data{'proxy'}{'exit_memory'} }, 'an invalid record is ignored' );

say 'saved only when changed, and at end_code';
$data{'proxy'}{'exit_memory'}       = {};
$data{'proxy'}{'exit_memory_dirty'} = 0;
unlink "$dir/exit-memory";
$code{'proxy.exit.memory.save'}->();
ok( !-e "$dir/exit-memory", 'clean memory is not written' );
rec( $G, 'e1', 1 );
$data{'system'}{'zenka'}{'name'} = 'proxy';
$code{'proxy.end_code'}->();
ok( -e "$dir/exit-memory", 'end_code saves a changed memory' );

say 'timers use the interval rhythm';
@timers = ();
$code{'proxy.exit.memory.start'}->();
ok( @timers == 2
        && ( grep { $_->{'handler'} eq 'proxy.exit.memory.handler.decay' }
        @timers ),
    'decay and save timers armed'
);
my $before_n = @timers;
$code{'proxy.exit.memory.handler.save'}->(undef);
ok( @timers == $before_n + 1, 'the save handler re-arms itself' );

say 'visit log feeds the memory';
$data{'proxy'}{'exit_memory'} = {};
$code{'base.file.slurp'}      = sub { return \'' };
$code{'format.yaml.load_str'} = sub { return {} };
$code{'file.zenka_dir.write'} = sub { return 1 };
$data{'system'}{'root_path'}  = $dir;
no warnings 'once';
local *YAML::XS::Dump = sub { return '' };

sub visit {
    my ( $domain, $exit, $connect, $blocked ) = @ARG;
    $code{'proxy.log.visit'}->(
        {   'request'   => { 'domain'  => $domain },
            'session'   => { 'ntime'   => $clock },
            'transport' => { 'exit'    => $exit, 'blocked' => $blocked },
            'outcome'   => { 'connect' => $connect }
        },
        't'
    );
}
visit( 'www.site-a.example', 'e2',  'connected' );
visit( 'www.site-a.example', 'e2',  'connect-refused' );
visit( 'www.site-a.example', 'e2',  'connect-timeout' );
visit( 'www.site-a.example', 'e2',  'via-site-yaml' );
visit( 'www.site-a.example', 'e2',  'resolve-failed' );
visit( 'www.site-a.example', 'e2',  'none' );
visit( 'www.site-a.example', undef, 'connected' );
visit( 'www.site-a.example', undef, 'blocked-by-verdict', 'blocked' );
visit( 'other.example',      'e2',  'connected' );
my $s = $data{'proxy'}{'exit_memory'}{'site-a.example'}{'e2'};
ok( $s && $s->{'ok'} == 2 && $s->{'fail'} == 2,
    'connected \ answered = success, refused '
        . '\ timeout = failure, rest not counted'
);
ok( keys %{ $data{'proxy'}{'exit_memory'} } == 1,
    'an unmarked site is not remembered'
);

say "\n$pass_count ok, $fail_count failed";
exit( $fail_count ? 1 : 0 );

#,,..,...,,,,,,,.,...,,,,,,.,,...,...,,,,,,.,,..,,...,.,.,..,,,.,,,.,,,..,,,,,
#HXQZLPOPSRHRYDS2G2GVELBJW67F2SGPYERNPXOLUCHKFROOELFRUJCUHZMA76D5IWCLZAXIB5F6I
#\\\|TL6RV33H7GX5HZQSQ43I5XZREFMWDCYIQ2E53PXY33ZQCBLZRF6 \ / AMOS7 \ YOURUM ::
#\[7]TGTYCTSHASF67XX3XVXM6ZONLF645MELO6AS5QMOS37LF7LOXODQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
