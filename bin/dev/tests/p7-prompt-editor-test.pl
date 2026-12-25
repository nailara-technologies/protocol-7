#!/usr/bin/env perl
## tests for the gtk-free part of bin/p7-prompt [ AMOS7::Prompt::Editor ] ##
use v5.32;
use strict;
use warnings;
use utf8;
use English;
use FindBin qw| $RealBin |;
use lib "$RealBin/../../../data/lib-path/pm";
use File::Temp            qw| tempdir |;
use File::Spec::Functions qw| catdir catfile |;
use File::Path            qw| make_path |;
use List::Util            qw| max |;
use Encode                qw| encode decode |;
use Test::More;
use AMOS7::Prompt::Editor qw|
    parse_resolve assemble flat same_as_resolved generate_line
    parse_generate_reply parse_queue item_state new_seed next_interval
    derive_body valid_base valid_name history_path history_read
    history_add history_set history_write default_sections
    edit_body flat_body
    |;
binmode STDOUT, ':encoding(UTF-8)';
binmode STDERR, ':encoding(UTF-8)';

## [ resolve answer ] ##
my $answer
    = "avatar portrait, kitten {fur}, centered\n\ntemplate : "
    . "avatar.kitten\@ABC7\norder    : lead character "
    . "composition\nchain    : avatar.kitten\@R1\nchain    : "
    . "character.network-kitten\@R2\nsection.lead = avatar "
    . "portrait\nsection.character = kitten {fur}\nsection.composition "
    . "= centered\n";
my $r = parse_resolve( 'size', $answer );
is( $r->{'name'},     'avatar.kitten', 'resolve : name' );
is( $r->{'revision'}, 'ABC7',          'resolve : revision' );
is_deeply(
    $r->{'order'},
    [qw| lead character composition |],
    'resolve : order from sections'
);
is( $r->{'sections'}->{'character'},
    'kitten {fur}', 'resolve : raw section keeps {var}' );
is( scalar $r->{'chain'}->@*, 2, 'resolve : chain' );
like(
    parse_resolve( 'false', "unfilled variables : fur eyes\n" )->{'error'},
    qr{unfilled variables : fur eyes},
    'resolve : error passed on'
);
ok( defined parse_resolve( 'size', "just text\n" )->{'error'},
    'resolve : no template line' );

## [ assembly ] ##
my ( $text, $missing )
    = assemble( $r->{'order'}, $r->{'sections'}, { 'fur' => 'ice blue' } );
is( $text,
    'avatar portrait, kitten ice blue, centered',
    'assemble : join + vars'
);
is_deeply( $missing, [], 'assemble : nothing missing' );
( $text, $missing )
    = assemble( [qw| a b c |],
    { 'a' => '{x} {x}', 'b' => '  ', 'c' => "{y}\n" } );
is_deeply( $missing, [qw| x y |], 'assemble : missing once each' );
($text)
    = assemble( [qw| a b |], { 'a' => 'x', 'b' => '{v}' }, { 'v' => '{a}' } );
is( $text, 'x, {a}', 'assemble : one pass, never re-expanded' );
is( flat("  a\n\tb   c \n"), 'a b c', 'flat : one line' );

## [ template record truth ] ##
my %edit = $r->{'sections'}->%*;
ok( same_as_resolved( $r, $r->{'order'}, \%edit ), 'same : untouched' );
$edit{'lead'} = "avatar   portrait\n";
ok( same_as_resolved( $r, $r->{'order'}, \%edit ), 'same : whitespace only' );
$edit{'lead'} = 'avatar portrait glowing';
ok( !same_as_resolved( $r, $r->{'order'}, \%edit ), 'same : edited section' );
%edit = $r->{'sections'}->%*;
ok( !same_as_resolved( $r, [qw| character lead composition |], \%edit ),
    'same : reordered' );
ok( !same_as_resolved(
        $r,
        [ $r->{'order'}->@*, 'extra' ],
        { %edit, 'extra' => 'x' }
    ),
    'same : section added'
);
ok( same_as_resolved(
        $r,
        [ $r->{'order'}->@*, 'extra' ],
        { %edit, 'extra' => ' ' }
    ),
    'same : empty added section ignored'
);
ok( !same_as_resolved( undef, [], {} ), 'same : nothing loaded' );

