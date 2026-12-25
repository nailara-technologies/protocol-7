#!/usr/bin/perl
## [:< ##
## standalone select-image api and viewer routing tests [ no zenka ] ##

use v5.32;
use strict;
use warnings;
use English               qw| -no_match_vars |;
use open                  qw| :encoding(UTF-8) |;
use Cwd                   qw| abs_path |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $Bin |;
use JSON::PP              qw| encode_json decode_json |;
use URI::Escape           qw| uri_escape_utf8 |;
use HTTP::Request::Common ();
use constant { TRUE => 5, FALSE => 0 };    ## as bin/Protocol-7 ##

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data );

sub load_module {
    my $name = shift;
    my $path = "$root/src/$name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    my $prefix = $name =~ m|\.cmd\.| ? "my \$call = shift;\n" : '';
    my $cref   = eval "sub {\n$prefix$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
    return $cref;
}

load_module($ARG) for qw|
    invoke-web.ref.upload
    invoke-web.cmd.select-image
    invoke-web.select_image.reply
    invoke-web.select_image.board_state
    invoke-web.handler.select_image_resolve
    invoke-web.handler.select_image_boards
    invoke-web.handler.select_image_board_created
    invoke-web.handler.select_image_ref_read
    invoke-web.handler.select_image_done
    viewer.session.item-at
    viewer.session.action
    viewer.parent.key-decide
    viewer.window.key-press
    opencv.viewer.action
    |;

my $ref_upload = $code{'invoke-web.ref.upload'};
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @_;
    if ($condition) {
        $pass++;
        print "ok     - $label\n";
    } else {
        $fail++;
        print "NOT OK - $label\n";
    }
}

my @requests;
my @replies;
my @uploads;
my $saved_state;
my $mock = { 'boards' => [] };
$code{'base.callback.cmd_reply'} = sub {
    push @replies, [ $_[0], $_[1] ];
    return TRUE;
};
$code{'base.perlmod.autoload'} = sub { return TRUE };
$code{'base.gen_id'}           = sub { return '1234567890' };
$code{'base.ntime'}            = sub { return 2455747200000 };
$code{'invoke-web.state_name'} = sub { return 'state/select-image-test' };
$code{'file.zenka_dir.load'}   = sub {
    return defined $saved_state ? \$saved_state : undef;
};
$code{'file.zenka_dir.write'} = sub {
    $saved_state = ${ $_[1] };
    return length $saved_state;
};
$code{'format.json.encode'}    = sub { return encode_json( $_[0] ) };
$code{'format.json.decode'}    = sub { return decode_json( $_[0] ) };
$code{'invoke-web.ref.upload'} = sub {
    push @uploads, [@_];
    my $upload = {
        'ok'     => TRUE,
        'status' => '201 Created',
        'data'   => {
            'image_name' => 'uploaded.png',
            'width'      => 128,
            'height'     => 96,
        },
    };
    @{$upload}{qw| ok status data |} = ( FALSE, 'Connection refused', '' )
        if $mock->{'upload_offline'};
    if ( defined $_[2] ) {
        $code{ $_[2] }->(
            {   'ok'     => $upload->{'ok'},
                'status' => $upload->{'status'},
                'data'   => $upload->{'data'},
                'params' => $_[3],
            }
        );
        return TRUE;
    }
    return $upload;
};

