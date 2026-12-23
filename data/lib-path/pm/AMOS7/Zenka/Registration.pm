package AMOS7::Zenka::Registration;
our $VERSION = qw| AMOS7::Zenka::Registration-VERSION.IF57T7A |;

use v5.32;
use strict;
use warnings;
use English;

use Cwd   qw| abs_path |;
use Errno qw| EEXIST |;
use Fcntl qw| O_WRONLY O_CREAT O_EXCL |;
use File::Spec;
use File::Temp qw| tempfile |;

use Exporter;
use base qw| Exporter |;

use AMOS7::Config         qw| normalize_lines |;
use AMOS7::Config::Reader ();

our @EXPORT_OK
    = qw| check register reformat route_declarations unified_diff |;

my $tmp_sequence = 0;

sub check {
    my ( $name, $opts ) = @ARG;
    return _plan( $name, $opts, 0 );
}

## the baseline : every access.cmd.* grant line of the cube's access.zenki  ##
## rewritten by the defined rules [ base.sort order, the file's wrapping ]  ##
## keys, comments between entries and the signature stay. a grant line with ##
## a comment inside is skipped and listed. write = FALSE : read only both   ##
## cube access files by default : access.zenki and access.users             ##
sub reformat {
    my ( $opts, $write ) = @ARG;
    $opts //= {};
    my $default = not defined $opts->{'files'};
    my @files   = @{ $opts->{'files'} // [qw| access.zenki access.users |] };
    my $total;
    foreach my $file (@files) {
        die "unknown access file '$file'\n"
            if $file !~ m{^access\.(?:zenki|users)$};
        ## the default pair : a tree without one of them is not an error ##
        next
            if $default
            and not -f File::Spec->catfile( _root( $opts->{'root'} ),
            'cfg', 'zenki', 'cube', $file );
        my $plan = _reformat_file( $opts, $write, $file );
        if ( not $total ) { $total = $plan; $total->{'files'} = [] }
        else {
            push $total->{$_}->@*, $plan->{$_}->@*
                for qw| skipped differ changes |;
            $total->{'lines'} += $plan->{'lines'};
        }
        push $total->{'files'}->@*, $file;
    }
    return $total;
}

sub _reformat_file {
    my ( $opts, $write, $file ) = @ARG;
    my $root = _root( $opts->{'root'} );
    my $path = File::Spec->catfile( $root, 'cfg', 'zenki', 'cube', $file );
    die "missing cfg/zenki/cube/$file\n" if not -f $path;
    my $before  = _read_text($path);
    my @lines   = _lines($before);
    my $records = normalize_lines( \@lines, { 'descr' => 0 } );
    my ( %wanted, @skipped, @differ );

    foreach my $record (@$records) {
        next if not defined $record->{'text'};
        my ( $key, $value ) = split m|=|, $record->{'text'}, 2;
        next if not defined $value;
        $key =~ s|\s+||g;
        next if $key !~ m|^access\.cmd\.|;
        my @raw = @lines[ $record->{'first'} - 1 .. $record->{'line'} - 1 ];
        if ( grep {m|\s#|} @raw ) {
            push @skipped, "$file : $key";
            next;
        }
        $wanted{$key} = [ _tokens($value) ];
    }
    my $after = _set_config_tokens( $before, \%wanted );
    ## which grant lines change : compared per key on the rewritten text ##
    if ( $after ne $before ) {
        my %old = _record_texts($before);
        my %new = _record_texts($after);
        @differ = map {"$file : $_"}
            grep { ( $old{$_} // '' ) ne ( $new{$_} // '' ) }
            sort keys %wanted;
    }
    my $plan = {
        'root'    => $root,
        'path'    => $path,
        'lines'   => scalar keys %wanted,
        'skipped' => \@skipped,
        'differ'  => \@differ,
        'changes' => [],
    };
    _change( $plan, $path, $before, $after );
    _write_file( $path, $after ) if $write and $after ne $before;
    return $plan;
}

sub _record_texts {
    my @lines = _lines(shift);
    my %text;
    foreach my $record ( normalize_lines( \@lines, { 'descr' => 0 } )->@* ) {
        next if not defined $record->{'first'};
        my ($key) = split m|=|, $record->{'text'} // '', 2;
        next if not defined $key;
        $key =~ s|\s+||g;
        $text{$key} = join '',
            @lines[ $record->{'first'} - 1 .. $record->{'line'} - 1 ];
    }
    return %text;
}

sub register {
    my ( $name, $opts ) = @ARG;
    $opts //= {};
    my $plan = _plan( $name, $opts, 1 );
    ## -add-cmd \ -del-cmd : only the named grant lines, written at once ##
    if ( not $plan->{'narrow'} ) {
        die "cannot register '$name' : "
            . join( ' : ', $plan->{'declaration_errors'}->@* ) . "\n"
            if $plan->{'declaration_errors'}->@*;
        ## a full register lists its changes, writes only with apply ##
        if ( not $opts->{'apply'} ) {
            $plan->{'applied'} = 0;
            return $plan;
        }
    }
    _write_file( $_->{'path'}, $_->{'after'} ) for $plan->{'changes'}->@*;
    $plan->{'applied'} = 1;
    return $plan;
}

sub route_declarations {
    my ( $root, $name ) = @ARG;
    return _scan_routes( _root($root), $name );
}

sub _plan {
    my ( $name, $opts, $for_register ) = @ARG;
    $opts //= {};
    _valid_name($name);
    my $root      = _root( $opts->{'root'} );
    my $zenka_dir = File::Spec->catdir( $root, 'cfg', 'zenki', $name );
    die "zenka '$name' has no cfg/zenki/$name directory\n"
        if not -d $zenka_dir;
    die "zenka '$name' has no cfg/zenki/$name/zenka.v7\n"
        if not -f File::Spec->catfile( $zenka_dir, 'zenka.v7' );

    my $plan = {
        'name'               => $name,
        'root'               => $root,
        'places'             => [],
        'changes'            => [],
        'warnings'           => [],
        'declaration_errors' => [],
    };

    my $start_path = File::Spec->catfile( $zenka_dir, 'zenka.v7' );
    my $start_cfg  = _config( $root, "zenki/$name/zenka.v7" );
    my @declared   = _tokens( $start_cfg->get('access.cmd.usr.cube') // '' );
    die "zenka '$name' declares no access.cmd.usr.cube command list\n"
        if not @declared;
    $plan->{'declared'} = \@declared;

    my ( $outgoing, $callers, $warnings, $dynamic, $runtime )
        = _scan_routes( $root, $name );
    $plan->{'outgoing'} = $outgoing;
    $plan->{'callers'}  = $callers;
    $plan->{'warnings'} = $warnings;
    $plan->{'dynamic'}  = $runtime;
    ## runtime targets : no gap, the grant is a decision by hand ##
    push $plan->{'warnings'}->@*, "dynamic route-send target : $ARG"
        for @$runtime;
    push $plan->{'declaration_errors'}->@*, @$dynamic;

    foreach my $usr ( @{ $opts->{'usr'} // [] } ) {
        _valid_name($usr);
        die "user grants need declared commands for '$name'\n"
            if not @declared;
        die "user grant '$usr' duplicates a discovered zenka caller\n"
            if exists $callers->{$usr};
        $callers->{$usr} = [ map { _full_command( $name, $ARG ) } @declared ];
        $plan->{'explicit_usr'}->{$usr} = 1;
    }

    ## named by the admin [ beyond what the code declares ] : -grant adds a ##
    ## command this zenka may call, -caller lets another zenka or user call ##
    ## one of its commands. no wildcards, listed as by hand in the output   ##
    my @by_hand;
    foreach my $grant ( @{ $opts->{'grant'} // [] } ) {
        die "grant '$grant' : expected <zenka>.<command>, no wildcards\n"
            if $grant
            !~ m{^[a-z0-9][a-z0-9-]*(?:\[[a-z0-9-]+\])?\.[a-z0-9][a-z0-9_.-]*$};
        push @$outgoing, $grant if not grep { $ARG eq $grant } @$outgoing;
        push @by_hand,   "$name may call $grant";
    }
    foreach my $entry ( @{ $opts->{'caller'} // [] } ) {
        my ( $caller, $command ) = split m{=}, $entry, 2;
        die "caller '$entry' : expected <zenka|user>=<command>\n"
            if not defined $command
            or $command =~ m{\*};
        _valid_name($caller);
        $command = _full_command( $name, $command );
        die "caller '$entry' : $command is not "
            . "a declared command of '$name'\n"
            if $command !~ m{^\Q$name\E\.}
            or not _declared_allows( $name, \@declared, $command );
        my $list = $callers->{$caller} //= [];
        push @$list,   $command if not grep { $ARG eq $command } @$list;
        push @by_hand, "$caller may call $command";
    }
    ## -add-cmd \ -del-cmd [<name>=]<command> : edit one grant line by ##
    ## hand, without a name the zenka's own line                       ##
    my ( %add_cmd, %del_cmd );
    foreach my $pair (
        [ 'add_cmd', \%add_cmd, 'adds' ],
        [ 'del_cmd', \%del_cmd, 'removes' ]
    ) {
        my ( $option, $target, $verb ) = @$pair;
        foreach my $entry ( @{ $opts->{$option} // [] } ) {
            my ( $who, $command )
                = $entry =~ m{=}
                ? split( m{=}, $entry, 2 )
                : ( $name, $entry );
            ## <cmd>=<cmd> : a command on the left names no grant line, the ##
            ## zenka's own line is meant                                    ##
            if ( $who =~ m{[.]} ) {
                die "$entry : left of = is a zenka or user "
                    . "name, or the same command for the own line\n"
                    if $who ne $command;
                $who = $name;
            }
            _valid_name($who);
            ## a cube command is granted bare [ the cube strips 'cube.' ] ##
            $command =~ s|^cube\.(?=[A-Za-z0-9])||;
            die "$entry : expected [<name>=]<zenka>.<command> "
                . "or a bare cube command, no wildcards\n"
                if $command
                !~ m{^(?:[A-Za-z0-9][A-Za-z0-9-]*(?:\[[a-z0-9-]+\])?\.)?[a-z0-9][a-z0-9_.-]*$};
            push @{ $target->{"access.cmd.usr.$who"} }, $command;
            push @by_hand, "$verb $command [ $who ]";
        }
    }
    $plan->{'by_hand'} = \@by_hand;

    ## -add-cmd \ -del-cmd on register : the named grant lines only, ##
    ## nothing else of the plan is computed or written               ##
    if ( $for_register and ( %add_cmd or %del_cmd ) ) {
        die "-add-cmd \\ -del-cmd stand alone, "
            . "without -usr \\ -grant \\ -caller\n"
            if @{ $opts->{'usr'}    // [] }
            or @{ $opts->{'grant'}  // [] }
            or @{ $opts->{'caller'} // [] };
        return _narrow_plan( $plan, \%add_cmd, \%del_cmd );
    }

    my $auth_path
        = File::Spec->catfile( $root, 'cfg', 'zenki', 'cube', 'auth.zenki' );
    my $access_path = File::Spec->catfile( $root, 'cfg', 'zenki', 'cube',
        'access.zenki' );
    die "missing cfg/zenki/cube/auth.zenki\n"   if not -f $auth_path;
    die "missing cfg/zenki/cube/access.zenki\n" if not -f $access_path;
    my $auth_before   = _read_text($auth_path);
    my $access_before = _read_text($access_path);
    my $auth_cfg      = _config( $root, 'zenki/cube/auth.zenki' );
    my $access_cfg    = _config( $root, 'zenki/cube/access.zenki' );

    my $auth_key   = "auth.setup.usr.$name";
    my $auth_value = $auth_cfg->get($auth_key);
    my @auth_gaps;
    push @auth_gaps, "$auth_key is missing" if not defined $auth_value;
    push @auth_gaps, "$auth_key lacks :zenka:"
        if defined $auth_value
        and not grep { $ARG eq ':zenka:' } split m|[\s,]+|, $auth_value;
    my $auth_after = _add_config_tokens( $auth_before,
        { $auth_key => [qw| :zenka: |] } );
    _place( $plan, 'cube auth', 'cfg/zenki/cube/auth.zenki', \@auth_gaps );
    _change( $plan, $auth_path, $auth_before, $auth_after );

    my @access_gaps = @$dynamic;
    my $own_key     = "access.cmd.usr.$name";
    my $none_note
        = "## $own_key = [ no own grants : access.cmd.usr.* applies ]";
    my $noted = index( $access_before, $none_note ) >= 0;
    my %add;
    $add{$own_key} = $outgoing if @$outgoing;
    push @access_gaps, "$own_key is missing"
        if not defined $access_cfg->get($own_key)
        and ( @$outgoing or not $noted );
    ## grants in the file the code does not declare : named by hand ##
    if ( defined $access_cfg->get($own_key) ) {
        my %code = map { $ARG => 1 } @$outgoing;
        push $plan->{'warnings'}->@*, "by hand : $name may call $ARG"
            for grep { not $code{$ARG} }
            _tokens( $access_cfg->get($own_key) );
    }
    foreach my $command (@$outgoing) {
        next
            if _access_allows( $access_cfg, $name, $command )
            and defined $access_cfg->get("access.cmd.usr.$name");
        push @access_gaps, "access.cmd.usr.$name lacks $command";
    }

    foreach my $caller ( sort keys %$callers ) {
        my @commands = $callers->{$caller}->@*;
        my @missing;
        foreach my $command (@commands) {
            if ( $command =~ m|^\Q$name\E\.(.+)$| ) {
                if ( not _declared_allows( $name, \@declared, $command ) ) {
                    my $error = "$caller route-sends undeclared $command";
                    push $plan->{'declaration_errors'}->@*, $error;
                    push @access_gaps,                      $error;
                }
            }
            push @missing, $command
                if not _access_allows( $access_cfg, $caller, $command );
        }
        next if not @missing;
        $add{"access.cmd.usr.$caller"} = \@missing;
        push @access_gaps, "access.cmd.usr.$caller lacks $ARG" for @missing;
    }
    foreach my $key ( keys %add_cmd ) {
        my %have = map { $ARG => 1 } @{ $add{$key} // [] };
        push @{ $add{$key} }, grep { not $have{$ARG}++ } $add_cmd{$key}->@*;
    }
    my %final;
    foreach my $key ( keys %add, keys %del_cmd ) {
        my %drop = map { $ARG => 1 } @{ $del_cmd{$key} // [] };
        my %seen;
        $final{$key} = [
            grep { not $drop{$ARG} and not $seen{$ARG}++ }
                _tokens( $access_cfg->get($key) // '' ),
            @{ $add{$key} // [] }
        ];
    }
    my $access_after = _set_config_tokens( $access_before, \%final );
    if ( not @$outgoing and not defined $access_cfg->get($own_key) ) {
        $access_after
            = _insert_before_signature( $access_after, "$none_note\n" )
            if not $noted;
    } elsif ($noted) {    ## grants appeared : the note gives way ##
        $access_after =~ s{^\Q$none_note\E\n\n?}{}m;
    }
    _place( $plan, 'cube access', 'cfg/zenki/cube/access.zenki',
        \@access_gaps );
    _change( $plan, $access_path, $access_before, $access_after );

    my $v7_path   = File::Spec->catfile( $zenka_dir, 'start.cfg' );
    my $v7_before = -f $v7_path ? _read_text($v7_path) : '';
    my ( $v7_after, $v7_gaps ) = _complete_start_cfg( $name, $v7_before );
    _change( $plan, $v7_path, $v7_before, $v7_after );

    my ( $start_fh, $proposed_start );
    if ( $v7_after ne $v7_before ) {
        ( $start_fh, $proposed_start )
            = tempfile( 'p7-zenka-start-XXXXXX', TMPDIR => 1 );
        binmode( $start_fh, ':encoding(UTF-8)' );
        print {$start_fh} $v7_after;
        close $start_fh;
    }

    my $whitelist_path
        = File::Spec->catfile( $zenka_dir, 'subroutines.load-early' );
    my $whitelist_before
        = -f $whitelist_path ? _read_text($whitelist_path) : '';
    my $generated = _generated_whitelist( $root, $name, $proposed_start );
    my @loaded_ns = _loaded_namespaces( $root, $name );
    my @needed    = grep { _in_loaded_batch( $ARG, \@loaded_ns ) }
        _whitelist_entries($generated);
    my @present = _whitelist_entries($whitelist_before);
    my %present = map  { $ARG => 1 } @present;
    my @missing = grep { not $present{$ARG} } @needed;
    my @whitelist_gaps;
    push @whitelist_gaps, 'subroutines.load-early is missing'
        if not length $whitelist_before;
    push @whitelist_gaps, "subroutine not whitelisted : $ARG" for @missing;
    my $whitelist_after = $generated;

    ## an existing list only gains the missing names before its signature : ##
    ## names added by hand stay, the order of the file stays                ##
    if ( length $whitelist_before ) {
        my ( $body, $signature ) = _split_signature($whitelist_before);
        $body =~ s|\n*\z|\n|;
        $whitelist_after
            = @missing
            ? $body . join( '', map {"$ARG\n"} @missing ) . "\n" . $signature
            : $whitelist_before;
    }
    _place( $plan, 'subroutines', "cfg/zenki/$name/subroutines.load-early",
        \@whitelist_gaps, scalar(@needed) . ' generated subs' );
    _change( $plan, $whitelist_path, $whitelist_before, $whitelist_after )
        if not length($whitelist_before)
        or @missing;
    _place( $plan, 'v7-zenki', "cfg/zenki/$name/start.cfg", $v7_gaps );

    $plan->{'complete'}
        = not grep { $_->{'gaps'}->@* } $plan->{'places'}->@*;
    return $plan;
}

sub _narrow_plan {
    my ( $plan, $add_cmd, $del_cmd ) = @ARG;
    my $root        = $plan->{'root'};
    my $access_path = File::Spec->catfile( $root, 'cfg', 'zenki', 'cube',
        'access.zenki' );
    die "missing cfg/zenki/cube/access.zenki\n" if not -f $access_path;
    my $access_before = _read_text($access_path);
    my $access_cfg    = _config( $root, 'zenki/cube/access.zenki' );
    my %final;
    foreach my $key ( keys %$add_cmd, keys %$del_cmd ) {
        my %drop = map { $ARG => 1 } @{ $del_cmd->{$key} // [] };
        my %seen;
        $final{$key} = [
            grep { not $drop{$ARG} and not $seen{$ARG}++ }
                _tokens( $access_cfg->get($key) // '' ),
            @{ $add_cmd->{$key} // [] }
        ];
    }
    my $access_after = _set_config_tokens( $access_before, \%final );
    $plan->{'narrow'}   = 1;
    $plan->{'warnings'} = [];
    _place( $plan, 'cube access', 'cfg/zenki/cube/access.zenki', [],
        'grant lines : ' . join( ' ', sort keys %final ) );
    _change( $plan, $access_path, $access_before, $access_after );
    $plan->{'complete'} = 1;
    return $plan;
}

sub _place {
    my ( $plan, $id, $path, $gaps, $detail ) = @ARG;
    push $plan->{'places'}->@*,
        {
        'id'     => $id,
        'path'   => $path,
        'gaps'   => $gaps,
        'detail' => $detail,
        'ok'     => not @$gaps,
        };
}

sub _change {
    my ( $plan, $path, $before, $after ) = @ARG;
    return if $before eq $after;
    my $relative = $path;
    my $prefix   = $plan->{'root'} . '/';
    $relative =~ s|^\Q$prefix\E||;
    push $plan->{'changes'}->@*,
        {
        'path'     => $path,
        'relative' => $relative,
        'before'   => $before,
        'after'    => $after,
        'diff'     =>
            unified_diff( $before, $after, "a/$relative", "b/$relative" ),
        };
}

sub _root {
    my $root = shift // do {
        my $dir = File::Spec->catdir(
            ( File::Spec->splitpath(__FILE__) )[1],
            File::Spec->updir, File::Spec->updir, File::Spec->updir,
            File::Spec->updir, File::Spec->updir
        );
        $dir;
    };
    $root = abs_path($root) // die "registration root not found\n";
    die "registration root is not a directory [ $root ]\n" if not -d $root;
    return $root;
}

sub _valid_name {
    my $name = shift // '';
    die "invalid zenka or user name [ $name ]\n"
        if $name !~ m|^[A-Za-z0-9][A-Za-z0-9_-]*$|;
}

sub _config {
    my ( $root, $name ) = @ARG;
    return AMOS7::Config::Reader->read( $name,
        { 'root' => $root, 'host_overlay' => 0 } );
}

sub _read_text {
    my $path = shift;
    open my $fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR\n";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $text = <$fh> // '';
    close $fh;
    return $text;
}

sub _tokens {
    return grep {length} split m|\s+|, shift // '';
}

sub _full_command {
    my ( $name, $declared ) = @ARG;
    return $declared =~ m|[.]| ? $declared : "$name.$declared";
}

sub _command_matches {
    my ( $pattern, $command ) = @ARG;
    my $regex = quotemeta($pattern);
    $regex          =~ s|\\\*\\\*|.*|g;
    $regex          =~ s|\\\*|[^.]+|g;
    return $command =~ m|^$regex$|;
}

sub _declared_allows {
    my ( $name, $declared, $command ) = @ARG;
    my $short = $command;
    $short =~ s|^\Q$name\E\.||;
    foreach my $pattern (@$declared) {
        return 1
            if _command_matches( $pattern,
            $pattern =~ m|[.]| ? $command : $short );
    }
    return 0;
}

sub _access_allows {
    my ( $config, $usr, $command ) = @ARG;
    foreach my $entry ( $usr, '*' ) {
        foreach my $pattern (
            _tokens( $config->get("access.cmd.usr.$entry") // '' ) ) {
            return 1 if _command_matches( $pattern, $command );
        }
    }
    return 0;
}

sub _scan_routes {
    my ( $root, $name ) = @ARG;
    my $src_dir = File::Spec->catdir( $root, 'src' );
    opendir my $dh, $src_dir or die "cannot read $src_dir : $OS_ERROR\n";
    my @files = sort grep { -f File::Spec->catfile( $src_dir, $ARG ) }
        grep { $ARG !~ m|^\.| } readdir $dh;
    closedir $dh;

    my ( %outgoing, %callers, @warnings, @dynamic, @runtime );
    my ( %source, %template_default );
    ## every module the zenka loads sends as the zenka [ shared modules  ##
    ## too, e.g. channels.client.* in tts \ ticker \ notify \ settings ] ##
    my @loaded = _loaded_namespaces( $root, $name );
    my %shared;
    ## client modules : a prefix under this zenka's namespace that another  ##
    ## zenka names in its modules.load [ channels.client in tts ]. they run ##
    ## in the loading zenka : the owner counts their sends only when its    ##
    ## own code calls into them [ one-level callers walk ]                  ##
    my @client = grep {
        my $prefix = $ARG;
        not grep { $ARG eq $prefix or index( $prefix, "$ARG." ) == 0 }
            grep {m|[.]|}
            @loaded
    } _client_prefixes( $root, $name );
    my %client_file;
    foreach my $file (@files) {
        my ($owner) = split m|\.|, $file, 2;
        $shared{$file} = 1
            if $owner ne $name
            and grep { $file eq $ARG or index( $file, "$ARG." ) == 0 }
            @loaded;
        next
            if not $shared{$file}
            and not -d File::Spec->catdir( $root, 'cfg', 'zenki', $owner );
        $source{$file}
            = _read_text( File::Spec->catfile( $src_dir, $file ) );
        my @defaults = $source{$file}
            =~ m{<([A-Za-z0-9_.-]+)>\s*//=\s*qw\s*\|([^|]*)\|}g;
        while (@defaults) {
            my ( $key, $value ) = splice @defaults, 0, 2;
            $template_default{$key} //= $value;
        }
    }
    if (@client) {
        foreach my $file ( keys %source ) {
            my ($prefix)
                = grep { $file eq $ARG or index( $file, "$ARG." ) == 0 }
                @client;
            $client_file{$file} = $prefix if defined $prefix;
        }
        my $own = join "\n", map { $source{$ARG} }
            grep { not exists $client_file{$ARG} and m|^\Q$name\E\.| }
            keys %source;
        foreach my $file ( keys %client_file ) {
            delete $client_file{$file}
                if index( $own, $file ) >= 0
                or $own =~ m|\Q$client_file{$file}\E\.\$|;
        }
    }
    foreach my $file (@files) {
        next if not exists $source{$file};
        next if exists $client_file{$file};
        my ($owner) = split m|\.|, $file, 2;
        my $source  = $source{$file};
        my ( $has_declaration, $declaration ) = _route_header($source);
        foreach my $command ( _tokens($declaration) ) {
            next if $command !~ m|^[A-Za-z0-9_*][A-Za-z0-9_.*\[\]^-]*$|;
            if ( index( $command, '*' ) >= 0 ) {
                push @warnings,
                    "route-send pattern needs grant "
                    . "decision : $command [ src/$file ]"
                    if $owner eq $name;
                next;
            }
            _route_command( $name, $_, $file, $command, \%outgoing,
                \%callers )
                for _senders( $root, $name, $owner, $shared{$file} );
        }
        my %literal_at;
        my $qw_re = qr{['"]command['"]\s*=>\s*qw\s*[|]([^|]*)[|]}s;
        while ( $source =~ m|$qw_re|g ) {
            my $start = $-[0];
            next if _source_comment( $source, $start );
            $literal_at{$start} = 1;
            ## the first word is the command, the rest are its arguments ##
            my ($command) = _tokens($1);
            _route_command( $name, $_, $file, $command, \%outgoing,
                \%callers )
                for _senders( $root, $name, $owner, $shared{$file} );
        }
        while ( $source =~ m|['"]command['"]\s*=>\s*(['"])(.*?)\1|gs ) {
            my $start = $-[0];
            next if _source_comment( $source, $start );
            ## a quoted head of a concat : the concat loop resolves it ##
            next if substr( $source, $+[0] ) =~ m{^\s*\.(?![.=])};
            $literal_at{$start} = 1;
            my ($command) = _tokens($2);
            _route_command( $name, $_, $file, $command, \%outgoing,
                \%callers )
                for _senders( $root, $name, $owner, $shared{$file} );
        }
        my $template_re = qr{['"]command['"]\s*=>\s*<([A-Za-z0-9_.-]+)>
                 (?:\s*//\s*qw\s*[|]([^|]*)[|])?}xs;
        while ( $source =~ m|$template_re|g ) {
            my $start = $-[0];
            next if _source_comment( $source, $start );
            next if not _route_send_at( $source, $start );
            my $value = $2 // $template_default{$1};
            my ($command) = _tokens($value);
            next
                if not defined $command
                or $command !~ m|^[A-Za-z0-9_*][A-Za-z0-9_.*\[\]^-]*$|;
            $literal_at{$start} = 1;
            _route_command( $name, $_, $file, $command, \%outgoing,
                \%callers )
                for _senders( $root, $name, $owner, $shared{$file} );
        }
        ## sprintf \ concat targets : literal parts or a one-step lexical ##
        ## resolve, the rest is a runtime target, listed apart, no gap    ##
        while ( $source =~ m|['"]command['"]\s*=>|g ) {
            my $start = $-[0];
            my $after = $+[0];
            next if $literal_at{$start} or _source_comment( $source, $start );
            next if not _route_send_at( $source, $start );
            my $expression = _expression_at( $source, $after );
            next if not _built_target($expression);
            $literal_at{$start} = 1;
            my $command = _resolve_target( $source, $after, $expression );

            if ( defined $command ) {
                _route_command( $name, $_, $file, $command, \%outgoing,
                    \%callers )
                    for _senders( $root, $name, $owner, $shared{$file} );
            } elsif ( $owner eq $name ) {
                push @runtime, "src/$file : $expression";
            }
        }
        next if $owner ne $name or $has_declaration;
        while ( $source =~ m|['"]command['"]\s*=>|g ) {
            my $start = $-[0];
            next if $literal_at{$start} or _source_comment( $source, $start );
            next if not _route_send_at( $source, $start );
            push @dynamic, "unresolved route-send command in src/$file";
        }
    }
    return (
        [ sort keys %outgoing ],
        {   map { $ARG => [ sort keys $callers{$ARG}->%* ] }
                keys %callers
        },
        \@warnings,
        \@dynamic,
        \@runtime
    );
}

## modules.load of the zenka start file : each name loads src/<name> and ##
## src/<name>.*                                                          ##
sub _loaded_namespaces {
    my ( $root, $name ) = @ARG;
    return () if not defined $name;
    my $start
        = File::Spec->catfile( $root, 'cfg', 'zenki', $name, 'zenka.v7' );
    return () if not -f $start;
    my $config = eval { _config( $root, "zenki/$name/zenka.v7" ) };
    return () if not $config;
    return
        grep {m|^[A-Za-z0-9_][A-Za-z0-9_.-]*$|}
        _tokens( $config->get('modules.load') // '' );
}

## modules.load prefixes of the other zenki that lie inside this zenka's ##
## namespace [ name.<more> ]                                             ##
sub _client_prefixes {
    my ( $root, $name ) = @ARG;
    my $dir = File::Spec->catdir( $root, 'cfg', 'zenki' );
    opendir my $dh, $dir or return ();
    my %prefix;
    foreach
        my $zenka ( grep { $ARG ne $name and $ARG !~ m|^\.| } readdir $dh ) {
        my $start = File::Spec->catfile( $dir, $zenka, 'zenka.v7' );
        next if not -f $start;
        my $text = eval { _read_text($start) } // next;
        $text =~ s{\\[ \t]*(?:##.*?)?\n}{ }g;
        foreach my $line ( $text =~ m{^[ \t]*modules\.load[ \t]*=(.*)$}mg ) {
            $line =~ s{##.*}{};
            $prefix{$ARG} = 1
                for grep {m|^\Q$name\E\.[A-Za-z0-9_]|} _tokens($line);
        }
    }
    closedir $dh;
    return sort keys %prefix;
}

## load-early names only count inside a batch the zenka loads : base, or a ##
## modules.load token. a namespace loaded only in part drops the rest      ##
sub _in_loaded_batch {
    my ( $sub, $loaded ) = @ARG;
    my ($top) = split m|[.]|, $sub, 2;
    return 1 if $top eq 'base';
    return 1 if grep { $sub eq $ARG or index( $sub, "$ARG." ) == 0 } @$loaded;
    ## a namespace the zenka never names : its loader is unknown here ##
    return 1 if not grep { ( split m|[.]|, $ARG, 2 )[0] eq $top } @$loaded;
    return 0;
}

## a shared module file sends for its own namespace zenka      ##
## [ when that has a cfg dir ] and for the zenka that loads it ##
sub _senders {
    my ( $root, $name, $owner, $shared ) = @ARG;
    return ($owner) if not $shared;
    return ($name)
        if not -d File::Spec->catdir( $root, 'cfg', 'zenki', $owner );
    return ( $owner, $name );
}

sub _route_header {
    my $source = shift // '';
    my ( $declaration, $seen ) = ( '', 0 );
    foreach my $line ( split m|\n|, $source, -1 ) {
        last if $line !~ m{^\s*(?:#.*)?$};
        if ( $line =~ m{^#[ \t]+route-send(\+)?[ \t]*=[ \t]*(.*?)\s*$} ) {
            my ( $continuation, $text ) = ( $1, $2 );
            next if $continuation and not $seen;
            $seen = 1;
            $declaration .= ' ' if length $declaration;
            $declaration .= $text;
        }
    }
    return ( $seen, $declaration );
}

sub _source_comment {
    my ( $source, $position ) = @ARG;
    my $line_start = rindex( $source, "\n", $position - 1 ) + 1;
    return
        index( substr( $source, $line_start, $position - $line_start ), '#' )
        >= 0;
}

sub _route_send_at {
    my ( $source, $position ) = @ARG;
    my $statement_start = rindex( $source, ';', $position - 1 ) + 1;
    my $statement
        = substr( $source, $statement_start, $position - $statement_start );
    return $statement =~ m{route-send|command\.send\.local};
}

## the expression after 'command' => : up to a comma or closing bracket at ##
## depth zero, quotes and qw|..| skipped whole                             ##
sub _expression_at {
    my ( $source, $position ) = @ARG;
    my ( $depth,  $text )     = ( 0, '' );
    ## sprintf without brackets takes the rest of the list ##
    my $list_op = substr( $source, $position ) =~ m{^\s*sprintf\s*[^\s(]};
    pos($source) = $position;
    while ( pos($source) < length $source ) {
        if (   $source =~ m{\Gqw\s*\|[^|]*\|}gc
            or $source =~ m{\G'(?:[^'\\]|\\.)*'}gc
            or $source =~ m{\G"(?:[^"\\]|\\.)*"}gc ) {
            $text .= substr( $source, $-[0], $+[0] - $-[0] );
            next;
        }
        $source =~ m{\G(.)}gcs or last;
        my $char = $1;
        last     if $depth == 0 and index( ';}]', $char ) >= 0;
        last     if $depth == 0 and $char eq ',' and not $list_op;
        last     if $depth == 0 and $char eq ')';
        $depth++ if index( '([{', $char ) >= 0;
        $depth-- if index( ')]}', $char ) >= 0;
        $text .= $char;
    }
    $text =~ s{\s+}{ }g;
    $text =~ s{^ | $}{}g;
    return $text;
}

## a target built at runtime : sprintf or a string concat ##
sub _built_target {
    my $expression = shift // '';
    return 1 if $expression =~ m{^\(?\s*sprintf\b};
    return 1 if @{ _split_top( $expression, qr{\.} ) } > 1;
    return 0;
}

## split at a separator outside brackets and quotes ##
sub _split_top {
    my ( $text, $separator ) = @ARG;
    my ( $part, $depth, @parts ) = ( '', 0 );
    pos($text) = 0;
    while ( pos($text) < length $text ) {
        if (   $text =~ m{\Gqw\s*\|[^|]*\|}gc
            or $text =~ m{\G'(?:[^'\\]|\\.)*'}gc
            or $text =~ m{\G"(?:[^"\\]|\\.)*"}gc
            or $text =~ m{\G[\$\@%][A-Za-z_][A-Za-z0-9_]*}gc ) {
            $part .= substr( $text, $-[0], $+[0] - $-[0] );
            next;
        }
        $text =~ m{\G(.)}gcs or last;
        my $char = $1;
        if ( $depth == 0 and $char =~ $separator ) {
            push @parts, $part;
            $part = '';
            next;
        }
        $depth++ if index( '([{', $char ) >= 0;
        $depth-- if index( ')]}', $char ) >= 0;
        $part .= $char;
    }
    push @parts, $part;
    s{^\s+|\s+$}{}g for @parts;
    return \@parts;
}

## sprintf \ concat of literal parts : the command, else undef ##
sub _resolve_target {
    my ( $source, $position, $expression ) = @ARG;
    my $text = _strip_brackets($expression);
    if ( $text =~ m{^sprintf\s*(.*)$}s ) {
        my @parts
            = grep {length} _split_top( _strip_brackets($1), qr{,} )->@*;
        return undef if not @parts;
        my $format = _literal_part( $source, $position, shift @parts );
        return undef if not defined $format;
        ## a command word free of slots : the arguments come after it ##
        my ($word) = _tokens($format);
        return _target_word($word)
            if defined $word and index( $word, '%' ) < 0;
        my @values;
        foreach my $part (@parts) {
            my $value = _literal_part( $source, $position, $part );
            return undef if not defined $value;
            push @values, $value;
        }
        ## only %s : a count mismatch is a format the scanner cannot vouch ##
        return undef if $format =~ m{%(?!%|s)};
        my @slots = $format =~ m{%(?!%)s}g;
        return undef if @slots != @values;
        my $command = sprintf $format, @values;
        return _target_word($command);
    }
    my $command = '';
    foreach my $part ( _split_top( $text, qr{\.} )->@* ) {
        my $value = _literal_part( $source, $position, $part );
        return undef if not defined $value;
        $command .= $value;
    }
    return _target_word($command);
}

## outer brackets around the whole text only, never ( a ) . ( b ) ##
sub _strip_brackets {
    my $text = shift // '';
    while ( $text =~ m{^\((.*)\)$}s ) {
        my $inner = $1;
        my $depth = 0;
        foreach my $char ( split m||, $inner ) {
            $depth++ if $char eq '(';
            $depth-- if $char eq ')';
            last     if $depth < 0;
        }
        last if $depth != 0;
        $text = $inner;
        $text =~ s{^\s+|\s+$}{}g;
    }
    return $text;
}

## first token, only when it is a plain command word ##
sub _target_word {
    my ($command) = _tokens( shift // '' );
    return undef
        if not defined $command
        or $command !~ m|^[A-Za-z0-9_][A-Za-z0-9_.\[\]^-]*$|;
    return $command;
}

## a literal : 'x', "x" without sigils, qw|x|, or a lexical assigned once ##
## in the file from such a literal before the position                    ##
sub _literal_part {
    my ( $source, $position, $part, $nested ) = @ARG;
    return $1 if $part =~ m{^'([^'\\]*)'$};
    return $1 if $part =~ m{^"([^"\\\$\@]*)"$};
    if ( $part =~ m{^qw\s*\|([^|]*)\|$} ) {
        my @words = _tokens($1);
        return @words == 1 ? $words[0] : undef;
    }
    return undef if $nested;
    return undef if $part !~ m{^\$([A-Za-z_][A-Za-z0-9_]*)$};
    my $variable = $1;
    my $before   = substr( $source, 0, $position );
    my $set_re
        = qr{\$\Q$variable\E\b(?!\s*[\[\{])\s*(?:[.\/x|&+*-]|//)?=(?![=~])};
    my @set = $source =~ m{$set_re}g;
    return undef if @set != 1;
    return undef
        if $before !~ m{\bmy\s+\$\Q$variable\E\s*=\s*([^;]+?)\s*;};
    my $value = $1;
    return _literal_part( $source, $position, $value, 1 );
}

sub _route_command {
    my ( $name, $owner, $file, $commands, $outgoing, $callers ) = @ARG;
    foreach my $command ( _tokens($commands) ) {
        next if $command !~ m|^[A-Za-z0-9_*][A-Za-z0-9_.*\[\]^-]*$|;
        ## parent.* goes over a child's link to its parent, never the cube ##
        next if $command =~ m|^parent\.|;
        if ( $owner eq $name ) {
            next if $command =~ m|^\Q$name\E\.|;
            ## the cube strips 'cube.' : its grants are the bare command ##
            $command =~ s|^cube\.(?=[A-Za-z0-9])||;
            $outgoing->{$command} = 1;
        } elsif ( $command =~ m|^\Q$name\E\.| ) {
            $callers->{$owner}->{$command} = 1;
        }
    }
}

sub _generated_whitelist {
    my ( $root, $name, $proposed_start ) = @ARG;
    my $tool
        = File::Spec->catfile( $root, 'bin', 'dev', 'gen-sub-whitelist' );
    die "missing bin/dev/gen-sub-whitelist\n" if not -x $tool;
    local $ENV{'P7_ROOT'} = $root;
    local $ENV{'P7_ZENKA_START_CFG'};
    if ( defined $proposed_start ) {
        $ENV{'P7_ZENKA_START_CFG'} = $proposed_start;
    } else {
        delete $ENV{'P7_ZENKA_START_CFG'};
    }
    my $pid = open( my $fh, '-|' )
        // die "cannot fork generator : $OS_ERROR\n";
    if ( $pid == 0 ) {
        exec $tool, '-stdout', $name;
        exit 127;
    }
    local $INPUT_RECORD_SEPARATOR = undef;
    my $text = <$fh> // '';
    close $fh;
    my $status = $CHILD_ERROR;
    die "gen-sub-whitelist -stdout $name failed [ exit "
        . ( $status >> 8 ) . " ]\n"
        if $status != 0;
    die "gen-sub-whitelist returned no subroutines for '$name'\n"
        if not length $text;
    return _without_foreign_only( $root, $name, $text );
}

## full namespace loads also see child namespaces used only elsewhere : ##
## drop those, then dependencies with no caller retained for this zenka ##
sub _without_foreign_only {
    my ( $root, $name, $text ) = @ARG;
    my @entries = _whitelist_entries($text);
    my %needed  = map { $ARG => 1 } @entries;
    my %branch_of;
    foreach my $entry (@entries) {
        next if $entry !~ m|^\Q$name\E\.([^.]+)\.|;
        $branch_of{$entry} = "$name.$1";
    }
    return $text if not %branch_of;

    my %alias;
    foreach my $entry (@entries) {
        push @{ $alias{$entry} }, $entry;
        push @{ $alias{$1} },     $entry if $entry =~ m|^base\.(.+)$|;
    }
    my $src_dir = File::Spec->catdir( $root, 'src' );
    opendir my $dh, $src_dir or die "cannot read $src_dir : $OS_ERROR\n";
    my @files = sort grep { -f File::Spec->catfile( $src_dir, $ARG ) }
        grep { $ARG !~ m|^\.| } readdir $dh;
    closedir $dh;
    my %callers;
    foreach my $file (@files) {
        my $source = _read_text( File::Spec->catfile( $src_dir, $file ) );
        my %called;
        $called{$1} = 1 while $source =~ m|<\[([A-Za-z0-9._-]+)\]>|g;
        $called{$1} = 1
            while $source =~ m|\$code\{['"]([A-Za-z0-9._-]+)['"]\}|g;
        $called{$1} = 1
            while $source
            =~ m{(?:handler|callback)['"]?\s*=>\s*(?:qw\s*\||['"])([A-Za-z0-9._-]+)}g;
        foreach my $called ( keys %called ) {
            push @{ $callers{$ARG} }, $file for @{ $alias{$called} // [] };
        }
    }

    my %branches = map { $ARG => 1 } values %branch_of;
    my %drop_branch;
    foreach my $branch ( sort keys %branches ) {
        my ( $foreign, $local ) = ( 0, 0 );
        foreach my $entry ( grep { ( $branch_of{$ARG} // '' ) eq $branch }
            @entries ) {
            foreach my $caller ( @{ $callers{$entry} // [] } ) {
                next if $caller eq $branch or $caller =~ m|^\Q$branch\E\.|;
                if   ( $caller =~ m|^\Q$name\E\.| ) { $local   = 1 }
                else                                { $foreign = 1 }
            }
        }
        $drop_branch{$branch} = 1 if $foreign and not $local;
    }
    my %drop = map { $ARG => 1 }
        grep { $drop_branch{ $branch_of{$ARG} // '' } } @entries;
    my %drop_exact;
    my $changed = 1;
    while ($changed) {
        $changed = 0;
        foreach my $entry (@entries) {
            next if $drop{$entry} or exists $branch_of{$entry};
            my ( $from_dropped, $from_retained ) = ( 0, 0 );
            foreach my $caller ( @{ $callers{$entry} // [] } ) {
                my ($owner) = split m|\.|, $caller, 2;
                my $dropped = $drop_exact{$caller}
                    || grep { $caller eq $ARG or $caller =~ m|^\Q$ARG\E\.| }
                    keys %drop_branch;
                if ($dropped) { $from_dropped = 1; next }
                $from_retained = 1
                    if $owner eq $name or $needed{$caller};
            }
            next if not $from_dropped or $from_retained;
            $drop{$entry} = $drop_exact{$entry} = 1;
            $changed = 1;
        }
    }
    return $text if not %drop;
    return join '', grep {
        my $entry = $ARG;
        $entry =~ s|[\r\n]+$||;
        not $drop{$entry};
    } _lines($text);
}

sub _whitelist_entries {
    my $text = shift;
    return grep {length} map {
        my $line = $ARG;
        $line =~ s|[\r\n]+$||;
        $line =~ m|^\s*#| ? () : $line;
    } split m|\n|, $text, -1;
}

sub _lines {
    my $text  = shift;
    my @lines = $text =~ m|[^\n]*\n|g;
    push @lines, $1 if $text =~ m|([^\n]+)\z|;
    return @lines;
}

sub _add_config_tokens {
    my ( $text, $required ) = @ARG;
    my @lines   = _lines($text);
    my $records = normalize_lines( \@lines, { 'descr' => 0 } );
    my %record_of;
    foreach my $record (@$records) {
        next if not defined $record->{'text'};
        my ( $key, $value ) = split m|=|, $record->{'text'}, 2;
        next if not defined $value;
        $key =~ s|\s+||g;
        $record_of{$key} = $record;
    }

    my @existing;
    foreach my $key ( sort keys %$required ) {
        my $record = $record_of{$key} // next;
        my ( undef, $value ) = split m|=|, $record->{'text'}, 2;
        ## auth values list their kinds comma separated ##
        my %have = map  { $ARG => 1 } grep {length} split m|[\s,]+|, $value;
        my @add  = grep { not $have{$ARG} } $required->{$key}->@*;
        push @existing, [ $record, \@add ] if @add;
    }
    foreach my $edit ( sort { $b->[0]->{'first'} <=> $a->[0]->{'first'} }
        @existing ) {
        _append_tokens( \@lines, $edit->[0], $edit->[1] );
    }

    my @missing = grep { not exists $record_of{$ARG} } sort keys %$required;
    $text = join '', @lines;
    foreach my $key (@missing) {
        $text = _insert_before_signature( $text,
            _format_assignment( $key, $required->{$key} ) );
    }
    return $text;
}

## the order of src/base.sort : shortest first, equal lengths in reverse ##
## name order [ as show-access and permission-setup print grants ]       ##
sub _sorted_tokens {
    return sort { length $a <=> length $b || $b cmp $a } @ARG;
}

## sets each key to exactly its tokens : an existing record is rewritten in ##
## place [ its prefix kept, sorted, wrapped ], a missing one inserted       ##
## before the signature, an empty list removes the record                   ##
sub _set_config_tokens {
    my ( $text, $wanted ) = @ARG;
    my @lines   = _lines($text);
    my $records = normalize_lines( \@lines, { 'descr' => 0 } );
    my %record_of;
    foreach my $record (@$records) {
        next if not defined $record->{'text'};
        my ( $key, $value ) = split m|=|, $record->{'text'}, 2;
        next if not defined $value;
        $key =~ s|\s+||g;
        $record_of{$key} = $record;
    }
    my @edits;
    foreach my $key ( keys %$wanted ) {
        my $record   = $record_of{$key} // next;
        my @tokens   = _sorted_tokens( $wanted->{$key}->@* );
        my $first    = $lines[ $record->{'first'} - 1 ];
        my ($prefix) = $first =~ m|^([^=]*=\s*)|;
        my @new      = @tokens ? _wrapped_lines( $prefix, \@tokens ) : ();
        push @edits, [ $record->{'first'}, $record->{'line'}, \@new ];
    }
    foreach my $edit ( sort { $b->[0] <=> $a->[0] } @edits ) {
        my ( $from, $to, $new ) = @$edit;
        splice @lines, $from - 1, $to - $from + 1, @$new;
    }
    $text = join '', @lines;
    foreach my $key ( sort grep { not exists $record_of{$_} } keys %$wanted )
    {
        my @tokens = _sorted_tokens( $wanted->{$key}->@* );
        next if not @tokens;
        $text = _insert_before_signature( $text,
            _format_assignment( $key, \@tokens ) );
    }
    return $text;
}

sub _append_tokens {
    my ( $lines, $record, $tokens ) = @ARG;
    my $last   = $record->{'line'} - 1;
    my $line   = $lines->[$last];
    my $ending = $line =~ s|\n\z|| ? "\n" : '';
    my ( $code, $comment ) = $line =~ m|^(.*?)(\s+#.*)?$|s;
    $comment //= '';
    $code =~ s|\s*\z| \\|;
    $lines->[$last] = $code . $comment . $ending;

    my $first    = $lines->[ $record->{'first'} - 1 ];
    my ($prefix) = $first =~ m|^[^=]*=\s*|;
    my $indent   = ' ' x length( $prefix // '' );
    if ( $record->{'line'} > $record->{'first'} ) {
        my ($leading) = $line =~ m|^(\s*)|;
        $indent = $leading if length $leading;
    }
    splice @$lines, $last + 1, 0, _wrapped_lines( $indent, $tokens );
}

sub _format_assignment {
    my ( $key, $tokens ) = @ARG;
    return "$key =\n" if not @$tokens;
    my $prefix = "$key = ";
    my @lines  = _wrapped_lines( $prefix, $tokens );
    return join '', @lines;
}

sub _wrapped_lines {
    my ( $prefix, $tokens ) = @ARG;
    my @lines;
    my $line = $prefix;
    foreach my $token (@$tokens) {
        if (    length($line) > length($prefix)
            and length($line) + 1 + length($token) > 77 ) {
            push @lines, $line . " \\\n";
            $line = ( ' ' x length($prefix) ) . $token;
        } else {
            $line .= ' ' if length($line) > length($prefix);
            $line .= $token;
        }
    }
    push @lines, $line . "\n";
    return @lines;
}

sub _split_signature {
    my $text  = shift;
    my @lines = _lines($text);
    for my $index ( reverse 0 .. $#lines ) {
        next if index( $lines[$index], 'DATA SIGNATURE ::', 0 ) < 0;
        my $start = $index >= 3 ? $index - 3 : 0;
        return (
            join( '', @lines[ 0 .. $start - 1 ] ),
            join( '', @lines[ $start .. $#lines ] )
        );
    }
    return ( $text, '' );
}

sub _insert_before_signature {
    my ( $text, $addition )  = @ARG;
    my ( $body, $signature ) = _split_signature($text);
    $body     .= "\n" while length($body) and $body !~ m|\n\n\z|;
    $addition .= "\n" if $addition                  !~ m|\n\z|;
    return $body . $addition . "\n" . $signature;
}

sub _complete_start_cfg {
    my ( $name, $before ) = @ARG;
    return ( _new_start_cfg($name), ['start.cfg is missing'] )
        if not length $before;

    my @gaps;
    my $after        = $before;
    my $dependencies = _assignment_value( $before, 'dependencies' ) // '';
    if ( not grep { $ARG eq 'cube' } _tokens($dependencies) ) {
        push @gaps, 'start.cfg dependencies lack cube';
        if ( length $dependencies ) {
            $after = _add_config_tokens( $after,
                { 'dependencies' => [qw| cube |] } );
        } else {
            $after = _insert_start_top( $after, "dependencies = cube\n" );
        }
    }
    if ( $before !~ m|^\s*start_mode\s*=|m ) {
        push @gaps, 'start.cfg lacks v7-init start_mode';
        $after = _insert_before_signature( $after,
            ": v7-init :\n  start_mode = stdin-zenka\n" );
    }
    if ( index( $before, '[v7-zenki.callback.setup_zenka_key:' ) < 0 ) {
        push @gaps, 'start.cfg lacks zenka key setup';
        $after = _insert_before_signature( $after,
                  ": v7-init :\n  cube.key = [base.prng.chars-anum:44]\n  "
                . "[v7-zenki.callback.setup_zenka_key:<instance_id>,"
                . "'<zenka_name>',<cube.key>]\n" );
    }
    if ( index( $before, '[base.auth.set_zenka_key:' ) < 0 ) {
        push @gaps, 'start.cfg lacks zenka key authentication';
        $after = _insert_before_signature( $after,
            ": zenka-init :\n  [base.auth.set_zenka_key:'<{cube.key}>']\n" );
    }
    return ( $after, \@gaps );
}

sub _new_start_cfg {
    my $name = shift;
    return <<"EOF";
## [:< ##

# name  = start.cfg
# descr = '$name' zenka startup configuration used by 'v7-zenki' zenka

dependencies = cube
start.on-demand = 1
restart.disabled = 1
max_concurrency = 1

: v7-init :
  start_mode = stdin-zenka
  cube.key = [base.prng.chars-anum:44]
  [v7-zenki.callback.setup_zenka_key:<instance_id>,'<zenka_name>',<cube.key>]

: zenka-init :
  [base.auth.set_zenka_key:'<{cube.key}>']
  [base.zenki.set_ondemand_timeout:780]
EOF
}

sub _assignment_value {
    my ( $text, $wanted ) = @ARG;
    my @lines = _lines($text);
    foreach my $record ( normalize_lines( \@lines, { 'descr' => 0 } )->@* ) {
        next if not defined $record->{'text'};
        my ( $key, $value ) = split m|=|, $record->{'text'}, 2;
        next if not defined $value;
        $key =~ s|\s+||g;
        return $value if $key eq $wanted;
    }
    return;
}

sub _insert_start_top {
    my ( $text, $assignment ) = @ARG;
    return $text
        =~ s{(?=^\s*:\s*(?:v7-init|zenka-init)\s*:\s*$)}{$assignment}m
        ? $text
        : _insert_before_signature( $text, $assignment );
}

sub _write_file {
    my ( $path, $text ) = @ARG;
    my $mode = -e $path ? ( stat($path) )[2] & 07777 : 0644;
    my ( $fh, $tmp );
    for ( 1 .. 13 ) {
        $tmp = sprintf '%s.tmp.%d.%d', $path, $PID, ++$tmp_sequence;
        last if sysopen( $fh, $tmp, O_WRONLY | O_CREAT | O_EXCL, $mode );
        die "cannot create $tmp : $OS_ERROR\n" if $OS_ERROR != EEXIST;
    }
    die "no temporary name for $path\n" if not defined $fh;
    my $ok = eval {
        chmod( $mode, $tmp )               or die "$OS_ERROR\n";
        binmode( $fh, ':encoding(UTF-8)' ) or die "$OS_ERROR\n";
        print {$fh} $text                  or die "$OS_ERROR\n";
        close $fh                          or die "$OS_ERROR\n";
        undef $fh;
        rename( $tmp, $path ) or die "$OS_ERROR\n";
        1;
    };
    my $error = $EVAL_ERROR;
    if ( not $ok ) {
        close $fh if defined $fh;
        unlink $tmp;
        chomp $error;
        die "cannot write $path : $error\n";
    }
}

sub unified_diff {
    my ( $old, $new, $old_label, $new_label ) = @ARG;
    return '' if $old eq $new;
    my @a = _lines($old);
    my @b = _lines($new);

    my @lcs;
    $lcs[ $#a + 1 ] = [ (0) x ( @b + 1 ) ];
    for my $i ( reverse 0 .. $#a ) {
        my $row  = [ (0) x ( @b + 1 ) ];
        my $next = $lcs[ $i + 1 ];
        for my $j ( reverse 0 .. $#b ) {
            $row->[$j]
                = $a[$i] eq $b[$j]                ? $next->[ $j + 1 ] + 1
                : $next->[$j] >= $row->[ $j + 1 ] ? $next->[$j]
                :                                   $row->[ $j + 1 ];
        }
        $lcs[$i] = $row;
    }
    my @ops;
    my ( $i, $j ) = ( 0, 0 );
    while ( $i < @a or $j < @b ) {
        if ( $i < @a and $j < @b and $a[$i] eq $b[$j] ) {
            push @ops, [ ' ', $a[$i] ];
            $i++;
            $j++;
        } elsif ( $j < @b
            and ( $i == @a or $lcs[$i]->[ $j + 1 ] >= $lcs[ $i + 1 ]->[$j] ) )
        {
            push @ops, [ '+', $b[$j] ];
            $j++;
        } else {
            push @ops, [ '-', $a[$i] ];
            $i++;
        }
    }

    my @keep = (0) x @ops;
    for my $index ( 0 .. $#ops ) {
        next if $ops[$index]->[0] eq ' ';
        my $first = $index - 3 > 0     ? $index - 3 : 0;
        my $last  = $index + 3 < $#ops ? $index + 3 : $#ops;
        @keep[ $first .. $last ] = (1) x ( $last - $first + 1 );
    }
    my $diff  = "--- $old_label\n+++ $new_label\n";
    my $index = 0;
    while ( $index < @ops ) {
        if ( not $keep[$index] ) {
            $index++;
            next;
        }
        my $first = $index;
        $index++ while $index < @ops and $keep[$index];
        my $last = $index - 1;
        my ( $old_start, $new_start ) = ( 1, 1 );
        for my $before ( 0 .. $first - 1 ) {
            $old_start++ if $ops[$before]->[0] ne '+';
            $new_start++ if $ops[$before]->[0] ne '-';
        }
        my ( $old_count, $new_count, $hunk ) = ( 0, 0, '' );
        for my $at ( $first .. $last ) {
            $old_count++ if $ops[$at]->[0] ne '+';
            $new_count++ if $ops[$at]->[0] ne '-';
            my $line = $ops[$at]->[1];
            $line =~ s|\n\z||;
            $hunk .= $ops[$at]->[0] . $line . "\n";
        }
        $old_start = 0 if not $old_count;
        $new_start = 0 if not $new_count;
        $diff .= "@@ -$old_start,$old_count +$new_start,$new_count @@\n"
            . $hunk;
    }
    return $diff;
}

1;    ##  AMOS7::Zenka::Registration  ##

#,,..,...,,,.,.,,,.,.,,.,,...,.,.,..,,,..,,,,,..,,...,...,,.,,,..,,,.,.,.,.,.,
#ZG2UA722Q4TJZRVKI5YRONAKWSTEZAY4V4CIHMP4AORSZOW6SFE267NKIYOAHA4TWMH74K3QSEPHI
#\\\|QKWCHLFDHNVWXBZMRWFO3YSFBYA6UR2ISZKVIEV2ECAVWFLJKGY \ / AMOS7 \ YOURUM ::
#\[7]ECP7VIL6XDP36ZW4PUBJQAI3IGLPO5FM6SKN7JBPFR3KXFRRGWDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
