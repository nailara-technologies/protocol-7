#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use FindBin qw| $RealBin |;
use JSON::XS;
use Crypt::Misc;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );
our %code;
our %data;
our $call;
sub LocalWatcher::w    { return $_[0] }
sub LocalWatcher::data { return $_[0]->{'data'} }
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

$code{'base.log'}             = sub {TRUE};
$code{'base.logs'}            = sub {TRUE};
$code{'base.buffer.add_line'} = sub {TRUE};
$code{'event.add_idle'}       = sub {TRUE};
$code{'base.gen_id'}          = sub {
    my $pending = shift;
    my $id      = 0;
    $id++ while exists $pending->{$id};
    return $id;
};

my @requests;
$code{'clients.https.get'} = sub {
    push @requests, shift;
    return { 'started' => TRUE };
};

load_module($ARG)
    for qw| media.classify media.valid_url media.validate_result media.resolve
    format.json.decode plugin.media.house-mixes.classify
    plugin.media.house-mixes.result plugin.media.house-mixes.resolve
    plugin.media.house-mixes.handler.response |;
load_module($ARG) for qw| base.base32.encode base.base32.decode
    media.native_id_decode media.native_id |;
$code{'base32.encode'} = $code{'base.base32.encode'};
$code{'base32.decode'} = $code{'base.base32.decode'};

my $page           = 'https://www.house-mixes.com/nova/deep-orbit';
my $classification = $code{'media.classify'}->($page);
ok( $classification->{'site'} eq 'house-mixes'
        && $classification->{'kind'} eq 'audio',
    'classify : a mix page is house-mixes audio'
);
ok( $code{'media.classify'}->('https://www.house-mixes.com/nova')->{'kind'}
        eq 'list',
    'classify : an artist page is a list'
);
ok( !defined $code{'media.classify'}
        ->( 'https://www.house-mix' . 'es.com/genres/ambient' )
        && !
        defined $code{'media.classify'}
        ->( 'https://www.house-m' . 'ixes.com/mixes/nova/two' )
        && !
        defined $code{'media.classify'}
        ->( 'https://example.c' . 'om/nova/deep-orbit' )
        && !
        defined $code{'media.classify'}
        ->( 'https://example.c' . 'om/mixes/goa-trance' ),
    'classify : reserved paths and other hosts are not artists'
);
my $genre = $code{'media.classify'}
    ->( 'https://www.house-m' . 'ixes.com/mixes/Goa-Trance' );
ok( $genre->{'kind'} eq 'list'
        && $genre->{'feed'} eq 'https://www.house-mixes.c'
        . 'om/feeds/genre/goa-trance',
    'classify : a genre page is read as its feed'
);
ok( $code{'media.classify'}->( $genre->{'feed'} )->{'site'} eq 'house-mixes',
    'classify : and so is the feed address'
);

