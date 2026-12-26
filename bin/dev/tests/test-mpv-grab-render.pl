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

## brief 79c : mpv.grab-render picks the best ranked cat crops, sends one ##
## invoke-web.batch with ref_image=, writes render= template= per frame   ##

use File::Temp qw| tempdir |;

$code{'base.cnt_s'} = sub { return $ARG[0] == 1 ? '' : 's' };
$code{'base.logs'}  = sub { return 1 };
load_module($ARG)
    for qw| mpv.grab.select.read_index mpv.grab.select.session_dir
    mpv.grab.rank.image_size mpv.grab.rank.area mpv.grab.rank.frame
    mpv.grab.rank.session mpv.cmd.grab-render mpv.grab.render.pick
    mpv.grab.render.record mpv.grab.render.handler.reply
    mpv.grab.render.handler.timeout mpv.grab.overlay.crop_clear |;

my $tmp = tempdir( CLEANUP => 1 );
my $sid = 'rendertest1';
my $dir = "$tmp/$sid";
mkdir $dir or die $OS_ERROR;
$data{'mpv'}{'grab'}{'sessions'}{$sid} = { 'dir' => $dir };

my $vision = sub {
    my ( $score, $faces, $blur, $visible ) = @ARG;
    return
          "$score,visible:"
        . ( $visible // 'yes' )
        . ",faces:$faces,eyes:open,blur:$blur,pose:sleeping";
};
## name, vision, crop file made [ 1 \ 0 ], crop field ##
my @rows = (
    [ 'f_low',    $vision->( 5, 1, 'strong' ),      1 ],
    [ 'f_best',   $vision->( 12, 3, 'none' ),       1 ],
    [ 'f_floor',  $vision->( 13, 3, 'none', 'no' ), 1 ],
    [ 'f_second', $vision->( 10, 2, 'none' ),       1 ],
    [ 'f_nocrop', $vision->( 12, 3, 'none' ), 0, 'none' ],
    [ 'f_gone',   $vision->( 12, 3, 'none' ), 0 ],
    [ 'f_third',  $vision->( 8,  2, 'some' ), 1 ],
);
open my $index, '>:encoding(UTF-8)', "$dir/select.index" or die $OS_ERROR;
foreach my $row (@rows) {
    my ( $name, $v, $made, $crop ) = @$row;
    my $crop_token = ( $crop // '' ) eq 'none' ? '' : " crop=$name.cats.png";
    print {$index} "$name kept reason=first cats=1 sharp=50$crop_token "
        . "vision=$v rects=10,10,500,400 size=1920x1080\n";
    if ($made) {
        open my $fh, '>', "$dir/$name.cats.png" or die $OS_ERROR;
        close $fh;
    }
}
print {$index} "f_drop dropped reason=nocat cats=0 sharp=0.000\n";
close $index;

my ( @sent, @replies, @timers );
$code{'protocol-7.route-send'} = sub { push @sent, shift; return TRUE };
$code{'base.interval.next'}    = sub { return 144 };
{

    package Fake::Timer;
    sub cancel { $_[0]->{'cancelled'} = 1 }
}
$code{'event.add_timer'} = sub {
    my $t = bless { %{ shift() } }, 'Fake::Timer';
    push @timers, $t;
    return $t;
};
$code{'base.callback.cmd_reply'} = sub { push @replies, [@ARG] };
$code{'base.reply.mode_text'}
    = sub { return ( $ARG[0]->{'mode'}, $ARG[0]->{'data'} ) };

## usage ##
$call = { 'args' => "$sid template=task.kitten-extract", 'reply_id' => 'r0' };
ok( $code{'mpv.cmd.grab-render'}->()->{'mode'} eq 'false',
    'a template without revision is refused' );
$call = { 'args' => "$sid template=a\@R1", 'reply_id' => 'r0' };
ok( $code{'mpv.cmd.grab-render'}->()->{'mode'} eq 'false',
    'source= is required' );
$call = {
    'args'     => "$sid n=0 template=a\@R1 source=g.png",
    'reply_id' => 'r0'
};
ok( $code{'mpv.cmd.grab-render'}->()->{'mode'} eq 'false', 'n=0 is refused' );
ok( !@sent, 'refused calls send nothing' );

## pick by rank ##
$call = {
    'args' => "$sid template=task.kitten-extract\@R7 "
        . "source=gallery.png seed=42",
    'reply_id' => 'r1'
};
my $answer = $code{'mpv.cmd.grab-render'}->();
ok( $answer->{'mode'} eq 'deferred', 'grab-render answers deferred' );
ok( @sent == 1 && $sent[0]->{'command'} eq 'invoke-web.batch',
    'one invoke-web.batch is sent' );
my $args   = $sent[0]->{'call_args'}->{'args'};
my ($refs) = $args =~ m{ref_image=(\S+)};
my @names  = map {m{/([^/]+)\.cats\.png\z}} split m{,}, $refs // '';
ok( "@names" eq 'f_best f_second f_third',
    "the 3 best by rank with a crop, floor + "
        . "no crop + missing crop skipped [ @names ]"
);
ok( ( split m{,}, $refs )[0] eq "$dir/f_best.cats.png",
    'the crop path, not the full frame' );
ok( $args        =~ m{^images=gallery\.png }
        && $args =~ m{ prompt_template=task\.kitten-extract\@R7}
        && $args =~ m{ seed=42\z},
    "batch args carry source, template, seed [ $args ]"
);
ok( @timers == 1 && $timers[0]->{'after'} == 144,
    'the reply deadline comes from base.interval.next'
);

## the batch answer -> render= template=  the real failure reply of ##
## handler.batch_submitted : mode false                             ##
my $text
    = "[1/3] queued gallery.png-ref=f_best.cats.png : 901\n[2/3] queued "
    . "gallery.png-ref=f_second.cats.png : 902,903\nsubmit failed "
    . "[3/3] gallery.png-ref=f_third.cats.png : 500\n2 items already "
    . "queued\n";
$code{'mpv.grab.render.handler.reply'}->(
    {   'mode'   => 'false',
        'data'   => $text,
        'params' => $sent[0]->{'reply'}->{'params'}
    }
);
open my $read, '<:encoding(UTF-8)', "$dir/select.index" or die $OS_ERROR;
my %line = map { m{^(\S+)} ? ( $1 => $ARG ) : () } readline $read;
close $read;
ok( $line{'f_best'} =~ m{ render=901 template=task\.kitten-extract\@R7\n\z},
    'the best frame records its queue item and template' );
ok( $line{'f_second'} =~ m{ render=902,903 template=},
    'several item ids are kept' );
ok( $line{'f_third'} !~ m{render=},
    'a frame that was not queued gets no render=' );
ok( $line{'f_low'} !~ m{render=}
        && $line{'f_drop'}
        =~ m{^f_drop dropped reason=nocat cats=0 sharp=0\.000\n\z},
    'other lines stay as they were'
);
ok( $timers[0]->{'cancelled'}, 'the deadline is cancelled' );
ok( @replies == 1
        && $replies[0]->[0] eq 'r1'
        && $replies[0]->[1]->{'mode'} eq 'false'
        && $replies[0]->[1]->{'data'}
        =~ m{2 of 3 frames queued.*not queued : f_third},
    "the command gets its deferred answer"
);
my $frames = $code{'mpv.grab.select.read_index'}->($dir);
my ($best) = grep { $ARG->{'name'} eq 'f_best' } @$frames;
ok( $best->{'render'} eq '901'
        && $best->{'template'} eq 'task.kitten-extract@R7',
    'read_index reads render= and template='
);
$code{'mpv.grab.rank.session'}->( $dir, { 'write' => TRUE } );
open $read, '<:encoding(UTF-8)', "$dir/select.index" or die $OS_ERROR;
%line = map { m{^(\S+)} ? ( $1 => $ARG ) : () } readline $read;
close $read;
ok( $line{'f_best'} =~ m{ render=901 } && $line{'f_best'} =~ m{ rank=},
    'a later grab-rank keeps render=' );

## timeout ##
$call = {
    'args'     => "$sid n=1 template=a\@R1 source=g.png",
    'reply_id' => 'r2'
};
$code{'mpv.cmd.grab-render'}->();
my $seq = $sent[-1]->{'reply'}->{'params'}->{'seq'};
$code{ 'mpv.grab.render.' . 'handler.timeout' }
    ->( bless { 'data' => $seq }, 'Fake::Watcher' );
{

    package Fake::Watcher;
    sub w    { $_[0] }
    sub data { $_[0]->{'data'} }
}
ok( $replies[-1]->[0] eq 'r2' && $replies[-1]->[1]->{'mode'} eq 'false',
    'no answer in time fails the command' );
ok( !%{ $data{'mpv'}{'grab'}{'render'}{'jobs'} }, 'no job is left behind' );

say "# $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,.,,,,.,,.,,,,.,,.,,...,,,,,,,,,.,.,,..,.,.,..,,...,...,,,.,.,.,,.,,,,,,..,,
#3LPWKDEQJTWNMLPD2QMF6FGK6WYSI7QMBBXANSWRNLLWM3T2JWT4NPB2D54FM2PVKPHD575I2AJZW
#\\\|2LFHQ4PJOV2XGAOCI4B64A7ZAJGAQEWZZPW335N7GBKA2D3S3LP \ / AMOS7 \ YOURUM ::
#\[7]JGYQXXHW74JBYNGWF6QM3DZJHJPMUMKQA2GPLHINU7EMWFDTQODY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