$code{'invoke-web.api_async'} = sub {
    my ( $method, $path, $payload, $handler, $params ) = @_;
    push @requests,
        {
        'method'  => $method,
        'path'    => $path,
        'payload' => $payload,
        'handler' => $handler,
        'params'  => $params,
        };
    my ( $ok, $status, $data ) = ( TRUE, 200, {} );
    if ( $mock->{'offline'} ) {
        ( $ok, $status, $data ) = ( FALSE, 'Connection refused', '' );
    } elsif ( $method eq 'GET' and $path eq '/api/v1/images/i/known.png' ) {
        $data
            = { 'image_name' => 'known.png', 'width' => 64, 'height' => 32 };
    } elsif ( $method eq 'GET' and $path eq '/api/v1/images/i/unknown.png' ) {
        ( $ok, $status, $data ) = ( FALSE, 404, {} );
    } elsif ( $method eq 'GET' and $path eq '/api/v1/boards/?all=1' ) {
        $data = $mock->{'boards'};
    } elsif ( $method eq 'POST'
        and $path =~ m|^/api/v1/boards/\?board_name=| ) {
        my $board = {
            'board_id'   => 'board-created',
            'board_name' => 'references',
        };
        push @{ $mock->{'boards'} }, $board;
        ( $status, $data ) = ( 201, $board );
    } elsif ( $method eq 'POST' and $path eq '/api/v1/board_images/' ) {
        ( $status, $data ) = ( 201, { 'added_images' => [] } );
    } elsif ( $method eq 'POST' and $path eq '/api/v1/images/star' ) {
        $data = { 'starred_images' => [] };
    } elsif ( $method eq 'GET'
        and $path =~ m|client_state/default/get_by_key| ) {
        $data = encode_json( encode_json( $mock->{'ref_state'} ) );
    } elsif ( $method eq 'POST'
        and $path =~ m|client_state/default/set_by_key| ) {
        $mock->{'written_ref_state'} = $payload;
        $data = encode_json($payload);
    } else {
        ( $ok, $status, $data ) = ( FALSE, 599, 'unexpected mock request' );
    }
    $code{$handler}->(
        {   'ok'     => $ok,
            'status' => $status,
            'data'   => $data,
            'params' => $params,
        }
    );
    return TRUE;
};

