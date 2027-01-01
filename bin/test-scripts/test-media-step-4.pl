#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use FindBin qw| $RealBin |;
use JSON::XS;
use XML::Feed;
use Crypt::Misc;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );
our %code;
our %data;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub translate_code {
    my $source = shift;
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
    my $path = File::Spec->catfile( $root, 'data', 'test-fixtures', 'media',
        $name );
    open my $fh, '<:raw', $path or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $body = <$fh>;
    close $fh;
    return $body;
}

my @requests;
my $now_ntime = 10000000000;
$code{'base.ntime'}  = sub { return $now_ntime };
$code{'base.gen_id'} = sub {
    my $pending = shift;
    my $id      = 0;
    $id++ while exists $pending->{$id};
    return $id;
};
$code{'base.u2n_time'}  = sub { return ( $_[0] - 1023228000 ) * 4200 };
$code{'event.add_idle'} = sub {
    my $args = shift;
    $code{ $args->{'handler'} }->( $args->{'params'} );
    return TRUE;
};
$code{'clients.https.get'} = sub {
    push @requests, shift;
    return { 'started' => TRUE };
};

load_module($ARG)
    for qw| media.classify media.valid_url media.validate_result media.resolve
    media.feed.parse media.feed.read media.feed.handler.response
    format.json.decode plugin.media.jupiterbroadcasting.classify
    plugin.media.jupiterbroadcasting.site
    plugin.media.jupiterbroadcasting.feed_results
    plugin.media.jupiterbroadcasting.live
    plugin.media.jupiterbroadcasting.resolve
    plugin.media.jupiterbroadcasting.handler.live |;
load_module($ARG) for qw| base.base32.encode base.base32.decode
    media.native_id_decode media.native_id |;
$code{'base32.encode'} = $code{'base.base32.encode'};
$code{'base32.decode'} = $code{'base.base32.decode'};

$data{'media'}{'cfg'}{'max_reply_bytes'} = 1048576;
$data{'media'}{'cfg'}{'max_feed_bytes'}  = 16777216;
$data{'media'}{'cfg'}{'feed_cache'}      = 13;
my $rss = $code{'media.feed.parse'}->( fixture('jupiter-rss.xml') );
ok( ref $rss eq 'ARRAY'
        && @{$rss} == 3
        && $rss->[0]{'title'} eq 'Trying to Demystify openSUSE'
        && $rss->[0]{'kind'} eq 'audio'
        && $rss->[0]{'id'} eq
        'I5TGGYJYHFQWMMBNGVRGMMBNGQ4WKZRNME3TCOJNMU2TKMZYGE3DGYRUMRSA'
        && $rss->[0]{'live'} eq 'none',
    'feed : real rss enclosures, stable ids and newest first ordering'
);

my $atom = <<'ATOM';
<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Test feed</title>
  <id>test-feed</id>
  <updated>2026-12-01T00:00:00Z</updated>
  <entry>
    <title>Video without a date</title>
    <id>video-one</id>
    <link rel="alternate" href="https://example.test/video-one"/>
    <link rel="enclosure" href="https://example.test/video-one.mp4" type="video/mp4"/>
  </entry>
  <entry>
    <title>Older audio</title>
    <id>audio-one</id>
    <published>2025-01-02T03:04:05Z</published>
    <link rel="alternate" href="https://example.test/audio-one"/>
    <link rel="enclosure" href="https://example.test/audio-one.ogg" type="audio/ogg"/>
  </entry>
</feed>
ATOM
my $atom_results = $code{'media.feed.parse'}->($atom);
ok( ref $atom_results eq 'ARRAY'
        && @{$atom_results} == 2
        && $atom_results->[0]{'kind'} eq 'audio'
        && $atom_results->[1]{'kind'} eq 'video'
        && !defined $atom_results->[1]{'published'},
    'feed : atom media types and missing dates are handled'
);
ok( defined $code{'media.feed.parse'}->('<rss><broken>')->{'error'},
    'feed : broken xml returns a plain failure' );

my $feed_result;
$code{'media.feed.read'}
    ->( 'https://jupiterstation.live/rss', sub { $feed_result = shift } );
