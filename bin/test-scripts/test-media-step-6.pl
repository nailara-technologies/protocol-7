#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

use Cwd        qw| abs_path |;
use File::Copy qw| copy |;
use File::Path qw| make_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use IO::Select;
use POSIX       qw| waitpid |;
use Time::HiRes qw| time sleep |;
use XML::Feed;
use Crypt::Misc;
use Carp ();
$SIG{'__DIE__'} = sub { Carp::confess(@ARG) }

    if $ENV{'DEBUG_MEDIA_STEP_6'};

use constant TRUE  => 5;
use constant FALSE => 0;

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

sub load_module {
    my $name = shift;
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

sub fixture {
    my $name = shift;
    my $path = "$root/data/test-fixtures/media/$name";
    open my $fh, '<:raw', $path or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $body = <$fh>;
    close $fh;
    return $body;
}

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

package FakeTimer;

sub new {
    my $self = bless { %{ $_[1] }, 'active' => 1 }, $_[0];
    return $self;
}
sub w      { $_[0] }
sub data   { $_[0]{'data'} }
sub cancel { $_[0]{'active'} = 0 }

package main;
my @timers;
my @sent;
my @http;
my $tmp = tempdir( 'p7-media-step-6-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
$code{'event.add_io'}    = sub { FakeIO->new(shift) };
$code{'event.add_timer'} = sub {
    my $timer = FakeTimer->new(shift);
    push @timers, $timer;
    return $timer;
};
$code{'base.gen_id'} = sub {
    my $pending = shift;
    my $id      = 0;
    $id++ while exists $pending->{$id};
    return $id;
};
$code{'base.ntime'}                    = sub {10000000000};
$code{'base.time'}                     = sub {1000};
$code{'base.log'}                      = sub {TRUE};
$code{'base.logs'}                     = sub {TRUE};
$code{'base.zenki.report_child_pid'}   = sub {TRUE};
$code{'protocol-7.command.send.local'} = sub {TRUE};
$code{'base.cfg_bool'}                 = sub { return $_[0] ? TRUE : FALSE };
$code{'chk-sum.amos'}                  = sub {
    my $sum = 0;
    $sum = ( $sum * 33 + ord $ARG ) % ( 32**7 ) for split //, $_[0];
    my $alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
    my $out      = '';
    $out = substr( $alphabet, $sum % 32, 1 ) . $out
        and $sum = int( $sum / 32 )
        for 1 .. 7;
    return $out;
};
$code{'file.zenka_dir.data_path'} = sub {$tmp};
$code{'file.make_path'}
    = sub { make_path( $_[0], { 'mode' => 0700 } ); TRUE };
$code{'file.write'} = sub {
    my ( $path, $body ) = @ARG;
    open my $fh, '>:encoding(UTF-8)', $path or return FALSE;
    print {$fh} $body;
    close $fh or return FALSE;
    return TRUE;
};
$code{'file.read'} = sub {
    open my $fh, '<:encoding(UTF-8)', $_[0] or return undef;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $body = <$fh>;
    close $fh;
    return $body;
};
## '.7xz' transcripts : base32 and xz as the zenka has them loaded ##
require Crypt::Misc;
require IO::Compress::Xz;
require IO::Uncompress::UnXz;
$code{'base.perlmod.autoload'} = sub {TRUE};
$code{'base32.encode'} = sub { return Crypt::Misc::encode_b32r( $_[0] ) };
$code{'base32.decode'} = sub { return Crypt::Misc::decode_b32r( $_[0] ) };
$code{'base.u2n_time'} = sub { ( $_[0] - 1023228000 ) * 4200 };
$code{'protocol-7.route-send'} = sub {
    push @sent, shift;
    return TRUE;
};
$code{'clients.https.get'} = sub {
    push @http, shift;
    return TRUE;
};
$code{'acquire.ticker.update'}  = sub {TRUE};
$code{'acquire.embed.next'}     = sub {TRUE};
$code{'acquire.backfill.next'}  = sub {TRUE};
$code{'acquire.backfill.defer'} = sub {TRUE};
$code{'acquire.backfill.yield'} = sub {TRUE};
$code{'media.classify'}         = sub {
    return { 'site' => 'youtube', 'kind' => 'video' }
        if $_[0] =~ m{youtube\.com};
    return { 'site' => 'test', 'kind' => 'audio' };
};

opendir my $src_dir, "$root/src" or die $OS_ERROR;
my @child_modules
    = grep {m{^(?:stream_child\.|base\.interval\.)}} readdir $src_dir;
closedir $src_dir;
load_module($ARG) foreach @child_modules;
$code{'base.assert.harmony'} = sub {TRUE};
load_module($ARG)
    for qw| base.format.inline-nested.encode base.format.inline-nested.decode
    base.reply.mode_text media.valid_url media.validate_result media.feed.parse
    media.transcript.parse media.transcript.path media.transcript.encode
    media.transcript.decode media.transcript.save media.transcript.read
    media.transcript.windows media.transcript.pack media.transcript.unpack media.transcript.stored media.transcript.rollup_merge
    media.transcript.captions.start media.ytdl.cookies
    media.ytdl.cookies_refresh media.ytdl.cookies_refresh.check
    media.ytdl.cookies_refresh.reply media.ytdl.cookies_refresh.retry
    web-browser.cookie-export.format media.transcript.captions.line
    media.transcript.captions.note media.transcript.captions.gone
    media.transcript.captions.timeout acquire.transcript.queue
    acquire.transcript.state acquire.transcript.pump
    acquire.transcript.site.start acquire.transcript.captions_or_whisper
    acquire.transcript.source.response acquire.transcript.complete
    acquire.cmd.transcript-progress acquire.cmd.transcript-done
    acquire.cmd.transcript-failed acquire.transcript.ffmpeg.stderr
    acquire.transcript.ffmpeg.line acquire.transcript.whisper.ready
    acquire.transcript.whisper.next acquire.transcript.prefetch
    acquire.transcript.whisper.prepare acquire.transcript.whisper.gone
    acquire.transcript.whisper.timeout acquire.transcript.whisper.lease
    acquire.transcript.lease.reply acquire.transcript.lease.retry
    acquire.transcript.lease.timer acquire.transcript.whisper.release
    acquire.transcript.whisper.start acquire.transcript.whisper.start_reply
    acquire.transcript.whisper.transcribe_reply
    acquire.transcript.whisper.renew acquire.cmd.gpu-lease-granted
    acquire.transcript.find acquire.cmd.transcript media.transcript.files
    acquire.episodes.resolve acquire.cmd.transcript-text models.gpu_lease.acquire
    models.gpu_lease.release base.base32.encode base.base32.decode
    media.native_id_decode media.native_id |;
$code{'base32.encode'} = $code{'base.base32.encode'};
$code{'base32.decode'} = $code{'base.base32.decode'};
$code{'acquire.episodes.resolve'}
    = sub { return $code{'chk-sum.amos'}->( $_[0] ) };
$code{'format.inline-nested.encode'}
    = $code{ 'base.format.inli' . 'ne-nested.encode' };
$code{'format.inline-nested.decode'}
    = $code{ 'base.format.inli' . 'ne-nested.decode' };

$data{'acquire'}{'transcripts_path'}     = "$tmp/transcripts";
$data{'acquire'}{'transcript'}{'jobs'}   = {};
$data{'acquire'}{'transcript'}{'order'}  = [];
$data{'media'}{'cfg'}{'max_reply_bytes'} = 1048576;
## the zenka data dir is a temp dir here ##
my $zenka_data = tempdir( CLEANUP => 1 );
$code{'file.zenka_dir.data_path'} = sub { return $zenka_data };
$code{'file.zenka_dir.write'}     = sub {
    my ( $rel, $sref, undef, $mode ) = @_;
    open my $out, '>:raw', "$zenka_data/$rel" or return undef;
    print {$out} $$sref;
    close $out;
    chmod $mode // 0600, "$zenka_data/$rel";
    return TRUE;
};
$data{'media'}{'cfg'}{'max_feed_bytes'} = 16777216;
foreach my $type (
    qw| media-ytdl-stop media-ytdl-reap media-captions-timeout
    media-whisper-stop media-whisper-reap media-ffmpeg-stall
    media-whisper-stall acquire-gpu-lease-retry media-cookies-retry |
) {
    $data{'base'}{'interval'}{'cfg'}{'type'}{$type} = {
        'start'  => $type =~ m{stall|retry} ? 13 : 0.13,
        'factor' => 1,
        'cap'    => $type =~ m{stall|retry} ? 13 : 1
    };
}

sub pump_until {
    my ( $until, $maximum ) = @ARG;
    my $end = time + ( $maximum // 5 );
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

my $vtt = $code{'media.transcript.parse'}
    ->( fixture('jupiter-transcript.vtt'), 'text/vtt' );
my $srt = $code{'media.transcript.parse'}
    ->( fixture('jupiter-transcript.srt'), 'application/x-subrip' );
say '# vtt error : ' . $vtt->{'error'} if ref $vtt eq 'HASH';
ok( ref $vtt eq 'ARRAY'
        && @{$vtt} == 5
        && $vtt->[0]{'start'} == 11.505
        && $vtt->[0]{'text'} =~ m{^Hello, friends}
        && $vtt->[0]{'text'} !~ m{<v},
    'vtt : a real trimmed jupiter sample becomes clean timed segments'
);
ok( ref $srt eq 'ARRAY'
        && $srt->[1]{'end'} == 17.101
        && $srt->[4]{'text'} eq $vtt->[4]{'text'},
    'srt : the matching real sample has the same segments and times'
);
my $youtube_vtt
    = $code{'media.transcript.parse'}->( fixture('youtube-captions.vtt') );
ok( @{$youtube_vtt} == 4
        && $youtube_vtt->[2]{'text'} eq '♪ You know the rules and so do I ♪',
    'vtt : real youtube multiline captions join within each segment'
);

my $rss = <<'RSS';
<rss version="2.0" xmlns:podcast="https://podcastindex.org/namespace/1.0">
<channel><title>Transcripts</title><item>
<title>Episode</title><guid>episode-one</guid>
<link>https://example.test/episode</link>
<enclosure url="https://example.test/episode.mp3" type="audio/mpeg"/>
<podcast:transcript type="application/x-subrip" language="en-us" url="https://example.test/episode.srt"/>
<podcast:transcript type="text/vtt" language="en-us" url="https://example.test/episode.vtt"/>
</item></channel></rss>
RSS
my $feed = $code{'media.feed.parse'}->($rss);
ok( $feed->[0]{'transcript'}[0]{'type'} eq 'text/vtt'
        && $feed->[0]{'transcript'}[0]{'language'} eq 'en-us'
        && !defined $code{'media.validate_result'}->( $feed->[0] ),
    'feed : podcast transcript url, type and language prefer vtt'
);

my $record = {
    'id'       => 'https://example.test/episode',
    'source'   => 'site',
    'language' => 'en-us',
    'segments' => $vtt,
    'chapters' => [ { 'time' => 11.5, 'title' => 'Welcome' } ]
};
ok( $code{'media.transcript.save'}->($record),
    'native : transcript record saves under its AMOS checksum path' );
my $round = $code{'media.transcript.read'}->( $record->{'id'} );
ok( defined $round
        && $round->{'source'} eq 'site'
        && @{ $round->{'segments'} } == 5
        && $round->{'segments'}[0]{'text'} eq $vtt->[0]{'text'}
        && $round->{'chapters'}[0]{'title'} eq 'Welcome',
    'native : segments, language and chapters round trip without json'
);
ok( $code{'media.transcript.path'}->( $record->{'id'} )
        =~ m{/transcripts/[A-Z2-7]+\.7xz$},
    'native : one file per entry uses an AMOS checksum name'
);
my @fixture_windows = $code{'media.transcript.windows'}->($round);
ok( @fixture_windows == 1
        && $fixture_windows[0]{'start'} == 11.505
        && $fixture_windows[0]{'text'} eq
        join( ' ', map { $ARG->{'text'} } @{ $round->{'segments'} } ),
    'windows : a decoded short transcript keeps its segment text and times'
);
my @windows = $code{'media.transcript.windows'}->(
    {   'segments' => [
            map( { {    'start' => $ARG * 60,
                        'end'   => ( $ARG + 1 ) * 60,
                        'text'  => "segment $ARG"
            } } 0 .. 4 )
        ]
    }
);
ok( @windows == 3
        && $windows[0]{'start'} == 0
        && $windows[0]{'end'} == 120
        && $windows[0]{'text'} eq 'segment 0 segment 1'
        && $windows[1]{'start'} == 120
        && $windows[1]{'end'} == 240
        && $windows[1]{'text'} eq 'segment 2 segment 3'
        && $windows[2]{'start'} == 240
        && $windows[2]{'end'} == 300
        && $windows[2]{'text'} eq 'segment 4',
    'windows : cuts land on segment boundaries after the target duration'
);
my @long = $code{'media.transcript.windows'}->(
    {   'segments' =>
            [ { 'start' => 13, 'end' => 233, 'text' => 'one long segment' } ]
    }
);
ok( @long == 1 && $long[0]{'end'} == 233,
    'windows : a long segment remains intact rather than cutting its text' );

$code{'acquire.transcript.queue'}->(
    {   'id'         => 'site-one',
        'page_url'   => 'https://example.test/site-one',
        'transcript' => $feed->[0]{'transcript'}
    },
    'site show'
);
$code{'acquire.transcript.source.response'}->(
    {   'ok'     => TRUE,
        'body'   => fixture('jupiter-transcript.vtt'),
        'params' => { 'id' => 'site-one' }
    }
);
ok( $code{'acquire.transcript.state'}->('site-one') eq 'ready 5 site',
    'sources : a site transcript succeeds before captions and whisper'
);
$code{'acquire.transcript.queue'}->(
    {   'id'         => 'site-fallback',
        'page_url'   => 'https://example.test/fallback',
        'transcript' => $feed->[0]{'transcript'}
    },
    'fallback show'
);
$code{'acquire.transcript.source.response'}->(
    {   'ok'     => FALSE,
        'error'  => 'vtt unavailable',
        'params' => { 'id' => 'site-fallback' }
    }
);
$code{'acquire.transcript.source.response'}->(
    {   'ok'     => TRUE,
        'body'   => fixture('jupiter-transcript.srt'),
        'params' => { 'id' => 'site-fallback' }
    }
);
ok( $code{'acquire.transcript.state'}->('site-fallback') eq 'ready 5 site'
        && @http == 3,
    'sources : a failed vtt falls through to srt before whisper'
);

my $fake_captions = "$tmp/fake-yt-dlp-captions.pl";
copy( "$root/data/test-fixtures/me" . "dia/fake-yt-dlp-captions.pl",
    $fake_captions )
    or die $OS_ERROR;
chmod 0755, $fake_captions;
$ENV{'P7_CAPTION_FIXTURE'}
    = "$root/data/test-fixtures/media/youtube-captions.vtt";
$data{'media'}{'cfg'}{'ytdlp_path'} = $EXECUTABLE_NAME;
my $caption_result;
my $old_start = $code{'stream_child.start'};
$code{'stream_child.start'} = sub {
    my $args = shift;
    splice @{ $args->{'cmd'} }, 1, 0, $fake_captions;
    return $old_start->($args);
};
$code{'media.transcript.captions.start'}->(
    { 'page_url' => 'https://www.youtube.com/watch?v=dQw4w9WgXcQ' },
    sub { $caption_result = shift }
);
my $caption_pending
    = ( values %{ $data{'media'}{'transcript'}{'captions'}{'pending'} } )[0];
pump_until( sub { defined $caption_result } );
ok( ref $caption_result->{'segments'} eq 'ARRAY'
        && @{ $caption_result->{'segments'} } == 4
        && $caption_result->{'language'} eq 'en',
    'captions : a fake yt-dlp child produces parsed real youtube captions'
);
ok( grep( $_ eq '--write-subs', @{ $caption_pending->{'handle'}{'cmd'} } )
        && grep( $_ eq '--write-auto-subs',
        @{ $caption_pending->{'handle'}{'cmd'} } )
        && grep( $_ eq '--skip-download',
        @{ $caption_pending->{'handle'}{'cmd'} } )
        && $caption_pending->{'handle'}{'cmd'}[-2] eq '--',
    'captions : yt-dlp uses uploaded and automatic caption flags safely'
);
ok( waitpid( $caption_pending->{'handle'}{'pid'}, 0 ) == -1,
    'captions : the yt-dlp child is reaped' );
$code{'stream_child.start'} = $old_start;

my $fake_ffmpeg = "$tmp/fake-ffmpeg.pl";
copy( "$root/data/test-fixtures/med" . "ia/fake-ffmpeg-transcript.pl",
    $fake_ffmpeg )
    or die $OS_ERROR;
chmod 0755, $fake_ffmpeg;
$data{'media'}{'cfg'}{'ffmpeg_path'} = $EXECUTABLE_NAME;
$code{'stream_child.start'} = sub {
    my $args = shift;
    splice @{ $args->{'cmd'} }, 1, 0, $fake_ffmpeg;
    return $old_start->($args);
};
$code{'media.resolve'} = sub {
    $_[1]->( { 'url' => 'https://example.test/audio.mp3' } );
    return TRUE;
};

sub prepare_whisper_job {
    my ( $id, $grant ) = @ARG;
    $grant //= TRUE;
    $code{'acquire.transcript.queue'}->(
        { 'id' => $id, 'page_url' => "https://example.test/$id" },
        'whisper show'
    );
    pump_until(
        sub {
            my $job = $data{'acquire'}{'transcript'}{'jobs'}{$id};
            defined $job && $job->{'stage'} eq 'lease';
        }
    );
    $call = {};
    $code{'acquire.cmd.gpu-lease-granted'}->() if $grant;
    return $data{'acquire'}{'transcript'}{'jobs'}{$id};
}

sub routed_whisper_call {
    my ( $id, $command ) = @ARG;
    return (
        grep {
                   $ARG->{'command'} eq $command
                && ( $ARG->{'reply'}{'params'}{'id'} // '' ) eq $id
                && ( $command ne 'whisper.transcribe'
                || !$ARG->{'test_answered'} )
        } @sent
    )[-1];
}

sub fake_whisper_started {
    my $id     = shift;
    my $start  = routed_whisper_call( $id, 'v7-zenki.start_once' );
    my $params = $start->{'reply'}{'params'};
    $code{'acquire.transcript.whisper.start_reply'}->(
        {   'cmd'       => 'TRUE',
            'call_args' => { 'args' => 'online' },
            'params'    => $params
        }
    );
    my $transcribe;
    pump_until(
        sub {
            $transcribe = routed_whisper_call( $id, 'whisper.transcribe' );
            defined $transcribe;
        }
    );
    return undef if not defined $transcribe;
    $transcribe->{'test_answered'} = TRUE;
    $params = $transcribe->{'reply'}{'params'};
    $code{'acquire.transcript.whisper.transcribe_reply'}->(
        {   'cmd'       => 'TRUE',
            'call_args' => { 'args' => 'started' },
            'params'    => $params
        }
    );
    return $transcribe;
}

my $lease_job = prepare_whisper_job( 'whisper-one', FALSE );
my $lease_tmp = $lease_job->{'tmp'};
ok( $lease_job->{'stage'} eq 'lease'
        && -s "$lease_tmp/segment-00000.wav"
        && !$lease_job->{'lease'},
    'whisper : the first segment is ready before any gpu lease is held'
);
my ($acquire_call)
    = grep { $ARG->{'command'} eq 'models.gpu-lease-acquire' } @sent;
ok( ( ( stat $lease_tmp )[2] & 07777 ) == 0750
        && ( ( stat "$lease_tmp/segment-00000.wav" )[2] & 07777 ) == 0640,
    'whisper : audio directory and segment have group-readable modes'
);
$code{'acquire.transcript.lease.reply'}->(
    {   'cmd'       => 'FALSE',
        'call_args' => { 'args' => 'pending or refused' },
        'params'    => $acquire_call->{'reply'}{'params'}
    }
);
ok( $data{'acquire'}{'transcript'}{'jobs'}{'whisper-one'}{'state'} eq
        'waiting for gpu'
        && $data{'acquire'}{'transcript'}{'jobs'}{'whisper-one'}
        {'lease_retry_timer'},
    'whisper : a refused lease waits for the gpu with an interval retry'
);
$call = {};
$code{'acquire.cmd.gpu-lease-granted'}->();
my $transcribe = fake_whisper_started('whisper-one');
ok( $transcribe->{'call_args'}{'args'}
        =~ m|^whisper-one \Q$lease_tmp/segment-00000.wav\E 0$|,
    'whisper : acquire sends the job id segment path and zero offset'
);
$call = { 'args' => 'other-job 47' };
my $wrong = $code{'acquire.cmd.transcript-progress'}->();
$call = { 'args' => 'whisper-one 47' };
my $progress = $code{'acquire.cmd.transcript-progress'}->();
ok( $wrong->{'mode'} eq 'false'
        && $progress->{'mode'} eq 'true'
        && $lease_job->{'percent'} == 47,
    'whisper : progress updates only the active job'
);
$call = {
    'param' => { 'id' => 'whisper-one' },
    'data'  => fixture('jupiter-transcript.vtt')
};
$code{'acquire.cmd.transcript-done'}->();
ok( $code{'acquire.transcript.state'}->('whisper-one') eq 'waiting for audio'
        && grep( $ARG->{'command'} eq 'models.gpu-lease-release', @sent )
        && $lease_job->{'stage'} eq qw| lease |
        && !-e "$lease_tmp/segment-00000.wav",
    'whisper : partial text is saved and '
        . 'the lease is yielded between segments'
);
$call = { 'args' => 'whisper-one 11-18' };
my $partial_text = $code{'acquire.cmd.transcript-text'}->();
$call = { 'args' => 'whisper-one 600-610' };
my $uncovered_text = $code{'acquire.cmd.transcript-text'}->();
ok( $partial_text->{'data'} =~ m{My name is Wes}
        && $uncovered_text->{'data'} eq 'no segments in range',
    'whisper : partial text answers only its covered time range'
);
$call = {};
$code{'acquire.cmd.gpu-lease-granted'}->();
pump_until( sub { $lease_job->{'ffmpeg_done'} } );
$code{'acquire.transcript.whisper.ready'}->('whisper-one');
my $second = fake_whisper_started('whisper-one');
ok( $second->{'call_args'}{'args'} =~ m{segment-00001\.wav 600$},
    'whisper : the second closed segment follows with a 600 second offset'
);
$call = {
    'param' => { 'id' => 'whisper-one', 'offset' => 600 },
    'data'  => fixture('jupiter-transcript.vtt')
};
$code{'acquire.cmd.transcript-done'}->();
ok( $code{'acquire.transcript.state'}->('whisper-one') eq 'ready 10 whisper'
        && grep( $ARG->{'command'} eq 'models.gpu-lease-release', @sent )
        && !-e "$lease_tmp/segment-00001.wav",
    'whisper : the last segment completes and releases the gpu lease'
);

prepare_whisper_job('whisper-busy');
my $start = routed_whisper_call( 'whisper-busy', 'v7-zenki.start_once' );
$code{'acquire.transcript.whisper.start_reply'}->(
    {   'cmd'       => 'TRUE',
        'call_args' => { 'args' => 'online' },
        'params'    => $start->{'reply'}{'params'}
    }
);
my $busy = routed_whisper_call( 'whisper-busy', 'whisper.transcribe' );
$code{'acquire.transcript.whisper.transcribe_reply'}->(
    {   'cmd'       => 'FALSE',
        'call_args' => { 'args' => 'busy' },
        'params'    => $busy->{'reply'}{'params'}
    }
);
ok( $code{'acquire.transcript.state'}->('whisper-busy') =~ m{^failed .*busy},
    'whisper : a busy reply fails only its own job'
);

prepare_whisper_job('whisper-failed');
fake_whisper_started('whisper-failed');
$call = { 'args' => 'other-job ignored' };
$code{'acquire.cmd.transcript-failed'}->();
ok( $code{'acquire.transcript.state'}->('whisper-failed') eq 'transcribing 0',
    'whisper : failure for another job is ignored'
);
$call = { 'args' => 'whisper-failed decoder failed' };
$code{'acquire.cmd.transcript-failed'}->();
ok( $code{'acquire.transcript.state'}->('whisper-failed')
        =~ m{^failed .*decoder failed},
    'whisper : failed reply feeds the existing completion path'
);

my $timeout_job = prepare_whisper_job('whisper-timeout');
fake_whisper_started('whisper-timeout');
pump_until( sub { not defined $timeout_job->{'handle'} } );
@sent = grep { $ARG->{'command'} ne 'whisper.cancel' } @sent;
$code{'acquire.transcript.whisper.timeout'}
    ->( FakeTimer->new( { 'data' => { 'id' => 'whisper-timeout' } } ) );
ok( $code{'acquire.transcript.state'}->('whisper-timeout')
        =~ m{^failed .*whisper stalled}
        && scalar(
        grep {
                   $ARG->{'command'} eq 'whisper.cancel'
                && $ARG->{'call_args'}{'args'} eq 'whisper-timeout'
        } @sent
        ),
    'whisper : acquire timeout cancels the remote child before completion'
);

$ENV{'P7_FFMPEG_STALL_BEFORE'} = TRUE;
$code{'acquire.transcript.queue'}->(
    {   'id'       => 'ffmpeg-stall',
        'page_url' => 'https://example.' . 'test/ffmpeg-stall'
    },
    'stall show'
);
my $stall_job = $data{'acquire'}{'transcript'}{'jobs'}{'ffmpeg-stall'};
pump_until( sub { defined $stall_job->{'handle'} } );
my $old_stall_timer = $stall_job->{'ffmpeg_timer'};
pump_until( sub { ( $stall_job->{'position'} // 0 ) >= 3 } );
ok( $stall_job->{'state'} eq 'fetching 25'
        && $stall_job->{'ffmpeg_timer'} ne $old_stall_timer,
    'ffmpeg : progress reports percent and pushes out the stall deadline'
);
$code{'acquire.transcript.whisper.timeout'}->( $stall_job->{'ffmpeg_timer'} );
pump_until( sub { $stall_job->{'state'} eq 'failed' } );
ok( $stall_job->{'reason'} =~ m{stalled}
        && !defined $data{'acquire'}{'transcript'}{'download'},
    'ffmpeg : silence ends the child as stalled without a total limit'
);
delete $ENV{'P7_FFMPEG_STALL_BEFORE'};

my $prefetch_a = prepare_whisper_job('prefetch-a');
$code{'acquire.transcript.queue'}->(
    { 'id' => 'prefetch-b', 'page_url' => 'https://example.test/prefetch-b' },
    'prefetch b'
);
$code{'acquire.transcript.queue'}->(
    { 'id' => 'prefetch-c', 'page_url' => 'https://example.test/prefetch-c' },
    'prefetch c'
);
fake_whisper_started('prefetch-a');
my $prefetch_b;
pump_until(
    sub {
        $prefetch_b = $data{'acquire'}{'transcript'}{'jobs'}{'prefetch-b'};
        defined $prefetch_b->{'ffmpeg_done'};
    }
);
ok( ( $data{'acquire'}{'transcript'}{'gpu_wait'} // '' ) eq 'prefetch-b'
        && @{ $prefetch_b->{'ready'} } == 2
        && !defined $data{'acquire'}{'transcript'}{'download'}
        && $data{'acquire'}{'transcript'}{'jobs'}{'prefetch-c'}{'state'} eq
        'queued',
    'prefetch : one next download finishes beside the active whisper run'
);
fake_whisper_started('prefetch-a');
$call = {
    'param' => { 'id' => 'prefetch-a', 'offset' => 0 },
    'data'  => fixture('jupiter-transcript.vtt')
};
$code{'acquire.cmd.transcript-done'}->();
fake_whisper_started('prefetch-a');
$call = {
    'param' => { 'id' => 'prefetch-a', 'offset' => 600 },
    'data'  => fixture('jupiter-transcript.vtt')
};
$code{'acquire.cmd.transcript-done'}->();
ok( $prefetch_b->{'stage'} eq 'lease'
        && $prefetch_b->{'state'} eq 'waiting for gpu'
        && !defined $data{'acquire'}{'transcript'}{'active'}
        && $data{'acquire'}{'transcript'}{'jobs'}{'prefetch-c'}{'state'} eq
        'waiting for gpu',
    'prefetch : prepared audio parks for the gpu and later jobs stay queued'
);
$code{'acquire.transcript.complete'}
    ->( 'prefetch-b', { 'error' => 'test cleanup' } );
$code{'acquire.transcript.complete'}
    ->( 'prefetch-c', { 'error' => 'test cleanup' } );

$data{'acquire'}{'channels'}{'https://example.test/show'} = {
    'address' => 'https://example.test/show',
    'label'   => 'show',
    'new'     => [
        { 'id' => 'site-one', 'page_url' => 'https://example.test/site-one' }
    ],
    'queue' => []
};
$code{'acquire.channel.find'} = sub {
    $data{'acquire'}{'channels'}{ $_[0] }
        // ( grep { $ARG->{'label'} eq $_[0] }
            values %{ $data{'acquire'}{'channels'} } )[0];
};
$call = { 'args' => 'show 1' };
my $state_reply = $code{'acquire.cmd.transcript'}->();
ok( $state_reply->{'data'} eq 'ready 5 site',
    'command : channel label and one-based index report transcript state' );
$call = { 'args' => $record->{'id'} . ' 16-18' };
my $text_reply = $code{'acquire.cmd.transcript-text'}->();
ok( $text_reply->{'mode'} eq 'size'
        && $text_reply->{'data'} =~ m{My name is Wes}
        && $text_reply->{'data'} =~ m{And my name is Brent}
        && $text_reply->{'data'} =~ m{00:00:16\.231}
        && $text_reply->{'data'} !~ m{pick blowout},
    'command : transcript text honors its inclusive seconds range'
);

$code{'models.gpu_lease.handler.tick'} = sub {TRUE};
$data{'models'}{'cfg'}{'gpu_lease'}{'enabled'} = TRUE;
$code{'models.gpu_lease.acquire'}->('acquire');
ok( exists $data{'models'}{'gpu_lease'}{'waiting'}{'acquire'},
    'lease : models accepts acquire as a waiting residency owner'
);
$code{'models.gpu_lease.release'}->('acquire');
ok( !exists $data{'models'}{'gpu_lease'}{'waiting'}{'acquire'},
    'lease : acquire can release its waiting residency request'
);

package FakeCookieExpiry;
sub to_unix {1893456000}

package FakeCookie;
sub new           { bless { %{ $_[1] } }, $_[0] }
sub get_domain    { $_[0]{'domain'} }
sub get_path      { $_[0]{'path'} }
sub get_name      { $_[0]{'name'} }
sub get_value     { $_[0]{'value'} }
sub get_secure    { $_[0]{'secure'} }
sub get_http_only { $_[0]{'http_only'} }
sub get_expires   { $_[0]{'expires'} }

package main;
my $http_cookie = FakeCookie->new(
    {   'domain'    => '.youtube.com',
        'path'      => '/',
        'name'      => 'LOGIN',
        'value'     => 'private',
        'secure'    => TRUE,
        'http_only' => TRUE,
        'expires'   => bless( {}, 'FakeCookieExpiry' )
    }
);
my $session_cookie = FakeCookie->new(
    {   'domain' => 'youtube.com',
        'path'   => '/',
        'name'   => 'SESSION',
        'value'  => 'temporary',
        'secure' => FALSE
    }
);
my ( $formatted_cookies, $formatted_count )
    = $code{'web-browser.cookie-export.format'}
    ->( [ $http_cookie, $session_cookie, $http_cookie ] );
ok( $formatted_count == 2
        && $formatted_cookies =~ m{^# Netscape HTTP Cookie File$}m
        && $formatted_cookies =~ m{protocol-7 automatic cookie export}
        && $formatted_cookies
        =~ m{^#HttpOnly_\.youtube\.com\tTRUE\t/\tTRUE\t1893456000\tLOGIN}m
        && $formatted_cookies
        =~ m{^youtube\.com\tFALSE\t/\tFALSE\t0\tSESSION}m,
    'cookies : netscape export keeps httponly and deduplicates parent replies'
);

## cookies : a login is used only while private, always as a copy ##
{
    my $home = File::Temp::tempdir( CLEANUP => 1 );
    my $run  = File::Temp::tempdir( CLEANUP => 1 );
    my $file = "$home/cookies.yt";
    open my $fh, '>', $file or die "cookie fixture : $!";
    print {$fh} "# Netscape HTTP Cookie File\n",
        ".youtube.com\tTRUE\t/\tTRUE\t0\tX\tY\n";
    close $fh;
    $data{'media'}{'cfg'}{'ytdlp_cookies'} = $file;
    chmod 0644, $file;
    my @open = $code{'media.ytdl.cookies'}->($run);
    ok( !@open, 'cookies : a file readable by others is not used' );
    chmod 0600, $file;
    my @args = $code{'media.ytdl.cookies'}->($run);
    ok( @args == 2
            && $args[0] eq '--cookies'
            && $args[1] eq "$run/cookies.txt"
            && -f $args[1]
            && ( ( stat $args[1] )[2] & 07777 ) == 0600,
        'cookies : a private file is passed as a private per-run copy'
    );
    $data{'media'}{'cfg'}{'ytdlp_cookies'} = "$home/missing";
    my @none = $code{'media.ytdl.cookies'}->($run);
    ok( !@none, 'cookies : no file, no cookie arguments' );
    delete $data{'media'}{'cfg'}{'ytdlp_cookies'};

    my $made = "$zenka_data/cookies.yt";
    my $put  = sub {
        my $text = shift;
        open my $out, '>:raw', $made or die "cookie fixture : $OS_ERROR";
        print {$out} $text;
        close $out;
        chmod 0600, $made;
    };
    my $read = sub {
        open my $in, '<:raw', $made or die "cookie read : $OS_ERROR";
        local $INPUT_RECORD_SEPARATOR = undef;
        my $text = <$in>;
        close $in;
        return $text;
    };
    my $reset = sub {
        $data{'media'}{'ytdl'}{'cookie_export'} = {};
        @sent                                   = ();
        @timers                                 = ();
    };
    my $export_text = join "\n",
        '# Netscape HTTP Cookie File',
        '# [ protocol-7 automatic cookie export ]',
        ".youtube.com\tTRUE\t/\tTRUE\t0\tSESSION\tsecret", '';

    $reset->();
    unlink $made;
    my @first = $code{'media.ytdl.cookies'}->($run);
    ok( !@first && -f $made && ( ( stat $made )[2] & 07777 ) == 0600,
        'cookies : the default file is created private on first use'
    );
    ok( @sent == 1
            && $sent[0]{'command'} eq 'web-browser.cookie-export'
            && $sent[0]{'call_args'}{'args'} eq 'https://youtube.com/',
        'cookies : the placeholder requests one browser export'
    );
    my $request   = $sent[-1];
    my $wire_text = $export_text;
    $wire_text =~ s{\n}{\\n}g;
    $code{'media.ytdl.cookies_refresh.reply'}->(
        {   'cmd'    => 'TRUE',
            'data'   => $wire_text,
            'params' => $request->{'reply'}{'params'}
        }
    );
    ok( $read->() =~ m{protocol-7 automatic cookie export}
            && $read->() !~ m{paste the exported}
            && ( ( stat $made )[2] & 07777 ) == 0600,
        'cookies : export text replaces the placeholder with mode 0600'
    );
    my @placeholder = $code{'media.ytdl.cookies'}->($run);
    ok( @placeholder == 2 && @sent == 1,
        'cookies : a fresh automatic file is used without another export' );

    $code{'media.ytdl.cookies_refresh'}->(TRUE);
    $request = $sent[-1];
    my $before_empty = $read->();
    $code{'media.ytdl.cookies_refresh.reply'}->(
        {   'cmd'    => 'TRUE',
            'data'   => "# Netscape HTTP Cookie File\n",
            'params' => $request->{'reply'}{'params'}
        }
    );
    my $state = $data{'media'}{'ytdl'}{'cookie_export'};
    ok( $read->() eq $before_empty && $state->{'timer'},
        'cookies : a reply without cookie lines is not written'
    );
    my $request_count = @sent;
    $code{'media.ytdl.cookies_refresh'}->(TRUE) foreach 1 .. 4;
    ok( @sent == $request_count
            && $state->{'timer'}{'after'} > 0
            && scalar( grep { $ARG->{'active'} } @timers ) == 1,
        'cookies : failure backoff leaves one timer and no tight loop'
    );
    $code{'media.ytdl.cookies_refresh.retry'}->( $state->{'timer'} );
    $code{'media.ytdl.cookies_refresh'}->(TRUE);
    ok( @sent == $request_count + 1 && $state->{'active'},
        'cookies : the retry sends one request and coalesces another trigger'
    );

    $reset->();
    my $hand_text = "# Netscape HTTP Cookie "
        . "File\n.youtube.com\tTRUE\t/\tTRUE\t0\tHAND\twritte" . "n\n";
    $put->($hand_text);
    $code{'media.ytdl.cookies_refresh'}->(TRUE);
    my @hand = $code{'media.ytdl.cookies'}->($run);
    ok( @hand == 2 && !@sent && $read->() eq $hand_text,
        'cookies : a hand-written file is kept even on a forced refresh' );

    $reset->();
    $put->($export_text);
    utime 1, 1, $made;
    $code{'media.ytdl.cookies'}->($run);
    ok( @sent == 1,
        'cookies : an automatic file older than the age refreshes' );

    $reset->();
    $put->($export_text);
    my $bot_run = File::Temp::tempdir( CLEANUP => 1 );
    $data{'media'}{'transcript'}{'captions'}{'pending'}{'bot'} = {
        'dir'      => $bot_run,
        'bytes'    => 0,
        'callback' => sub {TRUE}
    };
    my $bot_handle = { 'data' => { 'req_id' => 'bot' }, 'exit' => 1 };
    $code{'media.transcript.captions.line'}
        ->( 'ERROR: Sign in to confirm you are not a bot', $bot_handle )
        foreach 1 .. 2;
    $code{'media.transcript.captions.gone'}->( 'eof', $bot_handle );
    $code{'media.ytdl.cookies_refresh'}->(TRUE);
    ok( @sent == 1 && $sent[0]{'command'} eq 'web-browser.cookie-export',
        'cookies : one failed bot check triggers only one refresh'
    );

    $reset->();
    unlink $made;
    $code{'media.ytdl.cookies'}->($run);
    open my $add, '>>', $made or die "cookie append : $!";
    print {$add} ".youtube.com\tTRUE\t/\tTRUE\t0\tX\tY\n";
    close $add;
    my @filled = $code{'media.ytdl.cookies'}->($run);
    ok( @filled == 2 && @sent == 1,
        'cookies : pasted cookie lines turn the placeholder into a kept file'
    );
}

say "media step 6 : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,,,,,,,,.,,,,,.,,,,,,..,...,.,,,.,,,.,.,,,,,..,,...,...,.,.,.,.,,..,..,,.,.,
#FSPLZFN2ULDP47Q66I2W7RG6AGDHRBUYILM7JBE6GBBYBDJPO2TPG4V32HQ6LCBCJEBT6YU5NIMWQ
#\\\|FE6KMZSHNQ44ECSX2IIZYNRNAMUUZEFRR3QP27VUTH4CMQPVSF6 \ / AMOS7 \ YOURUM ::
#\[7]REU7IAUDD72MO3QGXC3B6DGVFYATRYXC5TM32KCKQIS3RDHSDGCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
