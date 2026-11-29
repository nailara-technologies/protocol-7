## [:< ##

package AMOS7::IO::Yield;    ###############################################

use v5.32.0;
use strict;
use English;
use warnings;
use Config;
use Time::HiRes qw| time sleep |;

use constant TRUE  => 5;
use constant FALSE => 0;

use constant MIN_CHUNK       => 64 * 1024;
use constant MAX_CHUNK       => 8 * 1024 * 1024;
use constant INITIAL_CHUNK   => 256 * 1024;
use constant LATENCY_TARGET  => 1.25;
use constant SAMPLE_WINDOW   => 1.61803398875;
use constant CACHE_RATIO     => 0.0625;
use constant BASELINE_MIN    => 8;
use constant BASELINE_WINDOW => 31;
use constant RATE_DECAY      => 0.00061803398875;
use constant BACKOFF_GAIN    => 1.61803398875;
use constant RECOVER_GAIN    => 0.061803398875;
use constant CHUNK_BACKOFF   => 0.85410196625;
use constant CHUNK_RECOVER   => 0.033333333333;
use constant DELAY_LIMIT     => 0.61803398875;
use constant FADV_DONTNEED   => 4;

our $VERSION = qw| AMOS7::IO::Yield-VERSION.JKXNT7Y |;

## delays belong to this inner control loop, not base.interval.next ##
sub new {
    my ( $class, %param ) = @ARG;
    my $self = {
        'target'           => $param{'target'}    // 0.97,
        'mode'             => $param{'mode'}      // qw| read |,
        'path'             => $param{'path'}      // '',
        'chunk'            => $param{'chunk'}     // INITIAL_CHUNK,
        'fadvise'          => $param{'fadvise'}   // TRUE,
        'clock'            => $param{'clock'}     // \&time,
        'sleeper'          => $param{'sleeper'}   // \&sleep,
        'diskstats'        => $param{'diskstats'} // \&_diskstats,
        'self_io'          => $param{'self_io'}   // \&_self_io,
        'delay'            => 0,
        'baseline'         => undef,
        'baseline_samples' => [],
        'latency'          => 0,
        'rate'             => 0,
        'device_rate'      => 0,
        'device_contended' => FALSE,
        'busy'             => undef,
        'others_rate'      => undef,
        'paused'           => FALSE,
        'congested'        => 0,
        'window_bytes'     => 0,
        'window_physical'  => 0,
        'window_time'      => 0,
        'last_disk'        => undef,
        'last_self_io'     => undef,
        'last_disk_at'     => undef,
        'syscall'          => _fadvise_syscall(),
    };
    $self->{'chunk'} = MIN_CHUNK if $self->{'chunk'} < MIN_CHUNK;
    $self->{'chunk'} = MAX_CHUNK if $self->{'chunk'} > MAX_CHUNK;
    $self->{'disk'}  = $param{'disk'}
        // _path_disk( $self->{'path'}, $param{'sys_root'},
        $param{'device'} );
    return bless $self, $class;
}

sub read {
    my ( $self, $fh, $buf_ref ) = @ARG;
    return undef if ref $buf_ref ne qw| SCALAR |;

    my $started = $self->{'clock'}->();
    my $bytes   = CORE::read( $fh, ${$buf_ref}, $self->{'chunk'} );
    return $bytes if not defined $bytes or not $bytes;

    my $elapsed = $self->{'clock'}->() - $started;
    $self->done( $bytes, $elapsed ) if not $self->{'paused'};
    $self->_dontneed( $fh, $bytes ) if $self->{'fadvise'};
    return $bytes;
}

