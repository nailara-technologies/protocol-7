#!/usr/bin/perl
## [:< ##
## standalone prompt template tests [ stubbed loader, temp store ] :    ##
## resolve nesting, override order, diamonds, cycles, variables, parent ##
## chain, revisions, the tts avatar prompt byte for byte, generate arg  ##
## parsing                                                              ##

use v5.32;
use strict;
use warnings;
use utf8;
use English               qw| -no_match_vars |;
use open                  qw| :std :encoding(UTF-8) |;
use Cwd                   qw| abs_path |;
use FindBin               qw| $Bin |;
use File::Temp            qw| tempdir |;
use File::Path            qw| make_path |;
use File::Copy            qw| copy |;
use File::Spec::Functions qw| catdir catfile |;
use List::Util            qw| max |;
use Encode;
use Test::More;
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data, @logs );
our $call;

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

my $tmp   = tempdir( CLEANUP => 1 );
my $store = "$tmp/store";
make_path($store);
$data{'prompt-template.cfg.dir'} = $store;

$code{'base.logs'} = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
## stand-in checksum [ the live one is AMOS7, not loadable here ] ##
$code{'chk-sum.amos'} = sub {
    my $sref = shift;
    my ( $a, $b ) = ( 7, 13 );
    foreach my $c ( unpack 'C*', $sref->$* ) {
        $a = ( $a * 31 + $c ) % 4294967291;
        $b = ( $b * 37 + $c + $a ) % 4294967279;
    }
    return sprintf 'R%08X%08X', $a, $b;
};

load_module($ARG) for qw|
    prompt-template.dir prompt-template.valid_name prompt-template.parse
    prompt-template.path prompt-template.load prompt-template.rev
    prompt-template.resolve prompt-template.write_file
    prompt-template.keep_revision prompt-template.chain_record
    prompt-template.list prompt-template.referrers prompt-template.save
    prompt-template.delete
    |;

sub put {
    my ( $name, $text ) = @ARG;
    open( my $fh, '>', "$store/$name.prompt" ) or die;
    print {$fh} $text;
    close $fh;
}
my $resolve = $code{'prompt-template.resolve'};

## --- names and parsing --- ##
ok( $code{'prompt-template.valid_name'}->('style.blacklight-goa'),
    'name ok' );
ok( !$code{'prompt-template.valid_name'}->($ARG), "name refused : $ARG" )
    for ( '../x', 'a..b', '.a', 'A.b', 'a/b', '' );
like( $code{'prompt-template.parse'}->("nonsense line\n")->{'error'},
    qr{line 1}, 'parse error names the line' );
like(
    $code{'prompt-template.parse'}->("colour = x\n")->{'error'},
    qr{unknown key},
    'unknown key refused'
);
is( $code{'prompt-template.parse'}->("section.a = one \\\n  two\n")
        ->{'section'}->{'a'},
    'one two',
    'continued line'
);

## --- nesting, single section include, override order --- ##
put( 'style.a', "section.style = style a\nsection.quality = sharp\n" );
put( 'scene.a', "section.scene = scene a\nsection.style = scene style\n" );
put( 'mid.a',   "include = style.a\nsection.character = cat {fur}\n" );
put( 'top.a',
          "include = mid.a\ninclude = scene.a:scene\norder "
        . "= character scene style quality\n" );
my $r = $resolve->( 'top.a', { 'fur' => 'black' } );
is( $r->{'error'}, undef, 'nested resolves' );
is( $r->{'text'},
    'cat black, scene a, style a, sharp',
    'nested text in order, one section include skips the other style'
);
is_deeply(
    [ map { ( split m{@} )[0] } $r->{'chain'}->@* ],
    [qw| top.a mid.a style.a scene.a |],
    'chain in visit order'
);

put( 'over.a', "include = style.a\ninclude = scene.a\n" );
like(
    $resolve->('over.a')->{'text'},
    qr{scene style},
    'later include wins over earlier'
);
put( 'own.a', "include = scene.a\nsection.style = own style\n" );
like( $resolve->('own.a')->{'text'},
    qr{own style}, 'including template wins' );
unlike( $resolve->('own.a')->{'text'}, qr{scene style}, 'included one lost' );

