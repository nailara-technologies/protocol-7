#!/usr/bin/perl
## [:< ##
## standalone invoke-web batch tests [ stubbed db, transforms, and api ] ##

use v5.32;
use strict;
use warnings;
use English qw| -no_match_vars |;
use open    qw| :encoding(UTF-8) |;
use Cwd     qw| abs_path |;
use FindBin qw| $Bin |;
use Test::More;
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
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

$code{'base.curve.eval'} = sub {
    my ( $type, $position ) = @_;
    return $type eq qw| ease-out | ? 1 - ( 1 - $position )**3 : $position;
};
load_module($ARG) for qw|
    invoke-web.batch.range
    invoke-web.batch.expand
    invoke-web.batch.parse
    invoke-web.batch.profiles
    invoke-web.batch.session
    invoke-web.batch.select
    invoke-web.batch.submit
    invoke-web.batch
    invoke-web.handler.batch_submitted
    |;

my $step = $code{'invoke-web.batch.range'}
    ->( { 'from' => 5, 'to' => 30, 'step' => 5 } );
is_deeply( $step->{'values'}, [qw| 5 10 15 20 25 30 |],
    'step range includes both ends' );
my $count = $code{'invoke-web.batch.range'}
    ->( { 'from' => 0.25, 'to' => 1, 'count' => 4 } );
is_deeply( $count->{'values'}, [qw| 0.25 0.5 0.75 1 |],
    'count range interpolates linearly by default' );
my $curve = $code{'invoke-web.batch.range'}
    ->( { 'from' => 0, 'to' => 1, 'count' => 3, 'curve' => 'ease-out' } );
is_deeply( $curve->{'values'}, [qw| 0 0.875 1 |],
    'curved range uses the shared evaluator' );
ok( exists $code{'invoke-web.batch.range'}
        ->( { 'from' => 5, 'to' => 1, 'step' => 2 } )->{'error'},
    'a reversed step is rejected'
);

my $parsed
    = $code{'invoke-web.batch.parse'}->(
    'items=7 template="rotate [ANGLE] and scale [SCALE]" ANGLE=0..90:45 '
        . 'SCALE=0.5,1 mode=grid rotate=[ANGLE] ref_scale=[SCALE] :dry-run:'
    );
ok( $parsed->{'ok'}, 'quoted template and transform variables parse' );
my $grid = $code{'invoke-web.batch.expand'}
    ->( $parsed->{'params'}->{'ranges'}, $parsed->{'params'}->{'mode'} );
is( scalar $grid->{'combinations'}->@*, 6, 'grid expands every combination' );
is_deeply(
    $grid->{'combinations'}->[-1],
    { 'ANGLE' => 90, 'SCALE' => 1 },
    'grid retains variable bindings'
);
my $zip = $code{'invoke-web.batch.parse'}
    ->('last=2 template="value [A] [B]" A=1,2,3 B=4,5,6 mode=zip');
my $zipped = $code{'invoke-web.batch.expand'}
    ->( $zip->{'params'}->{'ranges'}, 'zip' );
is_deeply(
    $zipped->{'combinations'},
    [ { A => 1, B => 4 }, { A => 2, B => 5 }, { A => 3, B => 6 } ],
    'zip steps variables together'
);
ok( exists $code{'invoke-web.batch.expand'}
        ->( $parsed->{'params'}->{'ranges'}, 'zip' )->{'error'},
    'zip rejects unequal range lengths'
);
ok( exists $code{'invoke-web.batch.parse'}
        ->('items=7 template="unused" A=1,2')->{'error'},
    'unused variables are rejected'
);
my $recorded
    = $code{'invoke-web.batch.parse'}->(
    'items=7 template="repair [AREA]" AREA=1 prompt_template=avatar.kitten@R4'
    );
is( $recorded->{'params'}->{'prompt_template'},
    'avatar.kitten@R4',
    'batch keeps the prompt template revision beside its prompt text' );
