#!/usr/bin/env perl

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use Encode                qw| encode_utf8 |;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;
use IO::Compress::Xz;
use IO::Handle;
use IO::Uncompress::UnXz;
use Test::More;
use Time::HiRes;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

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

my @timers;
$code{'event.add_timer'} = sub {
    my $args  = shift;
    my $timer = P7TestTimer->new;
    push @timers, { 'args' => $args, 'timer' => $timer };
    return $timer;
};
$code{'base.log'}                = sub { return TRUE };
$code{'base.logs'}               = sub { return TRUE };
$code{'base.ntime.b32'}          = sub { return qw| P7TESTTIME | };
$code{'base.code.call_expected'} = sub { return FALSE };

load_module('base.interval.rhythm.non-linear');
load_module('base.interval.next');
load_module('base.time.steady');
load_module('p7-log.containment');
load_module('p7-log.add_line');
load_module('p7-log.end_code');

my $tmp
    = tempdir( 'p7-log-containment-XXXXXX', 'TMPDIR' => 1, 'CLEANUP' => 1 );
umask 027;
$data{'log'}{'protocol_7'}{'path'}     = $tmp;
$data{'log'}{'protocol_7'}{'dir_mask'} = 0750;
$data{'log'}{'protocol_7'}{'user'}     = getpwuid $EFFECTIVE_USER_ID;
$data{'log'}{'files'}                  = {};
$data{'p7-log'}{'anon'}{'enabled'}     = FALSE;

sub append_line {
    my ( $log_name, $timestamp, $message ) = @ARG;
    my $expected = sprintf "%s %07d 0 %s\n", $timestamp, 7, $message;
    my $wire     = encode_utf8($expected);
    my $result   = $code{'p7-log.add_line'}->( $log_name, \$wire );
    ok( $result, "append accepted $log_name $timestamp" ) if not $result;
    return $expected;
}

sub read_bytes {
    my $path = shift;
    open my $fh, qw| < |, $path or die "$path : $OS_ERROR";
    binmode $fh;
    my $content = do { local $RS = undef; <$fh> };
    close $fh;
    return $content;
}

sub read_xz {
    my $path = shift;
    my $xz   = IO::Uncompress::UnXz->new($path);
    ok( defined $xz, "xz reader opened $path" );
    return '' if not defined $xz;
    my $content = '';
    my $chunk;
    $content .= $chunk while $xz->read( $chunk, 65536 ) > 0;
    $xz->close;
    return $content;
}

sub flush_plain {
    my $log_name = shift;
    $data{'log'}{'files'}->{$log_name}->{'fh'}->flush;
}

my $log_name = 'test-node.loop-zenka.zenka';
my @loop_lines;
for my $index ( 1 .. 2000 ) {
    push @loop_lines,
        append_line(
        $log_name,
        sprintf( 'T%07d', $index ),
        "worker failed item $index : retrying \x{fc}"
        );
}

ok( defined $data{'p7-log'}{'containment'}{'streams'}->{$log_name}
        ->{'active'},
    'fast digit-varying loop entered containment'
);

my $other_log = 'test-node.other-zenka.zenka';
my @other_lines;
for my $index ( 1 .. 13 ) {
    push @other_lines,
        append_line(
        $other_log,
        sprintf( 'O%07d', $index ),
        "other worker item $index"
        );
}
ok( defined $data{'p7-log'}{'containment'}{'streams'}->{$other_log}
        ->{'active'},
    'second zenka has independent containment'
);

my @settled_lines;
for my $index ( 1 .. 5 ) {
    push @settled_lines,
        append_line(
        $log_name,
        sprintf( 'S%07d', $index ),
        "settled message $index"
        );
}
ok( !defined $data{'p7-log'}{'containment'}{'streams'}->{$log_name}
        ->{'active'},
    'five differing lines ended containment'
);
my $tail_line
    = append_line( $log_name, qw| TAIL0001 |, 'independent plain tail' );

flush_plain($log_name);
my $plain_path = catfile( $tmp, "$log_name.log" );
my $plain      = read_bytes($plain_path);
my @xz_paths   = glob catfile( $tmp, "$log_name.containment.*.xz" );
is( scalar @xz_paths, 1, 'one containment file for the loop episode' );
my $xz_path = $xz_paths[0];
my ($file_name) = $xz_path =~ m{([^/]+)$};
my $expected_xz
    = encode_utf8( join '', @loop_lines, @settled_lines[ 0 .. 3 ] );
my $decoded = read_xz($xz_path);
ok( $decoded eq $expected_xz,
    'xz holds every contained line as exact utf-8 bytes in arrival order' );
is( scalar( () = $decoded =~ m{\n}g ), 2004, 'xz line count is exact' );
cmp_ok(
    -s $xz_path, '<',
    length($expected_xz) / 13,
    'xz growth is far below the uncompressed stream'
);
ok( length($plain) < 4096, 'plain log stays bounded during the long loop' );
is( scalar( () = $plain =~ m{\n}g ),
    16, 'plain log has prefix markers and tail' );
like(
    $plain,
    qr/containment started : file \Q$file_name\E : lines 13/,
    'start marker names file and candidate count'
);
like(
    $plain,
    qr/containment ended : file \Q$file_name\E : lines 2004 : pattern-ended/,
    'end marker names file and total contained count'
);
like( $plain, qr/\Q$tail_line\E\z/,
    'subsequent output returned to plain log' );
is( ( stat($xz_path) )[2] & 0777, 0640, 'containment file mode is 0640' );

my $other_state
    = $data{'p7-log'}{'containment'}{'streams'}->{$other_log}->{'active'};
$other_state->{'last_write'} -= $other_state->{'idle_delay'};
$code{'p7-log.containment'}->( qw| idle |, $other_log );
ok( !defined $data{'p7-log'}{'containment'}{'streams'}->{$other_log}
        ->{'active'},
    'idle close ended a quiet loop'
);
flush_plain($other_log);
my @other_xz_paths = glob catfile( $tmp, "$other_log.containment.*.xz" );
is( scalar @other_xz_paths, 1, 'idle episode has one containment file' );
is( read_xz( $other_xz_paths[0] ),
    join( '', @other_lines ),
    'idle-closed xz contains the complete run'
);
my $other_plain = read_bytes( catfile( $tmp, "$other_log.log" ) );
like(
    $other_plain,
    qr/containment ended .* : lines 13 : idle/,
    'idle end marker carries file and count'
);
is( $data{'p7-log'}{'stats'}{'write_count_since_tick'},
    2019, 'write telemetry includes plain and contained input lines' );
ok( scalar @timers >= 2, 'containment timers use the event timer interface' );

done_testing;

#,,,.,,,.,.,,,,,,,,..,.,,,.,,,,,.,,,,,...,..,,..,,...,...,...,,,,,..,,,.,,..,,
#T6OATMYZTXDCHHKEPL4CJAA6WUQPYASAFDBSEH76ZUJBOJK7Y6ZNSV7MKENAU7MD4E7QV23VDXDHU
#\\\|7W4MRU5ZJ57GW6Z4Z4NBJCGIGDVMCDXFEQVBLN5TZVPLGBJWHF3 \ / AMOS7 \ YOURUM ::
#\[7]NZ7HD4LV2RO3L7QW2RYCLPYNNYGZW2BDQYMF47CSLZN3OIEACUBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
