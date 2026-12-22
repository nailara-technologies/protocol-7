## [:< ##

package AMOS7::N7FS::Holder;    ############################################

## local and posix-sh holder transport. remote names are ciphertext only.

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use Exporter;
use base qw| Exporter |;
use vars qw| @EXPORT_OK $VERSION |;
our $VERSION = qw| AMOS7::N7FS::Holder-VERSION.5YEFGPY |;

@EXPORT_OK = qw| holder_parse holder_canonical holder_mkdir holder_read
    holder_sizes holder_stats holder_now holder_free holder_isdir holder_sub_spec
    holder_make_path holder_move holder_trash_days holder_trash_list
    holder_remove_day holder_authorize
    holder_size holder_put holder_delete holder_verify holder_download
    holder_read_range holder_scrub holder_put_batch holder_read_many |;

use Cwd qw| abs_path |;
use IO::Select;
use IPC::Open3 qw| open3 |;
use Symbol     qw| gensym |;
use Digest::BMW;
use AMOS7::NTIME qw| unix_to_ntime |;
use AMOS7::N7FS
    qw| random_bytes read_file write_new_file make_dirs remove_tree refuse
    b32 sync_dir ntime_now |;
use AMOS7::N7FS::Sum      qw| bmw384_bytes bmw_b32 |;
use AMOS7::N7FS::Receiver qw| request_token |;
use AMOS7::N7FS::Canary   ();

our $CANARY_SUPPRESS = 0;

sub _canary_observe {
    my ( $spec, $name, $op ) = @_;
    return if $CANARY_SUPPRESS or not AMOS7::N7FS::Canary::active();
    my $kind = holder_parse($spec)->{'type'} // qw| local |;
    AMOS7::N7FS::Canary::observe_holder( $spec, $name, $op, $kind );
    return;
}

## root authority is per process and per canonical holder spec. subdirectories
## inherit the top spec so a signed request names the forced command's target
my %AUTHORITY;

sub holder_parse {
    my $spec = shift // '';
    return {
        qw| type | => qw| local |,
        qw| dir |  => $spec,
        qw| spec | => $spec
        }
        if $spec !~ m|\Assh:| and $spec !~ m|\Assh-receiver:|;
    my ( $kind, $alias, $dir )
        = $spec =~ m{\A(ssh|ssh-receiver):([^:]+):(/[^:]+)\z};
    refuse('ssh holder alias or directory is invalid')
        if not defined $alias
        or $alias !~ m|\A[A-Za-z0-9_.][A-Za-z0-9_.-]*\z|
        or $dir   !~ m|\A/[A-Za-z0-9_./-]+\z|
        or index( $dir, '..' ) >= 0
        or index( $dir, '//' ) >= 0;
    return {
        qw| type |     => qw| ssh |,
        qw| receiver | => $kind eq qw| ssh-receiver | ? 1 : 0,
        qw| alias |    => $alias,
        qw| dir |      => $dir,
        qw| spec |     => "$kind:$alias:$dir"
    };
}

sub holder_authorize {
    my ( $spec, $root, $request_spec ) = @_;
    my $canonical = holder_canonical($spec);
    my $h         = holder_parse($canonical);
    return if $h->{'type'} eq qw| local |;
    $request_spec //= $canonical;
    $AUTHORITY{$canonical} = {
        qw| root | => $root,
        qw| spec | => $request_spec,
    };
    return;
}

sub _authority {
    my $h = shift;
    return $AUTHORITY{ $h->{'spec'} };
}

sub _root {
    my $h    = shift;
    my $auth = _authority($h)
        // refuse( 'receiver operation has no root authority : %s',
        $h->{'spec'} );
    return ( $auth->{'root'}, $auth->{'spec'} );
}

sub _legacy_write {
    my ( $h, $operation ) = @_;
    ## once per holder and operation : a place writes thousands of blobs ##
    state %warned;
    return if $warned{"$h->{'spec'}\0$operation"}++;
    warn ": n7fs : warning : legacy full-shell "
        . "ssh $operation on $h->{'spec'}\n";
    return;
}

## names are relative to the forced command's holder directory, also when this
## spec is the root subdirectory derived from it
sub _recv_name {
    my ( $h, $name ) = @_;
    my $auth = _authority($h);
    if ($auth) {
        my $origin = holder_parse( $auth->{'spec'} )->{'dir'};
        my $prefix = $h->{'dir'};
        if ( $prefix ne $origin and index( $prefix, "$origin/" ) == 0 ) {
            substr( $prefix, 0, length("$origin/"), '' );
            return "$prefix/$name";
        }
        return $name;
    }
    return "$1/$name" if $h->{'dir'} =~ m|/(r-[A-Z2-7]{7})\z|;
    return $name;
}

sub holder_canonical {
    my $h = holder_parse(shift);
    return $h->{'spec'} if $h->{'type'} eq qw| ssh |;
    my $dir = abs_path( $h->{'dir'} ) // refuse('cannot canonicalize holder');
    return $dir;
}

