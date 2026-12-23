#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use Carp       ();
$SIG{'__DIE__'} = sub { Carp::confess(@ARG) }
    if $ENV{'DEBUG_MEDIA_STEP_5'};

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

package FakeTimer;
sub new    { bless { %{ $_[1] }, 'active' => 1 }, $_[0] }
sub cancel { $_[0]{'active'} = 0 }

package main;
my @timers;
my @logs;
my @sent;
my @ticker_sent;
my @visits;
my $now = 10000000000;
$code{'base.ntime'} = sub { return $now };
$code{'base.time'}  = sub { return 1023228000 + $now / 4200 };
$code{'base.n2u_time'}
    = sub { return 1023228000 + $ARG[0] / 4200 };
$code{'base.ntime.delta_seconds'}
    = sub { return ( $_[1] - $_[0] ) / 4200 };
$code{'base.log'}                 = sub { push @logs, $_[1]; return TRUE };
$code{'base.cfg_bool'}            = sub { return $_[0] ? TRUE : FALSE };
$code{'event.add_timer'}          = sub { return FakeTimer->new(shift) };
$code{'file.zenka_dir.data_path'} = sub { return $data{'acquire'}{'tmp'} };
$code{'file.make_path'}           = sub { return TRUE };
$code{'file.write'}               = sub {
    my ( $path, $body ) = @ARG;
    open my $fh, '>:encoding(UTF-8)', $path or return FALSE;
    print {$fh} $body;
    close $fh or return FALSE;
    return TRUE;
};
$code{'file.read'} = sub {
    my $path = shift;
    open my $fh, '<:encoding(UTF-8)', $path or return undef;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $body = <$fh>;
    close $fh;
    return $body;
};
$code{'acquire.transcript.queue'} = sub { return TRUE };
$code{'acquire.backfill.collect'} = sub { return TRUE };
$code{'acquire.ticker.infer'}     = sub { return TRUE };
$code{'media.classify'}           = sub {
    my $url = shift;
    return { 'site' => 'test', 'kind' => 'video' } if $url =~ m{/video$};
    return { 'site' => 'test', 'kind' => 'list' };
};
$code{'media.resolve'} = sub {
    my ( $url, $callback ) = @ARG;
    push @visits, { 'url' => $url, 'callback' => $callback };
    return TRUE;
};
$code{'protocol-7.route-send'} = sub {
    my $call = shift;
    if ( $call->{'command'} =~ m{^ticker\.} ) {
        push @ticker_sent, $call;
    } else {
        push @sent, $call;
    }
    return TRUE;
};

load_module($ARG)
    for qw| base.format.inline-nested.encode base.format.inline-nested.decode
    base.interval.next base.interval.rhythm.non-linear base.reply.mode_text
    acquire.record.encode acquire.record.decode acquire.records.save
    acquire.records.load acquire.channel.find acquire.seen.add acquire.schedule
    acquire.visit.request acquire.visit.channel acquire.pump acquire.visit.reply
    acquire.deliver acquire.delivery.reply acquire.ticker.text
    acquire.ticker.update acquire.ticker.flush
    acquire.cmd.channel-add acquire.cmd.channel-remove acquire.cmd.channels
    acquire.cmd.seen-clear acquire.cmd.visit |;
$code{'format.inline-nested.encode'}
    = $code{ 'base.format.inli' . 'ne-nested.encode' };
$code{'format.inline-nested.decode'}
    = $code{ 'base.format.inli' . 'ne-nested.decode' };

