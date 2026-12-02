#!/usr/bin/perl
use v5.32;
use strict;
use warnings;
use English;

use File::Spec;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;
use Test::More;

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

our %data;
our %code;

sub compile_module {
    my $module_name = shift;
    my $src_path
        = File::Spec->catfile( $main::root_path, 'src', $module_name );
    open( my $fh, '<', $src_path ) or die "cannot read $src_path : $!";
    my $src = join( '', <$fh> );
    close($fh);
    my $translated = p7_syntax__translate($src);
    my $cref       = eval "sub {\n# line 1 \"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR"
        if not defined $cref;
    $code{$module_name} = $cref;
    return $cref;
}

my @generated_ids = qw| 73000000001 73000000002 |;
$code{'base.gen_id'} = sub { return shift @generated_ids };

compile_module('base.instance.id');
compile_module('models.task.claim-transition');

my $first_id = $code{'base.instance.id'}->();
is( $first_id, '73000000001', 'instance helper creates a numeric boot id' );
is( $code{'base.instance.id'}->(),
    $first_id, 'instance helper reuses the id in the same process' );
delete $data{'base'}{'instance'}{'id'};
my $second_id = $code{'base.instance.id'}->();
is( $second_id, '73000000002',
    'fresh process state creates a fresh boot id' );
isnt( $second_id, $first_id, 'boot ids distinguish process generations' );

$data{'base'}{'instance'}{'id'} = $first_id;
my $transition = $code{'models.task.claim-transition'};
my $claim      = {
    'task_id'      => 'TASK123',
    'source_zenka' => 'task',
    'source_route' => 'task',
};

my $result = $transition->( $claim, 'begin', { 'remote' => FALSE } );
ok( $result->{'ok'} && $result->{'changed'}, 'begin starts a local attempt' );
is( $claim->{'state'},      'evaluate', 'local attempt starts at evaluate' );
is( $claim->{'generation'}, 1,          'first attempt has generation one' );
is( $claim->{'attempt'}, "$first_id:1", 'attempt contains models boot id' );

$result = $transition->( $claim, 'status_wait', { 'generation' => 1 } );
ok( $result->{'ok'} && $claim->{'state'} eq 'status_wait',
    'evaluate enters one status wait' );
$result = $transition->( $claim, 'status_reply', { 'generation' => 1 } );
ok( $result->{'ok'} && $claim->{'state'} eq 'evaluate',
    'matching status reply returns to evaluate'
);

$result = $transition->( $claim, 'reserve', { 'generation' => 1 } );
ok( $result->{'ok'}
        && $claim->{'state'} eq 'claim_wait'
        && $claim->{'reserved'},
    'reservation enters claim wait'
);
$result = $transition->( $claim, 'retry', { 'generation' => 1 } );
ok( $result->{'ok'}
        && $claim->{'state'} eq 'retry_wait'
        && $claim->{'reserved'}
        && $claim->{'generation'} == 1,
    'possibly delivered claim retry keeps generation and reservation'
);
$result = $transition->( $claim, 'reserve', { 'generation' => 1 } );
ok( $result->{'ok'} && $claim->{'generation'} == 1,
    'claim retry re-enters claim wait with the same generation'
);

$result = $transition->(
    $claim, 'accepted', { 'generation' => 1, 'lease' => 30, 'now' => 100 }
);
ok( $result->{'ok'}
        && $claim->{'state'} eq 'starting'
        && $claim->{'deadline'} == 130,
    'acceptance establishes the owner lease deadline'
);

my $stale = $transition->(
    $claim, 'accepted', { 'generation' => 0, 'lease' => 99, 'now' => 900 }
);
ok( !$stale->{'ok'}
        && $claim->{'state'} eq 'starting'
        && $claim->{'deadline'} == 130,
    'stale acceptance cannot mutate the live attempt'
);
$result = $transition->(
    $claim, 'accepted', { 'generation' => 1, 'lease' => 99, 'now' => 900 }
);
ok( $result->{'ok'} && !$result->{'changed'} && $claim->{'deadline'} == 130,
    'duplicate acceptance is idempotent' );

$result = $transition->( $claim, 'details', { 'generation' => 1 } );
ok( $result->{'ok'} && $claim->{'state'} eq 'details_wait',
    'accepted claim can wait for details' );
$result = $transition->( $claim, 'queued', { 'generation' => 1 } );
ok( $result->{'ok'} && $claim->{'state'} eq 'queued',
    'details transition to queued' );
