package AMOS7::deps::service;
our $VERSION = qw| AMOS7::deps::service-VERSION.YJJXXRA |;

use v5.32.0;
use strict;
use warnings;
use English;

use File::Spec;
use File::Path     qw| make_path |;
use File::Temp     qw| tempfile |;
use Cwd            ();
use File::Basename ();

use constant TRUE  => 5;
use constant FALSE => 0;

use Exporter;
use base qw| Exporter |;

our @EXPORT_OK = qw| target_paths install enable disable check |;

## the tools people type by hand, linked into bin_dir next to Protocol-7 ##
our @LAUNCH_TOOLS = qw| p7-vault p7-deps |;

## a tool's link in bin_dir and its target beside the Protocol-7 binary ##
sub _tool_paths {
    my ( $P, $tool ) = @_;
    return (
        File::Spec->catfile( $P->{'bin_dir'}, $tool ),
        File::Spec->catfile(
            File::Basename::dirname( $P->{'protocol7_bin'} ), $tool
        )
    );
}

##[ service unit management ]#################################################
##
## the legacy install script host steps, testable against a temporary root ##
## [ env P7_DEPS_SERVICE_ROOT prefixes every absolute target path ]. never ##
## starts, stops or restarts the service -- daemon-reload after a changed  ##
## unit is as far as it goes. systemctl is always called list-form         ##
## [ never through a shell ]                                               ##

##[ target_paths ]############################################################

sub target_paths {
    my ( $p7_root, $prefix ) = @_;

    $prefix //= $ENV{'P7_DEPS_SERVICE_ROOT'} // '';

    return {
        'checkout'  => $p7_root,
        'repo_unit' => File::Spec->catfile(
            $p7_root,   'data',
            'lib-path', 'systemd',
            'system',   'Protocol-7.service'
        ),
        'unit_dir' =>
            File::Spec->catdir( $prefix, 'usr', 'lib', 'systemd', 'system' ),
        'unit_path' => File::Spec->catfile(
            $prefix,  'usr', 'lib', 'systemd',
            'system', 'Protocol-7.service'
        ),
        'install_link' =>
            File::Spec->catdir( $prefix, 'usr', 'local', 'protocol-7' ),
        'bin_dir' => File::Spec->catdir( $prefix, 'usr', 'local', 'bin' ),
        'protocol7_link' => File::Spec->catfile(
            $prefix, 'usr', 'local', 'bin', 'Protocol-7'
        ),
        'nshell_link' =>
            File::Spec->catfile( $prefix, 'usr', 'local', 'bin', 'nshell' ),
        'protocol7_bin' =>
            File::Spec->catfile( $p7_root, 'bin', 'Protocol-7' ),
        'nshell_bin' => File::Spec->catfile( $p7_root, 'bin', 'nshell' ),
        'repo_needrestart' => File::Spec->catfile(
            $p7_root, 'data', 'lib-path', 'needrestart',
            'conf.d', 'protocol-7.conf'
        ),
        'needrestart_conf' => File::Spec->catfile(
            $prefix, 'etc', 'needrestart', 'conf.d', 'protocol-7.conf'
        ),
    };
}

##[ install ]#################################################################
##
## returns a report : [ [ part, status, detail ], .. ] with status ok | set ##
## | changed | failed. the unit is 'changed' only when the content differs, ##
## then followed by a 'systemctl daemon-reload' entry. symlinks replace     ##
## only symlinks -- a regular file in place is left alone and reported      ##

