#!/usr/bin/env perl

use v5.32;
use utf8;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use Encode                qw| encode_utf8 |;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;
use IO::Handle;
use IO::Compress::Xz;
use Test::More;
use Time::HiRes;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::NTIME              qw| ntime_to_b32 |;
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use AMOS7::Console::TimeMaps  ();
use AMOS7::Console::Resolve   ();

our %data;
our %code;

sub load_module {
    my $name = shift;
    my $path = catfile( $root, 'src', $name );
    open my $fh, qw| < |, $path or die "$path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    my $translated = p7_syntax__translate($src);
    my $cref       = eval "sub {\n$translated\n}";
    die "$name : $EVAL_ERROR" if $EVAL_ERROR or ref $cref ne qw| CODE |;
    $code{$name} = $cref;
}

{

    package P7TestTimer;
    sub new       { return bless { 'active' => 1 }, shift }
    sub cancel    { $_[0]->{'active'} = 0 }
    sub is_active { return $_[0]->{'active'} }
}

$code{'event.add_timer'} = sub {
    return P7TestTimer->new;
};
$code{'base.log'}                = sub { return TRUE };
$code{'base.logs'}               = sub { return TRUE };
$code{'base.ntime.b32'}          = sub { return qw| P7TESTTIME | };
$code{'base.code.call_expected'} = sub { return FALSE };
$code{'p7-log.containment'}      = sub { return FALSE };

load_module('p7-log.time_map');
load_module('p7-log.add_line');

my $tmp = tempdir( 'time-maps-XXXXXX', 'TMPDIR' => 1, 'CLEANUP' => 1 );
umask 027;
$data{'log'}{'protocol_7'}{'path'}     = $tmp;
$data{'log'}{'protocol_7'}{'dir_mask'} = 0750;
$data{'log'}{'protocol_7'}{'user'}     = getpwuid $EFFECTIVE_USER_ID;
$data{'log'}{'files'}                  = {};
$data{'p7-log'}{'anon'}{'enabled'}     = FALSE;
$data{'p7-log'}{'time-map'}{'seconds'} = 1;
$data{'p7-log'}{'time-map'}{'bytes'}   = 96;
$data{'p7-log'}{'time-map'}{'entries'} = 2;

my $base = 3300000000000;

sub stamp {
    my $seconds = shift;
    return ntime_to_b32( $base + $seconds * 4200 );
}

sub append_line {
    my ( $log_name, $stamp, $message ) = @ARG;
    my $line   = sprintf "%s %07d 0 %s\n", $stamp, 7, $message;
    my $wire   = encode_utf8($line);
    my $result = $code{'p7-log.add_line'}->( $log_name, \$wire );
    ok( $result, "writer accepted $log_name $stamp" ) if not $result;
    return $line;
}

sub read_bytes {
    my $path = shift;
    open my $fh, '<:raw', $path or die "$path : $OS_ERROR";
    my $content = do { local $RS = undef; <$fh> };
    close $fh;
    return $content;
}

##[ writer checkpoints and prefix segments ]##################################

my $log_name = 'host-a.writer.zenka';
my @lines;
push @lines, append_line( $log_name, stamp(0),    'first' );
push @lines, append_line( $log_name, stamp(0.01), "\x{fc}" x 60 );
push @lines, append_line( $log_name, stamp(0.02), 'below both thresholds' );
push @lines, append_line( $log_name, stamp(1.4),  'time threshold' );
$data{'log'}{'files'}->{$log_name}->{'fh'}->flush;

my $log_path = catfile( $tmp, "$log_name.log" );
my $map_path = AMOS7::Console::TimeMaps::map_path($log_path);
my $map      = AMOS7::Console::TimeMaps::read_map($log_path);
diag explain $map if defined $map->{'error'};
ok( !defined $map->{'error'}, 'writer map parses and matches its source' );
is_deeply(
    [ map { $ARG->{'line'} } @{ $map->{'entries'} } ],
    [ 1, 3, 4 ],
    'first line, byte threshold and time threshold checkpoint'
);
is_deeply(
    [ map { $ARG->{'offset'} } @{ $map->{'entries'} } ],
    [   0,
        length( encode_utf8( join '', @lines[ 0 .. 1 ] ) ),
        length( encode_utf8( join '', @lines[ 0 .. 2 ] ) )
    ],
    'checkpoint offsets are line starts'
);
is( ( stat($map_path) )[2] & 0777, 0640, 'map mode is 0640' );
my $recent = $data{'p7-log'}{'time-map'}{'recent'}->{$log_name};
is( scalar @{$recent},     2, 'recent map tail is capped by configuration' );
is( $recent->[-1]{'file'}, $log_path, 'recent entries carry their file' );
ok( ( exists $recent->[-1]{'offset'} and !exists $recent->[-1]{'text'} ),
    'recent entries carry offsets, not log payloads' );

