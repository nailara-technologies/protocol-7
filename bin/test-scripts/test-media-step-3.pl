#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use FindBin qw| $RealBin |;
use Crypt::Misc;
use Carp ();
$SIG{'__DIE__'} = sub { Carp::confess(@ARG) }
    if $ENV{'DEBUG_MEDIA_STEP_3'};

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

$code{'base.log'}  = sub {TRUE};
$code{'base.logs'} = sub {TRUE};
## no retry rhythm : a capture failure ends at once ##
$code{'base.interval.next'} = sub {undef};
$code{'base.gen_id'}        = sub {
    my $pending = shift;
    my $id      = 0;
    $id++ while exists $pending->{$id};
    return $id;
};
$code{'base.u2n_time'}
    = sub { return int( ( $_[0] - 1023228000 ) * 4200 ) };

load_module($ARG)
    for qw| media.classify media.valid_url media.validate_result media.resolve
    base.reply.mode_text web-browser.media-capture.hosts
    web-browser.media-capture.match plugin.media.rumble.classify
    plugin.media.rumble.resolve plugin.media.rumble.parse_list
    plugin.media.rumble.handler.list_response
    plugin.media.rumble.handler.capture_reply
    plugin.media.rumble.handler.start_reply |;
load_module($ARG) for qw| base.base32.encode base.base32.decode
    media.native_id_decode media.native_id |;
$code{'base32.encode'} = $code{'base.base32.encode'};
$code{'base32.decode'} = $code{'base.base32.decode'};

foreach my $page (
    'https://rumble.com/v6abcde-example-video.html',
    'https://www.rumble.com/v6abcde-example-video.html?u=1'
) {
    my $media = $code{'media.classify'}->($page);
    ok( defined $media
            && $media->{'site'} eq 'rumble'
            && $media->{'kind'} eq 'video'
            && $media->{'id'} eq 'KI3GCYTDMRSQ'
            && $media->{'url'} eq
            'https://rumble.com/v6abcde-example-video.html',
        "classify : canonical video $page"
    );
}
my $embed
    = $code{'media.classify'}->('https://rumble.com/embed/v6abcde/?pub=4');
ok( defined $embed
        && $embed->{'kind'} eq 'video'
        && $embed->{'url'} eq 'https://rumble.com/embed/v6abcde/',
    'classify : an embed is a video with its query dropped'
);
foreach my $page (
    'https://rumble.com/c/example',
    'https://www.rumble.com/c/example/videos',
    'https://rumble.com/c/example/livestreams',
    'https://rumble.com/user/example',
    'https://www.rumble.com/user/example/videos',
    'https://rumble.com/user/example/livestreams'
) {
    my $media = $code{'media.classify'}->($page);
    ok( defined $media
            && $media->{'site'} eq 'rumble'
            && $media->{'kind'} eq 'list',
        "classify : channel list $page"
    );
}
foreach my $page (
    'https://rumble.com/about',
    'https://rumble.com.evil.net/v6abcde-example-video.html',
    'https://evil.net/?u=rumble.com',
    'https://notwww.rumble.com/v6abcde-example-video.html'
) {
    ok( !defined $code{'media.classify'}->($page),
        "classify : rejected $page" );
}

sub fixture {
    my $name = shift;
    my $path = File::Spec->catfile( $root, 'data', 'test-fixtures', 'media',
        $name );
    open my $fh, '<:encoding(UTF-8)', $path or die "cannot read $path";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $body = <$fh>;
    close $fh;
    return $body;
}

ok( ref $code{'base.u2n_time'} eq 'CODE', 'parse : ntime converter loaded' );
my $channel_entries
    = $code{'plugin.media.rumble.parse_list'}
    ->( fixture 'rumble-channel.html' );
my $channel_ok
    = ref $channel_entries eq 'ARRAY'
    && @{$channel_entries} == 4
    && $channel_entries->[0]{'id'} eq 'KI3WU4DRPBRQ'
    && $channel_entries->[0]{'published'} == 3249656692800
    && $channel_entries->[0]{'title'} =~ m{Spiritual Warfare Update};
ok( $channel_ok,
    'parse : channel fixture entries, dates and newest first order' );