## [ generate line ] ##
my ($line) = generate_line(
    {   'base'     => 'qwen-image-2-1',
        'seed'     => 42,
        'steps'    => 30,
        'width'    => 1024,
        'height'   => 768,
        'template' => 'avatar.kitten@ABC7',
        'prompt'   => "neon cat, prompt=evil seed=1\nline two, ünïcode"
    }
);
is( $line,
    'base=qwen-image-2-1 width=1024 height=768 steps=30 seed=42 '
        . 'template=avatar.kitten@ABC7 prompt=neon cat, prompt=evil seed=1 '
        . 'line two, ünïcode',
    'line : prompt last, flat, = kept inside'
);
unlike( $line, qr{\n}, 'line : no linebreak' );
## the invoke-web.generate parser [ copied ] reads it back ##
{
    my $args = $line;
    my %p;
    $p{'prompt'} = $1 if $args =~ s{(?:\A|\s)prompt=(.*)\z}{}s;
    $p{$1} = $2 while $args =~ m{(\w+)=(\S+)}g;
    is( $p{'seed'}, 42, 'line : generate parser seed' );
    is( $p{'prompt'},
        'neon cat, prompt=evil seed=1 line two, ünïcode',
        'line : generate parser prompt'
    );
}
my ( $bad, $error )
    = generate_line( { 'base' => 'Bad Base', 'prompt' => 'x' } );
ok( !defined $bad && $error =~ m{base}, 'line : base validated' );
( $bad, $error ) = generate_line( { 'base' => 'b', 'prompt' => " \n" } );
like( $error, qr{empty}, 'line : empty prompt' );
( $bad, $error ) = generate_line(
    {   'base'   => 'b',
        'prompt' => 'x',
        'key'    => 'k',
        'hash'   => 'h',
        'name'   => 'two words'
    }
);
like( $error, qr{name}, 'line : model name with spaces refused' );
($line) = generate_line(
    {   'base'   => 'b',
        'prompt' => 'x',
        'key'    => 'k',
        'hash'   => 'h',
        'name'   => 'n'
    }
);
like(
    $line,
    qr{\Abase=b key=k hash=h name=n prompt=x\z},
    'line : model fields'
);
( $bad, $error )
    = generate_line( { 'base' => 'b', 'prompt' => 'x', 'seed' => '-1' } );
like( $error, qr{seed}, 'line : seed validated' );
( $bad, $error )
    = generate_line(
    { 'base' => 'b', 'prompt' => 'x', 'template' => 'a b@c' } );
like( $error, qr{template}, 'line : template validated' );

## [ replies ] ##
my $g = parse_generate_reply( 'true', "queued [item:812 batch:abc-1]\n" );
is( "$g->{'state'} $g->{'item'} $g->{'batch'}",
    'queued 812 abc-1',
    'reply : queued'
);
is( parse_generate_reply( 'false', 'submit unknown [ timeout ]' )->{'state'},
    'unknown',
    'reply : unknown'
);
is( parse_generate_reply( 'false', 'submit failed : submit unknown [ x ]' )
        ->{'state'},
    'unknown',
    'reply : unknown through invoke.generate'
);
is( parse_generate_reply( 'false', 'no completed b session' )->{'state'},
    'failed', 'reply : failed' );
is( parse_generate_reply( 'false', '' )->{'text'},
    'no answer', 'reply : empty' );

my $q = parse_queue( "processor : started [ processing ]\npending   : "
        . "2\nrunning   : 1 [ item 812 ]\ncompleted : 9\n" );
is( "$q->{'processor'} $q->{'pending'} $q->{'item'}",
    'started 2 812',
    'queue : parsed'
);
ok( $q->{'processing'}, 'queue : processing' );
my $idle = parse_queue(
    "processor : paused\npending   : 0\nrunning   : 0 [ item - ]\n");
ok( !defined $idle->{'item'},                    'queue : no running item' );
ok( !defined parse_queue('queue status failed'), 'queue : failure' );

my %track;
is( item_state( 812, $q, \%track ), 'rendering', 'state : running item' );
is( item_state( 813, $q, \%track ),
    'queued', 'state : behind the running one' );
is( item_state( 812, { %$q, 'processor' => 'paused' }, {} ),
    'paused', 'state : paused' );
%track = ();
is( item_state( 811, $q, \%track ),
    'queued', 'state : a higher running id is no end [ queue-front ]' );
is( item_state( 811, $q, \%track ),
    'queued', 'state : still queued while others run' );
