#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use utf8;

use Cwd qw| abs_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up   = File::Spec->updir;
    my $root = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    $main::root_path = $root;
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our %data;
our %code;
our $call;
my ( $checks, $failed ) = ( 0, 0 );
my $clock = 100;
my $ntime = 8_000_000_000;
my @replies;
my @timers;
our $free_blocks = 10_000_000;

sub check {
    my ( $label, $condition ) = @ARG;
    $checks++;
    if ($condition) { say "ok   : $label"; return TRUE }
    $failed++;
    say "FAIL : $label";
    return FALSE;
}

sub compile_module {
    my ($name) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    CORE::open( my $fh, '<:raw', $path ) or die "cannot read $name";
    my $source = join( '', <$fh> );
    CORE::close($fh);
    my $compiled = eval 'sub { ' . p7_syntax__translate($source) . ' }';
    die "$name compile : $EVAL_ERROR" if not $compiled;
    $code{$name} = $compiled;
}

sub slurp {
    my ($path) = @ARG;
    CORE::open( my $fh, '<:raw', $path ) or return '';
    my $text = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> }
        // '';
    CORE::close($fh);
    return $text;
}

{

    package Fixture::Watcher;
    sub new       { return bless { %{ $_[2] }, 'active' => 1 }, $_[0] }
    sub cancel    { $_[0]->{'active'} = 0; return main::TRUE() }
    sub is_active { return $_[0]->{'active'} ? main::TRUE() : main::FALSE() }
    sub data      { return $_[0]->{'data'} }

    package Fixture::Event;
    sub w { return $_[0]->{'w'} }

    package Filesys::Statvfs;
    sub statvfs { return ( 512, 0, 0, 0, $main::free_blocks, 0, 0, 0 ) }
}

$code{'base.time.steady'}   = sub { return $clock += 0.001 };
$code{'base.ntime'}         = sub { return $ntime += 420 };
$code{'base.n2u_time'}      = sub { return $ARG[0] / 4200 + 1023228000 };
$code{'base.interval.next'} = sub { return 0.001 };
$code{'event.add_timer'}    = sub {
    my $timer = Fixture::Watcher->new( 'timer', $ARG[0] );
    push @timers, $timer;
    return $timer;
};
$code{'base.callback.cmd_reply'} = sub {
    push @replies, { 'id' => $ARG[0], %{ $ARG[1] } };
    return TRUE;
};
$code{'base.perlmod.autoload'} = sub { return TRUE };
$code{'viewer.live.note'}      = sub {
    $data{'viewer'}{'sessions'}{ $ARG[0] }{'live-note'} = $ARG[1];
    return TRUE;
};
$code{'viewer.live.update'} = sub { return TRUE };
compile_module($_) for qw|
    base.format.inline-nested.encode base.format.inline-nested.decode
    |;
$code{'format.inline-nested.encode'}
    = $code{'base.format.inline-nested.encode'};
$code{'format.inline-nested.decode'}
    = $code{'base.format.inline-nested.decode'};

compile_module($_) for qw|
    viewer.live.jpeg-push viewer.record.start viewer.record.frame
    viewer.record.write viewer.record.tick viewer.record.stop
    table-cam.cmd.record table-cam.record.reply
    |;

my $tmp  = tempdir( CLEANUP => 1 );
my $path = "$tmp/sequence/test-one";
mkdir "$tmp/sequence";
mkdir $path;
$data{'viewer'}{'sessions'}{'live'} = {
    'live-process' => { 'pid'  => 123 },
    'live-frames'  => { 'jpeg' => { 'data' => "\xFF\xD8first\xFF\xD9" } },
};
my $started = $code{'viewer.record.start'}->( 'live', 60, $path );
$data{'viewer'}{'sessions'}{'live'}{'live-recording'}{'reply_id'} = 42;
check( 'recording starts with a live source and sufficient space',
    $started->{'mode'} eq 'true' );
check(
    'a second recorder is refused',
    $code{'viewer.record.start'}->( 'live', 60, $path )->{'data'}
        =~ m|already running|
);

my $parser = {};
$code{'viewer.live.jpeg-push'}->( $parser, "noise\xFF\xD8first\xFF\xD9" );
$code{'viewer.record.frame'}->( 'live', $parser->{'newest'} );
$code{'viewer.record.frame'}->( 'live', "\xFF\xD8dropped\xFF\xD9" );
$code{'viewer.record.frame'}->( 'live', "\xFF\xD8second\xFF\xD9" );
my $writer = bless { 'w' => $timers[-1] }, 'Fixture::Event';
$code{'viewer.record.write'}->($writer);
check( 'only the newest pending frame is written',
    $data{'viewer'}{'sessions'}{'live'}{'live-recording'}{'dropped'} == 2 );
