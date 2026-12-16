package AMOS7::VerifyMap;

## pure verification maps, canonical lines, and lossless rgb pictures.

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

our $VERSION = qw| AMOS7::VerifyMap-VERSION.PJXYLCA |;

@EXPORT_OK = qw|
    new_map
    cell_bounds
    record_check
    record_write
    draw_cell
    map_to_bytes
    map_from_bytes
    merge_maps
    condition_png
    checksums_png
    checksums_from_png
    difference_png
    difference_cell_png
    DEFAULT_SIDE
    MAX_SIDE
    MAX_MAP_BYTES
    MAX_TIME
    |;

use AMOS7::N7FS::Sum    qw| bmw384_bytes bmw_b32 |;
use Compress::Raw::Zlib qw| crc32 Z_BUF_ERROR Z_FINISH Z_OK Z_STREAM_END |;

use constant DEFAULT_SIDE  => 128;
use constant MAX_SIDE      => 1024;
use constant MAX_MAP_BYTES => 134217728;
use constant MAX_TIME      => '9223372036854775807';
use constant MAX_READ_MS   => 4294967295;
use constant MAX_RETRIES   => 4294967295;
use constant MAX_PNG_BYTES => 536870912;

my %STATE = map { $ARG => TRUE } qw| unknown good suspect damaged cleared |;
my %SEVERITY = (
    'good'    => 0,
    'cleared' => 1,
    'unknown' => 2,
    'suspect' => 3,
    'damaged' => 4,
);

sub _uint {
    my ( $value, $maximum ) = @ARG;
    return FALSE if not defined $value or ref $value;
    return FALSE if $value                        !~ m|\A\d+\z|;
    return FALSE if length($value) > 1 and $value =~ m|\A0|;
    return FALSE if length($value) > length($maximum);
    return FALSE
        if length($value) == length($maximum)
        and $value gt $maximum;
    return TRUE;
}

sub _uint_compare {
    my ( $left, $right ) = @ARG;
    return length($left) <=> length($right) || $left cmp $right;
}

sub _uint_max {
    return _uint_compare( $ARG[0], $ARG[1] ) >= 0 ? $ARG[0] : $ARG[1];
}

sub _uint_min {
    return _uint_compare( $ARG[0], $ARG[1] ) <= 0 ? $ARG[0] : $ARG[1];
}

sub _name {
    my $value = shift // '';
    return $value =~ m|\A[A-Za-z0-9][A-Za-z0-9_.:@-]{0,127}\z|;
}

sub _serial {
    my $value = shift // '';
    return TRUE if $value eq '-';
    return _name($value);
}

sub _side {
    my $side = shift // '';
    return FALSE if $side !~ m|\A\d+\z|;
    return FALSE if $side < 1 or $side > MAX_SIDE;
    return FALSE if $side & ( $side - 1 );
    return TRUE;
}

sub _cell_index {
    my ( $map, $cell ) = @ARG;
    return
           defined $cell
        && !ref $cell
        && $cell =~ m|\A\d+\z|
        && $cell < $map->{'side'} * $map->{'side'};
}

sub _blank_cell {
    return {
        'last_verified' => 0,
        'last_written'  => 0,
        'read_ms'       => 0,
        'retries'       => 0,
        'state'         => 'unknown',
        'failure'       => undef,
        'repair_ready'  => FALSE,
    };
}

sub _copy_cell {
    my $cell = shift;
    return {
        'last_verified' => $cell->{'last_verified'},
        'last_written'  => $cell->{'last_written'},
        'read_ms'       => $cell->{'read_ms'},
        'retries'       => $cell->{'retries'},
        'state'         => $cell->{'state'},
        'failure'       => $cell->{'failure'},
        'repair_ready'  => $cell->{'repair_ready'},
    };
}