%track = ();
is( item_state( 811, $idle, \%track ), 'queued', 'state : empty queue once' );
is( item_state( 811, { %$idle, 'processor' => 'started' }, \%track ),
    'ended', 'state : empty queue twice' );
is( item_state( 811, undef, \%track ), 'unknown', 'state : no snapshot' );

## [ seed \ interval ] ##
my $seed = new_seed();
ok( $seed =~ m{\A\d+\z} && $seed < 4294967296, 'seed : 32 bit' );
my %st;
my @d = map {
    next_interval(
        \%st,
        {   'start'      => 1.3,
            'factor'     => 1.2,
            'cap'        => 8.9,
            'cap_jitter' => 1.3
        }
    )
} 1 .. 20;
is( $d[0], 1.3, 'interval : starts short' );
ok( $d[1] > $d[0],                   'interval : grows' );
ok( $d[-1] >= 8.9 && $d[-1] <= 10.2, 'interval : jittered cap' );
is( next_interval( \%st, { 'start' => 1.3 }, 1 ), 1.3, 'interval : reset' );

## [ derive ] ##
my %changed = (
    $r->{'sections'}->%*,
    'lead'        => 'glowing portrait',
    'composition' => ''
);
my $body = derive_body(
    'avatar.kitten', $r,
    [qw| lead character composition mood |],
    { %changed, 'mood' => 'calm' }
);
is( $body,
    "parent = avatar.kitten\norder = lead character mood\nsection.lead "
        . "= glowing portrait\nsection.mood = calm\nsection.composition =\n",
    'derive : changed sections, emptied parent section, order'
);

## [ names ] ##
ok( valid_base('qwen-image-2-1') && !valid_base('../x') && !valid_base(''),
    'base names' );
ok( valid_name('style.blacklight-goa')
        && !valid_name('Style')
        && !valid_name('a..b'),
    'template names'
);
is_deeply(
    [ default_sections() ],
    [qw| style quality scene character composition |],
    'default sections'
);

## [ history ] ##
my $dir  = tempdir( CLEANUP => 1 );
my $path = history_path( "$dir/state", 'qwen-image-2-1' );
ok( !defined history_path( $dir, '../etc' ),
    'history : base validated in the path'
);
is_deeply( history_read($path), [], 'history : none yet' );
my $e1 = {
    'at'       => 100,
    'seed'     => 7,
    'steps'    => 30,
    'template' => 'avatar.kitten@ABC7',
    'vars'     => 'fur=ice blue',
    'order'    => [qw| style scene |],
    'sections' => {
        'style' => "neon\nsecond line \\ back",
        'scene' => "grid\tglow ünï"
    }
};
ok( history_add( $path, $e1 ), 'history : add' );
ok( -f $path,                  'history : file written' );
is( ( stat "$dir/state" )[2] & 0777, 0700, 'history : private dir' );
my $back = history_read($path);
is( scalar @$back, 1, 'history : one entry' );
is_deeply( $back->[0]->{'sections'},
    $e1->{'sections'},
    'history : multi-line, tab, backslash, utf-8 round trip' );
is_deeply( $back->[0]->{'order'}, [qw| style scene |], 'history : order' );
is( $back->[0]->{'vars'}, 'fur=ice blue', 'history : vars' );
ok( history_set( $path, 100, 'item', 812 ), 'history : set item' );
is( history_read($path)->[0]->{'item'}, 812, 'history : item kept' );
ok( !history_set( $path, 100, 'evil', 1 ), 'history : unknown key refused' );
history_add( $path, { %$e1, 'at' => 101, 'seed' => 8 } );
history_add( $path, { %$e1, 'at' => 102, 'seed' => 8 } );
$back = history_read($path);
is( scalar @$back,
    2, 'history : the same unqueued prompt again only moves the time' );
is( $back->[-1]->{'at'}, 102, 'history : newest last' );
history_add( $path, { %$e1, 'at' => 200 + $ARG, 'seed' => $ARG }, 5 )
    for 1 .. 9;
is( scalar @{ history_read($path) }, 5, 'history : cap' );

## a damaged file : bad lines skipped, the rest read ##
open( my $fh, '>:raw', $path ) or die;
print {$fh} "garbage before\nentry = 1\nseed = 3\nsection.style = "
    . "ok\n\xff\xfe broken\nsection.Bad Name = x\nentry = "
    . "nope\nentry = 2\nsection.scene = two\n";
close $fh;
$back = history_read($path);
is( scalar @$back, 2, 'history : damaged lines skipped' );
is( $back->[0]->{'sections'}->{'style'},
    'ok', 'history : first entry intact' );
