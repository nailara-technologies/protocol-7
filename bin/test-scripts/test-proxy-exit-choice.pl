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

$code{'base.logs'}       = sub {return};
$code{'base.str.os_err'} = sub { return $OS_ERROR };
$code{'base.ntime'}      = sub { return 70000000000000 };

$code{'protocol-7.route-send'} = sub {return};
$code{'base.interval.next'}    = sub { return 1.5 };
$code{'base.cfg_bool'}         = sub { return 0 };

compile_module('base.net.site_group');
compile_module('proxy.block.group');
compile_module('proxy.block.read');
compile_module('proxy.block.verdict');
compile_module('proxy.exit.choose');
compile_module('proxy.transport.select');
compile_module('proxy.outbound.connect_or_use');
compile_module('site-yaml.import.fetch_page');

my $dir  = tempdir( CLEANUP => 1 );
my $path = File::Spec->catfile( $dir, 'block-table' );
$data{'proxy'}{'cfg'}{'block_table'} = $path;
my $now = $code{'base.ntime'}->();

## table in the native block-table shape is read by proxy.block.read : write
## it through the real reader's format by stubbing the reader with a hash
my $table = {};
$code{'proxy.block.read'} = sub { return $table };

sub put {
    my ( $group, $class, $verdict, $source, $expires ) = @ARG;
    push @{ $table->{$group}{$class} },
        {
        'verdict' => $verdict,
        'source'  => $source,
        'expires' => $expires // $now + 1000,
        };
}

## exits : e1 marked for site-a, e2 \ e3 other marks, range classes by exit
$data{'transport'}{'exit_groups'} = {
    'site-a' => { 'example' => 'e1' },
    'site-b' => { 'example' => 'e2' },
    'site-c' => { 'example' => 'e3' },
};
my %class = ( 'e1' => 'c1', 'e2' => 'c2', 'e3' => 'c3' );
$code{'host-edit.record.read'}
    = sub { return { 'fields' => { 'range_class' => $class{ shift() } } } };

sub ctx { return { 'request' => { 'domain' => shift }, 'transport' => {} } }

say 'clean : the marked exit stays';
my $p = $code{'proxy.exit.choose'}->( ctx('www.site-a.example') );
ok( $p->{'exit'} eq 'e1' && !defined $p->{'domain'},
    'no verdict : marked exit' );
ok( !defined $code{'proxy.exit.choose'}->( ctx('other.example') ),
    'an unmarked site has nothing to choose' );

say 'hard skip';
put( 'site-a.example', 'c1', 'blocked', 'learned' );
$p = $code{'proxy.exit.choose'}->( ctx('site-a.example') );
ok( $p->{'exit'} eq 'e2' && $p->{'domain'} eq 'site-b.example',
    'a hard learned verdict skips the marked exit, next one leads'
);
ok( defined $p->{'note'}, 'the skip is noted' );
$table = {};
put( 'site-a.example', 'c1', 'blocked', 'owner' );
$p = $code{'proxy.exit.choose'}->( ctx('site-a.example') );
ok( $p->{'exit'} eq 'e2', 'an owner verdict skips too' );

say 'suspect preference';
$table = {};
put( 'site-a.example', 'c1', 'suspect', 'learned' );
$p = $code{'proxy.exit.choose'}->( ctx('site-a.example') );
ok( $p->{'exit'} eq 'e2', 'a clean exit beats the suspect marked one' );

say 'suspect used when alone';
put( 'site-a.example', 'c2', 'suspect', 'learned' );
put( 'site-a.example', 'c3', 'blocked', 'learned' );
$p = $code{'proxy.exit.choose'}->( ctx('site-a.example') );
ok( $p->{'exit'} eq 'e1' && !defined $p->{'blocked'},
    'only suspect exits left : the marked suspect is used, never refused' );
$table = {};
put( 'site-a.example', 'c1', 'blocked', 'learned' );
put( 'site-a.example', 'c2', 'suspect', 'learned' );
put( 'site-a.example', 'c3', 'blocked', 'learned' );
$p = $code{'proxy.exit.choose'}->( ctx('site-a.example') );
ok( $p->{'exit'} eq 'e2',
    'a lone suspect exit is used when the rest are hard' );