sub install {
    my ($p7_root) = @_;

    my $P      = target_paths($p7_root);
    my @report = ();

    ## parents first [ an empty test root has none of these ] ##
    make_path( $P->{'bin_dir'} ) unless -d $P->{'bin_dir'};
    my $install_parent = ( File::Spec->splitpath( $P->{'install_link'} ) )[1];
    make_path($install_parent) unless -d $install_parent;

    ## unit file ##
    my $repo_content = _slurp( $P->{'repo_unit'} );
    if ( not defined $repo_content ) {
        push(
            @report,
            [   'unit', 'failed',
                sprintf( 'repo copy not found : %s', $P->{'repo_unit'} )
            ]
        );
    } else {
        my $installed = _slurp( $P->{'unit_path'} );
        if ( defined $installed and $installed eq $repo_content ) {
            push( @report, [ 'unit', 'ok', undef ] );
        } elsif ( _write_file( $P->{'unit_path'}, $repo_content ) ) {
            push( @report, [ 'unit', 'changed', undef ] );
            my $reload_ok = _systemctl_void(qw| daemon-reload |);
            push(
                @report,
                [   'systemctl daemon-reload',
                    $reload_ok ? 'ok' : 'failed',
                    undef
                ]
            );
        } else {
            push(
                @report,
                [   'unit', 'failed',
                    sprintf( 'cannot write %s', $P->{'unit_path'} )
                ]
            );
        }
    }

    ## needrestart exclusion : an apt run must never restart the service ##
    ## [ it carries the desktop in X \ native mode ] -- written whether  ##
    ## needrestart is installed or not, so a later install honours it    ##
    my $nr_repo = _slurp( $P->{'repo_needrestart'} );
    if ( not defined $nr_repo ) {
        push(
            @report,
            [   'needrestart exclusion',
                'failed',
                sprintf( 'repo copy not found : %s',
                    $P->{'repo_needrestart'} )
            ]
        );
    } else {
        my $nr_installed = _slurp( $P->{'needrestart_conf'} );
        if ( defined $nr_installed and $nr_installed eq $nr_repo ) {
            push( @report, [ 'needrestart exclusion', 'ok', undef ] );
        } elsif ( _write_file( $P->{'needrestart_conf'}, $nr_repo ) ) {
            push( @report, [ 'needrestart exclusion', 'set', undef ] );
        } else {
            push(
                @report,
                [   'needrestart exclusion',
                    'failed',
                    sprintf( 'cannot write %s', $P->{'needrestart_conf'} )
                ]
            );
        }
    }

    ## checkout link and launcher symlinks -- a server cloned straight to ##
    ## /usr/local/protocol-7 has the checkout itself there : ok           ##
    push(
        @report,
        _is_the_checkout( $P->{'install_link'}, $P->{'checkout'} )
        ? [ 'install link', 'ok', 'the checkout itself' ]
        : _install_link(
            'install link', $P->{'install_link'}, $P->{'checkout'}
        )
    );
    push(
        @report,
        _install_link(
            'Protocol-7 symlink', $P->{'protocol7_link'},
            $P->{'protocol7_bin'}
        )
    );
    push(
        @report,
        _install_link(
            'nshell symlink',
            $P->{'nshell_link'}, $P->{'nshell_bin'}
        )
    );

    ## the tools people type by hand : p7-vault, p7-deps ##
    foreach my $tool (@LAUNCH_TOOLS) {
        push( @report,
            _install_link( "$tool symlink", _tool_paths( $P, $tool ) ) );
    }

    push( @report, _admin_group($p7_root) );

    return \@report;
}