like(
    $resolve->( 'top.a', { 'fur' => 'x' }, { 'style' => 'caller style' } )
        ->{'text'},
    qr{caller style},
    'caller override applied last'
);

## --- parent chain --- ##
put( 'base.p',
          "order = a b c\nsection.a = A\nsection.b "
        . "= B\nsection.c = C\nvar.x = dx\n" );
put( 'kid.p',   "parent = base.p\nsection.b = b2 {x}\n" );
put( 'grand.p', "parent = kid.p\nsection.c = c3\nvar.x = gx\n" );
is( $resolve->('kid.p')->{'text'},
    'A, b2 dx, C', 'parent derive + override' );
is( $resolve->('grand.p')->{'text'},
    'A, b2 gx, c3', 'two level parent, child var default wins' );
is( $resolve->( 'grand.p', { 'x' => 'call' } )->{'text'},
    'A, b2 call, c3',
    'caller variable wins over defaults'
);

## --- diamond and cycles --- ##
put( 'dia.leaf', "section.leaf = L\n" );
put( 'dia.l',    "include = dia.leaf\nsection.l = l\n" );
put( 'dia.r',    "include = dia.leaf\nsection.r = r\n" );
put( 'dia.top',  "include = dia.l\ninclude = dia.r\n" );
$r = $resolve->('dia.top');
is( $r->{'error'}, undef, 'diamond is not a cycle' );
is( scalar( grep {m{\Adia\.leaf@}} $r->{'chain'}->@* ),
    1, 'diamond leaf once in the chain' );

put( 'cyc.a', "parent = cyc.b\nsection.a = a\n" );
put( 'cyc.b', "include = cyc.c\nsection.b = b\n" );
put( 'cyc.c', "include = cyc.a:a\n" );
like(
    $resolve->('cyc.a')->{'error'},
    qr{cycle : cyc\.a -> cyc\.b -> cyc\.c -> cyc\.a},
    'cycle over parent + include named with its path'
);
put( 'self.a', "include = self.a\n" );
like( $resolve->('self.a')->{'error'}, qr{cycle}, 'self include is a cycle' );

like(
    $resolve->('nope.a')->{'error'},
    qr{no template 'nope\.a'},
    'missing template'
);
put( 'bad.inc', "include = scene.a:nosuch\n" );
like(
    $resolve->('bad.inc')->{'error'},
    qr{no section 'nosuch'},
    'missing section'
);

## --- variables --- ##
put( 'var.t', "section.a = {one} and {two} and {one}\n" );
like(
    $resolve->( 'var.t', { 'one' => 1 } )->{'error'},
    qr{unfilled variables : two\z},
    'unfilled variable is an error'
);
is( $resolve->( 'var.t', { 'one' => '{two}', 'two' => 'X' } )->{'text'},
    '{two} and X and {two}',
    'values never re-expanded'
);

## --- revisions --- ##
my $rev1 = $resolve->( 'top.a', { 'fur' => 'b' } )->{'revision'};
is( $resolve->( 'top.a', { 'fur' => 'w' } )->{'revision'},
    $rev1, 'revision independent of variables' );
my $saved = $code{'prompt-template.save'}
    ->( 'style.a', "section.style = style a2\nsection.quality = sharp\n" );
is( $saved->{'error'}, undef, 'save' );
ok( defined $saved->{'previous'}, 'earlier text kept' );
$r = $resolve->( 'top.a', { 'fur' => 'b' } );
isnt( $r->{'revision'}, $rev1,
    'included template change changes the revision' );
like( $r->{'text'}, qr{style a2}, 'new text' );
$r = $resolve->( "top.a\@$rev1", { 'fur' => 'b' } );
is( $r->{'error'}, undef, 'pinned revision resolves' );
like( $r->{'text'}, qr{style a, }, 'pinned revision gives the old text' );
is( $r->{'revision'}, $rev1, 'pinned revision kept' );

like(
    $code{'prompt-template.save'}->( 'x.y', "include = x.y\n" )->{'error'},
    qr{names itself},
    'save refuses self reference'
);
like( $code{'prompt-template.save'}->( '../x', "section.a = a\n" )->{'error'},
    qr{invalid}, 'save refuses bad name' );