is( $back->[1]->{'sections'}->{'scene'},
    'two', 'history : second entry intact' );
ok( !grep( { -e $ARG } glob("$dir/state/*.new") ),
    'history : no temp file left' );

## [ var defaults in the resolve answer ] ##
my $rv = parse_resolve( 'size',
          "x\n\ntemplate : t.a\@R\norder    : a\nchain    : "
        . "t.a\@F\nsection.a = cat {fur}\nvar.fur = grey-blue\n" );
is( $rv->{'vars'}->{'fur'}, 'grey-blue', 'resolve : var default' );
( $text, $missing )
    = assemble( $rv->{'order'}, $rv->{'sections'}, { $rv->{'vars'}->%* } );
is( $text, 'cat grey-blue', 'assemble : default fills' );
($text)
    = assemble( $rv->{'order'}, $rv->{'sections'},
    { $rv->{'vars'}->%*, 'fur' => 'gold' } );
is( $text, 'cat gold', 'assemble : typed value over the default' );

## [ flat body ] ##
is( flat_body(
        [qw| a b c |],
        { 'a' => "x\ny", 'b'   => ' ', 'c' => 'z' },
        { 'v' => 'q',    'Bad' => 1 }
    ),
    "order = a c\nsection.a = x y\nsection.c = z\nvar.v = q\n",
    'flat body : order, sections, vars'
);

## [ edit body : the loaded template's own file ] ##
my $file
    = "## comment kept\ndescr = kitten\ninclude = "
    . "character.network-kitten\norder = lead character "
    . "composition\nsection.lead = avatar \\\n    "
    . "portrait\nsection.composition = centered\nvar.fur = grey\n";
my %now = ( $r->{'sections'}->%*, 'lead' => 'glowing portrait' );
is( edit_body( $file, $r, $r->{'order'}, \%now ),
    "## comment kept\ndescr = kitten\ninclude = "
        . "character.network-kitten\norder = lead character "
        . "composition\nsection.lead = glowing portrait\nsection.composition "
        . "= centered\nvar.fur = grey\n",
    'edit body : continuation line replaced, structure kept'
);
%now = (
    $r->{'sections'}->%*,
    'character'   => 'kitten {fur} with wings',
    'composition' => ''
);
is( edit_body( $file, $r, [qw| lead character composition |], \%now ),
    "## comment kept\ndescr = kitten\ninclude = "
        . "character.network-kitten\norder = lead character\nsection.lead = "
        . "avatar \\\n    portrait\nsection.composition =\nvar.fur = "
        . "grey\nsection.character = kitten {fur} with wings\n",
    'edit body : inherited section appended, emptied own section, order'
);
is( edit_body( $file, $r, $r->{'order'}, { $r->{'sections'}->%* } ),
    $file, 'edit body : untouched = same text' );

