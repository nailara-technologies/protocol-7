#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use IO::Select;
use IO::Socket::IP;
use IO::Socket::UNIX;
use IPC::Open3;
use JSON::XS;
use Symbol      qw| gensym |;
use Time::HiRes qw| time sleep |;

my $mpv;
foreach my $dir ( split m{:}, $ENV{'PATH'} // '' ) {
    my $candidate = File::Spec->catfile( $dir, 'mpv' );
    if ( -x $candidate ) {
        $mpv = $candidate;
        last;
    }
}
if ( not defined $mpv ) {
    say 'SKIP - mpv is not installed';
    exit 0;
}

my $root = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );
my $script
    = File::Spec->catfile( $root, qw| cfg zenki mpv lua p7-media.lua | );
my $tmp         = tempdir( 'p7-media-mpv-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
my $socket_path = File::Spec->catfile( $tmp, 'mpv.sock' );
my $access_log  = File::Spec->catfile( $tmp, 'http-access' );
my $local_wav   = File::Spec->catfile( $tmp, 'local.wav' );

my $samples = "\0" x 3200;
my $wav
    = 'RIFF'
    . pack( 'V', 36 + length $samples )
    . 'WAVEfmt '
    . pack( 'VvvVVvv', 16, 1, 1, 8000, 16000, 2, 16 ) . 'data'
    . pack( 'V', length $samples )
    . $samples;
open my $wav_fh, '>:raw', $local_wav
    or die "cannot write local wav : $OS_ERROR";
print {$wav_fh} $wav;
close $wav_fh;

my $http = IO::Socket::IP->new(
    LocalAddr => '127.0.0.1',
    LocalPort => 0,
    Listen    => 5,
    ReuseAddr => 1,
) or die "cannot listen on loopback : $OS_ERROR";
my $port       = $http->sockport;
my $server_pid = fork;
die "cannot fork http server : $OS_ERROR" if not defined $server_pid;

if ( $server_pid == 0 ) {
    $EVAL_ERROR = undef;
    while ( my $client = $http->accept ) {
        my $request = '';
        sysread( $client, $request, 8192 );
        my ($path) = $request =~ m{^GET\s+(\S+)};
        if ( open my $log, '>>', $access_log ) {
            say {$log} $path // '';
            close $log;
        }
        print {$client} "HTTP/1.1 200 OK\r\nContent-Type: audio/wav\r\n"
            . 'Content-Length: '
            . length($wav)
            . "\r\nConnection: close\r\n\r\n";
        print {$client} $wav;
        close $client;
    }
    exit 0;
}
close $http;

my ( $reader, $writer );
my $stderr  = gensym;
my $mpv_pid = open3(
    $writer,       $reader,
    $stderr,       $mpv,
    '--no-config', '--idle=yes',
    '--vo=null',   '--ao=null',
    '--pause=no',  "--script=$script",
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
die "mpv ipc socket did not open" if not defined $ipc;
$ipc->blocking(0);
my $select     = IO::Select->new($ipc);
my $request_id = 0;
my $buffer     = '';
my %replies;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub command {
    my @args = @ARG;
    my $id   = ++$request_id;
    say {$ipc} encode_json( { 'command' => \@args, 'request_id' => $id } );
    return $id;
}

sub media_reply {
    my ( $id, $status, $url, $title ) = @ARG;
    my @command = qw| script-message-to p7_media p7-media-reply |;
    push @command, $id,  $status;
    push @command, $url, $title // '' if $status eq 'ok';
    command(@command);
}

sub take_buffered_event {
    return if $buffer !~ s{^([^\n]+)\n}{};
    my $event = decode_json($1);
    say '# event ' . encode_json($event)
        if $ENV{'DEBUG_MEDIA_MPV'} and exists $event->{'event'};
    $replies{ $event->{'request_id'} } = $event
        if defined $event->{'request_id'} and not exists $event->{'event'};
    return $event if exists $event->{'event'};
    return;
}

sub next_event {
    my $timeout = shift // 5;
    if ( my $event = take_buffered_event() ) {
        return $event;
    }
    my $until = time + $timeout;
    while ( time < $until ) {
        if ( my @ready = $select->can_read( $until - time ) ) {
            my $bytes = sysread( $ipc, my $chunk, 65536 );
            return if not defined $bytes or $bytes == 0;
            $buffer .= $chunk;
            while ( $buffer =~ s{^([^\n]+)\n}{} ) {
                my $event = decode_json($1);
                say '# event ' . encode_json($event)
                    if $ENV{'DEBUG_MEDIA_MPV'} and exists $event->{'event'};
                return $event if exists $event->{'event'};
                $replies{ $event->{'request_id'} } = $event
                    if defined $event->{'request_id'};
            }
        }
    }
    return;
}

sub wait_for {
    my ( $wanted, $timeout ) = @ARG;
    my $until = time + $timeout;
    while ( time < $until ) {
        my $event = next_event( $until - time ) // return;
        return $event if $event->{'event'} eq $wanted;
    }
    return;
}

my $ready = 0;
$deadline = time + 5;
while ( time < $deadline and not $ready ) {
    command(qw| script-message-to p7_media p7-media-ping |);
    my $event = next_event(0.2);
    $ready = 1
        if defined $event
        and $event->{'event'} eq 'client-message'
        and $event->{'args'}->[0] eq 'p7-media-ready';
}
die 'p7_media script did not become ready' if not $ready;
sleep 0.2;

command(qw| observe_property 1 media-title |);
my $base = "http://127.0.0.1:$port";
command( 'loadfile', "$base/ok.wav",   'replace' );
command( 'loadfile', "$base/pass.wav", 'append' );
command( 'loadfile', "$base/fail.wav", 'append' );

my @requests;
my $title_request;
my $ended = 0;
$deadline = time + 12;
while ( time < $deadline and $ended < 3 ) {
    my $event = next_event( $deadline - time ) // last;
    if (    $event->{'event'} eq 'client-message'
        and $event->{'args'}->[0] eq 'p7-media-resolve' ) {
        my ( $id, $url ) = @{ $event->{'args'} }[ 1, 2 ];
        push @requests, $url;
        if ( $url =~ m{/ok\.wav$} ) {
            media_reply( $id, 'ok', "$base/resolved-ok.wav", 'Local Title' );
        } elsif ( $url =~ m{/pass\.wav$} ) {
            media_reply( $id, 'pass' );
        } else {
            media_reply( $id, 'fail' );
        }
    } elsif ( $event->{'event'} eq 'file-loaded'
        and not defined $title_request ) {
        $title_request = command(qw| get_property media-title |);
    } elsif ( $event->{'event'} eq 'end-file' ) {
        $ended++;
    }
}
ok( $ended == 3, 'live : ok, pass and fail finish a three entry playlist' );
ok( join( ' ', @requests ) eq "$base/ok.wav $base/pass.wav $base/fail.wav",
    'live : all http entries use the deferred resolver hook'
);
ok( ( $replies{ $title_request // 0 }->{'data'} // '' ) eq 'Local Title',
    'live : resolved title reaches mpv metadata' );

command( 'loadfile', "$base/no-answer.wav", 'replace' );
my ( $timeout_request, $timeout_started, $timeout_end );
$deadline = time + 25;
while ( time < $deadline and not defined $timeout_end ) {
    my $event = next_event( $deadline - time ) // last;
    if (    $event->{'event'} eq 'client-message'
        and $event->{'args'}->[0] eq 'p7-media-resolve' ) {
        $timeout_request = $event->{'args'}->[1];
        $timeout_started = time;
    } elsif ( $event->{'event'} eq 'end-file' ) {
        $timeout_end = $event;
    }
}
ok( defined $timeout_request, 'live : unanswered entry defers its load' );
my $timeout_elapsed = defined $timeout_started ? time - $timeout_started : 0;
say "# timeout elapsed $timeout_elapsed" if $ENV{'DEBUG_MEDIA_MPV'};
ok( defined $timeout_end and $timeout_elapsed >= 15,
    'live : no answer fails once after seventeen seconds'
);

command( 'loadfile', "$base/skipped.wav", 'replace' );
my $skipped_request;
$deadline = time + 5;
while ( time < $deadline and not defined $skipped_request ) {
    my $event = next_event( $deadline - time ) // last;
    $skipped_request = $event->{'args'}->[1]
        if $event->{'event'} eq 'client-message'
        and $event->{'args'}->[0] eq 'p7-media-resolve';
}
ok( defined $skipped_request,
    'live : skip scenario reaches a deferred load' );
command( 'loadfile', $local_wav, 'replace' );
my $skip_loaded = wait_for( 'file-loaded', 19 );
ok( defined $skip_loaded,
    'live : skipped deferred hook does not block replacement' );
media_reply( $skipped_request, 'fail' ) if defined $skipped_request;
command('quit');
waitpid( $mpv_pid, 0 );
ok( $CHILD_ERROR == 0, 'live : mpv remains responsive and exits cleanly' );

kill 'TERM', $server_pid;
waitpid( $server_pid, 0 );
my $access = '';
if ( open my $fh, '<', $access_log ) {
    local $INPUT_RECORD_SEPARATOR = undef;
    $access = <$fh>;
    close $fh;
}
ok( $access =~ m{^/resolved-ok\.wav$}m && $access =~ m{^/pass\.wav$}m,
    'live : resolved and passed streams reach the local http server'
);
ok( $access !~ m{^/(?:ok|fail|no-answer|skipped)\.wav$}m,
    'live : intercepted pages are never opened by mpv'
);

say "media mpv live : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,...,...,..,,,.,,...,,.,,,.,,,.,,,,.,.,.,..,,...,...,.,,,,..,.,,,,.,,,..,
#WSZBURIFKILUUNHVPT66QO3JFYB3CE6TJA2QGMXIBUSTDNNY6JYRJSNJMJ2FHDZABE3TELQEPPO5E
#\\\|SHQ2K2OXX33ROG2UCLDYMNCCPM5QBFJXEXNPSMKZVYH4K2LQKUK \ / AMOS7 \ YOURUM ::
#\[7]JLQ6KZ5R7DA7KJLAFKS3EHDNJDJWPE3GTJFJDDHHKPCZNDHXA4BQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