my $del = $code{'prompt-template.delete'}->('scene.a');
is_deeply(
    [ sort $del->{'referrers'}->@* ],
    [qw| bad.inc over.a own.a top.a |],
    'delete names the templates still referring'
);
ok( !-e "$store/scene.a.prompt", 'deleted' );
is( $resolve->( "top.a\@$rev1", { 'fur' => 'b' } )->{'error'},
    undef, 'deleted template still resolves at a recorded revision' );
ok( grep( { $ARG eq 'top.a' } $code{'prompt-template.list'}->()->@* ),
    'list' );
is_deeply(
    $code{'prompt-template.list'}->('dia.'),
    [qw| dia.l dia.leaf dia.r dia.top |],
    'list by prefix'
);

## --- the tts avatar prompt, byte for byte against the old code --- ##
my $seeds = "$tmp/seeds";
make_path($seeds);
copy( $ARG, $seeds )
    or die "copy $ARG"
    for glob "$root/data/prompt-templates/*.prompt";
$data{'prompt-template.cfg.dir'} = $seeds;

## the style line tts zenka.v7 held before the move [ kitten-v4 ] ##
my $old_style
    = 'blacklight futuristic goa-trance, high-resolution photorealistic, '
    . 'fluorescent neon blue violet and cyan rim light, deep indigo '
    . 'background with faint glowing grid';
## traits from the working tree [ unchanged by the move ] ##
open( my $v7_fh, '<', "$root/cfg/zenki/tts/zenka.v7" ) or die;
my $v7 = do { local $RS = undef; <$v7_fh> };
close $v7_fh;
my $old_prompt = sub {
    my ( $fur, $eyes, $accent ) = @ARG;
    my $p
        = "avatar portrait, a single $fur kitten, fine fluorescent rim light "
        . "along its fur, a $eyes blacklight nebula reflecting in its "
        . "glowing eyes, wearing $accent, centered head and shoulders, "
        . "dark indigo background, a flowing trail of fluorescent "
        . "holographic source code from its network environment "
        . "curling around it, "
        . $old_style;
    return $p =~ s{[=\n\r]}{ }gr =~ s{\s+}{ }gr;
};
my %cfg = ( 'template' => 'avatar.kitten' );
$code{'tts.avatar.cfg'} = sub { \%cfg };
load_module('tts.avatar.prompt');
my ($furs)    = $v7 =~ m{^tts\.cfg\.avatar\.trait\.fur\s+=\s+(.*?)\s*$}m;
my ($eyes)    = $v7 =~ m{^tts\.cfg\.avatar\.trait\.eyes\s+=\s+(.*?)\s*$}m;
my ($accents) = $v7 =~ m{^tts\.cfg\.avatar\.trait\.accent\s+=\s+(.*?)\s*$}m;
my ( $same, $all ) = ( 0, 0 );
my %from;

foreach my $f ( split m{\s+}, $furs ) {
    foreach my $e ( split m{\s+}, $eyes ) {
        foreach my $a ( split m{\s*\|\s*}, $accents ) {
            $all++;
            my $new = $code{'tts.avatar.prompt'}->( [ $f, $e, $a ], \%from );
            $same++ if defined $new and $new eq $old_prompt->( $f, $e, $a );
        }
    }
}
ok( $all > 100, "trait combinations : $all" );
is( $same, $all, 'avatar prompt byte identical for every combination' );
is( $code{'tts.avatar.prompt'}->( [ '', '', '' ] ),
    $old_prompt->( '', '', '' ),
    'empty traits identical too'
);
is( $from{'template'}, 'avatar.kitten', 'template name returned' );
like( $from{'revision'}, qr{\A[A-Za-z0-9]+\z}, 'revision returned' );
$cfg{'template'} = 'no.such';
is( $code{'tts.avatar.prompt'}->( [qw| a b c |] ),
    undef, 'unresolvable template : undef, no render' );

## --- generate argument parsing [ the two parsers, copied regexes ] --- ##
my $prompt = $old_prompt->( 'calico', 'amber', 'a tiny scarf' );
my $line
    = "seed=42 width=512 height=512 "
    . "template=avatar.kitten\@$from{'revision'} model=m.gguf "
    . "prompt=$prompt";
