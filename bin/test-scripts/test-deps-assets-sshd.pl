#!/usr/bin/perl
## the ssh-keepalive asset : the drop-in is written, sshd -t checks the ##
## whole config, a broken one is taken back, a good one reloads sshd    ##
use v5.32.0;
use strict;
use English;
use warnings;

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

my $tmp = tempdir( qw| p7-assets-sshd-XXXXXX |, TMPDIR => 1, CLEANUP => 1 );
my $target = "$tmp/etc/ssh/sshd_config.d";
my $entry  = "copy data/configs/ssh/05-p7-keepalive.conf $target";
my $file   = "$target/05-p7-keepalive.conf";
my $log    = "$tmp/calls";

## a fake sshd : -t answers with the exit code in $tmp/sshd-exit, -T says ##
## passwords are off while a keys-only drop-in is there                   ##
## [ with $tmp/ignore-05 only the hand-made one counts ]                  ##
my $sshd = "$tmp/sshd";
spew( $sshd, <<"SH" );
#!/bin/sh
echo "sshd \$*" >> '$log'
if [ "\$1" = -T ]; then
    pw=yes
    [ -f '$target/10-p7-keys-only.conf' ] && pw=no
    [ -f '$target/05-p7-keys-only.conf' ] && [ ! -f '$tmp/ignore-05' ] && pw=no
    echo "permitrootlogin prohibit-password"
    echo "passwordauthentication \$pw"
    echo "kbdinteractiveauthentication no"
    exit 0
fi
exit \$(cat '$tmp/sshd-exit' 2>/dev/null || echo 0)
SH
chmod 0755, $sshd;
local $AMOS7::deps::assets::SSHD = $sshd;
local @AMOS7::deps::assets::SSHD_RELOAD
    = ( 'sh', '-c', "echo reload >> '$log'" );
local $AMOS7::deps::assets::ROOT_KEYS = "$tmp/authorized_keys";

my $asset = slurp("$ROOT/data/configs/ssh/05-p7-keepalive.conf") // '';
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
        && ( slurp($log)  // '' ) =~ m{sshd -t\n.*reload\n\z}s
) or print slurp($log) // '';
check( 'installed : nothing pending', asset_state( $ROOT, $entry )->{'ok'} );

