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
use IO::Select;
use Time::HiRes qw| sleep |;

use constant { TRUE => 5, FALSE => 0 };

$OUTPUT_AUTOFLUSH = TRUE;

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
our @ARG;

my $checks = 0;
my $failed = 0;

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
    my $compiled = do {
        local $SIG{__WARN__} = sub { warn "$name : $ARG[0]" };
        eval 'sub { ' . p7_syntax__translate($source) . ' }';
    };
    die "$name compile : $EVAL_ERROR" if not $compiled;
    $code{$name} = $compiled;
    return $compiled;
}

sub slurp {
    my ($path) = @ARG;
    CORE::open( my $fh, '<:raw', $path ) or return '';
    my $text = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> }
        // '';
    CORE::close($fh);
    return $text;
}

sub put_file {
    my ( $path, $text ) = @ARG;
    CORE::open( my $fh, '>:raw', $path ) or die "cannot write $path";
    print {$fh} $text;
    CORE::close($fh);
}

my $tmp  = tempdir( CLEANUP => 1 );
my $root = File::Spec->catdir( $tmp, 'data' );
my $log  = File::Spec->catdir( $tmp, 'programs.log' );
$ENV{'FAKE_LOG'} = $log;
my $fake_v4l2   = File::Spec->catfile( $tmp, 'v4l2-ctl' );
my $fake_ffmpeg = File::Spec->catfile( $tmp, 'ffmpeg' );