ok( $channel_entries->[-1]{'page_url'} eq
        'https://rumble.com/v73ybca-venezuela-and-exopolitics-'
        . 'kerry-cassidy-gene-decode-indigo-angel-typical-sk.html',
    'parse : classic relative links become canonical video addresses'
);
my $user_entries
    = $code{'plugin.media.rumble.parse_list'}->( fixture 'rumble-user.html' );
ok( ref $user_entries eq 'ARRAY'
        && @{$user_entries} == 3
        && $user_entries->[0]{'live'} eq 'none'
        && $user_entries->[-1]{'live'} eq 'now',
    'parse : user fixture entries and live markers'
);
my $relative = <<'HTML';
<div class="videostream thumbnail__grid--item">
<a class="title__link link" href="/v6abcde-relative-title.html?e9s=test">
<h3 class="thumbnail__title">A &amp; B</h3></a>
<time datetime="2026-12-10T12:00:00+01:00"></time>
<a href="https://rumble.com/v6abcde-relative-title.html">duplicate</a>
</div>
HTML
my $relative_entries = $code{'plugin.media.rumble.parse_list'}->($relative);
ok( ref $relative_entries eq 'ARRAY'
        && @{$relative_entries} == 1
        && $relative_entries->[0]{'id'} eq 'KI3GCYTDMRSQ'
        && $relative_entries->[0]{'title'} eq 'A & B'
        && $relative_entries->[0]{'published'} == 3249424080000,
    'parse : relative links, entities, offsets and duplicate ids'
);
my $empty
    = $code{'plugin.media.rumble.parse_list'}->('<main>no videos</main>');
ok( ref $empty eq 'ARRAY' && !@{$empty},
    'parse : an empty page returns an empty entry list' );

my @requests;
$code{'clients.https.get'} = sub { push @requests, shift; return 'request' };
my $list_result;
$code{'media.resolve'}
    ->( 'https://rumble.com/c/example', sub { $list_result = shift } );
ok( @requests == 1 && $requests[0]{'url'} eq 'https://rumble.com/c/example',
    'resolve : one channel page request and no browser capture'
);
$code{'plugin.media.rumble.handler.list_response'}->(
    {   'ok'      => TRUE,
        'body'    => fixture('rumble-channel.html'),
        'headers' => { 'content-type' => 'text/html; charset=UTF-8' },
        'params'  => $requests[0]{'params'}
    }
);
ok( ref $list_result eq 'ARRAY' && @{$list_result} == 4,
    'resolve : channel reply returns the parsed list'
);

my $page  = 'https://rumble.com/v6abcde-example-video.html';
my $m3u8  = 'https://rumble.com/hls-vod/abc/playlist.m3u8?expires=1';
my $mp4   = 'https://cdn.rumble.cloud/abc/video.mp4?expires=1';
my $webm  = 'https://media.rumble.cloud/abc/video.webm';
my $first = $code{'web-browser.media-capture.match'}->( $page, $m3u8 );
ok( defined $first && $first eq $m3u8, 'match : m3u8 is accepted first' );
$first //= $code{'web-browser.media-capture.match'}->( $page, $mp4 );
ok( $first eq $m3u8, 'match : m3u8 wins before a later mp4' );
my $first_mp4 = $code{'web-browser.media-capture.match'}->( $page, $mp4 )
    // $code{'web-browser.media-capture.match'}->( $page, $m3u8 );
ok( $first_mp4 eq $mp4, 'match : the first matching request wins' );
ok( $code{'web-browser.media-capture.match'}->( $page, $webm ) eq $webm,
    'match : webm is accepted on the rumble cloud family'
);

foreach my $uri (
    'https://ads.example.net/playlist.m3u8',
    'https://rumble.com.evil.net/playlist.m3u8',
    'https://evilrumble.cloud/video.mp4'
) {
    ok( !defined $code{'web-browser.media-capture.match'}->( $page, $uri ),
        "match : foreign host ignored $uri" );
}

package FakeTimer;
sub new    { bless { %{ $_[1] }, 'active' => 1 }, $_[0] }
sub cancel { $_[0]{'active'} = 0 }
sub fire   { $_[0]{'cb'}->() }

package main;
my @timers;
my @sent;
$code{'event.add_timer'} = sub {
    my $timer = FakeTimer->new(shift);
    push @timers, $timer;
    return $timer;
};
$code{'protocol-7.route-send'} = sub {
    push @sent, shift;
    return 1;
};