foreach
    my $case ( [ '59:30', 3570 ], [ '75:31', 4531 ], [ '2:03:04', 7384 ] ) {
    my $mix = $code{'plugin.media.house-mixes.result'}->(
        { 'length' => $case->[0], 'mp3Url' => 'https://media.example/a.mp3' },
        $classification
    );
    ok( ( $mix->{'length'} // 0 ) == $case->[1],
        "result : a mix of $case->[0]"
    );
}

$ENV{'HTTPS_PROXY'} = 'http://hostile.invalid:8080';
my $result;
$code{'media.resolve'}->( $page, sub { $result = shift } );
ok( @requests == 1
        && $requests[0]->{'url'} eq
        'https://api.house-mixes.com/api/Mixes/nova/deep-orbit'
        && $requests[0]->{'proxy'} eq '',
    'resolve : one api request and environment proxies are ignored'
);
$code{'plugin.media.house-mixes.handler.response'}->(
    {   'ok'      => TRUE,
        'body'    => fixture('house-mixes-mix.json'),
        'headers' => { 'content-type' => 'application/json; charset=utf-8' },
        'params'  => $requests[-1]->{'params'}
    }
);
ok( $result->{'url'} eq 'https://media.house-mixes.exa'
        . 'mple/mixes/nova/deep-orbit.mp3'
        && $result->{'page_url'} eq $page
        && $result->{'title'} eq 'Deep Orbit'
        && $result->{'artist'} eq 'nova'
        && $result->{'length'} == 3723,
    'resolve : saved mix reply returns validated metadata and seconds'
);

my $list_result;
$code{'media.resolve'}
    ->( 'https://www.house-mixes.com/nova', sub { $list_result = shift } );
$code{'plugin.media.house-mixes.handler.response'}->(
    {   'ok'      => TRUE,
        'body'    => fixture('house-mixes-artist.json'),
        'headers' => { 'content-type' => 'application/json' },
        'params'  => $requests[-1]->{'params'}
    }
);
ok( ref $list_result eq 'ARRAY'
        && @{$list_result} == 1
        && $list_result->[0]->{'page_url'} eq
        'https://www.house-mixes.com/nova/deep-orbit',
    'resolve : artist lists keep visible mix page addresses only'
);

my $bad_list = decode_json( fixture('house-mixes-artist.json') );
unshift @{$bad_list},
    {
    'mp3Url'         => 'file:///etc/passwd',
    'identifier'     => 'hostile',
    'artistUsername' => 'nova',
    'name'           => 'Hostile',
    'length'         => '01:13',
    'visible'        => JSON::XS::true
    };
$code{'media.resolve'}
    ->( 'https://www.house-mixes.com/nova', sub { $list_result = shift } );
$code{'plugin.media.house-mixes.handler.response'}->(
    {   'ok'      => TRUE,
        'body'    => encode_json($bad_list),
        'headers' => { 'content-type' => 'application/json' },
        'params'  => $requests[-1]->{'params'}
    }
);
ok( ref $list_result eq 'ARRAY'
        && @{$list_result} == 1
        && $list_result->[0]->{'title'} eq 'Deep Orbit',
    'resolve : one bad artist entry is skipped without failing the list'
);

load_module('content.handler.media_list_reply');
$code{'content.update.send_notifications'} = sub {TRUE};
my $artist_page = 'https://www.house-mixes.com/nova';
%data = (
    'content' => {
        'file_list'      => [$artist_page],
        'file_types'     => { $artist_page => ':waiting:' },
        'type_cache'     => {},
        'zenka_subnames' => {},
        'cfg'            => { 'cache_content_types' => 1 }
    }
);
my $expand_ok = eval {
    $code{'content.handler.media_list_reply'}->(
        bless {
            'data' => {
                'result'  => $list_result,
                'page'    => $artist_page,
                'subname' => 'audio'
            }
        },
        'LocalWatcher'
    );
    1;
};
say "# expansion error : $EVAL_ERROR" if not $expand_ok;
ok( $expand_ok
        && $data{'content'}{'file_list'}->[0] eq
        'https://www.house-mixes.com/nova/deep-orbit',
    'content : successful array replies expand without a hash dereference'
);

load_module('content.cmd.get_list');
$code{'chk-sum.crc.b32'} = sub { return $_[1] };
%data = (
    'content' => {
        'file_list'  => [ 'first.mp4', 'second.mp3', 'third.mp4' ],
        'file_types' => {
            'first.mp4'  => 'video',
            'second.mp3' => 'audio',
            'third.mp4'  => 'video'
        },
        'zenka_subnames' => {},
        'hidden_b32id'   => [],
        'url_flags'      => {}
    }
);
$call = { 'args' => 'video audio' };
my $ordered = $code{'content.cmd.get_list'}->();
ok( $ordered->{'data'} eq "first.mp4\nsecond.mp3\nthird.mp4\n",
    'content : two requested types preserve order without duplicates'
);

sub resolve_hostile {
    my $body = shift;
    my $reply;
    $code{'media.resolve'}->( $page, sub { $reply = shift } );
    $code{'plugin.media.house-mixes.handler.response'}->(
        {   'ok'      => TRUE,
            'body'    => $body,
            'headers' => { 'content-type' => 'application/json' },
            'params'  => $requests[-1]->{'params'}
        }
    );
    return $reply;
}

my $sample = decode_json( fixture('house-mixes-mix.json') );
foreach my $hostile (
    'file:///etc/passwd',
    "https://media.house-mixes.example/mix.mp3\nplaylist-next",
    'edl://segment1,segment2',
    'memory://media-data',
    'https://media.house-mixes.example/mix.mp3 --playlist-next',
    '-playlist-next'
) {
    local $sample->{'mp3Url'} = $hostile;
    my $reply = resolve_hostile( encode_json($sample) );
    ok( $reply->{'error'} eq 'invalid media stream address',
        "hostile : rejected stream address $hostile"
    );
}

my $reply = resolve_hostile('<html>not json</html>');
ok( defined $reply->{'error'}, 'hostile : invalid json is rejected' );
$reply = resolve_hostile( ' ' x 1048577 );
ok( $reply->{'error'} eq 'house-mixes reply exceeds size limit',
    'hostile : oversized replies are rejected' );

$code{'media.resolve'}->( $page, sub { $reply = shift } );
$code{'plugin.media.house-mixes.handler.response'}->(
    {   'ok'      => TRUE,
        'body'    => fixture('house-mixes-mix.json'),
        'headers' => { 'content-type' => 'text/html' },
        'params'  => $requests[-1]->{'params'}
    }
);
ok( $reply->{'error'} eq 'house-mixes reply is not json',
    'hostile : non-json content types are rejected'
);

local $sample->{'mp3Url'}
    = 'https://media.house-mixes.example/mix.mp3?one=1&two=2;download';
$reply = resolve_hostile( encode_json($sample) );
ok( $reply->{'url'} eq $sample->{'mp3Url'},
    'urls : ampersands and semicolons remain legal over json ipc' );

say "media plugins : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,.,,.,,,.,.,..,,...,,..,.,.,..,,..,,...,.,,,..,,...,...,..,,,..,,..,.,,,,,,,
#LXLV6O3MMZNC5AJRN7QM7E2PILTCPRIGCDGSGHSY2P4W32YFNGIQUJ4ZYFRNGK3O2DQC5M77GI7HA
#\\\|PB6UFRWIDN7UXETIJUR4LMEEAPMZCA57NSHQRHARCB65XB2BST2 \ / AMOS7 \ YOURUM ::
#\[7]DRHMMJVPKV7ELEQ6MC2FSDHLC2RINEXJ5FZGBZO5MF7LYS3LDICQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