ok( exists $code{'invoke-web.batch.parse'}
        ->('items=7 template="repair [AREA]" AREA=1 prompt_template=bad')
        ->{'error'},
    'batch rejects a prompt template without a revision'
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
                    'steps'           => 40,
                    'cfg_scale'       => 4,
                },
                'denoise' => {
                    'type'      => 'denoise_latents',
                    'steps'     => 40,
                    'cfg_scale' => 4,
                },
                'loader' => {
                    'type'  => 'qwen_image_2_1_model_loader',
                    'model' => { 'name' => 'qwen-image-2.1' },
                },
                'lora' => {
                    'type'   => 'qwen_image_lora_loader',
                    'weight' => 1,
                    'lora'   => { 'name' => 'detail-turbo' },
                },
                'qwen_ref_img:1' => {
                    'type'  => 'image',
                    'image' => { 'image_name' => 'original.png' },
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
            ],
        },
    };
}

my $original = source_session();
my $made     = $code{'invoke-web.batch.session'}->(
    {   'session'      => $original,
        'template'     => 'rotate [ANGLE], repair',
        'values'       => { 'ANGLE' => 45 },
        'source_image' => 'gallery.png',
        'transformed'  => {
            'gallery.png' => {
                'image_name' => 'gallery-r45.png',
                'new_width'  => 640,
                'new_height' => 480,
            },
        },
        'refs'   => 'all',
        'assign' => { 'steps' => 8, 'cfg_scale' => 1 },
        'series' => 'batch-TEST',
        'name'   => 'gallery.png-ANGLE=45',
        'index'  => 2,
        'total'  => 6,
    }
);
my $planned = $made->{'session'};
my $nodes   = $planned->{'graph'}->{'nodes'};
is( $nodes->{'prompt'}->{'value'},
    'rotate 45, repair',
    'planner resolves the prompt string node'
);
is( $nodes->{'meta'}->{'positive_prompt'},
    'rotate 45, repair',
    'planner resolves positive metadata'
);
is( $nodes->{'qwen_ref_img:1'}->{'image'}->{'image_name'},
    'gallery-r45.png', 'planner installs the transformed gallery reference' );
is_deeply(
    $nodes->{'meta'}->{'batch_values'},
    { 'ANGLE' => 45 },
    'result metadata carries expanded values'
);
is( $nodes->{'meta'}->{'batch_name'},
    'gallery.png-ANGLE=45',
    'result metadata carries the ordered image name' );
is( $nodes->{'denoise'}->{'steps'},
    8, 'explicit generation values remain allowed' );
is( $original->{'graph'}->{'nodes'}->{'prompt'}->{'value'},
    'old', 'planning does not mutate the selected source' );

my $warnings = $code{'invoke-web.batch.profiles'}
    ->( $original, { 'turbo' => { 'steps' => 8, 'cfg_scale' => 1 } } );
is( scalar @$warnings, 1, 'a turbo deviation warns' );
is( $warnings->[0]->{'fix'},
    'queue-set lora=turbo steps=8 cfg_scale=1',
    'profile warning includes one queue-set fix line'
);
my $matching = $code{'invoke-web.batch.profiles'}
    ->( $planned, { 'turbo' => { 'steps' => 8, 'cfg_scale' => 1 } } );
is( scalar @$matching, 0, 'matching profile values do not warn' );

my @api;
$code{'base.time'}            = sub { return 1000 };
$code{'base.ntime'}           = sub { return 1000 };
$code{'invoke-web.api_async'} = sub {
    push @api, [@_];
    return TRUE;
};
my $submitted
    = $code{'invoke-web.batch.submit'}->( $planned, 'test.submit_reply' );
ok( $submitted
        && $api[0]->[0] eq 'POST'
        && $api[0]->[1] eq '/api/v1/queue/default/enqueue_batch'
        && $api[0]->[2]->{'batch'}->{'graph'} == $planned->{'graph'},
    'real submit reuses the invoke.ai enqueue endpoint'
);

my @selected;
my @batch_plans;
$code{'invoke-web.plan_template.base'} = sub { return 'qwen-image-2-1' };
$code{'invoke-web.queue.db'}           = sub { return bless {}, 'Fake::Db' };
$code{'invoke-web.batch.select'}       = sub {
    return { 'rows' =>
            [ { 'item_id' => 7, 'decoded_session' => source_session() } ] };
};
$code{'base.ntime'}   = sub { return 2455747200000 };
$code{'chk-sum.amos'} = sub { return 'TESTSERIES' };
$code{'base.logs'}    = sub { return TRUE };
$data{'invoke-web.batch.lora_profiles'}
    = { 'turbo' => { 'steps' => 8, 'cfg_scale' => 1 } };
my $dry = $code{'invoke-web.batch'}
    ->( 'items=7 template="repair [AREA]" AREA=1,2 :dry-run:', 'dry-reply' );