sub new_map {
    my %opt  = @_;
    my $side = $opt{'side'} // DEFAULT_SIDE;
    die "verify map : invalid name\n" if not _name( $opt{'name'} );
    die "verify map : invalid size\n"
        if not _uint( $opt{'size'}, MAX_TIME );
    die "verify map : invalid side\n" if not _side($side);
    die "verify map : invalid serial\n"
        if not _serial( $opt{'serial'} // '-' );
    my $map = {
        'name'    => $opt{'name'},
        'size'    => "$opt{'size'}",
        'side'    => 0 + $side,
        'serial'  => $opt{'serial'} // '-',
        'trusted' => TRUE,
        'cells'   => [],
    };
    $map->{'cells'}->[$ARG] = _blank_cell() foreach 0 .. $side * $side - 1;
    return bless $map, __PACKAGE__;
}

sub cell_bounds {
    my ( $map, $cell ) = @ARG;
    die "verify map : invalid cell\n" if not _cell_index( $map, $cell );
    my $count  = $map->{'side'} * $map->{'side'};
    my $base   = int( $map->{'size'} / $count );
    my $extra  = $map->{'size'} % $count;
    my $offset = $cell * $base + ( $cell < $extra ? $cell : $extra );
    my $length = $base + ( $cell < $extra ? 1 : 0 );
    return ( $offset, $length );
}

sub _check_cell_arguments {
    my ( $map, $cell, $time, $read_ms ) = @ARG;
    die "verify map : invalid cell\n" if not _cell_index( $map, $cell );
    die "verify map : invalid time\n" if not _uint( $time, MAX_TIME );
    die "verify map : invalid read time\n"
        if not _uint( $read_ms, MAX_READ_MS );
}

## times are taken as given, an earlier one too : a clock that was wrong    ##
## once must not close a cell for good. the order is the order of the calls ##
sub record_check {
    my ( $map, %opt ) = @_;
    my $cell_id = $opt{'cell'};
    my $time    = $opt{'time'};
    my $read_ms = $opt{'read_ms'} // 0;
    my $outcome = $opt{'outcome'} // '';
    _check_cell_arguments( $map, $cell_id, $time, $read_ms );
    my $cell = $map->{'cells'}->[$cell_id];
    die "verify map : unknown check outcome\n"
        if $outcome ne 'good' && $outcome ne 'wrong' && $outcome ne 'stalled';

    my $observed = $opt{'observed'};
    if ( $outcome eq 'wrong' ) {
        die "verify map : wrong outcome needs a bmw-384 observation\n"
            if not defined $observed
            or ref $observed
            or utf8::is_utf8($observed)
            or length($observed) != 48;
    }
    my $state        = $cell->{'state'};
    my $repair_ready = $cell->{'repair_ready'};
    $cell->{'repair_ready'} = FALSE;

    if ( $outcome eq 'good' ) {
        ## damaged and right again without a known write : like suspect ##
        $cell->{'state'}
            = $state eq 'suspect'                       ? 'cleared'
            : $state eq 'damaged' && not($repair_ready) ? 'cleared'
            :                                             'good';
        $cell->{'failure'} = undef;
    } else {
        $cell->{'retries'}++ if $cell->{'retries'} < MAX_RETRIES;
        if ( $state ne 'damaged' ) {
            $cell->{'state'} = 'suspect';
            if (    $state eq 'suspect'
                and $outcome eq 'wrong'
                and defined $cell->{'failure'}
                and $cell->{'failure'} eq $observed ) {
                $cell->{'state'} = 'damaged';
            }
        }
        $cell->{'failure'} = $outcome eq 'wrong' ? $observed : undef;
    }
    $cell->{'last_verified'} = "$time";
    $cell->{'read_ms'}       = "$read_ms";
    return $cell->{'state'};
}

sub record_write {
    my ( $map, %opt ) = @_;
    my $cell_id = $opt{'cell'};
    my $time    = $opt{'time'};
    _check_cell_arguments( $map, $cell_id, $time, 0 );
    my $cell = $map->{'cells'}->[$cell_id];
    $cell->{'last_written'} = "$time";
    $cell->{'repair_ready'} = TRUE if $cell->{'state'} eq 'damaged';
    return $cell;
}

sub _random_below {
    my ( $random, $limit ) = @ARG;
    die "verify map : random source must be a callback\n"
        if ref $random ne 'CODE';
    my $value = $random->($limit);
    die "verify map : random source returned an invalid value\n"
        if not defined $value
        or ref $value
        or $value !~ m|\A\d+\z|
        or $value >= $limit;
    return $value;
}

sub _draw_weight {
    my ( $cell, $slow_ms ) = @ARG;
    my $weight = 1 + ( $cell->{'retries'} < 15 ? $cell->{'retries'} : 15 );
    if ( $cell->{'read_ms'} > $slow_ms ) {
        my $slow = int( $cell->{'read_ms'} / $slow_ms ) - 1;
        $weight += $slow < 15 ? $slow : 15;
    }
    return $weight;
}

sub _weighted_cell {
    my ( $map, $candidates, $random, $slow_ms, $also_exclude ) = @_;
    my @draw;
    my $total = 0;
    foreach my $cell_id ( @{$candidates} ) {
        next if defined $also_exclude && $cell_id == $also_exclude;
        my $weight = _draw_weight( $map->{'cells'}->[$cell_id], $slow_ms );
        $total += $weight;
        push @draw, [ $cell_id, $total ];
    }
    return undef if not @draw;
    my $ticket = _random_below( $random, $total );
    foreach my $entry (@draw) {
        return $entry->[0] if $ticket < $entry->[1];
    }
    die "verify map : weighted draw failed\n";
}

sub draw_cell {
    my ( $map, %opt ) = @_;
    my $random  = $opt{'random'};
    my $slow_ms = $opt{'slow_ms'} // 1000;
    die "verify map : invalid slow threshold\n"
        if not _uint( $slow_ms, MAX_READ_MS )
        or $slow_ms == 0;
    my $now = $opt{'now'};
    die "verify map : invalid draw time\n"
        if defined $now and not _uint( $now, MAX_TIME );
    my %exclude;
    my $spec = $opt{'exclude'};

    if ( ref $spec eq 'ARRAY' ) {
        $exclude{$ARG} = TRUE foreach @{$spec};
    } elsif ( ref $spec eq 'HASH' ) {
        %exclude = %{$spec};
    }
    my @candidates;
    foreach my $cell_id ( 0 .. $map->{'side'} * $map->{'side'} - 1 ) {
        next if $exclude{$cell_id};
        next
            if ref $spec eq 'CODE'
            && $spec->($cell_id);
        push @candidates, $cell_id;
    }
    return undef          if not @candidates;
    return $candidates[0] if @candidates == 1;

    my $first = _weighted_cell( $map, \@candidates, $random, $slow_ms );
    my $second
        = _weighted_cell( $map, \@candidates, $random, $slow_ms, $first );
    return $first if not defined $second;
    my $left  = $map->{'cells'}->[$first];
    my $right = $map->{'cells'}->[$second];
    ## a time still to come is none : a wrong clock would hide the cell ##
    my ( $left_unchecked, $right_unchecked ) = map {
        $ARG->{'last_verified'} == 0
            || defined $now
            && _uint_compare( $ARG->{'last_verified'}, $now )
            > 0
    } ( $left, $right );
    return $first  if $left_unchecked  && !$right_unchecked;
    return $second if $right_unchecked && !$left_unchecked;
    my $age = _uint_compare( $left->{'last_verified'},
        $right->{'last_verified'} );
    return $first  if $age < 0;
    return $second if $age > 0;
    return _random_below( $random, 2 ) ? $second : $first;
}

sub _cell_line {
    my ( $cell_id, $cell ) = @_;
    die "verify map : invalid cell state\n"
        if not $STATE{ $cell->{'state'} // '' };
    die "verify map : invalid verification time\n"
        if not _uint( $cell->{'last_verified'}, MAX_TIME );
    die "verify map : invalid write time\n"
        if not _uint( $cell->{'last_written'}, MAX_TIME );
    die "verify map : invalid read time\n"
        if not _uint( $cell->{'read_ms'}, MAX_READ_MS );
    die "verify map : invalid retries\n"
        if not _uint( $cell->{'retries'}, MAX_RETRIES );
    return join ' ', $cell_id,
        @{$cell}{qw| last_verified last_written read_ms retries state |};
}

sub map_to_bytes {
    my $map = shift;
    die "verify map : not a map\n"      if ref $map ne __PACKAGE__;
    die "verify map : invalid name\n"   if not _name( $map->{'name'} );
    die "verify map : invalid serial\n" if not _serial( $map->{'serial'} );
    die "verify map : invalid size\n"
        if not _uint( $map->{'size'}, MAX_TIME );
    die "verify map : invalid side\n" if not _side( $map->{'side'} );
    my $count = $map->{'side'} * $map->{'side'};
    die "verify map : wrong cell count\n"
        if ref $map->{'cells'} ne 'ARRAY'
        or @{ $map->{'cells'} } != $count;
    my $body = join '',
        "p7 verify map 1\n",
        "name $map->{'name'}\n",
        "size $map->{'size'}\n",
        "side $map->{'side'}\n",
        "serial $map->{'serial'}\n";
    $body .= _cell_line( $ARG, $map->{'cells'}->[$ARG] ) . "\n"
        foreach 0 .. $count - 1;
    return $body . 'checksum ' . bmw_b32( bmw384_bytes($body) ) . "\n";
}

sub _read_refusal {
    my $reason = shift;
    return wantarray ? ( undef, $reason ) : undef;
}

sub map_from_bytes {
    my $bytes = shift // '';
    return _read_refusal('too_large') if length($bytes) > MAX_MAP_BYTES;
    return _read_refusal('encoding')
        if utf8::is_utf8($bytes)
        || $bytes !~ m|\n\z|
        || $bytes =~ m|[^\x20-\x7e\n]|;
    my $checksum_at = rindex( $bytes, "\n", length($bytes) - 2 );
    return _read_refusal('encoding') if $checksum_at < 0;
    my $body     = substr( $bytes, 0, $checksum_at + 1 );
    my $sum_line = substr( $bytes, $checksum_at + 1 );
    return _read_refusal('checksum')
        if $sum_line !~ m|\Achecksum ([A-Z2-7]{77})\n\z|;
    return _read_refusal('checksum')
        if bmw_b32( bmw384_bytes($body) ) ne $1;

    my @lines = split m|\n|, $body, -1;
    pop @lines;
    return _read_refusal('encoding') if @lines < 6;
    return _read_refusal('version')  if shift @lines ne 'p7 verify map 1';
    my %head;
    foreach my $field (qw| name size side serial |) {
        my $line = shift @lines // '';
        return _read_refusal('encoding')
            if $line !~ m|\A$field ([^\x20]+)\z|;
        $head{$field} = $1;
    }
    return _read_refusal('name')   if not _name( $head{'name'} );
    return _read_refusal('serial') if not _serial( $head{'serial'} );
    return _read_refusal('limits')
        if !_uint( $head{'size'}, MAX_TIME )
        || !_side( $head{'side'} );
    my $side  = 0 + $head{'side'};
    my $count = $side * $side;
    return _read_refusal('cells') if @lines != $count;

    my $map = {
        'name'    => $head{'name'},
        'size'    => $head{'size'},
        'side'    => $side,
        'serial'  => $head{'serial'},
        'trusted' => FALSE,
        'cells'   => [],
    };

    foreach my $cell_id ( 0 .. $count - 1 ) {
        my @field = split m| |, $lines[$cell_id], -1;
        return _read_refusal('cells')
            if @field != 6 || $field[0] ne "$cell_id";
        my $cell = {
            'last_verified' => $field[1],
            'last_written'  => $field[2],
            'read_ms'       => $field[3],
            'retries'       => $field[4],
            'state'         => $field[5],
            'failure'       => undef,
            'repair_ready'  => FALSE,
        };
        return _read_refusal('limits')
            if !_uint( $cell->{'last_verified'}, MAX_TIME )
            || !_uint( $cell->{'last_written'},  MAX_TIME )
            || !_uint( $cell->{'read_ms'},       MAX_READ_MS )
            || !_uint( $cell->{'retries'},       MAX_RETRIES );
        return _read_refusal('state') if not $STATE{ $cell->{'state'} };
        $map->{'cells'}->[$cell_id] = $cell;
    }
    bless $map, __PACKAGE__;
    return wantarray ? ( $map, undef ) : $map;
}

sub _worse_state {
    my ( $left, $right ) = @ARG;
    return $SEVERITY{$left} >= $SEVERITY{$right} ? $left : $right;
}

sub merge_maps {
    my ( $local, $incoming ) = @ARG;
    die "verify map : merge needs two maps\n"
        if ref $local ne __PACKAGE__
        || ref $incoming ne __PACKAGE__;
    die "verify map : merge identity mismatch\n"
        if $local->{'name'} ne $incoming->{'name'}
        || $local->{'size'} ne $incoming->{'size'}
        || $local->{'side'} != $incoming->{'side'}
        || $local->{'serial'} ne $incoming->{'serial'};
    my $merged = {
        'name'    => $local->{'name'},
        'size'    => $local->{'size'},
        'side'    => $local->{'side'},
        'serial'  => $local->{'serial'},
        'trusted' => $local->{'trusted'} && $incoming->{'trusted'},
        'cells'   => [],
    };
    foreach my $cell_id ( 0 .. $local->{'side'} * $local->{'side'} - 1 ) {
        my $left  = $local->{'cells'}->[$cell_id];
        my $right = $incoming->{'cells'}->[$cell_id];
        my $cell  = _copy_cell($left);
        $cell->{'retries'}
            = _uint_max( $left->{'retries'}, $right->{'retries'} );
        if ( $incoming->{'trusted'} ) {
            my $newer = _uint_compare( $right->{'last_verified'},
                $left->{'last_verified'} );
            my $source = $newer > 0 ? $right : $left;
            $cell->{'last_verified'} = $source->{'last_verified'};
            $cell->{'read_ms'}       = $source->{'read_ms'};
            $cell->{'state'}
                = $newer == 0
                ? _worse_state( $left->{'state'}, $right->{'state'} )
                : $source->{'state'};
            $cell->{'failure'}      = $source->{'failure'};
            $cell->{'last_written'} = _uint_max( $left->{'last_written'},
                $right->{'last_written'} );
            $cell->{'repair_ready'} = $source->{'repair_ready'};
        } else {
            $cell->{'last_verified'} = _uint_min( $left->{'last_verified'},
                $right->{'last_verified'} );
            $cell->{'read_ms'}
                = _uint_max( $left->{'read_ms'}, $right->{'read_ms'} );
            ## `damaged` leads to a write : a claim from outside is only a ##
            ## reason to read again, the own check decides                 ##
            my $claimed
                = $right->{'state'} eq 'damaged'
                ? 'suspect'
                : $right->{'state'};
            $cell->{'state'} = _worse_state( $left->{'state'}, $claimed );
        }
        $merged->{'cells'}->[$cell_id] = $cell;
    }
    return bless $merged, __PACKAGE__;
}

sub _hilbert_xy {
    my ( $side, $distance ) = @ARG;
    my ( $x,    $y )        = ( 0, 0 );
    for ( my $step = 1; $step < $side; $step *= 2 ) {
        my $rx = 1 & int( $distance / 2 );
        my $ry = 1 & ( $distance ^ $rx );
        if ( $ry == 0 ) {
            if ( $rx == 1 ) {
                $x = $step - 1 - $x;
                $y = $step - 1 - $y;
            }
            ( $x, $y ) = ( $y, $x );
        }
        $x += $step * $rx;
        $y += $step * $ry;
        $distance = int( $distance / 4 );
    }
    return ( $x, $y );
}

sub _hsv_rgb {
    my ( $hue, $saturation, $value ) = @ARG;
    my $chroma = int( $value * $saturation / 255 );
    my $x      = int( $chroma * ( 60 - abs( $hue % 120 - 60 ) ) / 60 );
    my $m      = $value - $chroma;
    my @rgb;
    if    ( $hue < 60 )  { @rgb = ( $chroma, $x,      0 ) }
    elsif ( $hue < 120 ) { @rgb = ( $x,      $chroma, 0 ) }
    elsif ( $hue < 180 ) { @rgb = ( 0, $chroma, $x ) }
    elsif ( $hue < 240 ) { @rgb = ( 0, $x,      $chroma ) }
    elsif ( $hue < 300 ) { @rgb = ( $x,      0, $chroma ) }
    else                 { @rgb = ( $chroma, 0, $x ) }
    return map { $ARG + $m } @rgb;
}

sub _png_chunk {
    my ( $type, $data ) = @ARG;
    return
          pack( 'N', length $data )
        . $type
        . $data
        . pack( 'N', crc32( $type . $data ) );
}

sub _png_encode {
    my ( $width, $height, $rgb ) = @_;
    die "verify map : invalid rgb picture\n"
        if length($rgb) != $width * $height * 3;
    my $raw = '';
    foreach my $row ( 0 .. $height - 1 ) {
        $raw .= "\0" . substr( $rgb, $row * $width * 3, $width * 3 );
    }
    my ( $deflate, $status )
        = Compress::Raw::Zlib::Deflate->new( -AppendOutput => TRUE );
    die "verify map : zlib deflate setup failed\n" if $status != Z_OK;
    my $compressed = '';
    $status = $deflate->deflate( $raw, $compressed );
    die "verify map : zlib deflate failed\n" if $status != Z_OK;
    $status = $deflate->flush( $compressed, Z_FINISH );
    die "verify map : zlib finish failed\n"
        if $status != Z_OK && $status != Z_STREAM_END;
    my $header = pack( 'NNCCCCC', $width, $height, 8, 2, 0, 0, 0 );
    return
          "\x89PNG\r\n\x1a\n"
        . _png_chunk( 'IHDR', $header )
        . _png_chunk( 'IDAT', $compressed )
        . _png_chunk( 'IEND', '' );
}

sub _png_decode {
    my $png = shift // '';
    die "verify map : png signature mismatch\n"
        if substr( $png, 0, 8 ) ne "\x89PNG\r\n\x1a\n";
    my $at = 8;
    my ( $width, $height, $compressed, $ended ) = ( 0, 0, '', FALSE );
    my $chunk_count = 0;
    while ( $at < length $png ) {
        die "verify map : truncated png chunk\n" if $at + 12 > length $png;
        my $length = unpack 'N', substr( $png, $at, 4 );
        die "verify map : png chunk too large\n"
            if $length > MAX_PNG_BYTES || $at + 12 + $length > length $png;
        my $type = substr( $png, $at + 4, 4 );
        my $data = substr( $png, $at + 8, $length );
        my $sum  = unpack 'N', substr( $png, $at + 8 + $length, 4 );
        die "verify map : png chunk checksum mismatch\n"
            if crc32( $type . $data ) != $sum;
        $at += 12 + $length;
        $chunk_count++;

        if ( $chunk_count == 1 ) {
            die "verify map : png header is not first\n"
                if $type ne 'IHDR' || $length != 13;
            my ( $depth, $color, $compression, $filter, $interlace );
            (   $width, $height, $depth, $color, $compression, $filter,
                $interlace
            ) = unpack 'NNCCCCC', $data;
            die "verify map : unsupported png form\n"
                if $width < 1
                || $height < 1
                || $width > MAX_SIDE * 4
                || $height > MAX_SIDE * 4
                || $width * $height * 3 > MAX_PNG_BYTES
                || $depth != 8
                || $color != 2
                || $compression != 0
                || $filter != 0
                || $interlace != 0;
        } elsif ( $type eq 'IDAT' && !$ended ) {
            $compressed .= $data;
        } elsif ( $type eq 'IEND' && !$ended ) {
            die "verify map : invalid png end\n" if $length != 0;
            $ended = TRUE;
            die "verify map : bytes after png end\n" if $at != length $png;
        } else {
            die "verify map : unexpected png chunk\n";
        }
    }
    die "verify map : incomplete png\n" if !$ended || !$compressed;
    my ( $inflate, $status ) = Compress::Raw::Zlib::Inflate->new(
        -AppendOutput => TRUE,
        -LimitOutput  => TRUE,
        -Bufsize      => 65536
    );
    die "verify map : zlib inflate setup failed\n" if $status != Z_OK;
    my $raw    = '';
    my $stride = $width * 3;
    ## a few bytes can unpack to gigabytes : no more than the picture needs ##
    while ( $status == Z_OK or $status == Z_BUF_ERROR ) {
        my $before = length $raw;
        $status = $inflate->inflate( $compressed, $raw );
        die "verify map : png data length mismatch\n"
            if length($raw) > $height * ( $stride + 1 );
        last if $status != Z_STREAM_END and length($raw) == $before;
    }
    die "verify map : zlib inflate failed\n" if $status != Z_STREAM_END;
    die "verify map : png data length mismatch\n"
        if length($raw) != $height * ( $stride + 1 );
    my $rgb = '';

    foreach my $row ( 0 .. $height - 1 ) {
        my $line = substr( $raw, $row * ( $stride + 1 ), $stride + 1 );
        die "verify map : only filter zero png is accepted\n"
            if substr( $line, 0, 1 ) ne "\0";
        $rgb .= substr( $line, 1 );
    }
    return ( $width, $height, $rgb );
}

sub condition_png {
    my ( $map, %opt ) = @_;
    die "verify map : not a map\n" if ref $map ne __PACKAGE__;
    my $now     = $opt{'now'};
    my $max_age = $opt{'max_age'} // 31536000;
    my $slow_ms = $opt{'slow_ms'} // 1000;
    my $pulse   = $opt{'pulse'}   // 0;
    die "verify map : invalid picture time\n"
        if !_uint( $now,     MAX_TIME )
        || !_uint( $max_age, MAX_TIME )
        || $max_age == 0
        || !_uint( $slow_ms, MAX_READ_MS )
        || $slow_ms == 0;
    die "verify map : pulse is an integer from zero to one thousand\n"
        if !defined $pulse
        || ref $pulse
        || $pulse !~ m|\A\d+\z|
        || $pulse > 1000;
    my $scale = $opt{'scale'} // 1;
    die "verify map : invalid condition picture scale\n"
        if !_uint( $scale, 16 ) || $scale == 0;
    my $side = $map->{'side'};
    my @rows = map { "\0" x ( $side * $scale * 3 ) } 1 .. $side;

    foreach my $cell_id ( 0 .. $side * $side - 1 ) {
        my $cell = $map->{'cells'}->[$cell_id];
        my $age
            = $now > $cell->{'last_verified'}
            ? $now - $cell->{'last_verified'}
            : 0;
        $age = $max_age
            if $age > $max_age
            or $cell->{'last_verified'} == 0
            or $cell->{'last_verified'} > $now;
        ## fresh is turquoise, then blue, violet, magenta, old is red ##
        my $hue = 160 + int( 199 * $age / $max_age );
        my $value
            = $cell->{'read_ms'}
            ? 64 + int( 191 * $slow_ms / ( $slow_ms + $cell->{'read_ms'} ) )
            : 96;
        my $saturation = 255;
        ## what needs a look is brighter than all others, in no age's hue ##
        if ( $cell->{'state'} eq 'suspect' ) {
            ( $hue, $value ) = ( 60, 225 + int( 30 * $pulse / 1000 ) );
        } elsif ( $cell->{'state'} eq 'damaged' ) {
            ( $hue, $saturation ) = ( 60, 0 );
            $value = 225 + int( 30 * $pulse / 1000 );
        } elsif ( $cell->{'state'} eq 'cleared' ) {
            $value      = 64 + int( $value * 3 / 4 );
            $saturation = 170;
        }
        my ( $x, $y ) = _hilbert_xy( $side, $cell_id );
        my $pixel = pack 'C3', _hsv_rgb( $hue, $saturation, $value );
        substr( $rows[$y], $x * $scale * 3, $scale * 3 ) = $pixel x $scale;
    }
    return _png_encode(
        $side * $scale,
        $side * $scale,
        join '', map { $ARG x $scale } @rows
    );
}

sub _checksum_side {
    my ( $checksums, $side ) = @_;
    die "verify map : checksum list expected\n"
        if ref $checksums ne 'ARRAY';
    $side //= DEFAULT_SIDE;
    die "verify map : invalid checksum picture side\n" if not _side($side);
    die "verify map : wrong checksum count\n"
        if @{$checksums} != $side * $side;
    foreach my $sum ( @{$checksums} ) {
        die "verify map : each checksum is exactly forty-eight bytes\n"
            if !defined $sum
            || ref $sum
            || utf8::is_utf8($sum)
            || length($sum) != 48;
    }
    return $side;
}

sub _block_rows {
    my $side = shift;
    my $rows = [ map { "\0" x ( $side * 12 ) } 1 .. $side * 4 ];
    return $rows;
}

sub checksums_png {
    my ( $checksums, %opt ) = @_;
    my $side = _checksum_side( $checksums, $opt{'side'} );
    my $rows = _block_rows($side);
    foreach my $cell_id ( 0 .. $side * $side - 1 ) {
        my ( $x, $y ) = _hilbert_xy( $side, $cell_id );
        foreach my $dy ( 0 .. 3 ) {
            substr( $rows->[ $y * 4 + $dy ],
                $x * 12, 12, substr( $checksums->[$cell_id], $dy * 12, 12 ) );
        }
    }
    return _png_encode( $side * 4, $side * 4, join '', @{$rows} );
}

sub checksums_from_png {
    my $png = shift;
    my ( $width, $height, $rgb ) = _png_decode($png);
    die "verify map : checksum picture is not square blocks\n"
        if $width != $height || $width % 4;
    my $side = $width / 4;
    die "verify map : invalid checksum picture side\n" if not _side($side);
    my $sums = [];
    foreach my $cell_id ( 0 .. $side * $side - 1 ) {
        my ( $x, $y ) = _hilbert_xy( $side, $cell_id );
        my $sum = '';
        foreach my $dy ( 0 .. 3 ) {
            $sum .= substr( $rgb,
                ( ( $y * 4 + $dy ) * $width + $x * 4 ) * 3, 12 );
        }
        $sums->[$cell_id] = $sum;
    }
    return $sums;
}

sub _logged_write {
    my ( $logged, $cell_id ) = @ARG;
    return FALSE if not defined $logged;
    return $logged->($cell_id) ? TRUE : FALSE if ref $logged eq 'CODE';
    return $logged->{$cell_id} ? TRUE : FALSE if ref $logged eq 'HASH';
    return $logged->[$cell_id] ? TRUE : FALSE if ref $logged eq 'ARRAY';
    die "verify map : logged writes need a callback, hash, or array\n";
}

sub difference_cell_png {
    my ( $before, $after, $logged, %opt ) = @_;
    _checksum_side( [$before], 1 );
    _checksum_side( [$after],  1 );
    my $scale = $opt{'scale'} // 16;
    die "verify map : invalid cell picture scale\n"
        if !_uint( $scale, 64 ) || $scale == 0;
    my $width = 4 * $scale;
    my $rows  = [ map { "\0" x ( $width * 3 ) } 1 .. $width ];
    foreach my $pixel ( 0 .. 15 ) {
        my $distance = 0;
        foreach my $channel ( 0 .. 2 ) {
            my $at = $pixel * 3 + $channel;
            my $difference
                = abs(
                      ord( substr $before, $at, 1 )
                    - ord( substr $after, $at, 1 ) );
            $distance = $difference if $difference > $distance;
        }
        my $glow = 64 + int( 191 * $distance / 255 );
        my $color
            = !$distance ? "\0\0\0"
            : $logged    ? pack( 'C3', 0, $glow, 160 )
            :              pack( 'C3', $glow, 0, 255 );
        my $x = $pixel % 4;
        my $y = int( $pixel / 4 );
        foreach my $dy ( 0 .. $scale - 1 ) {
            foreach my $dx ( 0 .. $scale - 1 ) {
                substr(
                    $rows->[ $y * $scale + $dy ],
                    ( $x * $scale + $dx ) * 3,
                    3, $color
                );
            }
        }
    }
    return _png_encode( $width, $width, join '', @{$rows} );
}

sub difference_png {
    my ( $before, $after, $logged, %opt ) = @_;
    my $side = _checksum_side( $before, $opt{'side'} );
    _checksum_side( $after, $side );
    my $rows = _block_rows($side);
    foreach my $cell_id ( 0 .. $side * $side - 1 ) {
        next if $before->[$cell_id] eq $after->[$cell_id];
        my $different = 0;
        foreach my $byte ( 0 .. 47 ) {
            $different++
                if substr( $before->[$cell_id], $byte, 1 ) ne
                substr( $after->[$cell_id], $byte, 1 );
        }
        my $glow = 64 + int( 191 * $different / 48 );
        my $pixel
            = _logged_write( $logged, $cell_id )
            ? pack( 'C3', 0,     $glow, 160 )
            : pack( 'C3', $glow, 0,     255 );
        my ( $x, $y ) = _hilbert_xy( $side, $cell_id );
        foreach my $dy ( 0 .. 3 ) {
            substr( $rows->[ $y * 4 + $dy ], $x * 12, 12 ) = $pixel x 4;
        }
    }
    return _png_encode( $side * 4, $side * 4, join '', @{$rows} );
}

1;

#,,,,,...,,,.,,,.,.,,,,..,..,,,..,,,.,.,.,,..,..,,...,...,,,.,.,.,,.,,.,,,,.,,
#GODUC7RVAU7AHPKYFASPNZPECH3DJSPPVJZILOTS7LXTUAH7DM3ZSBI6XH275BUCBFBWPEP3255MU
#\\\|ZIOUTCCFPYGM6QLFEVR5VDP5UBWEUNAPIARFLRWBA3L435MTBUA \ / AMOS7 \ YOURUM ::
#\[7]ZWP4NVQPWVXWUIFY6KD5FTJAQM7MSDOA4TZNY6URTQSYTWAHXKAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
