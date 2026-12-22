#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## compile the real block table reader, lookup and exit-status command. all
## names and routes are fake and the table lives in a tempdir. no zenka runs.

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

$code{'base.logs'}               = sub {return};
$code{'base.str.os_err'}         = sub { return $OS_ERROR };
$code{'base.ntime'}              = sub { return 70000000000000 };
$code{'transport.profile.dirs'}  = sub {return};
$code{'transport.profile.match'} = sub {
    my $ctx = shift;
    $ctx->{'transport'}{'exit'} = 'exit-a';
    return 'exit-a';
};
$code{'transport.profile.load'} = sub {
    return { 'transports' =>
            [ { 'type' => 'fake-transport', 'endpoint' => 'exit-a' } ] };
};
$code{'host-edit.record.read'} = sub {
    return { 'fields' => { 'range_class' => 'class-1' } };
};

compile_module('base.net.site_group');
compile_module('proxy.block.group');
compile_module('proxy.block.read');
compile_module('proxy.block.verdict');
compile_module( 'proxy.cmd.exit-status', 'my $call = shift;' );

my $dir  = tempdir( CLEANUP => 1 );
my $path = File::Spec->catfile( $dir, 'block-table' );
$data{'proxy'}{'cfg'}{'block_table'} = $path;

open( my $table_fh, '>', $path ) or die $OS_ERROR;
print {$table_fh} <<'TABLE';
block.0.group = example.net
block.0.class = class-1
block.0.verdict = allowed
block.0.source = owner
block.0.expires = 0
block.1.group = example.net
block.1.class = class-1
block.1.verdict = blocked
block.1.source = learned
block.1.expires = 80000000000000
block.2.group = example.net
block.2.class = class-2
block.2.verdict = blocked
block.2.source = learned
block.2.expires = 60000000000000
block.3.group = video.test
block.3.class = class-3
block.3.verdict = suspect
block.3.source = learned
block.3.expires = 80000000000000
TABLE
close($table_fh);

say 'lookup and source precedence';
my $entry = $code{'proxy.block.verdict'}->( 'example.net', 'class-1' );
ok( ref $entry eq 'HASH' && $entry->{'verdict'} eq 'allowed',
    'lookup returns the matching entry' );
ok( $entry->{'source'} eq 'owner',
    'owner wins over a current learned entry' );

$entry = $code{'proxy.block.verdict'}->( 'video.test', 'class-3' );
ok( ref $entry eq 'HASH' && $entry->{'verdict'} eq 'suspect',
    'a current learned verdict is returned' );

say 'expiry';
ok( !defined $code{'proxy.block.verdict'}->( 'example.net', 'class-2' ),
    'an expired learned verdict is ignored' );
ok( !defined $code{'proxy.block.verdict'}->( 'example.net', 'missing' ),
    'an absent pair has no verdict' );

say 'missing file';
$data{'proxy'}{'cfg'}{'block_table'}
    = File::Spec->catfile( $dir, 'absent-table' );
my $table = $code{'proxy.block.read'}->();
ok( ref $table eq 'HASH' && !keys %{$table},
    'a missing file reads as an empty table'
);
ok( !defined $code{'proxy.block.verdict'}->( 'example.net', 'class-1' ),
    'a missing file has no verdict' );

say 'exit-status';
$data{'proxy'}{'cfg'}{'block_table'} = $path;
$data{'transport'}{'exit_groups'}
    = { 'example' => { 'net' => 'exit-a' } };
$data{'transport'}{'registry'} = {};
my $reply = $code{'proxy.cmd.exit-status'}->( { 'args' => 'example.net' } );
ok( $reply->{'data'} =~ m|range class : class-1|,
    'the marked exit range class is shown'
);
ok( $reply->{'data'} =~ m|verdict : allowed \[ owner, expires never \]|,
    'the current verdict is shown with source and expiry'
);
ok( $reply->{'data'} !~ m|; |, 'no semicolon separators in the reply' );

say '';
say "passed $pass_count, failed $fail_count";
exit( $fail_count ? 1 : 0 );

## [ end ] ###################################################################

#,,.,,,,,,,,.,..,,..,,.,,,,.,,,..,,.,,,.,,,,,,..,,...,...,.,,,,,.,.,.,,..,.,,,
#L6LCHIWJKG5H65TNFDDAUYG2W2JN627VAYIQMDI5HDWMIMRKRGC4QT2LO2WE6JZHQU6W4TRHPT7HK
#\\\|E5FDKGAK6AFK3E7TMY7DLPDIWYTTQZDQ3HY33UNBKYW5HOVQSON \ / AMOS7 \ YOURUM ::
#\[7]RVNFCS6W4536ECKTPWJJDN3IR3SCC2IGH5QXJ5LTGBE3LE7QYEDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