$data{'acquire'}{'tmp'} = tempdir(
    'p7-media-step-5-XXXXXX',
    TMPDIR  => 1,
    CLEANUP => 1
);
$data{'acquire'}{'channels_path'}     = "$data{'acquire'}{'tmp'}/channels.p7";
$data{'acquire'}{'cfg'}{'seen_limit'} = 500;
$data{'acquire'}{'channels'}          = {};
$data{'acquire'}{'visiting'}          = {};
$data{'acquire'}{'visit_queue'}       = [];
$data{'acquire'}{'active_visits'}     = 0;
$data{'base'}{'interval'}{'cfg'}{'type'}{'acquire-channel'} = {
    'start'      => 780,
    'factor'     => 2,
    'cap'        => 14400,
    'cap_jitter' => 0,
    'harmonic'   => 0
};

sub entry {
    my ( $id, $published ) = @ARG;
    return {
        'id'        => $id,
        'page_url'  => "https://example.test/$id",
        'title'     => "title $id",
        'published' => $published
    };
}

sub finish_visit {
    my $reply = shift;
    my $visit = shift @visits // die 'no pending visit';
    $visit->{'callback'}->($reply);
}

my $address = 'https://example.test/show';
$call = { 'args' => "$address show one" };
my $reply = $code{'acquire.cmd.channel-add'}->();
ok( $reply->{'mode'} eq 'true' && @visits == 1,
    'add : a list kind starts its baseline visit'
);
$call  = { 'args' => 'https://example.test/video' };
$reply = $code{'acquire.cmd.channel-add'}->();
ok( $reply->{'mode'} eq 'false'
        && $reply->{'data'} =~ m{media kind is video, expected list},
    'add : another media kind is refused with its reason'
);
finish_visit( [ entry( 'old-2', 20 ), entry( 'old-1', 10 ) ] );
ok( join( ' ', @{ $data{'acquire'}{'channels'}{$address}{'seen'} } ) eq
        'old-2 old-1'
        && !@{ $data{'acquire'}{'channels'}{$address}{'queue'} }
        && !@sent,
    'baseline : current entries become seen without delivery'
);

$code{'acquire.visit.request'}->( $data{'acquire'}{'channels'}{$address} );
finish_visit(
    [ entry( 'new-3', 30 ), entry( 'old-2', 20 ), entry( 'new-2', 20 ) ] );
ok( @sent == 1
        && $sent[0]{'call_args'}{'args'} eq 'https://example.test/new-2',
    'differential : only new ids are delivered oldest first'
);
$code{'acquire.delivery.reply'}
    ->( { 'cmd' => 'TRUE', 'params' => $sent[0]{'reply'}{'params'} } );
ok( @sent == 2
        && $sent[1]{'call_args'}{'args'} eq 'https://example.test/new-3',
    'differential : acceptance advances to the next new id'
);
$code{'acquire.delivery.reply'}
    ->( { 'cmd' => 'TRUE', 'params' => $sent[1]{'reply'}{'params'} } );
ok( !@{ $data{'acquire'}{'channels'}{$address}{'queue'} }
        && $data{'acquire'}{'channels'}{$address}{'seen'}[0] eq 'new-3',
    'delivery : accepted ids leave the queue and become seen'
);

$code{'acquire.visit.request'}->( $data{'acquire'}{'channels'}{$address} );
finish_visit( [ entry( 'new-4', 40 ), entry( 'new-3', 30 ) ] );
$code{'acquire.delivery.reply'}->(
    {   'cmd'       => 'FALSE',
        'call_args' => { 'args' => 'content is offline' },
        'params'    => $sent[-1]{'reply'}{'params'}
    }
);
ok(
    (   @{ $data{'acquire'}{'channels'}{$address}{'queue'} } == 1
            && !grep { $ARG eq 'new-4' }
            @{ $data{'acquire'}{'channels'}{$address}{'seen'} }
    ),
    'delivery : refusal keeps the entry queued and unseen'
);
$code{'acquire.visit.request'}->( $data{'acquire'}{'channels'}{$address} );
finish_visit( [ entry( 'new-4', 40 ), entry( 'new-3', 30 ) ] );
ok( @{ $data{'acquire'}{'channels'}{$address}{'queue'} } == 1 && @sent == 4,
    'delivery : the next visit retries without duplicating the queue'
);
$code{'acquire.delivery.reply'}
    ->( { 'cmd' => 'TRUE', 'params' => $sent[-1]{'reply'}{'params'} } );

