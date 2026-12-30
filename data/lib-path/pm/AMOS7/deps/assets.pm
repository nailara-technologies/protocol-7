package AMOS7::deps::assets;
our $VERSION = qw| AMOS7::deps::assets-VERSION.NEZ5WFQ |;

## profile 'assets:' entries [ .deps/profiles.yaml ] : repo files installed ##
## system-wide by bin/p7-deps install, checked by bin/p7-deps check         ##
##                                                                          ##
##   copy <repo path> <target dir>   a file or a whole tree, into the dir   ##
##        a differing firefox policies.json or tmux.conf is kept once as    ##
##        .before-protocol-7, with a warning                                ##
##   alternative <name> <path>       debian update-alternatives --set       ##
##   release <path> <url> <arch>=<sha256> ..   one binary of a pinned       ##
##        release tarball [ <arch> in the url is replaced ] ; a working     ##
##        binary at <path> is kept, whatever its version                    ##
##   release-tree <link> <dir> <url> <arch>=<sha256> ..   a pinned release  ##
##        tarball unpacked whole into <dir> [ its top dir stripped : libs   ##
##        and data stay beside the binary ], <link> points to the binary    ##
##        <dir>/<link name> ; a working <link> is kept                      ##
##   fetch <path> <url> <sha256>     one pinned file, checksum verified ;   ##
##        <path> may start with ~<user-key>/ [ system-user-map key ] : the  ##
##        file and the dirs made for it then belong to that user            ##
##                                                                          ##
## only missing or differing files are written ; a font target runs         ##
## fc-cache once afterwards, a chrony target restarts a running chrony,     ##
## an sshd drop-in is checked with sshd -t, then a running sshd reloads     ##

use v5.32.0;
use strict;
use warnings;
use English;
use File::Spec;
use File::Find    qw| find |;
use File::Path    qw| make_path |;
use File::Copy    qw| copy |;
use File::Compare qw| compare |;
use File::Temp    qw| tempdir |;
use Digest::SHA   ();             ## published release checksums are sha256 ##
use POSIX         ();
use File::Basename qw| dirname basename |;
use Exporter       qw| import |;

our @EXPORT_OK = qw| asset_state install_asset |;

use constant TRUE  => 5;
use constant FALSE => 0;

## the sshd check and reload [ package variables : a test sets fakes ] ##
our $SSHD        = qw| /usr/sbin/sshd |;
our @SSHD_RELOAD = qw| systemctl try-reload-or-restart ssh |;
our $ROOT_KEYS   = qw| /root/.ssh/authorized_keys |;

## the sudoers check [ package variable : a test sets a fake ] ##
our $VISUDO = qw| /usr/sbin/visudo |;

## drop-ins these assets replace : the earlier name of the keepalive, and ##
## the baseline servers got by hand [ 2026-10-12 ] -- that one only when  ##
## its settings are exactly the known ones and both p7 drop-ins are in    ##
## place                                                                  ##
my @SSHD_RETIRED = qw| p7-keepalive.conf |;
my %SSHD_HAND    = (
    '10-p7-keys-only.conf' => join( "\n",
        'PermitRootLogin prohibit-password',
        'PasswordAuthentication no',
        'KbdInteractiveAuthentication no',
        'ClientAliveInterval 77' )
);
my @SSHD_TAKEOVER_NEEDS = qw| 05-p7-keys-only.conf 05-p7-keepalive.conf |;
my @SSHD_AUTH           = qw| permitrootlogin passwordauthentication
    kbdinteractiveauthentication |;

## [ { src, dst } .. ] for one copy entry ##
sub copy_pairs {
    my ( $root, $src_rel, $dst_dir ) = @ARG;
    my $src = File::Spec->catfile( $root, $src_rel );
    return [] if not -e $src;
    my $top = File::Spec->catfile( $dst_dir, basename($src) );
    return [ { 'src' => $src, 'dst' => $top } ] if -f $src;
    my @pairs;
    find(
        {   'no_chdir' => 1,
            'wanted'   => sub {
                return if not -f $File::Find::name;
                my $rel = File::Spec->abs2rel( $File::Find::name, $src );
                push @pairs,
                    {
                    'src' => $File::Find::name,
                    'dst' => File::Spec->catfile( $top, $rel )
                    };
            }
        },
        $src
    );
    return [ sort { $a->{'dst'} cmp $b->{'dst'} } @pairs ];
}

