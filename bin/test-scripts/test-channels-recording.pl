#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;
use open qw| :encoding(UTF-8) |;    ## the loader's pragma for every open ##
use File::Spec;
use File::Path qw| make_path |;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use Cwd        qw| abs_path |;

## categorized channels phase 6 : recording, replay, end-to-end hardening.
## the real channels.recording.* \ channels.replay.* \ channels.desktop.* \
## channels.lane.* \ channels.envelope.* \ channels.publish modules, the real
## base.stream.* \ base.interval.next and BMW sums run under the loader's
## pragmas. stubs : cube sessions [ plain session hashes ], the clock
## [ ntime moved by hand ], logs, timers [ collected, fired by hand ], the
## zenka dir writer [ a temp dir, file modes applied, failure on demand ],
## speech hold, forwarding, presence, route-send [ counted ]. what only a live
## zenka shows : see the report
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

*main::encode_b32r = \&AMOS7::B32::encode_b32r;

our ( %data, %code, $ARG, @ARG, $call );
my ( $checks, $failed ) = ( 0, 0 );
$OUTPUT_AUTOFLUSH = 1;

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $checks++;
    $failed++ if not $cond;
    say $cond ? "ok   : $label" : "FAIL : $label";
}

sub slurp_src {
    my $path = File::Spec->catfile( $main::root_path, @ARG );
    open( my $fh, '<', $path ) or die "cannot read $path";
    local $RS = undef;
    return scalar <$fh>;
}

## the real modules ##
my @names = (
    qw| base.interval.next base.interval.rhythm.non-linear base.cfg_bool
        base.chk-sum.bmw.512.B32 base.base32.encode
        base.stream.open base.stream.push base.stream.close
        base.stream.gate base.stream.record_emission
        channels.publish channels.forward.cfg_defaults |
);
{
    opendir( my $dh, File::Spec->catdir( $main::root_path, 'src' ) ) or die;
    push @names, sort
        grep {m{\Achannels\.(?:lane|envelope|desktop|recording|replay)\.}}
        readdir $dh;
    push @names,
        map {"channels.cmd.$ARG"}
        qw| recording-grant recording-status replay-read replay-control |;
}
foreach my $name (@names) {
    my $src = slurp_src( 'src', $name );
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;
    $code{$name}
        = eval "sub {\n#line 1 $name\n" . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
}

