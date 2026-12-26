#!/usr/bin/perl
## [:< ##
## invoke-web batch ref_image= swap tests [ stubbed db, upload, resolver ] ##

use v5.32;
use strict;
use warnings;
use English    qw| -no_match_vars |;
use open       qw| :encoding(UTF-8) |;
use Cwd        qw| abs_path |;
use FindBin    qw| $Bin |;
use File::Temp qw| tempdir |;
use Storable   qw| dclone |;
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

load_module($ARG) for qw|
    invoke-web.batch.range
    invoke-web.batch.expand
    invoke-web.batch.parse
    invoke-web.batch.profiles
    invoke-web.batch.session
    invoke-web.ref.swap
    invoke-web.batch
    |;

## a qwen 2.1 refine session with one reference, like item 17680 ##
sub source_session {
    return {
        'graph' => {
            'nodes' => {
                'positive_prompt' => { 'type' => 'string', 'value' => 'old' },
                'pos_cond' => { 'type' => 'qwen_image_2_1_text_encoder', },
                'denoise_latents' => {
                    'type'  => 'qwen_image_2_1_denoise',
                    'steps' => 13,
                },
                'model_loader' => {
                    'type'  => 'qwen_image_2_1_model_loader',
                    'model' => { 'name' => 'qwen-image-2.1' },
                },
                'seed' => { 'type' => 'integer', 'value' => 1831622578 },
                'meta' => {
                    'type'            => 'core_metadata',
                    'positive_prompt' => 'old',
                    'ref_images'      => [
                        {   'config' => {
                                'image' => {
                                    'image_name' => 'orig-ref.png',
                                    'crop'       => {
                                        'image' => {
                                            'image_name' => 'orig-ref.png'
                                        }
                                    }
                                }
                            }
                        }
                    ],
                },
                'qwen21_ref_img_a' => {
                    'type'  => 'image',
                    'image' => { 'image_name' => 'orig-ref.png' },
                },
                'qwen21_ref_i2l_a'    => { 'type' => 'qwen_image_2_1_i2l' },
                'qwen21_ref_img_coll' => { 'type' => 'collect' },
                'canvas_output'       => { 'type' => 'qwen_image_2_1_l2i' },
            },
            'edges' => [
                {   'source'      => { 'node_id' => 'positive_prompt' },
                    'destination' =>
                        { 'node_id' => 'pos_cond', 'field' => 'prompt' },
                },
                {   'source'      => { 'node_id' => 'pos_cond' },
                    'destination' => {
                        'node_id' => 'denoise_latents',
                        'field'   => 'positive_conditioning',
                    },
                },
                {   'source'      => { 'node_id' => 'qwen21_ref_img_a' },
                    'destination' => {
                        'node_id' => 'qwen21_ref_i2l_a',
                        'field'   => 'image'
                    },
                },
                {   'source'      => { 'node_id' => 'qwen21_ref_img_a' },
                    'destination' => {
                        'node_id' => 'qwen21_ref_img_coll',
                        'field'   => 'item'
                    },
                },
            ],
        },
    };
}

## parse ##
my $p
    = $code{'invoke-web.batch.parse'}
    ->(   'images=gallery.png ref_image=/g/a.cats.png,/g/b.cats.png '
        . 'prompt_template=task.kitten-extract@R7 seed=42' );
ok( $p->{'ok'}, 'ref_image with prompt_template alone parses' )
    or diag( $p->{'error'} );
is_deeply(
    $p->{'params'}->{'ref_image'},
    [ '/g/a.cats.png', '/g/b.cats.png' ],
    'ref_image keeps every file in order'
);
is( $p->{'params'}->{'assign'}->{'seed'}, 42, 'seed= goes to assign' );
like(
    $code{'invoke-web.batch.parse'}
        ->('images=g.png ref_image=rel.png prompt_template=a@R1')->{'error'},
    qr{invalid ref_image path},
    'relative ref_image paths are refused'
);
like(
    $code{'invoke-web.batch.parse'}
        ->('images=g.png ref_image=/a/../b.png prompt_template=a@R1')
        ->{'error'},
    qr{invalid ref_image path},
    'ref_image paths with .. are refused'
);
like(
    $code{'invoke-web.batch.parse'}
        ->('images=g.png ref_image=/a.png prompt_template=a@R1 flip=h')
        ->{'error'},
    qr{does not combine},
    'ref_image refuses transform operations'
);
like(
    $code{'invoke-web.batch.parse'}->('images=g.png prompt_template=a@R1')
        ->{'error'},
    qr{quoted template is required},
    'without ref_image a template stays required'
);
ok( $code{'invoke-web.batch.parse'}->('items=7 template="x [A]" A=1')->{'ok'},
    'a plain batch still parses' );

