#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## tts zenka phase 6 : network-kitten avatars. seeds from a bmw 512 of the  ##
## name, candidates through a stubbed invoke.generate, one stubbed          ##
## lm-vision assertion per criterion, ranking, override, pin, restart       ##
## restore and the playback hook. compiles the real src/tts.* modules, real ##
## chk-sum.bmw.512.B32, real files in a temp dir. stubbed : routing,        ##
## timers, image seam. no zenka started, no image or vision model run       ##
use File::Spec;
use File::Temp qw| tempdir |;
use File::Find ();
use IO::Select;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;

BEGIN {
    my $root = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir(
                $RealBin, File::Spec->updir, File::Spec->updir
            )
        )
    );
    $main::root_path = $root;
    unshift @INC, "$root/data/lib-path/pm";
}
use Crypt::Misc qw| encode_b32r |;
use Digest::BMW;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root_path = $main::root_path;

our %data;
our %code;
our $call;

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $cond, $name ) = @ARG;
    if   ($cond) { $pass++; say "ok   - $name" }
    else         { $fail++; say "FAIL - $name" }
}

sub translate_code {
    my $code = shift;
    $code =~ s|<\[(\$[A-Za-z]\w*)\]>(?=\s*->)|"\$code{$1}"|eg;
    $code =~ s|<\[(\$[A-Za-z]\w*)\]>|"\$code{$1}->()"|eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $code =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $code;
}