my $file_data = $data{'log'}{'files'}->{$log_name};
$file_data->{'timer'}->cancel;
$file_data->{'fh'}->flush;
flock( $file_data->{'fh'}, 8 );
close( $file_data->{'fh'} );
$file_data->{'locked'} = FALSE;
$file_data->{'fh'}     = undef;
$file_data->{'timer'}  = undef;
push @lines, append_line( $log_name, stamp(86400), 'new prefix segment' );
$file_data = $data{'log'}{'files'}->{$log_name};
$file_data->{'fh'}->flush;
$map = AMOS7::Console::TimeMaps::read_map($log_path);
is( $map->{'entries'}[-1]{'line'},
    5, 'reopen resumes the absolute line number' );
my $map_text = read_bytes($map_path);
is( () = $map_text =~ m{^prefix }mg,
    2, 'a stamp leaving the prefix starts a segment' );
is( $map->{'entries'}[-1]{'stamp'},
    stamp(86400), 'the reader restores the full stamp from prefix and tail' );

##[ an existing log starts its map at the current end ]#######################

my $existing_name = 'host-a.existing.zenka';
my $existing_path = catfile( $tmp, "$existing_name.log" );
my $existing_old  = join '',
    map { sprintf "%s 7654321 1 old line %d\n", stamp( 8 + $ARG ), $ARG }
    0 .. 1;
open my $existing_fh, '>:raw', $existing_path or die $OS_ERROR;
print {$existing_fh} $existing_old;
close $existing_fh;
my $existing_offset = length $existing_old;
append_line( $existing_name, stamp(10), 'first mapped tail line' );
$data{'log'}{'files'}->{$existing_name}->{'fh'}->flush;
my $existing_map = AMOS7::Console::TimeMaps::read_map($existing_path);
ok( !defined $existing_map->{'error'}, 'existing log gets a writer map' );
is( $existing_map->{'entries'}[0]{'offset'},
    $existing_offset,
    'its first checkpoint is the current end before the append' );
is( $existing_map->{'entries'}[0]{'line'},
    '-', 'the legacy line count stays unknown' );

append_line( $existing_name, stamp(11), 'second mapped tail line' );
my $existing_data = $data{'log'}{'files'}->{$existing_name};
$existing_data->{'timer'}->cancel;
$existing_data->{'fh'}->flush;
flock( $existing_data->{'fh'}, 8 );
close( $existing_data->{'fh'} );
$existing_data->{'locked'} = FALSE;
$existing_data->{'fh'}     = undef;
$existing_data->{'timer'}  = undef;
append_line( $existing_name, stamp(12), 'third mapped tail line' );
$existing_data = $data{'log'}{'files'}->{$existing_name};
$existing_data->{'fh'}->flush;
$existing_map = AMOS7::Console::TimeMaps::read_map($existing_path);
is_deeply( [ map { $ARG->{'line'} } @{ $existing_map->{'entries'} } ],
    [qw| - - - |],
    'reopen preserves unknown line numbers without a legacy scan' );
my $existing_future
    = int AMOS7::NTIME::ntime_to_unix( $base + 86400 * 30 * 4200 );
utime( $existing_future, $existing_future, $existing_path );
my $existing_result = AMOS7::Console::Resolve::resolve(
    notes        => [],
    console_path => catfile( $tmp, 'no-console' ),
    log_dir      => $tmp,
    drift        => 0.001,
    stamp        => stamp(10),
);
my ($existing_record) = grep {
            $ARG->{'source'} eq qw| p7-log |
        and $ARG->{'place'} eq qw| exact |
} @{ $existing_result->{'records'} };
is( $existing_record->{'text'},
    'first mapped tail line',
    'resolver uses a map with an unknown line number'
);
is( $existing_record->{'position'},
    $existing_offset, 'resolver position comes from the checkpoint offset' );

##[ real containment writes one map entry per xz stream ]#####################

load_module('base.interval.rhythm.non-linear');
load_module('base.interval.next');
load_module('base.time.steady');
load_module('p7-log.containment');
my $contained_name  = 'host-a.contained.zenka';
my $first_contained = stamp(2.01);
append_line( $contained_name, stamp( 2 + $ARG / 100 ), "worker item $ARG" )
    for 1 .. 13;
my $active
    = $data{'p7-log'}{'containment'}{'streams'}->{$contained_name}
    ->{'active'};
ok( defined $active, 'repeating lines entered containment' );
my ($xz_path) = glob catfile( $tmp, "$contained_name.containment.*.xz" );
ok( defined $xz_path, 'containment stream exists' );
my $xz_map = AMOS7::Console::TimeMaps::read_map( $xz_path,
    qw| check_offsets | => FALSE );
diag explain $xz_map if defined $xz_map->{'error'};
ok( !defined $xz_map->{'error'}, 'xz stream map matches its source' );
is( scalar @{ $xz_map->{'entries'} }, 1, 'one checkpoint per xz stream' );
ok( exists $data{'p7-log'}{'time-map'}{'recent'}->{$contained_name},
    'recent xz entry is filed under its own log' );
is_deeply(
    [ map { $xz_map->{'entries'}[0]{$ARG} } qw| stamp offset line | ],
    [ $first_contained, 0, 1 ],
    'xz checkpoint names its first uncompressed line'
);
$code{'p7-log.containment'}->( qw| end |, $contained_name, qw| test-end | );