## the protocol-7 user \ group exist before the first zenka start, with the ##
## same rules [ cfg/system-user-map pref-uid, useradd --system -U -m ] ;    ##
## the configured admin user joins the group only when it is the user who   ##
## ran the installer [ $SUDO_USER ] -- never another user, never root       ##
sub _admin_group {
    my ($p7_root) = @_;
    return [ 'protocol-7 group', 'skipped', 'needs root' ] if $EUID != 0;
    my %cfg;
    if ( open( my $fh, '<', "$p7_root/cfg/system-user-map" ) ) {
        while ( my $line = <$fh> ) {
            $cfg{$1} = $2
                if $line =~ m{\A\s*([\w.-]+)\s*[=:]\s*([\w-]+)};
        }
    }
    my $usr = $cfg{'system.amos-zenka-user'} // qw| protocol-7 |;
    my @rows;
    if ( not defined getpwnam($usr) ) {
        my @opts = qw| --system -U -m |;
        my $uid  = $cfg{"base.root.pref-uid.$usr"};
        push @opts, qw| -u |, $uid
            if defined $uid
            and $uid =~ m|\A\d{3}\z|
            and not getpwuid($uid);
        my $ok = system( qw| useradd |, @opts, $usr ) == 0;
        push @rows,
            [
            "user $usr",
            $ok ? 'changed' : 'failed',
            $ok ? 'created' : undef
            ];
        return @rows if not $ok;
    }
    my $admin = $cfg{'system.admin-user'} // '';
    my $sudo  = $ENV{'SUDO_USER'}         // '';
    if ( not length $admin or $admin ne $sudo ) {
        push @rows,
            [
            'admin in group',
            'skipped',
            not length $admin ? 'no system.admin-user'
            : length $sudo    ? "installer run by '$sudo', admin is '$admin'"
            :                   "not run through sudo, admin is '$admin'"
            ];
        return @rows;
    }
    my @pw = getpwnam($admin);
    if ( not @pw or $pw[2] < 1000 ) {
        push @rows, [ 'admin in group', 'skipped', "$admin : no login user" ];
        return @rows;
    }
    my $members = ( getgrnam($usr) )[3] // '';
    if ( grep { $_ eq $admin } split m{\s+}, $members ) {
        push @rows, [ 'admin in group', 'ok', $admin ];
        return @rows;
    }
    my $ok = system( qw| usermod -aG |, $usr, $admin ) == 0;
    push @rows,
        [
        'admin in group',
        $ok ? 'changed'                     : 'failed',
        $ok ? "$admin added [ new logins ]" : $admin
        ];
    return @rows;
}

sub _install_link {
    my ( $part, $link, $target ) = @_;

    if ( -l $link ) {
        my $current = readlink($link);
        return [ $part, 'ok', undef ]
            if defined $current and $current eq $target;
        return [
            $part, 'failed',
            sprintf( 'cannot remove old symlink : %s', $OS_ERROR )
            ]
            unless unlink($link);
    } elsif ( -e $link ) {
        return [ $part, 'failed', 'regular file in place -- left alone' ];
    }

    return symlink( $target, $link )
        ? [ $part, 'set', undef ]
        : [ $part, 'failed', sprintf( 'symlink failed : %s', $OS_ERROR ) ];
}

##[ enable \ disable ]########################################################

sub enable  { return _set_enabled(1) }
sub disable { return _set_enabled(0) }

sub _set_enabled {
    my ($enable) = @_;

    my @verb = $enable ? qw| enable Protocol-7 | : qw| disable Protocol-7 |;
    my $ok   = _systemctl_void(@verb);

    return [
        [ sprintf( 'systemctl %s', $verb[0] ), $ok ? 'ok' : 'failed', undef ]
    ];
}

##[ check ]###################################################################
##
## read-only, no root needed. returns ( report, all_ok ) -- the file parts  ##
## report ok | missing | differs, the unit state reports enabled | disabled ##
## and active | inactive. all_ok covers the file parts only                 ##
## [ the unit state is information for the admin, not a breakage ]          ##