my $bounded = { 'seen' => [] };
$code{'acquire.seen.add'}->( $bounded, "id-$ARG" ) foreach 1 .. 505;
ok( @{ $bounded->{'seen'} } == 500
        && $bounded->{'seen'}[0] eq 'id-505'
        && $bounded->{'seen'}[-1] eq 'id-6',
    'seen : only the newest five hundred ids remain'
);

my $channel     = $data{'acquire'}{'channels'}{$address};
my $quiet_delay = $code{'acquire.schedule'}->( $channel, FALSE );
my $next_quiet  = $code{'acquire.schedule'}->( $channel, FALSE );
ok( $next_quiet > $quiet_delay,
    'rhythm : quiet channels slow down through base.interval.next' );
$code{'acquire.visit.request'}->($channel);
finish_visit( { 'error' => 'temporary failure' } );
my $backoff   = $channel->{'interval'}{'last'};
my $log_count = grep {m{temporary failure}} @logs;
$code{'acquire.visit.request'}->($channel);
finish_visit( { 'error' => 'temporary failure' } );
ok( $channel->{'interval'}{'last'} > $backoff
        && grep( {m{temporary failure}} @logs ) == $log_count,
    'failure : the same state backs off and repeats no reason log'
);

$channel->{'queue'} = [ entry( 'pending', 50 ) ];
$channel->{'seen'}  = [qw| newest older |];
$code{'acquire.records.save'}->();
$code{'acquire.records.load'}->();
my $loaded = $data{'acquire'}{'channels'}{$address};
ok( defined $loaded
        && $loaded->{'label'} eq 'show one'
        && $loaded->{'target'} eq 'content',
    'records : native channel identity and target round trip'
);
ok( join( ' ', @{ $loaded->{'seen'} } ) eq 'newest older'
        && $loaded->{'queue'}[0]{'id'} eq 'pending',
    'records : seen ids and pending queue round trip'
);
ok( $loaded->{'interval'}{'last'} eq $channel->{'interval'}{'last'},
    'records : interval state round trip' );
$loaded->{'queue'}           = [];
$data{'acquire'}{'channels'} = { $address => $loaded };
$loaded->{'next_visit'}      = $now + 42000000;

my @extra = map {
    my $url = "https://example.test/show-$ARG";
    $data{'acquire'}{'channels'}{$url} = {
        'address'     => $url,
        'label'       => $url,
        'target'      => 'content',
        'kind'        => 'list',
        'site'        => 'test',
        'seen'        => [],
        'queue'       => [],
        'initialized' => TRUE,
        'interval'    => {}
    };
    $data{'acquire'}{'channels'}{$url};
} 1 .. 3;
@visits = ();
$code{'acquire.visit.request'}->($ARG) foreach @extra;
ok( @visits == 2 && $data{'acquire'}{'active_visits'} == 2,
    'pump : no more than two channel visits run at once'
);
finish_visit( { 'error' => 'done' } );
ok( @visits == 2
        && !@{ $data{'acquire'}{'visit_queue'} }
        && $data{'acquire'}{'active_visits'} == 2,
    'pump : a finished turn admits exactly one waiting channel'
);

load_module('media.classify');
load_module('plugin.media.feed.classify');
my $feed = $code{'media.classify'}->('https://example.test/show/rss');
ok( defined $feed && $feed->{'kind'} eq 'list' && $feed->{'site'} eq 'feed',
    'feeds : a direct feed address is an acquire list kind' );
load_module('plugin.media.feed.resolve');
$code{'media.feed.read'} = sub {
    my ( $url, $callback ) = @ARG;
    $callback->( [ entry( 'feed-entry', 60 ) ] );
    return TRUE;
};
my $feed_result;
$code{'plugin.media.feed.resolve'}
    ->( $feed->{'url'}, $feed, sub { $feed_result = shift } );
