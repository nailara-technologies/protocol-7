#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;
use open qw| :encoding(UTF-8) |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use Cwd        qw| abs_path |;

## categorized channels phase 4 : the shared segment category record, the
## common skip consumer, speaker maps, ordered render-ahead and the episode
## manifest. real channels.segments.* \ acquire.* modules under the loader's
## syntax. tts, mpv, timers and the transcript store are explicit stubs :
## audible voices, real mpv property replies, the tts cache path as the mpv
## user and file modes after the privilege drop need running zenki

use constant { TRUE => 5, FALSE => 0, UNKNOWN => 2 };

BEGIN {
    my $up = File::Spec->updir;
    $main::root_path = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    unshift @INC,
        File::Spec->catdir( $main::root_path, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use AMOS7::B32                ();
use Digest::BMW               ();

{ no warnings q|once|; *main::encode_b32r = \&AMOS7::B32::encode_b32r; }

our ( %data, %code, $ARG, @ARG, $call );
my ( $checks, $failed ) = ( 0, 0 );
$OUTPUT_AUTOFLUSH = 1;

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $checks++;
    $failed++ if not $cond;
    say $cond ? "ok   : $label" : "FAIL : $label";
}

sub compile {
    my ( $name, $as ) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open( my $fh, '<', $path ) or die "cannot read $path";
    local $RS = undef;
    my $src = <$fh>;
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;
    $code{ $as // $name }
        = eval "sub {\n#line 1 $name\n" . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
}

opendir( my $dh, "$main::root_path/src" ) or die;
my @mods = grep {
           m{\Achannels\.segments\.}
        or m{\Aacquire\.(?:segments|respoken|position|watch)\.}
        or m{\Aacquire\.cmd\.(?:segments|respoken|respoken-stop|play)\z}
} readdir $dh;
closedir $dh;
compile($ARG) foreach sort @mods;
compile( q|base.chk-sum.bmw.224.B32|, q|chk-sum.bmw.224.B32| );
compile(q|base.reply.mode_text|);
ok( scalar(@mods) >= 30,
    'real channels.segments and acquire modules compile' );

sub cmd {
    my ( $name, $args ) = @ARG;
    local $main::call = { q|args| => $args };
    return $code{$name}->();
}

##[ stubs ]###################################################################

my $dir   = tempdir( CLEANUP => 1 );
my $ntime = 1_000_000_000_000;
my ( @logs, @routed, @timers );
$code{'base.logs'}  = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
$code{'base.ntime'} = sub {$ntime};
$code{'base.interval.next'} = sub {0.5};
$code{'event.add_timer'}    = sub {
    push @timers, $ARG[0];
    return bless {}, 'StubTimer';
};
$code{'protocol-7.route-send'}    = sub { push @routed, $ARG[0]; 1 };
$code{'file.zenka_dir.data_path'} = sub {"$dir/acquire"};
mkdir "$dir/acquire";
mkdir "$dir/acquire/transcripts";
$data{'acquire'}{'transcripts_path'} = "$dir/acquire/transcripts";
$code{'acquire.episodes.resolve'}    = sub { $ARG[0] };
$code{'acquire.episodes.page_url'} = sub {"https://example.invalid/$ARG[0]"};

package StubTimer {
    sub cancel { $_[0]{'cancelled'} = 1 }
}

## fixture transcript : two speakers, an unknown one, a read-out ad that ##
## spans three timed lines and a channel plug                            ##
my @fixture = (
    [ 0,  10, 'A',   'welcome back to the show, today we talk about rivers' ],
    [ 10, 20, 'B',   'thanks, rivers carry more sediment than people think' ],
    [ 20, 30, 'A',   'this episode is brought to you by an example sponsor' ],
    [ 30, 40, 'A',   'it really helps with your daily routine' ],
    [ 40, 50, 'A',   'use code RIVER for 20 percent off your first order' ],
    [ 50, 60, 'B',   'so the delta grows every single year' ],
    [ 60, 70, undef, 'and nobody measured it until recently' ],
    [ 70, 80, 'A',   'support the show on patreon, link in the description' ],
    [ 80, 95, 'B',   'one more thing about floods before we finish' ],
);
my $key        = 'ABCDEFG';
my $transcript = {
    'id'       => $key,
    'segments' => [
        map {
            {   'start'   => $ARG->[0],
                'end'     => $ARG->[1],
                'speaker' => $ARG->[2],
                'text'    => $ARG->[3]
            }
        } @fixture
    ],
};
my $body = "fixture transcript body $key";
open( my $tf, '>', "$dir/acquire/transcripts/$key.7xz" ) or die;
print {$tf} $body;
close $tf;
$code{'media.transcript.unpack'} = sub {$body};
$code{'media.transcript.decode'} = sub {
    return {
        %{$transcript},
        'segments' => [
            map {
                {%$ARG}
            } @{ $transcript->{'segments'} }
        ]
    };
};

$data{'acquire'}{'cfg'}{'respoken'} = {
    'voices'  => 'voice-a voice-b voice-c',
    'neutral' => 'voice-n',
    'window'  => 3,
};

##[ 1 : one record, both consumers ]##########################################

my $rec = $code{'acquire.segments.load'}->($key);
ok( ref $rec eq 'HASH', 'category record built from the transcript' );
my @classes = map { $ARG->{'class'} } @{ $rec->{'segments'} };
ok( "@classes" eq 'ordinary ordinary ad ad ad '
        . 'ordinary ordinary plug ordinary',
    "detector classes : @classes"
);
ok( $rec->{'segments'}[3]{'conf'} == 0.5,
    'bridged ad line carries lower confidence'
);

my @ranges = $code{'channels.segments.skip_ranges'}->($rec);
ok( @ranges == 2
        && $ranges[0][0] == 20
        && $ranges[0][1] == 50
        && $ranges[1][0] == 70
        && $ranges[1][1] == 80,
    'skip ranges : ad 20-50, plug 70-80'
);
my @parts  = $code{'channels.segments.speech_parts'}->($rec);
my %spoken = map { $ARG => 1 } map { @{ $ARG->{'segments'} } } @parts;
my %cut    = map { $ARG->{'id'} => 1 }
    grep { $ARG->{'class'} ne 'ordinary' } @{ $rec->{'segments'} };
ok( !grep( { $spoken{$ARG} } keys %cut ),
    'no cut segment reaches a speech part'
);
my $covered = 1;

foreach my $s ( @{ $rec->{'segments'} } ) {
    my $in_range
        = grep { $s->{'start'} >= $ARG->[0] and $s->{'end'} <= $ARG->[1] }
        @ranges;
    $covered = 0
        if ( $in_range ? 1 : 0 ) != ( $spoken{ $s->{'id'} } ? 0 : 1 );
}
ok( $covered, 'skip ranges and speech omissions are the same segments' );

##[ 2 : native storage round trip ]###########################################

my $path = "$dir/acquire/transcripts/$key.segments";
ok( -f $path, 'sidecar record stored beside the transcript' );
ok( ( ( stat $path )[2] & 0777 ) == 0600, 'sidecar is owner-only 0600' );
my $text = do { local ( @ARGV, $RS ) = $path; <> };
my $back = $code{'channels.segments.decode'}->($text);
ok( ref $back eq 'HASH' && @{ $back->{'segments'} } == 9,
    'record decodes back' );
ok( $back->{'segments'}[2]{'text'} eq $fixture[2][3],
    'cut stretch keeps its original text'
);
ok( $back->{'detector'} == 1 && $back->{'format'} == 1,
    'format and detector revisions stored' );
ok( !defined $back->{'segments'}[6]{'speaker'},
    'unknown speaker stays unknown' );
my $odd = {
    %{$rec},
    'segments' =>
        [ { %{ $rec->{'segments'}[0] }, 'text' => "two\nlines \\ slash" } ]
};
my $odd_back = $code{'channels.segments.decode'}
    ->( $code{'channels.segments.encode'}->($odd) );
ok( $odd_back->{'segments'}[0]{'text'} eq "two\nlines \\ slash",
    'newline and backslash round trip' );
ok( !defined $code{'channels.segments.decode'}->("$text\nsegment = broken\n"),
    'malformed line refuses the record'
);

utime 0, 0, $path;
my $again = $code{'acquire.segments.load'}->($key);
ok( ( stat $path )[9] == 0, 'unchanged transcript reuses the stored record' );
$data{'channels'}{'cfg'}{'segments'}{'detector'} = 2;
$again = $code{'acquire.segments.load'}->($key);
ok( $again->{'detector'} == 2 && ( stat $path )[9] > 0,
    'detector revision change rebuilds' );
$data{'channels'}{'cfg'}{'segments'}{'detector'} = 1;
$rec = $code{'acquire.segments.load'}->($key);

##[ 3 : speaker to voice ]####################################################

my ( $map, @shared ) = $code{'acquire.respoken.voices'}->( $key, $rec );
ok( $map->{'A'} ne $map->{'B'},
    "distinct voices : A=$map->{'A'} B=$map->{'B'}" );
ok( $map->{''} eq 'voice-n'
        && $map->{'A'} ne 'voice-n'
        && $map->{'B'} ne 'voice-n',
    'unknown speakers use the separate neutral voice'
);
ok( !@shared, 'no voice shared' );
$data{'acquire'}{'cfg'}{'respoken'}{'voices'} = 'voice-c voice-b voice-a';
my ($map2) = $code{'acquire.respoken.voices'}->( $key, $rec );
ok( $map2->{'A'} eq $map->{'A'} && $map2->{'B'} eq $map->{'B'},
    'speaker map stable across a voice list reorder'
);
my ( $tight, @over )
    = $code{'channels.segments.speaker_map'}
    ->( [qw| x y z |], [qw| v1 v2 |], 'vn', {} );
ok( "@over" eq 'z' && $tight->{'z'} ne 'vn',
    'voices ran out : sharing is reported, neutral never borrowed' );

my $m1      = $code{'channels.segments.manifest'}->( $rec, $map, 1 );
my %swapped = ( %{$map}, 'A' => $map->{'B'}, 'B' => $map->{'A'} );
my $m2      = $code{'channels.segments.manifest'}->( $rec, \%swapped, 1 );
ok( $m1->[0]{'key'} ne $m2->[0]{'key'},
    'voice change gives a new render key'
);
my $m3 = $code{'channels.segments.manifest'}->( $rec, $map, 1 );
ok( $m1->[0]{'key'} eq $m3->[0]{'key'},
    'same text and voice give the same key'
);
ok( $m1->[0]{'voice'} eq $map->{'A'} && $m1->[1]{'voice'} eq $map->{'B'},
    'parts carry their speaker voice' );
my ($unknown_part) = grep { $ARG->{'speaker'} eq '' } @{$m1};
ok( $unknown_part->{'voice'} eq 'voice-n',
    'unknown speaker part uses the neutral voice'
);

##[ 4 : ordered render-ahead ]################################################

@routed = ();
my $r = cmd( q|acquire.cmd.respoken|, "$key restart" );
ok( $r->{'mode'} eq 'true', "respoken starts : $r->{'data'}" );
my @prep = grep { $ARG->{'command'} eq 'tts.prepare' } @routed;
ok( @prep == 3, 'read-ahead window of 3 parts requested' );
ok( join( ',', map { $ARG->{'reply'}{'params'}{'index'} } @prep ) eq '0,1,2',
    'requests in original order'
);
ok( !grep( { $ARG->{'call_args'}{'data'} =~ m{sponsor|patreon|code RIVER} }
        @prep ),
    'ad and plug text reach no render request'
);
ok( !grep( { $ARG->{'command'} =~ m{\A(?:channels|tts\.speech)} } @routed ),
    'nothing published to a channel' );
ok( $prep[0]{'call_args'}{'args'} =~ m|voice=\Q$map->{'A'}\E|
        && $prep[0]{'call_args'}{'args'} =~ m{priority=elf},
    'voice and priority passed to tts.prepare'
);

my $state = $data{'acquire'}{'respoken'};
my $gen   = $state->{'gen'};
my $reply = sub {
    my ( $i, $data, $mode ) = @ARG;
    $code{'acquire.respoken.prepare_reply'}->(
        {   q|cmd|       => uc( $mode // q|true| ),
            q|call_args| => { q|args| => $data },
            q|params|    => { q|gen|  => $gen, q|index| => $i }
        }
    );
};
@routed = ();
$reply->( 1, 'tts.PARTONE ready' );
ok( !grep( { $ARG->{'command'} eq 'mpv.command' } @routed ),
    'part 1 ready first is held : order kept' );
$reply->( 0, 'tts.PARTZERO rendering' );
ok( scalar(
        grep { ( $ARG->{'handler'} // '' ) eq 'acquire.respoken.recheck' }
            @timers
    ),
    'pending part checked again by timer'
);
@routed = ();
$state->{'state'}{0} = '';
$code{'acquire.respoken.pump'}->();
my ($again_prep) = grep { $ARG->{'command'} eq 'tts.prepare' } @routed;
ok( defined $again_prep && $again_prep->{'reply'}{'params'}{'index'} == 0,
    'recheck asks tts again [ status by prepare ]' );
@routed = ();
$reply->( 0, 'tts.PARTZERO ready' );
my @mpv = map { $ARG->{'call_args'}{'args'} }
    grep { $ARG->{'command'} eq 'mpv.command' } @routed;
ok( @mpv >= 2
        && $mpv[0]  =~ m{loadfile \S+/tts/cache/PARTZERO\.audio replace}
        && $mpv[-1] =~ m{PARTONE\.audio append},
    'parts queue to mpv in order : ' . join( ' | ', @mpv )
);
ok( $state->{'next'} == 2, 'queue cursor after two parts' );

@routed = ();
$reply->( 2, 'refused : rule x', 'false' );
ok( $state->{'state'}{2} eq 'failed' && $state->{'next'} == 3,
    'refused part passed over, order kept' );

##[ 5 : position on the original timeline ]###################################

my $parts = $state->{'parts'};
my $t     = $code{'channels.segments.position'}->( $parts, 1, 6, 12 );
ok( abs($t - (
            $parts->[1]{'start'}
                + ( $parts->[1]{'end'} - $parts->[1]{'start'} ) / 2
        )
    ) < 0.01,
    'spoken half of a part maps to the middle of its original span'
);
my ($i_cut) = $code{'channels.segments.seek'}->( $parts, 25 );
ok( $parts->[$i_cut]{'start'} >= 50,
    'seek into the removed ad moves to the next kept part' );
my @none = $code{'channels.segments.seek'}->( $parts, 999 );
ok( !@none, 'seek past the end gives nothing' );

my $w     = $data{'acquire'}{'watch'};
my $wgen  = $w->{'gen'};
my $file1 = (
    grep {
        my $p = $ARG;
        grep { $ARG == 1 } @{ $state->{q|files|}{$p} }
    } keys %{ $state->{'files'} }
)[0];
my $answer = sub {
    my ( $prop, $value ) = @ARG;
    my $live = {
        q|cmd|       => q|TRUE|,
        q|call_args| => { q|args| => $value },
        q|params|    => { q|gen|  => $wgen, q|prop| => $prop }
    };
    $live = {
        q|cmd|    => q|SIZE|,
        q|data|   => \"$value\n",
        q|params| => $live->{q|params|}
        }
        if $prop eq q|duration|;
    $code{q|acquire.watch.reply|}->($live);
};
$answer->( q|present|, q|mpv| );
$answer->( 'path',     $file1 );
$answer->( 'time-pos', '6' );
$answer->( 'duration', '12' );
my $saved = $code{'acquire.position.get'}->($key);
ok( defined $saved && abs( $saved - $t ) < 0.2,
    "re-spoken position checkpointed on the original timeline : $saved" );
ok( ( ( stat "$dir/acquire/positions" )[2] & 0777 ) == 0600,
    'positions file owner-only' );

##[ 6 : stop, stale replies, resume ]#########################################

my $stop = cmd( q|acquire.cmd.respoken-stop|, '' );
ok( $stop->{'mode'} eq 'true', "stop : $stop->{'data'}" );
@routed = ();
$reply->( 3, 'tts.LATE ready' );
ok( !@routed, 'late reply of the stopped run ignored' );
delete $data{'acquire'}{'positions'};
my $resume = cmd( q|acquire.cmd.respoken|, $key );
ok( $data{'acquire'}{'respoken'}{'playing'} == 1
        && $resume->{'data'} =~ m{from part 1},
    "resume starts at the checkpointed part : $resume->{'data'}"
);
ok( $data{'acquire'}{'respoken'}{'share'} > 0.4,
    'resume starts inside the part' );
cmd( q|acquire.cmd.respoken-stop|, 'keep' );

##[ 7 : ordinary playback skips the same ranges ]#############################

@routed = ();
my $play = cmd( q|acquire.cmd.play|, $key );
ok( $play->{'data'} =~ m{2 skip ranges},
    "plain play arms the skip watcher : $play->{'data'}" );
$w      = $data{'acquire'}{'watch'};
$wgen   = $w->{'gen'};
@routed = ();
$answer->( q|present|, q|mpv| );
$answer->( 'path',     "acquire:$key" );
$answer->( 'time-pos', '21.5' );
my ($seek)
    = grep { ( $ARG->{'call_args'}{'args'} // '' ) =~ m{\Aseek } } @routed;
ok( defined $seek && $seek->{'call_args'}{'args'} eq 'seek 50.00 absolute',
    'plain playback seeks past the ad' );
ok( abs( $code{'acquire.position.get'}->($key) - 50 ) < 0.01,
    'plain position checkpointed after the skip'
);

foreach ( 1 .. 4 ) {
    $answer->( q|path|,     q|https://other.invalid/song| );
    $answer->( q|time-pos|, q|3| );
}
ok( $data{'acquire'}{'watch'}{'stopped'} eq 'other-media',
    'other media ends the watcher' );

##[ 8 : edge cases from review ]##############################################

my $fresh = sub {
    @routed = ();
    @timers = ();
    my $res = cmd( q|acquire.cmd.respoken|, "$key restart" );
    $state = $data{'acquire'}{'respoken'};
    $gen   = $state->{'gen'};
    $w     = $data{'acquire'}{'watch'};
    $wgen  = $w->{'gen'};
    return $res;
};

## a slow first render while other media plays : the run waits
$fresh->();
foreach ( 1 .. 13 ) {
    $answer->( q|present|,  q|mpv| );
    $answer->( q|path|,     q|https://other.invalid/song| );
    $answer->( q|time-pos|, q|3| );
    $answer->( q|duration|, q|200| );
}
ok( !$data{'acquire'}{'watch'}{'stopped'} && !$state->{'stopped'},
    'other media during a slow first render does not end the run'
);

## stack full is transient
@timers = ();
$reply->( 0, 'render stack full', 'false' );
ok( $state->{'state'}{0} eq 'pending'
        && grep( { ( $ARG->{'handler'} // '' ) eq 'acquire.respoken.recheck' }
        @timers ),
    'render stack full is asked again later, not failed'
);

## a whole window of failed parts : the window moves on
@routed = ();
$reply->( $ARG, 'refused : rule x', 'false' ) foreach 0 .. 2;
my @later = map { $ARG->{'reply'}{'params'}{'index'} }
    grep { $ARG->{'command'} eq 'tts.prepare' } @routed;
ok( grep( { $ARG == 3 } @later ),
    'failed parts do not hold the window : part 3 requested' );

## plain play during a re-spoken run : late answers append nothing
my $old_gen = $gen;
cmd( q|acquire.cmd.play|, $key );
ok( $state->{'stopped'} eq 'replaced', 'plain play ends the re-spoken run' );
@routed = ();
$code{'acquire.respoken.prepare_reply'}->(
    {   'cmd'       => 'TRUE',
        'call_args' => { 'args' => 'tts.LATEPART ready' },
        'params'    => { 'gen'  => $old_gen, 'index' => 3 }
    }
);
$state->{'state'}{3} = '';
$code{'acquire.respoken.pump'}->();
ok( !grep( { $ARG->{'command'} eq 'mpv.command'
                or $ARG->{'command'} eq 'tts.prepare' } @routed ),
    'no appends or renders after the run ended'
);

## mpv absent : the watcher ends without starting mpv, the run with it
$fresh->();
@routed = ();
$code{'acquire.watch.reply'}->(
    {   'cmd'       => 'FALSE',
        'call_args' => { 'args' => 'not present' },
        'params'    => { 'gen'  => $wgen, 'prop' => 'present' }
    }
);
ok( $data{'acquire'}{'watch'}{'stopped'} eq 'mpv-absent'
        && $state->{'stopped'},
    'mpv absent ends watcher and run'
);
ok( !grep( { $ARG->{'command'} eq 'mpv.command' } @routed ),
    'no mpv property request while mpv is absent'
);
$fresh->();
@routed = ();
$code{'acquire.watch.tick'}->();
ok( $routed[0]{'command'} eq 'present'
        && $routed[0]{'call_args'}{'args'} eq 'mpv',
    'each tick asks presence first'
);

## raw pcm options and append-play
$fresh->();
$data{'acquire'}{'cfg'}{'respoken'}{'audio'}
    = { $map->{'B'} => { 'rate' => 44100 } };
@routed = ();
$reply->( 0, 'tts.RAW0 ready' );
$reply->( 1, 'tts.RAW1 ready' );
@mpv = map { $ARG->{'call_args'}{'args'} }
    grep { $ARG->{'command'} eq 'mpv.command' } @routed;
ok( $mpv[0]
        =~ m{replace -1 demuxer=rawaudio,demuxer-rawaudio-format=s16le,demuxer-rawaudio-rate=22050,demuxer-rawaudio-channels=1,start=0%},
    "first part : raw pcm options : $mpv[0]"
);
ok( $mpv[-1] =~ m{RAW1\.audio append-play -1 demuxer=rawaudio\S*rate=44100},
    "later part : append-play with its voice rate : $mpv[-1]"
);

## two parts with the same text and voice share one file
my $twin = {
    'episode'  => $key,
    'format'   => 1,
    'detector' => 1,
    'segments' => [
        {   'id'      => 0,
            'start'   => 0,
            'end'     => 5,
            'class'   => 'ordinary',
            'conf'    => 0,
            'speaker' => 'A',
            'text'    => 'same words'
        },
        {   'id'      => 1,
            'start'   => 5,
            'end'     => 9,
            'class'   => 'ad',
            'conf'    => 0.8,
            'speaker' => 'A',
            'text'    => 'use code X'
        },
        {   'id'      => 2,
            'start'   => 9,
            'end'     => 14,
            'class'   => 'ordinary',
            'conf'    => 0,
            'speaker' => 'A',
            'text'    => 'same words'
        },
    ],
};
my $tm = $code{'channels.segments.manifest'}
    ->( $twin, { 'A' => 'voice-a', '' => 'voice-n' }, 1 );
ok( @{$tm} == 2 && $tm->[0]{'key'} ne $tm->[1]{'key'},
    'identical text in two places keeps distinct part keys [ segment ids ]' );
$state->{'files'}{'/x/SAME.audio'} = [ 0, 4 ];
$state->{'playing'}                = 3;
$state->{'started'}                = TRUE;
$answer->( q|present|,  q|mpv| );
$answer->( q|path|,     q|/x/SAME.audio| );
$answer->( q|time-pos|, q|0| );
$answer->( q|duration|, q|10| );
ok( $state->{'playing'} == 4,
    'a shared file maps to the index at or after the playing part' );
say "\n$checks checks, $failed failed";
exit( $failed ? 1 : 0 );

#,,..,,.,,.,,,,,.,.,.,,..,.,,,...,,,.,.,.,,..,..,,...,...,,.,,.,.,,..,,.,,.,.,
#DHKFF5W5O7TO4EFEABFXPXCPWV2NBEFOJUJT75W2INF6P65YK7DNOF4VZU3QFOLZLOATMVW4ATAJM
#\\\|FZZGIGK6KASLCHGETNOTYUNUA3Y3EHGTIB4WGZY66DQZHUDGL25 \ / AMOS7 \ YOURUM ::
#\[7]EPUI767P4RJEKXNPZ2MUIMKH67DVT6UFB2ZIGTSAREWFMZUVS2DA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
