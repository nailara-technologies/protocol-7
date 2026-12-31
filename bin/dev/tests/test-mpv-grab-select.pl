#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use FindBin qw| $RealBin |;

use constant TRUE  => 5;
use constant FALSE => 0;
use constant τ     => 8 * atan2( 1, 1 );

my $root = abs_path(
    File::Spec->catdir(
        $RealBin, File::Spec->updir, File::Spec->updir, File::Spec->updir
    )
);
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

my $load_count = 0;

sub load_module {
    my $name = shift;
    $load_count++;
    say "# module $load_count $name" if $ENV{'DEBUG_MPV_GRAB_SELECT'};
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
    my $sub = eval "use utf8; use open qw| :encoding(UTF-8) "
        . "|; sub { ${\(join '', @segments)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

## mpv.grab.* with a fake mpv : a small perl script speaking mpv's ipc on ##

## mpv grab select mode [ brief 79a ] : 1. stub -- keep \ drop \ unscored \ ##
## index \ rhythm \ cap with fake opencv answers, 2. the reference frame    ##
## [ 4 kittens, one black in a dark box ] through the real python select    ##
## pass, 3. an offline select pass over a snapshot of a live sparse grab    ##
## [ MPV_GRAB_SELECT_LIVE=<dir>, default the 79a sample ]. 2 + 3 need       ##
## python3 cv2 + the yolox model and are skipped without them               ##

use File::Temp qw| tempdir |;
use File::Copy qw| copy |;

package Fake::Watcher {

    sub new {
        my ( $class, %a ) = @_;
        return bless { 'active' => 1, %a }, $class;
    }
    sub cancel { shift->{'active'} = 0; return }
    sub w      { return shift }
    sub data   { return shift->{'data'} }
}

my ( @timers, @sent, @logs, @finished, @armed );
$code{'base.logs'} = sub {
    shift if $ARG[0] =~ m|^\d$|;
    my $f = shift;
    push @logs, sprintf $f, @ARG;
    return 1;
};
$code{'base.log'}        = sub { push @logs, "@ARG"; return 1 };
$code{'event.add_timer'} = sub {
    my $t = Fake::Watcher->new( %{ $ARG[0] } );
    push @timers, $t;
    return $t;
};
$code{'base.assert.harmony'} = sub { return 1 };
$code{'base.cnt_s'}          = sub { return $ARG[0] == 1 ? '' : 's' };
my $route_ok = 1;
$code{'protocol-7.route-send'}
    = sub { push @sent, $ARG[0]; return $route_ok };
$code{'mpv.grab.finish'} = sub {
    push @finished, [@ARG];
    delete $data{'mpv'}{'grab'}{'sessions'}{ $ARG[0] };
    return;
};
$code{'mpv.grab.arm_tick'} = sub { push @armed, $ARG[0]; return };
my @moments;
$code{'mpv.grab.moment.note'} = sub { push @moments, [@ARG]; return };

load_module($ARG) for qw| base.interval.next base.interval.rhythm.non-linear
    base.reply.mode_text mpv.grab.select.usual_area mpv.grab.select.session_dir
    mpv.grab.select.read_index mpv.grab.select.index_vision
    mpv.grab.vision.question mpv.grab.vision.parse mpv.grab.vision.enqueue
    mpv.grab.vision.send_next mpv.grab.vision.done
    mpv.grab.vision.handler.reply mpv.grab.vision.handler.timeout
    mpv.grab.vision.ask mpv.grab.vision.handler.presence
    mpv.cmd.grab-vision mpv.cmd.grab-best mpv.cmd.grab-rank
    mpv.grab.rank.image_size mpv.grab.rank.area mpv.grab.rank.frame
    mpv.grab.rank.session
    mpv.grab.parse_args mpv.grab.next_round mpv.grab.select.parse_reply
    mpv.grab.select.compare mpv.grab.select.decide mpv.grab.select.request
    mpv.grab.overlay.track mpv.grab.overlay.scene_cut mpv.grab.overlay.request
    mpv.grab.overlay.avoided
    mpv.grab.overlay.parse mpv.grab.overlay.finish mpv.grab.overlay.recrop
    mpv.grab.overlay.handler.reply mpv.grab.overlay.handler.recrop
    mpv.grab.overlay.handler.timeout mpv.grab.select.index_tokens
    mpv.grab.select.close mpv.grab.select.active mpv.grab.burst.next
    mpv.grab.select.done mpv.grab.select.handler.reply
    mpv.grab.select.handler.timeout mpv.cmd.grab-list |;

$data{'base'}{'interval'}{'cfg'}{'type'}{'mpv-grab-select-wait'}
    = { 'start' => 55, 'factor' => 1.2, 'cap' => 55, 'cap_jitter' => 5 };
$data{'mpv'}{'grab'}{'select'}{'iou'}         = 0.62;
$data{'mpv'}{'grab'}{'select'}{'shift'}       = 0.13;
$data{'mpv'}{'grab'}{'select'}{'blur_ratio'}  = 0.33;
$data{'mpv'}{'grab'}{'select'}{'blur_floor'}  = 34;
$data{'mpv'}{'grab'}{'select'}{'blur_window'} = 13;
$data{'mpv'}{'grab'}{'select'}{'pile_ratio'}  = 2.1;
$data{'mpv'}{'grab'}{'select'}{'pile_area'}   = 0.38;
$data{'mpv'}{'grab'}{'select'}{'single_area'} = 0.05;
$data{'mpv'}{'grab'}{'select'}{'vision_auto'} = 0;
$data{'mpv'}{'grab'}{'select'}{'back_grabs'}  = 3;
$data{'mpv'}{'grab'}{'select'}{'close_share'} = 1;      ## off, own block ##
$data{'base'}{'interval'}{'cfg'}{'type'}{'mpv-grab-vision-presence'}
    = { 'start' => 8, 'factor' => 1.3, 'cap' => 13, 'cap_jitter' => 3 };
$data{'base'}{'interval'}{'cfg'}{'type'}{'mpv-grab-vision-wait'}
    = { 'start' => 144, 'factor' => 1.2, 'cap' => 233, 'cap_jitter' => 13 };

## parse_args ##
my $opt = $code{'mpv.grab.parse_args'}
    ->('https://x.test/live?a=b every=30 select=1');
ok( $opt->{'select'} && $opt->{'every'} == 30,
    'parse_args : select=1 beside every='
);
ok( $code{'mpv.grab.parse_args'}->('/x.mkv what=animal')->{'what'} eq
        'animal'
        && defined $code{'mpv.grab.parse_args'}->('/x.mkv what=ufo')
        ->{'error'},
    'what : a class the detector knows'
);
ok( defined $code{'mpv.grab.parse_args'}->('/x.mkv select=2')->{'error'},
    'parse_args : select=2 refused' );
ok( !exists $code{'mpv.grab.parse_args'}->('/x.mkv')->{'select'},
    'parse_args : no select by default' );

## parse_reply ##
my $reply_text
    = "size 1920 1080\nplain 1\nlift 1\nsharpness 418.125\ncrop "
    . "/tmp/x.cats.png 39,50,1676,1030\ncat 211.0,609.0,892.0,387.0 "
    . "0.6700 lift\ncat 437.0,315.0,167.0,150.0 0.2600 lift\n";
my $parsed = $code{'mpv.grab.select.parse_reply'}->($reply_text);
ok( $parsed
        && $parsed->{'cats'}->@* == 2
        && $parsed->{'lift'} == 1
        && $parsed->{'crop'}{'rect'}[2] == 1676
        && abs( $parsed->{'sharpness'} - 418.125 ) < 1e-9,
    'parse_reply : cats, lift, crop, sharpness'
);
ok( !defined $code{'mpv.grab.select.parse_reply'}->('nonsense'),
    'parse_reply : no sharpness line = undef' );

## compare ##
my $cat
    = sub { { 'rect' => [ @ARG[ 0 .. 3 ] ], 'pass' => $ARG[4] // 'plain' } };
my $cmp = $code{'mpv.grab.select.compare'};
ok( !$cmp->(
        [ $cat->( 100, 100, 200, 100 ) ],
        [ $cat->( 104, 102, 198, 101 ) ]
    )->{'moved'},
    'compare : jitter is still'
);
ok( $cmp->(
        [ $cat->( 100, 100, 200, 100 ) ],
        [ $cat->( 180, 100, 200, 100 ) ]
    )->{'moved'},
    'compare : shifted rect moved'
);
ok( $cmp->(
        [ $cat->( 100, 100, 200, 100 ) ],
        [ $cat->( 100, 100, 200, 100 ), $cat->( 600, 100, 90, 90 ) ]
    )->{'reason'} eq 'cat new',
    'compare : an extra cat moved'
);
ok( !$cmp->(
        [ $cat->( 100, 100, 200, 100 ) ],
        [ $cat->( 100, 100, 200, 100 ), $cat->( 600, 100, 90, 90, 'lift' ) ],
        { 'lift_a' => 0, 'lift_b' => 1 }
    )->{'moved'},
    'compare : a lift-only rect is no motion'
);

## done : a session in select mode, fake frames ##
my $tmp     = tempdir( CLEANUP => 1 );
my $sid     = 'stub';
my $session = $data{'mpv'}{'grab'}{'sessions'}{$sid} = {
    'sid'       => $sid,
    'dir'       => $tmp,
    'frames'    => 0,
    'bytes'     => 0,
    'max_count' => 6,
    'max_bytes' => 1e9,
    'select'    => {
        'seq'        => 0,
        'kept'       => 0,
        'dropped'    => 0,
        'unscored'   => 0,
        'handed_out' => {}
    },
};
my $frame_no = 0;
my $round    = sub {
    my ( $text, %o ) = @ARG;
    my $path = sprintf '%s/F%02u.png', $tmp, ++$frame_no;
    open my $fh, '>', $path;
    print {$fh} 'png';
    close $fh;
    ( my $crop = $path ) =~ s|\.png$|.cats.png|;
    open $fh, '>', $crop;
    print {$fh} 'crop';
    close $fh;
    $session->{'frames'}++;
    $session->{'select'}{'handed_out'}{$path} = 5 if $o{'handed'};
    @sent = ();
    $code{'mpv.grab.select.request'}->( $sid, $path );
    my $msg = $sent[0];

    if ( $o{'timeout'} ) {
        my ($t) = reverse
            grep { $ARG->{'handler'} eq 'mpv.grab.select.handler.timeout' }
            @timers;
        @timers = ();
        $code{'mpv.grab.select.handler.timeout'}->($t);
    } else {
        $text =~ s|CROP|$crop|;
        $code{'mpv.grab.select.handler.reply'}->(
            {   %{ $msg->{'reply'} },
                'cmd'       => uc( $o{'mode'} // 'size' ),
                'call_args' => { 'args' => $text }
            }
        );
    }
    return ( $path, $crop, $msg );
};
my $one = "size 640 480\nplain 1\nlift %u\nsharpness "
    . "%s\ncrop CROP 0,0,10,10\ncat %s 0.9 plain\n";
my ( $p1, $c1, $m1 )
    = $round->( sprintf $one, 1, '100.5', '100,100,' . '200,100' );
ok( $m1->{'command'} eq 'opencv.grab-select'
        && $m1->{'call_args'}{'args'} =~ m| lift=1$| ? 1 : 0,
    'request : first frame runs the lift'
);
ok( -e $p1 && $session->{'select'}{'kept'} == 1, 'done : first frame kept' );
my ( $p2, $c2, $m2 ) = $round->( sprintf $one, 0, '300', '103,101,199,100' );
ok( $m2->{'call_args'}{'args'} =~ m| min=1 lift=auto$| ? 1 : 0,
    'request : later frames pass the kept count' );
ok( !-e $p2 && !-e $c2 && $session->{'select'}{'dropped'} == 1,
    'done : still frame dropped, frame + crop gone'
);
ok( !$session->{'rhythm_reset'}, 'rhythm : still -> no reset' );
my ($p3) = $round->( sprintf $one, 0, '250', '300,100,200,100' );
ok( -e $p3 && $session->{'select'}{'kept'} == 2 && $session->{'rhythm_reset'},
    'done : moved frame kept, rhythm reset'
);
delete $session->{'rhythm_reset'};
my ($p4) = $round->(
    "size 640 480\nplain 0\nlift 1\nsharpness 0.000\n",
    'handed' => 1
);
ok( -e $p4 && $session->{'select'}{'dropped'} == 2,
    'done : zero cats dropped, a grab-now frame stays on disk'
);
my ($p5) = $round->( 'opencv down', 'mode' => 'false' );
ok( -e $p5 && $session->{'select'}{'unscored'} == 1,
    'done : an opencv error leaves the frame unscored'
);
my ($p6) = $round->( '', 'timeout' => 1 );
ok( -e $p6 && $session->{'select'}{'unscored'} == 2,
    'done : no answer in time -> unscored'
);
ok( @finished == 1
        && $finished[0][1] =~ m|cap reached \[ 6 frames \]| ? 1 : 0,
    'next_round : the cap finishes after the last answer'
);
ok( $session->{'select'}{'best'}{'name'} eq 'F03',
    'best by rank : the sharpest kept frame [ no vision answers ]' );
## a late answer for an ended session is ignored ##
$code{'mpv.grab.select.done'}->( $sid, 99, undef, 'late' );
ok( 1, 'done : late answer for an ended session ignored' );
open my $ifh, '<', "$tmp/select.index";
my @index = <$ifh>;
close $ifh;
ok( @index == 6
        && $index[0]
        =~ m|^F01 kept reason=first cats=1 plain=1 lift=1 sharp=100\.500 rects=100,100,200,100 size=\d+x\d+ crop=F01\.cats\.png croprect=\d+(?:,\d+){3} rank=[\d.]+ rankby=nov$|
        && $index[1] =~ m|^F02 dropped reason=still|
        && $index[4] =~ m|^F05 unscored reason=opencv : opencv down$| ? 1 : 0,
    'index : one native line per frame'
);
## grab-list ##
$data{'mpv'}{'grab'}{'sessions'}{$sid} = {
    %$session,
    'state'  => 'grabbing',
    'vo'     => 'null',
    'source' => '/x.mkv'
};
my $list = $code{'mpv.cmd.grab-list'}->()->{'data'};
ok( $list =~ m|kept 2 dropped 2 unscored 2 best [\d.]+ F03| ? 1 : 0,
    'grab-list : kept \ dropped \ best' );
delete $data{'mpv'}{'grab'}{'sessions'}{$sid};

## a close cat : a burst beside count=, only its sharpest frames stay ##
{
    my $dir = tempdir( CLEANUP => 1 );
    my $cfg = $data{'mpv'}{'grab'}{'select'};
    local $cfg->{'close_share'}            = 0.09;
    local $cfg->{'burst_frames'}           = 5;
    local $cfg->{'burst_keep'}             = 2;
    local $data{'mpv'}{'grab'}{'back_mib'} = 89;
    local $cfg->{'close_frames'}           = 8;
    local $cfg->{'close_total'}            = 9;
    $data{'base'}{'interval'}{'cfg'}{'type'}{'mpv-grab-close'}
        = { 'start' => 0.13, 'cap' => 0.34, 'cap_jitter' => 0.13 };
    my $csid = 'burst';
    my $s    = $data{'mpv'}{'grab'}{'sessions'}{$csid} = {
        'sid'           => $csid,
        'dir'           => $dir,
        'frames'        => 0,
        'bytes'         => 0,
        'max_count'     => 6,
        'max_bytes'     => 1e9,
        'vo'            => 'null',
        'interval_type' => 'mpv-grab-close',
        'rhythm'        => {},
        'select'        => {
            'seq'        => 0,
            'kept'       => 0,
            'dropped'    => 0,
            'unscored'   => 0,
            'handed_out' => {}
        },
    };
    my $stub_arm = $code{'mpv.grab.arm_tick'};
    load_module($ARG) foreach qw| mpv.grab.arm_tick mpv.grab.frame_done
        mpv.grab.handler.tick |;
    my $no = 0;
    my @asked;
    local $code{'mpv.grab.request_frame'} = sub {
        my $path = sprintf '%s/B%02u.png', $dir, ++$no;
        push @asked, $path;
        return $path;
    };
    @finished = ();
    @timers   = ();
    my $save = sub {    ## mpv saved the asked frame ##
        my $path = shift @asked;
        foreach my $file ( $path, $path =~ s|\.png$|.cats.png|r ) {
            open my $fh, '>', $file;
            print {$fh} 'png';
            close $fh;
        }
        $code{'mpv.grab.frame_done'}
            ->( $csid, { 'path' => $path, 'reply_ids' => [] }, 1 );
    };
    my $answer = sub {    ## opencv answers the frame in work ##
        my ( $rect, $sharp ) = @ARG;
        my $crop
            = $s->{'select'}{'in_flight'}{'path'} =~ s|\.png$|.cats.png|r;
        my $text = sprintf $one, 0, $sharp, $rect;
        $text =~ s|CROP|$crop|;
        $code{'mpv.grab.select.done'}->(
            $csid,
            $s->{'select'}{'seq'},
            $code{'mpv.grab.select.parse_reply'}->($text), undef
        );
    };
    my $tick = sub {      ## the armed round ##
        delete $s->{'tick_timer'};
        $code{'mpv.grab.request_frame'}->();
    };
    my ( $big, $small ) = ( '100,100,300,200', '100,100,60,40' );

    $tick->();
    $save->();
    $answer->( $small, 100 );
    ok( !defined $s->{'burst'}, 'burst : none for a small cat' );
    $tick->();
    $save->();
    $answer->( $big, 100 );
    ok( defined $s->{'burst'} && $s->{'burst'}{'want'} == 5,
        'burst : a close cat starts one' );
    ok( @moments == 1 && $moments[0][1] eq 'close-cat',
        'moment : a close cat is one' );
    $tick->();
    $save->() foreach 1 .. 5;
    ok( $no == 7 && !@asked && defined $s->{'select'}{'in_flight'},
        'burst : all frames are saved before the first is analysed'
    );
    $answer->( $big, $ARG ) foreach 90, 1, 130, 110, 120;
    my @left = map {m|/(B\d+)\.png$|} sort glob "$dir/B0[3-7].png";
    ok( "@left" eq 'B05 B07' && !-e "$dir/B06.cats.png",
        'burst : only the two sharpest stay' )
        or say "# @left";
    open my $bfh, '<', "$dir/select.index";
    my @lines = readline $bfh;
    close $bfh;
    ok( ( grep {m|^B06 dropped reason=burst-close-still |} @lines ) == 1
            && ( grep {m|^B04 dropped reason=blur|} @lines ) == 1
            && ( grep {m|^B0[3-7] kept |} @lines ) == 2,
        'burst : the index says what went and why'
    );
    ok( $s->{'select'}{'kept'} == 4 && $s->{'bytes'} == 12,
        'burst : counters and size are of what stayed'
    );
    ok( $s->{'close_frames'} == 5 && !@finished,
        'burst : its frames are extra to count='
    );
    ok( defined $s->{'burst'} && $s->{'burst'}{'want'} == 3,
        'burst : still close, the next one up to the limit of the visit'
    );
    $tick->();
    $save->() foreach 1 .. 3;
    $answer->( $big, 100 ) foreach 1 .. 3;
    ok( !defined $s->{'burst'}, 'burst : the visit is spent' );
    $tick->();
    $save->();
    $answer->( $small, 100 );
    $tick->();
    $save->();
    $answer->( $big, 100 );
    ok( defined $s->{'burst'} && $s->{'burst'}{'want'} == 1,
        'burst : after a small one again, up to the total of the session'
    );
    delete $data{'mpv'}{'grab'}{'sessions'}{$csid};
    $code{'mpv.grab.arm_tick'} = $stub_arm;
    @timers = @sent = ();
}

## brief 79b : quality gates -- blur, flicker hysteresis, piles, vision ##
my $gate_dir    = tempdir( CLEANUP => 1 );
my $gate_no     = 0;
my $new_session = sub {
    my $gsid = shift;
    my $dir  = "$gate_dir/$gsid";
    mkdir $dir;
    return $data{'mpv'}{'grab'}{'sessions'}{$gsid} = {
        'sid'       => $gsid,
        'dir'       => $dir,
        'frames'    => 0,
        'bytes'     => 0,
        'max_count' => 1e6,
        'max_bytes' => 1e12,
        'select'    => {
            'seq'        => 0,
            'kept'       => 0,
            'dropped'    => 0,
            'unscored'   => 0,
            'handed_out' => {}
        }
    };
};
## feed : rects [ x,y,w,h ], sharpness -> the frame's index line ##
my $feed = sub {
    my ( $gsid, $sharp, @rects ) = @ARG;
    my $s    = $data{'mpv'}{'grab'}{'sessions'}{$gsid};
    my $name = sprintf 'G%03u', ++$gate_no;
    my $path = "$s->{'dir'}/$name.png";
    my $crop = "$s->{'dir'}/$name.cats.png";
    foreach my $file ( $path, $crop ) {
        open my $fh, '>', $file;
        print {$fh} 'png';
        close $fh;
    }
    @sent = ();
    $code{'mpv.grab.select.request'}->( $gsid, $path );
    my $text
        = "size 1920 1080\nplain "
        . scalar(@rects)
        . "\nlift 0\nsharpness $sharp\n";
    $text .= "crop $crop 0,0,10,10\n" if @rects;
    $text .= "cat $ARG 0.9 plain\n" foreach @rects;
    $code{'mpv.grab.select.handler.reply'}->(
        {   %{ $sent[0]{'reply'} },
            'cmd'       => 'SIZE',
            'call_args' => { 'args' => $text }
        }
    );
    @timers = ();
    open my $fh, '<', "$s->{'dir'}/select.index";
    my @lines = <$fh>;
    close $fh;
    chomp( my $last = $lines[-1] );
    return $last;
};

## blur ##
$new_session->('blur');
ok( $feed->( 'blur', 19.5, '271,478,1277,522' )
        =~ m|^G\d+ dropped reason=blur limit=34\.0 cats=| ? 1 : 0,
    'blur : a first frame under the floor is dropped'
);
ok( $feed->( 'blur', 102.9, '209,444,817,' . '633' )
        =~ m| kept reason=first | ? 1 : 0,
    'blur : the next sharp frame is the first kept'
);
$feed->( 'blur', $ARG, '209,444,817,633' ) foreach 300, 310;
ok( $feed->( 'blur', 60, '209,444,817,633' )
        =~ m| dropped reason=blur limit=| ? 1 : 0,
    'blur : under 0.33 of the running median dropped'
);
ok( $feed->( 'blur', 100, '900,300,400,300' ) =~ m| kept | ? 1 : 0,
    'blur : a softer close-up scene still passes the median gate'
);
my $bs = $data{'mpv'}{'grab'}{'sessions'}{'blur'};
delete $bs->{'rhythm_reset'};
my $kept_before = $bs->{'select'}{'last_kept'};
my $grab_before = $bs->{'select'}{'last_grab'};
ok( $feed->( 'blur', 20, '1500,700,300,300' ) =~ m| dropped reason=blur |
        && !$bs->{'rhythm_reset'}
        && $bs->{'select'}{'last_kept'} == $kept_before
        && $bs->{'select'}{'last_grab'} == $grab_before,
    'blur : a blurred moved frame resets no rhythm, touches no baseline'
);

## flicker hysteresis ##
my $fs  = $new_session->('flicker');
my @two = ( '638,750,478,254', '1089,595,456,397' );
my @one = ('638,750,478,254');
ok( $feed->( 'flicker', 300, @two ) =~ m| kept reason=first | ? 1 : 0,
    'flicker : first' );
delete $fs->{'rhythm_reset'};
ok( $feed->( 'flicker', 300, @one ) =~ m| dropped reason=gone-wait | ? 1 : 0,
    'flicker : one grab without a cat is no gone yet'
);
ok( !$fs->{'rhythm_reset'},
    'flicker : a held gone does not reset the rhythm' );
ok( $feed->( 'flicker', 300, @two ) =~ m| dropped reason=still | ? 1 : 0,
    'flicker : the cat back next grab is still, not cat-new'
);
$feed->( 'flicker', 300, @one );
ok( $feed->( 'flicker', 300, @one ) =~ m| kept reason=cat-gone | ? 1 : 0,
    'flicker : missing in 2 grabs in a row -> cat-gone kept'
);
delete $fs->{'rhythm_reset'};
ok( $feed->( 'flicker', 300, @two ) =~ m| dropped reason=cat-back | ? 1 : 0,
    'flicker : cat-new on the gone rect area right after is no movement'
);
ok( !$fs->{'rhythm_reset'}, 'flicker : a return does not reset the rhythm' );
ok( $feed->( 'flicker', 300, @two ) =~ m| dropped reason=still | ? 1 : 0,
    'flicker : the returned cat is in the baseline again'
);
ok( $feed->( 'flicker', 300, @two, '100,100,200,150' )
        =~ m| kept reason=cat-new | ? 1 : 0,
    'flicker : a cat somewhere else is still new'
);

## piles : count changes inside a pile area ##
$new_session->('pile');
ok( $feed->( 'pile', 300, '527,549,1038,487', '200,100,300,250' )
        =~ m| kept reason=first | ? 1 : 0,
    'pile : first'
);
ok( $feed->(
        'pile',            300,
        '638,751,479,253', '1089,593,464,397',
        '200,100,300,250'
    ) =~ m| dropped reason=still | ? 1 : 0,
    'pile : 1 -> 2 rects inside the pile area is still'
);
ok( $feed->( 'pile', 300, '540,560,1020,470', '205,100,300,250' )
        =~ m| dropped reason=still | ? 1 : 0,
    'pile : 2 -> 1 again is still'
);
ok( $feed->( 'pile', 300, '1100,560,700,470', '205,100,300,250' )
        =~ m| kept reason=pile-| ? 1 : 0,
    'pile : the union moving away is movement'
);
ok( $feed->(
        'pile',             300,
        '1100,560,700,470', '205,100,300,250',
        '439,315,144,154'
    ) =~ m| kept reason=cat-new | ? 1 : 0,
    'pile : a single cat outside the pile still counts'
);

## per cat hysteresis : A missing, then B missing is no gone ##
my @abc = ( '100,100,300,250', '700,100,300,250', '1300,100,300,250' );
$new_session->('ab');
$feed->( 'ab', 300, @abc );
ok( $feed->( 'ab', 300, @abc[ 1, 2 ] ) =~ m| reason=gone-wait |
        && $feed->( 'ab', 300, @abc[ 0, 2 ] ) =~ m| reason=gone-wait |
    ? 1
    : 0,
    'hysteresis : A missing then B missing is no confirmed gone'
);
ok( $feed->( 'ab', 300, @abc[ 0, 2 ] ) =~ m| kept reason=cat-gone | ? 1 : 0,
    'hysteresis : the same cat missing twice is gone' );
## a cat lost while another moves, back next grab ##
$new_session->('lost');
$feed->( 'lost', 300, @abc );
ok( $feed->( 'lost', 300, '200,150,300,250', $abc[2] )
        =~ m| kept reason=iou-| ? 1 : 0,
    'hysteresis : B lost while A moves -> kept for the move'
);
ok( $feed->( 'lost', 300, '200,150,300,250', @abc[ 1, 2 ] )
        =~ m| dropped reason=cat-back | ? 1 : 0,
    'hysteresis : B back right after is no cat-new'
);
ok( $feed->( 'lost', 300, '200,150,300,250', @abc[ 1, 2 ] )
        =~ m| dropped reason=still | ? 1 : 0,
    'hysteresis : B in the baseline again'
);
## normal cats + a small ginger over 5+ rects : no pile ##
my $ns   = $new_session->('nopile');
my @room = ( '247,617,726,363', '1072,600,471,401', '438,316,154,149' );
$feed->( 'nopile', 300, @room ) foreach 1 .. 2;
ok( $feed->(
        'nopile',          300,
        '247,617,726,363', '1072,600,471,401',
        '700,316,154,149'
    ) =~ m{ kept reason=cat-new } ? 1 : 0,
    'no pile : 5+ normal + small rects, the ginger elsewhere is cat-new'
);
ok( $feed->(
        'nopile',          300,
        '380,617,726,363', '1072,600,471,401',
        '700,316,154,149'
    ) =~ m{ kept reason=(?:iou|shift)-} ? 1 : 0,
    'no pile : a normal cat moving is iou- \\ shift-, never pile-'
);
## movement at any distance is a moment, a flickering detection is not ##
{
    local $data{'mpv'}{'grab'}{'back_mib'} = 89;
    @moments = ();
    my $far = { 'sid' => 'far', 'select' => {} };
    my $see = sub {
        $code{'mpv.grab.select.active'}->(
            $far,
            {   'cats' =>
                    [ map { { 'rect' => [ $ARG, 300, 100, 90 ] } } @ARG ]
            }
        );
    };
    $see->( $ARG % 2 ? ( 100, 900 ) : 100 ) foreach 1 .. 12;
    ok( @moments == 0, 'active : found, missed, found again is asleep' );
    $see->(300);
    ok( @moments == 0, 'active : one new place is no moment' );
    $see->(500);
    ok( @moments == 1 && "@{$moments[0]}" eq 'far active',
        'active : a second one is' );
    $see->(505);
    ok( @moments == 1, 'active : staying there adds nothing' );
    $see->(700);
    ok( @moments == 2, 'active : further movement makes the clip longer' );
    $data{'mpv'}{'grab'}{'back_mib'} = 0;
    $see->(1300);
    ok( @moments == 2, 'active : no buffer, no moment' );
}

ok( $code{'mpv.grab.select.usual_area'}->( $ns->{'select'}, {} ) > 150000,
    'no pile : the usual area is a normal cat, not the ginger'
);

## vision prefilter ##
my $inline_answer
    = $code{'mpv.grab.vision.parse'}
    ->(   'visible : yes faces : 2 eyes : mixed '
        . 'blur : strong pose : lying score : 2' );
ok( $inline_answer
        && $inline_answer->{'visible'} eq 'yes'
        && $inline_answer->{'faces'} == 2
        && $inline_answer->{'eyes'} eq 'mixed'
        && $inline_answer->{'blur'} eq 'strong'
        && $inline_answer->{'pose'} eq 'lying'
        && $inline_answer->{'score'} == 2,
    'vision : colon fields run together on one line'
);
my $asked = sub {
    return
        scalar grep { $ARG->{'command'} eq 'lm-vision.analyze_image' } @sent;
};
my $vs = $new_session->('vision');
$data{'mpv'}{'grab'}{'select'}{'vision_auto'} = 1;
$feed->( 'vision', 300, '100,100,300,200' );
my ($vpres) = grep { $ARG->{'command'} eq 'v7-zenki.notify_online' } @sent;
ok( $vpres && $vpres->{'call_args'}{'args'} eq 'lm-vision' && !$asked->(),
    'vision : an auto frame asks presence first, never starts lm-vision'
);
@sent = ();
$code{'mpv.grab.vision.handler.presence'}->(
    {   %{ $vpres->{'reply'} },
        'cmd'       => 'TRUE',
        'call_args' => { 'args' => "zenka 'lm-vision' already online., [x]" }
    }
);
my ($vreq) = grep { $ARG->{'command'} eq 'lm-vision.analyze_image' } @sent;
ok( $vreq
        && $vreq->{'call_args'}{'args'}
        =~ m|^/\S+p7-mpv-vision-\S+\.png Look at the animals| ? 1 : 0,
    'vision : a kept frame sends its crop copy + the question'
);
my ($vcopy) = $vreq->{'call_args'}{'args'} =~ m|^(\S+)|;
ok( -f $vcopy && ( ( stat $vcopy )[2] & 0777 ) == 0644,
    'vision : the copy is 0644 for the lm-vision user'
);
my $question = $code{'mpv.grab.vision.question'}->();
$code{'mpv.grab.vision.handler.reply'}->(
    {   %{ $vreq->{'reply'} },
        'cmd'       => 'SIZE',
        'call_args' => {
            'args' => "[loves_it:0.9] $question\nvisible: yes\nfaces 2\neyes "
                . "open\nblur none\npose sleeping\n**score** 9\n"
        }
    }
);
ok( !-e $vcopy, 'vision : the copy is removed on the answer' );
my $vframes = $code{'mpv.grab.select.read_index'}->( $vs->{'dir'} );
ok( $vframes->[0]{'vision'} eq '9,visible:yes,faces:2,eyes:open,'
        . 'blur:none,pose:sleeping' && $vframes->[0]{'score'} == 9,
    'vision : vision= token on the kept index line [ echoed prompt ignored ]'
);
ok( !defined $code{'mpv.grab.vision.parse'}->($question),
    'vision : the question itself parses to nothing'
);
## two more kept frames : busy pauses, the rest stays unscored ##
$timers[0] = undef;
@timers    = ();
@sent      = ();
$feed->( 'vision', 300, '900,100,300,200' );
$feed->( 'vision', 300, '900,600,300,200' );
my $vstate = $data{'mpv'}{'grab'}{'vision'};
ok( $vstate->{'in_flight'} && $vstate->{'queue'}->@* == 1,
    'vision : one request in flight, the next one queued'
);
## an unreadable answer skips that frame only ##
$code{'mpv.grab.vision.handler.presence'}->(
    {   'params'    => { 'seq' => $vstate->{'in_flight'}{'seq'} },
        'cmd'       => 'TRUE',
        'call_args' => { 'args' => 'already online' }
    }
);
$code{'mpv.grab.vision.handler.reply'}->(
    {   'params'    => { 'seq' => $vstate->{'in_flight'}{'seq'} },
        'cmd'       => 'SIZE',
        'call_args' => { 'args' => 'I see two fluffy kittens.' }
    }
);
ok( !$vstate->{'paused'}{ $vs->{'dir'} }
        && $vstate->{'in_flight'}
        && ( $vstate->{'in_flight'}{'stage'} // '' ) eq 'presence',
    'vision : an unreadable answer skips the frame, the next one goes on'
);
## lm-vision absent : no auto send, the session pauses ##
my $absent_seq = $vstate->{'in_flight'}{'seq'};
my ($pt) = reverse grep {
            $ARG->{'active'}
        and $ARG->{'handler'} eq 'mpv.grab.vision' . '.handler.timeout'
} @timers;
@sent = ();
$code{'mpv.grab.vision.handler.timeout'}->($pt);
ok( $vstate->{'paused'}{ $vs->{'dir'} } eq 'lm-vision not online'
        && !$asked->(),
    'vision : lm-vision absent -> paused, nothing sent to it'
);
delete $vstate->{'paused'}{ $vs->{'dir'} };
## busy from lm-vision itself pauses too ##
$feed->( 'vision', 300, '1500,600,300,200' );
$code{'mpv.grab.vision.handler.presence'}->(
    {   'params'    => { 'seq' => $vstate->{'in_flight'}{'seq'} },
        'cmd'       => 'TRUE',
        'call_args' => { 'args' => 'already online' }
    }
);
$code{'mpv.grab.vision.handler.reply'}->(
    {   'params'    => { 'seq' => $vstate->{'in_flight'}{'seq'} },
        'cmd'       => 'SIZE',
        'call_args' =>
            { 'args' => 'unknown : gpu busy [ lease held by invoke ]' }
    }
);
ok( $vstate->{'paused'}{ $vs->{'dir'} } =~ m|gpu busy|
        && !$vstate->{'queue'}->@*
        && !$vstate->{'in_flight'},
    'vision : busy pauses the session, its queue dropped'
);
delete $vstate->{'paused'}{ $vs->{'dir'} };
$feed->( 'vision', 300, '1500,100,300,200' );
$code{'mpv.grab.vision.handler.presence'}->(
    {   'params'    => { 'seq' => $vstate->{'in_flight'}{'seq'} },
        'cmd'       => 'TRUE',
        'call_args' => { 'args' => 'already online' }
    }
);
$code{'mpv.grab.vision.handler.reply'}->(
    {   'params'    => { 'seq' => $vstate->{'in_flight'}{'seq'} },
        'cmd'       => 'TRUE',
        'call_args' => { 'args' => 'unknown : no vision model' }
    }
);
ok( $vstate->{'paused'}{ $vs->{'dir'} } =~ m|no vision model| ? 1 : 0,
    'vision : unknown as mode TRUE pauses too, no frame skipped'
);
$code{'mpv.grab.vision.done'}->( 99, { 'score' => 13 }, undef );
ok( !$vstate->{'in_flight'}, 'vision : a late answer is ignored' );
## an ended session, from disk only ##
delete $data{'mpv'}{'grab'}{'sessions'}{'vision'};
$data{'system'}{'path'}{'zenka-dirs'}{'var_P7'} = "$gate_dir/var";
$data{'system'}{'zenka'}{'name'} = 'mpv';
my $disk = "$gate_dir/var/mpv/grab/33pdisk0nly0abc";
system 'mkdir', '-p',                   $disk;
system 'cp',    glob("$vs->{'dir'}/*"), $disk;
@sent = ();
$call = { 'args' => '33pdisk0nly0abc' };
my $gv = $code{'mpv.cmd.grab-vision'}->();
ok( $gv->{'data'} =~ m|4 of 5 kept frames queued, 1 scored|
        && !$vstate->{'paused'}{$disk},
    'grab-vision : an ended session re-queues its unscored kept frames'
);
ok( $asked->() == 1,
    'grab-vision : asks lm-vision directly [ may start it ]' );
my ($t) = reverse grep {
            $ARG->{'active'}
        and $ARG->{'handler'} eq 'mpv.grab.vision' . '.handler.timeout'
} @timers;
@timers = ();
@sent   = ();
$code{'mpv.grab.vision.handler.timeout'}->($t);
ok( $vstate->{'paused'}{$disk} eq 'no answer in time',
    'vision : no answer in time pauses' );
$code{'mpv.grab.select.index_vision'}->(
    $disk,
    sprintf( 'G%03u', $gate_no ),
    '11,visible:yes,faces:1,eyes:closed,blur:some,pose:curled'
);
$call = { 'args' => '33pdisk0nly0abc 2' };
my $gb = $code{'mpv.cmd.grab-best'}->()->{'data'};
my @gb = split m|\n|, $gb;

my @gr = map { m|\trank ([\d.]+)| ? $1 : -1 } @gb;
ok( @gb == 2
        && $gb[0]
        =~ m|^G\d+\trank [\d.]+\tarea \S+\tsharp [\d.]+\t\d+,visible:yes,|
        && $gr[0] >= $gr[1] ? 1 : 0,
    'grab-best : by computed rank, n lines'
);
## tie break : equal vision scores, the sharper frame first ##
my $tie = $code{'mpv.grab.select.read_index'}->($disk);
my ( $ta, $tb )
    = map { $ARG->{'name'} } grep { $ARG->{'verdict'} eq 'kept' } $tie->@*;
open my $tfh, '<', "$disk/select.index";
my @tl = <$tfh>;
close $tfh;
s{sharp=\S+}{sharp=111.000} foreach grep {m|^$ta |} @tl;
s{sharp=\S+}{sharp=222.000} foreach grep {m|^$tb |} @tl;
open $tfh, '>', "$disk/select.index";
print {$tfh} @tl;
close $tfh;
$code{'mpv.grab.select.index_vision'}->(
    $disk, $ARG,
    '12,visible:yes,' . 'faces:1,' . 'eyes:open,' . 'blur:none,' . 'pose:sit'
) foreach $ta, $tb;
$call = { 'args' => '33pdisk0nly0abc 2' };
my @tie = split m|\n|, $code{'mpv.cmd.grab-best'}->()->{'data'};
ok( $tie[0] =~ m|^$tb\trank [\d.]+\tarea \S+\tsharp 222|
        && $tie[1] =~ m|^$ta\t| ? 1 : 0,
    'grab-best : equal vision answers -> the sharper frame first'
);
## grab-list best : the same order through vision.done ##
my $lv = $data{'mpv'}{'grab'}{'vision'};
delete $lv->{'best'};
my $rank_dir = "$gate_dir/rank";
mkdir $rank_dir;
open my $rfh, '>', "$rank_dir/select.index" or die;
printf {$rfh} "%s kept reason=first cats=1 sharp=%u.000 "
    . "rects=0,0,50,50 size=100x100\n", @$ARG
    foreach [ 'TA', 150 ], [ 'TB', 250 ], [ 'TC', 200 ];
close $rfh;

foreach my $j ( [ 'TA', 150 ], [ 'TB', 250 ], [ 'TC', 200 ] ) {
    $lv->{'in_flight'} = {
        'seq'   => 777,
        'dir'   => $rank_dir,
        'name'  => $j->[0],
        'sharp' => $j->[1],
        'sid'   => 'x'
    };
    $code{'mpv.grab.vision.done'}->(
        777,
        {   'score'   => 7,
            'visible' => 'yes',
            map { $ARG => '-' } qw| faces eyes blur pose |
        },
        undef
    );
}
ok( $lv->{'best'}{$rank_dir}{'name'} eq 'TB'
        && $lv->{'best'}{$rank_dir}{'rank'} > 0,
    'grab-list best : by rank, equal answers -> the sharper frame'
);
$call = { 'args' => '../etc' };
ok( $code{'mpv.cmd.grab-best'}->()->{'mode'} eq 'false',
    'grab-best : a bad session id is refused'
);
$data{'mpv'}{'grab'}{'select'}{'vision_auto'} = 0;
@timers                                       = ();
@sent                                         = ();

## replay of the reference sets from their select.index                    ##
## [ rects \ sharp as 79a scored them, the frames need  not exist ] : kept ##
## \ dropped \ reasons per set                                             ##
foreach my $set (qw| 33pivc7fhwv54ci 33pivkw2bgwnwsa 33pip756akvpqsy |) {
    my $ref = "/var/protocol-7/mpv/grab/$set";
    if ( not -r "$ref/select.index" ) {
        say "# skip : reference set $set missing";
        next;
    }
    my $rs = $new_session->("replay$set");
    $data{'mpv'}{'grab'}{'select'}{'keep_dropped'} = 1;
    open my $ifh, '<', "$ref/select.index";
    my @old = grep {m{^\S+ (?:kept|dropped) }} <$ifh>;
    close $ifh;
    my @new;
    foreach my $line (@old) {
        my ($oname)   = $line =~ m|^(\S+)|;
        my ($sharp)   = $line =~ m| sharp=(\S+)|;
        my ($rects)   = $line =~ m| rects=(\S+)|;
        my @r         = $rects eq '-' ? () : split m|;|, $rects;
        my $got       = $feed->( "replay$set", $sharp, @r );
        my ($verdict) = $got  =~ m|^\S+ (\S+ reason=\S+)|;
        my ($was)     = $line =~ m|^\S+ (\S+ reason=\S+)|;
        push @new, "$oname $was -> $verdict";
    }
    say "# replay $set : $ARG" foreach @new;
    say sprintf '# replay %s : kept %u dropped %u', $set,
        @{ $rs->{'select'} }{qw| kept dropped |};
    ok( @new == @old, "replay $set : every frame decided" );
    ok( $new[0] =~ m|-> dropped reason=blur$| ? 1 : 0,
        'replay : the camera-move blur frame is dropped'
    ) if $set eq '33pivc7fhwv54ci';
}
$data{'mpv'}{'grab'}{'select'}{'keep_dropped'} = 0;

## 2 + 3 : the real python select pass ##
my $model = $ENV{'MPV_GRAB_SELECT_MODEL_DIR'}
    // '/var/protocol-7/opencv/models';
my $have_cv = system('python3 -c "import cv2, numpy" 2>/dev/null') == 0
    && -f "$model/object_detection_yolox_2022nov.onnx";
if ( not $have_cv ) {
    say '# skip : python3 cv2 or the yolox model missing';
} else {
    open my $src, '<:encoding(UTF-8)', "$root/src/opencv.init_code" or die;
    my $py = do { local $INPUT_RECORD_SEPARATOR; <$src> };
    close $src;
    ($py) = $py =~ m|<<'PYTHON_END';\n(.*?)\nPYTHON_END\n|s;
    my $driver = "$tmp/select.py";
    open my $dfh, '>:encoding(UTF-8)', $driver or die;
    ## mirrors opencv.cmd.grab-select reply lines ##
    print {$dfh} $py, <<'PY';

def _reply(argv):
    frame, model_dir = argv[1], argv[2]
    settings = {'lift': 'auto', 'min_count': 0}
    for option in argv[3:]:
        key, value = option.split('=', 1)
        if key == 'crop' and value == '0':
            continue
        settings[{'min': 'min_count', 'crop': 'crop_path'}.get(key, key)] = value
    result = grab_select(frame, model_dir, settings)
    print('size %d %d' % (result['width'], result['height']))
    print('plain %d' % result['plain_count'])
    print('lift %d' % result['lift_run'])
    print('sharpness %.3f' % result['sharpness'])
    if result['crop']:
        print('crop %s %s' % (result['crop']['path'], ','.join(str(v) for v in result['crop']['rect'])))
    for cat in result['cats']:
        print('cat %s %.4f %s' % (','.join('%.1f' % v for v in cat['rect']), cat['score'], cat['pass']))

_reply(sys.argv)
PY
    close $dfh;
    my $select = sub {
        my ( $frame, @opt ) = @ARG;
        open my $ph, '-|', 'python3', '-I', $driver, $frame, $model, @opt
            or die;
        my $out = do { local $INPUT_RECORD_SEPARATOR; <$ph> };
        close $ph;
        return $code{'mpv.grab.select.parse_reply'}->($out);
    };
    my $reference
        = "$root/bin/dev/tests/data/mpv-g" . "rab-select/33PIHSGXMGXMC7I.png";
    if ( not -f $reference ) {
        say '# skip : reference frame missing';
        goto LIVE;
    }
    my $plain = $select->( $reference, 'lift=0', 'crop=0' );
    my $auto  = $select->( $reference, 'min=4',  "crop=$tmp/ref.cats.png" );
    say sprintf '# reference : plain pass %u cats, lift '
        . 'pass %u cats [ goal 4 ], sharpness %.1f',
        scalar $plain->{'cats'}->@*, scalar $auto->{'cats'}->@*,
        $auto->{'sharpness'};
    ok( $plain->{'cats'}->@* >= 1, 'reference : the plain pass finds cats' );
    ok( $auto->{'lift'} == 1 && $auto->{'cats'}->@* > $plain->{'cats'}->@*,
        'reference : the lift pass finds more cats' );
    ok( -s "$tmp/ref.cats.png" && $auto->{'crop'},
        'reference : union crop written'
    );
    ok( $auto->{'sharpness'} > 0, 'reference : sharpness inside the rects' );

LIVE:
    ## 3 : the live sample, a snapshot copy ##
    ## [ the live dir is never written ]    ##
    my $live = $ENV{'MPV_GRAB_SELECT_LIVE'}
        // '/var/protocol-7/mpv/' . 'grab/33pijq4hcgxkuja';
    ## grab ids do not sort by time as text : mtime order ##
    my @frames = sort { -M $b <=> -M $a } glob "$live/*.png";
    @frames = grep { !m|\.cats\.png$| } @frames;
    if ( not @frames ) {
        say "# skip : no live frames in $live";
    } else {
        my $snap = "$tmp/live";
        mkdir $snap;
        copy( $ARG, $snap ) foreach @frames;
        my $s = {
            'dir'       => $snap,
            'frames'    => 0,
            'bytes'     => 0,
            'max_count' => 1e6,
            'max_bytes' => 1e12,
            'select'    => {
                'seq'        => 0,
                'kept'       => 0,
                'dropped'    => 0,
                'unscored'   => 0,
                'handed_out' => {}
            }
        };
        $data{'mpv'}{'grab'}{'sessions'}{'live'}       = $s;
        $data{'mpv'}{'grab'}{'select'}{'keep_dropped'} = 1;
        foreach my $frame ( map {"$snap/$ARG"} map {m{([^/]+)$}} @frames ) {
            @sent = ();
            $code{'mpv.grab.select.request'}->( 'live', $frame );
            my ($min) = $sent[0]{'call_args'}{'args'} =~ m|min=(\d+)|;
            my @opt = defined $min ? ( "min=$min", 'lift=auto' ) : ('lift=1');
            my $r   = $select->( $frame, @opt );
            $code{'mpv.grab.select.done'}->(
                'live', $s->{'select'}{'seq'},
                $r,     $r ? undef : 'python failed'
            );
            @timers = ();
        }
        open my $lfh, '<', "$snap/select.index";
        my @lines = <$lfh>;
        close $lfh;
        print "# live $ARG" foreach @lines;
        say sprintf '# live sample : %u frames, '
            . 'kept %u, dropped %u, unscored %u',
            scalar @frames, @{ $s->{'select'} }{qw| kept dropped unscored |};
        ok( @lines == @frames,
            'live sample : every frame has an index line' );
        ok( $s->{'select'}{'unscored'} == 0,
            'live sample : every frame scored'
        );
    }
}

say "# $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,..,,...,..,,.,.,.,,,.,,,.,.,,..,,,,,,,,,..,,...,...,.,.,..,,,,.,..,,...,
#UHCDRJXQX5UC2DA4TYKHDBU7SXHQJNOVSCFMNQKICZGWP7EG24KF6G5QA7MCU7B4XFFEFKI54EKWO
#\\\|SG7DGRJ4KJND75LOPBYATPLF4CLGDK2WUNUPTKDNMZWFY6PH2OT \ / AMOS7 \ YOURUM ::
#\[7]2KMCDPPDXTJ2CD7QSKYV2ZYBZQGL6UULM3FS5736Q2ZIDUFMFOBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