say 'all blocked';
$table = {};
put( 'site-a.example', $ARG, 'blocked', 'learned' ) for qw| c1 c2 c3 |;
$p = $code{'proxy.exit.choose'}->( ctx('site-a.example') );
ok( !defined $p->{'exit'} && length $p->{'blocked'},
    'every exit hard blocked' );

my @got;
$code{'transport.select'} = sub {
    my ( $c, $reply ) = @ARG;
    push @got, $c->{'session'}{'destination'} // $c->{'request'}{'domain'};
    $c->{'transport'}{'exit'} = 'selected-by-transport';
    $reply->( { 'type' => 'fake', 'socket' => 1 } );
};
my ( $handle, $called );
my $c = ctx('site-a.example');
$code{'proxy.transport.select'}->( $c, sub { $handle = shift; $called++ } );
ok( $called == 1 && !defined $handle && !@got,
    'blocked : reply with no handle, transport.select not run' );
ok( $c->{'transport'}{'blocked'}, 'the context carries the verdict' );

my ( $conn, $result );
$code{'proxy.test.deliver'} = sub {
    my $d = shift;
    ( $conn, $result ) = ( $d->{'conn'}, $d->{'result'} );
};
$code{'proxy.outbound.connect_or_use'}
    ->( $c, { 'handler' => 'proxy.test.deliver' } );
ok( !defined $conn
        && $result eq 'blocked-by-verdict'
        && $c->{'outcome'}{'connect'} eq 'blocked-by-verdict',
    'connect path : no direct fallback, outcome blocked-by-verdict'
);

say 'another exit selected';
$table = {};
put( 'site-a.example', 'c1', 'blocked', 'learned' );
@got = ();
$c   = ctx('site-a.example');
$code{'proxy.transport.select'}->( $c, sub { $handle = shift } );
ok( $got[0] eq 'site-b.example',
    'transport.select ran on the alternative exit group' );
ok( $c->{'transport'}{'exit'} eq 'selected-by-transport',
    'the chosen exit is carried back for the visit log'
);
ok( $c->{'request'}{'domain'} eq 'site-a.example',
    'the request keeps its own domain' );

say 'search page refusal feeds learn';
my @fed;
$code{'site-yaml.fetch.backoff'} = sub {
    push @fed, join '|', map { $ARG // '-' } @ARG;
};
$code{'site-yaml.async_fetch.request'}        = sub { $data{'cb'} = $ARG[2] };
$code{'site-yaml.import.finish'}              = sub {return};
$code{'site-yaml.stepstone.search_from_html'} = sub { return [] };
$data{'site-yaml'}{'import_state'}{'i1'}      = {
    'url'               => 'https://www.site-a.example/jobs',
    'page'              => 1,
    'max_pages'         => 1,
    'allow_early_break' => 0,
};
for my $answer ( '403', '429', '503', '<html>x</html>' ) {
    @fed = ();
    $code{'site-yaml.import.fetch_page'}->('i1');
    $data{'cb'}->($answer);
    my $want
        = $answer =~ m{\A(?:403|429)\z}
        ? "error|https://www.site-a." . "example/jobs|http-$answer"
        : $answer eq '503' ? undef
        :                    'success|https://www' . '.site-a.example/jobs';
    ok( ( $fed[0] // '' ) eq ( $want // '' ),
        "page answer $answer : " . ( $want // 'no call' ) );
}

say "\n$pass_count passed, $fail_count failed";
exit( $fail_count ? 1 : 0 );

#,,,,,,,,,,,,,..,,,,.,,.,,...,,..,..,,.,.,,,.,..,,...,...,,.,,,,.,,..,..,,.,.,
#GKYTZVPYF2BP37UCOOXQSM5KXSB4SWG76FWR3RALDGYRZFPBQIBC7G725VBZFW3BOD7XULJXVBF6K
#\\\|HHOXMTSJ44FJMH32QY5UYM2OYB4RXFHP5OUVL3NB62JHB2MB6XR \ / AMOS7 \ YOURUM ::
#\[7]YTMY3OPLIF4AIRAKI6MBAVZ2HWDCLATZ5YW7CPBSKH2ZR7QGIACI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
