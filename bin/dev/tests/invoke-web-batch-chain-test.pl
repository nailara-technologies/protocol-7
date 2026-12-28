#!/usr/bin/perl
## [:< ##
## standalone invoke-web chain parse, plan, storage, and event tests ##

use v5.32;
use strict;
use warnings;
use English qw| -no_match_vars |;
use open    qw| :encoding(UTF-8) |;
use Cwd     qw| abs_path |;
use FindBin qw| $Bin |;
use Test::More;
use YAML::XS qw| Dump Load |;
use JSON::PP ();
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
push @INC, "$root/data/lib-path/pm";
require AMOS7::Assert::Truth;
my ( %code, %data );

sub load_module {
    my ($name) = @_;
    my $path = "$root/src/$name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    my $cref = eval "sub {\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
    return $cref;
}

load_module($ARG) for qw|
    invoke-web.batch.parse
    invoke-web.batch.session
    invoke-web.batch.chain_seed
    invoke-web.batch.chain_anchor
    invoke-web.batch.chain_plan
    invoke-web.batch.chain
    invoke-web.batch.chain_result
    invoke-web.handler.chain_submitted
    invoke-web.base.save
    invoke-web.base.load
    |;

my $parsed
    = $code{'invoke-web.batch.parse'}->(
    'base=kitten chain=kitten.relight.single@ISUUO5I,kitten.relight@HLET6PY '
        . 'ref_image=/tmp/field.png anchor=/tmp/original.png anchor_every=2 '
        . 'var.style=watercolor var.quality=sharp pass2.negative=blurry '
        . 'pass2.cfg_scale=2.5 pass2.steps=19 seed=1234 :dry-run:' );
ok( $parsed->{'ok'}, 'chain source, variables, anchor, and overrides parse' )
    or diag $parsed->{'error'};
is_deeply(
    $parsed->{'params'}->{'vars'},
    { 'style' => 'watercolor', 'quality' => 'sharp' },
    'template call variables are retained'
);
is_deeply(
    $parsed->{'params'}->{'pass'}->{'2'},
    { 'negative' => 'blurry', 'cfg_scale' => 2.5, 'steps' => 19 },
    'pass overrides are retained by pass number'
);
ok( exists $code{'invoke-web.batch.parse'}
        ->('items=4 chain=kitten.relight@HLET6PY')->{'error'},
    'a queue chain without one external reference is rejected'
);
ok( exists $code{'invoke-web.batch.parse'}
        ->('base=kitten chain=kitten.relight@HLET6PY pass2.steps=4')
        ->{'error'},
    'an override beyond the chain is rejected'
);

sub source_session {
    return {
        'graph' => {
            'nodes' => {
                'prompt'  => { 'type' => 'string', 'value' => 'old' },
                'encoder' => {
                    'type'   => 'qwen_image_2_1_text_encoder',
                    'prompt' => 'old',
                },
                'meta' => {
                    'type'            => 'core_metadata',
                    'positive_prompt' => 'old',
                    'negative_prompt' => 'old negative',
                    'steps'           => 40,
                    'cfg_scale'       => 4,
                },
                'denoise' => {
                    'type'      => 'denoise_latents',
                    'steps'     => 40,
                    'cfg_scale' => 4,
                    'width'     => 1024,
                    'height'    => 1024,
                },
                'seed' => { 'type' => 'integer', 'value' => 77 },
                'qwen21_ref_img_one' => {
                    'type'  => 'image',
                    'image' => { 'image_name' => 'original.png' },
                },
                'qwen21_ref_img_collect' => { 'type' => 'collect' },
                'l2i'                    => {
                    'type'            => 'l2i',
                    'is_intermediate' => JSON::PP::false(),
                },
            },
            'edges' => [
                {   'source'      => { 'node_id' => 'prompt' },
                    'destination' =>
                        { 'node_id' => 'encoder', 'field' => 'prompt' },
                },
                {   'source'      => { 'node_id' => 'prompt' },
                    'destination' => {
                        'node_id' => 'meta',
                        'field'   => 'positive_prompt',
                    },
                },
                {   'source'      => { 'node_id' => 'encoder' },
                    'destination' => {
                        'node_id' => 'denoise',
                        'field'   => 'positive_conditioning',
                    },
                },
                {   'source' => {
                        'node_id' => 'qwen21_ref_img_one',
                        'field'   => 'image',
                    },
                    'destination' => {
                        'node_id' => 'qwen21_ref_img_collect',
                        'field'   => 'item',
                    },
                },
            ],
        },
    };
}

my @resolved_vars;
$code{'prompt-template.resolve'} = sub {
    push @resolved_vars, $_[1];
    return { 'text' => "resolved $_[0]" };
};
$code{'invoke-web.plan_template.base'} = sub { return 'qwen-image-2-1' };
my $made = $code{'invoke-web.batch.chain_plan'}->(
    {   'session' => source_session(),
        'params'  => $parsed->{'params'},
        'uploads' => {
            '/tmp/field.png'    => { 'image_name' => 'field-upload.png' },
            '/tmp/original.png' => { 'image_name' => 'anchor-upload.png' },
        },
        'series' => 'chain-TEST',
    }
);
ok( exists $made->{'plans'}, 'two pass plans are built' )
    or diag $made->{'error'};
is( scalar $made->{'plans'}->@*, 2, 'the plan keeps both passes' );
my ( $first, $second ) = $made->{'plans'}->@*;
isnt( $second->{'seed'}, $first->{'seed'},
    'a same sized pass gets a new seed' );
ok( AMOS7::Assert::Truth::is_true( $second->{'seed'} ),
    'the derived seed is harmonically true'
);
is( $code{'invoke-web.batch.chain_seed'}->( $first->{'seed'} ),
    $second->{'seed'}, 'seed derivation is deterministic' );
is( $first->{'session'}->{'graph'}->{'nodes'}->{'qwen21_ref_img_one'}
        ->{'image'}->{'image_name'},
    'field-upload.png', 'the first pass uses the uploaded reference'
);
ok( !exists $first->{'session'}->{'graph'}->{'nodes'}
        ->{'qwen21_ref_img_anchor'},
    'anchor cadence skips pass one'
);
is( $second->{'session'}->{'graph'}->{'nodes'}->{'qwen21_ref_img_anchor'}
        ->{'image'}->{'image_name'},
    'anchor-upload.png', 'anchor cadence adds the original on pass two'
);
my @anchor_edges = grep {
            $ARG->{'source'}->{'node_id'} eq 'qwen21_ref_img_anchor'
        and $ARG->{'destination'}->{'node_id'} eq 'qwen21_ref_img_collect'
} $second->{'session'}->{'graph'}->{'edges'}->@*;
is( scalar @anchor_edges, 1, 'the anchor feeds the qwen image collect node' );
is( $second->{'session'}->{'graph'}->{'nodes'}->{'denoise'}->{'steps'},
    19, 'pass steps override the shared assignment' );
is( $second->{'session'}->{'graph'}->{'nodes'}->{'denoise'}->{'cfg_scale'},
    2.5, 'pass cfg_scale overrides the shared assignment' );
is( $second->{'session'}->{'graph'}->{'nodes'}->{'meta'}->{'negative_prompt'},
    'blurry', 'pass negative reaches metadata'
);
like(
    $made->{'output'}->[1],
    qr{previous-result\[pass 1\]},
    'the dry plan names the previous result as reference'
);
is_deeply(
    $resolved_vars[0],
    { 'style' => 'watercolor', 'quality' => 'sharp' },
    'the resolver receives call variables'
);

my %files;
$code{'base.ntime'}            = sub { return 123456 };
$code{'format.yaml.dump_str'}  = sub { return Dump( $_[0] ) };
$code{'format.yaml.load_str'}  = sub { return Load( $_[0] ) };
$code{'invoke-web.state_name'} = sub { return 'state/' . $_[0] };
$code{'file.zenka_dir.write'}  = sub {
    $files{ $_[0] } = $_[1];
    return TRUE;
};
$code{'file.zenka_dir.load'} = sub {
    return exists $files{ $_[0] } ? $files{ $_[0] } : undef;
};
my $saved = $code{'invoke-web.base.save'}
    ->( 'kitten', source_session(), 'image.png' );
ok( $saved->{'ok'}, 'a base graph is stored natively' );
my $loaded = $code{'invoke-web.base.load'}->('kitten');
is_deeply( $loaded->{'session'}, source_session(),
    'the stored base graph round-trips without invoke wire encoding' );
is( ref $loaded->{'session'}->{'graph'}->{'nodes'}->{'l2i'}
        ->{'is_intermediate'},
    'SCALAR',
    'native base storage restores a json boolean scalar reference'
);
is( JSON::PP::encode_json(
        $loaded->{'session'}->{'graph'}->{'nodes'}->{'l2i'}
            ->{'is_intermediate'}
    ),
    'false',
    'the invoke submission boundary encodes a real json boolean'
);
ok( exists $code{'invoke-web.base.load'}->('missing')->{'error'},
    'a missing stored base reports an error' );

$code{'invoke-web.queue.db'}  = sub { return bless {}, 'Fake::Chain::Db' };
$code{'invoke-web.base.load'} = sub {
    return { 'session' => source_session() };
};
$code{'invoke-web.ref.swap'} = sub {
    return {
        'ok'      => TRUE,
        'uploads' => {
            '/tmp/field.png'    => { 'image_name' => 'upload:field.png' },
            '/tmp/original.png' => { 'image_name' => 'upload:original.png' },
        },
    };
};
$code{'chk-sum.amos'} = sub { return 'TESTCHAIN' };
my $dry = $code{'invoke-web.batch.chain'}
    ->( $parsed->{'params'}, 'dry-reply', 'base=kitten chain=...' );
is( $dry->{'mode'}, 'size', 'the complete chain dry run returns a reply' );
like(
    $dry->{'data'},
    qr{pass 2 : seed \d+ : template kitten.relight\@HLET6PY},
    'the complete dry run lists templates and derived seeds'
);
like(
    $dry->{'data'},
    qr{\[ dry run : 2 passes, no uploads or submissions \]},
    'the complete dry run reports its pass count'
);

my $next_session = $second;
my $chain        = {
    'queue'   => [$next_session],
    'current' => $first,
    'results' => [],
    'output'  => [],
};
$data{'invoke-web.batch.chain_items'} = { 91 => $chain };
my $advanced;
$code{'invoke-web.batch.chain_next'} = sub {
    $advanced = shift;
    return { 'mode' => 'deferred' };
};
$code{'invoke-web.batch.chain_exposure'} = sub {
    return $code{'invoke-web.batch.chain_next'}->( $_[0] );
};
$code{'invoke-web.batch.chain_result'}->(
    {   'item'   => 91,
        'result' => 'done',
        'images' => [ { 'name' => 'pass-one.png' } ],
    }
);
is( $advanced, $chain, 'a completed pass submits the next pass' );
is( $next_session->{'ref_ids'}->[0],
    'qwen21_ref_img_one',
    'the next plan retains its primary reference node ids' );
is( $next_session->{'session'}->{'graph'}->{'nodes'}->{'qwen21_ref_img_one'}
        ->{'image'}->{'image_name'},
    'pass-one.png', 'the next pass references the previous result'
);
is( $next_session->{'session'}->{'graph'}->{'nodes'}
        ->{'qwen21_ref_img_anchor'}->{'image'}->{'image_name'},
    'anchor-upload.png', 'advancing preserves the additional anchor'
);
like(
    $chain->{'output'}->[0],
    qr{result pass-one.png},
    'the chain reply records the result image'
);

my ( $wake, $resume );
$code{'invoke-web.gpu_lease.queue_changed'} = sub { $wake = $_[0] };
$code{'invoke-web.api_async'}         = sub { $resume = [@_]; return TRUE };
$code{'invoke-web.prompt_record.add'} = sub { return TRUE };
$code{'invoke-web.handler.chain_submitted'}
    ->( { 'ok' => TRUE, 'item_ids' => [92] }, { 'chain' => $chain } );
ok( $wake, 'queue wake asks for the gpu lease with resume observed' );
is( $resume->[1],
    '/api/v1/queue/default/processor/resume',
    'queue wake resumes the processor asynchronously'
);
is( $data{'invoke-web.batch.chain_items'}->{92},
    $chain, 'the submitted pass is registered for its result event' );

done_testing();

#,,,.,.,,,...,.,.,.,.,.,.,...,,,,,.,.,,.,,..,,..,,...,..,,,,,,,..,,,,,.,.,,,.,
#ACO5LO77ZXWCHIRIJSM42J7WQ753ZFUK6OXSRTVIRIJWRBHO3KF27QPOLWAWPIZ4EERBRU2JVY4SS
#\\\|AFDASN6GZJQDWKPGWQQWVQMFOTUH57T32DZUS2Y7NHZJ2XRSDT4 \ / AMOS7 \ YOURUM ::
#\[7]7KXLULSHJTZKJ7RL4BCO2QY7UZZKGTMFQHI65J3KVGD2PZWOP2AQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
