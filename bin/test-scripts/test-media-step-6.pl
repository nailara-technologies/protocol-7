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
$code{'base.ntime'}    = sub {10000000000};
$code{'base.time'}     = sub {1000};
$code{'base.log'}      = sub {TRUE};
$code{'base.logs'}     = sub {TRUE};
$code{'base.cfg_bool'} = sub { return $_[0] ? TRUE : FALSE };
$code{'chk-sum.amos'}  = sub {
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
$code{'base.u2n_time'}         = sub { ( $_[0] - 1023228000 ) * 4200 };
$code{'protocol-7.route-send'} = sub {
    push @sent, shift;
    return TRUE;
};
$code{'clients.https.get'} = sub {
    push @http, shift;
    return TRUE;
};
$code{'acquire.ticker.update'} = sub {TRUE};
$code{'media.classify'}        = sub {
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
    media.transcript.captions.start media.ytdl.cookies media.transcript.captions.line
    media.transcript.captions.note media.transcript.captions.gone
    media.transcript.captions.timeout acquire.transcript.queue
    acquire.transcript.state acquire.transcript.pump
    acquire.transcript.site.start acquire.transcript.captions_or_whisper
    acquire.transcript.source.response acquire.transcript.complete
    acquire.cmd.transcript-progress acquire.cmd.transcript-done
    acquire.cmd.transcript-failed acquire.transcript.ffmpeg.stderr
    acquire.transcript.whisper.prepare acquire.transcript.whisper.gone
    acquire.transcript.whisper.timeout acquire.transcript.whisper.lease
    acquire.transcript.lease.reply acquire.transcript.lease.retry
    acquire.transcript.lease.timer acquire.transcript.whisper.release
    acquire.transcript.whisper.start acquire.transcript.whisper.start_reply
    acquire.transcript.whisper.transcribe_reply
    acquire.transcript.whisper.renew acquire.cmd.gpu-lease-granted
    acquire.transcript.find acquire.cmd.transcript
    acquire.cmd.transcript-text models.gpu_lease.acquire
    models.gpu_lease.release |;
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
    media-whisper-stop media-whisper-reap media-ffmpeg-timeout
    media-whisper-timeout acquire-gpu-lease-retry |
) {
    $data{'base'}{'interval'}{'cfg'}{'type'}{$type} = {
        'start'  => $type =~ m{timeout|retry} ? 13 : 0.13,
        'factor' => 1,
        'cap'    => $type =~ m{timeout|retry} ? 13 : 1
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
        =~ m{/transcripts/[A-Z2-7]+\.p7$},
    'native : one file per entry uses an AMOS checksum name'
);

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
    my $transcribe = routed_whisper_call( $id, 'whisper.transcribe' );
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
ok( $lease_job->{'stage'} eq 'lease'
        && -s $lease_job->{'audio'}
        && !$lease_job->{'lease'},
    'whisper : audio is prepared before any gpu lease is held'
);
my ($acquire_call)
    = grep { $ARG->{'command'} eq 'models.gpu-lease-acquire' } @sent;
ok( ( ( stat $lease_job->{'tmp'} )[2] & 07777 ) == 0750
        && ( ( stat $lease_job->{'audio'} )[2] & 07777 ) == 0640,
    'whisper : audio directory and file have group-readable modes'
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
        =~ m|^whisper-one \Q$lease_job->{'audio'}\E small$|,
    'whisper : acquire sends the job id audio path and configured model'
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
ok( $code{'acquire.transcript.state'}->('whisper-one') eq 'ready 5 whisper'
        && grep( $ARG->{'command'} eq 'models.gpu-lease-release', @sent ),
    'whisper : done vtt completes the job and releases the gpu lease'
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
@sent = grep { $ARG->{'command'} ne 'whisper.cancel' } @sent;
$code{'acquire.transcript.whisper.timeout'}
    ->( FakeTimer->new( { 'data' => { 'id' => 'whisper-timeout' } } ) );
ok( $code{'acquire.transcript.state'}->('whisper-timeout')
        =~ m{^failed .*whisper timed out}
        && scalar(
        grep {
                   $ARG->{'command'} eq 'whisper.cancel'
                && $ARG->{'call_args'}{'args'} eq 'whisper-timeout'
        } @sent
        ),
    'whisper : acquire timeout cancels the remote child before completion'
);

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
    unlink "$zenka_data/cookies.yt";
    my @first = $code{'media.ytdl.cookies'}->($run);
    my $made  = "$zenka_data/cookies.yt";
    ok( !@first && -f $made && ( ( stat $made )[2] & 07777 ) == 0600,
        'cookies : the default file is created private on first use'
    );
    my @placeholder = $code{'media.ytdl.cookies'}->($run);
    ok( !@placeholder, 'cookies : the placeholder alone is not passed on' );
    open my $add, '>>', $made or die "cookie append : $!";
    print {$add} ".youtube.com\tTRUE\t/\tTRUE\t0\tX\tY\n";
    close $add;
    my @filled = $code{'media.ytdl.cookies'}->($run);
    ok( @filled == 2, 'cookies : pasted cookie lines are used' );
}

say "media step 6 : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,..,,,,,,,,,,,.,,,,,,.,,,,,.,.,.,,..,.,.,..,,...,...,..,,,.,,,.,,,..,...,
#I5U4OGBEGRTI32BTXJ2HCWL6YN5BZNWBXGC2DTUCBRKX4MKK2V434JCOV25U5FXSO7ID4FZ4XL722
#\\\|6B3RKY7ANBLYY3EIW3HSBJW5DY4E2MJ7NSBJCSIIWIR2UM5NA74 \ / AMOS7 \ YOURUM ::
#\[7]C3XE7RI7LLRWR5CORPJM3YAJLU7SIZA2DGNJ2YAEWFVEDXRB6KAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