is( $dry->{'mode'}, 'size', 'dry run returns a native command reply' );
like(
    $dry->{'data'},
    qr{\[ dry run : 2 items, no uploads or submissions \]},
    'dry run reports its complete expanded count'
);
like(
    $dry->{'data'},
    qr{fix : queue-set lora=turbo steps=8 cfg_scale=1},
    'dry run includes the lora profile fix'
);
is( scalar @api, 1, 'dry run performs no enqueue request' );

$code{'invoke-web.batch.submit_next'} = sub {
    my $chain = shift;
    push @selected,    $ARG->{'session'} for @{ $chain->{'queue'} };
    push @batch_plans, $chain->{'queue'}->@*;
    return { 'mode' => 'size', 'data' => "1 item queued\n" };
};
my $real = $code{'invoke-web.batch'}->(
    'items=7 template="repair [AREA]" AREA=3 steps=8 '
        . 'cfg_scale=1 prompt_template=avatar.kitten@R4',
    'real-reply'
);
is( scalar @selected, 1, 'real run submits each planned session' );
is( $selected[0]->{'graph'}->{'nodes'}->{'meta'}->{'positive_prompt'},
    'repair 3', 'real run submits the expanded prompt' );
like( $real->{'data'}, qr{1 item queued}, 'real run reports queued items' );
is( $batch_plans[0]->{'prompt_template'},
    'avatar.kitten@R4',
    'the planned queue item carries its prompt template revision' );

my @prompt_records;
$code{'invoke-web.prompt_record.add'}
    = sub { push @prompt_records, shift; return TRUE };
$code{'invoke-web.batch.submit_next'} = sub { return TRUE };
$code{'invoke-web.handler.batch_submitted'}->(
    { 'ok' => TRUE, 'item_ids' => [91] },
    {   'chain' => {
            'current'   => $batch_plans[0],
            'submitted' => [],
            'output'    => [],
            'total'     => 1,
        }
    }
);
is_deeply(
    \@prompt_records,
    [
        {   'item'     => 91,
            'template' => 'avatar.kitten@R4',
            'base'     => 'qwen-image-2-1',
        }
    ],
    'a submitted batch item records its template revision'
);

{

    package Fake::Gallery::Db;

    sub selectall_arrayref {
        my ( $self, $sql, $attr, @bind ) = @_;
        $self->{'sql'}  = $sql;
        $self->{'bind'} = \@bind;
        return [
            {   'image_name' => 'gallery.png',
                'session_id' => 'session-1',
                'created_at' => '2026-12-02 01:02:03',
            }
        ];
    }

    sub selectrow_array {
        return 'native-session-placeholder';
    }
}

package main;
my $gallery_db = bless {}, 'Fake::Gallery::Db';
$code{'format.json.decode'} = sub { return source_session() };
my $gallery = $code{'invoke-web.batch.select'}->(
    $gallery_db, { 'board' => 'repairs', 'date' => '2026-12-02', 'last' => 3 }
);
load_module('invoke-web.batch.select');
$gallery = $code{'invoke-web.batch.select'}->(
    $gallery_db, { 'board' => 'repairs', 'date' => '2026-12-02', 'last' => 3 }
);
is( $gallery->{'rows'}->[0]->{'source_image'},
    'gallery.png',
    'gallery selection attaches the image as its own reference' );
like( $gallery_db->{'sql'}, qr{boards b},
    'board selection joins native board data' );
is_deeply(
    $gallery_db->{'bind'},
    [ 'repairs', 'repairs', '2026-12-02', 3 ],
    'gallery filters and limit use bound values'
);

done_testing();

#,,,.,,,.,,.,,,..,,.,,..,,,..,...,,..,.,,,.,,,..,,...,..,,.,.,,,.,...,,,.,.,.,
#KZSHZP75PCCVTLPZK5XJLE244OPGBA6DQXQAVCXXOQGVRJ2K43QFIQLDXU557WXKT4KJL744ATFZ2
#\\\|Y5GNINOZZLFSLECZO73RRKZYAWDY35IQFCMLQIMVHMUQ4Y7XJCC \ / AMOS7 \ YOURUM ::
#\[7]O6ZYCASCSBW5BVC6M4T2HQSXOE2DF5NYTC4AKXATR4VH5OZ32EDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