sub done {
    my ( $self, $bytes, $seconds ) = @ARG;
    return FALSE if $self->{'paused'} or not defined $bytes or $bytes <= 0;
    $seconds = 0 if not defined $seconds or $seconds < 0;

    ## a short read [ a small file, a file's tail ] carries its fixed cost ##
    ## scaled up to a whole chunk : rate and device check, no latency      ##
    ## sample [ below the minimum chunk only -- real chunks always count ] ##
    my $sampled = $bytes >= MIN_CHUNK / 2;

    $self->{'window_time'} += $seconds;
    $self->{'latency'} = $seconds / $bytes * $self->{'chunk'} if $sampled;

    my $latency   = $self->{'latency'};
    my $cache_hit = $sampled && $self->_cache_hit($latency);
    $self->{'window_bytes'} += $bytes if not $cache_hit;
    if ( $sampled and $seconds > 0 and not $cache_hit ) {
        push $self->{'baseline_samples'}->@*, $latency;
        shift $self->{'baseline_samples'}->@*
            if $self->{'baseline_samples'}->@* > BASELINE_WINDOW;
        if ( $self->{'baseline_samples'}->@* >= BASELINE_MIN ) {
            my @ordered = sort { $a <=> $b } $self->{'baseline_samples'}->@*;
            $self->{'baseline'} = $ordered[ int( @ordered / 4 ) ];
        }
    }

    $self->_device_busy;
    my $contended = $self->{'device_contended'}
        || $sampled
        && $self->{'baseline_samples'}->@* >= BASELINE_MIN
        && defined $self->{'baseline'}
        && $latency > $self->{'baseline'} * LATENCY_TARGET;

    if ($contended) {
        $self->{'congested'}++;
        my $excess
            = defined $self->{'baseline'}
            ? $latency - $self->{'baseline'} * LATENCY_TARGET
            : $latency * RECOVER_GAIN;
        $excess = 0 if $excess < 0;
        $self->{'delay'}
            = $self->{'delay'}
            ? $self->{'delay'} * BACKOFF_GAIN + $excess
            : $excess + $latency * RECOVER_GAIN;
        $self->{'delay'} = DELAY_LIMIT if $self->{'delay'} > DELAY_LIMIT;
        if ( $self->{'congested'} > 1 and $self->{'chunk'} > MIN_CHUNK ) {
            $self->{'chunk'} = int( $self->{'chunk'} * CHUNK_BACKOFF );
            $self->{'chunk'} = MIN_CHUNK if $self->{'chunk'} < MIN_CHUNK;
        }
    } elsif ( $latency > 0 ) {
        $self->{'congested'} = 0;
        my $step = $self->{'baseline'} // $latency;
        $step *= RECOVER_GAIN;
        $self->{'delay'} -= $step > 0 ? $step : $latency * RECOVER_GAIN;
        $self->{'delay'} = 0 if $self->{'delay'} < 0;
        if ( not $self->{'delay'} and $self->{'chunk'} < MAX_CHUNK ) {
            $self->{'chunk'}
                = int( $self->{'chunk'} * ( 1 + CHUNK_RECOVER ) );
            $self->{'chunk'} = MAX_CHUNK if $self->{'chunk'} > MAX_CHUNK;
        }
    }

    if ( $self->{'window_time'} >= SAMPLE_WINDOW ) {
        my $measured
            = defined $self->{'disk'}
            ? $self->{'window_physical'}
            : $self->{'window_bytes'};
        my $rate = $measured / $self->{'window_time'};
        $self->{'rate'}
            = $rate > $self->{'rate'}
            ? $rate
            : $self->{'rate'} * ( 1 - RATE_DECAY );
        $self->{'window_bytes'}    = 0;
        $self->{'window_physical'} = 0;
        $self->{'window_time'}     = 0;
    }

    $self->{'sleeper'}->( $self->{'delay'} ) if $self->{'delay'} > 0;
    return TRUE;
}

sub state {
    my $self = shift;
    return {
        'rate'        => $self->{'rate'},
        'device_rate' => $self->{'device_rate'},
        'baseline'    => $self->{'baseline'},
        'latency'     => $self->{'latency'},
        'chunk'       => $self->{'chunk'},
        'delay'       => $self->{'delay'},
        'yielding'    => $self->{'delay'} > 0 ? qw| yes | : qw| no |,
        'busy'        => $self->{'busy'},
        'others_rate' => $self->{'others_rate'},
        'paused'      => $self->{'paused'} ? qw| yes | : qw| no |,
    };
}

sub pause {
    my $self = shift;
    $self->{'paused'} = TRUE;
    return $self;
}

sub resume {
    my $self = shift;
    $self->{'paused'}       = FALSE;
    $self->{'window_bytes'} = 0;
    $self->{'window_time'}  = 0;
    return $self;
}

sub _cache_hit {
    my ( $self, $latency ) = @ARG;
    return FALSE if not defined $self->{'baseline'};
    return $latency < $self->{'baseline'} * CACHE_RATIO;
}

sub _dontneed {
    my ( $self, $fh, $bytes ) = @ARG;
    return FALSE if not defined $self->{'syscall'};
    my $fd  = fileno($fh);
    my $end = tell($fh);
    return FALSE if not defined $fd or $fd < 0 or $end < $bytes;
    my $result = eval {
        syscall( $self->{'syscall'}, $fd, $end - $bytes,
            $bytes, FADV_DONTNEED );
    };
    return defined $result && $result == 0;
}

sub _fadvise_syscall {
    return undef if $OSNAME ne qw| linux |;
    return 221   if $Config{'archname'} =~ m|^x86_64|;
    return 223   if $Config{'archname'} =~ m|^aarch64|;
    return undef;
}