ok( ref $feed_result eq 'ARRAY' && $feed_result->[0]{'id'} eq 'feed-entry',
    'feeds : direct lists use the shared asynchronous feed reader'
);

local $code{'media.classify'} = sub {
    my $url = shift;
    return { 'site' => 'feed', 'kind' => 'list', 'url' => $url }
        if $url =~ m{/rss$};
    return { 'site' => 'test', 'kind' => 'list', 'url' => $url };
};
my %label_cases = (
    'https://www.youtube.com/@JeffMaraPodcast'   => 'JeffMaraPodcast',
    'https://rumble.com/c/TypicalSkepticPodcast' => 'TypicalSkepticPodcast',
    'https://rumble.com/user/RonGibsonChannel'   => 'RonGibsonChannel',
    'https://jupiterbroadcasting.com/show/linux-unplugged/' =>
        'linux-unplugged',
    'https://www.example.test/show/rss' => 'example.test'
);
foreach my $url ( sort keys %label_cases ) {
    $call  = { 'args' => $url };
    $reply = $code{'acquire.cmd.channel-add'}->();
    ok( $reply->{'mode'} eq 'true'
            && $data{'acquire'}{'channels'}{$url}{'label'} eq
            $label_cases{$url},
        "label : $label_cases{$url} comes from its own address"
    );
}
foreach my $suffix ( '-2', '-3' ) {
    my $url = "https://rumble.com/c/TypicalSkepticPodcast/videos?copy="
        . ( $suffix || 'base' );
    $call  = { 'args' => $url };
    $reply = $code{'acquire.cmd.channel-add'}->();
    ok( $data{'acquire'}{'channels'}{$url}{'label'} eq
            "TypicalSkepticPodcast$suffix",
        "label : collision suffix ${\( $suffix || 'base' )}"
    );
}
foreach my $site (qw| youtube jupiterbroadcasting rumble |) {
    my $url = "https://listing.test/$site";
    $data{'acquire'}{'channels'}{$url} = {
        'label' => $site,
        'kind'  => 'list',
        'site'  => $site,
        'seen'  => [],
        'queue' => []
    };
}
$reply = $code{'acquire.cmd.channels'}->();
ok( $reply->{'data'}        =~ m{youtube \[ list / yt \]}
        && $reply->{'data'} =~ m{jupiterbroadcasting \[ list / jb \]}
        && $reply->{'data'} =~ m{rumble \[ list / rumble \]},
    'channels : youtube and jupiter site names use short forms'
);

$data{'acquire'}{'channels'} = {
    $address => {
        'address'        => $address,
        'label'          => 'show one',
        'target'         => 'content',
        'seen'           => [],
        'queue'          => [],
        'new'            => [],
        'initialized'    => TRUE,
        'failure_streak' => 0,
        'interval'       => {}
    }
};
my $notice_channel = $data{'acquire'}{'channels'}{$address};
delete $data{'acquire'}{'ticker'}{'last_text'};
@ticker_sent                           = ();
$notice_channel->{'new'}               = [ entry( 'single', 70 ) ];
$data{'acquire'}{'ticker'}{'presence'} = {
    'running'     => TRUE,
    'check_after' => 9_000_000_000
};
$code{'acquire.ticker.update'}->();
$code{'acquire.ticker.flush'}->();
ok( @ticker_sent == 1
        && $ticker_sent[-1]{'call_args'}{'args'} eq
        'acquire acquire :. new : show one : title single : 28d .:',
    'ticker : one new entry shows its short title'
);
$code{'acquire.ticker.update'}->();
$code{'acquire.ticker.flush'}->();
ok( @ticker_sent == 1, 'ticker : unchanged text is not sent again' );

