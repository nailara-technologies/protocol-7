package AMOS7::deps::venv;
our $VERSION = qw| AMOS7::deps::venv-VERSION.S2KU4IY |;

## profile 'venv:' entries [ .deps/profiles.yaml ] : per-user python        ##
## environments on uv-managed interpreters. probe_venv never installs or    ##
## writes bytecode ; install_venv creates or completes an environment as    ##
## its target user. a broken environment is moved aside until the new one   ##
## passes its package and runtime checks. a 'check_only' entry names a hand ##
## managed environment [ conda .. ] : probed, never installed               ##

use v5.32.0;
use strict;
use warnings;
use English;
use File::Spec;
use File::Basename qw| basename |;
use File::Path     qw| remove_tree |;
use Exporter       qw| import |;

our @EXPORT_OK = qw| probe_venv install_venv |;

## the common state also carries the resolved runtime environment for later ##
## callers [ os-pkg and zenki ] ; pending names map directly to install     ##
## steps                                                                    ##
sub _base_state {
    my ( $entry, $opts ) = @_;
    $opts //= {};

    return {
        'label'   => 'venv',
        'ok'      => 0,
        'detail'  => 'not a venv entry',
        'pending' => []
        }
        if ref $entry ne qw| HASH |;

    my $path = $entry->{'path'} // '';
    my $base = {
        'label'   => length $path ? $path : 'venv',
        'ok'      => 0,
        'pending' => [],
        'entry'   => $entry,
    };
    return { %{$base}, 'detail' => 'venv path missing' }
        if not length $path or $path =~ m|[\0\n]|;

    my $python = $entry->{'python'} // '';
    return { %{$base}, 'detail' => 'python must be major.minor[.patch]' }
        if $python !~ m|\A\d+\.\d+(?:\.\d+)?\z|;

    my $user = $entry->{'user'} // '';
    my $rest = '';
    if ( $path =~ m|\A~([^/]*)(/.*)?\z| ) {
        my $named = $1;
        $rest = $2 // '';
        if ( $named =~ m|\A<(.+)>\z| ) {
            my $key = $1;
            $user = $opts->{'users'}->{$key} // '';
            return { %{$base}, 'detail' => "unresolved user [ $key ]" }
                if not length $user;
        } elsif ( length $named ) {
            return { %{$base}, 'detail' => 'path user and entry user differ' }
                if length $user and $user ne $named;
            $user = $named;
        } elsif ( not length $user ) {
            $user = ( CORE::getpwuid($EUID) )[0] // '';
        }
    } elsif ( not File::Spec->file_name_is_absolute($path) ) {
        return { %{$base}, 'detail' => 'venv path must be absolute' };
    }

    for ( 1 .. 8 ) {
        last if $user !~ m|\A<(.+)>\z|;
        my $key  = $1;
        my $next = $opts->{'users'}->{$key} // '';
        return { %{$base}, 'detail' => "unresolved user [ $key ]" }
            if not length $next or $next eq $user;
        $user = $next;
    }
    return { %{$base}, 'detail' => 'venv target user missing' }
        if not length $user;
    return { %{$base}, 'detail' => 'invalid venv target user' }
        if $user !~ m|\A[A-Za-z_][A-Za-z0-9_.-]*\$?\z|;

    my @pw = CORE::getpwnam($user);
    return { %{$base}, 'detail' => "unknown user [ $user ]" } if not @pw;
    my ( $uid, $gid, $home ) = @pw[ 2, 3, 7 ];
    return { %{$base}, 'detail' => 'root-owned venv target refused' }
        if $uid == 0;
    return { %{$base}, 'detail' => "user $user has no home" }
        if not defined $home
        or not File::Spec->file_name_is_absolute($home);

    $path = $home . $rest if length $rest or $path =~ m|\A~|;
    $path =~ s|/+\z||;
    return { %{$base}, 'detail' => 'refusing to use a home as the venv' }
        if $path eq qw| / | or $path eq $home;

    my @groups;
    if ( ref $entry->{'packages'} eq 'ARRAY' ) {
        push @groups,
            {
            'index'    => $entry->{'index'},
            'packages' => $entry->{'packages'},
            };
    }
    if ( defined $entry->{'groups'} ) {
        return { %{$base}, 'detail' => 'groups must be a list' }
            if ref $entry->{'groups'} ne 'ARRAY';
        for my $group ( @{ $entry->{'groups'} } ) {
            return { %{$base}, 'detail' => 'invalid venv package group' }
                if ref $group ne 'HASH'
                or ref( $group->{'packages'} // [] ) ne 'ARRAY';
            push @groups,
                {
                'index'    => $group->{'index'},
                'packages' => $group->{'packages'} // [],
                };
        }
    }
    for my $group (@groups) {
        for my $spec ( @{ $group->{'packages'} } ) {
            return { %{$base}, 'detail' => 'invalid package specification' }
                if not defined $spec
                or ref $spec
                or $spec !~ m|\A\s*[A-Za-z0-9][A-Za-z0-9._-]*|
                or $spec =~ m|[\0\n]|;
        }
    }

    my %env;
    if ( defined $entry->{'env'} ) {
        return { %{$base}, 'detail' => 'env must be a mapping' }
            if ref $entry->{'env'} ne 'HASH';
        for my $name ( keys %{ $entry->{'env'} } ) {
            my $value = $entry->{'env'}->{$name};
            return { %{$base}, 'detail' => 'invalid venv environment entry' }
                if $name !~ m|\A[A-Za-z_][A-Za-z0-9_]*\z|
                or ref $value
                or ( $value // '' ) =~ m|[\0\n]|;
            $value //= '';
            $value =~ s|<venv>|$path|g;
            $env{$name} = $value;
        }
    }

    ## anything but an explicit no keeps a hand managed environment safe ##
    my $check_only
        = ( $entry->{'check_only'} // '' ) !~ m{\A(?:|0|no|false)\z}i ? 1 : 0;

    return {
        %{$base},
        'check_only' => $check_only,
        'label'      => $path,
        'path'       => $path,
        'user'       => $user,
        'uid'        => $uid,
        'gid'        => $gid,
        'home'       => $home,
        'python'     => $python,
        'groups'     => \@groups,
        'check'      => $entry->{'check'} // '',
        'env'        => \%env,
    };
}

sub _pending {
    my ( $state, $step ) = @_;
    return if $state->{'check_only'};    ## nothing to repair ##
    push @{ $state->{'pending'} }, $step
        if not grep { $ARG eq $step } @{ $state->{'pending'} };
    return;
}

sub _output_detail {
    my ($output) = @_;
    my @lines = grep {length} map { $ARG =~ s{^\s+|\s+$}{}gr }
        split m|\n|, $output // '';
    my $detail = @lines ? $lines[-1] : 'command failed';
    return
        length($detail) > 240 ? substr( $detail, 0, 237 ) . '...' : $detail;
}

## list-form throughout ; root crosses to the target user with runuser, a ##
## non-root caller can only operate its own environments                  ##
sub _run {
    my ( $state, $extra_env, @cmd ) = @_;
    return ( undef, 'target user differs from the caller' )
        if $EUID != 0 and $EUID != $state->{'uid'};

    my %env = (
        'HOME'    => $state->{'home'},
        'USER'    => $state->{'user'},
        'LOGNAME' => $state->{'user'},
        %{ $state->{'run_env'} // {} },
        %{$extra_env},
    );
    my @env = map {"$ARG=$env{$ARG}"} sort keys %env;
    my @wrapped
        = $EUID == 0
        ? ( 'runuser', '-u', $state->{'user'}, '--', 'env', @env, @cmd )
        : ( 'env', @env, @cmd );

    my $pid = open( my $fh, '-|' );
    return ( undef, "fork failed : $OS_ERROR" ) if not defined $pid;
    if ( $pid == 0 ) {
        open( STDERR, '>&', \*STDOUT );
        exec { $wrapped[0] } @wrapped;
        exit 127;
    }
    my $output = do { local $INPUT_RECORD_SEPARATOR; <$fh> }
        // '';
    close($fh);
    return ( $CHILD_ERROR, $output );
}

sub _dist_name {
    my ($spec) = @_;
    my ($name) = $spec =~ m|\A\s*([A-Za-z0-9][A-Za-z0-9._-]*)|;
    $name //= '';
    $name = lc $name;
    $name =~ s|[-_.]+|-|g;
    return $name;
}

## simple profile comparisons cover exact pins and bounds ; uv remains the ##
## resolver for the full requirement syntax during installation            ##
sub _version_compare {
    my ( $left, $right ) = @_;
    my @parts;
    for my $value ( $left, $right ) {
        $value = lc( $value // '' );
        $value =~ s|^v||;
        $value =~ s|\+.*$||;
        push @parts, [ $value =~ m{(\d+|[a-z]+)}g ];
    }
    my ( $a, $b ) = @parts;
    my $count = @{$a} > @{$b} ? scalar @{$a} : scalar @{$b};
    for my $index ( 0 .. $count - 1 ) {
        my $x = $a->[$index] // 0;
        my $y = $b->[$index] // 0;
        my $cmp;
        if ( $x =~ m|\A\d+\z| and $y =~ m|\A\d+\z| ) {
            $cmp = $x <=> $y;
        } else {
            $cmp = $x cmp $y;
        }
        return $cmp if $cmp;
    }
    return 0;
}

sub _requirement_matches {
    my ( $spec, $actual ) = @_;
    my $name = _dist_name($spec);
    $spec =~ s|\A\s*[A-Za-z0-9][A-Za-z0-9._-]*(?:\[[^\]]*\])?\s*||;
    $spec =~ s|;.*$||;
    return 1 if not length $spec or $spec =~ m|\A@|;

    for my $constraint ( split m|,|, $spec ) {
        $constraint =~ s{^\s+|\s+$}{}g;
        my ( $op, $wanted )
            = $constraint =~ m{\A(===|==|!=|<=|>=|<|>)\s*([^\s]+)\z};
        return 1 if not defined $op;    ## full resolution belongs to uv ##
        if ( $wanted =~ s|[.][*]\z|| ) {
            my $prefix = $actual eq $wanted
                || index( $actual, "$wanted." ) == 0;
            return 0 if $op eq '==' and not $prefix;
            return 0 if $op eq '!=' and $prefix;
            next;
        }
        if ( $op eq '==' or $op eq '===' ) {
            return 0 if $actual ne $wanted;
        } elsif ( $op eq '!=' ) {
            return 0 if $actual eq $wanted;
        } else {
            my $cmp = _version_compare( $actual, $wanted );
            return 0 if $op eq '<'  and $cmp >= 0;
            return 0 if $op eq '<=' and $cmp > 0;
            return 0 if $op eq '>'  and $cmp <= 0;
            return 0 if $op eq '>=' and $cmp < 0;
        }
    }
    return 1;
}

sub _python_matches {
    my ( $actual, $wanted ) = @_;
    my @actual = split m|[.]|, $actual // '';
    my @wanted = split m|[.]|, $wanted;
    return 0 if @actual < @wanted;
    for my $index ( 0 .. $#wanted ) {
        return 0 if $actual[$index] ne $wanted[$index];
    }
    return 1;
}

sub _metadata {
    my ( $state, @specs ) = @_;
    my $code = <<'PY';
import importlib.metadata as metadata
import re
import sys
print("python\t" + ".".join(str(part) for part in sys.version_info[:3]))
for spec in sys.argv[1:]:
    match = re.match(r"\s*([A-Za-z0-9][A-Za-z0-9._-]*)", spec)
    if not match:
        continue
    name = match.group(1)
    try:
        print("package\t" + name + "\t" + metadata.version(name))
    except metadata.PackageNotFoundError:
        print("missing\t" + name)
PY
    return _run( $state, { 'PYTHONDONTWRITEBYTECODE' => 1 },
        "$state->{'path'}/bin/python", '-B', '-c', $code, @specs );
}

## { label, ok, detail, pending => [ .. ] } for one venv: entry ##
sub probe_venv {
    my ( $entry, $opts ) = @_;
    my $state = _base_state( $entry, $opts );
    return $state if defined $state->{'detail'};

    $state->{'ok'}      = 0;
    $state->{'pending'} = [];
    $state->{'broken'}  = 0;
    delete $state->{'detail'};

    if ( not -e $state->{'path'} and not -l $state->{'path'} ) {
        _pending( $state, 'create' );
        $state->{'detail'} = "missing [ python $state->{'python'} ]";
        return $state;
    }
    if ( not -d $state->{'path'} ) {
        $state->{'broken'} = 1;
        _pending( $state, 'rebuild' );
        $state->{'detail'} = 'broken : not a directory';
        return $state;
    }
    if ( ( CORE::stat( $state->{'path'} ) )[4] != $state->{'uid'} ) {
        $state->{'broken'} = 1;
        _pending( $state, 'rebuild' );
        $state->{'detail'} = 'broken : owner differs from the target user';
        return $state;
    }

    my @libraries
        = glob "$state->{'path'}/lib/python3*/site-packages/nvidia/*/lib";
    my @ld_path = (
        @libraries,
        $state->{'env'}->{'LD_LIBRARY_PATH'} // (),
        $ENV{'LD_LIBRARY_PATH'} // ()
    );
    $state->{'run_env'} = { %{ $state->{'env'} } };
    $state->{'run_env'}->{'LD_LIBRARY_PATH'} = join( ':', @ld_path )
        if grep {length} @ld_path;

    my @specs = map { @{ $ARG->{'packages'} } } @{ $state->{'groups'} };
    if ( not -x "$state->{'path'}/bin/python" ) {
        $state->{'broken'} = 1;
        _pending( $state, 'rebuild' );
        $state->{'detail'} = 'broken : python interpreter unavailable';
        return $state;
    }

    my ( $status, $output ) = _metadata( $state, @specs );
    if ( not defined $status or $status != 0 ) {
        $state->{'broken'} = 1;
        _pending( $state, 'rebuild' );
        $state->{'detail'} = 'broken : ' . _output_detail($output);
        return $state;
    }

    my ( $actual, %installed, %missing );
    for my $line ( split m|\n|, $output ) {
        my @field = split m|\t|, $line, -1;
        $actual = $field[1] if $field[0] eq 'python' and @field >= 2;
        $installed{ _dist_name( $field[1] ) } = $field[2]
            if $field[0] eq 'package' and @field >= 3;
        $missing{ _dist_name( $field[1] ) } = 1
            if $field[0] eq 'missing' and @field >= 2;
    }
    $actual //= '';
    if ( not _python_matches( $actual, $state->{'python'} ) ) {
        $state->{'broken'} = 1;
        _pending( $state, 'rebuild' );
        $state->{'detail'}
            = "python $actual does not match $state->{'python'}";
        return $state;
    }

    my @package_issues;
    for my $spec (@specs) {
        my $name = _dist_name($spec);
        if ( $missing{$name} or not exists $installed{$name} ) {
            push @package_issues, "$name missing";
        } elsif ( not _requirement_matches( $spec, $installed{$name} ) ) {
            push @package_issues, "$name $installed{$name} [ wanted $spec ]";
        }
    }
    if (@package_issues) {
        _pending( $state, 'packages' );
        $state->{'detail'} = join '; ', @package_issues;
        return $state;
    }

    if ( length $state->{'check'} ) {
        my ( $check_status, $check_output )
            = _run( $state, { 'PYTHONDONTWRITEBYTECODE' => 1 },
            "$state->{'path'}/bin/python", '-B', '-c', $state->{'check'} );
        if ( not defined $check_status or $check_status != 0 ) {
            _pending( $state, 'check' );
            $state->{'detail'}
                = 'check failed : ' . _output_detail($check_output);
            return $state;
        }
    }

    $state->{'ok'}     = 1;
    $state->{'detail'} = "python $actual ; packages and check ok";
    return $state;
}

sub _remove_path {
    my ($path) = @_;
    return 1                     if not -e $path and not -l $path;
    return unlink($path) ? 1 : 0 if -l $path;
    remove_tree($path);
    return not -e $path ? 1 : 0;
}

## install one pending state, or probe and install a raw entry ##
sub install_venv {
    my ( $given, $opts ) = @_;
    $opts //= {};
    my $state
        = ref $given eq 'HASH' && exists $given->{'entry'}
        ? $given
        : probe_venv( $given, $opts );
    return $state if $state->{'ok'};
    return $state if not defined $state->{'path'};
    if ( $state->{'check_only'} ) {
        $state->{'detail'} .= ' ; check only : hand managed, not repaired';
        return $state;
    }

    my $uv = $opts->{'uv'} // $ENV{'P7_DEPS_UV'} // '/usr/local/bin/uv';
    if ( not -x $uv ) {
        $state->{'detail'} = "uv unavailable [ $uv ] : as root run "
            . "bin/p7-deps install uv [ profile 'uv' ]";
        return $state;
    }
    if ( $EUID != 0 and $EUID != $state->{'uid'} ) {
        $state->{'detail'} = 'install as the target user or root';
        return $state;
    }

    my ( $status, $output )
        = _run( $state, {}, $uv, 'python', 'install', $state->{'python'} );
    if ( not defined $status or $status != 0 ) {
        $state->{'detail'} = 'uv python install : ' . _output_detail($output);
        return $state;
    }

    my $rebuild = grep { $ARG eq 'create' or $ARG eq 'rebuild' }
        @{ $state->{'pending'} };
    my $aside = '';
    if ($rebuild) {
        if ( -e $state->{'path'} or -l $state->{'path'} ) {
            $aside = "$state->{'path'}.p7-deps-old-$PID";
            my $suffix = 0;
            $aside = "$state->{'path'}.p7-deps-old-$PID-" . ++$suffix
                while -e $aside
                or -l $aside;
            if ( not rename( $state->{'path'}, $aside ) ) {
                $state->{'detail'} = "cannot move old venv aside : $OS_ERROR";
                return $state;
            }
        }

        ( $status, $output )
            = _run( $state, {}, $uv, 'venv', '--python', $state->{'python'},
            '--python-preference', 'only-managed', $state->{'path'} );
        if ( defined $status and $status == 0 ) {
            for my $group ( @{ $state->{'groups'} } ) {
                my @packages = @{ $group->{'packages'} };
                next if not @packages;
                my @index
                    = defined $group->{'index'}
                    && length $group->{'index'}
                    ? ( '--extra-index-url', $group->{'index'} )
                    : ();
                ( $status, $output )
                    = _run( $state, {}, $uv, 'pip', 'install', '--python',
                    "$state->{'path'}/bin/python", @index, @packages );
                last if not defined $status or $status != 0;
            }
        }
    } else {
        $status = 0;
        for my $group ( @{ $state->{'groups'} } ) {
            my @packages = @{ $group->{'packages'} };
            next if not @packages;
            my @index
                = defined $group->{'index'} && length $group->{'index'}
                ? ( '--extra-index-url', $group->{'index'} )
                : ();
            ( $status, $output )
                = _run( $state, {}, $uv, 'pip', 'install', '--python',
                "$state->{'path'}/bin/python", @index, @packages );
            last if not defined $status or $status != 0;
        }
    }

    my $result;
    if ( not defined $status or $status != 0 ) {
        $state->{'detail'} = 'uv install : ' . _output_detail($output);
    } else {
        $result = probe_venv( $state->{'entry'}, $opts );
        $state->{'detail'} = $result->{'detail'};
    }

    if ( not defined $result or not $result->{'ok'} ) {
        if ( length $aside ) {
            my $removed  = _remove_path( $state->{'path'} );
            my $restored = $removed && rename( $aside, $state->{'path'} );
            $state->{'detail'}
                .= $restored
                ? ' ; old venv restored'
                : ' ; old venv retained at ' . $aside;
        }
        $state->{'ok'} = 0;
        return $state;
    }

    if ( length $aside and not _remove_path($aside) ) {
        $result->{'detail'} .= " ; old venv retained at $aside";
    }
    $result->{'installed'} = 1;
    return $result;
}

1;

#,,..,.,,,.,,,.,,,.,,,,.,,.,,,...,.,,,,,,,.,,,..,,...,...,...,..,,,..,,,,,.,.,
#TMHUHU2Y6NY2PJOMMYAKVDOAQ423LINEEYHBVJUDH6RCWRAFBGG24QNDSZOASJZ46NNQROET2OPIY
#\\\|QISCKMYV5XJ27S6BFEEWLTC67XRKOBXAEDEFMXM5EZATKPHLFQQ \ / AMOS7 \ YOURUM ::
#\[7]R6IRMFON6YHM275WIDJKVQQSABIUU7O6DSYRWK4E5Q3HP6PMCUBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