## sshd -t fails : the drop-in taken back, no reload ##
unlink $file, $log;
spew( "$tmp/sshd-exit", "255\n" );
($ok) = install_asset( asset_state( $ROOT, $entry ) );
check(
    'broken config : taken back, no reload, failure reported',
    !$ok && !-e $file && ( slurp($log) // '' ) !~ m{reload}
) or print slurp($log) // '';

## no sshd on the host : the drop-in alone, nothing run ##
unlink $log;
local $AMOS7::deps::assets::SSHD = "$tmp/no-sshd";
($ok) = install_asset( asset_state( $ROOT, $entry ) );
check( 'no sshd : the file only, nothing run', $ok && -f $file && !-e $log );

## keys only : refused while root has no key ##
unlink $file, "$tmp/sshd-exit", "$tmp/no-sshd";
local $AMOS7::deps::assets::SSHD = $sshd;
my $keys_entry = "copy data/configs/ssh/05-p7-keys-only.conf $target";
my $keys_file  = "$target/05-p7-keys-only.conf";
($ok) = install_asset( asset_state( $ROOT, $keys_entry ) );
check( 'keys only without a root key : refused, nothing written',
    !$ok && !-e $keys_file );
spew( "$tmp/authorized_keys", "# comment\n" );
($ok) = install_asset( asset_state( $ROOT, $keys_entry ) );
check( 'keys only with a comment only : still refused',
    !$ok && !-e $keys_file );

## the takeover : the hand-made baseline and the earlier keepalive name go ##
## once both p7 drop-ins are in place                                      ##
my $hand_text
    = "## keys only, keepalive [ protocol-7 servers ] ##\nPermitRootLogin "
    . "prohibit-password\nPasswordAuthentication "
    . "no\nKbdInteractiveAuthentication no\nClientAliveInterval "
    . "77\n#,,..signature..\n";
my $hand  = "$target/10-p7-keys-only.conf";
my $old   = "$target/p7-keepalive.conf";
my $reset = sub {
    unlink $file, $keys_file, $log;
    spew( $hand, $hand_text );
    spew( $old,  "ClientAliveInterval 24\n" );
};
spew( "$tmp/authorized_keys", "ssh-ed25519 AAAAtest root\n" );
$reset->();
($ok) = install_asset( asset_state( $ROOT, $entry ) );
check( 'keepalive alone : the earlier name goes, the hand-made one stays',
    $ok && -f $file && !-e $old && -f $hand );
($ok) = install_asset( asset_state( $ROOT, $keys_entry ) );
check(
    'both in place : the hand-made baseline taken over, reloaded',
    $ok
        && -f $keys_file
        && !-e $hand
        && ( slurp($log) // '' ) =~ m|reload\n\z|
) or print slurp($log) // '';

## a hand-made file with other settings stays ##
$reset->();
spew( $hand,
    $hand_text =~ s|ClientAliveInterval 77|ClientAliveInterval 60|r );
install_asset( asset_state( $ROOT, $entry ) );
($ok) = install_asset( asset_state( $ROOT, $keys_entry ) );
check( 'other settings in the hand-made file : it stays', $ok && -f $hand );

## the logins in effect change on the takeover : all put back ##
$reset->();
install_asset( asset_state( $ROOT, $entry ) );
spew( "$tmp/ignore-05", '1' );
unlink $log;
($ok) = install_asset( asset_state( $ROOT, $keys_entry ) );
check(
    'takeover changes who may log in : put back, no reload',
    !$ok
        && ( slurp($hand) // '' ) eq $hand_text
        && !-e $keys_file
        && ( slurp($log) // '' ) !~ m|reload|
) or print slurp($log) // '';
unlink "$tmp/ignore-05";

## a failed check after the takeover : the hand-made file comes back ##
$reset->();
install_asset( asset_state( $ROOT, $entry ) );
spew( "$tmp/sshd-exit", "255\n" );
($ok) = install_asset( asset_state( $ROOT, $keys_entry ) );
check(
    'sshd -t fails on the takeover : the hand-made file back',
    !$ok && ( slurp($hand) // '' ) eq $hand_text && !-e $keys_file
);

## the sudoers path drop-in : 0440, visudo -c decides, a failure takes it ##
## back                                                                   ##
{
    my $sd     = "$tmp/etc/sudoers.d";
    my $s_ent  = "copy data/configs/sudoers/05-p7-path $sd";
    my $s_file = "$sd/05-p7-path";
    my $visudo = "$tmp/visudo";
    spew( $visudo, <<"SH" );
#!/bin/sh
echo "visudo \$*" >> '$log'
exit \$(cat '$tmp/visudo-exit' 2>/dev/null || echo 0)
SH
    chmod 0755, $visudo;
    local $AMOS7::deps::assets::VISUDO = $visudo;
    unlink $log;

    my $s_asset = slurp("$ROOT/data/configs/sudoers/05-p7-path") // '';
    check(
        'sudoers asset : secure_path keeps /usr/local/bin',
        $s_asset =~ m|^Defaults secure_path="[^"]*/usr/local/bin:|m
    );

    my ($s_ok) = install_asset( asset_state( $ROOT, $s_ent ) );
    check(
        'sudoers : visudo passes -> written 0440, checked once',
        $s_ok
            && -f $s_file
            && ( ( stat $s_file )[2] & 07777 ) == 0440
            && ( slurp($log) // '' ) eq "visudo -c -q\n"
    ) or print slurp($log) // '';
    check(
        'sudoers : installed, nothing pending',
        asset_state( $ROOT, $s_ent )->{'ok'}
    );

    unlink $s_file, $log;
    spew( "$tmp/visudo-exit", "1\n" );
    ($s_ok) = install_asset( asset_state( $ROOT, $s_ent ) );
    check( 'sudoers : visudo fails -> taken back, reported failed',
        !$s_ok && !-e $s_file );
}

## child output : alternatives quiet on success, all failure lines framed ; ##
## systemctl's exact chroot notice dropped, other diagnostics retained      ##
{
    my $stub_dir = "$tmp/stub";
    make_path($stub_dir);
    my $alternative = "$tmp/alternative";
    spew( $alternative, "#!/bin/sh\nexit 0\n" );
    chmod 0755, $alternative;
    spew( "$stub_dir/update-alternatives", <<"SH" );
#!/bin/sh
if [ "\$1" = --query ]; then
    echo "Value: /other"
    exit 0
fi
echo "using $alternative in auto mode"
echo "alternative diagnostic" >&2
[ -f '$tmp/alternative-fail' ] && exit 1
exit 0
SH
    spew( "$stub_dir/systemctl", <<"SH" );
#!/bin/sh
echo "Running in chroot, ignoring command '\$1'" >&2
echo "asset systemctl diagnostic" >&2
[ -f '$tmp/systemctl-fail' ] && exit 1
exit 0
SH
    chmod 0755, "$stub_dir/update-alternatives", "$stub_dir/systemctl";
    local $ENV{'PATH'} = "$stub_dir:$ENV{'PATH'}";

    my $state = asset_state( $ROOT, "alternative test $alternative" );
    my ( $exit, $out )
        = run_code_capture( sub { ( install_asset($state) )[0] } );
    check( 'alternative success : installed, child output quiet',
        $exit == 0 && $out eq '' );

    spew( "$tmp/alternative-fail", '1' );
    ( $exit, $out )
        = run_code_capture( sub { ( install_asset($state) )[0] } );
    check( 'alternative failure : failed status preserved', $exit == 1 );
    check(
        'alternative failure : stdout and stderr framed as warn rows',
        2 == ( () = $out =~ m|^::   update-alternatives \.+ |mg )
            && index( $out, "using $alternative in auto mode" ) >= 0
            && index( $out, 'alternative diagnostic' ) >= 0
    );
    check(
        'alternative failure : no raw child lines',
        $out !~ m{^(?:using |alternative diagnostic)}m
    );

    ( $exit, $out ) = run_code_capture(
        sub {
            AMOS7::deps::assets::_run_asset_command( FALSE, TRUE,
                qw| systemctl try-restart chrony | ) == 0;
        }
    );
    check(
        'asset systemctl success : chroot notice dropped, other line framed',
        $exit == 0
            && $out =~ m|^::   systemctl \.+ asset systemctl diagnostic$|m
            && index( $out, 'Running in chroot' ) < 0
    );

    spew( "$tmp/systemctl-fail", '1' );
    ( $exit, $out ) = run_code_capture(
        sub {
            AMOS7::deps::assets::_run_asset_command( FALSE, TRUE,
                qw| systemctl try-restart chrony | ) == 0;
        }
    );
    check(
        'asset systemctl failure : status, diagnostic and filtering kept',
        $exit == 1
            && $out =~ m|^::   systemctl \.+ asset systemctl diagnostic$|m
            && index( $out, 'Running in chroot' ) < 0
            && $out !~ m|^asset systemctl diagnostic|m
    );
}

say ":: $pass_count passed, $fail_count failed";
exit( $fail_count ? 1 : 0 );

#,,,,,,,.,..,,...,..,,,,,,.,.,..,,,,,,,,.,,..,..,,...,...,..,,..,,,..,.,.,,..,
#KDYZDSVYXU4UVZBT24ELS3QO5ZVUUZ46JIVXZBGOZX6SFNKWY3X6H7KEQZ2H6XWVLAOQ4NHZNNG64
#\\\|WFFHMMNEIABCEH6FFKTSM4RO7JBO5U53LKU2ALCQZK7RLCFE32Y \ / AMOS7 \ YOURUM ::
#\[7]VIAAKVN4K6NEQABK3V2JTV4L6NSRNPIJ6QOWRHIVYO32LPKGWOBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
