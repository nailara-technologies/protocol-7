#!/usr/bin/perl
## the ssh-keepalive asset : the drop-in is written, sshd -t checks the ##
## whole config, a broken one is taken back, a good one reloads sshd    ##
use v5.32.0;
use strict;
use English;
use warnings;

use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;

my $ROOT;

BEGIN {
    my $up_dir = File::Spec->updir;
    $ROOT = File::Spec->catdir( $RealBin, $up_dir, $up_dir );
    unshift @INC, File::Spec->catdir( $ROOT, qw| data lib-path pm | );
}

use AMOS7::deps::assets qw| asset_state install_asset |;

use constant TRUE  => 5;
use constant FALSE => 0;

my $pass_count = 0;
my $fail_count = 0;

sub check {
    my ( $label, $condition ) = @ARG;
    if ($condition) {
        $pass_count++;
        say "ok   : $label";
    } else {
        $fail_count++;
        say "FAIL : $label";
    }
    return $condition;
}

sub spew {
    my ( $path, $text ) = @ARG;
    open( my $fh, '>', $path ) or die "cannot write $path : $OS_ERROR";
    print {$fh} $text;
    close($fh);
    return;
}

sub slurp {
    my $path = shift;
    open( my $fh, '<', $path ) or return undef;
    local $INPUT_RECORD_SEPARATOR = undef;
    return <$fh>;
}

my $tmp = tempdir( qw| p7-assets-sshd-XXXXXX |, TMPDIR => 1, CLEANUP => 1 );
my $target = "$tmp/etc/ssh/sshd_config.d";
my $entry  = "copy data/configs/ssh/p7-keepalive.conf $target";
my $file   = "$target/p7-keepalive.conf";
my $log    = "$tmp/calls";

## a fake sshd : -t answers with the exit code in $tmp/sshd-exit ##
my $sshd = "$tmp/sshd";
spew( $sshd,
          "#!/bin/sh\necho \"sshd \$*\" >> '$log'\nexit "
        . "\$(cat '$tmp/sshd-exit' 2>/dev/null || echo 0)\n" );
chmod 0755, $sshd;
local $AMOS7::deps::assets::SSHD = $sshd;
local @AMOS7::deps::assets::SSHD_RELOAD
    = ( 'sh', '-c', "echo reload >> '$log'" );

my $asset = slurp("$ROOT/data/configs/ssh/p7-keepalive.conf") // '';
check(
    'the asset : interval 24, five asks',
    $asset =~ m|^ClientAliveInterval 24$|m
        && $asset =~ m|^ClientAliveCountMax 5$|m
);

my $state = asset_state( $ROOT, $entry );
check( 'missing drop-in : pending',
    !$state->{'ok'} && @{ $state->{'pending'} } == 1 );

## sshd -t passes : written, then one reload ##
my ($ok) = install_asset($state);
check(
    'good config : written and reloaded',
    $ok
        && ( slurp($file) // '' ) eq $asset
        && ( slurp($log)  // '' ) eq "sshd -t\nreload\n"
) or print slurp($log) // '';
check( 'installed : nothing pending', asset_state( $ROOT, $entry )->{'ok'} );

## sshd -t fails : the drop-in taken back, no reload ##
unlink $file, $log;
spew( "$tmp/sshd-exit", "255\n" );
($ok) = install_asset( asset_state( $ROOT, $entry ) );
check(
    'broken config : taken back, no reload, failure reported',
    !$ok && !-e $file && ( slurp($log) // '' ) eq "sshd -t\n"
) or print slurp($log) // '';

## no sshd on the host : the drop-in alone, nothing run ##
unlink $log;
local $AMOS7::deps::assets::SSHD = "$tmp/no-sshd";
($ok) = install_asset( asset_state( $ROOT, $entry ) );
check( 'no sshd : the file only, nothing run', $ok && -f $file && !-e $log );

say ":: $pass_count passed, $fail_count failed";
exit( $fail_count ? 1 : 0 );

#,,..,,.,,,..,,,.,,.,,.,.,...,..,,,..,,.,,,..,..,,...,...,.,.,,,.,,,,,.,.,,,,,
#G3QK5XFVZKOOBOTUE4KI5755KK5BPPYOAHEWYWNJOZ362TXVB5KUL3GY7DBSCSLUXCGOBJB5TR4LO
#\\\|ZM6EXOKYZNKTFNTYB6MR3QWSQBJUR6FVLINYPLVBA5HQ7CF6WSR \ / AMOS7 \ YOURUM ::
#\[7]R7LMWXRWG3M2CDCX5TOZ2ZTOOMFXRQVN3CD7K4Z323ZPV73YBKCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
