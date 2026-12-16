package AMOS7::VerifyMap::Reader;

## bounded read-only checks of the exact cells of a verification map.

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use constant TRUE  => 5;
use constant FALSE => 0;

use Exporter;
use base qw| Exporter |;
use vars qw| @EXPORT_OK $VERSION |;

our $VERSION = qw| AMOS7::VerifyMap::Reader-VERSION.2UHNPRY |;

@EXPORT_OK = qw| open_reader |;

use Fcntl qw| O_RDONLY O_NOFOLLOW O_DIRECT SEEK_END SEEK_SET |;
use Errno qw| EINVAL EOPNOTSUPP ENXIO ENODEV |;
use constant O_CLOEXEC => 02000000;
use Scalar::Util     qw| looks_like_number |;
use Time::HiRes      qw| clock_gettime CLOCK_MONOTONIC time sleep |;
use AMOS7::N7FS::Sum qw| bmw384_bytes |;
use AMOS7::VerifyMap qw| cell_bounds draw_cell record_check |;

## EIO is not among them : a worn place answers with it just like a device ##
## that was pulled out, only reading elsewhere tells them apart            ##
my %DEVICE_GONE = map { $ARG => TRUE } ENXIO, ENODEV;

use constant PROBES => 3;

sub _integer {
    my $value = shift;
    return defined $value && !ref $value && $value =~ m|\A\d+\z|;
}

sub _number {
    my $value = shift;
    return defined $value && !ref $value && looks_like_number($value);
}

sub _open_flags {
    return O_RDONLY | O_NOFOLLOW | O_CLOEXEC;
}

sub _open_handle {
    my ( $path, $direct ) = @ARG;
    my $fh;
    my $flags = _open_flags();
    $flags |= O_DIRECT if $direct;
    return sysopen( $fh, $path, $flags ) ? $fh : undef;
}

sub _aligned_buffer {
    my ( $length, $alignment ) = @ARG;
    my $buffer = "\0" x ( $length + 2 * $alignment );
    ## written once, so that it is no shared copy perl would move on ##
    ## reading                                                       ##
    substr( $buffer, 0, 1 ) = "\0";
    my $address = unpack 'J', pack 'P', $buffer;
    my $offset  = ( $alignment - $address % $alignment ) % $alignment;
    return ( \$buffer, $offset );
}

sub open_reader {
    my %opt = @ARG;
    my $map = $opt{'map'};
    die "verify map reader : map expected\n"
        if ref $map ne 'AMOS7::VerifyMap';
    my $path = $opt{'path'};
    die "verify map reader : path expected\n"
        if !defined $path || ref $path || !length $path;
    my $block_size = $opt{'block_size'} // 65536;
    die "verify map reader : invalid block size\n"
        if !_integer($block_size) || $block_size < 1;
    my $want_direct = $opt{'direct'} // TRUE;
    my $alignment   = $opt{'alignment'}
        // ( $want_direct && !$opt{'block_reader'} ? 4096 : 1 );
    die "verify map reader : invalid alignment\n"
        if !_integer($alignment)
        || $alignment < 1
        || $block_size % $alignment;
    die "verify map reader : block reader must be a callback\n"
        if defined $opt{'block_reader'} && ref $opt{'block_reader'} ne 'CODE';
    die "verify map reader : clock must be a callback\n"
        if defined $opt{'clock'} && ref $opt{'clock'} ne 'CODE';
    die "verify map reader : sleeper must be a callback\n"
        if defined $opt{'sleeper'} && ref $opt{'sleeper'} ne 'CODE';
    die "verify map reader : wall clock must be a callback\n"
        if defined $opt{'wall_clock'} && ref $opt{'wall_clock'} ne 'CODE';

    my $fh     = _open_handle( $path, $want_direct );
    my $direct = $want_direct ? 'yes' : 'no';
    if (   !defined $fh
        && $want_direct
        && ( $OS_ERROR == EINVAL || $OS_ERROR == EOPNOTSUPP ) ) {
        $fh     = _open_handle( $path, FALSE );
        $direct = 'no';
    }
    die "verify map reader : open $path : $OS_ERROR\n" if !defined $fh;
    die "verify map reader : only regular files and block devices\n"
        if !-f $fh && !-b $fh;
    my $size = sysseek( $fh, 0, SEEK_END );
    if ( !defined $size || $size != $map->{'size'} ) {
        CORE::close $fh;
        die "verify map reader : device size does not equal map size\n";
    }
    sysseek( $fh, 0, SEEK_SET ) == 0
        or die "verify map reader : cannot rewind $path : $OS_ERROR\n";
    my ( $buffer, $buffer_offset )
        = _aligned_buffer( $block_size, $alignment );
    die "verify map reader : cannot align the read buffer\n"
        if ( unpack( 'J', pack 'P', ${$buffer} ) + $buffer_offset )
        % $alignment;

    return bless {
        'fh'            => $fh,
        'map'           => $map,
        'path'          => $path,
        'size'          => $size,
        'block_size'    => $block_size,
        'alignment'     => $alignment,
        'direct'        => $direct,
        'buffer'        => $buffer,
        'buffer_offset' => $buffer_offset,
        'block_reader'  => $opt{'block_reader'},
        'clock'   => $opt{'clock'}   // sub { clock_gettime CLOCK_MONOTONIC },
        'sleeper' => $opt{'sleeper'} // \&sleep,
        'wall_clock' => $opt{'wall_clock'} // \&time,
        },
        __PACKAGE__;
}