## stubs : what the zenka runtime gives ##
my $ntime = 1_000_000_000_000;    ## fake clock, 4200 per second ##
my $sec   = 4200;
my ( @logs, @timers, %calls );
$code{'base.logs'} = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
$code{'base.log'}  = $code{'base.logs'};
$code{'base.s_warn'}
    = sub { push @logs, sprintf $ARG[0], @ARG[ 1 .. $#ARG ] };
$code{'base.ntime'}           = sub {$ntime};
$code{'base.ntime.b32'}       = sub { encode_b32r( sprintf '%d', $ntime ) };
$code{'base.prng.chars-anum'} = sub {
    join '', map { ( 'a' .. 'z' )[ int rand 26 ] } 1 .. $ARG[0];
};
$code{'chk-sum.bmw.512.B32'}       = $code{'base.chk-sum.bmw.512.B32'};
$code{'base32.encode'}             = $code{'base.base32.encode'};
$code{'event.add_timer'}           = sub { push @timers, $ARG[0]; return {} };
$code{'channels.speech.publish'}   = sub { $calls{'speech'}++;    TRUE };
$code{'channels.forward.submit'}   = sub { $calls{'forward'}++;   TRUE };
$code{'channels.presence.current'} = sub {undef};
$code{'protocol-7.route-send'}     = sub { $calls{'route'}++; TRUE };
$data{'system'}{'node'}{'name'}    = 'host-a';

## zenka dir : a temp dir, owner modes applied, failure on demand ##
my $tmp         = tempdir( CLEANUP => 1 );
my $base        = "$tmp/channels";
my $fail_writes = FALSE;
$code{'file.zenka_dir.data_path'} = sub {$base};
$code{'file.zenka_dir.write'}     = sub {
    my ( $rel, $sref, $mode, $perm, $enc ) = @ARG;
    return undef if $fail_writes;
    my $abs = "$base/$rel";
    ( my $dir = $abs ) =~ s|/[^/]+\z||;
    make_path( $dir, { mode => 0700 } );
    open( my $fh, $mode eq '>>' ? '>>' : '>', $abs ) or return undef;
    binmode $fh, $enc // ':raw';
    print {$fh} $$sref;
    close $fh or return undef;
    chmod $perm // 0600, $abs;
    return length $$sref;
};
$code{'file.zenka_dir.unlink_file'} = sub {
    my $abs = "$base/$ARG[0]";
    return -f $abs && unlink($abs) ? $abs : undef;
};

$code{'channels.lane.cfg_defaults'}->();
$code{'channels.desktop.cfg_defaults'}->();
$code{'channels.recording.cfg_defaults'}->();

my %cmd_id;
my @desk = qw| frames input clipboard audio control grants |;
@cmd_id{@desk} = ( 201 .. 206 );

sub new_sid {
    my $sid = shift;
    $data{'session'}{$sid}
        = { 'buffer' => { 'output' => '' }, 'streams' => {} };
}

sub open_desk {
    my ( $name, $sid ) = @ARG;
    $code{'channels.desktop.close'}->($name);
    new_sid($sid);
    my %lane;
    foreach my $c (@desk) {
        $lane{$c} = $code{'channels.desktop.open'}->(
            {   'session'  => $name,
                'category' => $c,
                'sid'      => $sid,
                'cmd_id'   => $cmd_id{$c},
                'now'      => $ntime,
            }
        );
    }
    $data{'session'}{$sid}{'buffer'}{'output'} = '';
    return \%lane;
}

sub grant {
    my ( $name, $c, $on, $reason ) = @ARG;
    return $code{'channels.desktop.grant'}->(
        {   'session'  => $name,
            'category' => $c,
            'grant'    => $on,
            'reason'   => $reason,
            'now'      => $ntime
        }
    );
}

sub send_rec {
    my ( $name, $c, $kind, $fields, %more ) = @ARG;
    return $code{'channels.desktop.send'}->(
        {   'session'  => $name,
            'category' => $c,
            'kind'     => $kind,
            'fields'   => $fields // {},
            'now'      => $ntime,
            %more
        }
    );
}

sub rgrant {
    my ( $name, $scope, $cats, %more ) = @ARG;
    return $code{'channels.recording.grant'}->(
        {   'name'       => $name,
            'scope'      => $scope,
            'categories' => $cats,
            'now'        => $ntime,
            %more
        }
    );
}

sub flush_all {
    my $n = 0;
    while ( $code{'channels.recording.flush'}->($ntime) ) {
        last if ++$n > 999;
    }
}

sub all_files_text {
    my $text = '';
    return $text if not -d $base;
    my @dirs = ($base);
    while ( my $d = shift @dirs ) {
        opendir( my $dh, $d ) or next;
        foreach my $f ( grep { !m|\A\.\.?\z| } readdir $dh ) {
            if ( -d "$d/$f" ) { push @dirs, "$d/$f"; next }
            open( my $fh, '<:raw', "$d/$f" ) or next;
            local $RS = undef;
            $text .= <$fh>;
        }
    }
    return $text;
}

sub publish_env {
    my (%a) = @ARG;
    my $env = $code{'channels.envelope.new'}->( \%a );
    return ( $code{'channels.publish'}->($env), $env );
}

sub review_open {
    my (%a) = @ARG;
    my ($r) = $code{'channels.replay.open'}->( { 'now' => $ntime, %a } );
    return $r;
}

sub cmd {
    my ( $name, $args, %more ) = @ARG;
    local $call = { 'args' => $args, %more };
    return $code{"channels.cmd.$name"}->();
}

my $typed  = 'TYPEDSECRET42';
my $secret = 'CLIPSECRETXYZ';

######################################################################
say '## grants : categories, sensitive exclusion, never recorded';

my ( $gs, $gd ) = rgrant( 'broad', '*', 'all' );
ok $gs eq 'granted' && $gd !~ m{\binput\b} && $gd !~ m{\bclipboard\b},
    'a broad grant leaves input and clipboard out';
ok $gd =~ m{\bframes\b} && $gd =~ m{\bticker\b},
    'a broad grant covers frames and ticker';
($gs) = rgrant( 'bad', '*', 'replay' );
ok $gs eq 'refused', 'replay is never recorded';
($gs) = rgrant( 'bad', '*', 'nonsense' );
ok $gs eq 'refused', 'an unknown category is refused';
$code{'channels.recording.revoke'}->('broad');

######################################################################
say '## capture : only granted categories and epochs, nothing typed leaks';

open_desk( 'r1', 11 );
grant( 'r1', $ARG, 1 ) foreach qw| frames input clipboard |;
my $fr_epoch
    = $data{'channels'}{'desktop'}{'sessions'}{'r1'}{'grants'}{'frames'}
    {'epoch'};
rgrant( 'rec1', 'desktop.r1',    'all' );
rgrant( 'rec2', 'desktop.r1',    'input,clipboard' );
rgrant( 'rec3', 'desktop.other', 'all' );

my @live;
$ntime += $sec;
push @live, ( send_rec( 'r1', 'frames', 'tile', { 'region' => 'a' } ) )[0];
$ntime += $sec;
push @live,
    (
    send_rec(
        'r1', 'input',
        'key', { 'code' => 'q', 'text' => $typed, 'pressed' => 1 }
    )
    )[0];
push @live,
    ( send_rec( 'r1', 'input', 'motion', { 'x' => 10, 'y' => 20 } ) )[0];
$ntime += $sec;
push @live,
    (
    send_rec(
        'r1', 'clipboard', 'offer', { 'value' => $secret, 'secret' => 1 }
    )
    )[0];
push @live,
    ( send_rec( 'r1', 'clipboard', 'offer', { 'value' => 'plain-clip' } ) )
    [0];
$ntime += $sec;
push @live, ( send_rec( 'r1', 'control', 'focus', { 'win' => 3 } ) )[0];
ok scalar(@timers) >= 1 && $timers[-1]{'after'} > 0,
    'the writer timer comes from base.interval.next';
ok $timers[-1]{'after'} != int $timers[-1]{'after'},
    'the writer delay is not a round literal';
flush_all();

my $g = $data{'channels'}{'recording'}{'grants'};
ok $g->{'rec1'}{'stats'}{'recorded'} == 2,
    'broad grant recorded frames and control only';
ok $g->{'rec3'}{'stats'}{'recorded'} == 0,
    'another scope records nothing of this session';
my $text = all_files_text();
ok index( $text, $typed ) < 0,  'typed text is in no recorded file';
ok index( $text, $secret ) < 0, 'a clipboard secret is in no file';
ok index( join( "\n", @logs ), $typed ) < 0
    && index( join( "\n", @logs ), $secret ) < 0,
    'neither reaches the logs';
ok index( $text, 'plain-clip' ) >= 0,
    'a named clipboard grant records an ordinary offer';
ok $g->{'rec2'}{'stats'}{'refused'} >= 1,
    'the secret offer was refused without the secret permission';
my ($rv) = review_open( 'recording' => 'rec2', 'categories' => 'input' );
$ntime += 13 * $sec;
$code{'channels.replay.step'}->( $rv, $ntime );
my @in = $code{'channels.replay.read'}->( $rv->{'id'}, 13 );
my ($key) = grep { $ARG->{'inner'}{'payload.data'} =~ m{kind = key} } @in;
ok scalar(@in) == 2 && $key, 'input recorded under its own named grant';
ok $key
    && $key->{'inner'}{'payload.data'} !~ m{code|text}
    && $key->{'inner'}{'payload.data'} =~ m{pressed = 1},
    'input keeps structure only [ no code, no text ]';
ok $key && $key->{'inner'}{'recording.redacted'},
    'the redacted record says so';
$code{'channels.replay.close'}->( $rv->{'id'} );

##  epochs : a revocation ends the pinned capture  ##
grant( 'r1', 'frames', 0, 'take-back' );
grant( 'r1', 'frames', 1 );
my $rec_before = $g->{'rec1'}{'stats'}{'recorded'};
$ntime += $sec;
send_rec( 'r1', 'frames', 'tile', { 'region' => 'b' } );
ok $g->{'rec1'}{'stats'}{'recorded'} == $rec_before,
    'frames of a later epoch are not recorded under the pinned grant';
ok $g->{'rec1'}{'ended'}{'frames'}, 'the grant shows the ended epoch';
my $st = cmd( 'recording-status', 'rec1' );
ok $st->{'data'} =~ m{epoch ended frames}, 'status reports the ended epoch';
rgrant(
    'rec1b',  'desktop.r1',
    'frames', 'epochs' => { 'frames' => $fr_epoch }
);
send_rec( 'r1', 'frames', 'tile', { 'region' => 'c' } );
ok $g->{'rec1b'}{'stats'}{'recorded'} == 0,
    'an explicit old epoch does not capture the current one';
$code{'channels.recording.revoke'}->($ARG) for qw| rec1b rec3 |;

######################################################################
say '## live results never change with recording';

my @live_off;
{
    local $data{'channels'}{'recording'}{'grants'} = {};
    open_desk( 'r0', 12 );
    grant( 'r0', $ARG, 1 ) foreach qw| frames input clipboard |;
    push @live_off,
        ( send_rec( 'r0', 'frames', 'tile', { 'region' => 'a' } ) )[0];
    push @live_off,
        (
        send_rec(
            'r0', 'input',
            'key', { 'code' => 'q', 'text' => $typed, 'pressed' => 1 }
        )
        )[0];
    push @live_off,
        ( send_rec( 'r0', 'input', 'motion', { 'x' => 10, 'y' => 20 } ) )[0];
    push @live_off,
        (
        send_rec(
            'r0', 'clipboard',
            'offer', { 'value' => $secret, 'secret' => 1 }
        )
        )[0];
    push @live_off,
        (
        send_rec( 'r0', 'clipboard', 'offer', { 'value' => 'plain-clip' } ) )
        [0];
    push @live_off,
        ( send_rec( 'r0', 'control', 'focus', { 'win' => 3 } ) )[0];
    $code{'channels.desktop.close'}->('r0');
}
ok "@live" eq "@live_off", "live statuses equal with recording on and off";

######################################################################
say '## storage pressure : only recording slows';

$fail_writes = TRUE;
my $q0 = scalar @{ $data{'channels'}{'recording'}{'pending'}{'rec1'}{'items'}
        // [] };
my @press;
foreach my $i ( 1 .. 400 ) {
    $ntime += 13;
    push @press, ( send_rec( 'r1', 'control', 'focus', { 'win' => $i } ) )[0];
    $data{'session'}{11}{'buffer'}{'output'} = '';
    $code{'channels.lane.ack'}->(
        $data{'channels'}{'desktop'}{'sessions'}{'r1'}{'lanes'}{'control'},
        999999, undef, $ntime, TRUE
    );
}
my $left = $code{'channels.recording.flush'}->($ntime);
ok $left > 0, 'a failing disk keeps records queued';
ok $data{'channels'}{'recording'}{'store'}{'rec1'}{'stalls'} >= 1,
    'the stall is counted';
ok $g->{'rec1'}{'stats'}{'gaps'} > 0,
    'a full recording queue counts gaps instead of growing';
ok( ( grep { $ARG ne 'queued' } @press ) == 0,
    'every live control record still queued under storage pressure' );
$fail_writes = FALSE;
flush_all();
ok !$data{'channels'}{'recording'}{'pending'}{'rec1'},
    'the queue drains once the disk recovers';

######################################################################
say '## restart : torn tail, no duplicates, nothing resumes';

my ($pre) = review_open( 'recording' => 'rec1' );
my $count_before = scalar $pre->{'entries'}->@*;
$code{'channels.replay.close'}->( $pre->{'id'} );
review_open( 'recording' => 'rec1', 'id' => 'running' );

##  a torn record and an index line beyond the data  ##
my ($seg_dir) = "$base/recordings/rec1";
my ($ctl_idx) = sort { $b cmp $a } glob "$seg_dir/control.*.idx";
( my $ctl_rec = $ctl_idx ) =~ s|\.idx\z|.rec|;
{
    open( my $fh, '>>:raw', $ctl_rec ) or die;
    print {$fh} "envelope.version = 1\nbroken";
    close $fh;
    my $size = -s $ctl_rec;
    open( $fh, '>>:raw', $ctl_idx ) or die;
    print {$fh} "$ntime " . ( $size - 25 ) . " 25 9 torn-id 0 - x\n";
    print {$fh} "$ntime $size 999 9 beyond-id 0 - x\n";
    close $fh;
}
delete $data{'channels'}{$ARG}
    for qw| recording replay |;    ## the zenka exits ##
$code{'channels.recording.cfg_defaults'}->();
ok !%{ $data{'channels'}{'replay'}{'sessions'} },
    'no replay resumes after a restart';
ok !%{ $data{'channels'}{'recording'}{'grants'} },
    'grants do not survive a restart';
my $s1 = $code{'channels.recording.store'}->('rec1');
ok $s1->{'dropped'} == 2, 'the torn record and the line beyond are dropped';
send_rec( 'r1', 'control', 'focus', { 'win' => 'after' } );
ok !$data{'channels'}{'recording'}{'pending'}{'rec1'},
    'nothing is captured before a new grant';
rgrant( 'rec1', 'desktop.r1', 'control' );
$ntime += $sec;
send_rec( 'r1', 'control', 'focus', { 'win' => 'new' } );
flush_all();
my ($post) = review_open( 'recording' => 'rec1' );
my %seen;
my $dup = grep { $seen{"$ARG->{'id'}:$ARG->{'revision'}"}++ }
    $post->{'entries'}->@*;
ok $dup == 0, 'no destination event is duplicated';
ok scalar $post->{'entries'}->@* == $count_before + 1,
    'old records intact plus the new one';
$ntime += 999 * $sec;
$code{'channels.replay.step'}->( $post, $ntime );
my @all = $code{'channels.replay.read'}->( $post->{'id'}, 999 );
ok( ( grep { not defined $ARG->{'inner'} } @all ) == 0
        && $post->{'stats'}{'broken'} == 0,
    'every record after the restart decodes with its sum'
);
$code{'channels.replay.close'}->( $post->{'id'} );

######################################################################
say '## replay : original timing, rate, seek, identity';

rgrant( 'tk', 'ticker', 'ticker' );
my @pub;
my $t0 = $ntime;
foreach my $i ( 0 .. 4 ) {
    $ntime = $t0 + $i * 2 * $sec;    ## one every 2 s ##
    my ( $ok, $env ) = publish_env(
        'channel'  => 'ticker',
        'category' => 'ticker',
        'payload'  => "line $i",
        'event_id' => "tick-$i",
        'revision' => 1,
    );
    push @pub, $env;
}
## forwarding re-enters publish with the same identity ##
$code{'channels.recording.capture'}->( $pub[1], $ntime );
flush_all();
my $tk = $data{'channels'}{'recording'}{'grants'}{'tk'};
ok $tk->{'stats'}{'recorded'} == 5, 'a re-entered event is recorded once';

$ntime += $sec;
my $r = review_open( 'recording' => 'tk', 'id' => 'tk-a' );
ok $code{'channels.replay.step'}->( $r, $ntime ) == 1,
    'the first record comes at once';
$ntime += 1.9 * $sec;
ok $code{'channels.replay.step'}->( $r, $ntime ) == 0,
    'the next waits its original gap';
$ntime += 0.2 * $sec;
ok $code{'channels.replay.step'}->( $r, $ntime ) == 1,
    'and comes when the gap has passed';
$code{'channels.replay.rate'}->( $r, 4, $ntime );
$ntime += 0.5 * $sec;
ok $code{'channels.replay.step'}->( $r, $ntime ) == 1,
    'at rate 4 a 2 s gap takes half a second';
my @got = $code{'channels.replay.read'}->( 'tk-a', 99 );
ok join( ',', map { $ARG->{'inner'}{'event.id'} } @got ) eq
    'tick-0,tick-1,tick-2', 'records come in recorded order';
ok $got[1]{'inner'}{'created.ntime'} eq $pub[1]{'created.ntime'}
    && $got[1]{'inner'}{'event.revision'} == 1,
    'recorded identity and original time are kept';
ok $got[0]{'envelope'}{'channel.category'} eq 'replay'
    && $got[0]{'envelope'}{'event.id'} ne 'tick-0'
    && !defined $got[0]{'envelope'}{'deadline.ntime'},
    'the outer envelope is a replay record with its own id';
$code{'channels.replay.seek'}->( $r, $t0 + 7 * $sec, $ntime );
ok $code{'channels.replay.step'}->( $r, $ntime ) == 0,
    'after a seek the next record keeps its gap from the seek point';
$ntime += 0.25 * $sec;
ok $code{'channels.replay.step'}->( $r, $ntime ) == 1
    && ( $code{'channels.replay.read'}->('tk-a') )[0]{'inner'}{'event.id'} eq
    'tick-4', 'seek goes through the index to the next record';
my $c = cmd( 'replay-control', 'tk-a rate 0' );
ok $c->{'data'} eq 'rate 1', 'a broken rate falls back to 1';
$c = cmd( 'replay-control', 'tk-a pause' );
my $before = $r->{'pos'};
$code{'channels.replay.seek'}->( $r, $t0, $ntime );
$r->{'paused'} = TRUE;
$ntime += 99 * $sec;
ok $code{'channels.replay.step'}->( $r, $ntime ) == 1,
    'a paused replay emits only what is due at its anchor';

######################################################################
say '## replay never reaches live';

open_desk( 'live', 21 );
grant( 'live', 'input', 1 );
my %rx = ();
$code{'channels.desktop.receive'}->(
    \%rx,
    $code{'channels.envelope.new'}->(
        {   'channel'  => 'desktop.live.input',
            'category' => 'input',
            'epoch'    => 2,
            'payload'  => $code{'channels.desktop.payload_encode'}
                ->( 'key', { 'code' => 1, 'pressed' => 1 } ),
        }
    )
);
my $rx_before = join ';', map { "$ARG=" . join ',', sort %{ $rx{$ARG} } }
    sort grep { ref $rx{$ARG} } keys %rx;
%calls = ();
my $live_lanes = $data{'channels'}{'desktop'}{'sessions'}{'live'}{'lanes'};
my %seq_before = map { $ARG => $live_lanes->{$ARG}{'sequence'} } @desk;
my ($ri)       = review_open( 'recording' => 'rec2', 'id' => 'in-r' );
$ntime += 99 * $sec;
$code{'channels.replay.step'}->( $ri, $ntime );
my @rin     = $code{'channels.replay.read'}->( 'in-r', 99 );
my @actions = map {
    ( $code{'channels.desktop.receive'}->( \%rx, $ARG->{'envelope'} ) )[0]
} @rin;
ok @rin && ( grep { $ARG ne 'refused' } @actions ) == 0,
    'a live receiver refuses every replay record';
my $rx_after = join ';', map { "$ARG=" . join ',', sort %{ $rx{$ARG} } }
    sort grep { ref $rx{$ARG} } keys %rx;
ok $rx_before eq $rx_after, 'held keys, epochs and grants stay unchanged';
ok !%calls,                 'no publish, forward or route-send during replay';
ok( ( grep { $live_lanes->{$ARG}{'sequence'} != $seq_before{$ARG} } @desk )
        == 0,
    'no live desktop lane got a record'
);
my ( $rl, $why )
    = $code{'channels.replay.open'}->(
    { 'recording' => 'tk', 'sid' => 21, 'cmd_id' => 300, 'now' => $ntime } );
ok !defined $rl && $why =~ m{live lanes},
    'a replay lane is refused on a live desktop connection';

######################################################################
say '## slow replay reader and replay lane : own lane only';

{
    local $data{'channels'}{'cfg'}{'replay'}{'out_max'} = 2;
    my $slow = review_open( 'recording' => 'tk', 'id' => 'slow' );
    $ntime += 999 * $sec;
    $code{'channels.replay.step'}->( $slow, $ntime );
    ok scalar $slow->{'out'}->@* == 2 && $slow->{'stats'}{'held'} >= 1,
        'a slow reader holds its own replay at the buffer bound';
    my $fast = review_open( 'recording' => 'tk', 'id' => 'fast' );
    $ntime += 999 * $sec;
    foreach ( 1 .. 5 ) {
        $code{'channels.replay.step'}->( $fast, $ntime );
        $code{'channels.replay.read'}->( 'fast', 99 );
    }
    ok $fast->{'pos'} == 5, 'another replay of the same recording finishes';
    my ($ls) = send_rec( 'live', 'control', 'focus', { 'win' => 1 } );
    ok $ls eq 'queued', 'live control is unaffected';
    $code{'channels.replay.read'}->( 'slow', 1 );
    $code{'channels.replay.step'}->( $slow, $ntime );
    ok $slow->{'pos'} == 3, 'the held replay continues, nothing skipped';
}
new_sid(31);
my ($lr) = $code{'channels.replay.open'}->(
    {   'recording' => 'tk',
        'id'        => 'lane-r',
        'sid'       => 31,
        'cmd_id'    => 301,
        'now'       => $ntime
    }
);
$ntime += 999 * $sec;
$code{'channels.replay.step'}->( $lr, $ntime );
ok $lr->{'lane'}{'link'} eq 'replay:lane-r:31'
    && $lr->{'lane'}{'category'} eq 'replay',
    'a replay lane runs on its own link and category';
ok $lr->{'stats'}{'sent'} == 5
    && length $data{'session'}{31}{'buffer'}{'output'} > 0,
    'replay records leave on the replay lane';
ok $data{'session'}{21}{'buffer'}{'output'} !~ m{replay:lane-r},
    'nothing of it on the live connection';
$code{'channels.replay.close'}->($ARG)
    for qw| slow fast lane-r tk-a in-r running |;

######################################################################
say '## retention and file modes';

{
    my $k = $data{'channels'}{'cfg'}{'recording'}{'keep'}{'notify'};
    local $k->{'seg_bytes'} = 4096;
    local $k->{'max_bytes'} = 12288;
    local $k->{'max_age'}   = 60;
    rgrant( 'ret', 'notify', 'notify' );
    foreach my $i ( 1 .. 80 ) {
        $ntime += 13;
        publish_env(
            'channel'  => 'notify',
            'category' => 'notify',
            'payload'  => 'n' x 300,
            'event_id' => "n-$i",
        );
        flush_all() if $i % 10 == 0;
    }
    flush_all();
    my $s     = $data{'channels'}{'recording'}{'store'}{'ret'};
    my $total = 0;
    $total += -s $ARG foreach glob "$base/recordings/ret/notify.*.rec";
    ok $total <= 12288 + 4096, 'a category stays within its byte maximum';
    ok $s->{'expired'} >= 1,   'whole oldest segments left';
    my @modes = map { ( stat $ARG )[2] & 07777 } glob "$base/recordings/*/*";
    ok @modes && ( grep { $ARG != 0600 } @modes ) == 0,
        'every recording file is owner-only';
    {
        local $data{'channels'}{'cfg'}{'recording'}{'max_bytes'} = 4096;
        my $removed = $code{'channels.recording.ceiling'}->($ntime);
        ok $removed >= 1,
            'the zenka wide ceiling removes oldest closed segments';
    }
    $ntime += 61 * $sec;
    $code{'channels.recording.retention'}->( $s, $ntime );
    ok !glob("$base/recordings/ret/notify.*.rec"),
        'records past their age maximum leave';
    $code{'channels.recording.revoke'}->('ret');
}

######################################################################
say '## the complete live scenario';

%calls = ();
$code{'channels.recording.revoke'}->($ARG)
    for keys %{ $data{'channels'}{'recording'}{'grants'} };
open_desk( 'full', 41 );
grant( 'full', $ARG, 1 ) foreach qw| frames input |;
rgrant( 'full-desk', 'desktop.full', 'all' );
rgrant( 'full-text', '*',            'ticker,notify,speech' );
my $t1 = $ntime;
## cross-host notify : a forwarded copy keeps its origin ##
my ($n_ok) = publish_env(
    'channel'      => 'notify',
    'category'     => 'notify',
    'payload'      => 'build done',
    'event_id'     => 'full-n1',
    'origin_host'  => 'host-b',
    'forward_path' => ['notify@host-b'],
);
$ntime += 0.3 * $sec;
## ticker reaction : a new revision of the same event ##
publish_env(
    'channel'  => 'ticker',
    'category' => 'ticker',
    'payload'  => 'build done',
    'event_id' => 'full-n1',
    'revision' => $ARG,
) foreach 1 .. 2;
$ntime += 1.3 * $sec;
## delayed speech, then a re-spoken episode reference ##
publish_env(
    'channel'  => 'speech',
    'category' => 'speech',
    'payload'  => 'build done',
    'event_id' => 'full-s1',
);
publish_env(
    'channel'         => 'speech',
    'category'        => 'speech',
    'event_id'        => 'full-ep1',
    'reference'       => 'episode:abc:part-3',
    'reference_bytes' => 4200,
    'reference_sum'   => 'XYZ',
);
## saturated remote frames : nothing drains ##
my @fst = map {
    (   send_rec(
            'full', 'frames',
            'tile', { 'region' => 'r1' },
            'revision' => $ARG
        )
    )[0]
} 1 .. 60;
ok( ( grep { $ARG eq 'superseded' } @fst ) > 0,
    'saturated frames supersede by region'
);
$ntime += $sec;
send_rec( 'full', 'input', 'key',
    { 'code' => 'x', 'text' => $typed, 'pressed' => 1 } );
## input take-back while frames saturate ##
my ( $tb, $tbe ) = grant( 'full', 'input', 0, 'local-take-back' );
ok $tb eq 'revoked', 'input take-back works under saturated frames';
my ($after_tb) = send_rec( 'full', 'input', 'key', { 'pressed' => 1 } );
ok $after_tb eq 'refused', 'input after take-back is refused';
flush_all();
my $fd = $data{'channels'}{'recording'}{'grants'}{'full-desk'};
my $ft = $data{'channels'}{'recording'}{'grants'}{'full-text'};
ok $ft->{'stats'}{'recorded'} == 5,
    'notify, both ticker revisions, speech and the episode recorded';
ok $fd->{'stats'}{'recorded'} >= 2,
    'frames and the grant records recorded for the desktop';
ok index( all_files_text(), $typed ) < 0, 'typed text never recorded';
ok $calls{'speech'} == 2,                 'speech still went to its hold';
my $rf = review_open( 'recording' => 'full-text', 'id' => 'full-r' );
$ntime += 999 * $sec;
$code{'channels.replay.step'}->( $rf, $ntime );
my @fr = $code{'channels.replay.read'}->( 'full-r', 99 );
ok join(
    ',',
    map {
        "$ARG->{'inner'}{'event.id'}:" . "$ARG->{'inner'}{'event.revision'}"
    } @fr
    ) eq 'full-n1:0,full-n1:1,full-n1:2,full-s1:0,full-ep1:0',
    'replay returns every text event with its identity in order';
ok $fr[0]{'inner'}{'origin.host'} eq 'host-b',
    'the cross-host origin is kept';
ok $fr[4]{'inner'}{'payload.ref'} eq 'episode:abc:part-3',
    'the episode reference is kept, no audio stored';
my %calls_before = %calls;
my $rd = review_open( 'recording' => 'full-desk', 'id' => 'full-d' );
$code{'channels.replay.step'}->( $rd, $ntime );
my @fdr = $code{'channels.replay.read'}->( 'full-d', 99 );
my %rx2;
ok(
    (   grep {
            ( $code{'channels.desktop.receive'}
                    ->( \%rx2, $ARG->{'envelope'} ) )[0] ne 'refused'
        } @fdr
        ) == 0
        && !%{ $rx2{'held'} // {} },
    'desktop replay injects nothing live'
);
ok join( ',', sort %calls ) eq join( ',', sort %calls_before ),
    'replay causes no publication';
$st = cmd( 'recording-status', '' );
ok $st->{'mode'} eq 'true' && $st->{'data'} =~ m{replay full-d},
    'status lists grants, stores and replays';
ok index( $st->{'data'}, 'build done' ) < 0, 'status shows no payload';

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,.,,,,.,..,,.,.,..,,.,,,,.,,...,.,.,,,,,...,..,,...,..,,.,,,...,..,,..,,.,,,
#JYT7XG77TW4WJY3ANKTMYRTHPAXXLSS2OMOPR4FPXO52IFQKJKXCPEY5YWOOVPHNYJHZ6YNKEAE7A
#\\\|EPDC6IDT3K3MPILYLN2EJE6FBXSYDFSPXU776552JYUWJMHHHCH \ / AMOS7 \ YOURUM ::
#\[7]UYSLAWRTRSFT5XH6Q6OPNH2NRABT7B5KXDWELKWIJSCY4QQRSICY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
