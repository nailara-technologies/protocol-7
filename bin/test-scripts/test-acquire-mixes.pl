#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );
our %code;
our %data;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub translate_code {
    my $source = shift;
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
    my $sub = eval "sub { ${\(join '', @segments)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

## the library of mixes : first visit, filter, download, index, room, ##
## retries                                                            ##

my ( @sent, @started, @timers, @saved );
my $dir = tempdir( 'CLEANUP' => 1 );
my $now = 5_000_000_000;
my $mix = {
    'url'    => 'https://media.example/a.mp3',
    'artist' => 'Nova',
    'title'  => 'Deep  Orbit / 1'
};
$code{'base.ntime'}         = sub { return $now++ };
$code{'base.logs'}          = sub { return TRUE };
$code{'base.log'}           = sub { return TRUE };
$code{'base.interval.next'} = sub { return 13 };
$code{'event.add_timer'}    = sub { push @timers, shift; return undef };
$code{'chk-sum.amos'}       = sub { return uc( shift =~ s{[^a-z2-7]}{}gir ) };
$code{'acquire.records.save'}        = sub { push @saved, TRUE; return TRUE };
$code{'acquire.ticker.update'}       = sub { return TRUE };
$code{'acquire.schedule'}            = sub { return TRUE };
$code{'acquire.backfill.collect'}    = sub { die 'mixes get no transcript' };
$code{'acquire.transcript.queue'}    = sub { die 'mixes get no transcript' };
$code{'format.inline-nested.encode'} = sub { return qw| note | };
$code{'file.write'}                  = sub {
    open my $fh, '>', shift or return FALSE;
    print {$fh} shift;
    return close $fh;
};
$code{'file.match_files'} = sub { return [ glob "$ARG[0]/$ARG[1]" ] };
my $free = 100;
$code{'base.wsl.system32'}   = sub { return '/windows' };
$code{'system.disk.statvfs'} = sub {
    return {
        'block_size'  => 1_000_000_000,
        'blocks_free' => $ARG[0] eq '/windows' ? $free : 600
    };
};
$code{'media.resolve'}         = sub { $ARG[1]->($mix);   return TRUE };
$code{'protocol-7.route-send'} = sub { push @sent, shift; return TRUE };
$code{'stream_child.start'}
    = sub { push @started, shift; return { 'ok' => TRUE } };
load_module($ARG) foreach qw| base.reply.mode_text acquire.seen.add
    acquire.visit.reply acquire.deliver acquire.mixes.fetch
    acquire.mixes.store acquire.mixes.handler.line acquire.mixes.handler.gone
    acquire.mixes.measured acquire.mixes.done acquire.mixes.make-room |;

$data{'acquire'}{'cfg'}{'mixes'} = {
    'path'       => $dir,
    'index'      => qw| psytrance |,
    'limit_gb'   => 0.000_001,
    'keep_gb'    => 21,
    'rate'       => qw| 4M |,
    'first'      => 2,
    'max_length' => 18000,
    'skip'       => qw| progressive |
};
my $address = 'https://site.example/genre';
my $channel = $data{'acquire'}{'channels'}{$address} = {
    'address' => $address,
    'label'   => qw| forest |,
    'target'  => qw| mixes |,
    'queue'   => [],
    'seen'    => []
};
my $entry = sub {
    my ( $id, %more ) = @ARG;
    return {
        'id'       => $id,
        'page_url' => "https://site.example/$id",
        'title'    => $id,
        %more
    };
};
my $visit = sub {
    $data{'acquire'}{'visiting'}{$address} = TRUE;
    $code{'acquire.visit.reply'}->( $address, [@ARG] );
};
my $download = sub {    ## what curl would have left ##
    my ( $line, $content ) = @ARG;
    my $handle = $started[-1];
    if ( defined $content ) {
        open my $fh, '>:raw', $data{'acquire'}{'mixes'}{'active'}{'part'}
            or die "$OS_ERROR";
        print {$fh} $content;
        close $fh;
    }
    $code{'acquire.mixes.handler.line'}->( $line, $handle );
    $code{'acquire.mixes.handler.gone'}->( 'eof', $handle );
};
my $answer = sub {
    my ( $mode, $text ) = @ARG;
    my $to = $sent[-1]{'reply'};
    $code{'acquire.mixes.measured'}->(
        {   'cmd'       => $mode,
            'call_args' => { 'args' => $text },
            'params'    => $to->{'params'}
        }
    );
};
my $waiting = sub {
    join ' ', map { $ARG->{'id'} } $channel->{'queue'}->@*;
};

$visit->(
    $entry->( 'aaa', 'tags'   => [qw| forest |] ),
    $entry->( 'bbb', 'tags'   => [qw| trance-progressive |] ),
    $entry->( 'ccc', 'length' => 25000 ),
    $entry->( 'ddd', 'title'  => 'Progressive night' ),
    $entry->( 'eee', 'length' => 3600 ),
    $entry->('fff')
);
ok( $waiting->() eq 'aaa eee' && "$channel->{'seen'}->@*" eq 'fff',
    'first visit : the newest two, without progressive and too long ones'
);
ok( @started == 1, 'one download runs' );
my @cmd = $started[0]{'cmd'}->@*;
ok( "@cmd" =~ m{--limit-rate 4M } && $cmd[-1] eq $mix->{'url'},
    'it is rate limited and gets the address as its last word'
);
$code{'acquire.mixes.fetch'}->();
ok( @started == 1, '.. and no second one beside it' );

$download->( "206 0\n", 'ID3' . 'x' x 597 );
my $file = "$dir/nova-deep-orbit-1-AAA.mp3";
ok( -f $file && -f "$file.p7", 'stored under a plain name with its note' );
ok( $sent[-1]{'command'} eq 'audio.mix-disc'
        && $sent[-1]{'call_args'}{'args'} eq $file,
    'handed over to be measured'
);
$answer->( 'TRUE', '/some/where.disc' );
ok( $sent[-1]{'command'} eq 'content.index-add'
        && $sent[-1]{'call_args'}{'args'} eq "psytrance AAA $file",
    'then put into the index'
);
$answer->( 'FALSE', 'index not found [ psytrance ]' );
ok( $sent[-1]{'command'} eq 'content.index-register',
    'an index that is missing is made' );
$answer->( 'TRUE', 'ABCDEFG' );
ok( $sent[-1]{'command'} eq 'content.index-add', '.. and tried again' );
$answer->( 'TRUE', 1 );
ok( $waiting->() eq 'eee'
        && $channel->{'seen'}[0] eq 'aaa'
        && !defined $data{'acquire'}{'mixes'}{'active'},
    'done : out of the queue, known from now on'
);

## the address of a feed is used and survives a restart ##
load_module($ARG) foreach qw| base.format.inline-nested.encode
    base.format.inline-nested.decode acquire.record.encode
    acquire.record.decode |;
{
    local $code{'format.inline-nested.encode'}
        = $code{'base.format.inline-nested.encode'};
    local $code{'format.inline-nested.decode'}
        = $code{'base.format.inline-nested.decode'};
    my $feed = 'https://feed.example/listen/1.mp3';
    my $text = $code{'acquire.record.encode'}->(
        {   'address' => 'https://site.example/x',
            'target'  => qw| mixes |,
            'queue'   => [
                $entry->( 'zzz', 'url' => $feed, 'artist' => 'Nova' ),
                $entry->('yyy')
            ]
        }
    );
    my ( $head, @queue ) = map { $code{'acquire.record.decode'}->($ARG) }
        grep {length}
        split m{^(?= \.:\[ acquire\.(?:channel|queue) \]:\.)}m, $text;
    ok( $head->{'target'} eq 'mixes'
            && $queue[0]{'url'} eq $feed
            && $queue[0]{'artist'} eq 'Nova'
            && !exists $queue[1]{'url'},
        'target and address survive a restart'
    );
    unshift $channel->{'queue'}->@*, $queue[0];
    $code{'acquire.mixes.fetch'}->();
    ok( $started[-1]{'cmd'}[-1] eq $feed, 'the address of the feed is used' );
    $channel->{'queue'}
        = [ grep { $ARG->{'id'} ne 'zzz' } $channel->{'queue'}->@* ];
    delete $data{'acquire'}{'mixes'}{'active'};
}

## failures ##
$code{'acquire.mixes.fetch'}->();
$download->( "000 6\n", 'ID3' );
ok( $waiting->() eq 'eee' && -f "$dir/nova-deep-orbit-1-EEE.mp3.part",
    'no network : stays in the queue, what came so far is kept'
);
foreach ( 1 .. 9 ) {
    $code{'acquire.mixes.fetch'}->();
    $download->("000 6\n");
}
ok( $waiting->() eq 'eee', '.. and is not given up soon' );
$visit->( $entry->('ggg') );
ok( $waiting->() eq 'eee ggg', 'a new one is queued' );
foreach ( 1 .. 6 ) {
    $code{'acquire.mixes.fetch'}->();
    $download->("404 22\n");
}
ok( $waiting->() eq '', 'refused again and again : given up' );

## room : ours go by their last play, a file put there by hand never ##
my $old = "$dir/old-HHH.mp3";
my $own = "$dir/by-hand.mp3";
foreach my $path ( $old, $own ) {
    $code{'file.write'}->( $path, 'ID3' . 'x' x 500 );
    utime 1000, 1000, $path;
}
$code{'file.write'}->( "$old.p7", 'note' );
$visit->( $entry->('kkk') );
$download->( "200 0\n", 'ID3' . 'x' x 300 );
ok( !-e $old && !-e "$old.p7" && -f $file,
    'above the limit the one not played for longest goes' );
ok( -f $own, '.. a file without our note stays' );
ok(
    (   grep {
                   $ARG->{'command'} eq 'content.index-remove'
                && $ARG->{'call_args'}{'args'} eq 'psytrance HHH'
        } @sent
    ) == 1,
    '.. and it leaves the index'
);
$answer->( 'FALSE', 'no clear tempo' );
ok( $sent[-1]{'command'} eq 'content.index-add',
    'a mix that cannot be measured is listed anyway'
);
$answer->( 'TRUE', 1 );

$visit->( $entry->('lll') );
$download->( "200 0\n", '<html>' );
ok( !glob("$dir/*LLL*"), 'a web page in place of the music is not stored' );
$free = 20;
my $before = @started;
$code{'acquire.mixes.fetch'}->();
ok( @started == $before && $waiting->() eq 'lll',
    'the windows disk below is nearly full : waits'
);
$free = 22;
$code{'acquire.mixes.fetch'}->();
ok( @started == $before + 1, '.. and goes on once there is room' );
delete $data{'acquire'}{'mixes'}{'active'};
$data{'acquire'}{'cfg'}{'mixes'}{'path'} = "$dir/missing";
$code{'acquire.mixes.fetch'}->();
ok( $waiting->() eq 'lll', 'no directory : nothing is lost' );

say "acquire mixes : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,,.,..,,..,,,,.,,,,,,,.,,..,.,,,,,.,,,,,,,.,..,,...,..,,..,,,.,,..,,.,.,...,
#27KNY6PZMAJRC6XP77CB5HVFGJF2GQPRP3S777ANOF3O2YOOHVJUAD4N4Y2HT7UX4DGCQBA35WV6Q
#\\\|PVHES3QSWVTPNHL4CCGMEDVA5BXZQMHAALNUD3QP7MYBOITQRLI \ / AMOS7 \ YOURUM ::
#\[7]ZU5DPIQBKL3OEL2ZRXEVI7PVLSGED7YSYURC3CDSBMAQFKZJC6CQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