## batch with stubs ##
my $dir   = tempdir( CLEANUP => 1 );
my @files = map {"$dir/0000_mpv-shot$ARG.cats.png"} 1, 2, 3;
foreach my $file (@files) {
    open my $fh, '>', $file or die $OS_ERROR;
    print {$fh} 'png';
    close $fh;
}
my ( @uploads, @queues, @resolved );
my $n = 0;
$code{'base.perlmod.autoload'} = sub { return TRUE };
{
    no warnings 'once';
    *Imager::new = sub { return undef };
}
$code{'invoke-web.ref.upload'} = sub {
    push @uploads, [@ARG];
    $n++;
    return {
        'ok'     => TRUE,
        'status' => '201',
        'data'   => { 'image_name' => "up-$n.png" }
    };
};
$code{'prompt-template.resolve'} = sub {
    push @resolved, shift;
    return {
        'text'     => 'keep the kittens',
        'name'     => 'task.kitten-extract',
        'revision' => 'R7'
    };
};
$code{'invoke-web.queue.db'} = sub { return bless {}, 'Fake::Db' };
my $source = source_session();
$code{'invoke-web.batch.select'} = sub {
    return {
        'rows' => [
            {   'item_id'         => undef,
                'source_image'    => 'gallery.png',
                'decoded_session' => $source
            }
        ]
    };
};
$code{'invoke-web.plan_template.base'} = sub { return 'qwen-image-2-1' };
$code{'base.ntime'}                    = sub { return 2455747200000 };
$code{'chk-sum.amos'}                  = sub { return 'TESTSERIES' };
$code{'base.logs'}                     = sub { return TRUE };
$code{'invoke-web.batch.submit_next'}  = sub {
    my $chain = shift;
    push @queues, $chain->{'queue'}->@*;
    return { 'mode' => 'size', 'data' => 'queued' };
};
my $before = dclone($source);