sub current_alternative {
    my ($name) = @ARG;
    my $value = '';
    open( my $fh, '-|', qw| update-alternatives --query |, $name )
        or return '';
    while (<$fh>) { $value = $1 if m|^Value:\s*(\S+)| }
    close($fh);
    return $value;
}

## runs and answers --version ##
sub binary_works {
    my ($path) = @ARG;
    return 0 if not -f $path                     or not -x _;
    open( my $fh, '-|', $path, qw| --version | ) or return 0;
    my @out = <$fh>;
    return close($fh) && @out ? 1 : 0;
}

sub release_state {
    my ( $dst, $url, @sums ) = @ARG;
    my %state = (
        'label'   => $dst,
        'ok'      => 0,
        'kind'    => 'release',
        'pending' => []
    );
    return { %state, 'detail' => 'release target must be absolute' }
        if not File::Spec->file_name_is_absolute($dst);
    return { %state, 'ok' => 1, 'detail' => 'present and working' }
        if binary_works($dst);
    my %sum  = map { split( m|=|, $ARG, 2 ) } @sums;
    my $arch = ( POSIX::uname() )[4];
    return { %state, 'detail' => "no pinned release for $arch" }
        if ( $sum{$arch} // '' ) !~ m|\A[0-9a-f]{64}\z|;
    $url =~ s|<arch>|$arch|g;
    return {
        %state,
        'detail'  => -e $dst ? 'present but not working' : 'missing',
        'url'     => $url,
        'sha256'  => $sum{$arch},
        'pending' => [$url],
    };
}

## download, verify, unpack the one member, move into place ; failures ##
## leave the target untouched and explain themselves in detail         ##
sub install_release {
    my ($state) = @ARG;
    my $fail = sub { $state->{'detail'} = shift; return ( 0, 0 ) };
    my ( $dst, $url ) = @{$state}{qw| label url |};
    return $fail->( $state->{'detail'} ) if not defined $url;

    my $work = tempdir( 'p7-deps-XXXXXXXX', 'TMPDIR' => 1, 'CLEANUP' => 1 );
    my $archive = File::Spec->catfile( $work, 'release.tar.gz' );
    system( qw| curl -fsSL --proto =https -o |, $archive, $url ) == 0
        or return $fail->("download failed [ $url ]");
    my $sum = Digest::SHA->new(256)->addfile( $archive, 'b' )->hexdigest;
    return $fail->('checksum mismatch') if $sum ne $state->{'sha256'};

    ## <name>-<arch>-..tar.gz holds <name>-<arch>-../<binary> ##
    my $member = basename( $url, qw| .tar.gz | ) . '/' . basename($dst);
    system( qw| tar -xzf |, $archive, qw| -C |, $work,
        qw| --no-same-owner |, $member ) == 0
        or return $fail->("unpack failed [ $member ]");

    make_path( dirname($dst), { 'mode' => 0755 } );
    my $staged = "$dst.p7-deps-new-$PID";
    my $placed
        = copy( File::Spec->catfile( $work, $member ), $staged )
        && chmod( 0755, $staged )
        && binary_works($staged)
        && rename( $staged, $dst );
    if ( not $placed ) {
        unlink($staged);
        return $fail->("cannot install a working binary at $dst");
    }
    return ( 1, 1 );
}

## a release tarball for this arch : ( url, sha256 ) or ( undef, detail ) ##
sub _pinned_for_arch {
    my ( $url, @sums ) = @ARG;
    my %sum  = map { split( m|=|, $ARG, 2 ) } @sums;
    my $arch = ( POSIX::uname() )[4];
    return ( undef, "no pinned release for $arch" )
        if ( $sum{$arch} // '' ) !~ m|\A[0-9a-f]{64}\z|;
    $url =~ s|<arch>|$arch|g;
    return ( $url, $sum{$arch} );
}

## curl into a file, then sha256 : returns an error text or undef ##
sub _download_verified {
    my ( $url, $file, $sha256 ) = @ARG;
    system( qw| curl -fsSL --proto =https -o |, $file, $url ) == 0
        or return "download failed [ $url ]";
    my $sum = Digest::SHA->new(256)->addfile( $file, 'b' )->hexdigest;
    return $sum eq $sha256 ? undef : "checksum mismatch [ $url ]";
}

sub release_tree_state {
    my ( $link, $dir, $url, @sums ) = @ARG;
    my %state = (
        'label'   => $link,
        'ok'      => 0,
        'kind'    => 'release-tree',
        'pending' => []
    );
    return { %state, 'detail' => 'release-tree paths must be absolute' }
        if not File::Spec->file_name_is_absolute($link)
        or not File::Spec->file_name_is_absolute($dir);
    return { %state, 'ok' => 1, 'detail' => 'present and working' }
        if binary_works($link);
    my ( $pinned, $sha256 ) = _pinned_for_arch( $url, @sums );
    return { %state, 'detail' => $sha256 } if not defined $pinned;
    return {
        %state,
        'detail'  => -e $link ? 'present but not working' : 'missing',
        'dir'     => $dir,
        'url'     => $pinned,
        'sha256'  => $sha256,
        'pending' => [$pinned],
    };
}

## download, verify, unpack beside <dir>, swap it in, then the link ##
sub install_release_tree {
    my ($state) = @ARG;
    my $fail = sub { $state->{'detail'} = shift; return ( 0, 0 ) };
    my ( $link, $dir, $url ) = @{$state}{qw| label dir url |};
    return $fail->( $state->{'detail'} ) if not defined $url;

    my $work = tempdir( 'p7-deps-XXXXXXXX', 'TMPDIR' => 1, 'CLEANUP' => 1 );
    my $archive = File::Spec->catfile( $work, 'release.tar.gz' );
    my $error   = _download_verified( $url, $archive, $state->{'sha256'} );
    return $fail->($error) if defined $error;

    make_path( dirname($dir), { 'mode' => 0755 } );
    my $staged = "$dir.p7-deps-new-$PID";
    make_path( $staged, { 'mode' => 0755 } );
    if (system( qw| tar -xzf |, $archive, qw| -C |, $staged,
            qw| --no-same-owner --strip-components=1 | ) != 0
        or not binary_works( File::Spec->catfile( $staged, basename($link) ) )
    ) {
        system( qw| rm -rf --one-file-system |, $staged );
        return $fail->(
            "unpacked release has no working ${\ basename($link)}");
    }
    my $aside = "$dir.p7-deps-old-$PID";
    rename( $dir, $aside ) if -e $dir;
    if ( not rename( $staged, $dir ) ) {
        rename( $aside, $dir ) if -e $aside;
        system( qw| rm -rf --one-file-system |, $staged );
        return $fail->("cannot move the release into $dir");
    }
    system( qw| rm -rf --one-file-system |, $aside ) if -e $aside;

    make_path( dirname($link), { 'mode' => 0755 } );
    my $target   = File::Spec->catfile( $dir, basename($link) );
    my $new_link = "$link.p7-deps-new-$PID";
    unlink($new_link);
    my $placed = symlink( $target, $new_link ) && rename( $new_link, $link );
    if ( not $placed or not binary_works($link) ) {
        unlink($new_link);
        return $fail->("cannot link a working binary at $link");
    }
    return ( 1, 1 );
}

## ~<key>/rest -> ( path, user ) ; a plain path -> ( path, undef ) ##
sub _user_path {
    my ( $path, $opts ) = @ARG;
    return ( $path, undef ) if $path !~ m|\A~<([\w.-]+)>(/.*)\z|;
    my ( $key, $rest ) = ( $1, $2 );
    my $user = ( $opts->{'users'} // {} )->{$key} // '';
    return ( undef, "unresolved user [ $key ]" ) if not length $user;
    my $home = ( CORE::getpwnam($user) )[7];
    return ( undef,        "unknown user [ $user ]" ) if not defined $home;
    return ( "$home$rest", $user );
}

sub _file_sha256 {
    my ($file) = @ARG;
    return '' if not -f $file;
    return Digest::SHA->new(256)->addfile( $file, 'b' )->hexdigest;
}

sub fetch_state {
    my ( $opts, $dst, $url, $sha256 ) = @ARG;
    my %state = (
        'label'   => $dst,
        'ok'      => 0,
        'kind'    => 'fetch',
        'pending' => []
    );
    return { %state, 'detail' => 'fetch needs a sha256' }
        if ( $sha256 // '' ) !~ m|\A[0-9a-f]{64}\z|;
    my ( $path, $user ) = _user_path( $dst, $opts );
    return { %state, 'detail' => $user } if not defined $path;
    return { %state, 'detail' => 'fetch target must be absolute' }
        if not File::Spec->file_name_is_absolute($path);
    return { %state, 'ok' => 1, 'detail' => 'present, checksum ok' }
        if _file_sha256($path) eq $sha256;
    return {
        %state,
        'detail'  => -e $path ? 'present, checksum differs' : 'missing',
        'path'    => $path,
        'user'    => $user,
        'url'     => $url,
        'sha256'  => $sha256,
        'pending' => [$url],
    };
}

## download beside the target, verify, rename ; a user target gets the file ##
## and every dir made for it                                                ##
sub install_fetch {
    my ($state) = @ARG;
    my $fail = sub { $state->{'detail'} = shift; return ( 0, 0 ) };
    my ( $path, $user ) = @{$state}{qw| path user |};
    return $fail->( $state->{'detail'} ) if not defined $path;
    my ( $uid, $gid ) = ( -1, -1 );
    if ( defined $user ) {
        ( $uid, $gid ) = ( CORE::getpwnam($user) )[ 2, 3 ];
        return $fail->("unknown user [ $user ]") if not defined $uid;
    }
    my @made = make_path( dirname($path), { 'mode' => 0755 } );
    CORE::chown( $uid, $gid, @made ) if defined $user and @made;
    my $staged = "$path.p7-deps-new-$PID";
    my $error
        = _download_verified( $state->{'url'}, $staged, $state->{'sha256'} );
    if ( defined $error ) {
        unlink($staged);
        return $fail->($error);
    }
    chmod( 0644, $staged );
    CORE::chown( $uid, $gid, $staged ) if defined $user;
    if ( not rename( $staged, $path ) ) {
        unlink($staged);
        return $fail->("cannot write $path");
    }
    return ( 1, 1 );
}

## { label, ok, detail, pending => [ .. ] } for one assets: entry ##
sub asset_state {
    my ( $root, $entry, $opts ) = @ARG;
    my ( $kind, @arg ) = split( m|\s+|, $entry );
    $kind //= '';
    if ( $kind eq 'copy' and @arg == 2 ) {
        my $pairs = copy_pairs( $root, @arg );
        return {
            'label'   => $arg[0],
            'ok'      => 0,
            'detail'  => 'source missing in the repo',
            'pending' => []
            }
            if not @{$pairs};
        my @pending = grep {
            not -f $ARG->{'dst'}
                or compare( $ARG->{'src'}, $ARG->{'dst'} )
                != 0
        } @{$pairs};
        return {
            'label'   => $arg[0],
            'ok'      => @pending ? 0 : 1,
            'detail'  => $arg[1],
            'kind'    => 'copy',
            'pending' => \@pending,
        };
    }
    if ( $kind eq 'alternative' and @arg == 2 ) {
        my $ok = current_alternative( $arg[0] ) eq $arg[1] ? 1 : 0;
        return {
            'label'   => $arg[0],
            'ok'      => $ok,
            'detail'  => basename( dirname( $arg[1] ) ),
            'kind'    => 'alternative',
            'name'    => $arg[0],
            'path'    => $arg[1],
            'pending' => $ok ? [] : [ $arg[1] ],
        };
    }
    return release_state(@arg) if $kind eq 'release' and @arg >= 3;
    return release_tree_state(@arg)
        if $kind eq 'release-tree' and @arg >= 4;
    return fetch_state( $opts // {}, @arg )
        if $kind eq 'fetch' and @arg == 3;
    return {
        'label'   => $entry,
        'ok'      => 0,
        'detail'  => 'unknown assets entry',
        'pending' => []
    };
}

## the settings of a drop-in : no comments, no blank lines ##
sub sshd_settings {
    my $path = shift;
    open( my $fh, '<', $path ) or return undef;
    my @lines = grep { m|\S| and not m|\A\s*#| } <$fh>;
    close($fh);
    s|\s+\z|| foreach @lines;
    return join "\n", @lines;
}

## sshd -T : the login settings in effect [ undef when it cannot tell ] ##
sub sshd_auth_now {
    open( my $fh, '-|', $SSHD, qw| -T | ) or return undef;
    my %have;
    while ( my $line = <$fh> ) {
        $have{ lc $1 } = $2 if $line =~ m|\A(\S+)\s+(.*?)\s*\z|;
    }
    close($fh);
    return undef if $CHILD_ERROR != 0;
    return join ' ', map { $have{$ARG} // '-' } @SSHD_AUTH;
}

## a password ban without a key locks root out : a keys-only drop-in needs ##
## a key for root first                                                    ##
sub sshd_keys_only_safe {
    my ($pending) = @ARG;
    return 1 if not grep { $ARG->{'dst'} =~ m|keys-only[^/]*\z| } @{$pending};
    open( my $fh, '<', $ROOT_KEYS ) or return 0;
    my $keys = grep {m{\A\s*(?:ssh-|ecdsa-|sk-)}} <$fh>;
    close($fh);
    return $keys ? 1 : 0;
}

## after the drop-ins are written : retire the earlier ones, check, reload. ##
## any failed check puts back what was there ; returns ok                   ##
sub sshd_settle {
    my ( $dir, $written ) = @ARG;
    my %restore;    ## path -> content of a file taken away ##
    my $undo = sub {
        CORE::unlink( @{$written} );
        foreach my $path ( keys %restore ) {
            open( my $fh, '>', $path ) or next;
            print {$fh} $restore{$path};
            close($fh);
            chmod( 0644, $path );
        }
        return 0;
    };
    my $take = sub {
        my $path = shift;
        open( my $fh, '<', $path ) or return;
        local $INPUT_RECORD_SEPARATOR = undef;
        $restore{$path} = <$fh>;
        close($fh);
        CORE::unlink($path);
        return;
    };
    my $before = sshd_auth_now();
    $take->("$dir/$ARG") foreach grep { -f "$dir/$ARG" } @SSHD_RETIRED;
    if ( not grep { not -f "$dir/$ARG" } @SSHD_TAKEOVER_NEEDS ) {
        foreach my $name ( sort keys %SSHD_HAND ) {
            my $have = sshd_settings("$dir/$name") // next;
            $take->("$dir/$name") if $have eq $SSHD_HAND{$name};
        }
    }
    return $undo->() if system( $SSHD, qw| -t | ) != 0;
    ## taking a hand-made file away must not change who may log in ##
    my $after = sshd_auth_now();
    return $undo->()
        if %restore
        and defined $before
        and ( $after // '' ) ne $before;
    _run_asset_command( FALSE, TRUE, @SSHD_RELOAD );
    return 1;
}

## child output captured : quiet successful alternatives, systemctl's exact ##
## chroot notice filtered, anything left framed                             ##
## [ all failures are warn rows ]                                           ##
sub _run_asset_command {
    my ( $quiet_success, $chroot_filter, @cmd ) = @ARG;
    my $pid = open( my $fh, '-|' ) // return 127;
    if ( $pid == 0 ) {
        open( STDERR, '>&', \*STDOUT );
        { exec { $cmd[0] } @cmd };
        POSIX::_exit(127);
    }
    my @output = <$fh>;
    close($fh);
    my $exit = $CHILD_ERROR == -1 ? 127 : $CHILD_ERROR >> 8;
    return $exit if $exit == 0 and $quiet_success;

    my @lines = grep {length} split m{[\r\n]+}, join( '', @output );
    @lines
        = grep { not m|\ARunning in chroot, ignoring command '[^']+'\z| }
        @lines
        if $chroot_filter;
    if (@lines) {
        require AMOS7::TERM::Frame;
        print AMOS7::TERM::Frame::frame_status_row( $cmd[0], $ARG,
            { qw| level | => $exit == 0 ? qw| value | : qw| warn | } ),
            "\n"
            foreach @lines;
    }
    return $exit;
}

## a hand-made config is kept once before the managed one lands ##
sub previous_config_aside {
    my ($pair) = @ARG;
    return 1
        if $pair->{'dst'}
        !~ m{/etc/(?:firefox/policies/policies\.json|tmux\.conf)\z};
    my $aside = $pair->{'dst'} . qw| .before-protocol-7 |;
    return 1 if not -f $pair->{'dst'} or -e $aside;
    rename( $pair->{'dst'}, $aside )  or return 0;
    require AMOS7::TERM::Frame;
    print AMOS7::TERM::Frame::frame_status_row(
        $pair->{'dst'},
        'previous config kept',
        { 'detail' => $aside, 'level' => qw| warn | }
        ),
        "\n";
    return 1;
}

## install one pending state ; returns ( ok, written files, font dirs ) ##
sub install_asset {
    my ($state) = @ARG;
    my ( %font_dirs, $written );
    $written = 0;
    if ( ( $state->{'kind'} // '' ) eq 'copy' ) {
        return ( 0, 0 ) if not sshd_keys_only_safe( $state->{'pending'} );
        foreach my $pair ( @{ $state->{'pending'} } ) {
            make_path( dirname( $pair->{'dst'} ), { 'mode' => 0755 } );
            return ( 0, $written ) if not previous_config_aside($pair);
            copy( $pair->{'src'}, $pair->{'dst'} ) or return ( 0, $written );
            chmod( 0644, $pair->{'dst'} );
            $written++;
            $font_dirs{ dirname( $pair->{'dst'} ) } = 1
                if $pair->{'dst'} =~ m|/fonts/|;
        }
        system( qw| fc-cache -f |, $ARG ) foreach sort keys %font_dirs;
        ## a sudoers drop-in : 0440, the whole sudoers checked -- a broken ##
        ## one is taken back at once, sudo must never stop working         ##
        my @sudoers = grep { $ARG->{'dst'} =~ m|/etc/sudoers\.d/[^/]+\z| }
            @{ $state->{'pending'} };
        if (@sudoers) {
            chmod( 0440, $ARG->{'dst'} ) foreach @sudoers;
            if ( -x $VISUDO and system( $VISUDO, qw| -c -q | ) != 0 ) {
                CORE::unlink( map { $ARG->{'dst'} } @sudoers );
                return ( 0, $written - @sudoers );
            }
        }
        ## the package started it with its own sources only ; a stopped one ##
        ## stays stopped, in a chroot nothing happens                       ##
        _run_asset_command( FALSE, TRUE, qw| systemctl try-restart chrony | )
            if grep { $ARG->{'dst'} =~ m|\A/etc/chrony/| }
            @{ $state->{'pending'} };
        ## an sshd drop-in : the whole config checked first -- a broken one ##
        ## is taken back, never left for the next sshd start to lock out ;  ##
        ## a stopped sshd stays stopped, in a chroot nothing happens        ##
        my @sshd
            = grep { $ARG->{'dst'} =~ m|/etc/ssh/sshd_config\.d/[^/]+\z| }
            @{ $state->{'pending'} };
        if ( @sshd and -x $SSHD ) {
            return ( 0, $written - @sshd )
                if not sshd_settle(
                dirname( $sshd[0]{'dst'} ),
                [ map { $ARG->{'dst'} } @sshd ]
                );
        }
        return ( 1, $written );
    }
    return install_release($state)
        if ( $state->{'kind'} // '' ) eq 'release';
    return install_release_tree($state)
        if ( $state->{'kind'} // '' ) eq 'release-tree';
    return install_fetch($state) if ( $state->{'kind'} // '' ) eq 'fetch';
    if ( ( $state->{'kind'} // '' ) eq 'alternative' ) {
        return ( 0, 0 ) if not -e $state->{'path'};
        my $exit
            = _run_asset_command( TRUE, FALSE,
            qw| update-alternatives --set |,
            $state->{'name'}, $state->{'path'} );
        return ( $exit == 0 ? 1 : 0, 1 );
    }
    return ( 0, 0 );
}

1;

#,,,,,.,.,..,,,..,,.,,,.,,,,.,,.,,,,.,,.,,.,.,..,,...,...,.,,,..,,,..,,,.,,.,,
#FOXJC4AN3ACE2OVP4V7VCAVQJGUELQJGERNFGZ6VLB5MKUZ36PCYVKWYJV6377YQP3YT72YDGK7UI
#\\\|KZJJZ7UQBZJWKGMNBOFEIL4I25G5AI6VUYVXBLX4KO7RPYSLYCL \ / AMOS7 \ YOURUM ::
#\[7]C7N2GQENFNEH6IO2SG3OAUACL5FKIXAO7HSMH4A47IQ22T3RI2DQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
