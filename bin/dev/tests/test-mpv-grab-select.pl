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
$code{'base.reply.mode_text'}
    = sub { my $r = shift; return ( lc $r->{'mode'}, $r->{'data'} ) };
my $route_ok = 1;
$code{'protocol-7.route-send'}
    = sub { push @sent, $ARG[0]; return $route_ok };
$code{'mpv.grab.finish'} = sub {
    push @finished, [@ARG];
    delete $data{'mpv'}{'grab'}{'sessions'}{ $ARG[0] };
    return;
};
$code{'mpv.grab.arm_tick'} = sub { push @armed, $ARG[0]; return };

load_module($ARG) for qw| base.interval.next base.interval.rhythm.non-linear
    mpv.grab.parse_args mpv.grab.next_round mpv.grab.select.parse_reply
    mpv.grab.select.compare mpv.grab.select.decide mpv.grab.select.request
    mpv.grab.select.done mpv.grab.select.handler.reply
    mpv.grab.select.handler.timeout mpv.cmd.grab-list |;

$data{'base'}{'interval'}{'cfg'}{'type'}{'mpv-grab-select-wait'}
    = { 'start' => 55, 'factor' => 1.2, 'cap' => 55, 'cap_jitter' => 5 };
$data{'mpv'}{'grab'}{'select'}{'iou'}   = 0.62;
$data{'mpv'}{'grab'}{'select'}{'shift'} = 0.13;

## parse_args ##
my $opt = $code{'mpv.grab.parse_args'}
    ->('https://x.test/live?a=b every=30 select=1');
ok( $opt->{'select'} && $opt->{'every'} == 30,
    'parse_args : select=1 beside every='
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
                'mode' => $o{'mode'} // 'size',
                'data' => $text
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
        && $m1->{'call_args'}{'args'} =~ m| lift=1$|,
    'request : first frame runs the lift'
);
ok( -e $p1 && $session->{'select'}{'kept'} == 1, 'done : first frame kept' );
my ( $p2, $c2, $m2 ) = $round->( sprintf $one, 0, '300', '103,101,199,100' );
ok( $m2->{'call_args'}{'args'} =~ m| min=1 lift=auto$|,
    'request : later frames pass the kept count'
);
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
ok( @finished == 1 && $finished[0][1] =~ m|cap reached \[ 6 frames \]|,
    'next_round : the cap finishes after the last answer'
);
ok( $session->{'select'}{'best'}{'name'} eq 'F03',
    'best score is the sharpest kept frame'
);
## a late answer for an ended session is ignored ##
$code{'mpv.grab.select.done'}->( $sid, 99, undef, 'late' );
ok( 1, 'done : late answer for an ended session ignored' );
open my $ifh, '<', "$tmp/select.index";
my @index = <$ifh>;
close $ifh;
ok( @index == 6
        && $index[0]
        =~ m|^F01 kept reason=first cats=1 plain=1 lift=1 sharp=100\.500 rects=100,100,200,100 crop=F01\.cats\.png$|
        && $index[1] =~ m|^F02 dropped reason=still|
        && $index[4] =~ m|^F05 unscored reason=opencv : opencv down$|,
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
ok( $list =~ m|kept 2 dropped 2 unscored 2 best 250\.0 F03|,
    'grab-list : kept \ dropped \ best' );
delete $data{'mpv'}{'grab'}{'sessions'}{$sid};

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
    my @frames = sort glob "$live/*.png";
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
        foreach my $frame ( sort glob "$snap/*.png" ) {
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

#,,.,,,,,,...,,,,,,.,,.,.,,..,.,,,,,,,...,,,.,..,,...,.,.,...,...,,,,,,,,,.,.,
#X5VQ47LKTLWPJENMT2ZB2DYIKTMV5X5Y2RE3Z4YGWILHJCJ3JMVDLTXU6FC5NBBYVQGMC74EAENAS
#\\\|VOBCPQGEIJXHDTWDFOOT6GNTTWOFPPN3C57EZDMK2GRG4FUYM4Q \ / AMOS7 \ YOURUM ::
#\[7]YQIKTKIUNPYQFTGYEUEEZF4SNWJBYM3F5JA7MUWMYYNT7BBTJ6AI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