sub _read_result {
    my ( $data, $error, $errno, $read_bytes ) = @ARG;
    return {
        'data'       => $data,
        'error'      => $error,
        'errno'      => 0 + ( $errno // 0 ),
        'read_bytes' => $read_bytes // 0,
    };
}

sub _system_read {
    my ( $self, $offset, $expected ) = @ARG;
    my $fh = $self->{'fh'};
    sysseek( $fh, $offset, SEEK_SET ) == $offset
        or return _read_result( undef, 'seek', 0 + $OS_ERROR, 0 );
    my $data = '';
    while ( length($data) < $expected ) {
        my $request
            = $self->{'direct'} eq 'yes'
            ? $self->{'block_size'} - length($data)
            : $expected - length($data);
        my $address = unpack 'J', pack 'P', $self->{'buffer'}->$*;
        die "verify map reader : read buffer lost alignment\n"
            if ( $address + $self->{'buffer_offset'} ) % $self->{'alignment'};
        if (   $self->{'direct'} eq 'yes'
            && length($data)
            && length($data) % $self->{'alignment'} ) {
            return _read_result( undef, 'short_read', 0, length $data );
        }
        my $got = sysread(
            $fh,      $self->{'buffer'}->$*,
            $request, $self->{'buffer_offset'}
        );
        if ( !defined $got ) {
            my $errno = 0 + $OS_ERROR;
            ## a wrong block size is no property of the cell ##
            die "verify map reader : direct reads need another block size\n"
                if $errno == EINVAL && $self->{'direct'} eq 'yes';
            return _read_result( undef, 'read', $errno, length $data );
        }
        return _read_result( undef, 'short_read', 0, length $data )
            if $got == 0;
        $data .= substr $self->{'buffer'}->$*, $self->{'buffer_offset'}, $got;
    }
    return _read_result( $data, undef, 0, length $data );
}

sub _callback_read {
    my ( $self, $offset, $expected ) = @ARG;
    my $data = '';
    while ( length($data) < $expected ) {
        my $request = $expected - length($data);
        local $OS_ERROR = 0;
        my ( $reply, $callback_errno ) = $self->{'block_reader'}->(
            'fh'     => $self->{'fh'},
            'offset' => $offset + length($data),
            'length' => $request,
            'direct' => $self->{'direct'},
        );
        my ( $bytes, $error );
        if ( ref $reply eq 'HASH' ) {
            $bytes          = $reply->{'bytes'};
            $error          = $reply->{'error'};
            $callback_errno = $reply->{'errno'};
        } else {
            $bytes = $reply;
        }
        if ( !defined $bytes ) {
            my $errno = 0 + ( $callback_errno // $OS_ERROR );
            return _read_result( undef, $error // 'read', $errno,
                length $data );
        }
        return _read_result( undef, 'invalid_reader', EINVAL, length $data )
            if ref $bytes
            || utf8::is_utf8($bytes)
            || length($bytes) > $request;
        return _read_result( undef, 'short_read', 0, length $data )
            if !length $bytes;
        $data .= $bytes;
    }
    return _read_result( $data, undef, 0, length $data );
}

sub _read_block {
    my ( $self, $offset, $expected ) = @ARG;
    return $self->{'block_reader'}
        ? $self->_callback_read( $offset, $expected )
        : $self->_system_read( $offset, $expected );
}

sub _milliseconds {
    my ( $start, $end ) = @ARG;
    my $elapsed = $end - $start;
    return 0 if $elapsed <= 0;
    my $milliseconds = int( $elapsed * 1000 + 0.999999 );
    return $milliseconds < 4294967295 ? $milliseconds : 4294967295;
}

sub _limit_reason {
    my ( $self, $pass, $start ) = @ARG;
    return 'time_budget'
        if defined $pass->{'time_budget'}
        && $self->{'clock'}->() - $start >= $pass->{'time_budget'};
    return 'byte_budget'
        if defined $pass->{'byte_budget'}
        && $pass->{'bytes_read'} >= $pass->{'byte_budget'};
    return undef;
}

sub _rate_wait {
    my ( $self, $pass, $start ) = @_;
    return undef if !defined $pass->{'rate_mb_s'} || !$pass->{'bytes_read'};
    my $target
        = $start + $pass->{'bytes_read'} / ( $pass->{'rate_mb_s'} * 1000000 );
    my $now = $self->{'clock'}->();
    return undef if $now >= $target;
    my $delay = $target - $now;
    if ( defined $pass->{'time_budget'} ) {
        my $remaining = $pass->{'time_budget'} - ( $now - $start );
        $delay = $remaining if $remaining < $delay;
        $delay = 0          if $delay < 0;
    }
    $self->{'sleeper'}->($delay) if $delay > 0;
    return _limit_reason( $self, $pass, $start );
}

sub _base_result {
    my ( $self, $cell, $length ) = @ARG;
    return {
        'cell'          => $cell,
        'checksum'      => undef,
        'bytes'         => 0,
        'cell_bytes'    => $length,
        'milliseconds'  => 0,
        'slowest_block' => undef,
        'slowest_ms'    => 0,
        'retries'       => 0,
        'outcome'       => 'error',
        'errno'         => 0,
        'error'         => undef,
        'direct'        => $self->{'direct'},
        'comparison'    => 'none',
        'recorded'      => 'no',
        'record_reason' => undef,
    };
}

sub _record_result {
    my ( $self, $map, $result, $expected, $clock ) = @ARG;
    my $outcome = $result->{'outcome'};
    ## no answer, or one only when asked again : a reason to look again ##
    if (   $outcome eq 'stalled'
        || $outcome eq 'error'
        && ( $result->{'error'} // '' ) ne 'device_gone'
        || $outcome eq 'ok'
        && $result->{'retries'}
        && !exists $expected->{ $result->{'cell'} } ) {
        $result->{'recorded'} = record_check(
            $map,
            'cell'    => $result->{'cell'},
            'time'    => int( $clock->() ),
            'read_ms' => $result->{'milliseconds'},
            'outcome' => 'stalled',
        );
        return;
    }
    if ( $outcome ne 'ok' ) {
        $result->{'record_reason'} = 'device_gone';
        return;
    }

    my $cell = $result->{'cell'};
    my $check;
    if ( exists $expected->{$cell} ) {
        my $wanted = $expected->{$cell};
        die "verify map reader : expected checksums are forty-eight bytes\n"
            if !defined $wanted
            || ref $wanted
            || utf8::is_utf8($wanted)
            || length($wanted) != 48;
        if ( $result->{'checksum'} eq $wanted ) {
            $check = 'good';
            $result->{'comparison'} = 'match';
        } else {
            $check = 'wrong';
            $result->{'comparison'} = 'mismatch';
        }
    } else {
        ## without an independent checksum, good means readable only. that ##
        ## does not clear a cell whose CONTENT was found wrong before      ##
        my $known = $map->{'cells'}->[$cell];
        if ( $known->{'state'} eq 'damaged' || defined $known->{'failure'} ) {
            $result->{'comparison'}    = 'readable';
            $result->{'record_reason'} = 'needs_checksum';
            return;
        }
        $check = 'good';
        $result->{'comparison'} = 'readable';
    }
    my @record = (
        'cell'     => $cell,
        'time'     => int( $clock->() ),
        'read_ms'  => $result->{'milliseconds'},
        'observed' => $result->{'checksum'},
    );
    ## right, but only when asked again : weak, and `cleared` says so ##
    record_check( $map, @record, 'outcome' => 'stalled' )
        if $check eq 'good' && $result->{'retries'};
    $result->{'recorded'}
        = record_check( $map, @record, 'outcome' => $check );
}

## after a cell that gave no data : does any other place still answer ? ##
sub _device_answers {
    my ( $self, $pass, $random, $failed_at ) = @_;
    my $count = int( ( $self->{'size'} + $self->{'block_size'} - 1 )
        / $self->{'block_size'} );
    my %tried = ( int( $failed_at / $self->{'block_size'} ) => TRUE );
    foreach my $probe ( 1 .. PROBES ) {
        my $block = $random->($count);
        $block = ( $block + 1 ) % $count
            while $tried{$block} && keys %tried < $count;
        last if $tried{$block};
        $tried{$block} = TRUE;
        my $offset = $block * $self->{'block_size'};
        my $length = $self->{'block_size'};
        $length = $self->{'size'} - $offset
            if $offset + $length > $self->{'size'};
        my $read = $self->_read_block( $offset, $length );
        $pass->{'bytes_read'} += $read->{'read_bytes'};
        return TRUE  if !defined $read->{'error'};
        return FALSE if $DEVICE_GONE{ $read->{'errno'} };
    }
    return FALSE;
}

sub read_pass {
    my ( $self, %opt ) = @ARG;
    my $map = $self->{'map'};
    die "verify map reader : random source must be a callback\n"
        if ref $opt{'random'} ne 'CODE';
    die "verify map reader : stop must be a callback\n"
        if defined $opt{'stop'} && ref $opt{'stop'} ne 'CODE';
    die "verify map reader : expected checksums must be a hash\n"
        if defined $opt{'expected'} && ref $opt{'expected'} ne 'HASH';
    die "verify map reader : block reader must be a callback\n"
        if defined $opt{'block_reader'} && ref $opt{'block_reader'} ne 'CODE';
    local $self->{'block_reader'} = $opt{'block_reader'}
        if exists $opt{'block_reader'};
    my $expected    = $opt{'expected'}    // {};
    my $cell_limit  = $opt{'cells'}       // 1;
    my $max_retries = $opt{'max_retries'} // 2;
    my $stall_ms    = $opt{'stall_ms'}    // 1000;
    die "verify map reader : invalid cell limit\n"
        if !_integer($cell_limit);
    die "verify map reader : invalid retry limit\n"
        if !_integer($max_retries);
    die "verify map reader : invalid stall threshold\n"
        if !_integer($stall_ms) || $stall_ms < 1;

    foreach my $key (qw| time_budget byte_budget |) {
        die "verify map reader : invalid $key\n"
            if defined $opt{$key}
            && ( !_number( $opt{$key} ) || $opt{$key} < 0 );
    }
    die "verify map reader : invalid byte budget\n"
        if defined $opt{'byte_budget'} && !_integer( $opt{'byte_budget'} );
    die "verify map reader : invalid rate\n"
        if defined $opt{'rate_mb_s'}
        && ( !_number( $opt{'rate_mb_s'} ) || $opt{'rate_mb_s'} <= 0 );

    my $clock = $self->{'clock'};
    my $start = $clock->();
    my $pass  = {
        'outcome'     => 'ok',
        'direct'      => $self->{'direct'},
        'cells'       => [],
        'bytes_read'  => 0,
        'elapsed_ms'  => 0,
        'time_budget' => $opt{'time_budget'},
        'byte_budget' => $opt{'byte_budget'},
        'rate_mb_s'   => $opt{'rate_mb_s'},
    };
    my %seen;
    my $blocks = 0;

    while ( keys(%seen) < $cell_limit ) {
        my $limit = _limit_reason( $self, $pass, $start );
        if ( defined $limit ) {
            $pass->{'outcome'} = $limit;
            last;
        }
        my $cell = draw_cell(
            $map,
            'random'  => $opt{'random'},
            'slow_ms' => $stall_ms,
            'now'     => int( $self->{'wall_clock'}->() ),
            'exclude' => \%seen,
        );
        last if !defined $cell;
        $seen{$cell} = TRUE;
        my ( $cell_offset, $cell_length ) = cell_bounds( $map, $cell );
        my $result    = _base_result( $self, $cell, $cell_length );
        my $cell_data = '';
        my $cell_end  = $cell_offset + $cell_length;
        my $block_at  = int( $cell_offset / $self->{'block_size'} )
            * $self->{'block_size'};
        my $interrupted;

        while ( $cell_length && $block_at < $cell_end ) {
            if ( $blocks && defined $opt{'stop'} && $opt{'stop'}->() ) {
                $interrupted = 'stopped';
                last;
            }
            my $reason = _rate_wait( $self, $pass, $start )
                // _limit_reason( $self, $pass, $start );
            if ( defined $reason ) {
                $interrupted = $reason;
                last;
            }
            my $expected_bytes = $self->{'block_size'};
            $expected_bytes = $self->{'size'} - $block_at
                if $block_at + $expected_bytes > $self->{'size'};
            my $block_start = $clock->();
            my $read      = $self->_read_block( $block_at, $expected_bytes );
            my $block_end = $clock->();
            my $block_ms  = _milliseconds( $block_start, $block_end );
            $result->{'milliseconds'} += $block_ms;
            $pass->{'bytes_read'}     += $read->{'read_bytes'};
            $blocks++;

            if ( !defined $result->{'slowest_block'}
                || $block_ms > $result->{'slowest_ms'} ) {
                $result->{'slowest_ms'}    = $block_ms;
                $result->{'slowest_block'} = {
                    'offset'       => $block_at,
                    'bytes'        => $read->{'read_bytes'},
                    'milliseconds' => $block_ms,
                };
            }
            if ( defined $read->{'error'} ) {
                $result->{'errno'} = $read->{'errno'};
                $result->{'error'} = $read->{'error'};
                if ( $DEVICE_GONE{ $read->{'errno'} } ) {
                    $interrupted = 'device_gone';
                    last;
                }
                if ( $result->{'retries'} < $max_retries ) {
                    $result->{'retries'}++;
                    next;
                }
                $interrupted = 'device_gone'
                    if !_device_answers( $self, $pass, $opt{'random'},
                    $block_at );
                last;
            }

            $result->{'errno'} = 0;
            $result->{'error'} = undef;
            my $from
                = $cell_offset > $block_at
                ? $cell_offset - $block_at
                : 0;
            my $available = length( $read->{'data'} ) - $from;
            my $wanted    = $cell_end - ( $block_at + $from );
            $wanted = $available if $available < $wanted;
            if ( $wanted > 0 ) {
                $cell_data .= substr $read->{'data'}, $from, $wanted;
                $result->{'bytes'} = length $cell_data;
            }
            $block_at += $self->{'block_size'};
            if ( $block_ms > $stall_ms ) {
                $result->{'outcome'} = 'stalled';
                last;
            }
        }

        if ( defined $interrupted ) {
            $result->{'outcome'} = 'error';
            $result->{'error'}   = $interrupted;
        } elsif ( !defined $result->{'error'}
            && $result->{'outcome'} ne 'stalled' ) {
            $result->{'outcome'} = 'ok';
        }
        if ( $result->{'bytes'} == $cell_length ) {
            $result->{'checksum'} = bmw384_bytes($cell_data);
        }
        _record_result( $self, $map, $result, $expected,
            $self->{'wall_clock'} )
            if !defined $interrupted || $interrupted eq 'device_gone';
        if ( defined $interrupted && $interrupted ne 'device_gone' ) {
            $result->{'record_reason'} = $interrupted;
        }
        push @{ $pass->{'cells'} }, $result;
        if ( defined $interrupted ) {
            $pass->{'outcome'} = $interrupted;
            last;
        }
    }
    $pass->{'elapsed_ms'} = _milliseconds( $start, $clock->() );
    return $pass;
}

sub close {
    my $self = shift;
    return TRUE if !defined $self->{'fh'};
    my $fh = delete $self->{'fh'};
    return CORE::close $fh ? TRUE : FALSE;
}

sub DESTROY {
    my $self = shift;
    CORE::close $self->{'fh'} if defined $self->{'fh'};
}

1;

#,,,,,,,,,.,,,..,,.,,,.,.,...,.,.,,.,,,..,,,,,..,,...,.,.,...,.,.,,,.,,..,,..,
#DHJY3OERUSTHGLCZIKNZ76BFX6Q7UW6MH7KBQ32FYTHGMMFUQUYUEUY56IEOWD33RJTKVIXYTY3WO
#\\\|4MVAAR5EWLLVWYZGN35OCTK2LNHZ5DXSMRMH6NQG53UF7ITSG3U \ / AMOS7 \ YOURUM ::
#\[7]IDVNVNBWCWJ2DXVFJ2KDJM5N6KWEH43TGTWXNK7XQCPET3EGAEAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