my $dry = $code{'invoke-web.batch'}->(
    "images=gallery.png ref_image="
        . join( ',', @files )
        . ' prompt_template=task.kitten-extract@R7 :dry-run:',
    'r0'
);
is( $dry->{'mode'}, 'size', 'dry run answers' );
like(
    $dry->{'data'},
    qr{\[ dry run : 3 items},
    'one dry item per reference file'
);
is( scalar @uploads, 0, 'a dry run uploads nothing' );

my $real = $code{'invoke-web.batch'}->(
    "images=gallery.png ref_image="
        . join( ',', @files )
        . ' prompt_template=task.kitten-extract@R7 seed=42',
    'r1'
);
is( $real->{'data'}, 'queued', 'the swap batch reaches the enqueue chain' );
is( scalar @uploads, 3,        'upload called once per file' );
is_deeply( [ map { $ARG->[0] } @uploads ],
    \@files, 'each file uploaded by its path' );
is( $uploads[0]->[1],
    '0000_mpv-shot1.cats.png', 'the upload keeps the file name' );
is( $resolved[-1], 'task.kitten-extract@R7',
    'the prompt comes from prompt_template' );
is( scalar @queues, 3, 'one render per file' );

foreach my $i ( 0 .. 2 ) {
    my $nodes = $queues[$i]->{'session'}->{'graph'}->{'nodes'};
    is( $nodes->{'qwen21_ref_img_a'}->{'image'}->{'image_name'},
        'up-' . ( $i + 1 ) . '.png',
        "render $i : the reference node holds upload $i"
    );
    ## known : the metadata keeps the original reference name, as the   ##
    ## gallery source swap did before [ the batch never sees it again ] ##
    is( $nodes->{'meta'}->{'ref_images'}->[0]->{'config'}->{'image'}
            ->{'image_name'},
        'orig-ref.png',
        "render $i : the metadata reference keeps the original name"
    );
    like(
        $queues[$i]->{'name'},
        qr{-ref=0000_mpv-shot@{[ $i + 1 ]}\.cats\.png\z},
        "render $i : the item name carries the reference file"
    );
    is( $queues[$i]->{'prompt_template'},
        'task.kitten-extract@R7',
        "render $i : the template revision is recorded" );
}
my $after = dclone( $queues[0]->{'session'}->{'graph'} );
is( $after->{'nodes'}->{'positive_prompt'}->{'value'},
    'keep the kittens',
    'the prompt node holds the resolved text'
);
is( $after->{'nodes'}->{'seed'}->{'value'},
    42, 'seed= reaches the seed node' );
## the rest of the graph is untouched ##
my $expect = dclone( $before->{'graph'} );
foreach my $g ( $expect, $after ) {
    delete $g->{'nodes'}->{$ARG}
        for qw| positive_prompt seed meta qwen21_ref_img_a |;
}
is_deeply( $after, $expect,
    'non-reference nodes and every edge stay as they were' );
is( $source->{'graph'}->{'nodes'}->{'positive_prompt'}->{'value'},
    'old', 'the source session is not changed' );

## zip and grid with value ranges ##
@queues = ();
my $zip = $code{'invoke-web.batch'}->(
    "images=gallery.png ref_image="
        . join( ',', @files )
        . ' template="cats [S]" S=1,2,3 mode=zip',
    'r4'
);
is( scalar @queues, 3, 'zip : value set i pairs with file i' );
is_deeply(
    [   map {
            $ARG->{'session'}->{'graph'}->{'nodes'}->{'positive_prompt'}
                ->{'value'} . ' ' . ( $ARG->{'name'} =~ m{shot(\d)} )[0]
        } @queues
    ],
    [ 'cats 1 1', 'cats 2 2', 'cats 3 3' ],
    'zip : pairs in order'
);
my $uneven = $code{'invoke-web.batch'}->(
    "images=gallery.png ref_image="
        . join( ',', @files )
        . ' template="cats [S]" S=1,2 mode=zip',
    'r5'
);
like(
    $uneven->{'data'},
    qr{zip needs as many files as value sets},
    'zip : unequal counts are refused'
);
@queues = ();
$code{'invoke-web.batch'}->(
    "images=gallery.png ref_image="
        . join( ',', @files )
        . ' template="cats [S]" S=1,2',
    'r6'
);
is( scalar @queues, 6, 'grid : every value set with every file' );

## upload failure stops the batch ##
$code{'invoke-web.ref.upload'}
    = sub { return { 'ok' => FALSE, 'status' => '500 down' } };
my $failed = $code{'invoke-web.batch'}->(
    "images=gallery.png ref_image=$files[0] "
        . "prompt_template=task.kitten-extract\@R7",
    'r2'
);
is( $failed->{'mode'}, 'false', 'a failed upload fails the batch' );
like( $failed->{'data'}, qr{reference upload failed}, 'and says why' );
my $missing = $code{'invoke-web.batch'}->(
    "images=gallery.png ref_image=$dir/none.png "
        . "prompt_template=task.kitten-extract\@R7",
    'r3'
);
like( $missing->{'data'}, qr{not readable}, 'an unreadable file is named' );

## gallery source : invoke.ai v7 keeps the graph in session_queue ##
{

    package Fake::V7::Db;

    sub selectall_arrayref {
        return [
            {   'image_name' => 'gallery.png',
                'session_id' => 'S1',
                'created_at' => '2026-12-24 18:32:23'
            }
        ];
    }

    sub selectrow_array {
        my ( $self, $sql, $attr, @bind ) = @_;
        push $self->{'sql'}->@*, $sql;
        return $sql
            =~ m{FROM session_queue WHERE session_id = \? ORDER BY item_id DESC}
            && $bind[0] eq 'S1' ? 'encoded' : undef;
    }
}
load_module('invoke-web.batch.select');
$code{'format.json.decode'} = sub { return source_session() };
my $v7       = bless { 'sql' => [] }, 'Fake::V7::Db';
my $selected = $code{'invoke-web.batch.select'}
    ->( $v7, { 'images' => ['gallery.png'] } );
is( $selected->{'rows'}->[0]->{'source_image'},
    'gallery.png', 'gallery select reads the session from session_queue' );
is( scalar $v7->{'sql'}->@*,
    1, 'the old sessions table is not asked when the queue has it' );

done_testing();

#,,,,,...,.,.,..,,,.,,,,,,..,,,.,,...,.,,,,.,,..,,...,...,.,,,,..,,.,,,,.,...,
#KIINMH2OX25IJ5ARNEQYLSVOPMDRKBL2NPJ3UD3O2GUNYR53IQ5VRPXKIDAJK5XS34CXNSEZQYOR4
#\\\|LF6J3MHMGLKRDSS3GEZ3VFCVTZVJRGOPL3642355IPSJTOIQI4D \ / AMOS7 \ YOURUM ::
#\[7]5IAOCLJUP7SX4NFFS7PV24LHR2L7MOD7KW4QOE2B2BXF4CDPLEAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
