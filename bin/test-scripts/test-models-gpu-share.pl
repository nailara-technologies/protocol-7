#!/usr/bin/perl
use v5.24;
use strict;
use English;
use warnings;

use File::Spec;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;

BEGIN {
    my $up_dir    = File::Spec->updir;
    my $root_path = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir( $RealBin, $up_dir, $up_dir )
        )
    );
    unshift @INC, File::Spec->catdir( $root_path, qw| data lib-path pm | );
    $main::root_path    = $root_path;
    $main::TEST_NOW     = 1000;
    *CORE::GLOBAL::time = sub {$main::TEST_NOW};
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use constant TRUE => 5;

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use constant TRUE    => 5;
use constant FALSE   => 0;
use constant UNKNOWN => 2;

our %data;
our %code;
our $call;
my $fail_count = 0;
my @logs;
my $free_mb  = 20000;
my $total_mb = 24000;
my $mem_ok   = 1;
my $ticks    = 0;

%code = (
    'base.logs'     => sub { push @logs, [@ARG]; return TRUE },
    'base.time'     => sub { return $main::TEST_NOW },
    'base.ntime'    => sub { return 777 },
    'base.cfg_bool' => sub { return ( $ARG[0] // '' ) =~ m{^(?:yes|1|5)$} },
    'base.gpu.query_memory' => sub {
        return { 'ok' => FALSE } if not $mem_ok;
        return {
            'ok'       => TRUE,
            'total_mb' => $total_mb,
            'free_mb'  => $free_mb
        };
    },
    'models.gpu_lease.llama_compute_pids' => sub { return [] },
    'models.gpu_lease.handler.tick'       => sub { $ticks++; return TRUE },
);

sub compile_module {
    my $module_name = shift;
    my $path = File::Spec->catfile( $main::root_path, 'src', $module_name );
    open my $fh, '<', $path or die "cannot read $path : $OS_ERROR";
    my $source = join '', <$fh>;
    close $fh;
    my $translated = p7_syntax__translate($source);
    my $cref       = eval "sub {\n# line 1 \"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR" if not $cref;
    $code{$module_name} = $cref;
    return $cref;
}

sub ok {
    my ( $condition, $label ) = @ARG;
    if ($condition) { say "  ok   : $label"; return }
    $fail_count++;
    say "  FAIL : $label";
}

sub reset_lease {
    $data{'models'}{'gpu_lease'} = {};
    $data{'models'}{'cfg'}{'gpu_lease'}
        = { 'min_free_mb' => 4096, 'share_margin_mb' => 1000 };
    @logs     = ();
    $free_mb  = 20000;
    $total_mb = 24000;
    $mem_ok   = 1;
    $ticks    = 0;
}

sub share {
    my ( $owner, $peak ) = @ARG;
    local $call = { 'args' => "$owner $peak" };
    return $code{'models.cmd.gpu-lease-share'}->();
}

sub lease { return $data{'models'}{'gpu_lease'} }

compile_module($ARG) for qw|
    models.cmd.gpu-lease-share models.gpu_lease.vram_free
    models.gpu_lease.release models.cmd.gpu-lease-release
    |;

say ': 1. admit with room';
reset_lease();
my $r = share( 'tts', 8000 );
ok( $r->{'mode'} eq 'true', 'free 20000 >= 8000 + 1000 : granted' );
ok( lease()->{'shared'}{'tts'}{'mb'} == 8000
        && lease()->{'shared'}{'tts'}{'at'} == 777,
    'recorded { mb, at } with ntime'
);

say ': 2. refuse without room';
reset_lease();
$free_mb = 8999;
ok( share( 'tts', 8000 )->{'mode'} eq 'false', 'free below peak + margin' );
ok( !exists lease()->{'shared'}{'tts'},        'nothing recorded' );
$free_mb = 20000;
$mem_ok  = 0;
ok( share( 'tts', 8000 )->{'mode'} eq 'false', 'failed measurement refuses' );
$mem_ok   = 1;
$total_mb = 100;
ok( share( 'tts', 8000 )->{'mode'} eq 'false', 'untrusted measurement' );
$total_mb = 24000;
ok( share( 'tts', 0 )->{'mode'} eq 'false',      'zero peak refuses' );
ok( share( 'tts', 'abc' )->{'mode'} eq 'false',  'non numeric peak refuses' );
ok( share( 'coding', 100 )->{'mode'} eq 'false', 'unknown owner refuses' );
{
    local $call = { 'args' => 'tts tts 8000' };
    ok( $code{'models.cmd.gpu-lease-share'}->()->{'mode'} eq 'true',
        'repeated owner word dropped' );
}

say ': 3. two reservations add up';
reset_lease();
$free_mb = 10500;
ok( share( 'tts', 8000 )->{'mode'} eq 'true', 'first admitted' );
ok( share( 'tts', 8000 )->{'mode'} eq 'true',
    'same owner again replaces its own record'
);
$data{'models'}{'gpu_lease'}{'shared'}{'other'} = { 'mb' => 2000, 'at' => 1 };
ok( share( 'tts', 8000 )->{'mode'} eq 'false',
    'other reservation counted : 10500 < 8000 + 1000 + 2000' );
ok( lease()->{'shared'}{'tts'}{'mb'} == 8000,
    'refusal keeps the old record' );

say ': 4. vram_free subtracts shared reservations';
reset_lease();
$free_mb = 11000;
my $d = $code{'models.gpu_lease.vram_free'}->( TRUE, 4096, 'coding' );
ok( $d->{'ok'} && $d->{'free_mb'} == 11000, 'no reservation : full free' );
lease()->{'shared'}{'tts'} = { 'mb' => 8000, 'at' => 1 };
$d = $code{'models.gpu_lease.vram_free'}->( TRUE, 4096, 'coding' );
ok( !$d->{'ok'} && $d->{'free_mb'} == 3000, '11000 - 8000 : 3000 < 4096' );
ok( !$code{'models.gpu_lease.vram_free'}->( FALSE, 4096, 'coding' ),
    'plain flag form refuses too' );
$d = $code{'models.gpu_lease.vram_free'}->( TRUE, 4096, 'tts' );
ok( $d->{'free_mb'} == 11000, 'the requester own record is not subtracted' );
$free_mb = 5000;
$d       = $code{'models.gpu_lease.vram_free'}->( TRUE, 4096, 'coding' );
ok( $d->{'free_mb'} == 0, 'never negative' );

say ': 5. release clears both modes';
reset_lease();
share( 'tts', 8000 );
$ticks = 0;
ok( $code{'models.gpu_lease.release'}->('tts'),  'shared only release true' );
ok( !exists lease()->{'shared'}{'tts'},          'shared cleared' );
ok( $ticks == 1,                                 'waiters re-evaluated' );
ok( !$code{'models.gpu_lease.release'}->('tts'), 'second release false' );
share( 'tts', 8000 );
lease()->{'holder'}  = 'tts';
lease()->{'touched'} = 1;
{
    local $call = { 'args' => 'tts' };
    ok( $code{'models.cmd.gpu-lease-release'}->()->{'mode'} eq 'true',
        'command form' );
}
ok( !exists lease()->{'shared'}{'tts'} && !defined lease()->{'holder'},
    'exclusive and shared both cleared' );

say ': 6. holder, waiting and pending untouched';
reset_lease();
lease()->{'holder'}  = 'coding';
lease()->{'touched'} = 5;
lease()->{'waiting'} = { 'invoke-web' => 1 };
lease()->{'pending'} = { 'requester'  => 'invoke-web', 'at' => 9 };
my $before = join '|',
    map { $ARG . '=' . join ',', %{ lease()->{$ARG} } } qw| waiting pending |;
share( 'tts', 8000 );
$code{'models.gpu_lease.release'}->('tts');
ok( lease()->{'holder'} eq 'coding' && lease()->{'touched'} == 5,
    'holder kept' );
ok( $before eq join( '|',
        map { $ARG . '=' . join ',', %{ lease()->{$ARG} } }
            qw| waiting pending | ),
    'waiting and pending kept'
);

say $fail_count ? ": $fail_count FAILED" : ': all ok';
exit( $fail_count ? 1 : 0 );

#,,..,.,,,.,,,,.,,,..,,.,,..,,,,,,.,,,...,,,.,..,,...,...,.,,,,,.,.,.,,..,,,.,
#74RE6MCMLFJDBJO7Z44HR2B7EXTIXGPZSJBNPGDQMWVWAJ5VMH5DZHS74W2UG3VIHCHLOWV4DNZTU
#\\\|BBV2Z2YBRHR4VZYGHZ6PEM5RB42ZCU6XVRHJQ2KRKLTEME3NPNX \ / AMOS7 \ YOURUM ::
#\[7]Y5VVULGPYYIOHKKHVNVVMCJNE7KAIYRPO4A6VUHXXTJ7HDE5NUCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
