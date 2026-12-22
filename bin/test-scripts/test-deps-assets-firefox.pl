#!/usr/bin/env perl
use v5.32.0;
use strict;
use English;
use warnings;

## firefox policy and font assets against a fake root, including the ##
## one-time policy backup and its warning                            ##

use File::Spec;
use File::Temp qw| tempdir |;
use File::Path qw| make_path |;
use FindBin    qw| $RealBin |;

my $ROOT;

BEGIN {
    my $up_dir = File::Spec->updir;
    $ROOT = File::Spec->catdir( $RealBin, $up_dir, $up_dir );
    unshift @INC, File::Spec->catdir( $ROOT, qw| data lib-path pm | );
}

use AMOS7::deps::assets qw| asset_state install_asset |;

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

sub run_code_capture {
    my ($code) = @ARG;
    my $pid = open( my $pipe, '-|' ) // die "fork failed : $OS_ERROR";
    if ( $pid == 0 ) {
        open( STDERR, '>&', \*STDOUT );
        CORE::exit( $code->() ? 0 : 1 );
    }
    local $INPUT_RECORD_SEPARATOR = undef;
    my $output = <$pipe> // '';
    close($pipe);
    return ( $CHILD_ERROR >> 8, $output );
}

my $tmp
    = tempdir( qw| p7-assets-firefox-XXXXXX |, TMPDIR => 1, CLEANUP => 1 );
my $policy_entry
    = "copy data/configs/firefox/policies.json $tmp/etc/firefox/policies";
my $font_entry
    = "copy data/configs/firefox/protocol-7.js $tmp/etc/firefox-esr";
my $policy = "$tmp/etc/firefox/policies/policies.json";
my $aside  = $policy . qw| .before-protocol-7 |;
my $font   = "$tmp/etc/firefox-esr/protocol-7.js";

my $policy_asset = slurp("$ROOT/data/configs/firefox/policies.json") // '';
check(
    'policy names the default theme and its published xpi',
    $policy_asset =~ m|"nailara-grid-horizon-center\@protocol-7\.theme"|
        && $policy_asset =~ m|"installation_mode": "normal_installed"|
        && $policy_asset
        =~ m|"install_url": "https://styles\.v7\.ax/xpi/nailara-grid-horizon-center-0\.7\.xpi"|
);
check(
    'font default is western sans-serif',
    slurp("$ROOT/data/configs/firefox/protocol-7.js") eq
        qq|pref("font.default.x-western", "sans-serif");\n|
);
check(
    'foreign formats carry no signature block',
    $policy_asset !~ m|DATA SIGNATURE|
        && ( slurp("$ROOT/data/configs/firefox/protocol-7.js") // '' )
        !~ m|DATA SIGNATURE|
);

my $state = asset_state( $ROOT, $policy_entry );
check( 'missing policy is pending',
    !$state->{'ok'} && @{ $state->{'pending'} } == 1 );
my ($ok) = install_asset($state);
check(
    'policy installed in the fake root with mode 0644',
    $ok
        && ( slurp($policy) // '' ) eq $policy_asset
        && ( ( CORE::stat $policy )[2] & 07777 ) == 0644
);
check( 'first install makes no policy backup', !-e $aside );
check(
    'installed policy has nothing pending',
    asset_state( $ROOT, $policy_entry )->{'ok'}
);

($ok) = install_asset( asset_state( $ROOT, $font_entry ) );
check(
    'font config installed in the fake root with mode 0644',
    $ok
        && ( slurp($font) // '' ) eq
        qq|pref("font.default.x-western", "sans-serif");\n|
        && ( ( CORE::stat $font )[2] & 07777 ) == 0644
);
check(
    'installed font config has nothing pending',
    asset_state( $ROOT, $font_entry )->{'ok'}
);

make_path("$tmp/etc/firefox/policies");
spew( $policy, qq|{"policies":{}}\n| );
my ( $exit, $out )
    = run_code_capture(
    sub { ( install_asset( asset_state( $ROOT, $policy_entry ) ) )[0] } );
check( 'differing policy is replaced successfully', $exit == 0 );
check( 'differing policy is kept once',
    ( slurp($aside) // '' ) eq qq|{"policies":{}}\n| );
check( 'managed policy restored', ( slurp($policy) // '' ) eq $policy_asset );
check( 'backup warning names the preserved file',
    $out =~ m|previous\spolicies\skept| && index( $out, $aside ) >= 0 );

spew( $policy, qq|{"policies":{"later":true}}\n| );
( $exit, $out )
    = run_code_capture(
    sub { ( install_asset( asset_state( $ROOT, $policy_entry ) ) )[0] } );
check( 'later differing policy is also brought back', $exit == 0 );
check(
    'original backup is never overwritten',
    ( slurp($aside) // '' ) eq qq|{"policies":{}}\n|
);
check( 'no second backup warning', $out eq '' );
check( 'managed policy restored again',
    ( slurp($policy) // '' ) eq $policy_asset );

say ":: $pass_count passed, $fail_count failed";
exit( $fail_count ? 1 : 0 );

#,,..,,.,,.,,,..,,.,,,.,,,,.,,.,,,.,.,,..,,..,..,,...,...,.,.,,,,,.,.,,,,,,.,,
#26XYHUKL2QE2J2Z2EIC3GITDG5EWB6P4OH4GC5AGUNF3JKHA6I2KBT7YY2X2QS2DUNK5K52KJFNK6
#\\\|C52QDDHHDZK7LFL5V5SARSB3K7JVGW7FFB7BJBIGQJLTEAUYRLM \ / AMOS7 \ YOURUM ::
#\[7]237AAFMTICPKUN3PULAGLHUOUEL5SWLBRJ75MOV3523UWFOBMYDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
