#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

use Cwd        qw| abs_path |;
use File::Copy qw| copy |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use IO::Select;
use IO::Socket::IP;
use IO::Socket::UNIX;
use IPC::Open3;
use JSON::XS;
use Crypt::Misc;
use POSIX       ();
use Symbol      qw| gensym |;
use Time::HiRes qw| time sleep |;

use constant TRUE  => 5;
use constant FALSE => 0;
use Carp ();
$SIG{'__DIE__'} = sub { Carp::confess(@ARG) }
    if $ENV{'DEBUG_MEDIA_STEP_2'};

my $root = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );
our %code;
our %data;
our $call;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub translate_code {
    my $source = shift;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>(?=\s*->)|"\$code{$1}"|eg;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>|"\$code{$1}->()"|eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $source =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $source;
}

my $load_count = 0;

sub load_module {
    my $name = shift;
    $load_count++;
    say "# module $load_count $name" if $ENV{'DEBUG_MEDIA_STEP_2'};
    my $path = File::Spec->catfile( $root, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $source = <$fh>;
    close $fh;
    $source =~ s{\n#[^\n]*\z}{\n} while $source =~ m{\n#[,\[\\|:][^\n]*\z};
    my @segments = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $source, -1;

    for ( my $index = 0; $index < @segments; $index += 2 ) {
        $segments[$index] = translate_code( $segments[$index] );
    }
    my $sub = eval "sub { ${\(join '', @segments)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

$code{'base.log'}                    = sub {TRUE};
$code{'base.logs'}                   = sub {TRUE};
$code{'base.zenki.report_child_pid'} = sub {TRUE};
$code{'base.cfg_bool'}               = sub { return $_[0] ? TRUE : FALSE };
$code{'base.buffer.add_line'}        = sub {TRUE};
$code{'base.gen_id'}                 = sub {
    my $pending = shift;
    my $id      = 0;
    $id++ while exists $pending->{$id};
    return $id;
};
load_module('base.u2n_time');
load_module('base.round_truncate');
$code{'protocol-7.command.send.local'} = sub {TRUE};

load_module($ARG)
    for qw| media.classify media.valid_url media.validate_result media.resolve
    media.quality.format media.ytdl.result format.json.decode
    plugin.media.youtube.classify plugin.media.generic.classify |;
load_module($ARG) for qw| base.base32.encode base.base32.decode
    media.native_id_decode media.native_id |;
$code{'base32.encode'} = $code{'base.base32.encode'};
$code{'base32.decode'} = $code{'base.base32.decode'};

my %videos = (
    'https://www.youtube.com/watch?'
        . 'v=dQw4w9WgXcQ&list=PL123&utm=x' => 'youtube',
    'https://m.youtube.com/shorts/dQw4w9WgXcQ?feature=share' => 'youtube',
    'https://music.youtube.com/watch?list=PL1&v=dQw4w9WgXcQ' => 'youtube',
    'https://youtu.be/dQw4w9WgXcQ?t=13'                      => 'youtube'
);
foreach my $page ( sort keys %videos ) {
    my $media = $code{'media.classify'}->($page);
    ok( defined $media
            && $media->{'kind'} eq 'video'
            && $media->{'id'} eq 'LFSFC5ZUO44VOZ2YMNIQ'
            && $media->{'url'} eq 'https://www.youtube.c'
            . 'om/watch?v=dQw4w9WgXcQ',
        "classify : canonical video $page"
    );
}
foreach my $page (
    'https://www.youtube.com/@example/videos',
    'https://www.youtube.com/@example?feature=shared',
    'https://www.youtube.com/channel/UC1234567890',
    'https://www.youtube.com/c/example',
    'https://www.youtube.com/user/example',
    'https://www.youtube.com/playlist?list=PL123&utm=x'
) {
    my $media = $code{'media.classify'}->($page);
    ok( defined $media && $media->{'kind'} eq 'list',
        "classify : youtube list $page" );
}
foreach my $page (
    'https://youtube.com.evil.net/watch?v=dQw4w9WgXcQ',
    'https://evil.net/?u=youtube.com',
    'https://www.youtube.com/watch?v=dQw4w9WgXcQ.evil',
    'https://www.youtube.com/about',
    'https://soundcloud.com.evil.net/artist/track',
    'https://vimeo.com/video.mp4',
    'https://example.com/video'
) {
    ok( !defined $code{'media.classify'}->($page),
        "classify : rejected $page" );
}
my $generic
    = $code{'media.classify'}->( 'https://soundclou' . 'd.com/artist/track' );
ok( $generic->{'site'} eq 'generic' && $generic->{'kind'} eq 'audio',
    'classify : configured generic host' );
ok( $code{'media.classify'}->( 'https://mixcloud.c' . 'om/artist/sets/mix' )
        ->{'kind'} eq 'list',
    'classify : generic collection'
);

ok( $code{'media.classify'}->('https://artist.bandcamp.com/track/one')
        ->{'site'} eq 'generic',
    'classify : an artist address below a configured host'
);
ok( $code{'media.classify'}->('https://www.youtube.com/@example/streams')
        ->{'url'} eq 'https://www.youtube.com/@example/streams',
    'classify : the chosen channel tab is kept'
);

%data = (
    'media' => { 'cfg'     => { 'max_height'     => 1080 } },
    'mpv'   => { 'current' => { 'display-height' => 2160 } }
);
my $format = $code{'media.quality.format'}->( 'auto', 'youtube' );
ok( $format        =~ m{height<=1080}
        && $format =~ m{avc1.*vp9}
        && $format =~ m{/best$}
        && $format !~ m{^\w+.*av01.*avc1},
    'quality : auto caps screen height and prefers h264 then vp9'
);
$data{'mpv'}{'current'}{'display-height'} = 720;
ok( $code{'media.quality.format'}->( 'auto', 'youtube' ) =~ m{height<=720},
    'quality : auto follows the display height' );
ok( $code{'media.quality.format'}->( 'audio', 'generic' ) eq 'bestaudio/best'
        && $code{'media.quality.format'}->( '1440', 'youtube' )
        =~ m{height<=1080},
    'quality : audio and numeric wishes'
);
ok( !defined $code{'media.quality.format'}->( '999', 'youtube' ),
    'quality : unsupported wish is rejected' );

package FakeIO;
my @all;

sub new {
    my $self = bless { %{ $_[1] }, 'active' => 1 }, $_[0];
    push @all, $self;
    return $self;
}
sub w         { $_[0] }
sub data      { $_[0]{'data'} }
sub fd        { $_[0]{'fd'} }
sub cancel    { $_[0]{'active'} = 0 }
sub is_active { $_[0]{'active'} }

sub active {
    @all = grep { $_->{'active'} } @all;
    return @all;
}

package FakeIO::Timer;
sub w      { $_[0] }
sub data   { $_[0]{'data'} }
sub cancel { $_[0]{'active'} = 0 }

package main;
my @timers;
$code{'event.add_io'}    = sub { FakeIO->new(shift) };
$code{'event.add_timer'} = sub {
    my $timer = bless { %{ +shift }, 'active' => 1 }, 'FakeIO::Timer';
    push @timers, $timer;
    return $timer;
};

sub pump {
    my ( $until, $maximum ) = @ARG;
    my $end = time + ( $maximum // 8 );
    while ( time < $end ) {
        return TRUE if $until->();
        my @watchers = FakeIO::active();
        last if not @watchers;
        my $read = IO::Select->new;
        $read->add( $_->{'fd'} ) foreach @watchers;
        my ($ready) = IO::Select->select( $read, undef, undef, 0.1 );
        foreach my $watcher (@watchers) {
            next if not $watcher->is_active;
            my $hit = grep { $_ == $watcher->{'fd'} } @{$ready};
            $code{ $watcher->{'handler'} }->($watcher) if $hit;
        }
    }
    return $until->();
}

opendir my $src_dir, "$root/src" or die $OS_ERROR;
my @child_modules
    = grep {m{^(?:stream_child\.|base\.interval\.)}} readdir $src_dir;
closedir $src_dir;
load_module($ARG) foreach @child_modules;
load_module($ARG)
    for qw| media.ytdl.resolve media.ytdl.handler.line media.ytdl.handler.note
    media.ytdl.handler.timeout media.ytdl.handler.gone |;
$code{'base.assert.harmony'} = sub {TRUE};

my $tmp  = tempdir( 'p7-media-step-2-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
my $fake = "$tmp/fake-yt-dlp.pl";    ## mpv needs it executable ##
copy( "$root/data/test-fixtures/media/fake-yt-dlp.pl", $fake )
    or die "cannot copy the yt-dlp stand-in : $OS_ERROR";
chmod 0755, $fake;
my $fixture = "$root/data/test-fixtures/media/youtube-list.jsonl";
$data{'media'}{'cfg'}{'ytdlp_path'}      = $EXECUTABLE_NAME;
$data{'media'}{'cfg'}{'max_reply_bytes'} = 1048576;

foreach my $type (qw| media-ytdl-stop media-ytdl-reap media-ytdl-timeout |) {
    $data{'base'}{'interval'}{'cfg'}{'type'}{$type} = {
        'start'  => $type eq 'media-ytdl-timeout' ? 21 : 0.13,
        'factor' => 1,
        'cap'    => $type eq 'media-ytdl-timeout' ? 21 : 1
    };
}
$ENV{'P7_YTDLP_FIXTURE'} = $fixture;
$ENV{'HTTPS_PROXY'}      = 'http://hostile.invalid:8080';

sub run_list {
    my $mode = shift;
    my $reply;
    my $classification = {
        'site' => 'youtube',
        'kind' => 'list',
        'url'  => "https://example.test/$mode"
    };
    my @command = ( $EXECUTABLE_NAME, $fake );
    local $data{'media'}{'cfg'}{'ytdlp_path'} = shift @command;
    $code{'media.ytdl.resolve'}->(
        'https://example.test/' . $mode,
        $classification, sub { $reply = shift }
    );
    my $pending = ( values %{ $data{'media'}{'ytdl'}{'pending'} } )[0];
    if ( $mode eq 'slow' ) {
        my ($timer) = grep {
                   $_->{'active'}
                && $_->{'handler'} eq 'media.ytdl.handler.timeout'
                && $_->{'data'}{'req_id'} eq
                $pending->{'handle'}{'data'}{'req_id'}
        } @timers;
        $code{'media.ytdl.handler.timeout'}->($timer);
    }
    pump( sub { defined $reply }, 6 );
    say '# list debug '
        . $mode . ' : '
        . ( $pending->{'failed'} // 'no failure' ) . ' [ '
        . ( $pending->{'handle'}{'reason'} // 'running' ) . ' ]'
        if $ENV{'DEBUG_MEDIA_STEP_2'};
    return ( $reply, $pending );
}

my $old_start = $code{'stream_child.start'};
$code{'stream_child.start'} = sub {
    my $args = shift;
    splice @{ $args->{'cmd'} }, 1, 0, $fake;
    return $old_start->($args);
};
my ( $list, $request ) = run_list('sample');
my $child = $request->{'handle'};
ok( ref $list eq 'ARRAY'
        && @{$list} == 2
        && $list->[0]{'id'} eq 'LFSFC5ZUO44VOZ2YMNIQ'
        && $list->[0]{'published'} == ( 1767225600 - 1023228000 ) * 4200
        && $list->[0]{'live'} eq 'none'
        && $list->[1]{'live'} eq 'announced',
    'list : saved flat entries receive stable metadata'
);
say '# child command : ' . join( ' ', @{ $child->{'cmd'} } )
    if $ENV{'DEBUG_MEDIA_STEP_2'};
ok( defined $child
        && grep( $_ eq '--ignore-config', @{ $child->{'cmd'} } )
        && grep( $_ eq '--flat-playlist', @{ $child->{'cmd'} } )
        && grep( $_ eq '--playlist-end',  @{ $child->{'cmd'} } )
        && $child->{'cmd'}->[-2] eq '--',
    'list : one flat bounded child uses list arguments and address separator'
);
ok( waitpid( $child->{'pid'}, 0 ) == -1, 'list : child is reaped' );
my ($many) = run_list('many');
ok( ref $many eq 'ARRAY' && @{$many} == 20,
    'list : of a longer list, the first 20 entries count' );
my ($mixed) = run_list('mixed');
ok( ref $mixed eq 'ARRAY' && @{$mixed} == 1 && $mixed->[0]{'live'} eq 'now',
    'list : a bad entry and the exit code do not cost the good one'
);
ok( !keys %{ $data{'media'}{'ytdl'}{'pending'} }, 'list : nothing pending' );
{
    local $code{'stream_child.start'} = sub { return { 'error' => 'test' } };
    my ( $none, $left ) = run_list('sample');
    ok( ( $none->{'error'} =~ m{could not be started} and !defined $left ),
        'list : a failed start leaves nothing behind' );
}
my ($broken) = run_list('broken');
ok( defined $broken->{'error'},
    'list : malformed yt-dlp output fails clearly' );
my ($huge) = run_list('huge');
ok( $huge->{'error'} =~ m{size limit}, 'list : oversized output is stopped' );
my ($slow) = run_list('slow');
ok( $slow->{'error'} =~ m{timed out},
    'list : hard timeout stops a slow child'
);

my $mpv;
foreach my $dir ( split m{:}, $ENV{'PATH'} // '' ) {
    my $candidate = File::Spec->catfile( $dir, 'mpv' );
    if ( -x $candidate ) {
        $mpv = $candidate;
        last;
    }
}
if ( not defined $mpv ) {
    say 'SKIP - real mpv playback checks [ mpv is not installed ]';
    say "media step 2 : $pass passed, $fail failed";
    exit( $fail ? 1 : 0 );
}

my $samples = "\0" x 3200;
my $wav
    = 'RIFF'
    . pack( 'V', 36 + length $samples )
    . 'WAVEfmt '
    . pack( 'VvvVVvv', 16, 1, 1, 8000, 16000, 2, 16 ) . 'data'
    . pack( 'V', length $samples )
    . $samples;
my $http = IO::Socket::IP->new(
    LocalAddr => '127.0.0.1',
    LocalPort => 0,
    Listen    => 5,
    ReuseAddr => 1
) or die "cannot listen on loopback : $OS_ERROR";
my $port       = $http->sockport;
my $server_pid = fork;
die "cannot fork http server : $OS_ERROR" if not defined $server_pid;
if ( $server_pid == 0 ) {
    while ( my $client = $http->accept ) {
        sysread( $client, my $request, 8192 );
        if ( $request =~ m{^GET\s+/missing\.wav} ) {
            print {$client} "HTTP/1.1 404 Not Found\r\nContent-Length: "
                . "0\r\nConnection: close\r\n\r\n";
            close $client;
            next;
        }
        print {$client} "HTTP/1.1 200 OK\r\nContent-Type: audio/wav\r\n"
            . 'Content-Length: '
            . length($wav)
            . "\r\nConnection: close\r\n\r\n"
            . $wav;
        close $client;
    }
    exit 0;
}
close $http;

my $socket_path = "$tmp/mpv.sock";
my $log_path    = "$tmp/ytdlp-args";
$ENV{'P7_YTDLP_LOG'}         = $log_path;
$ENV{'P7_YTDLP_STREAM'}      = "http://127.0.0.1:$port/stream.wav";
$ENV{'P7_YTDLP_FAIL_STREAM'} = "http://127.0.0.1:$port/missing.wav";
my $script = "$root/cfg/zenki/mpv/lua/p7-media.lua";
my $stderr = gensym;
my ( $reader, $writer );
my $mpv_pid = open3(
    $writer,
    $reader,
    $stderr,
    $mpv,
    '--no-config',
    '--idle=yes',
    '--vo=null',
    '--ao=null',
    '--pause=no',
    "--script=$script",
    "--script-opts=ytdl_hook-ytdl_path=$fake",
    "--input-ipc-server=$socket_path"
);
close $writer;
my $ipc;
my $deadline = time + 8;

while ( time < $deadline ) {
    $ipc = IO::Socket::UNIX->new( Peer => $socket_path );
    last if defined $ipc;
    sleep 0.05;
}
die 'mpv ipc socket did not open' if not defined $ipc;
$ipc->blocking(0);
my $select     = IO::Select->new($ipc);
my $buffer     = '';
my $request_id = 0;

sub mpv_command {
    my $id = ++$request_id;
    say {$ipc} encode_json( { 'command' => \@ARG, 'request_id' => $id } );
    return $id;
}

sub next_mpv_event {
    my $timeout = shift // 5;
    my $until   = time + $timeout;
    while ( time < $until ) {
        while ( $buffer =~ s{^([^\n]+)\n}{} ) {
            my $event = decode_json($1);
            return $event if exists $event->{'event'};
        }
        next if not $select->can_read( $until - time );
        my $bytes = sysread( $ipc, my $chunk, 65536 );
        return if not defined $bytes or $bytes == 0;
        $buffer .= $chunk;
    }
    return;
}

my $ready = 0;
$deadline = time + 5;
while ( time < $deadline and not $ready ) {
    mpv_command(qw| script-message-to p7_media p7-media-ping |);
    my $event = next_mpv_event(0.2);
    $ready = 1
        if defined $event
        && $event->{'event'} eq 'client-message'
        && $event->{'args'}[0] eq 'p7-media-ready';
}
die 'p7_media script did not become ready' if not $ready;

mpv_command( 'loadfile', 'https://www.youtube.c' . 'om/watch?v=aaaaaaaaaaa',
    'replace' );
mpv_command( 'loadfile', 'https://www.youtube.c' . 'om/watch?v=bbbbbbbbbbb',
    'append' );
my @loads;
my $ended = 0;
$deadline = time + 15;
while ( time < $deadline and $ended < 2 ) {
    my $event = next_mpv_event( $deadline - time ) // last;
    if (   $event->{'event'} eq 'client-message'
        && $event->{'args'}[0] eq 'p7-media-resolve' ) {
        my ( $id, $page ) = @{ $event->{'args'} }[ 1, 2 ];
        push @loads, $page;
        mpv_command(
            'script-message-to', 'p7_media',
            'p7-media-reply',    $id,
            'ytdl',              $page,
            'Fake title',        'bestaudio/best',
            'proxy='
        );
    } elsif ( $event->{'event'} eq 'end-file' ) {
        $ended++;
        say '# end-file : ' . encode_json($event)
            if $ENV{'DEBUG_MEDIA_STEP_2'};
    }
}
say '# live loads : ' . join( ' ', @loads ) . " [ ended $ended ]"
    if $ENV{'DEBUG_MEDIA_STEP_2'};
ok( $ended == 2 && @loads == 2,
    'live : failed ytdl entry advances to the following entry' );
mpv_command('quit');
waitpid( $mpv_pid, 0 );
if ( $ENV{'DEBUG_MEDIA_STEP_2'} ) {
    local $INPUT_RECORD_SEPARATOR = undef;
    say '# mpv stderr : ' . ( <$stderr> // '' );
    say '# mpv stdout : ' . ( <$reader> // '' );
}
kill 'TERM', $server_pid;
waitpid( $server_pid, 0 );
my $ytdlp_log = '';
if ( open my $fh, '<', $log_path ) {
    local $INPUT_RECORD_SEPARATOR = undef;
    $ytdlp_log = <$fh>;
    close $fh;
}
say "# yt-dlp log\n$ytdlp_log" if $ENV{'DEBUG_MEDIA_STEP_2'};
ok( $ytdlp_log =~ m{--format\tbestaudio/best} && $ytdlp_log =~ m{--proxy\t},
    'live : fake yt-dlp receives selected format and empty proxy'
);
ok( $ytdlp_log =~ m{HTTPS_PROXY=http://hostile\.invalid:8080}
        && $ytdlp_log =~ m{--proxy\t},
    'live : explicit empty proxy overrides the inherited environment'
);

say "media step 2 : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,..,,,,.,.,,,.,,,,..,.,.,.,,,.,.,.,,,,..,..,,...,...,..,,,.,,,..,.,,,.,,,
#N3TYE4BIV56XJ6VT73A5PYI4QYWP6JX36KRVFF5P7W3NGCFPS64BZL4NPYDCPTQTSLETFGP4HCITY
#\\\|Q47VGDU7TLT53KAYQR2IBVVJHXLGLUI27PRFCXPNB3RFDFFFZFM \ / AMOS7 \ YOURUM ::
#\[7]E7XHO7G7ISNA62SK64YESYFU5JGXBKG7AJB4PW2OIOTS2M3MSKDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