sub load_module {
    my ( $name, $as ) = @ARG;
    open my $fh, '<', File::Spec->catfile( $root_path, 'src', $name )
        or die "cannot read $name : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $src = <$fh>;
    close $fh;
    $src =~ s{\n#[^\n]*\z}{\n} while $src =~ m{\n#[,\[\\|:][^\n]*\z};
    my @seg = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $src, -1;
    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $translated = join '', @seg;
    my $sub        = eval "sub { $translated }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{ $as // $name } = $sub;
}

opendir( my $dh, "$root_path/src" ) or die;
my @tts = sort grep {m{\Atts\.}} readdir $dh;
closedir $dh;
load_module($ARG) for @tts;
load_module( 'base.chk-sum.bmw.512.B32', 'chk-sum.bmw.512.B32' );
load_module('base.reply.mode_text');
ok( scalar(@tts) > 90, 'all tts modules compile [ ' . scalar(@tts) . ' ]' );

##[ stubs ]###################################################################

##[ stubs ]###################################################################

my $NOW = 4200 * 1_000_000;
my ( @LOG, @TIMERS, @SENT, @IMG, @INTERVAL );
my $ROUTE_OK = 1;

$code{'base.logs'} = sub {
    my ( $lvl, $fmt, @a ) = @ARG;
    push @LOG, sprintf( $fmt, map { $ARG // '' } @a );
    return TRUE;
};
$code{'base.log'}                = sub { push @LOG, $ARG[1] // ''; TRUE };
$code{'prompt-template.resolve'} = sub {
    my ( $name, $vars ) = @ARG;
    return {
        'name'     => $name,
        'revision' => 1,
        'text'     => "$vars->{'fur'} $vars->{'eyes'} "
            . "wearing $vars->{'accent'}, kitten"
    };
};
$code{'base.ntime'}         = sub {$NOW};
$code{'base.interval.next'} = sub { push @INTERVAL, $ARG[0]{'type'}; 1.3 };
$code{'event.add_timer'}
    = sub { push @TIMERS, shift; return { 'timer' => 1 } };
$data{'tts'}{'clock'} = sub {$NOW};
$data{'tts'}{'test'}{'route_send'} = sub {
    my $p = shift;
    push @SENT, $p;
    return $ROUTE_OK;
};
$data{'tts'}{'test'}{'session_user'} = 'cube';

## image seam : no Imager, writes a small marker file per output ##
$data{'tts'}{'test'}{'image'} = sub {
    my $in = shift;
    push @IMG, $in;
    open( my $fh, '>:raw', $in->{'out'} ) or return FALSE;
    print {$fh} "$in->{'op'} $in->{'size'}\n";
    close $fh;
    return TRUE;
};

my $tmp = tempdir( 'tts-avatars-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
my $dir = "$tmp/data";
mkdir $dir,        0700;
mkdir "$dir/$ARG", 0700 for qw| state avatars |;
$data{'tts'}{'path'}{'data'} = $dir;
mkdir "$tmp/t", 0700;
$data{'tts'}{'test'}{'tmp_dir'} = "$tmp/t";

my %crit = (
    'small-clarity' => {
        'on'     => 'small',
        'weight' => 3,
        'gate'   => 1,
        'prompt' => 'clear small'
    },
    'style-match' =>
        { 'on' => 'style-sheet', 'weight' => 2, 'prompt' => 'style' },
    'distinct' =>
        { 'on' => 'distinct-sheet', 'weight' => 2, 'prompt' => 'distinct' },
    'artifact-free' => {
        'on'     => 'large',
        'weight' => 2,
        'gate'   => 1,
        'prompt' => 'artifacts'
    },
    'kitten-presence' =>
        { 'on' => 'large', 'weight' => 1, 'gate' => 1, 'prompt' => 'kitten' },
    'notify-suitable' =>
        { 'on' => 'small', 'weight' => 1, 'prompt' => 'suitable' },
);
$data{'tts'}{'cfg'}{'avatar'} = {
    'style_id'   => 'kitten-v1',
    'candidates' => 4,
    'max_tries'  => 3,
    'elves'      => 'claude kimi',
    'criterion'  => \%crit,
};
my @CRIT = qw| small-clarity style-match distinct artifact-free
    kitten-presence notify-suitable |;

sub call_cmd {
    my ( $name, $args ) = @ARG;
    local $main::call = { 'args' => $args, 'session_id' => 1 };
    return $code{"tts.cmd.$name"}->();
}

sub sent_of {
    my $cmd = shift;
    return grep { $ARG->{'command'} eq $cmd } @SENT;
}

## a fake invoke output image per item ##
sub fake_image {
    my $item = shift;
    my $p    = "$tmp/invoke-$item.png";
    open( my $fh, '>:raw', $p ) or die;
    print {$fh} "PNG fake image $item\n";
    close $fh;
    return $p;
}

## drive every queued job : render replies hand out items, completions   ##
## store the image, vision replies come from $answer->( zenka cid crit ) ##
my $ITEM = 40;

sub drive {
    my ( $answer, $limit ) = @ARG;
    $limit //= 500;
    while ( $limit-- > 0 ) {
        $data{'tts'}{'avatar'}{'timer'} = undef;
        my $before = scalar @SENT;
        $code{'tts.avatar.pump'}->();
        last if @SENT == $before;
        my $p      = $SENT[-1];
        my $params = $p->{'reply'}{'params'};
        if ( $p->{'command'} eq 'invoke.generate' ) {
            my $item = ++$ITEM;
            ## the delivered route-send shape : cmd + call_args.args ##
            $code{'tts.handler.avatar_render_reply'}->(
                {   'cmd'       => 'TRUE',
                    'call_args' => {
                              'args' => "queued [item:$item] : poll "
                            . "with: p7c invoke.queue-status"
                    },
                    'params' => $params
                }
            );
            my $r
                = call_cmd( 'avatar-rendered', "$item " . fake_image($item) );
            die "rendered : $r->{'data'}" if $r->{'mode'} ne 'true';
        } else {
            my ( $z, $cid, $crit ) = split m{ }, $params;
            my $text = $answer->( $z, $cid, $crit );
            $code{'tts.handler.avatar_score_reply'}->(
                ref $text
                ? $text
                : { 'cmd'  => 'SIZE',
                    'data' => "[loves_it:13/13 weight:1.13]\n$text"
                },
                $params
            );
        }
    }
}

##[ seeds, traits, style, elves ]#############################################

{
    my $a1 = $code{'tts.avatar.seed'}->( 'alpha', 1 );
    my $a2 = $code{'tts.avatar.seed'}->( 'alpha', 1 );
    my $b1 = $code{'tts.avatar.seed'}->( 'beta',  1 );
    my $a3 = $code{'tts.avatar.seed'}->( 'alpha', 2 );
    ok( $a1->{'base'} == $a2->{'base'}
            and "@{ $a1->{'traits'} }" eq "@{ $a2->{'traits'} }"
            and "@{ $a1->{'seeds'} }" eq "@{ $a2->{'seeds'} }",
        'same name : same base seed, traits and candidate seeds'
    );
    ok( "@{ $a1->{'seeds'} }" ne "@{ $b1->{'seeds'} }",
        'different names : different candidate sequences'
    );
    ok( "@{ $a1->{'seeds'} }" ne "@{ $a3->{'seeds'} }",
        'a rerender generation walks other seeds'
    );
    ok( @{ $a1->{'seeds'} } == 4 && $a1->{'seeds'}[0] == $a1->{'base'},
        'candidates walk around the base seed' );
    ok( !grep( { $ARG < 0 or $ARG >= 4294967296 } @{ $a1->{'seeds'} } ),
        'seeds stay in 32 bit' );
    my $p = $code{'tts.avatar.prompt'}->( [ 'gin=ger', 'blue', 'a tag' ] );
    ok( $p !~ m{=}, 'prompt carries no = for the generate parser' );

    ok( $code{'tts.avatar.is_elf'}->('claude')
            && $code{'tts.avatar.is_elf'}->('kimi.child')
            && !$code{'tts.avatar.is_elf'}->('httpd'),
        'elves recognized, zenki not'
    );
    my $zr = "$tmp/zenki";
    mkdir $zr;
    for (qw| httpd claude empty notify |) { mkdir "$zr/$ARG" }

    for (qw| httpd claude notify |) {
        open( my $fh, '>', "$zr/$ARG/zenka.v7" ) or die;
        close $fh;
    }
    $data{'tts'}{'test'}{'zenki_root'} = $zr;
    ok( join( ' ', $code{'tts.avatar.zenki'}->() ) eq 'httpd notify',
        'zenka list : dirs with zenka.v7, elves left out'
    );
    my $r = $code{'tts.avatar.generation'}->('claude');
    ok( !$r->{'ok'} && $r->{'error'} =~ m{elves}, 'elves get no kitten' );
}

##[ render path ]#############################################################

{
    my $r = call_cmd( 'avatar-rerender', 'alpha' );
    ok( $r->{'mode'} eq 'true', 'rerender alpha queued' );
    my $rec = $data{'tts'}{'avatar'}{'rec'}{'alpha'};
    ok( keys %{ $rec->{'cand'} } == 4
            && !
            grep( { $ARG->{'style'} ne 'kitten-v1' }
            values %{ $rec->{'cand'} } ),
        'four candidates, one versioned style'
    );

    ## invoke not reachable : retry on tts-avatar-retry, candidate stays ##
    ## queued                                                            ##
    @SENT = ();
    $data{'tts'}{'avatar'}{'timer'} = undef;
    $code{'tts.avatar.pump'}->();
    my ($g) = sent_of('invoke.generate');
    my $generate_args_ok = defined $g
        && $g->{'call_args'}{'args'}
        =~ m{\Aseed=\d+ width=\d+ height=\d+ template=\S+\@\S+ prompt=[^=]+\z};
    ok( $generate_args_ok, 'generate args : seed size template and prompt' );
    my $acc = $data{'tts'}{'avatar'}{'rec'}{'alpha'}{'trait'}{'accent'};
    ok( defined $acc
            && $acc =~ m{ }
            && index( $g->{'call_args'}{'args'}, "wearing $acc," ) > 0,
        'accent phrase reaches the prompt whole [ ' . ( $acc // '' ) . ' ]'
    );
    @INTERVAL = ();
    $code{'tts.handler.avatar_render_reply'}->(
        {   'mode' => 'false',
            'data' => 'invoke.ai not reachable [ start '
                . 'with: p7c invoke-web.start ]'
        },
        $g->{'reply'}{'params'}
    );
    ok( $rec->{'cand'}{'g1-01'}{'state'} eq 'queued'
            && $rec->{'cand'}{'g1-01'}{'tries'} == 1
            && scalar grep( { $ARG eq 'tts-avatar-retry' } @INTERVAL ),
        'unreachable invoke : retry through base.interval.next'
    );

    ## route-send shape : FALSE with the reason in call_args.args ##
    $code{'tts.handler.avatar_render_reply'}->(
        {   'cmd'       => 'FALSE',
            'call_args' => { 'args' => 'invoke busy' },
            'params'    => $g->{'reply'}{'params'}
        }
    );
    ok( $rec->{'cand'}{'g1-01'}{'state'} eq 'queued'
            && $rec->{'cand'}{'g1-01'}{'tries'} == 2
            && $rec->{'cand'}{'g1-01'}{'reason'} eq 'invoke busy',
        'route-send FALSE reply : retry with its reason, not no reply'
    );
}

##[ scoring and selection ]###################################################

my %ASKED;
my $alpha_answer = sub {
    my ( $z, $cid, $crit ) = @ARG;
    $ASKED{"$z $cid $crit"}++;
    return 'FALSE malformed paw'
        if $cid eq 'g1-02' and $crit eq 'artifact-free';
    return 'hmm, hard to say' if $cid eq 'g1-03' and $crit eq 'small-clarity';
    return 'FALSE a bit busy'
        if $cid eq 'g1-04' and $crit eq 'notify-suitable';
    return 'TRUE clear kitten';
};
{
    @SENT = ();
    @IMG  = ();
    drive($alpha_answer);
    my $rec = $data{'tts'}{'avatar'}{'rec'}{'alpha'};
    ok( scalar( sent_of('invoke.generate') ) == 4,
        'one image render per candidate [ retry not counted again ]' );
    ok( scalar( grep { $ARG->{'op'} eq 'scale' } @IMG ) == 8,
        'both sizes derived from each cached master'
    );
    ok( !grep( { $ARG->{'command'} =~ m{vision-batch|process_batch} } @SENT ),
        'no shared-response batch path'
    );
    my @vis = sent_of('lm-vision.analyze_image');
    my %per;
    $per{ $ARG->{'reply'}{'params'} }++ for @vis;
    ok( !grep( { $ARG->{'call_args'}{'args'} !~ m{\A/\S+\.png \S} } @vis ),
        'every assertion : own image path and prompt' );
    ok( $per{'alpha g1-01 small-clarity'} == 1
            && $per{'alpha g1-01 artifact-free'} == 1
            && $per{'alpha g1-01 kitten-presence'} == 1
            && $per{'alpha g1-01 notify-suitable'} == 1,
        'one independent assertion per candidate and criterion'
    );
    ok( $per{'alpha g1-03 small-clarity'} == 3,
        'unknown answer retried up to max_tries'
    );
    ok( !$per{'alpha g1-01 style-match'}
            && !$per{'alpha g1-01 distinct'}
            && $rec->{'cand'}{'g1-01'}{'a'}{'style-match'}{'answer'} eq 'n/a',
        'first zenka : style and distinct not applicable, not sent'
    );
    ok( $rec->{'cand'}{'g1-02'}{'rejected'}
            && !$rec->{'cand'}{'g1-02'}{'rank'},
        'gate false rejects'
    );
    ok( !$rec->{'cand'}{'g1-03'}{'complete'}
            && !$rec->{'cand'}{'g1-03'}{'rank'},
        'unknown required assertion : no rank, no auto-select'
    );
    ok( $rec->{'cand'}{'g1-01'}{'score'} == 1
            && $rec->{'cand'}{'g1-04'}{'score'} == 0.857,
        'score : true share of the answered weight, n/a unscored'
    );
    ok( $rec->{'selected'} eq 'g1-01'
            && $rec->{'selected_how'} eq 'auto'
            && $rec->{'cand'}{'g1-01'}{'rank'} == 1
            && $rec->{'cand'}{'g1-04'}{'rank'} == 2,
        'best fully scored candidate selected, ranked alternative kept'
    );
    my $a = $rec->{'cand'}{'g1-01'}{'a'}{'small-clarity'};
    ok( $a->{'reason'} eq 'clear kitten'
            && $a->{'vision'}
            && $a->{'template'} == 1,
        'assertion record : answer, reason, vision model, template version'
    );
    my ( $ans, $why ) = $code{'tts.avatar.answer'}->('UNKNOWN; <b>maybe</b>');
    ok( $ans eq 'unknown' && $why !~ m{[<;]},
        'unknown maps unscored, safe reason'
    );
    $code{'tts.handler.avatar_score_reply'}->(
        { 'mode' => 'false', 'data' => 'no response from vision model' },
        'alpha g1-04 kitten-presence'
    );
    my $kp = $rec->{'cand'}{'g1-04'}{'a'}{'kitten-presence'};
    ok( $kp->{'answer'} eq 'unknown'
            && $kp->{'reason'} eq 'no response from vision model',
        'false vision reply : unknown, counted as a try'
    );
    $kp->{'answer'} = 'true';
    $code{'tts.avatar.rank'}->('alpha');
    ($ans) = $code{'tts.avatar.answer'}->('true but also false');
    ok( $ans eq 'unknown', 'contradicting reply : unknown' );
}

##[ a second zenka : sheets against selected kittens ]########################

{
    call_cmd( 'avatar-rerender', 'beta' );
    @IMG = ();
    ## cancel mid-batch : no further jobs, results kept ##
    $data{'tts'}{'avatar'}{'timer'} = undef;
    drive( sub {'TRUE ok'}, 3 );
    call_cmd( 'avatar-cancel', 'beta' );
    my $before = scalar @SENT;
    $code{'tts.avatar.pump'}->();
    ok( @SENT == $before, 'cancelled zenka : no further jobs' );
    my $done = grep { $ARG->{'state'} eq 'rendered' }
        values %{ $data{'tts'}{'avatar'}{'rec'}{'beta'}{'cand'} };
    ok( $done >= 1, 'results before the cancel are kept' );

    ## restart mid-batch : memory gone, records reload, work resumes ##
    delete $data{'tts'}{'avatar'};
    $code{'tts.avatar.restore'}->();
    ok( $data{'tts'}{'avatar'}{'rec'}{'beta'}{'cancelled'} == 1,
        'restore : cancel state from disk' );
    call_cmd( 'avatar-resume', 'beta' );
    drive( sub {'TRUE ok'} );
    my $rec = $data{'tts'}{'avatar'}{'rec'}{'beta'};
    ok( defined $rec->{'selected'}, 'resumed after restart, beta selected' );
    my @sheets = grep { $ARG->{'op'} eq 'sheet' } @IMG;
    ok( @sheets
            && !grep( { @{ $ARG->{'in'} } < 2 } @sheets )
            && scalar grep( { grep {m{/alpha-}} @{ $ARG->{'in'} } } @sheets ),
        'style \ distinct sheets include alpha\'s selected kitten'
    );
    ok( $rec->{'cand'}{'g1-01'}{'a'}{'distinct'}{'answer'} eq 'true',
        'distinct asserted once other kittens exist' );
}

##[ AMOS user override, pin, rerender, restart ]##############################

{
    my $r = call_cmd( 'avatar', 'alpha g1-04' );
    ok( $r->{'mode'} eq 'true', 'AMOS user override accepted' );
    $r = call_cmd( 'avatar', 'alpha g1-02x' );
    ok( $r->{'mode'} eq 'false', 'unknown candidate refused' );
    call_cmd( 'avatar-rerender', 'alpha' );
    my $rec = $data{'tts'}{'avatar'}{'rec'}{'alpha'};
    ok( $rec->{'selected'} eq 'g1-04', 'rerender keeps the current avatar' );
    drive( sub {'TRUE all good'} );
    ok( $rec->{'generation'} == 2 && keys %{ $rec->{'cand'} } == 8,
        'second generation added beside the first' );
    ok( $rec->{'selected'} eq 'g1-04' && $rec->{'selected_how'} eq 'override',
        'automatic selection never displaces the override'
    );
    call_cmd( 'avatar-pin', 'alpha g2-01' );
    delete $data{'tts'}{'avatar'};
    $code{'tts.avatar.restore'}->();
    $rec = $data{'tts'}{'avatar'}{'rec'}{'alpha'};
    ok( $rec->{'selected'} eq 'g2-01'
            && $rec->{'pinned'} eq 'g2-01'
            && $rec->{'selected_how'} eq 'pin',
        'pin survives restart'
    );
    ok( $rec->{'cand'}{'g1-01'}{'score'} == 1
            && $rec->{'cand'}{'g1-01'}{'a'}{'small-clarity'}{'reason'} eq
            'clear kitten'
            && $rec->{'cand'}{'g1-01'}{'seed'} =~ m{\A\d+\z},
        'scores, reasons and seeds survive restart'
    );
    my $list = $code{'tts.avatar.list'}->('alpha');
    ok( $list =~ m{selected g2-01 \[ pin \]} && $list =~ m{g1-04 rank},
        'list shows ranked alternatives' );
    $r = call_cmd( 'avatar', 'alpha auto' );
    ok( $rec->{'selected_how'} eq 'auto', 'back to automatic selection' );
}

##[ playback pairing ]########################################################

{
    my $gen = scalar sent_of('invoke.generate');
    my $vis = scalar sent_of('lm-vision.analyze_image');
    @SENT = ();
    my $e  = { 'id' => 'play-1', 'requester' => 'alpha' };
    my $av = $code{'tts.avatar.for_play'}->($e);
    ok( $av
            && $av->{'small'} =~ m{-small\.png\z}
            && $av->{'large'} =~ m{-large\.png\z},
        'origin avatar : small and large'
    );
    ok( $code{'tts.avatar.show'}->( $e, 'started' ) == 0 && !@SENT,
        'hooks unset : nothing sent' );
    $data{'tts'}{'cfg'}{'avatar'}{'notify'}{'command'} = 'notify.avatar';
    $data{'tts'}{'cfg'}{'avatar'}{'viewer'}{'command'} = 'viewer.avatar';
    $data{'tts'}{'cfg'}{'avatar'}{'viewer'}{'running'} = 1;
    ok( $code{'tts.avatar.show'}->( $e, 'started' ) == 2,
        'notify and viewer hooks sent' );
    my ($n) = sent_of('notify.avatar');
    my ($v) = sent_of('viewer.avatar');
    ok( $n->{'call_args'}{'args'}
            =~ m{\Astarted alpha alpha:g2-01 \S+-small\.png\z}
            && $v->{'call_args'}{'args'} =~ m{-large\.png\z},
        'notify small, viewer large'
    );
    @SENT = ();
    $code{'tts.avatar.show'}
        ->( { 'requester' => 'alpha', 'speaker' => 'claude' }, 'started' );
    ok( $SENT[0]{'call_args'}{'args'} =~ m{ speaker=claude\z},
        'speaker playback keeps the origin kitten with a speaker id'
    );
    @SENT = ();
    ok( $code{'tts.avatar.show'}->( { 'requester' => 'claude' }, 'started' )
            == 0 && !@SENT,
        'elves keep their own look'
    );
    unlink $av->{'small'};
    ok( $code{'tts.avatar.show'}->( $e, 'started' ) == 0 && !@SENT,
        'missing asset : nothing sent, existing look stays'
    );
    my $real = $code{'tts.avatar.for_play'};
    $code{'tts.avatar.for_play'} = sub { die "broken\n" };
    ok( $code{'tts.avatar.show'}->( $e, 'ended' ) == 0,
        'avatar failure never dies into audio'
    );
    $code{'tts.avatar.for_play'} = $real;
    ok( scalar( sent_of('invoke.generate') ) == 0
            && scalar( sent_of('lm-vision.analyze_image') ) == 0,
        'playback performs no image inference'
    );
    ok( !grep( {m{[;]}} @LOG ), 'log lines carry no semicolon separators' );
}

##[ outages, expiry, render gating, vision copies, prompt echo ]##############

{
    ## viewer hook is withheld without the AMOS user's word that it runs ##
    @SENT = ();
    $data{'tts'}{'cfg'}{'avatar'}{'viewer'}{'running'} = 0;
    $code{'tts.avatar.show'}->( { 'requester' => 'beta' }, 'started' );
    ok( !sent_of('viewer.avatar') && scalar sent_of('notify.avatar'),
        'viewer hook withheld unless declared running' );
    @SENT = ();
    ok( !$code{'tts.avatar.for_play'}->( { 'requester' => 'cube' } ),
        'transport name cube is no origin' );

    ## outage : renders fail after max_tries, resume queues them again ##
    call_cmd( 'avatar-rerender', 'gamma' );
    my $rec = $data{'tts'}{'avatar'}{'rec'}{'gamma'};
    for ( 1 .. 3 * 4 ) {
        $data{'tts'}{'avatar'}{'timer'} = undef;
        @SENT = ();
        $code{'tts.avatar.pump'}->();
        last if not @SENT;
        $code{'tts.handler.avatar_render_reply'}->(
            {   'mode' => 'false',
                'data' => 'invoke.ai not reachable [ start '
                    . 'with: p7c invoke-web.start ]'
            },
            $SENT[-1]{'reply'}{'params'}
        );
    }
    ok( !grep( { $ARG->{'state'} ne 'failed' } values %{ $rec->{'cand'} } ),
        'outage : every render failed after max_tries' );
    my $r = call_cmd( 'avatar-resume', 'gamma' );
    ok( $r->{'mode'} eq 'true'
            && !
            grep( { $ARG->{'state'} ne 'queued' }
            values %{ $rec->{'cand'} } ),
        'resume queues failed renders again'
    );

    ## render gating : gamma waits on invoke, delta renders hold back ##
    call_cmd( 'avatar-rerender', 'delta' );
    $rec->{'cand'}{'g1-01'}{'state'} = 'rendering';
    $rec->{'cand'}{'g1-01'}{'item'}  = 900;
    my $job = $code{'tts.avatar.next_job'}->();
    ok( !( $job && $job->{'kind'} eq 'render' ),
        'one image in the invoke queue at a time [ max_rendering 1 ]' );
    $data{'tts'}{'cfg'}{'avatar'}{'render'}{'max_rendering'} = 2;
    $job = $code{'tts.avatar.next_job'}->();
    ok( $job && $job->{'zenka'} eq 'gamma' && $job->{'cid'} eq 'g1-02',
        'renders of one zenka at a time' );
    delete $data{'tts'}{'cfg'}{'avatar'}{'render'}{'max_rendering'};
    $rec->{'cand'}{$ARG}{'state'} = 'rendering' for qw| g1-02 g1-03 g1-04 |;
    $job = $code{'tts.avatar.next_job'}->();
    ok( !$job || $job->{'kind'} ne 'render',
        'other zenki wait while one waits for completions' );
    call_cmd( 'avatar-cancel', 'gamma' );
    $job = $code{'tts.avatar.next_job'}->();
    ok( $job && $job->{'zenka'} eq 'delta',
        'cancel releases the render slot'
    );

    ## lost reply : the expiry frees the queue and counts a try ##
    $data{'tts'}{'avatar'}{'timer'} = undef;
    @TIMERS = ();
    $code{'tts.avatar.pump'}->();
    my $in = $data{'tts'}{'avatar'}{'inflight'};
    my ($exp)
        = grep { ( $ARG->{'desc'} // '' ) eq 'tts avatar expiry' } @TIMERS;
    ok( $in && $exp && ref $exp->{'cb'} eq 'CODE',
        'expiry timer armed per job' );
    $exp->{'cb'}->();
    ok( !defined $data{'tts'}{'avatar'}{'inflight'}
            && $data{'tts'}{'avatar'}{'rec'}{'delta'}{'cand'}{'g1-01'}
            {'tries'} == 1,
        'expiry : queue freed, try counted'
    );
    $code{'tts.avatar.pump'}->();
    my $late = $data{'tts'}{'avatar'}{'inflight'};
    $exp->{'cb'}->();
    ok( $data{'tts'}{'avatar'}{'inflight'} == $late,
        'a stale expiry leaves a newer job alone'
    );
    call_cmd( 'avatar-cancel', 'delta' );
    $data{'tts'}{'avatar'}{'inflight'} = undef;

    ## vision copy readable by another user, removed after the reply ##
    my $alpha = $data{'tts'}{'avatar'}{'rec'}{'alpha'};
    delete $alpha->{'cand'}{'g2-01'}{'a'}{'kitten-presence'};
    $data{'tts'}{'avatar'}{'timer'} = undef;
    @SENT = ();
    $code{'tts.avatar.pump'}->();
    my ($v)    = sent_of('lm-vision.analyze_image');
    my ($path) = ( $v->{'call_args'}{'args'} // '' ) =~ m{\A(\S+)};
    ok( $path
            && index( $path, "$tmp/t/" ) == 0
            && ( ( stat $path )[2] & 0777 ) == 0644,
        'vision gets a 0644 temp copy outside the 0700 data dir'
    );
    my $asked = $code{'tts.avatar.assert_prompt'}->('kitten-presence');
    $code{'tts.handler.avatar_score_reply'}->(
        {   'mode' => 'size',
            'data' => "[loves_it:9/13 weight:0.69]\n$asked FALSE no kitten"
        },
        $v->{'reply'}{'params'}
    );
    ok( !-e $path, 'temp copy removed after the reply' );
    ok( $alpha->{'cand'}{'g2-01'}{'a'}{'kitten-presence'}{'answer'} eq
            'false',
        'echoed prompt stripped : the model answer counts'
    );
    ok( $alpha->{'cand'}{'g2-01'}{'rejected'},
        'gate false after rescoring rejects'
    );
}

##[ through the real play path ]##############################################

{
    my %stub;
    for my $n (
        qw| tts.cache.verify tts.player.env tts.stats.latency tts.play.reply
        tts.speech.note tts.keepalive tts.quiet.allows tts.cache.path |
    ) {
        $stub{$n} = $code{$n};
    }
    $code{'tts.cache.verify'}   = sub {TRUE};
    $code{'tts.cache.path'}     = sub {"$tmp/fake.pcm"};
    $code{'tts.player.env'}     = sub { {} };
    $code{'tts.stats.latency'}  = sub {TRUE};
    $code{'tts.play.reply'}     = sub {TRUE};
    $code{'tts.quiet.allows'}   = sub {TRUE};
    $code{'stream_child.start'} = sub {
        return { 'ok' => TRUE, 'handle' => { 'pid' => 4242 } };
    };
    $data{'tts'}{'ref'}{'R1'}
        = { 'ref' => 'R1', 'state' => 'ready', 'profile' => {} };
    $data{'tts'}{'cfg'}{'avatar'}{'viewer'}{'running'} = 1;
    my $beta = $data{'tts'}{'avatar'}{'rec'}{'beta'};
    @SENT = ();
    my $r = $code{'tts.play.submit'}->(
        {   'ref'       => 'R1',
            'priority'  => 'user-command',
            'requester' => 'beta',
            'speaker'   => 'claude'
        }
    );
    ok( $r->{'ok'} && $r->{'state'} eq 'started',
        'play.submit started the player'
    );
    my ($n) = sent_of('notify.avatar');
    ok( $n
            && $n->{'call_args'}{'args'}
            =~ m|\Astarted beta beta:$beta->{'selected'} \S+-small\.png speaker=claude\z|,
        'player start sends the origin kitten '
            . 'with the speaker through the real path'
    );
    @SENT = ();
    $code{'tts.player.gone'}
        ->( 'eof', $data{'tts'}{'play'}{'active'}{'handle'} );
    ok( scalar(
            grep { $ARG->{'call_args'}{'args'} =~ m{\Aended beta } }
                sent_of('notify.avatar')
        ),
        'player end sends ended'
    );
    ok( !sent_of('invoke.generate') && !sent_of('lm-vision.analyze_image'),
        'no inference on the play path' );
    $code{$ARG} = $stub{$ARG} for keys %stub;
}

##[ player audio device : sound server vs alsa fallback ]#####################

{
    require IO::Socket::UNIX;
    my %stub;
    for my $n (
        qw| tts.cache.verify tts.stats.latency tts.play.reply tts.speech.note
        tts.keepalive tts.quiet.allows tts.cache.path stream_child.start |
    ) {
        $stub{$n} = $code{$n};
    }
    my @RUNS;
    $code{'tts.cache.verify'}   = sub {TRUE};
    $code{'tts.cache.path'}     = sub {"$tmp/fake.pcm"};
    $code{'tts.stats.latency'}  = sub {TRUE};
    $code{'tts.play.reply'}     = sub {TRUE};
    $code{'tts.quiet.allows'}   = sub {TRUE};
    $code{'stream_child.start'} = sub {
        push @RUNS, shift;
        return { 'ok' => TRUE, 'handle' => scalar @RUNS };
    };
    $data{'tts'}{'cfg'}{'avatar'}{'viewer'}{'running'} = 0;
    local $ENV{'XDG_RUNTIME_DIR'};
    delete $ENV{'XDG_RUNTIME_DIR'};
    my $base = "$tmp/run";
    mkdir $base,        0700;
    mkdir "$base/$UID", 0700;
    $data{'tts'}{'path'}{'runtime_base'} = $base;
    delete $data{'tts'}{'player'};
    open( my $pf, '>', "$tmp/pcm" ) or die;
    print {$pf} "00-03: HDMI 0 : HDMI 0 : playback 1\n01-00: "
        . "USB Audio : USB Audio : playback 1 : capture 1\n";
    close $pf;
    $data{'tts'}{'path'}{'proc_asound_pcm'} = "$tmp/pcm";
    my $play = sub {
        my $id = shift;
        $data{'tts'}{'ref'}{$id}
            = { 'ref' => $id, 'state' => 'ready', 'profile' => {} };
        $data{'tts'}{'play'}{'active'} = undef;
        $code{'tts.player.start'}->( { 'ref' => $id, 'id' => "e-$id" } );
        my $run = $RUNS[-1];
        my ($dev) = grep {m|\A--audio-device=|} @{ $run->{'cmd'} };
        return ( $dev, $run );
    };

    ## no sound server : first non hdmi alsa device, cached, logged once ##
    @LOG = ();
    my ( $dev, $run ) = $play->('A1');
    ok( ( $dev // '' ) eq '--audio-device=alsa/plughw:1,0',
        'no sound server picks the first non hdmi alsa device'
    );
    ok( $run->{'cmd'}[-1] eq "$tmp/fake.pcm" && $run->{'cmd'}[-2] eq '--',
        'the file stays after -- at the end' );
    ok( !exists $run->{'env'}{'XDG_RUNTIME_DIR'},
        'no runtime dir passed without a sound server'
    );
    unlink "$tmp/pcm";
    ($dev) = $play->('A2');
    ok( ( $dev // '' ) eq '--audio-device=alsa/plughw:1,0',
        'alsa choice cached' );
    ok( scalar( grep {m|audio device alsa/plughw:1,0|} @LOG ) == 1,
        'alsa choice logged once' );

    ## stderr : last line kept, paths masked, carried by the error log ##
    $code{'tts.player.stderr'}->( "[ao/alsa] opening device default\n", 2 );
    $code{'tts.player.stderr'}
        ->( "Playback open error: Host is down $tmp/fake.pcm\n", 2 );
    $data{'tts'}{'play'}{'active'}{'exit'} = 2;
    @LOG = ();
    $code{'tts.player.gone'}->( 'eof', 2 );
    ok( scalar(
            grep {
                m|ended with an error : Playback open error: Host is down \[path\]\z|
            } @LOG
        ),
        'error log carries the last stderr line, path masked'
    );

    ## user sound server : mpv default, runtime dir passed ##
    my $sock = IO::Socket::UNIX->new(
        'Type'   => IO::Socket::UNIX::SOCK_STREAM(),
        'Local'  => "$base/$UID/pipewire-0",
        'Listen' => 1
    ) or die "socket : $OS_ERROR";
    ( $dev, $run ) = $play->('B1');
    ok( !defined $dev, 'sound server keeps the mpv default device' );
    ok( ( $run->{'env'}{'XDG_RUNTIME_DIR'} // '' ) eq "$base/$UID",
        'sound server runtime dir passed into the player env'
    );

    ## cfg device wins over everything ##
    $data{'tts'}{'cfg'}{'audio_device'} = 'alsa/plughw:0,0';
    ($dev) = $play->('C1');
    ok( ( $dev // '' ) eq '--audio-device=alsa/plughw:0,0',
        'tts.cfg.audio_device passed as --audio-device'
    );
    delete $data{'tts'}{'cfg'}{'audio_device'};
    undef $sock;
    $data{'tts'}{'play'}{'active'} = undef;
    $code{$ARG} = $stub{$ARG} for keys %stub;
}

##[ native records ]##########################################################

{
    open( my $fh, '<:raw', "$dir/state/avatar-alpha.p7" ) or die;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $t = <$fh>;
    close $fh;
    ok( $t        =~ m{^cand\.g1-01\.a\.small-clarity\.answer = true$}m
            && $t =~ m{^selected_how = }m
            && $t !~ m|[{}]|,
        'record is native p7 lines'
    );
    my $mode = ( stat "$dir/state/avatar-alpha.p7" )[2] & 0777;
    ok( $mode == 0600, 'record file owner-only' );
}

##[ render \ score phases, rerender retires older generations ]###############

{
    my $saved = $data{'tts'}{'avatar'}{'rec'};
    my $r     = call_cmd( 'avatar-rerender', 'epsilon' );
    my $rec   = $data{'tts'}{'avatar'}{'rec'}{'epsilon'};
    ## only epsilon in the manifest : other zenki's jobs stay out ##
    $data{'tts'}{'avatar'}{'rec'}      = { 'epsilon' => $rec };
    $data{'tts'}{'avatar'}{'inflight'} = undef;
    $rec->{'cand'}{'g1-01'}{'state'}   = 'rendered';
    my $job = $code{'tts.avatar.next_job'}->();
    ok( $job && $job->{'kind'} eq 'render' && $job->{'cid'} eq 'g1-02',
        'phases : a queued render goes before a rendered score'
    );
    $rec->{'cand'}{$ARG}{'state'}    = 'rendered' for qw| g1-02 g1-04 |;
    $rec->{'cand'}{'g1-03'}{'state'} = 'rendering';
    $job                             = $code{'tts.avatar.next_job'}->();
    ok( !$job, 'phases : no score job while a candidate is rendering' );
    $rec->{'cand'}{'g1-03'}{'state'} = 'failed';
    $job = $code{'tts.avatar.next_job'}->();
    ok( $job && $job->{'kind'} eq 'score' && $job->{'cid'} eq 'g1-01',
        'phases : scores once every candidate is rendered or failed'
    );

    ## two zenki : one active at a time, renders then scores, no interleave ##
    my $zeta = {
        'zenka'      => 'zeta',
        'generation' => 1,
        'cand'       => {
            map {
                ( "g1-0$ARG" =>
                        { 'generation' => 1, 'state' => 'queued', 'a' => {} }
                )
            } 1 .. 2
        }
    };
    $data{'tts'}{'avatar'}{'rec'}{'zeta'} = $zeta;
    $zeta->{'cand'}{'g1-01'}{'state'}     = 'rendering';
    $job                                  = $code{'tts.avatar.next_job'}->();
    ok( !$job, 'a zenka waiting for its render holds every other job back' );
    $zeta->{'cand'}{'g1-01'}{'state'} = 'queued';
    my @order;
    for ( 1 .. 80 ) {
        $job = $code{'tts.avatar.next_job'}->() // last;
        push @order, "$job->{'zenka'} $job->{'kind'}";
        my $c = $data{'tts'}{'avatar'}{'rec'}{ $job->{'zenka'} }{'cand'}
            { $job->{'cid'} };
        if ( $job->{'kind'} eq 'render' ) {
            $c->{'state'} = 'rendering';
            ok( !$code{'tts.avatar.next_job'}->(),
                'nothing while the render is in the invoke queue' )
                if $job->{'zenka'} eq 'zeta' and $job->{'cid'} eq 'g1-01';
            $c->{'state'} = 'rendered';
        } else {
            $c->{'a'}{ $job->{'crit'} }{'answer'} = 'true';
        }
    }
    my @runs;
    foreach my $o (@order) {
        push @runs, $o if not @runs or $runs[-1] ne $o;
    }
    ok( "@runs" eq 'epsilon score zeta render zeta score',
        'phases : one zenka at a time, renders then scores [ '
            . join( ' > ', @runs ) . ' ]'
    );
    $zeta->{'cancelled'} = 1;

    ## rerender : the older generation retires, the avatar stays ##
    $rec->{'selected'} = 'g1-02';
    $r = call_cmd( 'avatar-rerender', 'epsilon' );
    my $g1 = $rec->{'cand'};
    ok( $r->{'mode'} eq 'true' && ( $r->{'data'} =~ m{4 retired} ? 1 : 0 ),
        'rerender reports the retired candidates' );
    ok( $g1->{'g1-01'}{'state'} eq 'retired'
            && $g1->{'g1-01'}{'retired_from'} eq 'rendered'
            && $g1->{'g1-03'}{'retired_from'} eq 'failed',
        'retired : state kept as retired_from'
    );
    ok( $g1->{'g1-02'}{'state'} eq 'rendered'
            && $g1->{'g1-02'}{'retired'}
            && $rec->{'selected'} eq 'g1-02',
        'the current avatar keeps its state, carries the flag'
    );
    ok( keys %{$g1} == 8 && $g1->{'g2-01'}{'state'} eq 'queued',
        'records kept for history beside the new generation'
    );
    my %seen;
    $g1->{$ARG}{'state'} = 'rendered' for grep {m{\Ag2-}} keys %{$g1};

    for ( 1 .. 40 ) {
        $job = $code{'tts.avatar.next_job'}->() // last;
        $seen{ $job->{'cid'} }++;
        $g1->{ $job->{'cid'} }{'a'}{ $job->{'crit'} }{'answer'} = 'true';
    }
    ok( keys %seen && !grep( {m{\Ag1-}} keys %seen ),
        'retired candidates never render or score again'
    );
    $g1->{'g1-04'}{'state'} = 'rendered';    ## a late render reply ##
    ok( !$code{'tts.avatar.next_job'}->(),
        'a late render of a retired candidate is not scored' );
    $r = call_cmd( 'avatar-rerender', 'epsilon' );
    ok( $g1->{'g2-01'}{'state'} eq 'retired'
            && ( $r->{'data'} =~ m{4 retired} ? 1 : 0 ),
        'a later rerender retires only the newly older ones'
    );
    open( my $fh, '<:raw', "$dir/state/avatar-epsilon.p7" ) or die;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $t = <$fh>;
    close $fh;
    ok( $t =~ m{^cand\.g1-01\.state = retired$}m
            && $t =~ m{^cand\.g1-01\.retired_from = rendered$}m,
        'retired state saved in the record'
    );
    $data{'tts'}{'avatar'}{'rec'} = $saved;
}

say "\n$pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,,,,...,...,.,.,.,.,,,,,,,.,..,,...,,,.,.,,,..,,...,..,,...,,..,,..,,.,,.,.,
#Q3KWNGFZEAB44RGDCREIG6K4QML2U5S3WFDAI52TOV4EDZZBG7RLTZZRTUTTY3WRNVLOU7RD3GU5S
#\\\|OJL5DVVTK5GOAEIET4JT6NYKD3E5BLZN55SXQOQ5U45AXHSWPS4 \ / AMOS7 \ YOURUM ::
#\[7]FXBFBCMQCFTEXJSAHFYRNL4FRYODRG4QOAYOFYXUQTH6EX2O2UAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