my %p1;
while ( $line =~ m|(\w+)=(\S+(?:\s+(?!\w+=)\S+)*)|g ) { $p1{$1} = $2 }
is( $p1{'template'},
    "avatar.kitten\@$from{'revision'}",
    'invoke.generate parse keeps template'
);
is( $p1{'prompt'}, $prompt, 'invoke.generate parse keeps prompt' );
my $fwd = "base=qwen key=k seed=42 "
    . "template=$p1{'template'} prompt=$p1{'prompt'}";
my %p2;
$p2{'prompt'} = $1 if $fwd =~ s{(?:\A|\s)prompt=(.*)\z}{}s;
while ( $fwd =~ m{(\w+)=(\S+)}g ) { $p2{$1} = $2 }
is( $p2{'template'}, $p1{'template'},
    'invoke-web.generate parse keeps template' );
is( $p2{'prompt'}, $prompt, 'invoke-web.generate parse keeps prompt' );
like(
    $p2{'template'},
    qr{\A[a-z0-9][a-z0-9_.-]{0,119}\@[A-Za-z0-9]{1,80}\z},
    'template passes the generate validation'
);

## --- render.send : template + revision next to the seed, prompt last --- ##
$cfg{'template'} = 'avatar.kitten';
%cfg = (
    %cfg,
    'width'      => 512,
    'height'     => 512,
    'render_cmd' => 'invoke.generate'
);
my @sent;
$code{'tts.route_send'} = sub { push @sent, shift; return TRUE };
load_module('tts.avatar.render.send');
my $rec = {
    'zenka' => 'weather',
    'trait' =>
        { 'fur' => 'calico', 'eyes' => 'amber', 'accent' => 'a tiny scarf' },
    'cand' => { 'c1' => { 'seed' => 4242 } },
};
is( $code{'tts.avatar.render.send'}->( $rec, 'c1' ), TRUE, 'render sent' );
my $args = $sent[-1]->{'call_args'}->{'args'};
like(
    $args,
    qr{\Aseed=4242 .*template=avatar\.kitten\@\w+ .*prompt=avatar portrait, }s,
    'seed, template, prompt last'
);
is( $rec->{'cand'}->{'c1'}->{'template'},
    "avatar.kitten\@$from{'revision'}",
    'candidate keeps template + revision'
);
$cfg{'template'} = 'no.such';
@sent = ();
is( $code{'tts.avatar.render.send'}->( $rec, 'c1' ),
    FALSE, 'unresolvable template : not sent' );
is( scalar @sent, 0, 'nothing routed' );
$cfg{'template'} = 'avatar.kitten';

## --- invoke-web.prompt_record.add : one line per item, appended --- ##
my $state = "$tmp/state";
make_path($state);
$code{'invoke-web.state_name'} = sub {"state/$ARG[0]"};
$code{'base.ntime'}            = sub {'NT1'};
$code{'file.zenka_dir.write'}  = sub {
    my ( $rel, $sref, $mode ) = @ARG;
    open( my $fh, $mode eq '>>' ? '>>' : '>', "$tmp/$rel" ) or return undef;
    print {$fh} $sref->$*;
    close $fh;
    return length $sref->$*;
};
load_module('invoke-web.prompt_record.add');
ok( $code{'invoke-web.prompt_record.add'}->(
        {   'item'     => 7,
            'seed'     => 42,
            'template' => 'avatar.kitten@R1',
            'base'     => 'q'
        }
    ),
    'record one'
);
ok( $code{'invoke-web.prompt_record.add'}
        ->( { 'item' => 8, 'seed' => 43, 'template' => 'avatar.kitten@R2' } ),
    'record two'
);
ok( !$code{'invoke-web.prompt_record.add'}->( { 'item' => 'x' } ),
    'bad item refused' );
open( my $rfh, '<', "$state/prompt-records" ) or die;
my @records = <$rfh>;
close $rfh;
is( scalar @records, 2, 'two lines appended' );
is( $records[0],
    "item = 7 seed = 42 template = avatar.kitten\@R1 base = q at = NT1\n",
    'record line shape'
);