sub select_image {
    my ( $input, $action ) = @_;
    @replies = ();
    my $result = $code{'invoke-web.cmd.select-image'}->(
        {   'reply_id' => 'reply-test',
            'args'     => defined $action ? "$input $action" : $input,
        }
    );
    return ( $result, $replies[0][1] // {} );
}

my $known_dto = {
    'image_name' => 'known.png',
    'width'      => 64,
    'height'     => 32,
};
my ( $result, $reply ) = select_image('known.png');
ok( $result->{'mode'} eq 'deferred'
        && $reply->{'mode'} eq 'true'
        && $reply->{'data'} =~ m|references|
        && @uploads == 0,
    'known image name links without upload and uses the reference board'
);
ok( join( ' ', map { $_->{'method'} . ' ' . $_->{'path'} } @requests ) eq
        'GET /api/v1/images/i/known.png GET /api/v1/boards/?all=1 POST '
        . '/api/v1/boards/?board_name=references POST '
        . '/api/v1/board_images/',
    'missing reference board is looked up and created once'
);
ok( $saved_state        =~ m|^format = invoke-web-select-image-boards-v1$|m
        && $saved_state =~ m|^board-created\treferences$|m
        && $saved_state !~ m|^\s*[\{\[]|m,
    'created board id persists in native invoke-web state'
);

@requests = ();
( $result, $reply ) = select_image('known.png');
ok( @requests == 2
        && $requests[1]{'path'} eq '/api/v1/board_images/'
        && $requests[1]{'payload'}{'board_id'} eq 'board-created'
        && $reply->{'mode'} eq 'true',
    'second selection reuses the cached board id without lookup or create'
);

$mock->{'boards'} = [
    { 'board_id' => 'board-existing', 'board_name' => 'Existing Board' } ];
@requests = ();
( $result, $reply ) = select_image( 'known.png', ':board:Existing Board' );
ok( join( ' ', map { $_->{'path'} } @requests ) eq
        '/api/v1/images/i/known.png '
        . '/api/v1/boards/?all=1 /api/v1/board_images/'
        && $requests[2]{'payload'}{'board_id'} eq 'board-existing'
        && $reply->{'data'} =~ m|Existing Board|,
    'named board is found by exact name before any create'
);

my $scratch = tempdir(
    'protocol-7-select-image-test-XXXXXX',
    TMPDIR  => 1,
    CLEANUP => 1
);
my $unknown = "$scratch/unknown.png";
open( my $image_fh, '>', $unknown ) or die "cannot create mock image";
print {$image_fh} 'mock';
close $image_fh;
@requests = ();
( $result, $reply ) = select_image($unknown);
ok( @uploads == 1
        && $uploads[0][0] eq $unknown
        && $uploads[0][2] eq 'invoke-web.handler.select_image_resolve'
        && $requests[-1]{'payload'}{'image_name'} eq 'uploaded.png'
        && $reply->{'mode'} eq 'true',
    'unknown image uploads and applies the action to the returned image name'
);
$mock->{'upload_offline'} = TRUE;
@requests                 = ();
@uploads                  = ();
( $result, $reply ) = select_image($unknown);
ok( @uploads == 1
        && $reply->{'mode'} eq 'false'
        && $reply->{'data'} =~ m|not running or unavailable|
        && $reply->{'data'} =~ m|no start attempted|,
    'an offline upload returns a clear refusal without starting invoke.ai'
);
$mock->{'upload_offline'} = FALSE;

@requests = ();
( $result, $reply ) = select_image( 'known.png', ':star:' );
ok( $requests[-1]{'path'} eq '/api/v1/images/star'
        && join( ',', @{ $requests[-1]{'payload'}{'image_names'} } ) eq
        'known.png'
        && $reply->{'data'} eq 'starred known.png',
    'star action posts the resolved image name list'
);

$mock->{'ref_state'} = {
    'entities' => [
        {   'id'        => 'reference_image:abcdefghij',
            'isEnabled' => JSON::PP::true,
            'config'    => {
                'type'  => 'ip_adapter',
                'image' => {
                    'original' => {
                        'image' => {
                            'image_name' => 'old.png',
                            'width'      => 10,
                            'height'     => 20,
                        },
                    },
                },
                'model'  => { 'key' => 'model-key', 'base' => 'sdxl' },
                'weight' => 0.5,
            },
        },
    ],
};
@requests = ();
( $result, $reply ) = select_image( 'known.png', ':ref:' );
my $written   = decode_json( $mock->{'written_ref_state'} // '{}' );
my $new_entry = $written->{'entities'}[-1] // {};
my $new_image = $new_entry->{'config'}->{'image'}->{'original'}->{'image'}
    // {};
ok( $requests[-1]{'path'} =~ m|set_by_key\?key=refImages|
        && $written->{'entities'}->@* == 2
        && $new_entry->{'id'} eq 'reference_image:1234567890'
        && $new_entry->{'config'}{'model'}{'key'} eq 'model-key'
        && $new_image->{'image_name'} eq 'known.png'
        && $new_image->{'width'} == 64
        && $new_image->{'height'} == 32
        && $written->{'entities'}[0]{'id'} eq 'reference_image:abcdefghij',
    'reference action clones the existing entry shape and appends it'
);
ok( $reply->{'mode'} eq 'true'
        && $reply->{'data'} =~ m|reload the invoke.ai ui|,
    'reference reply explains that a ui reload shows the addition'
);

$mock->{'offline'} = TRUE;
@requests          = ();
@uploads           = ();
( $result, $reply ) = select_image( 'known.png', ':star:' );
ok( @requests == 1
        && @uploads == 0
        && $reply->{'mode'} eq 'false'
        && $reply->{'data'} =~ m|not running or unavailable|
        && $reply->{'data'} =~ m|no start attempted|,
    'offline invoke.ai returns a clear refusal without starting anything'
);
$mock->{'offline'} = FALSE;

my $uuid = '12345678-1234-4abc-8def-1234567890ab';
$data{'viewer.sessions'}{'KEY'} = {
    'route'         => 'opencv.viewer.action',
    'current-index' => 0,
    'items'         => [
        {   'path'          => '/tmp/thumbnail.webp',
            'original-path' => "/outputs/images/$uuid.png",
        },
        { 'path' => '/tmp/not-invoke.png' },
        { 'path' => "/backup/images/$uuid.png" },
        {   'path'          => '/var/protocol-7/opencv/faces/crop.png',
            'original-path' => "/outputs/images/$uuid.png",
            'crop-checksum' => 'A' x 77,
        },
    ],
};
my @parent_actions;
$code{'viewer.parent.action'} = sub {
    push @parent_actions, [ $_[0], $_[1] ];
    return { 'mode' => 'true', 'data' => 'routed' };
};
my $invoke_reply = $code{'viewer.parent.key-decide'}->( 'KEY', 'invoke' );
ok( $invoke_reply->{'mode'} eq 'true'
        && @parent_actions == 1
        && $parent_actions[0][0] eq 'opencv.viewer.action KEY 0 invoke',
    'invoke key forwards an invoke output through the viewer action route'
);
$data{'viewer.sessions'}{'KEY'}{'current-index'} = 1;
my $ignored = $code{'viewer.parent.key-decide'}->( 'KEY', 'invoke' );
ok( $ignored->{'mode'} eq 'false'
        && $ignored->{'data'} eq 'not an invoke image or crop'
        && @parent_actions == 1,
    'invoke key is ignored for a non-invoke item'
);
$data{'viewer.sessions'}{'KEY'}{'current-index'} = 2;
$invoke_reply = $code{'viewer.parent.key-decide'}->( 'KEY', 'invoke' );
ok( $invoke_reply->{'mode'} eq 'true' && @parent_actions == 2,
    'invoke key also accepts a matching shown backup path'
);
$data{'viewer.sessions'}{'KEY'}{'current-index'} = 3;
$invoke_reply = $code{'viewer.parent.key-decide'}->( 'KEY', 'invoke' );
ok( $invoke_reply->{'mode'} eq 'true' && @parent_actions == 3,
    'invoke key accepts a face crop for upload' );

my @local_sends;
$code{'protocol-7.command.send.local'} = sub {
    push @local_sends, $_[0];
    return TRUE;
};
$data{'viewer.sessions'}{'KEY'}{'current-index'} = 0;
my $client_reply = $code{'opencv.viewer.action'}->( 'KEY', 0, 'invoke' );
ok( $client_reply->{'mode'} eq 'true'
        && $local_sends[-1]{'command'} eq 'cube.invoke-web.select-image'
        && $local_sends[-1]{'call_args'}{'args'} eq
        "/outputs/images/$uuid.png",
    'opencv invoke action routes the original path rather than its thumbnail'
);
my $crop_reply = $code{'opencv.viewer.action'}->( 'KEY', 3, 'invoke' );
ok( $crop_reply->{'mode'} eq 'true'
        && $local_sends[-1]{'call_args'}{'args'} eq
        '/var/protocol-7/opencv/faces/crop.png',
    'opencv invoke action routes the crop png rather than its source image'
);

{

    package Gtk3::Gdk;
    sub keyval_to_unicode { return $_[0] < 128 ? $_[0] : 0 }

    package InvokeTest::Event;
    sub keyval { return $_[0]->{'keyval'} }
    sub state  { return \( my $state = 0 ) }
}
$code{'viewer.window.key-press'}->( 'KEY', undef,
    bless( { 'keyval' => ord('b') }, 'InvokeTest::Event' ) );
ok( $local_sends[-1]{'command'} eq 'parent.key'
        && $local_sends[-1]{'call_args'}{'args'} eq 'KEY invoke',
    'b maps to the invoke token without disturbing existing key bindings'
);

my $zenka = do {
    open( my $fh, '<', "$root/cfg/zenki/i" . "nvoke-web/zenka.v7" )
        or die $OS_ERROR;
    local $RS = undef;
    <$fh>;
};
my $access = do {
    open( my $fh, '<', "$root/cfg/zenki/cube/access.zenki" ) or die $OS_ERROR;
    local $RS = undef;
    <$fh>;
};
my $access_ok = $zenka =~ m|access\.cmd\.usr\.cube\s+=.*select-image|s
    && $access =~ m|access\.cmd\.usr\.opencv\s+=.*invoke-web\.select-image|s;
ok( $access_ok, 'command and opencv access grants are present' );

my @async_uploads;
$code{'clients.http.request'} = sub {
    push @async_uploads, $_[0];
    return { 'request' => 'async-upload' };
};
my $async_upload = $ref_upload->(
    $unknown, 'crop.png',
    qw| upload.reply |,
    { 'test' => TRUE }
);
ok( $async_upload->{'request'} eq 'async-upload'
        && @async_uploads == 1
        && $async_uploads[0]{'url'} =~ m|^http://127\.0\.0\.1:4707/|
        && $async_uploads[0]{'headers'}{'Content-Type'}
        =~ m|^multipart/form-data|
        && $async_uploads[0]{'body'} =~ m|mock|
        && $async_uploads[0]{'on_done'} eq 'invoke-web.handler.api_reply'
        && $async_uploads[0]{'params'}{'handler'} eq 'upload.reply'
        && $async_uploads[0]{'quiet_connect'},
    'async upload builds multipart content '
        . 'and uses the non-blocking api reply'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,,.,...,.,,,.,.,,,,,,..,,..,.,.,...,,..,.,.,..,,...,...,.,,,..,,.,,,,..,,..,
#33IBUX5P7NY77DW43JGIO7YIAAZGR5LZ3X4LMLWE6YBSTYB23WSRUPQRFUDG7AYXAVIFNSHIVGEH6
#\\\|FBWTCA36TEHUUSNGWXLQPYW7DPHL7HSJZ3AQ5BVGSILOVL5ABZ3 \ / AMOS7 \ YOURUM ::
#\[7]YBOINALCJAIZAMYZAKTXHE4WJILWGY35AM6FWRE2535GSVQOPYAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