## [ round trip through the real prompt-template subs ] ##
{
    use Cwd qw| abs_path |;
    my $root = abs_path("$RealBin/../../..");
    our ( %code, %data );
    our $call;
    my $load = sub {
        my $name = shift;
        open( my $fh, '<:encoding(UTF-8)', "$root/src/$name" )
            or die "$name : $OS_ERROR";
        my $src = do { local $RS = undef; <$fh> };
        close $fh;
        $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
        $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
        $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
        $code{$name}
            = eval "package main ; use constant { TRUE => 5, "
            . "FALSE => 0 } ; use English ; sub {\n$src\n}"
            or die "$name : $EVAL_ERROR";
    };
    my $store = tempdir( CLEANUP => 1 );
    $data{'prompt-template.cfg.dir'} = $store;
    $code{'base.logs'}               = sub {1};
    $code{'chk-sum.amos'}            = sub {
        my ( $a, $b ) = ( 7, 13 );
        foreach my $c ( unpack 'C*', encode( 'UTF-8', ${ $ARG[0] } ) ) {
            $a = ( $a * 31 + $c ) % 4294967291;
            $b = ( $b * 37 + $c + $a ) % 4294967279;
        }
        return sprintf 'R%08X%08X', $a, $b;
    };
    $load->($ARG)
        for map {"prompt-template.$ARG"}
        qw| dir valid_name parse path load rev resolve write_file keep_revision
        chain_record list referrers save delete |;
    $load->($ARG)
        for map {"invoke-web.cmd.prompt-$ARG"} qw| resolve show save |;
    my $cmd = sub {
        my ( $name, $args, $body ) = @ARG;
        local $call = { 'args' => $args, 'data' => $body };
        my $out = $code{"invoke-web.cmd.prompt-$name"}->();
        return ( $out->{'mode'}, $out->{'data'} );
    };
    my $save = sub { $cmd->( 'save', $ARG[0], $ARG[1] ) };
    my ($m) = $save->( 'style.neon', "section.style = neon glow\n" );
    is( $m, 'true', 'real : include saved' );
    ($m) = $save->(
        'scene.cat',
        "## a cat\ndescr = cat scene\ninclude = style.neon\norder "
            . "= lead style\nsection.lead = cat {fur}\nvar.fur = grey\n"
    );
    is( $m, 'true', 'real : template saved' );
    my $res = parse_resolve( $cmd->( 'resolve', 'scene.cat' ) );
    is_deeply( $res->{'order'}, [qw| lead style |],
        'real : sections in order' );
    is( $res->{'vars'}->{'fur'},      'grey', 'real : var default line' );
    is( $res->{'sections'}->{'lead'}, 'cat {fur}', 'real : raw section' );
    ($text) = assemble( $res->{'order'}, $res->{'sections'}, $res->{'vars'} );
    like( $res->{'text'}, qr{\Q$text\E},
        'real : editor assembly = resolve text' );

    ## derive : parent + changed + emptied ##
    my %ed = (
        $res->{'sections'}->%*,
        'lead'  => 'cat {fur} sleeping',
        'style' => ''
    );
    ($m) = $save->(
        'scene.cat-sleep',
        derive_body( 'scene.cat', $res, $res->{'order'}, \%ed )
    );
    is( $m, 'true', 'real : derived saved' );
    my $dr = parse_resolve( $cmd->( 'resolve', 'scene.cat-sleep' ) );
    ($text) = assemble( $dr->{'order'}, $dr->{'sections'}, $dr->{'vars'} );
    is( $text,
        'cat grey sleeping',
        'real : derived resolves, emptied parent section gone'
    );
    ok( same_as_resolved( $dr, $res->{'order'}, \%ed ),
        'real : derived = the edited sections'
    );

    ## same-name edit keeps include \ var \ comment ##
    my ( undef, $own ) = $cmd->( 'show', 'scene.cat' );
    %ed = (
        $res->{'sections'}->%*,
        'lead'  => 'big cat {fur}',
        'style' => 'neon glow, uv'
    );
    ($m)
        = $save->( 'scene.cat',
        edit_body( $own, $res, $res->{'order'}, \%ed ) );
    is( $m, 'true', 'real : edited in place' );
    ( undef, $own ) = $cmd->( 'show', 'scene.cat' );
    like(
        $own,
        qr{\A## a cat\ndescr = cat scene\ninclude = style.neon\n},
        'real : structure kept'
    );
    my $er = parse_resolve( $cmd->( 'resolve', 'scene.cat' ) );
    ($text) = assemble( $er->{'order'}, $er->{'sections'}, $er->{'vars'} );
    is( $text,
        'big cat grey, neon glow, uv',
        'real : edited template resolves'
    );
    isnt( $er->{'revision'}, $res->{'revision'}, 'real : new revision' );

    ## flat body with vars ##
    ($m) = $save->(
        'flat.cat',
        flat_body( $er->{'order'}, $er->{'sections'}, $er->{'vars'} )
    );
    is( $m, 'true', 'real : flat saved' );
    my $fr = parse_resolve( $cmd->( 'resolve', 'flat.cat' ) );
    is( $fr->{'text'},
        'big cat grey, neon glow, uv',
        'real : flat resolves with its var default'
    );
}

done_testing();

#,,,,,.,.,.,.,...,,.,,..,,,..,..,,.,,,...,.,,,..,,...,...,,,,,,.,,,,,,,,.,,.,,
#GPI5XYZNMLQIMKGTEDJNMLWQ6RFB4OR5NE5EJLW37VNB3TBYIVXHUTGV5H5V2DLA22YS6YI7XLX34
#\\\|4D7BE7SBTXHXYERWSYJ7UDWRTYYLKZDDTQUQ5KKJHTK6IDIFTHM \ / AMOS7 \ YOURUM ::
#\[7]R4NHR6F32VCEW2B4ISNFWW5JQ7KPQEFXYBFIIW4EPON25BFEBGCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