sub check {
    my ($p7_root) = @_;

    my $P      = target_paths($p7_root);
    my @report = ();
    my $all_ok = 1;

    ## unit file ##
    my $repo_content = _slurp( $P->{'repo_unit'} );
    my $installed    = _slurp( $P->{'unit_path'} );
    if ( not defined $installed ) {
        push( @report, [ 'unit', 'missing', undef ] );
        $all_ok = 0;
    } elsif ( not defined $repo_content ) {
        push( @report, [ 'unit', 'differs', 'repo copy not found' ] );
        $all_ok = 0;
    } elsif ( $installed eq $repo_content ) {
        push( @report, [ 'unit', 'ok', undef ] );
    } else {
        push( @report, [ 'unit', 'differs', undef ] );
        $all_ok = 0;
    }

    ## needrestart exclusion ##
    my $nr_repo      = _slurp( $P->{'repo_needrestart'} );
    my $nr_installed = _slurp( $P->{'needrestart_conf'} );
    if ( not defined $nr_installed ) {
        push( @report, [ 'needrestart exclusion', 'missing', undef ] );
        $all_ok = 0;
    } elsif ( not defined $nr_repo or $nr_installed ne $nr_repo ) {
        push( @report, [ 'needrestart exclusion', 'differs', undef ] );
        $all_ok = 0;
    } else {
        push( @report, [ 'needrestart exclusion', 'ok', undef ] );
    }

    ## checkout link and launcher symlinks ##
    if ( _is_the_checkout( $P->{'install_link'}, $P->{'checkout'} ) ) {
        push( @report, [ 'install link', 'ok', 'the checkout itself' ] );
    } else {
        $all_ok = 0
            unless _check_link( \@report, 'install link',
            $P->{'install_link'}, $P->{'checkout'} );
    }
    $all_ok = 0
        unless _check_link(
        \@report,               'Protocol-7 symlink',
        $P->{'protocol7_link'}, $P->{'protocol7_bin'}
        );
    $all_ok = 0
        unless _check_link(
        \@report,            'nshell symlink',
        $P->{'nshell_link'}, $P->{'nshell_bin'}
        );
    foreach my $tool (@LAUNCH_TOOLS) {
        $all_ok = 0
            unless _check_link( \@report, "$tool symlink",
            _tool_paths( $P, $tool ) );
    }

    ## unit state [ informational ] ##
    my ( undef, $enabled_out )
        = _systemctl_capture(qw| is-enabled Protocol-7 |);
    push(
        @report,
        [   'systemctl is-enabled',
            ( defined $enabled_out and $enabled_out eq 'enabled' )
            ? 'enabled'
            : 'disabled',
            undef
        ]
    );
    my ( undef, $active_out )
        = _systemctl_capture(qw| is-active Protocol-7 |);
    my $is_active = ( defined $active_out and $active_out eq 'active' );
    push( @report,
        [ 'systemctl is-active', $is_active ? 'active' : 'inactive', undef ]
    );

    ## what the running service uses [ informational ] : a unit file      ##
    ## written after the last start applies only at the next start -- the ##
    ## running process keeps the unit it was started with                 ##
    my ( undef, $need_reload )
        = _systemctl_capture(
        qw| show Protocol-7 -p NeedDaemonReload --value |);
    push( @report, [ 'unit loaded', 'stale', 'daemon-reload pending' ] )
        if defined $need_reload and $need_reload eq 'yes';

    if ( $is_active and defined $installed ) {
        my ( undef, $started ) = _systemctl_capture(
            qw| show Protocol-7 -p ActiveEnterTimestamp --value
                --timestamp=unix |
        );
        my $unit_mtime = ( CORE::stat( $P->{'unit_path'} ) )[9];
        if ( defined $started and $started =~ m|^@(\d+)$| ) {
            my $started_at = $1;
            push(
                @report,
                $unit_mtime > $started_at
                ? [ 'running service',
                    'older',
                    'started before the unit changed '
                        . '-- it applies at the next start'
                    ]
                : [ 'running service', 'ok', 'uses the installed unit' ]
            );
        }
    }

    return ( \@report, $all_ok );
}

sub _check_link {
    my ( $report, $part, $link, $target ) = @_;

    if ( -l $link ) {
        my $current = readlink($link);
        if ( defined $current and $current eq $target ) {
            push( @{$report}, [ $part, 'ok', undef ] );
            return 1;
        }
        push( @{$report}, [ $part, 'differs', undef ] );
    } elsif ( -e $link ) {
        push( @{$report}, [ $part, 'differs', 'not a symlink' ] );
    } else {
        push( @{$report}, [ $part, 'missing', undef ] );
    }
    return 0;
}

##[ systemctl helpers ]#######################################################
##
## list form only -- no shell. stderr is captured, the exact chroot notice ##
## dropped and anything else framed [ warn on failure ]. _systemctl_void   ##
## also discards stdout and runs with -q ; _systemctl_capture returns its  ##
## first stdout line [ a missing systemctl reads as disabled \ inactive ]  ##