$notice_channel->{'new'}   = [ entry( 'first', 71 ), entry( 'second', 72 ) ];
$notice_channel->{'queue'} = [ entry( 'waiting', 73 ) ];
my $other_address = 'https://example.test/other';
$data{'acquire'}{'channels'}{$other_address} = {
    'address' => $other_address,
    'label'   => 'other show',
    'seen'    => [],
    'queue'   => [],
    'new'     => [ entry( 'other-new', 74 ) ]
};
$code{'acquire.ticker.update'}->();
$code{'acquire.ticker.flush'}->();
ok( $ticker_sent[-1]{'call_args'}{'args'} eq
        'acquire acquire :. new : other show : title other-new : 28d .:. '
        . 'show one : title first : 28d .:. show one : title second : '
        . '28d .:. waiting : 1 for content .:',
    'ticker : several channels and waiting entries have the fixed shape'
);
$data{'acquire'}{'channels'}{$other_address}{'new'} = [];
$notice_channel->{'queue'} = [];
$code{'acquire.ticker.update'}->();
$code{'acquire.ticker.flush'}->();
ok( $ticker_sent[-1]{'call_args'}{'args'} !~ m{waiting},
    'ticker : waiting is left out at zero' );

$call = {};
my $channels_reply = $code{'acquire.cmd.channels'}->();
ok( $channels_reply->{'data'} =~ m{acquire\.seen-clear[^\n]*\z},
    'channels : seen-clear is mentioned last only while entries are new'
);
$reply = $code{'acquire.cmd.seen-clear'}->();
$code{'acquire.ticker.flush'}->();
ok( $reply->{'mode'} eq 'true'
        && !@{ $notice_channel->{'new'} }
        && $ticker_sent[-1]{'command'} eq 'ticker.status-clear',
    'seen-clear : new counts reset and an empty status line clears'
);
$channels_reply = $code{'acquire.cmd.channels'}->();
ok( $channels_reply->{'data'} !~ m{acquire\.seen-clear},
    'channels : seen-clear is omitted without new entries'
);
$code{'acquire.ticker.update'}->();
$code{'acquire.ticker.flush'}->();
my $clear_count = scalar @ticker_sent;
ok( ( grep { $ARG->{'command'} eq 'ticker.status-clear' } @ticker_sent ) == 1
        && @ticker_sent == $clear_count,
    'ticker : an already clear line is not cleared again'
);

@visits                           = ();
$data{'acquire'}{'channels'}      = { $address => $notice_channel };
$data{'acquire'}{'visit_queue'}   = [];
$data{'acquire'}{'visiting'}      = {};
$data{'acquire'}{'active_visits'} = 0;
my $failure_count = scalar @ticker_sent;
foreach my $visit_number ( 1 .. 3 ) {
    $code{'acquire.visit.request'}->($notice_channel);
    finish_visit( { 'error' => 'offline' } );
    ok( @ticker_sent == $failure_count,
        "ticker : failed visit $visit_number stays quiet before three" )
        if $visit_number < 3;
}
$code{'acquire.ticker.flush'}->();
ok( $ticker_sent[-1]{'call_args'}{'args'} eq
        'acquire acquire :. failing : show one .:',
    'ticker : the third consecutive failed visit reports the channel'
);

say "media step 5 : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,,,,,.,.,.,.,...,,..,.,,,.,,,.,.,..,,,,.,..,,...,...,...,..,,,,,,,,.,,.,,
#YBITQE7HXL73NM22WOJYX2ZXKP6XOTCQJWG7U5R3LOJXWGPWW3J7AWNY2ZLXKLDIBBTTLJ3PNDARI
#\\\|QIC2DJH77YWJ4JCX6JUO3TWFOFSSYBZZQ4DYUZ27JJP7YPYCNYU \ / AMOS7 \ YOURUM ::
#\[7]WHL6TA2INPR3UK6UG745VED55GCV3VH4UKVLE45SFI7B27EELOBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