my $result;
$code{'media.resolve'}->( $page, sub { $result = shift } );
ok( @sent == 1
        && $sent[-1]->{'command'} eq 'v7-zenki.start_once'
        && $sent[-1]->{'call_args'}{'args'} eq ':wait-up: '
        . 'web-browser[capture]',
    'resolve : the hidden capture instance is asked for first'
);
$code{'plugin.media.rumble.handler.start_reply'}
    ->( { 'cmd' => 'TRUE', 'params' => $sent[-1]->{'reply'}{'params'} } );
ok( @sent == 2
        && $sent[-1]->{'command'} eq 'web-browser[capture].media-capture'
        && $sent[-1]->{'call_args'}{'args'} eq
        'https://rumble.com/v6abcde-example-video.html',
    'resolve : then one capture request uses the canonical page'
);
my $reply = $sent[-1]->{'reply'};
$code{'plugin.media.rumble.handler.capture_reply'}->(
    {   'cmd'    => 'TRUE',
        'data'   => $m3u8,
        'params' => $reply->{'params'}
    }
);
ok( ref $result eq 'HASH'
        && $result->{'url'} eq $m3u8
        && $result->{'player'} eq 'direct'
        && $result->{'kind'} eq 'video'
        && !keys %{ $data{'plugin'}{'media'}{'rumble'}{'pending'} },
    'resolve : a fresh capture succeeds with direct playback and no cache'
);

undef $result;
$code{'media.resolve'}->( $page, sub { $result = shift } );
$timers[-1]->fire;
ok( $result->{'error'} eq 'rumble capture reply timed out'
        && !keys %{ $data{'plugin'}{'media'}{'rumble'}{'pending'} },
    'resolve : a missing capture reply has a bounded timeout'
);

undef $result;
$code{'media.resolve'}->( $page, sub { $result = shift } );
$reply = $sent[-1]->{'reply'};
$code{'plugin.media.rumble.handler.capture_reply'}->(
    {   'cmd'       => 'FALSE',
        'call_args' => { 'args' => 'media capture timed out [ no stream ]' },
        'params'    => $reply->{'params'}
    }
);
ok( $result->{'error'} =~ m{rumble capture failed \[ media capture timed out}
        && !keys %{ $data{'plugin'}{'media'}{'rumble'}{'pending'} },
    'resolve : a refused capture keeps its reason'
);

undef $result;
local $code{'protocol-7.route-send'} = sub { return 0 };
$code{'media.resolve'}->( $page, sub { $result = shift } );
ok( $result->{'error'} =~ m{could not ask for web-browser\[capture\]}
        && !$timers[-1]->{'active'},
    'resolve : an unreachable v7-zenki fails and cancels its timer'
);

undef $result;
local $code{'protocol-7.route-send'} = sub { push @sent, shift; return 1 };
$code{'media.resolve'}->( $page, sub { $result = shift } );
$code{'plugin.media.rumble.handler.start_reply'}->(
    {   'cmd'       => 'FALSE',
        'call_args' => { 'args' => 'no such zenka in setup' },
        'params'    => $sent[-1]->{'reply'}{'params'}
    }
);
ok( $result->{'error'}
        =~ m{web-browser\[capture\] did not start \[ no such zenka}
        && !$timers[-1]->{'active'}
        && !keys %{ $data{'plugin'}{'media'}{'rumble'}{'pending'} },
    'resolve : a failed instance start keeps its reason'
);

say "media step 3 : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,,.,,.,,.,.,..,,,,.,,.,,,..,...,.,,,..,,,..,..,,...,...,...,...,..,,,,.,,,,,
#6E2GKURBWWVS2OSZUCW4EGRMU2X4RKPNCHADLROHYIU6527PVIRJD4A4H2K5ULTINXKDRHWJLGSM2
#\\\|FVVQYLPGUSDQXSE4VXO43YUTHBHISPCC5M7ROAO36O7CIBHC4GS \ / AMOS7 \ YOURUM ::
#\[7]ATRK5QBJWANQAFZFSTI7HGNBIVYT6DOVXRZV7ELEMV2UL4LQX4DY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