sub _systemctl_run {
    my ( $capture_stdout, @args ) = @ARG;
    my ( $err_fh, $err_path )
        = tempfile( qw| p7-deps-systemctl-XXXXXX |, 'TMPDIR' => 1 );
    my $pid = open( my $pipe, '-|' );
    if ( not defined $pid ) {
        close($err_fh);
        unlink($err_path);
        return ( 127, undef );
    }
    if ( $pid == 0 ) {
        open( STDERR, '>&', $err_fh );
        open( STDOUT, '>',  File::Spec->devnull ) if not $capture_stdout;
        exec( qw| systemctl |, @args );
        CORE::exit 127;
    }
    close($err_fh);
    my $stdout = do { local $INPUT_RECORD_SEPARATOR = undef; <$pipe> }
        // '';
    close($pipe);
    my $exit = $CHILD_ERROR == -1 ? 127 : $CHILD_ERROR >> 8;

    my $stderr = '';
    if ( open( my $read_err, '<', $err_path ) ) {
        $stderr = do { local $INPUT_RECORD_SEPARATOR = undef; <$read_err> }
            // '';
        close($read_err);
    }
    unlink($err_path);
    my @lines = grep {length} split m{[\r\n]+}, $stderr;
    @lines = grep { not m|\ARunning in chroot, ignoring command '[^']+'\z| }
        @lines;
    if (@lines) {
        require AMOS7::TERM::Frame;
        print AMOS7::TERM::Frame::frame_status_row( qw| systemctl |,
            $ARG, { qw| level | => $exit == 0 ? qw| value | : qw| warn | } ),
            "\n"
            foreach @lines;
    }
    return ( $exit, $stdout );
}

sub _systemctl_void {
    my (@args) = @ARG;
    my ($exit) = _systemctl_run( FALSE, '-q', @args );
    return $exit == 0;
}

sub _systemctl_capture {
    my (@args) = @ARG;
    my ( $exit, $stdout ) = _systemctl_run( TRUE, @args );
    my ($line) = split m|\n|, $stdout // '', -1;
    return ( $exit, $line );
}

##[ file helpers ]############################################################

sub _slurp {
    my ($path) = @_;

    open my $fh, '<', $path or return undef;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $content = <$fh>;
    close $fh;
    return $content;
}

## a real directory [ not a symlink ] that IS the checkout ##
sub _is_the_checkout {
    my ( $path, $checkout ) = @_;
    return 0 if -l $path or not -d $path;
    my $real_path     = Cwd::realpath($path);
    my $real_checkout = Cwd::realpath($checkout);
    return (    defined $real_path
            and defined $real_checkout
            and $real_path eq $real_checkout ) ? 1 : 0;
}

## atomic : a temporary file in the same directory, renamed over the target ##
## -- never a half written unit ; 0644 ; write errors count                 ##
sub _write_file {
    my ( $path, $content ) = @_;

    my $dir = File::Spec->catdir( ( File::Spec->splitpath($path) )[ 0, 1 ] );
    make_path($dir) unless -d $dir;
    my $tmp = sprintf '%s.p7-deps.%d', $path, $$;
    open( my $fh, '>', $tmp ) or return 0;
    my $ok = ( print {$fh} $content ) ? 1 : 0;
    $ok = 0 if not close($fh);
    $ok = 0 if $ok and not chmod( 0644, $tmp );
    $ok = 0 if $ok and not rename( $tmp, $path );
    unlink($tmp) if not $ok;
    return $ok;
}

1;

#,,..,,..,,..,,.,,..,,,,,,.,.,.,,,...,.,.,...,..,,...,..,,..,,,,,,,.,,.,,,,,.,
#TTVMALAYOHR4B2ZHK63M2CHWZD6MDF34IGCJUQNDKBZPBEQUINBCVAEFIMT2CNTGMFA3Z2QGA7SC2
#\\\|LCMR2LAPMDYWKCCSL3CVR6N4H25IAU336UOVPNASFI7YM5UZLTJ \ / AMOS7 \ YOURUM ::
#\[7]GAV7B5OMVIJMFZSQZMK5NWYYSKGFVGLX4JS3Q5VQCBHA2A6JYGCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