sub _path_disk {
    my ( $path, $sys_root, $device ) = @ARG;
    $path     //= '';
    $sys_root //= qw| /sys |;
    return undef if not length $path or not -e $path;
    my ( $major, $minor );
    if ( defined $device and $device =~ m|^(\d+):(\d+)$| ) {
        ( $major, $minor ) = ( $1, $2 );
    } else {
        my $dev = ( stat($path) )[0];
        return undef if not defined $dev;
        $major = ( $dev >> 8 ) & 0xfff;
        $minor = ( $dev & 0xff ) | ( ( $dev >> 12 ) & 0xffffff00 );
    }
    my $sysdev = "$sys_root/dev/block/$major:$minor";
    my $link   = readlink $sysdev;
    return undef if not defined $link;
    return $1    if -e "$sysdev/partition" && $link =~ m|/([^/]+)/[^/]+$|;
    return $1    if $link                           =~ m|/([^/]+)$|;
    return undef;
}

sub _device_busy {
    my $self = shift;
    return FALSE if not defined $self->{'disk'};
    my $now = $self->{'clock'}->();
    return $self->{'device_contended'}
        if defined $self->{'last_disk_at'}
        && $now - $self->{'last_disk_at'} < SAMPLE_WINDOW;

    my $disk = $self->{'diskstats'}->( $self->{'disk'} ) // return FALSE;
    my $own  = $self->{'self_io'}->( $self->{'mode'} )   // return FALSE;
    my $previous_disk = $self->{'last_disk'};
    my $previous_own  = $self->{'last_self_io'};
    my $previous_at   = $self->{'last_disk_at'};
    @{$self}{qw| last_disk last_self_io last_disk_at |}
        = ( $disk, $own, $now );
    return FALSE if not defined $previous_disk or $now <= $previous_at;

    my $elapsed = $now - $previous_at;
    my $ticks   = $disk->{'ticks'} - $previous_disk->{'ticks'};
    $self->{'busy'} = $ticks / ( $elapsed * 1000 );
    $self->{'busy'} = 0 if $self->{'busy'} < 0;
    $self->{'busy'} = 1 if $self->{'busy'} > 1;

    my $own_bytes = $own - $previous_own;
    $own_bytes = 0 if $own_bytes < 0;
    $self->{'window_physical'} += $own_bytes;
    my $device_bytes
        = $disk->{'read_bytes'}
        - $previous_disk->{'read_bytes'}
        + $disk->{'write_bytes'}
        - $previous_disk->{'write_bytes'};
    $device_bytes = 0 if $device_bytes < 0;
    my $device_rate = $device_bytes / $elapsed;
    $self->{'device_rate'}
        = $device_rate > $self->{'device_rate'}
        ? $device_rate
        : $self->{'device_rate'} * ( 1 - RATE_DECAY );

    my $other_bytes = $device_bytes - $own_bytes;
    $other_bytes = 0 if $other_bytes < 0;
    $self->{'others_rate'} = $other_bytes / $elapsed;
    my $own_rate           = $own_bytes / $elapsed;
    my $others_significant = $self->{'device_rate'} > 0
        && $self->{'others_rate'}
        > $self->{'device_rate'} * ( 1 - $self->{'target'} );
    $self->{'device_contended'} = $others_significant
        && ( $own_rate + $self->{'others_rate'}
        > $self->{'device_rate'} * $self->{'target'}
        || $self->{'busy'} > $self->{'target'} );
    return $self->{'device_contended'};
}

sub _diskstats {
    my $name = shift;
    open my $fh, '<', '/proc/diskstats' or return undef;
    my $result;
    while ( my $line = <$fh> ) {
        my @field = split ' ', $line;
        next if @field < 13 or $field[2] ne $name;
        $result = {
            'read_bytes'  => $field[5] * 512,
            'write_bytes' => $field[9] * 512,
            'ticks'       => $field[12],
        };
        last;
    }
    close $fh;
    return $result;
}

sub _self_io {
    my $mode = shift;
    open my $fh, '<', '/proc/self/io' or return undef;
    my $key = $mode eq qw| write | ? qw| write_bytes | : qw| read_bytes |;
    my $bytes;
    while ( my $line = <$fh> ) {
        $bytes = $1 if $line =~ m|^\Q$key\E:\s+(\d+)$|;
    }
    close $fh;
    return $bytes;
}

return TRUE;

#,,.,,,.,,,..,,,,,,..,,.,,,.,,,,,,.,,,...,,.,,..,,...,...,...,,,,,,,,,...,,,,,

#,,,,,,..,.,.,,..,..,,,,.,,,,,.,.,,..,,.,,.,.,..,,...,...,..,,,,.,..,,..,,.,,,
#3CKJL7WZS4DXQDZBAJMYCBOB6M5M3YOGQ34XHU2D2EBMQGAKXRSKTLOT6X6CFQZGJUPLAZSYJWZCG
#\\\|APBDGQSYTYPCGSHSZOIXDRV2TCJCXOIYLKELJUWW2FFNPA2ZIHB \ / AMOS7 \ YOURUM ::
#\[7]LC2RITTMVXBG45RW3O6B2ACU3XRSUH756HOUIK3XU3LOGPMQCECA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