my $v4l2_source = <<'FAKE_V4L2';
use strict;
use warnings;
CORE::open( my $log, '>>', $ENV{'FAKE_LOG'} ) or die $!;
print {$log} join( ' ', @ARGV ), "\n";
CORE::close($log);
if ( grep { $_ eq '--list-devices' } @ARGV ) {
    exit 0 if ( $ENV{'FAKE_V4L2_MODE'} // '' ) eq 'no-camera';
    print "Table test camera [usb:0]\n\t/dev/video0\n\t/dev/video1\n";
    exit 0;
}
my $device = '';
for my $i ( 0 .. $#ARGV ) {
    $device = $ARGV[ $i + 1 ] // '' if $ARGV[$i] eq '--device';
}
if ( grep { $_ eq '--list-formats-ext' } @ARGV ) {
    if ( $device eq '/dev/video1' ) {
        print "ioctl: VIDIOC_ENUM_FMT\n Type: Metadata Capture\n";
        print " [0]: 'META' [metadata]\n  Size: Discrete 3264x2448\n";
    } else {
        print "ioctl: VIDIOC_ENUM_FMT\n Type: Video Capture\n";
        print " [0]: 'MJPG' [Motion-JPEG]\n";
        print "  Size: Discrete 640x480\n  Size: Discrete 3264x2448\n";
    }
    exit 0;
}
if ( grep { $_ eq '--get-ctrl' } @ARGV ) {
    print "auto_exposure: 3\nexposure_time_absolute: 166\n";
    print "white_balance_automatic: 1\nwhite_balance_temperature: 4500\n";
    exit 0;
}
exit 0;
FAKE_V4L2

my $ffmpeg_source = <<'FAKE_FFMPEG';
## the real one refuses a filter together with a stream copy ##
if ( grep( { $_ eq '-vf' } @ARGV ) and grep( { $_ eq 'copy' } @ARGV ) ) {
    print STDERR "Filtering and streamcopy cannot be used together\n";
    exit 234;
}
use strict;
use warnings;
CORE::open( my $log, '>>', $ENV{'FAKE_LOG'} ) or die $!;
print {$log} join( ' ', @ARGV ), "\n";
CORE::close($log);
my $mode = $ENV{'FAKE_FFMPEG_MODE'} // '';
if ( $mode eq 'busy' ) {
    print STDERR "/dev/video0: Device or resource busy\n";
    exit 1;
}
if ( $mode eq 'no-device' ) {
    print STDERR "/dev/video0: No such file or directory\n";
    exit 1;
}
if ( $mode eq 'hang' ) {
    sleep 60;
    exit 0;
}
my $path = $ARGV[-1];
CORE::open( my $fh, '>:raw', $path ) or die $!;
if ( $mode eq 'truncated' ) {
    print {$fh} "\xFF\xD8\x00";
} else {
    print {$fh} "\xFF\xD8\x00\x01\xFF\xD9\x00\x00\x00";    ## padded ##
}
CORE::close($fh);
exit 0;
FAKE_FFMPEG

put_file( $fake_v4l2,   "#!$EXECUTABLE_NAME\n$v4l2_source" );
put_file( $fake_ffmpeg, "#!$EXECUTABLE_NAME\n$ffmpeg_source" );
chmod 0755, $fake_v4l2, $fake_ffmpeg;
my $old_path = $ENV{'PATH'} // '';
$ENV{'PATH'}                          = $tmp;
$data{'table-cam'}{'cfg'}{'data-dir'} = $root;
$data{'table-cam'}{'cfg'}{'deadline'} = 21;

my @logs;
my @replies;
my @io_watchers;
my @timers;
my $idle_paused  = 0;
my $idle_resumed = 0;
my $clock        = 8_000_000_000;
my %loaded;

{

    package Fixture::Watcher;

    sub new {
        my ( $class, $kind, $args ) = @ARG;
        return bless { %{$args}, 'kind' => $kind, 'active' => 1 }, $class;
    }
    sub cancel { $_[0]->{'active'} = 0; return main::TRUE() }

    sub is_active {
        return $_[0]->{'active'} ? main::TRUE() : main::FALSE();
    }
    sub data { return $_[0]->{'data'} }

    package Fixture::Event;
    sub w { return $_[0]->{'w'} }
}

$code{'base.logs'} = sub {
    my $level = shift;
    my $fmt   = shift;
    push @logs, sprintf( $fmt, @ARG );
    return TRUE;
};
$code{'base.perlmod.loaded'} = sub { return $loaded{ $ARG[0] } // FALSE };
$code{'base.perlmod.load'}   = sub {
    my $module = shift // return FALSE;
    ( my $file = "$module.pm" ) =~ s|::|/|g;
    require $file;
    $loaded{$module} = TRUE;
    return TRUE;
};
$code{'base.fork'}    = sub { return CORE::fork() };
$code{'base.waitpid'} = sub {
    my ( $pid, $flags ) = @ARG;
    my $result = CORE::waitpid( $pid, $flags // 0 );
    $data{'base'}{'process'}{'exit_status'}{$result} = $CHILD_ERROR
        if $result > 0;
    return $result;
};
$code{'base.event.add_io'} = sub {
    my $watcher = Fixture::Watcher->new( 'io', $ARG[0] );
    push @io_watchers, $watcher;
    return $watcher;
};
$code{'base.event.add_timer'} = sub {
    my $timer = Fixture::Watcher->new( 'timer', $ARG[0] );
    push @timers, $timer;
    return $timer;
};
$code{'event.add_io'}       = $code{'base.event.add_io'};
$code{'event.add_timer'}    = $code{'base.event.add_timer'};
$code{'base.interval.next'} = sub {
    my $args = shift;
    return $data{'base'}{'interval'}{'cfg'}{'type'}{ $args->{'type'} }
        {'start'} // 0.05;
};
$code{'base.callback.cmd_reply'} = sub {
    push @replies, { 'id' => $ARG[0], %{ $ARG[1] } };
    return TRUE;
};
$code{'base.zenki.pause_ondemand_timeout'} = sub {
    $idle_paused++;
    return TRUE;
};
$code{'base.zenki.resume_ondemand_timeout'} = sub {
    $idle_resumed++;
    return TRUE;
};
$code{'file.zenka_dir.data_path'} = sub { return $root };
$code{'base.ntime'}               = sub { return ++$clock };
$code{'base.u2n_time'}            = sub {
    my ( $unix, $precision ) = @ARG;
    return sprintf '%.*f', $precision // 0, ( $unix - 1023228000 ) * 4200;
};
$code{'base.n2u_time'} = sub {
    my ( $ntime, $precision ) = @ARG;
    return sprintf '%.*f', $precision // 0, $ntime / 4200 + 1023228000;
};
$code{'viewer.attach'} = sub {
    my ( $name, $route ) = @ARG;
    my $id = 'fixture';
    $data{'viewer'}{'sessions'}{$id} = {
        'name'  => $name,
        'route' => $route,
        'items' => []
    };
    return { 'mode' => 'true', 'data' => $id };
};
$code{'viewer.window.open'} = sub {
    $data{'viewer'}{'sessions'}{ $ARG[0] }{'window-wanted'} = TRUE;
    return { 'mode' => 'true', 'data' => $ARG[0] };
};
$code{'viewer.session.set-items'} = sub {
    my ( $id, $items ) = @ARG;
    $data{'viewer'}{'sessions'}{$id}{'items'} = $items;
    return { 'mode' => 'true', 'data' => $items };
};
$code{'viewer.session.show'} = sub {
    my ( $id, $index ) = @ARG;
    $data{'viewer'}{'sessions'}{$id}{'current'} = $index;
    return {
        'mode' => 'true',
        'data' => {
            'index' => $index,
            'item'  => $data{'viewer'}{'sessions'}{$id}{'items'}[$index]
        }
    };
};
$data{'viewer'}{'child'}{'pid'} = 4242;    ## a window process is there ##
$code{'viewer.window.ensure'}   = sub { return TRUE };
$code{'viewer.detach'}          = sub { return TRUE };

my @module_paths
    = sort glob File::Spec->catfile( $main::root_path, 'src', 'table-cam.*' );
for my $path (@module_paths) {
    my ($name) = $path =~ m|([^/]+)$|;
    compile_module($name);
}
$code{'table-cam.init_code'}->();

sub pump_events {
    my $activity = FALSE;
    for my $watcher (@io_watchers) {
        next if not $watcher->is_active;
        my $selector = IO::Select->new( $watcher->{'fd'} );
        next if not $selector->can_read(0.01);
        my $handler = $watcher->{'handler'};
        $code{$handler}->( bless { 'w' => $watcher }, 'Fixture::Event' );
        $activity = TRUE;
    }
    return $activity;
}

sub wait_reply {
    my ($reply_id) = @ARG;
    foreach my $round ( 0 .. 499 ) {
        return $replies[-1]
            if grep { $_->{'id'} == $reply_id } @replies;
        sleep(0.01) if not pump_events();
    }
    die "reply $reply_id did not arrive";
}

sub wait_capture {
    foreach my $round ( 0 .. 499 ) {
        return TRUE
            if ( $data{'table-cam'}{'snap'}{'current'}{'phase'} // '' ) eq
            'capture';
        sleep(0.01) if not pump_events();
    }
    die 'capture did not start';
}

sub start_command {
    my ( $name, $args ) = @ARG;
    my $reply_id = 1 + scalar @replies;
    $reply_id++ while grep { $_->{'id'} == $reply_id } @replies;
    local $call = { 'args' => $args // '', 'reply_id' => $reply_id };
    my $direct = $code{$name}->();
    return ( $direct, $reply_id );
}

sub invoke {
    my ( $name,   $args )     = @ARG;
    my ( $direct, $reply_id ) = start_command( $name, $args );
    return $direct if ( $direct->{'mode'} // '' ) ne 'deferred';
    return wait_reply($reply_id);
}

my $reply = invoke( 'table-cam.cmd.list', '' );
check(
    'picture camera listed with largest size',
    $reply->{'mode'} eq 'size'
        && $reply->{'data'} =~ m|/dev/video0.*3264x2448|
);
check( 'metadata node skipped', $reply->{'data'} !~ m|/dev/video1| );

$ENV{'FAKE_V4L2_MODE'} = 'no-camera';
$reply = invoke( 'table-cam.cmd.list', '' );
check(
    'no camera has one clear reply',
    $reply->{'mode'} eq 'false'
        && $reply->{'data'} eq 'no camera with a picture format is available'
);
delete $ENV{'FAKE_V4L2_MODE'};

$reply = invoke( 'table-cam.cmd.series', '../x' );
check( 'series traversal refused', $reply->{'mode'} eq 'false' );
$reply = invoke( 'table-cam.cmd.series', 'repair' );
check( 'named series selected',
    $reply->{'mode'} eq 'true' && $reply->{'data'} =~ m|repair| );

my $unicode = 'Schraube lösen 🔧';
$reply = invoke( 'table-cam.cmd.snap', $unicode );
check(
    'utf-8 snapshot text and deferred result preserved',
    $reply->{'mode'} eq 'size'
        && $reply->{'data'} =~ m|number : 000001|
        && $reply->{'data'} =~ m|\Q$unicode\E|
);
my $first = File::Spec->catfile( $root, 'repair', '000001.jpg' );
check( 'copied jpeg with padding accepted', -s $first == 9 );
$reply = invoke( 'table-cam.cmd.steps', 'repair' );
check(
    'steps include local time and utf-8 text',
    $reply->{'data'} =~ m|\Q$unicode\E|
        && $reply->{'data'} =~ m|\d{4}-\d{2}-\d{2}|
);
$reply = invoke( 'table-cam.cmd.show', 'last' );
check(
    'show uses generic viewer and replies with path',
    $reply->{'mode'} eq 'size'
        && $reply->{'data'} =~ m|\Q$first\E|
        && $data{'viewer'}{'sessions'}{'fixture'}{'current'} == 0
);

{
    ## ensure answers TRUE while it waits for a display : no false success ##
    local $data{'viewer'}{'child'}{'pid'};
    local $ENV{'DISPLAY'} = ':77';
    $reply = invoke( 'table-cam.cmd.show', 'last' );
    check(
        'show without a window process says so',
        $reply->{'mode'} eq 'size'
            && $reply->{'data'} =~ m|^viewer unavailable : .*:77 not reach|
    );
}
check( 'sized replies end with a line break', $reply->{'data'} =~ m|\n\z| );

unlink $first or die "cannot remove first picture";
$reply = invoke( 'table-cam.cmd.snap', 'second' );
check(
    'number not reused after picture deletion',
    $reply->{'data'} =~ m|number : 000002|
);
my $second = File::Spec->catfile( $root, 'repair', '000002.jpg' );

my $index = File::Spec->catfile( $root, 'repair', 'steps.cfg' );
CORE::open( my $damage_fh, '>>:raw', $index ) or die $!;
print {$damage_fh} "damaged index line\n";
CORE::close($damage_fh);
delete $data{'table-cam'}{'steps'}{'cache'}{'repair'};
$reply = invoke( 'table-cam.cmd.steps', 'repair' );
check(
    'damaged index line skipped and picture stays usable',
    $reply->{'mode'} eq 'size'
        && $reply->{'data'} =~ m|000002|
        && grep( {m|damaged index line skipped|} @logs )
);

my $mode = ( stat($root) )[2] & 07777;
check( 'data directory mode is 0750', $mode == 0750 );
$mode = ( stat( File::Spec->catdir( $root, 'repair' ) ) )[2] & 07777;
check( 'series directory mode is 0750', $mode == 0750 );
check( 'picture mode is 0640', ( ( stat($second) )[2] & 07777 ) == 0640 );
check( 'index mode is 0640',   ( ( stat($index) )[2] & 07777 ) == 0640 );
check(
    'state mode is 0640',
    ( ( stat( File::Spec->catfile( $root, 'state.cfg' ) ) )[2] & 07777 )
        == 0640
);

invoke( 'table-cam.cmd.series', 'busy' );
$ENV{'FAKE_FFMPEG_MODE'} = 'busy';
$reply = invoke( 'table-cam.cmd.snap', 'busy' );
check( 'busy camera refused clearly',
    $reply->{'mode'} eq 'false' && $reply->{'data'} eq 'camera is busy' );
delete $ENV{'FAKE_FFMPEG_MODE'};

invoke( 'table-cam.cmd.series', 'truncated' );
$ENV{'FAKE_FFMPEG_MODE'} = 'truncated';
$reply = invoke( 'table-cam.cmd.snap', 'short' );
check(
    'truncated jpeg refused',
    $reply->{'mode'} eq 'false'
        && $reply->{'data'} =~ m|not a complete jpeg|
        && !-e File::Spec->catfile( $root, 'truncated', '000001.jpg' )
);
delete $ENV{'FAKE_FFMPEG_MODE'};

invoke( 'table-cam.cmd.series', 'missing-device' );
$ENV{'FAKE_FFMPEG_MODE'} = 'no-device';
$reply = invoke( 'table-cam.cmd.snap', '' );
check(
    'missing device refused clearly',
    $reply->{'mode'} eq 'false'
        && $reply->{'data'} eq 'camera device is not available'
);
delete $ENV{'FAKE_FFMPEG_MODE'};

invoke( 'table-cam.cmd.series', 'missing-program' );
$data{'table-cam'}{'cfg'}{'device'} = '/dev/video0';
$ENV{'PATH'}                        = File::Spec->catdir( $tmp, 'empty' );
$reply                              = invoke( 'table-cam.cmd.snap', '' );
check(
    'missing program refused clearly',
    $reply->{'mode'} eq 'false'
        && $reply->{'data'} eq 'ffmpeg is not installed'
);
$ENV{'PATH'} = $tmp;
delete $data{'table-cam'}{'cfg'}{'device'};

invoke( 'table-cam.cmd.series', 'locked' );
$reply = invoke( 'table-cam.cmd.lock', '' );
check(
    'settled lock values stored',
    $reply->{'mode'} eq 'size'
        && $reply->{'data'} =~ m|166|
        && $reply->{'data'} =~ m|4500|
);
$reply = invoke( 'table-cam.cmd.lock', '320' );
check(
    'a given exposure wins over the reported one',
    $reply->{'mode'} eq 'size' && $reply->{'data'} =~ m|: 320|
);
$reply = invoke( 'table-cam.cmd.lock', '9999' );
check( 'exposure out of range refused', $reply->{'mode'} eq 'false' );
$reply = invoke( 'table-cam.cmd.lock', '' );
put_file( $log, '' );
$reply = invoke( 'table-cam.cmd.snap', 'locked picture' );
my $program_log = slurp($log);
check(
    'lock values applied before snapshot',
    $reply->{'mode'} eq 'size'
        && $program_log
        =~ m|--set-ctrl auto_exposure=1,exposure_time_absolute=166,white_balance_automatic=0,white_balance_temperature=4500|
        && $program_log =~ m|--set-ctrl[^\n]+\n[^\n]*-f v4l2|
);
$reply = invoke( 'table-cam.cmd.unlock', '' );
check(
    "unlock restores automatic controls [ $reply->{'data'} ]",
    $reply->{'mode'} eq 'true'
        && slurp($log) =~ m|auto_exposure=3,white_balance_automatic=1|
);
check(
    'unlock clears the stored series lock',
    !defined $data{'table-cam'}{'state'}{'data'}{'series'}{'locked'}{'lock'}
);

invoke( 'table-cam.cmd.series', 'deadline' );
$ENV{'FAKE_FFMPEG_MODE'} = 'hang';
my ( $pending, $pending_id ) = start_command( 'table-cam.cmd.snap', 'slow' );
check( 'long snapshot is deferred', $pending->{'mode'} eq 'deferred' );
$reply = invoke( 'table-cam.cmd.snap', 'second' );
check(
    'second snapshot refused while one runs',
    $reply->{'mode'} eq 'false'
        && $reply->{'data'} eq 'a snapshot is already running'
);
wait_capture();
my ($deadline) = grep {
           $_->is_active
        && $_->{'handler'} eq 'table-cam.handler.deadline'
        && $data{'table-cam'}{'processes'}{ $_->{'data'} }{'data'}{'phase'}
        eq 'capture'
} @timers;
check( 'capture deadline armed', defined $deadline );
if ( defined $deadline ) {
    $code{'table-cam.handler.deadline'}
        ->( bless { 'w' => $deadline }, 'Fixture::Event' );
}
$reply = wait_reply($pending_id);
check(
    'deadline kills child and replies false',
    $reply->{'mode'} eq 'false'
        && $reply->{'data'} =~ m|exceeded the camera operation deadline|
        && !defined $data{'table-cam'}{'snap'}{'current'}
);
check( 'snapshot idle hold always released', $idle_paused == $idle_resumed );
delete $ENV{'FAKE_FFMPEG_MODE'};

invoke( 'table-cam.cmd.series', 'repair' );
delete $data{'table-cam'}{'state'}{'data'};
delete $data{'table-cam'}{'steps'}{'cache'};
$reply = invoke( 'table-cam.cmd.series', '' );
check(
    'current series survives a reload',
    $reply->{'data'} =~ m|^current : repair$|m
        && $reply->{'data'} =~ m|repair : 1|
);

delete $data{'table-cam'}{'state'}{'data'}{'current'};
$code{'table-cam.state'}->('save');
$reply = invoke( 'table-cam.cmd.snap', 'loose part' );
check( 'snapshot without a series uses unsorted',
    $reply->{'mode'} eq 'size' && $reply->{'data'} =~ m|series : unsorted| );
$reply = invoke( 'table-cam.cmd.snap', 'x' x 201 );
check( 'snapshot text length enforced', $reply->{'mode'} eq 'false' );

printf "\n: %d checks passed, %d failed\n", $checks - $failed, $failed;
exit( $failed ? 1 : 0 );

#,,..,.,,,,..,,.,,,.,,..,,,..,..,,.,.,.,,,..,,..,,...,...,.,.,..,,,..,,..,,..,
#CCQRDCO2BM6EQUPNAMSOMO7GH3YBSDSBFKMBO6FRJJ33PEFGS6BNQ24MOVXPUQPNHJPE6X5JWVK7S
#\\\|ZZFXESPSP5XMQUNXVUSZZRIQXKYCRBF2VWSI7GUGQQOP7VYNVNI \ / AMOS7 \ YOURUM ::
#\[7]YUY4PTMC7Z5YRH2NE267V7LGC56CYZDT4JLONDEKY66CXRJ57IDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