## --- every generate plan records through the same submit reply --- ##
load_module('invoke-web.handler.generate_submitted');
$code{'base.callback.cmd_reply'} = sub { return TRUE };
my $plan_item = 700;
foreach my $base (qw| sd-1 sd-2 sdxl flux qwen-image-2-1 |) {
    my $fingerprint = "plan-$base";
    $data{'invoke-web.generate_pending'}
        = { $fingerprint => { 'state' => 'sending', 'reply_ids' => [] } };
    ok( $code{'invoke-web.handler.generate_submitted'}->(
            { 'ok' => TRUE, 'item_ids' => [ ++$plan_item ] },
            {   'fingerprint' => $fingerprint,
                'base'        => $base,
                'seed'        => 42,
                'template'    => 'avatar.kitten@R3',
            }
        ),
        "$base plan records its template revision"
    );
}
open $rfh, '<', "$state/prompt-records" or die;
@records = <$rfh>;
close $rfh;
is( scalar @records, 7, 'all five plan types appended a record' );
like(
    $records[-1],
    qr{template = avatar\.kitten\@R3 base = qwen-image-2-1},
    'the qwen record keeps template and base'
);

## --- the five commands --- ##
load_module("invoke-web.cmd.prompt-$ARG")
    for qw| list show resolve save delete |;

sub cmd {
    my ( $name, $args, $body ) = @ARG;
    local $call = { 'args' => $args, 'data' => $body };
    return $code{"invoke-web.cmd.prompt-$name"}->();
}
like(
    cmd( 'list', '' )->{'data'},
    qr{avatar\.kitten\s+network-kitten avatar},
    'prompt-list with descr'
);
like(
    cmd( 'show', 'style.blacklight-goa-trance' )->{'data'},
    qr{section\.style = blacklight},
    'prompt-show'
);
my $out = cmd( 'resolve',
    'avatar.kitten fur=calico eyes=amber accent=a tiny scarf' );
is( $out->{'mode'}, 'size', 'prompt-resolve' );
like(
    $out->{'data'},
    qr{wearing a tiny scarf, centered},
    'resolve fills spaced values'
);
like(
    $out->{'data'},
    qr{chain    : style\.blacklight-goa-trance\@},
    'resolve shows the chain'
);
like(
    cmd( 'resolve', 'avatar.kitten' )->{'data'},
    qr{unfilled variables : fur eyes accent},
    'resolve names unfilled variables'
);
my $saved_reply = cmd( 'save', '',
          "kitten.ice\nparent = "
        . "avatar.kitten\nsection.scene = icy blue cave\n" );
like(
    $saved_reply->{'data'},
    qr{\Asaved kitten\.ice},
    'prompt-save name from the first body line'
);
like(
    cmd( 'resolve', 'kitten.ice fur=a eyes=b accent=c' )->{'data'},
    qr{centered head and shoulders, icy blue cave, blacklight},
    'derived variant in place'
);
like( cmd( 'save', 'kitten.ice', "section.x = = =\nbad line\n" )->{'data'},
    qr{line 2}, 'prompt-save refuses a bad template' );
like(
    cmd( 'delete', 'kitten.ice' )->{'data'},
    qr{\Adeleted kitten\.ice\z},
    'prompt-delete'
);
is( cmd( 'delete', 'kitten.ice' )->{'mode'},
    'false', 'delete twice refused' );

done_testing();

#,,,.,,,.,,,,,.,.,..,,..,,,.,,,,,,...,.,.,,,.,..,,...,..,,.,,,,,,,..,,,..,...,
#NZN5VL6AKKQNKPBUSAMVJROOA7JAVGGHIIMQ6D7ZF4UENHROTP6X2GFEGHFEOWTDU6EWXL27DFXAK
#\\\|QQILTFUMHT2GC4I7KRPGVGPRVLQOI27OSIZCP7F7QIC4R2ZIDNU \ / AMOS7 \ YOURUM ::
#\[7]JPA3UMCN64U7I6CQTKQ6TD2UN5VQ6APLPEESLI7XUEXQ4GX436CQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