ok( @requests == 1
        && $requests[-1]{'timeout'} == 13
        && $requests[-1]{'proxy'} eq '',
    'feed : asynchronous request has a hard timeout and explicit proxy'
);
$code{'media.feed.handler.response'}->(
    {   'ok'      => FALSE,
        'status'  => 302,
        'headers' => {
            'location' =>
                'https://station.us-iad-1.linodeobjects.com/rss/station.xml'
        },
        'params' => $requests[-1]{'params'}
    }
);
ok( @requests == 2
        && $requests[-1]{'url'} eq
        'https://station.us-iad-1.linodeobjects.com/rss/station.xml'
        && $requests[-1]{'params'}{'hops'} == 1
        && $requests[-1]{'params'}{'original_url'} eq
        'https://jupiterstation.live/rss',
    'feed : an https redirect keeps the original request and counts its hop'
);
$code{'media.feed.handler.response'}->(
    {   'ok'      => TRUE,
        'status'  => 200,
        'body'    => fixture('jupiter-rss.xml'),
        'headers' => { 'content-type' => 'application/rss+xml' },
        'params'  => $requests[-1]{'params'}
    }
);
my $request_count = @requests;
$code{'media.feed.read'}
    ->( 'https://jupiterstation.live/rss', sub { $feed_result = shift } );
ok( @requests == $request_count && ref $feed_result eq 'ARRAY',
    'feed : a following read uses the short per-address cache'
);
$code{'media.feed.read'}
    ->( 'https://example.test/huge.xml', sub { $feed_result = shift } );
$data{'media'}{'cfg'}{'max_feed_bytes'} = 1024;
$code{'media.feed.handler.response'}->(
    {   'ok'      => TRUE,
        'body'    => ' ' x 1025,
        'headers' => { 'content-type' => 'application/rss+xml' },
        'params'  => $requests[-1]{'params'}
    }
);
ok( $feed_result->{'error'} eq 'feed reply exceeds size limit',
    'feed : the independent feed byte limit rejects oversized bodies'
);
$data{'media'}{'cfg'}{'max_feed_bytes'} = 16777216;

$code{'media.feed.read'}
    ->( 'https://example.test/insecure.xml', sub { $feed_result = shift } );
$code{'media.feed.handler.response'}->(
    {   'ok'      => FALSE,
        'status'  => 302,
        'headers' => { 'location' => 'http://example.test/feed.xml' },
        'params'  => $requests[-1]{'params'}
    }
);
ok( $feed_result->{'error'} =~ m{location is not https},
    'feed : a non-https redirect is refused with its reason'
);
$code{'media.feed.read'}
    ->( 'https://example.test/hops.xml', sub { $feed_result = shift } );

foreach my $hop ( 0 .. 3 ) {
    $code{'media.feed.handler.response'}->(
        {   'ok'      => FALSE,
            'status'  => 302,
            'headers' => { 'location' => "https://example.test/$hop.xml" },
            'params'  => $requests[-1]{'params'}
        }
    );
}
ok( $feed_result->{'error'} =~ m{limit exceeded \[ 3 hops \]}
        && $requests[-1]{'params'}{'hops'} == 3,
    'feed : a fourth redirect fails at the three hop limit'
);
$code{'media.feed.read'}
    ->( 'https://example.test/missing.xml', sub { $feed_result = shift } );
$code{'media.feed.handler.response'}->(
    {   'ok'      => FALSE,
        'status'  => 404,
        'headers' => {},
        'params'  => $requests[-1]{'params'}
    }
);
ok( $feed_result->{'error'} eq 'feed request failed [ http 404 ]',
    'feed : an empty failure includes the http status'
);

my $many = '<rss version="2.0"><channel><title>Many</title>';
foreach my $number ( 1 .. 25 ) {
    $many
        .= sprintf
        '<item><title>Linux Unplugged %d</title><guid>episode-%d</guid>'
        . '<link>https://www.jupiterbroadcastin'
        . 'g.com/show/linux-unplugged/%d/</link>'
        . '<pubDate>Mon, %02d Dec 2025 00:00:00 +0000</pubDate>'
        . '<enclosure url="https://example.test/%d.mp3" type="audio/mpeg"/>'
        . '</item>', $number, $number, $number, $number, $number;
}
$many .= '</channel></rss>';
my $newest = $code{'media.feed.parse'}->($many);
ok( @{$newest} == 20 && $newest->[0]{'id'} eq 'I5SXA2LTN5SGKLJSGU',
    'feed : only the newest twenty entries survive' );

foreach my $page (
    'https://www.jupiterbroadcasting.com/live/',
    'https://jupiterstation.live/live',
    'https://extras.show/live/'
) {
    my $media = $code{'media.classify'}->($page);
    ok( defined $media && $media->{'live'}, "classify : live $page" );
}
my $episode_page
    = 'https://www.jupiterbroadcasting.com/show/linux-unplugged/696/';