sub _path {
    my ( $h, $name ) = @_;
    refuse('holder name is invalid')
        if ( $name // '' ) !~ m|\A[A-Za-z0-9_.-]+\z|;
    return "$h->{'dir'}/$name";
}

sub _quote {
    my $text = shift;
    $text =~ s|'|'"'"'|g;
    return "'$text'";
}

## relative paths inside a holder : one level or more, no way out ##
sub _rel_ok {
    my $rel = shift // '';
    refuse('invalid holder path')
        if $rel !~ m|\A[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)*\z|
        or grep { $ARG eq '..' or $ARG eq '.' } split m|/|, $rel;
    return $rel;
}

## the directory a relative path sits in, '' for the holder dir itself ##
sub _rel_dir {
    my $rel = shift;
    return '' if $rel !~ s|/[^/]+\z||;
    return $rel;
}

sub _rel_path {    ## a relative directory as a full path ##
    my ( $h, $rel ) = @_;
    return length $rel ? "$h->{'dir'}/$rel" : $h->{'dir'};
}

## one root subdirectory of a holder as a spec of its own : the            ##
## subdirectory is a holder directory like any other, so every holder_*    ##
## call serves it unchanged [ review finding 2, per-root layout ]. the tag ##
## is r- plus seven root-id characters, the form the restricted receiver   ##
## accepts                                                                 ##
sub holder_sub_spec {
    my ( $spec, $tag ) = @_;
    my $h = holder_parse($spec);
    refuse( 'invalid root subdirectory tag [ %s ]', $tag // '' )
        if ( $tag // '' ) !~ m|\Ar-[A-Z2-7]{7}\z|;
    my $sub
        = $h->{'type'} eq qw| ssh |
        ? ( $h->{'receiver'} ? 'ssh-receiver' : 'ssh' )
        . ":$h->{'alias'}:$h->{'dir'}/$tag"
        : "$h->{'dir'}/$tag";
    if ( my $auth = _authority($h) ) {
        holder_authorize( $sub, $auth->{'root'}, $auth->{'spec'} );
    }
    return $sub;
}

sub holder_isdir {
    my ( $spec, $rel ) = @_;
    my $h = holder_parse($spec);
    _rel_ok($rel);
    return -d "$h->{'dir'}/$rel" if $h->{'type'} eq qw| local |;
    my ( $status, $out ) = _result( $h,
        $h->{'receiver'}
        ? 'list ' . _recv_name( $h, $rel )
        : '[ -d ' . _quote("$h->{'dir'}/$rel") . ' ] || exit 44' );
    return $status == 44 ? 0 : 1;
}

sub _delays {
    return map { 0 + $ARG } split m|,|, $ENV{'N7FS_SSH_BACKOFF'}
        if defined $ENV{'N7FS_SSH_BACKOFF'};
    return ( 2, 5, 15, 30, 0 );
}

## upload rate cap in bytes per second, 0 = none [ n7fs -bwlimit ] : a
## wireless link under sustained full load has taken a host down
our $BWLIMIT = 0;

sub _throttle {
    my ( $start, $sent ) = @_;
    return if not $BWLIMIT;
    my $ahead = $sent / $BWLIMIT - ( Time::HiRes::time() - $start );
    Time::HiRes::sleep($ahead) if $ahead > 0;
    return;
}

## free bytes at a holder's directory, undef when unknown ##
sub holder_free {
    my $spec = shift;
    my $h    = holder_parse($spec);
    my $out;
    if ( $h->{'type'} eq qw| local | ) {
        open( my $fh, '-|', 'df', '-Pk', $h->{'dir'} ) or return undef;
        local $INPUT_RECORD_SEPARATOR;
        $out = <$fh>;
        close $fh;
    } elsif ( $h->{'receiver'} ) {
        my $status;
        ( $status, $out ) = _result( $h, 'free' );
        return undef if $status or ( $out // '' ) !~ m|\A(\d+)\s*\z|;
        return 0 + $1;
    } else {
        my $status;
        ( $status, $out ) = _result( $h, 'df -Pk ' . _quote( $h->{'dir'} ) );
        return undef if $status;
    }
    my @line = split ' ', ( split m|\n|, $out // '' )[-1] // '';
    return undef if ( $line[3] // '' ) !~ m|\A\d+\z|;
    return $line[3] * 1024;
}

## one shared ssh connection per holder host : a blob costs about ten ssh
## calls [ sizes, upload, readback, sync, rename ], each a full handshake
## without it. off with N7FS_SSH_MUX=0 ; a test ssh [ N7FS_SSH ] gets none.
## the alias [ %n ] is part of the socket name : %C alone hashes user, host
## and port, so two aliases with different keys for one account shared a
## connection [ a full-shell spec rode the restricted receiver key ]
sub _mux_options {
    return ()
        if defined $ENV{'N7FS_SSH'}
        or ( $ENV{'N7FS_SSH_MUX'} // 1 ) eq '0';
    my $dir = ( $ENV{'HOME'} // return () ) . '/.n/n7fs/ssh-mux';
    if ( not -d $dir ) {
        require File::Path;
        File::Path::make_path( $dir, { qw| mode | => 0700 } );
    }
    return () if not -d $dir or not -o $dir;
    chmod 0700, $dir;
    return (
        qw| -o ControlMaster=auto |, '-o',
        "ControlPath=$dir/%n-%C",    qw| -o ControlPersist=60 |
    );
}

sub _ssh {
    my ( $h, $command, $input, $output ) = @_;
    my $program = $ENV{'N7FS_SSH'} // 'ssh';
    my $err     = gensym;
    my ( $in, $out ) = ( undef, gensym );
    ## a silent link is given up after 77 s [ 11 x 7 ], then retried ##
    my $pid = open3(
        $in, $out, $err, $program,
        qw| -o BatchMode=yes -o ConnectTimeout=30 -o ServerAliveInterval=11
            -o ServerAliveCountMax=7 |,
        _mux_options(),
        $h->{'alias'}, $command
    );
    binmode $in;
    binmode $out;
    my $write_ok = 1;
    {
        local $SIG{'PIPE'} = 'IGNORE';
        if ( ref $input ) {
            require Time::HiRes;
            my ( $start, $sent ) = ( Time::HiRes::time(), 0 );
            while (1) {
                my $got = sysread( $input, my $buf, 65536 );
                $write_ok = 0 if not defined $got;
                last if not $got;
                my $offset = 0;
                while ( $offset < length $buf ) {
                    my $put = syswrite( $in, $buf, length($buf) - $offset,
                        $offset );
                    $write_ok = 0 if not defined $put;
                    last          if not $put;
                    $offset += $put;
                }
                last if not $write_ok;
                $sent += $got;
                _throttle( $start, $sent );
            }
        } elsif ( defined $input ) {
            my $offset = 0;
            while ( $offset < length $input ) {
                my $put = syswrite( $in, $input, length($input) - $offset,
                    $offset );
                $write_ok = 0 if not defined $put;
                last          if not $put;
                $offset += $put;
            }
        }
        $write_ok = 0 if not close $in;
    }
    my ( $stdout, $stderr ) = ( '', '' );
    my $dest;
    if ( defined $output ) {
        open( $dest, '>>:raw', $output )
            or refuse( 'cannot open download spool : %s', $output );
    }
    my $select = IO::Select->new( $out, $err );
    while ( $select->count ) {
        for my $fh ( $select->can_read ) {
            my $got = sysread( $fh, my $buf, 1048576 );
            if ( not $got ) {
                $select->remove($fh);
                close $fh;
                next;
            }
            if ( fileno($fh) == fileno($out) ) {
                defined $output ? print {$dest} $buf : ( $stdout .= $buf );
            } else {
                $stderr .= $buf;
            }
        }
    }
    close $dest if defined $dest;
    waitpid $pid, 0;
    my $status = $CHILD_ERROR >> 8;
    $status = 73                       if $write_ok == 0 and not $status;
    $stderr = substr( $stderr, -4096 ) if length($stderr) > 4096;
    return ( $status, $stdout, $stderr );
}

sub _retry {
    my ( $h, $command, $input ) = @_;
    my @delays = _delays();
    my ( $status, $out, $err );
    for my $try ( 0 .. $#delays ) {
        ( $status, $out, $err ) = _ssh( $h, $command, $input );
        return ( $status, $out, $err ) if not $status or $status == 44;
        sleep $delays[$try]            if $try < $#delays;
    }
    refuse( 'ssh holder command failed after retries : %s', $err );
}

our $TEST_REQUEST;

sub _request_count {
    my ( $kind, $items ) = @_;
    $TEST_REQUEST->( $kind, $items ) if ref $TEST_REQUEST;
    return;
}

sub _result {
    my ( $h, $command ) = @_;
    _request_count( qw| single |, 1 );
    my @delays = _delays();
    my ( $status, $out, $err );
    for my $try ( 0 .. $#delays ) {
        ( $status, $out, $err ) = _ssh( $h, $command );
        return ( $status, $out, $err )
            if not $status or $status == 44;
        sleep $delays[$try] if $try < $#delays;
    }
    refuse( 'ssh holder read failed after retries : %s', $err );
}

## signed changes are not blindly retried : a lost reply must not turn the
## same counter into a replay. a rerun reserves a fresh counter instead. an
## explicit replay reply permits one resynchronized request with a new nonce
sub _signed {
    my ( $h, $op, $args, $input ) = @_;
    my ( $root, $target ) = _root($h);
    my $make_command = sub {
        my $floor = shift;
        my $token = request_token( $root, $target, $op, $args, $floor );
        if ( $op eq 'put-head' or $op eq 'put-list' ) {
            return join ' ', $op, @{$args}{qw| path size |}, $token;
        } elsif ( $op eq 'move' ) {
            return join ' ', $op, @{$args}{qw| from to |}, $token;
        } elsif ( $op eq 'migrate' ) {
            return join ' ', $op, @{$args}{qw| name tag |}, $token;
        } elsif ( $op eq 'purge-day' or $op eq 'delete' ) {
            return join ' ', $op, $args->{'path'}, $token;
        }
        refuse( 'unknown signed holder operation : %s', $op );
    };
    my $command = $make_command->();
    my ( $status, undef, $err ) = _ssh( $h, $command, $input );
    if (    $status == 8
        and $err =~ m|\An7fs-receive : replayed holder request ([0-9]+)\n\z| )
    {
        defined sysseek( $input, 0, 0 )
            or refuse('cannot rewind the signed holder upload')
            if ref $input;
        $command = $make_command->($1);
        ( $status, undef, $err ) = _ssh( $h, $command, $input );
    }
    return $status                                      if $status == 44;
    refuse( 'signed holder %s failed : %s', $op, $err ) if $status;
    return 0;
}

sub holder_mkdir {
    my $h = holder_parse(shift);
    return make_dirs( $h->{'dir'}, 0700 ) if $h->{'type'} eq qw| local |;
    return                                if $h->{'receiver'};
    _legacy_write( $h, 'mkdir' );
    _retry( $h, 'mkdir -p -- ' . _quote( $h->{'dir'} ) );
    return;
}

sub holder_read {
    my ( $spec, $name ) = @_;
    _canary_observe( $spec, $name, qw| read | );
    local $CANARY_SUPPRESS = 1;
    my $h = holder_parse($spec);
    return read_file( _path( $h, $name ) ) if $h->{'type'} eq qw| local |;
    if ( $h->{'receiver'} ) {
        my $reply
            = _session_call( $h, [ 'get ' . _recv_name( $h, $name ) ] );
        return $reply->[0][0] ? undef : $reply->[0][1] if $reply;
        my $size = holder_size( $spec, $name );
        return undef if not defined $size;
        return ''    if not $size;
        return holder_read_range( $spec, $name, 0, $size );
    }
    my $path = _quote( _path( $h, $name ) );
    my ( $status, $out )
        = _result( $h, "[ -e $path ] || exit 44; cat -- $path" );
    return undef                                   if $status == 44;
    refuse( 'ssh holder read failed : %s', $name ) if $status;
    return $out;
}

## reads on a receiver go through one long-lived 'session' channel per alias :
## requests are pipelined, a window at a time, so a set of reads costs about
## one round trip instead of one ssh start and round trip each. a receiver
## without the verb ends the channel at once : the old per-call path takes
## over for that alias
my %SESSION;
my $SESSION_WINDOW = 64;

sub _session {
    my $h     = shift;
    my $alias = $h->{'alias'};
    return undef if not $h->{'receiver'};
    my $s = $SESSION{$alias};
    ## a forked worker never shares its parent's channel : replies would go ##
    ## to whichever process reads first                                     ##
    $s = $SESSION{$alias} = undef
        if $s and ( $s->{'owner'} // $PID ) != $PID;
    return undef if $s and $s->{'broken'};
    return $s    if $s;
    my $program = $ENV{'N7FS_SSH'} // 'ssh';
    my ( $in, $out ) = ( gensym, gensym );
    my $pid = eval {
        open3(
            $in, $out, '>&STDERR', $program,
            qw| -o BatchMode=yes -o ConnectTimeout=30 -o ServerAliveInterval=11
                -o ServerAliveCountMax=7 |,
            _mux_options(),
            $alias, 'session'
        );
    };
    return ( $SESSION{$alias} = { qw| broken | => 1 } ) && undef
        if not $pid;
    binmode $in;
    binmode $out;
    return $SESSION{$alias} = {
        qw| pid |   => $pid,
        qw| in |    => $in,
        qw| out |   => $out,
        qw| buf |   => '',
        qw| owner | => $PID
    };
}

sub _session_close {
    my ( $alias, $broken ) = @_;
    my $s = $SESSION{$alias} or return;
    close $s->{'in'}  if $s->{'in'};
    close $s->{'out'} if $s->{'out'};
    waitpid $s->{'pid'}, 0 if $s->{'pid'};
    $SESSION{$alias} = $broken ? { qw| broken | => 1 } : undef;
    delete $SESSION{$alias} if not $broken;
    return;
}

## the session waitpid must not turn a failing exit status into 0 ##
END {
    local $CHILD_ERROR;
    _session_close($ARG)
        for grep { ( $SESSION{$ARG}{'owner'} // -1 ) == $PID } keys %SESSION;
}

## a reply silent for this long ends the session instead of hanging ##
my $SESSION_STALL = $ENV{'N7FS_SESSION_STALL'} // 120;
## N7FS_SESSION_TRACE=<file> appends every request and reply header there, ##
## =1 writes them to stderr                                                ##
my $TRACE;

sub _trace {
    my $path = $ENV{'N7FS_SESSION_TRACE'} // return;
    if ( not $TRACE ) {
        ## 1 is stderr, anything else a file to append to ##
        open(
            $TRACE,
            $path eq '1' ? '>&STDERR' : '>>:raw',
            $path eq '1' ? ()         : $path
        ) or return;
        $TRACE->autoflush(1);
    }
    print {$TRACE} @_, "\n";
    return;
}

sub _session_fill {
    my ( $s, $want ) = @_;
    while ( length $s->{'buf'} < $want ) {
        if ( not IO::Select->new( $s->{'out'} )->can_read($SESSION_STALL) ) {
            warn ": n7fs : holder session silent for "
                . "$SESSION_STALL s, waiting for $want bytes with "
                . length( $s->{'buf'} )
                . " buffered after "
                . ( $s->{'sent'} // 0 )
                . " requests and "
                . ( $s->{'answered'} // 0 )
                . " replies\n";
            return 0;
        }
        my $got = sysread( $s->{'out'}, $s->{'buf'}, 1048576,
            length $s->{'buf'} );
        return 0 if not $got;
    }
    return 1;
}

## payload windows stay bounded by bytes as well as by request count ##
my $BATCH_WINDOW_BYTES = $ENV{'N7FS_BATCH_WINDOW_BYTES'} // 256 * 1024**2;

sub _session_write {
    my ( $s, $bytes ) = @_;
    my $at = 0;
    while ( $at < length $bytes ) {
        my $put = syswrite( $s->{'in'}, $bytes, length($bytes) - $at, $at );
        return 0 if not $put;
        $at += $put;
    }
    return 1;
}

## [ status, bytes ] per request line, in order ; undef when the channel
## failed before any reply : the caller then reads the old way
sub _session_call {
    my ( $h, $requests ) = @_;
    my $s = _session($h) or return undef;
    my @reply;
    my @todo = @{$requests};
    while (@todo) {
        my ( @part, $part_bytes );
        $part_bytes = 0;
        while ( @todo and @part < $SESSION_WINDOW ) {
            my $next = ref $todo[0] ? length( $todo[0][1] ) : 0;
            last
                if @part
                and $part_bytes + $next > $BATCH_WINDOW_BYTES;
            $part_bytes += $next;
            push @part, shift @todo;
        }
        _request_count( qw| session |, scalar @part );
        $s->{'sent'} += @part;
        _trace( "$PID $h->{'alias'} > ", ref $ARG ? $ARG->[0] : $ARG )
            for @part;
        my $ok = 1;
        {
            local $SIG{'PIPE'} = 'IGNORE';
            foreach my $request (@part) {
                my $line = ref $request ? $request->[0] : $request;
                $ok = _session_write( $s, "$line\n" );
                $ok = _session_write( $s, $request->[1] )
                    if $ok and ref $request;
                last if not $ok;
            }
        }
        foreach my $request (@part) {
            my $line_end;
            while ( $ok
                and ( $line_end = index $s->{'buf'}, "\n" ) < 0 ) {
                $ok = _session_fill( $s, length( $s->{'buf'} ) + 1 );
            }
            if ( not $ok ) {
                _session_close( $h->{'alias'}, 1 );
                return undef if not @reply;
                refuse( 'holder session ended : %s', $h->{'alias'} );
            }
            my ( $status, $size )
                = substr( $s->{'buf'}, 0, $line_end ) =~ m|\A(\d+) (\d+)\z|
                or refuse('holder session reply is invalid');
            substr( $s->{'buf'}, 0, $line_end + 1, '' );
            _session_fill( $s, $size )
                or
                refuse( 'holder session reply is short : %s', $h->{'alias'} );
            push @reply, [ 0 + $status, substr( $s->{'buf'}, 0, $size, '' ) ];
            $s->{'answered'}++;
            _trace("$PID $h->{'alias'} < $status $size");
        }
    }
    return \@reply;
}

## many whole blobs in a few ssh calls : { name => bytes }, a missing one is
## left out. one call per read waits a full round trip each time
sub holder_read_many {
    my ( $spec, $names ) = @_;
    _canary_observe( $spec, $ARG, qw| read-many | ) for @{$names};
    local $CANARY_SUPPRESS = 1;
    my $h = holder_parse($spec);
    my %got;
    if ( $h->{'type'} eq qw| local | ) {
        foreach my $name ( @{$names} ) {
            my $bytes = read_file( _path( $h, $name ) );
            $got{$name} = $bytes if defined $bytes;
        }
        return \%got;
    }
    if ( $h->{'receiver'} ) {
        my $reply = _session_call( $h,
            [ map { 'get ' . _recv_name( $h, $ARG ) } @{$names} ] );
        if ($reply) {
            foreach my $i ( 0 .. $#{$names} ) {
                $got{ $names->[$i] } = $reply->[$i][1]
                    if $reply->[$i][0] == 0;
            }
            return \%got;
        }
    }
    my @todo = @{$names};
    while (@todo) {
        my @part = splice @todo, 0, 200;
        my ( %local, $command );
        if ( $h->{'receiver'} ) {
            %local   = map { _recv_name( $h, $ARG ) => $ARG } @part;
            $command = join ' ', 'get', sort keys %local;
        } else {
            ## the reply names each blob by its bare name, not its path : a
            ## path may read differently at the holder [ symlinks, rewrites ]
            %local   = map { $ARG => $ARG } @part;
            $command = join ' ', 'for f in',
                ( map { _quote( _path( $h, $ARG ) ) } sort @part ),
                '; do [ -f "$f" ] || continue ; '
                . q!printf '%s %s\n' "${f##*/}" "$(wc -c < "$f")" ; !
                . 'cat -- "$f" ; done';
        }
        my ( $status, $out ) = _result( $h, $command );
        refuse( 'holder batch read failed : %s', $part[0] ) if $status;
        my $at = 0;
        while ( $at < length $out ) {
            my $end = index $out, "\n", $at;
            refuse('holder batch read reply is invalid') if $end < 0;
            my ( $remote, $size )
                = substr( $out, $at, $end - $at ) =~ m|\A(\S+) (\d+)\z|
                or refuse('holder batch read reply is invalid');
            refuse('holder batch read reply names an unasked blob')
                if not exists $local{$remote};
            refuse('holder batch read reply is short')
                if $end + 1 + $size > length $out;
            $got{ $local{$remote} } = substr $out, $end + 1, $size;
            $at = $end + 1 + $size;
        }
    }
    return \%got;
}

sub holder_size {
    my ( $spec, $name ) = @_;
    my $h = holder_parse($spec);
    return -s _path( $h, $name ) if $h->{'type'} eq qw| local |;
    if ( $h->{'receiver'} ) {
        my $remote = _recv_name( $h, $name );
        my $reply  = _session_call( $h, ["has $remote"] );
        return $reply->[0][0] ? undef : 0 + $reply->[0][1] if $reply;
        my ( $status, $out ) = _result( $h, "has $remote" );
        refuse( 'ssh holder size failed : %s', $name ) if $status;
        return undef                                   if not length $out;
        refuse( 'ssh holder size reply is invalid : %s', $name )
            if $out !~ m|\A\Q$remote\E (\d+)\n\z|;
        return 0 + $1;
    }
    my $path = _quote( _path( $h, $name ) );
    my ( $status, $out )
        = _result( $h, "[ -e $path ] || exit 44; wc -c < $path" );
    return undef if $status == 44;
    refuse( 'ssh holder size failed : %s', $name )
        if $status or $out !~ m|\A\s*(\d+)|;
    return 0 + $1;
}

## every blob name with its size and holder-side mtime, in one listing.  the
## mtime is the blob's age at the holder, what gc's grace reads ; ssh gets it
## in the same single call, never one call per blob
sub _receiver_list {
    my ( $h, $rel ) = @_;
    my $dir = _recv_name( $h, $rel // '' );
    $dir =~ s|/\z||;
    my $command = join ' ', 'list', length $dir ? $dir : ();
    return _result( $h, $command );
}

## age decisions use the holder's clock, on the same scale as its mtimes
sub holder_now {
    my $spec = shift;
    my $h    = holder_parse($spec);
    return ntime_now() if $h->{'type'} eq qw| local |;
    my ( $status, $out )
        = _result( $h, $h->{'receiver'} ? 'time' : 'date +%s' );
    refuse('holder clock query failed') if $status;
    my ($seconds) = $out =~ m|\A\s*(\d+)|;
    refuse('holder clock reply is invalid') if not defined $seconds;
    return unix_to_ntime( $seconds + 0 );
}

sub holder_stats {
    my $spec = shift;
    my $h    = holder_parse($spec);
    my %stat;
    if ( $h->{'type'} eq qw| local | ) {
        opendir( my $dh, $h->{'dir'} ) or return {};
        foreach my $name ( readdir $dh ) {
            next if $name !~ m|\A[A-Z2-7]{77}\z|;
            my @st = CORE::stat "$h->{'dir'}/$name";
            next if not @st;
            $stat{$name} = {
                qw| size |  => $st[7],
                qw| mtime | => unix_to_ntime( $st[9] )
            };
        }
        closedir $dh;
        return \%stat;
    }
    if ( $h->{'receiver'} ) {
        my ( $status, $out ) = _receiver_list( $h, '' );
        return {}                           if $status == 44;
        refuse('ssh holder listing failed') if $status;
        foreach my $line ( split m|\n|, $out ) {
            my ( $kind, $name, $size, $mtime ) = split ' ', $line;
            next
                if ( $kind // '' ) ne 'f'
                or not defined $mtime
                or $name !~ m|\A[A-Z2-7]{77}\z|;
            $stat{$name} = {
                qw| size |  => $size + 0,
                qw| mtime | => unix_to_ntime( $mtime + 0 )
            };
        }
        return \%stat;
    }
    ## one ssh call : stat every checksum-shaped name in a shell loop ##
    my ( $status, $out ) = _result( $h,
              'cd '
            . _quote( $h->{'dir'} )
            . ' && for f in *; do case $f in [A-Z2-7]*) stat '
            . '-c \'%n %s %Y\' -- "$f" 2>/dev/null;; esac; done' );
    refuse('ssh holder listing failed') if $status;
    foreach my $line ( split m|\n|, $out ) {
        my ( $name, $size, $mtime ) = split ' ', $line;
        next if not defined $mtime or $name !~ m|\A[A-Z2-7]{77}\z|;
        $stat{$name} = {
            qw| size |  => $size + 0,
            qw| mtime | => unix_to_ntime( $mtime + 0 )
        };
    }
    return \%stat;
}

## every blob name with its size, in one listing ##
sub holder_sizes {
    my $spec  = shift;
    my $stats = holder_stats($spec);
    return { map { $ARG => $stats->{$ARG}{'size'} } keys %{$stats} };
}

## mkdir -p of a relative path inside the holder [ trash day dirs ] ##
sub holder_make_path {
    my ( $spec, $rel, $mode ) = @_;
    my $h = holder_parse($spec);
    _rel_ok($rel);
    return make_dirs( "$h->{'dir'}/$rel", $mode // 0700 )
        if $h->{'type'} eq qw| local |;
    return if $h->{'receiver'};
    _legacy_write( $h, 'mkdir' );
    _retry( $h, 'mkdir -p -- ' . _quote("$h->{'dir'}/$rel") );
    return;
}

## a rename inside the holder, never across filesystems ; both directory ##
## entries are synced, the removal at the source and the arrival at the  ##
## target, so a crash cannot lose or duplicate the name                  ##
sub holder_move {
    my ( $spec, $from, $to ) = @_;
    my $h = holder_parse($spec);
    _rel_ok($_) for ( $from, $to );
    if ( $h->{'type'} eq qw| local | ) {
        rename( "$h->{'dir'}/$from", "$h->{'dir'}/$to" )
            or refuse( 'cannot move %s : %s', $from, $OS_ERROR );
        sync_dir( _rel_path( $h, _rel_dir($from) ) );
        sync_dir( _rel_path( $h, _rel_dir($to) ) );
        return;
    }
    if ( $h->{'receiver'} ) {
        if (    $from =~ m|\A([A-Z2-7]{77})\z|
            and $to =~ m|\A(r-[A-Z2-7]{7})/\Q$from\E\z| ) {
            _signed( $h, 'migrate',
                { qw| name | => $from, qw| tag | => $1 } );
            return;
        }
        _signed(
            $h, 'move',
            {   qw| from | => _recv_name( $h, $from ),
                qw| to |   => _recv_name( $h, $to ),
            }
        );
        return;
    }
    _legacy_write( $h, 'move' );
    _retry( $h,
              'mv -f -- '
            . _quote("$h->{'dir'}/$from") . ' '
            . _quote("$h->{'dir'}/$to") );
    foreach my $d ( _rel_dir($from), _rel_dir($to) ) {
        my ( $s, undef, $e )
            = _ssh( $h, 'sync -- ' . _quote( _rel_path( $h, $d ) ) );
        warn ": n7fs : remote directory sync unavailable : $e" if $s;
    }
    return;
}

## trash day directories with their holder-side mtime ##
sub holder_trash_days {
    my $spec = shift;
    my $h    = holder_parse($spec);
    my %day;
    if ( $h->{'type'} eq qw| local | ) {
        opendir( my $dh, "$h->{'dir'}/.trash" ) or return {};
        foreach my $d ( readdir $dh ) {
            next if $d !~ m|\A(?:[0-9]{14}\|\d{4}-\d{2}-\d{2})\z|;
            my @st = CORE::stat "$h->{'dir'}/.trash/$d";
            $day{$d} = unix_to_ntime( $st[9] ) if @st;
        }
        closedir $dh;
        return \%day;
    }
    if ( $h->{'receiver'} ) {
        my ( $status, $out ) = _receiver_list( $h, '.trash' );
        return {}                          if $status == 44;
        refuse('ssh trash listing failed') if $status;
        foreach my $line ( split m|\n|, $out ) {
            my ( $kind, $d, $mtime ) = split ' ', $line;
            next
                if ( $kind // '' ) ne 'd'
                or not defined $mtime
                or $d !~ m|\A(?:[0-9]{14}\|\d{4}-\d{2}-\d{2})\z|;
            $day{$d} = unix_to_ntime( $mtime + 0 );
        }
        return \%day;
    }
    my ( $status, $out ) = _result( $h,
              'cd '
            . _quote( $h->{'dir'} )
            . ' && for d in .trash/*/; do [ -d "$d" ] && '
            . 'stat -c \'%n %Y\' -- "$d" 2>/dev/null; done' );
    refuse('ssh trash listing failed') if $status;
    foreach my $line ( split m|\n|, $out ) {
        my ( $path, $mtime ) = split ' ', $line;
        next if not defined $mtime;
        my ($d)
            = $path =~ m|\A[.]trash/((?:[0-9]{14}\|\d{4}-\d{2}-\d{2}))/\z|;
        $day{$d} = unix_to_ntime( $mtime + 0 ) if defined $d;
    }
    return \%day;
}

## every trashed blob : day -> name -> size ##
sub holder_trash_list {
    my $spec = shift;
    my $h    = holder_parse($spec);
    my %list;
    if ( $h->{'type'} eq qw| local | ) {
        foreach my $d ( keys %{ holder_trash_days($spec) } ) {
            opendir( my $dh, "$h->{'dir'}/.trash/$d" ) or next;
            foreach my $n ( readdir $dh ) {
                next if $n !~ m|\A[A-Z2-7]{77}\z|;
                $list{$d}{$n} = -s "$h->{'dir'}/.trash/$d/$n";
            }
            closedir $dh;
        }
        return \%list;
    }
    if ( $h->{'receiver'} ) {
        foreach my $d ( keys %{ holder_trash_days($spec) } ) {
            my ( $status, $out ) = _receiver_list( $h, ".trash/$d" );
            next                               if $status == 44;
            refuse('ssh trash listing failed') if $status;
            foreach my $line ( split m|\n|, $out ) {
                my ( $kind, $n, $size, $mtime ) = split ' ', $line;
                next
                    if ( $kind // '' ) ne 'f'
                    or not defined $mtime
                    or $n !~ m|\A[A-Z2-7]{77}\z|;
                $list{$d}{$n} = $size + 0;
            }
        }
        return \%list;
    }
    my ( $status, $out ) = _result( $h,
              'cd '
            . _quote( $h->{'dir'} )
            . ' && for f in .trash/*/*; do [ -f "$f" ] && '
            . 'stat -c \'%n %s\' -- "$f" 2>/dev/null; done' );
    refuse('ssh trash listing failed') if $status;
    foreach my $line ( split m|\n|, $out ) {
        my ( $path, $size ) = split ' ', $line;
        next if not defined $size;
        my ( $d, $n )
            = $path
            =~ m|\A[.]trash/((?:[0-9]{14}\|\d{4}-\d{2}-\d{2}))/([A-Z2-7]{77})\z|;
        $list{$d}{$n} = $size + 0 if defined $n;
    }
    return \%list;
}

## one trash day directory, actually removed [ holder-trash-purge -delete ] ##
sub holder_remove_day {
    my ( $spec, $rel ) = @_;
    my $h = holder_parse($spec);
    refuse('invalid trash day path')
        if ( $rel // '' ) !~ m|\A\.trash/(?:[0-9]{14}\|\d{4}-\d{2}-\d{2})\z|;
    if ( $h->{'type'} eq qw| local | ) {
        remove_tree("$h->{'dir'}/$rel")
            or refuse( 'cannot remove %s', $rel );
        sync_dir("$h->{'dir'}/.trash");
        return;
    }
    if ( $h->{'receiver'} ) {
        _signed( $h, 'purge-day', { qw| path | => _recv_name( $h, $rel ) } );
        return;
    }
    _legacy_write( $h, 'delete' );
    _retry( $h, 'rm -rf -- ' . _quote("$h->{'dir'}/$rel") );
    my ( $s, undef, $e )
        = _ssh( $h, 'sync -- ' . _quote("$h->{'dir'}/.trash") );
    warn ": n7fs : remote trash sync unavailable : $e" if $s;
    return;
}

sub holder_delete {
    my ( $spec, $name ) = @_;
    my $h = holder_parse($spec);
    return unlink( _path( $h, $name ) ) if $h->{'type'} eq qw| local |;
    if ( $h->{'receiver'} ) {
        _signed( $h, 'delete', { qw| path | => _recv_name( $h, $name ) } );
        return;
    }
    _legacy_write( $h, 'delete' );
    _retry( $h, 'rm -f -- ' . _quote( _path( $h, $name ) ) );
    return;
}

sub holder_read_range {
    my ( $spec, $name, $offset, $len ) = @_;
    _canary_observe( $spec, $name, qw| range | );
    local $CANARY_SUPPRESS = 1;
    refuse('invalid holder range')
        if $offset !~ m|\A\d+\z| or $len !~ m|\A[1-9]\d*\z|;
    my $h    = holder_parse($spec);
    my $path = _path( $h, $name );
    if ( $h->{'type'} eq qw| local | ) {
        open( my $fh, '<:raw', $path ) or return undef;
        seek $fh, $offset, 0;
        my $got = read( $fh, my $buf, $len );
        close $fh;
        return $buf;
    }
    if ( $h->{'receiver'} ) {
        my $remote = _recv_name( $h, $name );
        my $reply  = _session_call( $h, ["get-range $remote $offset $len"] );
        return $reply->[0][0] ? undef : $reply->[0][1] if $reply;
        my ( $status, $out )
            = _result( $h, "get-range $remote $offset $len" );
        return undef                                     if $status == 44;
        refuse( 'holder range read failed : %s', $name ) if $status;
        return $out;
    }
    my $quoted = _quote($path);
    my $start  = $offset + 1;
    my ( $status, $out )
        = _result( $h,
        "[ -e $quoted ] || exit 44; tail -c +$start $quoted | head -c $len" );
    return undef                                     if $status == 44;
    refuse( 'holder range read failed : %s', $name ) if $status;
    return $out;
}

sub holder_download {
    my ( $spec, $name, $local ) = @_;
    _canary_observe( $spec, $name, qw| download | );
    local $CANARY_SUPPRESS = 1;
    my $h = holder_parse($spec);
    if ( $h->{'type'} eq qw| local | ) {
        link( _path( $h, $name ), $local )
            or refuse('cannot spool local content');
        return;
    }
    my $remote_size = holder_size( $spec, $name );
    refuse('remote content is missing') if not defined $remote_size;
    my @delays = _delays();
    my $path   = _quote( _path( $h, $name ) );
    my $status = 1;
    for my $try ( 0 .. $#delays ) {
        my $have = -s $local // 0;
        refuse('download spool is larger than remote content')
            if $have > $remote_size;
        last if $have == $remote_size;
        ## resume : only the bytes after what the spool holds ##
        my $read
            = $h->{'receiver'} ? join( ' ',
            'get-range', _recv_name( $h, $name ),
            $have,       $remote_size - $have )
            : $have ? 'tail -c +' . ( $have + 1 ) . " -- $path"
            :         "cat -- $path";
        ($status) = _ssh( $h, $read, undef, $local );
        ## a clean exit with bytes missing is a short read : the next try ##
        ## appends the rest                                               ##
        $status = 1 if not $status and ( -s $local // 0 ) != $remote_size;
        last        if not $status;
        sleep $delays[$try] if $try < $#delays;
    }
    refuse('holder download failed after retries') if $status;
    refuse('holder download size mismatch')
        if ( -s $local // -1 ) != $remote_size;
    return;
}

sub holder_verify {
    my ( $spec, $name, $local, $kind ) = @_;
    _canary_observe( $spec, $name, qw| verify | );
    local $CANARY_SUPPRESS = 1;
    my $expected    = -s $local;
    my $remote_size = holder_size( $spec, $name );
    refuse( 'holder readback size mismatch for %s', $name )
        if not defined $remote_size or $remote_size != $expected;
    if ( $kind eq qw| pack | ) {
        ## a pack is checked by two random ranges, not read back whole ##
        for ( 1 .. 2 ) {
            my $len = $expected < 65536 ? $expected : 65536;
            my $offset
                = unpack( 'N', random_bytes(4) ) % ( $expected - $len + 1 );
            my $remote = holder_read_range( $spec, $name, $offset, $len );
            open( my $cf, '<:raw', $local ) or refuse('cannot read pack');
            seek $cf, $offset, 0;
            read( $cf, my $local_part, $len );
            close $cf;
            refuse( 'holder pack readback mismatch for %s', $name )
                if not defined $remote or $remote ne $local_part;
        }
        return 1;
    }
    if ( $kind ne qw| content | and $expected > $BATCH_WINDOW_BYTES ) {
        ## a full readback in window-sized ranges : the same check without ##
        ## holding the blob twice in memory [ 2026-12-03 oom on azurum ]   ##
        open( my $cf, '<:raw', $local ) or refuse('cannot read spooled blob');
        for ( my $offset = 0; $offset < $expected; ) {
            my $len = $expected - $offset;
            $len = $BATCH_WINDOW_BYTES if $len > $BATCH_WINDOW_BYTES;
            my $remote = holder_read_range( $spec, $name, $offset, $len );
            seek $cf, $offset, 0;
            read( $cf, my $local_part, $len );
            refuse( 'holder readback checksum mismatch for %s', $name )
                if not defined $remote or $remote ne $local_part;
            $offset += $len;
        }
        close $cf;
        return 1;
    }
    if ( $kind ne qw| content | ) {
        my $back = holder_read( $spec, $name );
        refuse( 'holder readback checksum mismatch for %s', $name )
            if not defined $back
            or $back ne read_file($local);
        return 1;
    }
    open( my $fh, '<:raw', $local ) or refuse('cannot read spooled blob');
    my $head = '';
    read( $fh, $head, 26 );
    my $chunks = unpack qw| Q> |, substr( $head, 18, 8 );
    my @offsets;
    my $pos = 26;
    for my $index ( 0 .. $chunks - 1 ) {
        read( $fh, my $len_raw, 4 );
        my $len = unpack qw| N |, $len_raw;
        push @offsets, [ $pos, $len ];
        $pos += 4 + $len;
        seek $fh, $len, 1;
    }
    my $pick = $chunks > 1 ? unpack( 'N', random_bytes(4) ) % $chunks : 0;
    for my $index ( 0, $pick ) {
        my ( $offset, $len ) = $offsets[$index]->@*;
        my $remote = holder_read_range( $spec, $name, $offset, $len );
        open( my $cf, '<:raw', $local );
        seek $cf, $offset, 0;
        read( $cf, my $local_chunk, $len );
        close $cf;
        refuse( 'holder chunk readback mismatch for %s', $name )
            if not defined $remote or $remote ne $local_chunk;
    }
    close $fh;
    return 1;
}

## keyless integrity : a blob's name is the bmw384 base32 of its own        ##
## ciphertext, so a holder verifies every byte it keeps without any key.    ##
## with a nonce the digest runs over nonce-bytes + blob-bytes : home sends  ##
## one nonce to two holders and compares their answers, without reading the ##
## blobs. the head is never named by its checksum -- list-less scrub        ##
## reports it among the bad, so verification always passes the map's blob   ##
## names [ holder-check -scrub, n7fs holder-scrub ]                         ##
sub _scrub_bytes {
    my ( $path, $name, $nonce ) = @_;
    open( my $fh, '<:raw', $path ) or return undef;
    my $ctx = Digest::BMW->new(384);
    $ctx->add($nonce) if defined $nonce;
    while (1) {
        my $got = sysread( $fh, my $buf, 1048576 );
        if ( not defined $got ) { close $fh; return undef }
        last if $got == 0;
        $ctx->add($buf);
    }
    close $fh;
    return bmw_b32( $ctx->digest );
}

sub _scrub_result {
    return {
        qw| ok |      => 0,
        qw| bad |     => [],
        qw| missing | => [],
        qw| answer |  => {}
    };
}

## every name checked against its own bytes, streamed : nothing large in ##
## memory                                                                ##
sub _scrub_dir {
    my ( $dir, $names, $nonce ) = @_;
    my @list = @{ $names // [] };
    if ( not @list ) {
        opendir( my $dh, $dir ) or refuse('cannot list the holder');
        @list = sort grep {m|\A[A-Z2-7]{77}\z|} readdir $dh;
        closedir $dh;
        $names = AMOS7::N7FS::Canary::maintenance_names( $dir, \@list );
        @list  = @{$names};
    }
    my $result = _scrub_result();
    foreach my $name (@list) {
        my $path = "$dir/$name";
        if ( not -e $path ) { push $result->{'missing'}->@*, $name; next }
        my $digest = _scrub_bytes( $path, $name, $nonce );
        refuse('cannot read a blob during scrub') if not defined $digest;
        if ( defined $nonce ) {
            ## the answer is the digest : home compares two holders ##
            $result->{'ok'}++;
            $result->{'answer'}{$name} = $digest;
        } elsif ( $digest eq $name ) {
            $result->{'ok'}++;
        } else {
            push $result->{'bad'}->@*, $name;
        }
    }
    return $result;
}

sub _scrub_parse {
    my ( $out, $tag ) = @_;
    my $result = _scrub_result();
    foreach my $line ( split m|\n|, $out // '' ) {
        my ( $state, $name, $digest ) = split ' ', $line;
        ## the receiver echoes the asked name : the subdir prefix is ours ##
        $name =~ s|\A\Q$tag\E/|| if defined $tag;
        if    ( $state eq qw| ok | ) { $result->{'ok'}++ }
        elsif ( $state eq qw| ans | ) {
            $result->{'ok'}++;
            $result->{'answer'}{$name} = $digest;
        } elsif ( $state eq qw| bad | ) {
            push $result->{'bad'}->@*, $name;
        } elsif ( $state eq qw| missing | ) {
            push $result->{'missing'}->@*, $name;
        }
    }
    return $result;
}

sub _scrub_clean {
    my $result = shift;
    $result->{'clean'}
        = $result->{'bad'}->@* || $result->{'missing'}->@* ? 0 : 1;
    return $result;
}

sub holder_scrub {
    my ( $spec, $names, $nonce, $tag ) = @_;
    my $h = holder_parse($spec);
    refuse('scrub nonce is invalid')
        if defined $nonce
        and $nonce !~ m|\A[A-Z2-7]{1,64}\z|;
    refuse( 'invalid root subdirectory tag [ %s ]', $tag // '' )
        if defined $tag and $tag !~ m|\Ar-[A-Z2-7]{7}\z|;
    my @names = @{ $names // [] };
    refuse('invalid blob name')
        if grep { $ARG !~ m|\A[A-Z2-7]{77}\z| } @names;
    @names = @{ AMOS7::N7FS::Canary::maintenance_names( $spec, \@names ) }
        if @names;
    return _scrub_clean( _scrub_dir( "$h->{'dir'}/$tag", \@names, $nonce ) )
        if $h->{'type'} eq qw| local | and defined $tag;
    return _scrub_clean( _scrub_dir( $h->{'dir'}, \@names, $nonce ) )
        if $h->{'type'} eq qw| local |;
    ## ssh : the restricted receiver answers scrub -- read-only, keyless ##
    if ( defined $tag and not @names ) {
        ## a list-less scrub of a subdirectory lists it first : the   ##
        ## receiver's own list-less form reads the holder's top level ##
        @names
            = sort keys %{ holder_stats( holder_sub_spec( $spec, $tag ) ) };
        return _scrub_clean( _scrub_result() ) if not @names;
    }
    my @delays = _delays();
    my $result = _scrub_result();
    ## keep every command line short ##
    for ( my $i = 0; $i < @names or $i == 0; $i += 400 ) {
        my @part
            = @names[ $i .. ( $i + 399 < $#names ? $i + 399 : $#names ) ];
        my @asked   = defined $tag ? map {"$tag/$ARG"} @part : @part;
        my $request = join ' ', qw| scrub |,
            ( defined $nonce ? ( '-nonce', $nonce ) : () ), @asked;
        my ( $status, $out, $err );
        for my $try ( 0 .. $#delays ) {
            ( $status, $out, $err ) = _ssh( $h, $request );
            last                if not $status or $status == 7;
            sleep $delays[$try] if $try < $#delays;
        }
        ## 7 is the answer too [ corruption or absence ], not a failure ##
        refuse( 'holder scrub failed : %s', $err )
            if $status and $status != 7;
        my $part_result = _scrub_parse( $out, $tag );
        $result->{'ok'} += $part_result->{'ok'};
        push $result->{'bad'}->@*,     $part_result->{'bad'}->@*;
        push $result->{'missing'}->@*, $part_result->{'missing'}->@*;
        $result->{'answer'}{$ARG} = $part_result->{'answer'}{$ARG}
            foreach keys $part_result->{'answer'}->%*;
    }
    return _scrub_clean($result);
}

## many blobs in bounded ssh batches instead of several calls each : one size
## probe, tar uploads into temporary subdirectories moved into place only
## where no blob exists, tar readbacks compared byte for byte
## [ no foreign hash on the holder : receiver holders scrub by BMW names ]. a
## commit writes up to 1024 map shards, so a per-blob put turned a place into
## days [ 2026-11-14 ]. items are [ local path, name, kind ] with the spool
## file named like its blob ; receiver holders, content and odd items go one
## by one
sub holder_put_batch {
    my ( $spec, $items ) = @_;
    my $h = holder_parse($spec);
    my ( @batch, @single );
    foreach my $item ( @{$items} ) {
        my ( $local, $name, $kind ) = @{$item};
        my ($base) = $local =~ m|([^/]+)\z|;
        if (    $h->{'type'} eq qw| ssh |
            and not $h->{'receiver'}
            and $kind ne qw| content |
            and $kind ne qw| pack |
            and $kind ne qw| head |
            and ( $base // '' ) eq $name
            and $name =~ m|\A[A-Z2-7]{77}\z| ) {
            push @batch, $item;
        } else {
            push @single, $item;
        }
    }
    if ( @batch < 2 ) {
        push @single, @batch;
        @batch = ();
    }
    @single = _session_put_batch( $h, \@single ) if $h->{'receiver'};
    holder_put( $spec, $ARG->[0], $ARG->[1], $ARG->[2], 0 ) for @single;
    return if not @batch;
    ## a remote command string is capped at 128 KiB [ MAX_ARG_STRLEN ] : ##
    ## groups of 1000 names stay near 78 KiB                             ##
    while ( @batch > 1000 ) {
        holder_put_batch( $spec, [ splice @batch, 0, 1000 ] );
    }

    _legacy_write( $h, 'put-batch' );
    my %item  = map { $ARG->[1] => $ARG } @batch;
    my @names = sort keys %item;
    my $dir   = _quote( $h->{'dir'} );
    my ( $status, $out, $err ) = _result( $h,
              "cd $dir || exit 44 ; for n in @names ; do [ -e \"\$n\" ] && "
            . "printf '%s %s\\n' \"\$n\" \"\$( wc -c < \"\$n\" )\" ; "
            . "done ; exit 0" );
    refuse( 'ssh holder directory missing : %s', $h->{'dir'} ) if $status;
    my %have = map { split m| +| } grep {length} split m|\n|, $out;
    my %size;

    foreach my $name (@names) {
        $size{$name} = -s $item{$name}[0];
        refuse( 'holder final blob has the wrong size : %s', $name )
            if defined $have{$name} and $have{$name} != $size{$name};
    }
    my @groups;
    my ( @group, $group_bytes );
    $group_bytes = 0;
    foreach my $name (@names) {
        if (    @group
            and $group_bytes + $size{$name} > $BATCH_WINDOW_BYTES ) {
            push @groups, [@group];
            @group       = ();
            $group_bytes = 0;
        }
        push @group, $name;
        $group_bytes += $size{$name};
    }
    push @groups, [@group] if @group;

    foreach my $group (@groups) {
        my @part = @{$group};
        my @send = grep { not defined $have{$ARG} } @part;
        if (@send) {
            require Archive::Tar;
            my $tar = Archive::Tar->new;
            foreach my $name (@send) {
                $tar->add_data( $name, read_file( $item{$name}[0] ) );
            }
            my $stream = $tar->write;
            my $tmp    = '.batch.' . b32( random_bytes(8) );
            ## mv only where no blob exists : a rerun after a lost reply is a
            ## no-op
            my @delays = _delays();
            for my $try ( 0 .. $#delays ) {
                ( $status, $out, $err ) = _ssh(
                    $h,
                    "cd $dir || exit 44 ; rm -rf $tmp ; mkdir $tmp && tar -x "
                        . "-f - -C $tmp && for n in @send ; do [ -e \"\$n\" "
                        . "] || mv \"$tmp/\$n\" \"\$n\" ; done ; rc=\$? ; rm "
                        . "-rf $tmp ; sync ; exit \$rc",
                    $stream
                );
                last                if not $status or $status == 44;
                sleep $delays[$try] if $try < $#delays;
            }
            refuse( 'ssh holder batch upload failed : %s', $err ) if $status;
        }
    }
    foreach my $group (@groups) {
        my @part = @{$group};
        ## read back every blob, also those that were already there ##
        ( $status, $out, $err )
            = _result( $h, "cd $dir || exit 44 ; tar -c -f - @part" );
        refuse( 'ssh holder batch readback failed : %s', $err ) if $status;
        require Archive::Tar;
        open( my $back_fh, '<:raw', \$out )
            or refuse('cannot open batch readback');
        my %back = map { $ARG->name => $ARG->get_content }
            Archive::Tar->new($back_fh)->get_files;
        foreach my $name (@part) {
            refuse( 'holder readback checksum mismatch for %s', $name )
                if not defined $back{$name}
                or $back{$name} ne read_file( $item{$name}[0] );
        }
    }
    return;
}

## receiver blobs on the session : sizes, the missing ones put, then readback
## and comparison, each step pipelined. packs and content use sampled ranges
## instead of a second full transfer ; heads and lists stay signed singles
sub _session_put_batch {
    my ( $h, $items ) = @_;
    ## a blob larger than one window is never read whole into a session    ##
    ## message : it goes back to the caller's streaming put [ 2026-12-03 a ##
    ## place worker reached 11.5 GB on one large blob, oom twice ]         ##
    my $batchable = sub {
        my $item = shift;
        return 0 if $item->[2] eq qw| head | or $item->[2] eq qw| list |;
        my $size = -s $item->[0];
        return 0 if defined $size and $size > $BATCH_WINDOW_BYTES;
        return 1;
    };
    my @blobs = grep { $batchable->($ARG) } @{$items};
    my @rest  = grep { not $batchable->($ARG) } @{$items};
    return @{$items} if not @blobs or not _session($h);
    my @remote = map { _recv_name( $h, $ARG->[1] ) } @blobs;
    my @local_size;
    foreach my $item (@blobs) {
        my $size = -s $item->[0];
        refuse( 'cannot read upload spool : %s', $item->[1] )
            if not defined $size;
        push @local_size, $size;
    }
    my $sizes = _session_call( $h, [ map {"has $ARG"} @remote ] )
        or return @{$items};
    my @missing;
    foreach my $i ( 0 .. $#blobs ) {
        if ( $sizes->[$i][0] == 0 ) {
            refuse( 'holder final blob has the wrong size : %s',
                $blobs[$i][1] )
                if $sizes->[$i][1] != $local_size[$i];
            next;
        }
        push @missing, $i;
    }
    for ( my $first = 0; $first < @missing; ) {
        my $last         = $first;
        my $window_bytes = 0;
        while ( $last < @missing and $last - $first < $SESSION_WINDOW ) {
            my $size = $local_size[ $missing[$last] ];
            last
                if $last > $first
                and $window_bytes + $size > $BATCH_WINDOW_BYTES;
            $window_bytes += $size;
            $last++;
        }
        my @put;
        foreach my $at ( $first .. $last - 1 ) {
            my $i    = $missing[$at];
            my $data = read_file( $blobs[$i][0] )
                // refuse( 'cannot read upload spool : %s', $blobs[$i][1] );
            push @put, [ "put $remote[$i] $local_size[$i]", $data ];
        }
        my $done = _session_call( $h, \@put )
            or refuse( 'holder session put failed : %s', $h->{'alias'} );
        refuse( 'receiver upload failed : %s', $ARG->[0] )
            for grep { $ARG->[0] } @{$done};
        $first = $last;
    }
    ## confirmed upload windows end before readback begins ##
    for ( my $first = 0; $first < @blobs; ) {
        my $last         = $first;
        my $window_bytes = 0;
        while ( $last < @blobs and $last - $first < $SESSION_WINDOW ) {
            my $size = $local_size[$last];
            last
                if $last > $first
                and $window_bytes + $size > $BATCH_WINDOW_BYTES;
            $window_bytes += $size;
            $last++;
        }
        my @read;
        foreach my $i ( $first .. $last - 1 ) {
            my ( $name, $kind ) = @{ $blobs[$i] }[ 1, 2 ];
            my $data = read_file( $blobs[$i][0] )
                // refuse( 'cannot read upload spool : %s', $name );
            if ( $kind eq qw| pack | ) {
                for ( 1 .. 2 ) {
                    my $len = length($data) < 65536 ? length($data) : 65536;
                    my $offset
                        = unpack( 'N', random_bytes(4) )
                        % ( length($data) - $len + 1 );
                    push @read,
                        [
                        "get-range $remote[$i] $offset $len",
                        substr( $data, $offset, $len ),
                        $name
                        ];
                }
            } elsif ( $kind eq qw| content | ) {
                refuse('uploaded content header is truncated')
                    if length $data < 26;
                my $chunks = unpack qw| Q> |, substr( $data, 18, 8 );
                my @offsets;
                my $pos = 26;
                for my $index ( 0 .. $chunks - 1 ) {
                    refuse('uploaded content chunk table is truncated')
                        if $pos + 4 > length $data;
                    my $len = unpack qw| N |, substr( $data, $pos, 4 );
                    refuse('uploaded content chunk is truncated')
                        if $pos + 4 + $len > length $data;
                    push @offsets, [ $pos, 4 + $len ];
                    $pos += 4 + $len;
                }
                my $pick
                    = $chunks > 1
                    ? unpack( 'N', random_bytes(4) ) % $chunks
                    : 0;
                for my $index ( 0, $pick ) {
                    my ( $offset, $len ) = $offsets[$index]->@*;
                    push @read,
                        [
                        "get-range $remote[$i] $offset $len",
                        substr( $data, $offset, $len ),
                        $name
                        ];
                }
            } else {
                push @read, [ "get $remote[$i]", $data, $name ];
            }
        }
        my $back = _session_call( $h, [ map { $ARG->[0] } @read ] )
            or refuse( 'holder session readback failed : %s', $h->{'alias'} );
        foreach my $i ( 0 .. $#read ) {
            refuse( 'holder readback checksum mismatch for %s', $read[$i][2] )
                if $back->[$i][0]
                or $back->[$i][1] ne $read[$i][1];
        }
        $first = $last;
    }
    return @rest;
}

sub holder_put {
    my ( $spec, $local, $name, $kind, $replace ) = @_;
    my $h = holder_parse($spec);
    if ( $h->{'type'} eq qw| local | ) {
        my $final = _path( $h, $name );
        refuse('holder destination exists') if -e $final and not $replace;
        unlink $final                       if $replace  and -e $final;
        link $local, $final or refuse('cannot publish local holder blob');
        ## the directory entry must survive a crash as well ##
        sync_dir( $h->{'dir'} );
        return;
    }
    my $size = -s $local;
    if ( $h->{'receiver'} ) {
        if ( $kind eq qw| head | or $kind eq qw| list | ) {
            refuse('receiver head replacement needs its explicit flag')
                if $kind eq qw| head | and not $replace;
            my $bytes = read_file($local);
            refuse('cannot read the signed upload') if not defined $bytes;
            my $args = {
                qw| path |   => _recv_name( $h, $name ),
                qw| size |   => $size,
                qw| digest | => bmw_b32( bmw384_bytes($bytes) ),
            };
            if ( $kind eq qw| head | ) {
                refuse('new head is truncated') if $size < 24 + 16 + 69;
                my $writer = substr( $bytes, 8, 16 );
                @{$args}{qw| version writer |} = (
                    unpack( qw| Q> |, substr( $bytes, 0, 8 ) ),
                    b32($writer)
                );
            }
            open( my $in, '<:raw', $local )
                or refuse('cannot read upload spool');
            _signed( $h, $kind eq qw| head | ? 'put-head' : 'put-list',
                $args, $in );
            close $in;
            holder_verify( $spec, $name, $local, $kind )
                if $kind eq qw| head |;
            return;
        }
        refuse('receiver put cannot replace a blob') if $replace;
        my $remote   = _recv_name( $h, $name );
        my $existing = holder_size( $spec, $name );
        if ( defined $existing ) {
            refuse( 'holder final blob has the wrong size : %s', $name )
                if $existing != $size;
            holder_verify( $spec, $name, $local, $kind );
            return;
        }
        return
            if not _session_put_batch( $h, [ [ $local, $name, $kind ] ] );
        my @delays = _delays();
        my $status = 1;
        for my $try ( 0 .. $#delays ) {
            open( my $in, '<:raw', $local )
                or refuse('cannot read upload spool');
            ($status) = _ssh( $h, "put $remote $size", $in );
            close $in;
            last                if not $status or $status == 4;
            sleep $delays[$try] if $try < $#delays;
        }
        refuse( 'receiver upload failed for %s', $name ) if $status;
        holder_verify( $spec, $name, $local, $kind );
        return;
    }
    ## one size probe : each one is an ssh round trip ##
    my $existing = $replace ? undef : holder_size( $spec, $name );
    if ( defined $existing and $existing == $size ) {
        holder_verify( $spec, $name, $local, $kind );
        return;
    }
    refuse( 'holder final blob has the wrong size : %s', $name )
        if defined $existing;
    _legacy_write( $h, 'put' );
    my $temp = "$name.upload";
    holder_delete( $spec, $temp ) if $kind ne qw| content |;
    my @delays = _delays();
    my $status = 1;
    for my $try ( 0 .. $#delays ) {
        my $have = holder_size( $spec, $temp ) // 0;
        refuse( 'holder temporary is larger than source : %s', $temp )
            if $have > $size;
        open( my $in, '<:raw', $local ) or refuse('cannot read upload spool');
        seek $in, $have, 0;
        ($status) = _ssh( $h, 'cat >> ' . _quote( _path( $h, $temp ) ), $in );
        close $in;
        last                if not $status;
        sleep $delays[$try] if $try < $#delays;
    }
    refuse( 'ssh upload failed after retries for %s', $temp ) if $status;
    refuse( 'holder upload size mismatch for %s',     $temp )
        if ( holder_size( $spec, $temp ) // -1 ) != $size;
    holder_verify( $spec, $temp, $local, $kind );
    my ( $sync_status, undef, $sync_err )
        = _ssh( $h, 'sync ' . _quote( _path( $h, $temp ) ) );
    warn ": n7fs : remote sync unavailable : $sync_err" if $sync_status;
    _retry( $h,
              'mv -f -- '
            . _quote( _path( $h, $temp ) ) . ' '
            . _quote( _path( $h, $name ) ) );
    ## renaming leaves the directory entry unsynced : persist it too ##
    my ( $dir_status, undef, $dir_err )
        = _ssh( $h, 'sync -- ' . _quote( $h->{'dir'} ) );
    warn ": n7fs : remote directory sync unavailable : $dir_err"
        if $dir_status;
    return;
}

1;

#,,,.,,,,,.,.,,.,,..,,..,,...,.,,,,.,,.,,,.,,,..,,...,...,...,,,.,.,,,,,,,,,.,
#EMIQMQKCJCJD2YR3BYFM5IM4737GUO6YJTN4QARXNVWSNP6JLVSFZ3WGGOX5YWH3G6CN5SIQF7EEI
#\\\|DZXUF5KW737T3TI7PNLW47CVMB64HZ2XCDDLSVSEJDZ3ZJ27J6M \ / AMOS7 \ YOURUM ::
#\[7]IQHP2C7QFT4O3AE264DV4IQG2DAIGP6B4YLT4CWBN5EGFFYW6ACY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
