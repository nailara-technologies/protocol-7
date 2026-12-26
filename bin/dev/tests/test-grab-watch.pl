#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use Carp;
$SIG{__DIE__} = sub { Carp::confess(@ARG) }
    if $ENV{'DEBUG_GRAB_WATCH'};

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = abs_path(
    File::Spec->catdir(
        $RealBin, File::Spec->updir, File::Spec->updir, File::Spec->updir
    )
);
our %code;
our %data;
our $call;
my ( $pass, $fail ) = ( 0, 0 );
$OUTPUT_AUTOFLUSH = TRUE;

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

sub load_module {
    my $name = shift;
    say "# load $name" if $ENV{'DEBUG_GRAB_WATCH'};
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

package Fake::Event {

    sub new {
        my ( $class, %args ) = @_;
        return bless { 'active' => 1, %args }, $class;
    }
    sub cancel { shift->{'active'} = 0; return }
    sub w      { return shift }
    sub data   { return shift->{'data'} }
}

my $tmp = tempdir( CLEANUP => 1 );
$data{'system'}{'path'}{'zenka-dirs'}{'var_P7'}     = $tmp;
$data{'system'}{'zenka'}{'name'}                    = qw| mpv |;
$data{'mpv'}{'grab'}{'watch'}{'threshold'}          = 8;
$data{'mpv'}{'grab'}{'watch'}{'cooldown_minutes'}   = 55;
$data{'mpv'}{'grab'}{'watch'}{'daily_cap'}          = 2;
$data{'mpv'}{'grab'}{'watch'}{'reference_sessions'} = 2;
$data{'base'}{'interval'}{'cfg'}{'type'}{'mpv-grab-watch'}
    = { 'minutes' => 13, 'jitter' => 0.13 };

my ( @timers, @sent, @logs, @intervals, @captures );
$code{'base.logs'} = sub {
    shift if $ARG[0] =~ m|^\d$|;
    my $format = shift;
    push @logs, sprintf $format, @ARG;
    return 1;
};
$code{'base.log'}        = sub { push @logs, "@ARG"; return 1 };
$code{'event.add_timer'} = sub {
    my $timer = Fake::Event->new( %{ $ARG[0] } );
    push @timers, $timer;
    return $timer;
};
$code{'base.interval.next'} = sub {
    my $args = shift;
    push @intervals, $args;
    return $args->{'type'} eq 'mpv-grab-watch' ? 780 : 144;
};
$code{'base.assert.harmony'}     = sub { return 1 };
$code{'base.cnt_s'}              = sub { return $ARG[0] == 1 ? '' : 's' };
$code{'base.callback.cmd_reply'} = sub { return 1 };
$code{'mpv.grab.stop_process'}   = sub { return 1 };
my $route_ok = 1;
$code{'protocol-7.route-send'} = sub {
    push @sent, $ARG[0];
    return $route_ok;
};
$code{'file.zenka_dir.write'} = sub {
    my ( $rel, $content, $mode, $perm ) = @ARG;
    open my $fh, '>:encoding(UTF-8)', "$tmp/$rel" or return undef;
    print {$fh} $content->$*;
    close $fh or return undef;
    chmod $perm, "$tmp/$rel";
    return length $content->$*;
};
$code{'file.zenka_dir.load'} = sub {
    my $rel = shift;
    open my $fh, '<:encoding(UTF-8)', "$tmp/$rel" or return undef;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $text = <$fh>;
    close $fh;
    return \$text;
};
$code{'chk-sum.bmw.L13-str'} = sub {
    my $text = shift;
    my $sum  = 0;
    $sum = ( $sum * 33 + ord $ARG ) % 1000000007 foreach split m||, $text;
    return sprintf 'BMW%08u', $sum;
};
my $id_seq = 0;
$code{'base.ntime.b32'} = sub { return sprintf 'WATCH%04u', ++$id_seq };

load_module($ARG) for qw| base.reply.mode_text
    base.format.inline-nested.encode base.format.inline-nested.decode
    mpv.grab.parse_args mpv.grab.select.parse_reply
    mpv.grab.watch.state mpv.grab.watch.arm mpv.grab.watch.init
    mpv.cmd.grab-watch-add mpv.cmd.grab-watch-list mpv.cmd.grab-watch-remove
    mpv.grab.watch.handler.check mpv.grab.watch.check
    mpv.grab.watch.probe_frame mpv.grab.watch.handler.detect
    mpv.grab.watch.detected mpv.grab.watch.references
    mpv.grab.watch.question mpv.grab.watch.parse_reply
    mpv.grab.watch.handler.vision mpv.grab.watch.handler.timeout
    mpv.grab.watch.decision mpv.grab.frame_done mpv.grab.finish |;
$code{'format.inline-nested.encode'}
    = $code{ 'base.format.inli' . 'ne-nested.encode' };
$code{'format.inline-nested.decode'}
    = $code{ 'base.format.inli' . 'ne-nested.decode' };

my $capture_ok = 1;
my $probe_seq  = 0;
my $grab_seq   = 0;
$code{'mpv.cmd.grab-start'} = sub {
    my $args = shift;
    if ( defined $args->{'watch_probe'} ) {
        my $sid = sprintf 'probe%04u', ++$probe_seq;
        $data{'mpv'}{'grab'}{'sessions'}{$sid} = {
            'sid'         => $sid,
            'source'      => ( split m| |, $args->{'args'} )[0],
            'watch_probe' => $args->{'watch_probe'},
            'state'       => qw| grabbing |,
            'dir'         => $tmp,
            'vo'          => qw| null |,
            'frames'      => 0,
            'bytes'       => 0,
            'failures'    => 0,
            'pending'     => {},
            'max_count'   => 1,
            'max_bytes'   => 1000000
        };
        return { 'mode' => qw| true |, 'data' => $sid };
    }
    push @captures, $args;
    return { 'mode' => qw| false |, 'data' => 'stub start failure' }
        if not $capture_ok;
    my $sid = sprintf 'capture%04u', ++$grab_seq;
    $data{'mpv'}{'grab'}{'sessions'}{$sid} = {
        'source'   => ( split m| |, $args->{'args'} )[0],
        'watch_id' => $args->{'watch_id'},
        'state'    => qw| grabbing |
    };
    return { 'mode' => qw| true |, 'data' => $sid };
};

my $url = 'https://cats.test/live?a=b';
$call = { 'args' => "$url mask=0,0.8,0.2,0.2 count=21" };
my $added = $code{'mpv.cmd.grab-watch-add'}->($call);
ok( $added->{'mode'} eq 'true', 'add : url, mask and count accepted' );
my ($id) = keys %{ $data{'mpv'}{'grab'}{'watches'} };
ok( defined $id and -f "$tmp/grab-watch.p7", 'add : native state written' );
ok( $timers[-1]->{'handler'} eq 'mpv.grab.watch.handler.check'
        and $timers[-1]->data eq $id,
    'add : check timer carries the watch id in event data'
);
ok( $intervals[-1]->{'type'} eq 'mpv-grab-watch'
        and ref $intervals[-1]->{'state'} eq 'HASH',
    'arm : delay comes from base.interval.next with rhythm state'
);
$call = { 'args' => $url };
ok( $code{'mpv.cmd.grab-watch-add'}->($call)->{'mode'} eq 'false',
    'add : duplicate url refused' );
$call = { 'args' => "$url every=30" };
ok( $code{'mpv.cmd.grab-watch-add'}->($call)->{'mode'} eq 'false',
    'add : capture-only options refused' );
$call = { 'args' => '' };
my $listed = $code{'mpv.cmd.grab-watch-list'}->($call);
ok( $listed->{'data'} =~ m|\Q$id\E.*count 21.*mask 0,0\.8,0\.2,0\.2|,
    'list : id and capture settings shown' );

my $saved_watches = $data{'mpv'}{'grab'}{'watches'};
$data{'mpv'}{'grab'}{'watch'}{'loaded'} = FALSE;
$data{'mpv'}{'grab'}{'watches'} = {};
my $loaded = $code{'mpv.grab.watch.state'}->('load');
ok( $loaded->{$id}{'url'} eq $url
        and $loaded->{$id}{'count'} == 21
        and $loaded->{$id}{'mask'} eq '0,0.8,0.2,0.2',
    'state : inline-nested and BMW-checksummed round trip'
);
open my $state_fh, '<', "$tmp/grab-watch.p7";
my @state_lines = <$state_fh>;
close $state_fh;
ok( ( grep {m|state\.bmw|} @state_lines ) == 1,
    'state : BMW checksum stored beside watches'
);

$data{'mpv'}{'grab'}{'sessions'}{'live'} = { 'source' => $url };
$code{'mpv.grab.watch.handler.check'}->( Fake::Event->new( 'data' => $id ) );
ok( $loaded->{$id}{'last_decision'} eq 'skip capture-running'
        and !defined( $loaded->{$id}{'in_flight'} ),
    'timer : a running capture of the url skips the probe'
);
delete $data{'mpv'}{'grab'}{'sessions'}{'live'};
$loaded->{$id}{'last_start'} = time;
$code{'mpv.grab.watch.handler.check'}->( Fake::Event->new( 'data' => $id ) );
ok( $loaded->{$id}{'last_decision'} eq 'skip cooldown',
    'timer : cooldown skips before probe or vision work'
);
$loaded->{$id}{'last_start'} = 0;
my @now = localtime;
$loaded->{$id}{'day'} = sprintf '%04d-%02d-%02d', $now[5] + 1900,
    $now[4] + 1, $now[3];
$loaded->{$id}{'day_starts'} = 2;
$code{'mpv.grab.watch.check'}->($id);
ok( $loaded->{$id}{'last_decision'} eq 'skip daily-cap',
    'timer : daily cap skips before probe or vision work'
);
$loaded->{$id}{'day_starts'} = 0;

my $grab_base = "$tmp/mpv/grab";
mkdir "$tmp/mpv";
mkdir $grab_base;
foreach my $n ( 1 .. 3 ) {
    my $dir = sprintf '%s/session%02u', $grab_base, $n;
    mkdir $dir;
    open my $fh, '>', "$dir/session.source" or die $OS_ERROR;
    print {$fh} "$url\n";
    close $fh;
    open $fh, '>', "$dir/select.index" or die $OS_ERROR;
    print {$fh} "index\n";
    close $fh;

    foreach my $name (qw| best low floor |) {
        open $fh, '>', "$dir/$name.png" or die $OS_ERROR;
        print {$fh} $name;
        close $fh;
    }
    utime $n, $n, $dir;
}
$code{'mpv.grab.rank.session'} = sub {
    my $dir = shift;
    my ($n) = $dir =~ m|session(\d+)$|;
    return [
        {   'name'   => 'best',
            'sharp'  => 9,
            'ranked' => { 'rank' => 5 + $n, 'by' => 'vision' }
        },
        {   'name'   => 'low',
            'sharp'  => 3,
            'ranked' => { 'rank' => $n, 'by' => 'nov' }
        },
        {   'name'   => 'floor',
            'sharp'  => 13,
            'ranked' => { 'rank' => 13, 'by' => 'floor' }
        }
    ];
};
my $references = $code{'mpv.grab.watch.references'}->($url);
ok( @$references == 3
        and $references->[0] =~ m|session03/best\.png$|
        and $references->[1] =~ m|session02/best\.png$|
        and $references->[2] =~ m|session03/low\.png$|,
    'references : global rank top 3 from the last 2 matching sessions'
);
ok( ( grep {m|floor|} @$references ) == 0,
    'references : floor frames left out'
);

my $probe_path;
my $begin_probe = sub {
    $code{'mpv.grab.watch.handler.check'}
        ->( Fake::Event->new( 'data' => $id ) );
    my ($sid) = grep {
        ( $data{'mpv'}{'grab'}{'sessions'}{$ARG}{'watch_probe'} // '' ) eq $id
    } keys %{ $data{'mpv'}{'grab'}{'sessions'} };
    ok( defined $sid, 'probe : one-frame headless grab session started' );
    $probe_path = "$tmp/probe-$sid.png";
    open my $fh, '>', $probe_path or die $OS_ERROR;
    print {$fh} 'probe';
    close $fh;
    $code{'mpv.grab.frame_done'}
        ->( $sid, { 'path' => $probe_path, 'reply_ids' => [] }, TRUE, undef );
    return $sid;
};
my $detect_reply = sub {
    my $text = shift;
    my $seq  = $loaded->{$id}{'in_flight'}{'seq'};
    $code{'mpv.grab.watch.handler.detect'}->(
        {   'cmd'    => 'size',
            'data'   => \$text,
            'params' => { 'id' => $id, 'seq' => $seq }
        }
    );
};
my $vision_reply = sub {
    my ( $text, $seq ) = @ARG;
    $seq //= $loaded->{$id}{'in_flight'}{'seq'};
    $code{'mpv.grab.watch.handler.vision'}->(
        {   'cmd'    => 'size',
            'data'   => \$text,
            'params' => { 'id' => $id, 'seq' => $seq }
        }
    );
};
my $timeout_reply = sub {
    my $seq = $loaded->{$id}{'in_flight'}{'seq'};
    $code{'mpv.grab.watch.handler.timeout'}
        ->( Fake::Event->new( 'data' => "$id $seq" ) );
};
my $cat_reply
    = "size 640 480\nplain 1\nlift 0\nsharpness "
    . "44\ncat 1,2,30,40 0.9 plain\n";

@sent = ();
$begin_probe->();
ok( @sent == 1
        and $sent[0]->{'command'} eq 'opencv.grab-select'
        and $sent[0]->{'call_args'}{'args'}
        =~ m|lift=1 mask=0,0\.8,0\.2,0\.2|,
    'probe : finished grab frame goes to opencv with the watch mask'
);
$detect_reply->("plain 0\nlift 0\nsharpness 20\n");
ok( $loaded->{$id}{'last_decision'} eq 'skip no-cats' and @sent == 1,
    'detect : no cats means no vision call' );
ok( !-e ($probe_path), 'detect : rejected probe file cleaned up' );

@sent     = ();
@captures = ();
$begin_probe->();
$detect_reply->($cat_reply);
ok( @sent == 2 and $sent[1]->{'command'} eq 'lm-vision.analyze_image',
    'detect : cats unlock exactly one vision assertion'
);
ok( @{ $sent[1]->{'call_args'}{'reference_paths'} } == 3
        and $sent[1]->{'call_args'}{'reference_paths'}[0] eq $references->[0],
    'vision : ranked reference image paths passed beside the probe'
);
my $question = $code{'mpv.grab.watch.question'}->();
my $answer   = "[loves_it:13/13]\n$question\nscore 9\n";
$vision_reply->($answer);
ok( @captures == 1
        and $captures[0]->{'args'}
        =~ m|select=1 count=21 mask=0,0\.8,0\.2,0\.2|
        and $loaded->{$id}{'last_decision'} eq 'start',
    'score : passing assertion starts a select capture with watch settings'
);
ok( $loaded->{$id}{'day_starts'} == 1 and $loaded->{$id}{'last_start'} > 0,
    'score : successful start records cooldown and daily use'
);
ok( $logs[-1] =~ m|^: watch \Q$id\E :\. score 9 :\. start \.:$|,
    'decision : one start log line has the requested shape'
);

$data{'mpv'}{'grab'}{'sessions'} = {};
$loaded->{$id}{'last_start'}     = 0;
$loaded->{$id}{'day_starts'}     = 0;
@captures                        = ();
$begin_probe->();
$detect_reply->($cat_reply);
$vision_reply->('score 3');
ok( $loaded->{$id}{'last_decision'} eq 'skip below-threshold'
        and @captures == 0,
    'score : low assertion skips capture'
);
ok( $logs[-1]
        =~ m|^: watch \Q$id\E :\. score 3 :\. skip below-threshold \.:$|,
    'decision : one skip log line includes score and reason'
);

$begin_probe->();
$detect_reply->($cat_reply);
$vision_reply->('score fourteen');
ok( $loaded->{$id}{'last_decision'}
        =~ m{^skip vision-reply \[ true : score fourteen \]\z},
    'score : unreadable assertion is a skip'
);
ok( $code{'mpv.grab.watch.parse_reply'}->('score 13') == 13
        and !defined( $code{'mpv.grab.watch.parse_reply'}->('score 14') )
        and $code{'mpv.grab.watch.parse_reply'}->('9') == 9
        and $code{'mpv.grab.watch.parse_reply'}
        ->('[loves_it:11/13 weight:0.85] 8 8') == 8 and !defined(
        $code{'mpv.grab.watch.parse_reply'}->('8 because kittens')
        ),
    'parse : score n or a bare n from 0 to '
        . '13 [ a repeated n too ], nothing else'
);

$begin_probe->();
$timeout_reply->();
ok( $loaded->{$id}{'last_decision'} eq 'skip opencv-timeout',
    'timeout : handler reads watch id through shift->w->data'
);

$loaded->{$id}{'last_start'} = 0;
$begin_probe->();
$detect_reply->($cat_reply);
my $stale_seq = $loaded->{$id}{'in_flight'}{'seq'};
$timeout_reply->();
ok( $loaded->{$id}{'last_decision'} eq 'skip vision-timeout',
    'timeout : vision deadline uses the same event data path'
);

$loaded->{$id}{'last_start'} = 0;
$begin_probe->();
$detect_reply->($cat_reply);
$vision_reply->( 'score 13', $stale_seq );
ok( $loaded->{$id}{'in_flight'}{'stage'} eq 'vision'
        and $loaded->{$id}{'last_decision'} eq 'skip vision-timeout',
    'reply : a stale sequence cannot decide the current probe'
);
$timeout_reply->();

$call = { 'args' => $id };
ok( $code{'mpv.cmd.grab-watch-remove'}->($call)->{'mode'} eq 'true'
        and !exists( $loaded->{$id} ),
    'remove : watch deleted and persisted'
);
$call = { 'args' => '' };
ok( $code{'mpv.cmd.grab-watch-list'}->($call)->{'data'} eq 'no watched '
        . 'streams',
    'list : empty after remove'
);

say "# $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,.,,,,,,,,.,,,,,.,.,,,,,,..,,.,,...,.,.,.,,,..,,...,...,..,,,.,,,.,,,.,,.,,,
#IDPUDUHZPJNNGHNP4TV2IGB5VKNVNC6P6XJJFE4JXKLUPCA576CIAMIXI5D364FCPY3PFIWPOE3KU
#\\\|TOFG432GBVR452IRIL6FKTRI4KA5CVL6KG4FOHVHE7V5D3GDWHJ \ / AMOS7 \ YOURUM ::
#\[7]Z3DD7Y2VTFT3AV2CNVALQ7CQKWUZFLEKKRLST3KUUDBI3PUAW2DQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