my $episode = $code{'media.classify'}->($episode_page);
ok( $episode->{'kind'} eq 'video'
        && $episode->{'show'} eq 'linux-unplugged'
        && $episode->{'number'} == 696,
    'classify : episode page keeps show and number'
);
ok( $code{'media.classify'}
        ->('https://www.jupiterbroadcasting.com/show/linux-unplugged/')
        ->{'kind'} eq 'list'
        && $code{'media.classify'}->('https://extras.show/89')->{'kind'} eq
        'video',
    'classify : show lists and extras episodes'
);
foreach my $page (
    'https://jupiterbroadcasting.com.evil.net/live/',
    'https://evil.net/?u=jupiterbroadcasting.com',
    'https://www.jupiterbroadcasting.com/about',
    'https://notwww.jupiterbroadcasting.com/live/',
    'https://extras.show/other'
) {
    ok( !defined $code{'media.classify'}->($page),
        "classify : rejected $page" );
}

my $live_result;
$data{'mpv'}{'audio_only'} = TRUE;
$code{'media.resolve'}->(
    'https://www.jupiterbroadcasting.com/live/',
    sub { $live_result = shift }
);
$code{'plugin.media.jupiterbroadcasting.handler.live'}->(
    {   'ok'      => TRUE,
        'body'    => fixture('jupiter-live.json'),
        'headers' => { 'content-type' => 'application/json; charset=utf-8' },
        'params'  => $requests[-1]{'params'}
    }
);
ok( $live_result->{'kind'} eq 'audio'
        && $live_result->{'url'} =~ m{^https://n12\.radiojar\.com/}
        && $live_result->{'player'} eq 'direct'
        && $live_result->{'live'} eq 'now',
    'live : an audio subname instance selects the json audio stream'
);
$data{'mpv'}{'audio_only'} = FALSE;
$code{'media.resolve'}->(
    'https://www.jupiterbroadcasting.com/live/',
    sub { $live_result = shift }
);
$code{'plugin.media.jupiterbroadcasting.handler.live'}->(
    {   'ok'      => TRUE,
        'body'    => fixture('jupiter-live.json'),
        'headers' => { 'content-type' => 'application/json' },
        'params'  => $requests[-1]{'params'}
    }
);
ok( $live_result->{'kind'} eq 'video'
        && $live_result->{'url'} eq 'https://jupiter-hls.secdn.net/jupiter-ch'
        . 'annel/play/jupiter.smil/playlist.m' . '3u8',
    'live : a video instance selects the fixed redirected hls address'
);

my $episode_553_page
    = 'https://www.jupiterbroadcasting.com/show/linux-unplugged/553/';
my $episode_553 = $code{'media.classify'}->($episode_553_page);
my $matched;
$code{'media.resolve'}->( $episode_553_page, sub { $matched = shift } );
{
    my $item = sub {
        my ( $nr, $length ) = @ARG;
        return
              "<item><title>mix $nr</title>"
            . "<link>https://media.example/mix-$nr</link>"
            . "<guid>mix-$nr</guid><itunes:author>A &amp; B</itunes:author>"
            . "<itunes:duration>$length</itunes:duration>"
            . "<enclosure url=\"https://media.example/$nr.mp3\" length=\"0\""
            . ' type="audio/mpeg" /></item>';
    };
    my $mixes
        = $code{'media.feed.parse'}->( '<?xml version="1.0"?><rss '
            . 'version="2.0" '
            . 'xmlns:itunes="http://www.itunes'
            . '.com/dtds/podcast-1.0.dtd"><cha'
            . 'nnel><title>t</title>'
            . $item->( 1, '75:31' )
            . $item->( 2, '1:02:03' )
            . $item->( 3, '90' )
            . $item->( 4, '' )
            . '</channel></rss>' );
    ok( ref $mixes eq 'ARRAY'
            && join( ' ', map { $ARG->{'length'} // '-' } $mixes->@* ) eq
            '4531 3723 90 -',
        'feed : lengths as m:ss, h:mm:ss and seconds'
    );
    ok( $mixes->[0]{'artist'} eq 'A & B', 'feed : the artist as plain text' );
}

ok( $requests[-1]{'url'} eq
        'https://www.jupiterbroadcasting.com/show/linux-unplugged/553.md'
        && $requests[-1]{'headers'}{'Accept'} eq 'text/markdown',
    'episode : the page markdown is fetched asynchronously'
);
$code{'plugin.media.jupiterbroadcasting.handler.live'}->(
    {   'ok'      => TRUE,
        'status'  => 200,
        'body'    => fixture('jupiter-553.md'),
        'headers' => { 'content-type' => 'text/markdown; charset=utf-8' },
        'params'  => $requests[-1]{'params'}
    }
);
ok( ref $matched eq 'HASH'
        && $matched->{'title'} eq 'Portably Predictable Productivity'
        && $matched->{'url'} =~ m{^https://rss\.art19\.com/episodes/}
        && $matched->{'kind'} eq 'audio'
        && $matched->{'player'} eq 'direct'
        && $matched->{'id'} eq
        'JJUHI5DQOM5C6L3XO53S42TVOBUXIZLSMJZG6YLEMNQXG5DJNZ'
        . 'TS4Y3PNUXXG2DPO4XWY2LOOV4C25LOOBWHKZ3HMVSC6NJVGMXQ'
        && $matched->{'length'} == 4883
        && defined $matched->{'published'}
        && $matched->{'chapters'}[1]{'time'} == 244
        && $matched->{'chapters'}[1]{'title'} eq 'NixCon Approaches!'
        && !defined $code{'media.validate_result'}->($matched),
    'episode : real markdown supplies audio, ntime metadata and chapters'
);
my $missing_audio = $code{'plugin.media.jupiterbroadcasting.feed_results'}->(
    "# Missing audio\n- Episode: 553\n- Date: 2024-03-10\n",
    $episode_553, $episode_553_page
);
ok( $missing_audio->{'error'} =~ m{no audio address},
    'episode : markdown without an audio line fails with its reason' );
my $site = $code{'plugin.media.jupiterbroadcasting.site'}->();
ok( $site->{'show_feeds'}{'linux-unplugged'} eq
        'https://linuxunplugged.com/rss'
        && keys %{ $site->{'show_feeds'} } == 4,
    'list : the site table contains only the four confirmed show feeds'
);
my $show_results;
$code{'media.resolve'}->(
    'https://www.jupiterbroadcasting.com/show/linux-unplugged/',
    sub { $show_results = shift }
);
ok( $requests[-1]{'url'} eq 'https://linuxunplugged.com/rss',
    'list : linux unplugged uses its own feed' );
$code{'media.feed.handler.response'}->(
    {   'ok'      => TRUE,
        'status'  => 200,
        'body'    => $many,
        'headers' => { 'content-type' => 'application/rss+xml' },
        'params'  => $requests[-1]{'params'}
    }
);
ok( ref $show_results eq 'ARRAY'
        && @{$show_results} == 20
        && $show_results->[0]{'page_url'} eq
        'https://www.jupiterbroadcasting.com/show/linux-unplugged/25/',
    'list : show feeds retain twenty entries with canonical episode pages'
);

my $fallback;
my $old_feed_read = $code{'media.feed.read'};
$code{'media.feed.read'} = sub {
    return $_[1]->( { 'error' => 'feed unavailable' } );
};
$code{'media.resolve'}->(
    'https://www.jupiterbroadcasting.com/show/linux-unplugged/',
    sub { $fallback = shift }
);
$code{'plugin.media.jupiterbroadcasting.handler.live'}->(
    {   'ok'      => TRUE,
        'body'    => fixture('jupiter-live.json'),
        'headers' => { 'content-type' => 'application/json' },
        'params'  => $requests[-1]{'params'}
    }
);
ok( ref $fallback eq 'ARRAY'
        && @{$fallback} == 1
        && $fallback->[0]{'url'} eq $episode_page
        && $fallback->[0]{'player'} eq 'ytdl'
        && defined $fallback->[0]{'published'},
    'list : latest episodes are a filtered fallback when the feed fails'
);
$code{'media.feed.read'} = $old_feed_read;

say "media step 4 : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,,,.,..,,..,,...,,.,,.,.,,.,,,,.,,,,,...,..,,...,...,...,...,,,.,,..,,.,,
#U4HKHS5KX5EN37645U2NYZOIOEFPN3Y35F4AWCVAIOQ5PDMFKNZ7C5XSPZ27GMONCSRUJZZ5D4I6A
#\\\|2IOPNGVPBYJTRKWVDHPRGE76HJQ3UQRG75G7XS5VFCG4YEXNH7D \ / AMOS7 \ YOURUM ::
#\[7]O66RPXU4TTFXOO3CQSYQV6OVXOKPYTQHDVDZKZVCKHSODQ5A4QDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