##[ resolver with a map, without a map, and with stale maps ]#################

my $logs
    = tempdir( 'time-map-resolve-XXXXXX', 'TMPDIR' => 1, 'CLEANUP' => 1 );
my $name = 'host-a.resolve.zenka.log';
my $path = catfile( $logs, $name );
my ( @resolve_lines, @offsets );
my $offset = 0;
foreach my $number ( 1 .. 80 ) {
    push @offsets, $offset;
    my $line = sprintf "%s 7654321 1 filler %03d\n",
        stamp( $number * 2 ), $number;
    push @resolve_lines, $line;
    $offset += length $line;
}
open my $log_fh, '>:raw', $path or die $OS_ERROR;
print {$log_fh} join '', @resolve_lines;
close $log_fh;
my $future = int AMOS7::NTIME::ntime_to_unix( $base + 86400 * 30 * 4200 );
utime( $future, $future, $path );
utime( $future, $future, $xz_path );
my $xz_result = AMOS7::Console::Resolve::resolve(
    notes        => [],
    console_path => catfile( $tmp, 'no-console' ),
    log_dir      => $tmp,
    drift        => 0.001,
    stamp        => $first_contained,
);
my ($xz_record) = grep {
            $ARG->{'source'} eq qw| p7-log |
        and $ARG->{'place'} eq qw| exact |
} @{ $xz_result->{'records'} };
is( $xz_record->{'file'},
    ( $xz_path =~ m{([^/]+)$} )[0],
    'resolver reads the mapped xz stream'
);
is( $xz_record->{'position'},
    1, 'xz map and result use the same line number' );
my %source = (
    notes        => [],
    console_path => catfile( $tmp, 'no-console' ),
    log_dir      => $logs,
    drift        => 0.1,
);

sub exact_records {
    my $result = shift;
    return [
        grep {
                    $ARG->{'source'} eq qw| p7-log |
                and $ARG->{'place'} eq qw| exact |
        } @{ $result->{'records'} }
    ];
}

my $target = stamp(120);
my $built  = AMOS7::Console::Resolve::resolve( %source, stamp => $target );
is( exact_records($built)->[0]{'text'},
    'filler 060', 'an old log resolves while its map is built on demand' );
ok( -e AMOS7::Console::TimeMaps::map_path($path),
    'reader cached the new map' );
my $mapped = AMOS7::Console::Resolve::resolve( %source, stamp => $target );
my $plain  = AMOS7::Console::Resolve::resolve(
    %source,
    stamp    => $target,
    time_map => FALSE
);
is( exact_records($mapped)->[0]{'text'},
    'filler 060', 'map lookup resolves' );
is( exact_records($plain)->[0]{'text'},
    'filler 060', 'bisection without a map resolves the same line' );
cmp_ok( $mapped->{'bytes'}, '<', $plain->{'bytes'},
    'map lookup reads fewer bytes than bisection' );

open $log_fh, '+<:raw', $path or die $OS_ERROR;
truncate( $log_fh, $offsets[19] ) or die $OS_ERROR;
close $log_fh;
utime( $future, $future, $path );
my $short = AMOS7::Console::Resolve::resolve( %source, stamp => stamp(20) );
is( exact_records($short)->[0]{'text'},
    'filler 010', 'a map for a shorter source falls back to bisection' );

my $replacement       = catfile( $logs, 'replacement' );
my @replacement_lines = @resolve_lines;
$replacement_lines[59] = "$target 7654321 1 replacement 060\n";
open $log_fh, '>:raw', $replacement or die $OS_ERROR;
print {$log_fh} join '', @replacement_lines;
close $log_fh;
rename( $replacement, $path ) or die $OS_ERROR;
utime( $future, $future, $path );
my $replaced = AMOS7::Console::Resolve::resolve( %source, stamp => $target );
is( exact_records($replaced)->[0]{'text'},
    'replacement 060',
    'a replaced source falls back to its own contents'
);
my $old_map = AMOS7::Console::TimeMaps::parse_map(
    read_bytes( AMOS7::Console::TimeMaps::map_path($path) ) );
open $log_fh, '<:raw', $path or die $OS_ERROR;
ok( !AMOS7::Console::TimeMaps::validate_source( $old_map, $log_fh ),
    'source identity rejects the replaced inode' );
close $log_fh;

done_testing;

#,,.,,.,.,..,,,.,,,,,,...,,..,.,.,...,...,,,,,..,,...,..,,,,.,,,,,.,.,.,.,...,
#5OF2CRJHU5UOZSVS2GCU6CKJVSYGMMVTIRQW2IU4N7MLBMPAAAL3VWW5VLWCT4SFDLMTR6OGQSYNI
#\\\|V4RP24ADRS7B4CAZ4YHRZEFGKGGRBCIPUS6DIYB7KIEJ5CIBKAP \ / AMOS7 \ YOURUM ::
#\[7]C4WJGG6BTA7VS4JBA2NRPEU5T6BIC3K5ZHY7GZGQKVJ3TGCF76CQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