$result = $transition->( $claim, 'running', { 'generation' => 1 } );
ok( $result->{'ok'} && $claim->{'state'} eq 'running',
    'queued transition to running' );
$result = $transition->(
    $claim, 'touch', { 'generation' => 1, 'lease' => 30, 'now' => 110 }
);
ok( $result->{'ok'} && $claim->{'renewed'} && $claim->{'deadline'} == 140,
    'touch extends the same attempt deadline' );
$result = $transition->(
    $claim, 'touch', { 'generation' => 1, 'lease' => 30, 'now' => 90 }
);
ok( $result->{'ok'} && !$result->{'changed'} && $claim->{'deadline'} == 140,
    'out-of-order touch cannot shorten the acknowledged deadline'
);

$result = $transition->( $claim, 'complete', { 'generation' => 1 } );
ok( $result->{'ok'} && $claim->{'state'} eq 'releasing',
    'completion enters releasing' );
$result = $transition->( $claim, 'release', { 'generation' => 1 } );
ok( $result->{'ok'} && $claim->{'state'} eq 'done' && !$claim->{'reserved'},
    'release completes the attempt and frees its reservation'
);
$result = $transition->( $claim, 'release', { 'generation' => 1 } );
ok( $result->{'ok'} && !$result->{'changed'} && !$claim->{'reserved'},
    'duplicate release cannot free capacity twice' );

$result = $transition->( $claim, 'begin', { 'remote' => TRUE } );
ok( $result->{'ok'}
        && $claim->{'state'} eq 'peek_wait'
        && $claim->{'generation'} == 2
        && $claim->{'attempt'} eq "$first_id:2"
        && $claim->{'task_id'} eq 'TASK123',
    'terminal fresh attempt rotates generation and keeps its key'
);
$stale = $transition->( $claim, 'drop', { 'generation' => 1 } );
ok( !$stale->{'ok'} && $claim->{'state'} eq 'peek_wait',
    'previous-generation drop cannot fence a fresh attempt'
);
$result = $transition->( $claim, 'peeked',   { 'generation' => 2 } );
$result = $transition->( $claim, 'pin_wait', { 'generation' => 2 } );
ok( $result->{'ok'} && $claim->{'state'} eq 'pin_wait',
    'unsuitable current pin enters pin wait'
);
$result = $transition->( $claim, 'evaluate', { 'generation' => 2 } );
ok( $result->{'ok'} && $claim->{'state'} eq 'evaluate',
    'model change re-evaluates a pin waiter without a new attempt'
);
$result = $transition->( $claim, 'reserve', { 'generation' => 2 } );
$result = $transition->(
    $claim, 'accepted', { 'generation' => 2, 'lease' => 30, 'now' => 200 }
);
$result = $transition->( $claim, 'running', { 'generation' => 2 } );
$result = $transition->(
    $claim, 'drop', { 'generation' => 2, 'reason' => 'owner lease lost' }
);
ok( $result->{'ok'}
        && $claim->{'state'} eq 'dropped'
        && $claim->{'fence_results'}
        && !$claim->{'reserved'},
    'owner loss fences results while freeing capacity'
);
$result = $transition->(
    $claim, 'drop', { 'generation' => 2, 'reason' => 'later duplicate' }
);
ok( $result->{'ok'}
        && !$result->{'changed'}
        && $claim->{'terminal_reason'} eq 'owner lease lost',
    'duplicate drop preserves the first terminal reason'
);

my $invalid = $transition->( {}, 'release', { 'generation' => 1 } );
ok( !$invalid->{'ok'}, 'release without an active generation is refused' );
$invalid = $transition->( $claim, 'unknown-event', { 'generation' => 2 } );
ok( !$invalid->{'ok'} && $claim->{'state'} eq 'dropped',
    'unknown events leave the claim unchanged'
);

done_testing();

#,,.,,,.,,,,,,,..,,,.,.,,,,,.,.,,,.,,,,,,,,,.,..,,...,...,,,,,...,.,,,.,.,..,,
#3GXKAGJEH44HJBLCUQZFE5Q5XTDUCZAZQ755DK5TI4K7OUI34AFBGH3M735ZJUBJEKPTKOSJFGFUK
#\\\|GZFOXBI4R4KL22USLEDRWNRCMCL6WUGKL5AC7LZ42IHGWQGI576 \ / AMOS7 \ YOURUM ::
#\[7]WMBOGHFGAKPCKV7TLRII4T56PRYMTXWSZ2GCBHJUCGTTE5LHKECQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