check( 'jpeg bytes survive recording unchanged',
    slurp("$path/000001.jpg") eq "\xFF\xD8second\xFF\xD9" );
$code{'viewer.record.frame'}->( 'live', "\xFF\xD8third\xFF\xD9" );
$writer = bless { 'w' => $timers[-1] }, 'Fixture::Event';
$code{'viewer.record.write'}->($writer);
my $stopped = $code{'viewer.record.stop'}->( 'live', 'stopped' );
check(
    'stop reports frames, drops, seconds and path',
    $stopped->{'data'}
        =~ m|^frames : 2 : dropped : 2 : seconds : [0-9.]+ : path : \Q$path\E$|
);
my $index   = slurp("$path/index.p7");
my $decoded = $code{'format.inline-nested.decode'}->($index);
my %values  = map { $ARG->[0] => $ARG->[1] } @$decoded;
check(
    'native index contains every arrival and final counters',
    $values{'frame.1.arrival'} =~ m|^\d+$|
        && $values{'frame.2.arrival'} =~ m|^\d+$|
        && $values{'frames'} == 2
        && $values{'dropped'} == 2
);
check( 'deferred original command receives the final summary',
    @replies == 1 && $replies[0]{'id'} == 42 );

$free_blocks = 1;
my $full = $code{'viewer.record.start'}->( 'live', 60, $path );
check(
    'space estimate keeps the one gigabyte reserve',
    $full->{'mode'} eq 'false' && $full->{'data'} =~ m|too little free space|
);
$data{'viewer'}{'sessions'}{'live'}{'live-recording'} = undef;
check(
    'a missing live source is refused clearly',
    $code{'viewer.record.start'}->( 'other', 60, $path )->{'data'}
        =~ m|not found|
);

$call = { 'args' => '0 bad', 'reply_id' => 1 };
check( 'command enforces the duration range',
    $code{'table-cam.cmd.record'}->()->{'data'} =~ m|between 1 and 300| );
$call = { 'args' => '1 Bad_Name', 'reply_id' => 1 };
check( 'command checks sequence names like series names',
    $code{'table-cam.cmd.record'}->()->{'data'} =~ m|invalid sequence name| );
$call = { 'args' => 'stop', 'reply_id' => 1 };
check( 'stop without an active recording is clear',
    $code{'table-cam.cmd.record'}->()->{'data'} =~ m|no recording| );

$data{'table-cam'}{'cfg'}{'data-dir'} = $tmp;
$data{'viewer'}{'child'}{'pid'}       = 123;
$code{'table-cam.live.session'}       = sub { return 'live' };
$code{'file.make_path'}               = sub { return TRUE };
$code{'viewer.parent.send'}           = sub { return FALSE };
$call = { 'args' => '1 test-one', 'reply_id' => 1 };
my $refused = $code{'table-cam.cmd.record'}->();
check(
    'an existing sequence is refused with its path',
    $refused->{'mode'} eq 'false'
        && $refused->{'data'} eq "sequence already exists : $path"
);
check(
    'a refused sequence name leaves recording state unset',
    not defined $data{'table-cam'}{'record'}{'current'}
);
$call = { 'args' => 'stop', 'reply_id' => 1 };
check(
    'stop after a refused name still finds no recording',
    $code{'table-cam.cmd.record'}->()->{'data'} =~ m|no recording|
);

printf "\n: %d checks passed, %d failed\n", $checks - $failed, $failed;
exit( $failed ? 1 : 0 );

#,,,,,..,,,,,,,,.,...,,,,,,,,,,,,,..,,,,,,.,,,..,,...,...,,..,.,.,,,,,.,,,,.,,
#EYWC7WTYTKMYZOCB4PPHMJDFTYRN5WO7MDTJM5OA4UCNLCEJ5NY7446ZAMJVUACBIBNMPZQTK4IXE
#\\\|DGXJQV2XPXKJPA4H6MTHISICROGRJLQ2WZM4MB77NDDHN6TLY37 \ / AMOS7 \ YOURUM ::
#\[7]OZ3XTSKUH4ISJZDWC4TDXAXBHVXJS2NJ32VCXM3KDYVCYG4PV4AI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
