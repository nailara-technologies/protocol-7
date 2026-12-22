## [:< ##

package AMOS7::N7FS::Canary;    ############################################
our $VERSION = qw| AMOS7::N7FS::Canary-VERSION.OE3YTUA |;

## canary registry bridge and non-interposing linux filesystem observation.

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use Cwd           qw| abs_path |;
use English       qw| $EFFECTIVE_USER_ID $EXECUTABLE_NAME $PROCESS_ID |;
use Sys::Hostname qw| hostname |;

use constant TRUE  => 5;
use constant FALSE => 0;

my $ACTIVE = FALSE;
my $OBSERVER;
my ( %HOLDER, %PATH, %ADDRESS );

sub active { return $ACTIVE }

sub configure {
    my ( $placements, $observer ) = @_;
    ( %HOLDER, %PATH, %ADDRESS ) = ( (), (), () );
    $OBSERVER = ref $observer eq qw| CODE | ? $observer : undef;

    foreach my $p ( @{$placements} ) {
        next if ref $p ne qw| HASH |;
        my $spec = $p->{'holder'} // '';
        my $name = $p->{'name'}   // '';
        next if not length $spec or $name !~ m|\A[A-Z2-7]{77}\z|;
        $HOLDER{ join "\0", $spec, $name } = $p;
        if ( $spec !~ m|\Assh(?:-receiver)?:| ) {
            my $dir = abs_path($spec) // $spec;
            $HOLDER{ join "\0", $dir, $name } = $p;
        }
        my $path = $p->{'path'} // '';
        if ( $path =~ m|\A/| ) {
            $PATH{$path} = $p;
            $PATH{ abs_path($path) // $path } = $p;
        }
        $ADDRESS{ $p->{'address'} } = $p
            if defined $p->{'address'} and length $p->{'address'};
    }
    $ACTIVE = %HOLDER || %PATH ? TRUE : FALSE;
    return $ACTIVE;
}

sub automatic {
    my ( $address, $entry ) = @_;
    return FALSE if $ACTIVE and exists $ADDRESS{ $address // '' };
    return FALSE
        if ref $entry eq qw| HASH |
        and ( ( $entry->{'category'} // '' ) eq qw| canary |
        or defined $entry->{'canary_id'} );
    return TRUE;
}

sub maintenance_names {
    my ( $spec, $names ) = @_;
    return $names if not $ACTIVE;
    return [
        grep {
            not exists $HOLDER{ join "\0", $spec, $ARG }
                and not exists $HOLDER{
                join "\0",
                (   $spec !~ m|\Assh(?:-receiver)?:|
                    ? abs_path($spec) // $spec
                    : $spec
                ),
                $ARG
                }
        } @{$names}
    ];
}

sub _emit {
    my ( $p, $observation ) = @_;
    return if ref $OBSERVER ne qw| CODE |;
    $observation->{'host'} //= hostname();
    $observation->{'pid'}  //= $PROCESS_ID;
    $observation->{'uid'}  //= $EFFECTIVE_USER_ID;
    $observation->{'exe'}  //= $EXECUTABLE_NAME;
    eval { $OBSERVER->( $p, $observation ); 1 };
    return;
}

sub observe_holder {
    my ( $spec, $name, $op, $kind ) = @_;
    return if not $ACTIVE;
    my $p = $HOLDER{ join "\0", $spec, $name };
    if ( not defined $p and $spec !~ m|\Assh(?:-receiver)?:| ) {
        $p = $HOLDER{ join "\0", abs_path($spec) // $spec, $name };
    }
    return if not defined $p;
    _emit(
        $p,
        {   'op'          => $op   // qw| read |,
            'holder_kind' => $kind // qw| local |,
            'root'        => $spec,
            'path'        => $p->{'path'}    // $spec,
            'address'     => $p->{'address'} // $name,
            'layer'       => qw| api |,
        }
    );
    return;
}

sub observe_store {
    my ( $path, $address, $op ) = @_;
    return if not $ACTIVE;
    my $p = $PATH{$path};
    $p = $PATH{ abs_path($path) // $path } if not defined $p;
    return if not defined $p;
    _emit(
        $p,
        {   'op'          => $op // qw| open |,
            'holder_kind' => qw| store |,
            'root'        => $path,
            'path'        => $path,
            'address'     => $address // $p->{'address'} // '',
            'layer'       => qw| api |,
        }
    );
    return;
}

my $FAN_INIT = 0;
my $FAN_MARK = 0;

sub _fanotify_numbers {
    return FALSE if $OSNAME ne qw| linux |;
    return TRUE  if $FAN_INIT and $FAN_MARK;
    return FALSE if not eval { require 'syscall.ph'; 1 };
    my $init = __PACKAGE__->can('SYS_fanotify_init');
    my $mark = __PACKAGE__->can('SYS_fanotify_mark');
    return FALSE if not defined $init or not defined $mark;
    $FAN_INIT = $init->();
    $FAN_MARK = $mark->();
    return TRUE;
}

sub fanotify_start {
    my $paths = shift // [];
    return ( undef, 'unsupported platform' ) if not _fanotify_numbers();
    return ( undef, 'no canary paths' )      if not @{$paths};
    return ( undef, 'unsupported byte order' )
        if pack( 'S', 1 ) ne "\x01\x00";

    my $fd = syscall( $FAN_INIT, 0x0001 | 0x0002, 0 );
    return ( undef, "fanotify_init : $OS_ERROR" ) if $fd < 0;
    open( my $fh, '<&=', $fd ) or return ( undef, 'fanotify handle' );
    binmode $fh, qw| :raw |;

    foreach my $path ( @{$paths} ) {
        my $marked
            = syscall( $FAN_MARK, $fd, 0x0001, 0x0001 | 0x0020, $path );
        if ( $marked < 0 ) {
            my $why = "$OS_ERROR";
            close $fh;
            return ( undef, "fanotify_mark : $why" );
        }
    }
    return ( { 'fh' => $fh, 'fd' => fileno($fh), 'buf' => '' }, undef );
}

sub fanotify_stop {
    my $fan = shift;
    return             if ref $fan ne qw| HASH |;
    close $fan->{'fh'} if $fan->{'fh'};
    return;
}

sub fanotify_poll {
    my $fan = shift;
    return ( [], undef ) if ref $fan ne qw| HASH |;
    my $buf = $fan->{'buf'} // '';
    my $got = sysread( $fan->{'fh'}, $buf, 65536, length $buf );
    if ( not defined $got ) {
        return ( [], undef )
            if $OS_ERROR{'EAGAIN'} or $OS_ERROR{'EWOULDBLOCK'};
        return ( [], 'fanotify read failed' );
    }
    $fan->{'buf'} = $buf;
    return ( [], undef ) if not length $buf;

    my ( @events, %seen );
    my $at = 0;
    while ( length($buf) - $at >= 24 ) {
        my ( $len, $version, undef, $meta_len, $mask, $fd, $pid )
            = unpack( 'L C C S Q< l l', substr( $buf, $at, 24 ) );
        last if $len < 24 or $at + $len > length $buf;
        if ( $mask & 0x4000 ) {
            push @events, [ undef, { 'coverage' => 'queue-overflow' } ];
            $at += $len;
            next;
        }
        if ( $fd >= 0 ) {
            my $path = readlink "/proc/self/fd/$fd";
            my $p    = defined $path ? $PATH{$path} : undef;
            if ( defined $p ) {
                my @st  = CORE::stat "/proc/$pid";
                my $exe = readlink "/proc/$pid/exe";
                my $key = join "\0", $p->{'canary_id'}, $pid, $path;
                push @events,
                    [
                    $p,
                    {   'op' => $mask & 0x0001 ? qw| access | : qw| open |,
                        'holder_kind' => qw| filesystem |,
                        'root'        => $p->{'holder'},
                        'path'        => $path,
                        'address'     => $p->{'address'},
                        'layer'       => qw| fanotify |,
                        'pid'         => $pid,
                        'uid'         => @st ? $st[4] : qw| unknown |,
                        'exe'         => $exe // qw| unknown |,
                    }
                    ]
                    if not $seen{$key}++;
            }
            require POSIX;
            POSIX::close($fd);
        }
        $at += $len;
    }
    substr( $fan->{'buf'}, 0, $at, '' );
    return ( \@events, undef );
}

1;

#,,,,,...,..,,.,,,.,,,,.,,.,,,.,.,,,.,,,,,..,,..,,...,...,.,,,.,.,,,.,,,,,,..,
#NAPZLULHUS3VXRJKTZAXV6LZRGCPNRXHG36UVQKKNEABVOFPDYPKNHDJ7ME4XEFYKIC4GOUIS4IQY
#\\\|S7QLOVCICXA6T6764UWQU5FNA43SBA37BFIGWSIE4AMOPDOAYRN \ / AMOS7 \ YOURUM ::
#\[7]FLPARLRYJ56NVVTBDBCWNDMA2Q75LVF7SG4OOIBSWPI5SZEP4IBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
