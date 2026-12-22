#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use File::Temp qw| tempdir |;
use File::Copy qw| copy |;
use FindBin    qw| $RealBin |;
use Cwd        qw| abs_path |;

BEGIN {
    *CORE::GLOBAL::time = sub() {1_900_000_000}
}

## canary phase 4 : real holder reads and a real private store in temp dirs.
## fanotify frames exercise the nonblocking parser. only a live zenka with the
## needed capability can establish real fanotify delivery and identity

use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up = File::Spec->updir;
    $main::root_path = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    unshift @INC,
        File::Spec->catdir( $main::root_path, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use AMOS7::B32                ();
use Crypt::PRNG::Fortuna      ();

*main::encode_b32r = \&AMOS7::B32::encode_b32r;

our ( %data, %code, %keys );
my ( $checks, $failed ) = ( 0, 0 );

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $checks++;
    $failed++ if not $cond;
    say $cond ? "ok   : $label" : "FAIL : $label";
}

sub slurp_src {
    my $path = File::Spec->catfile( $main::root_path, @ARG );
    open( my $fh, '<:encoding(UTF-8)', $path ) or die "cannot read $path";
    local $RS = undef;
    return scalar <$fh>;
}

sub slurp_raw {
    return '' if not -f $ARG[0];
    open( my $fh, '<:raw', $ARG[0] ) or return '';
    local $RS = undef;
    return scalar(<$fh>) // '';
}

my @names = qw|
    base.interval.next base.interval.rhythm.non-linear
    base.chk-sum.bmw.512.B32 base.base32.encode
    |;
{
    opendir( my $dh, File::Spec->catdir( $main::root_path, 'src' ) ) or die;
    push @names, sort grep {m{\Acanary\.}} readdir $dh;
}
foreach my $name (@names) {
    my $src = slurp_src( 'src', $name );
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;
    $code{$name}
        = eval "no bytes; use File::stat; use open qw| "
        . ":encoding(UTF-8) |; sub {\n# line 1 \"$name\"\n"
        . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
}

my $base   = tempdir( CLEANUP => 1 );
my $holder = "$base/holder";
my $priv   = "$base/canary-private";
my $clock  = 1_900_000_000;
my $ntime  = sub { ( $clock - 1_023_228_000 ) * 4200 };
my $rng    = Crypt::PRNG::Fortuna->new;
my ( @logs, @sent, @timers );

$code{'base.logs'} = sub {
    my @a = @ARG;
    shift @a if @a > 1 and defined $a[0] and $a[0] =~ m{\A[\d:]+\z};
    no warnings;
    push @logs, sprintf( shift(@a) // '', @a );
};
$code{'base.log'} = $code{'base.logs'};
$code{'base.s_warn'}
    = sub { push @logs, sprintf $ARG[0], @ARG[ 1 .. $#ARG ] };
$code{'base.ntime'} = $ntime;
$code{'base.ntime.b32'}
    = sub { encode_b32r( sprintf '%d', $ntime->() ) };
$code{'base.time'}           = sub { Time::HiRes::time() };
$code{'base.prng.bytes'}     = sub { $rng->bytes( $ARG[0] ) };
$code{'base.perlmod.load'}   = sub { eval "require $ARG[0]; 1" };
$code{'base.perlmod.loaded'} = sub {
    ( my $f = "$ARG[0].pm" ) =~ s|::|/|g;
    exists $INC{$f};
};
$code{'chk-sum.bmw.512.B32'}   = $code{'base.chk-sum.bmw.512.B32'};
$code{'base32.encode'}         = $code{'base.base32.encode'};
$code{'base.sort'}             = sub { sort @ARG };
$code{'base.context.list'}     = sub {@ARG};
$code{'canary.session.ask'}    = sub {TRUE};
$code{'protocol-7.route-send'} = sub { push @sent, $ARG[0]; TRUE };

{

    package T;
    sub cancel { $_[0]{'live'} = 0 }
}
$code{'event.add_timer'} = sub {
    my $t = bless { 'p' => $ARG[0], 'live' => 1 }, 'T';
    push @timers, $t;
    return $t;
};
$code{'event.add_io'} = sub {
    return bless { 'p' => $ARG[0], 'live' => 1 }, 'T';
};
$code{'event.del_io'} = sub {
    $ARG[0]->cancel if ref $ARG[0];
    return TRUE;
};
my $flush = sub {
    $ARG->{'live'} = 0
        foreach
        grep { ( $ARG->{'p'}{'handler'} // '' ) eq 'canary.writer.flush' }
        @timers;
    delete $data{'canary'}{'writer'}{'timer'};
    $code{'canary.writer.flush'}->(undef);
};

$data{'system'}{'zenka'}{'name'}        = 'n7fs-test';
$data{'canary'}{'cfg'}{'private_dir'}   = $priv;
$data{'canary'}{'cfg'}{'owner'}         = 'owner';
$data{'canary'}{'cfg'}{'batch_seconds'} = 30;
$data{'canary'}{'cfg'}{'queue_max'}     = 4096;
$data{'canary'}{'cfg'}{'n7fs_fanotify'} = 'off';
foreach my $type (
    [ 'canary-writer',         0.21, 1.3, 89 ],
    [ 'canary-alarm-summary',  89,   1.3, 987 ],
    [ 'canary-alarm-retry',    3,    1.4, 377 ],
    [ 'canary-presence-retry', 8,    1.2, 377 ],
    [ 'canary-test-expire',    61,   1.3, 233 ],
    [ 'canary-n7fs-index',     13,   1.3, 233 ],
) {
    $data{'base'}{'interval'}{'cfg'}{'type'}{ $type->[0] } = {
        'start'      => $type->[1],
        'factor'     => $type->[2],
        'cap'        => $type->[3],
        'cap_jitter' => 1,
    };
}

my $queue = sub { $data{'canary'}{'queue'} // [] };
my $hits  = sub {
    my ( $frames, $torn, $why ) = $code{'canary.store.read'}->('hits');
    return $frames ? grep { $ARG->{'fields'}{'type'} eq 'hit' } @$frames : ();
};
my $mode_of = sub { my @s = CORE::stat( $ARG[0] ); @s ? $s[2] & 07777 : -1 };

require AMOS7::N7FS::Canary;
require AMOS7::N7FS::Holder;
require AMOS7::N7FS;
require AMOS7::N7FS::Sum;

say ': 1 : no placements means an inactive hot-path guard';
my $ordinary = "ordinary recovery material\n";
my $ordinary_name
    = AMOS7::N7FS::Sum::bmw_b32( AMOS7::N7FS::Sum::bmw384_bytes($ordinary) );
AMOS7::N7FS::Holder::holder_mkdir($holder);
AMOS7::N7FS::write_new_file( "$holder/$ordinary_name", $ordinary );
AMOS7::N7FS::Canary::configure( [], sub { die 'unexpected observer' } );
ok( !AMOS7::N7FS::Canary::active(), 'idle : registry inactive' );
ok( AMOS7::N7FS::Holder::holder_read( $holder, $ordinary_name ) eq $ordinary,
    'idle : ordinary holder read unchanged'
);
ok( !@{ $queue->() }, 'idle : no hit without placements' );
$code{'canary.init_code'}->();
$code{'canary.n7fs.init_code'}->();
ok( $code{'canary.n7fs.index.load'}->() == 0,
    'idle : absent private index loads zero placements'
);
ok( ( $data{'canary'}{'cfg'}{'n7fs_fanotify'} // '' ) eq 'off',
    'config : one key selects filesystem coverage'
);

say ': 2 : private placement and unique plausible content';
my $placed = $code{'canary.n7fs.place'}->(
    {   'holder'       => $holder,
        'holder_label' => 'standby-a',
        'tree_name'    => 'recovery-notes',
        'label'        => 'private file place',
        'host_label'   => 'host-a',
    }
);
ok( ( $placed->{'mode'} // '' ) eq 'true', 'place : true' );
my ($id)
    = grep { ( $data{'canary'}{'placements'}{$ARG}{'kind'} // '' ) eq 'file' }
    keys %{ $data{'canary'}{'placements'} };
my $p = $data{'canary'}{'placements'}{$id};
ok( defined $id && $id =~ m|\Acanary\.file\.[A-Z2-7]{32,64}\z|,
    'place : fresh native file id' );
ok( $p->{'name'} =~ m|\A[A-Z2-7]{77}\z|
        && $p->{'address'} =~ m|\AV7[A-Z2-7]{5}/[A-Z2-7]{7}/[A-Z2-7]{77}\z|,
    'place : ordinary BMW and AMOS address shapes'
);
my $content = slurp_raw( $p->{'path'} );
ok( $content        =~ m{recovery archive = standby}
        && $content =~ m{\Q$id\E} == 0
        && $content =~ m|reference = [A-Z2-7]{32,64}|,
    'content : plausible and unique without a real credential or host'
);
ok( $mode_of->($priv) == 0700 && $mode_of->("$priv/file-index") == 0600,
    'private modes : directory 0700 and index 0600' );
ok( $code{'canary.n7fs.template'}->() =~ m{<standby-holder>}
        && $code{'canary.n7fs.template'}->() !~ m{private file place},
    'template : placeholders only'
);
my $status = $code{'canary.n7fs.status'}->();
ok( $status->{'data'} =~ m{reduced coverage : API only},
    'status : disabled listener openly states reduced coverage'
);
$clock += 400;
$code{'canary.n7fs.index.load'}->();
$p = $data{'canary'}{'placements'}{$id};

say ': 3 : holder read, range, download and verification each hit once';
my $before = scalar @{ $queue->() };
ok( AMOS7::N7FS::Holder::holder_read( $holder, $p->{'name'} ) eq $content,
    'read : returned bytes unchanged' );
ok( @{ $queue->() } == $before + 1, 'read : one hit' );
my $read_ev = $queue->()->[-1];
ok( ( $read_ev->{'op'} // '' ) eq 'read'
        && ( $read_ev->{'path'} // '' ) eq $p->{'path'}
        && ( $read_ev->{'pid'}  // '' ) == $PROCESS_ID
        && length( $read_ev->{'host'} // '' ),
    'read : operation, path, process and host recorded'
);
AMOS7::N7FS::Holder::holder_read_range( $holder, $p->{'name'}, 0, 8 );
ok( @{ $queue->() } == $before + 2
        && ( $queue->()->[-1]{'op'} // '' ) eq 'range',
    'range : one hit'
);
AMOS7::N7FS::Holder::holder_download( $holder, $p->{'name'},
    "$base/download" );
ok( @{ $queue->() } == $before + 3
        && ( $queue->()->[-1]{'op'} // '' ) eq 'download',
    'download : one hit before the linked copy is returned'
);
AMOS7::N7FS::Holder::holder_verify( $holder, $p->{'name'}, $p->{'path'},
    qw| list | );
ok( @{ $queue->() } == $before + 4
        && ( $queue->()->[-1]{'op'} // '' ) eq 'verify',
    'verify : nested reads stay one hit'
);
ok( !AMOS7::N7FS::Canary::automatic( $p->{'address'},
        { 'category' => 'default' } )
        && AMOS7::N7FS::Canary::automatic(
        'V7AAAAA/AAAAAAA/AAAAAAAA', { 'category' => 'default' }
        ),
    'maintenance : registry exclusion leaves ordinary objects covered'
);

say ': 4 : local store open and restore observation';

BEGIN {
    $INC{'Filesys/Statvfs.pm'} = 1;

    package Filesys::Statvfs;
    use base qw| Exporter |;
    our @EXPORT_OK = qw| statvfs |;
    sub statvfs { return () }
}
require AMOS7::N7FS::Store;
my $store = "$base/store";
my $addr  = {
    'epoch' => AMOS7::N7FS::Sum::epoch_from_b32(
        ( split m|/|, $p->{'address'} )[0]
    ),
    'amos' => ( split m|/|, $p->{'address'} )[1],
    'bmw'  => $p->{'name'},
};
my $node = AMOS7::N7FS::Store::node_path( $store, $addr );
AMOS7::N7FS::make_dirs($node);
AMOS7::N7FS::write_new_file( "$node/content", $content );
AMOS7::N7FS::make_dirs("$node/meta");
AMOS7::N7FS::Store::_v1_write_meta(
    $node,
    {   'import_ntime' => '20261222000000',
        'size'         => length($content),
        'bmw'          => $p->{'name'},
        'amos'         => $addr->{'amos'},
    }
);
my $store_p = { %{$p}, 'path' => "$node/content" };
AMOS7::N7FS::Canary::configure( [ $p, $store_p ],
    sub { $code{'canary.n7fs.observe'}->(@ARG) } );
my $store_before = scalar @{ $queue->() };
AMOS7::N7FS::Store::node_verify( $store, $addr, 1, undef, qw| restore | );
ok( @{ $queue->() } == $store_before + 1
        && ( $queue->()->[-1]{'op'} // '' ) eq 'restore',
    'store : restore verification observes the content open once'
);
my ( $fh, $open_st ) = AMOS7::N7FS::Store::_open_regular("$node/content");
close $fh;
ok( @{ $queue->() } == $store_before + 2
        && ( $queue->()->[-1]{'op'} // '' ) eq 'open',
    'store : common local content open observes before bytes are returned'
);

say ': 5 : sealed bytes and automatic maintenance exclusion';
my $sealed = $rng->bytes(311);
my $sealed_name
    = AMOS7::N7FS::Sum::bmw_b32( AMOS7::N7FS::Sum::bmw384_bytes($sealed) );
AMOS7::N7FS::write_new_file( "$holder/$sealed_name", $sealed );
my $sealed_p = {
    %{$p},
    'canary_id' => 'canary.file.SEALEDTEST',
    'name'      => $sealed_name,
    'path'      => "$holder/$sealed_name",
    'address'   => $sealed_name,
};
AMOS7::N7FS::Canary::configure( [ $p, $sealed_p ],
    sub { $code{'canary.n7fs.observe'}->(@ARG) } );
my $sealed_before = scalar @{ $queue->() };
ok( AMOS7::N7FS::Holder::holder_read( $holder, $sealed_name ) eq $sealed,
    'sealed : ciphertext returned without plaintext or keys'
);
ok( @{ $queue->() } == $sealed_before + 1,
    'sealed : ciphertext source read alarms'
);
my $names = AMOS7::N7FS::Canary::maintenance_names( $holder,
    [ $ordinary_name, $sealed_name ] );
ok( @{$names} == 1 && $names->[0] eq $ordinary_name,
    'maintenance : only the canary name is excluded'
);
my $scrub_before = scalar @{ $queue->() };
my $scrubbed
    = AMOS7::N7FS::Holder::holder_scrub( $holder,
    [ $ordinary_name, $sealed_name ],
    undef, undef );
ok( $scrubbed->{'ok'} == 1 && @{ $queue->() } == $scrub_before,
    'scrub : ordinary object checked and canary neither read nor hit'
);
require AMOS7::N7FS::Placement;
my $census = AMOS7::N7FS::Placement::_map_census(
    {   'nodes' => {
            'ordinary'      => { 'blob' => $ordinary_name, 'added' => 1 },
            $p->{'address'} => { 'blob' => $p->{'name'},   'added' => 1 },
        }
    },
    2,
    'digest' => TRUE,
    'skip'   => \&AMOS7::N7FS::Canary::automatic,
);
ok( $census->{'count'} == 1 && $census->{'covered'}[0] eq 'ordinary',
    'receipt : canary excluded from sampled coverage and ordinary retained'
);

say ': 6 : deployment, maintenance, expiry and self-test dispositions';
AMOS7::N7FS::Canary::configure( [$p],
    sub { $code{'canary.n7fs.observe'}->(@ARG) } );
my $window = $code{'canary.n7fs.window'}
    ->( { 'canary_id' => $id, 'ops' => 'range', 'seconds' => 13 } );
ok( ( $window->{'mode'} // '' ) eq 'true', 'window : recorded' );
$p = $data{'canary'}{'n7fs'}{'placements'}{$id};
AMOS7::N7FS::Holder::holder_read_range( $holder, $p->{'name'}, 0, 4 );
ok( ( $queue->()->[-1]{'disposition'} // '' ) eq 'expected_maintenance',
    'window : declared operation is expected maintenance'
);
AMOS7::N7FS::Holder::holder_read( $holder, $p->{'name'} );
ok( ( $queue->()->[-1]{'disposition'} // '' ) eq 'unexpected',
    'window : wrong operation remains unexpected'
);
$clock += 14;
AMOS7::N7FS::Holder::holder_read_range( $holder, $p->{'name'}, 0, 4 );
ok( ( $queue->()->[-1]{'disposition'} // '' ) eq 'unexpected',
    'window : expired operation remains unexpected'
);
$p->{'deployment_until'} = $ntime->() + 10000;
$p->{'deployment_pid'}   = $PROCESS_ID + 1;
AMOS7::N7FS::Holder::holder_read( $holder, $p->{'name'} );
ok( ( $queue->()->[-1]{'disposition'} // '' ) eq 'unexpected',
    'deployment : unknown process remains unexpected'
);
my $tested = $code{'canary.n7fs.test'}
    ->( { 'canary_id' => $id, 'nonce' => 'file-test-nonce' } );
ok( ( $tested->{'mode'} // '' ) eq 'true'
        && ( $queue->()->[-1]{'self_test'} // '' ) eq 'yes',
    'self-test : real holder read takes the common detector'
);
ok( ( $queue->()->[-1]{'nonce_sum'} // '' ) ne 'file-test-nonce' && !scalar(
        grep { index( join( ' ', values %{$ARG} ), 'file-test-nonce' ) >= 0 }
            @{ $queue->() }
    ),
    'self-test : only the nonce checksum is retained'
);
$p->{'expected_sources'} = $read_ev->{'host'};
AMOS7::N7FS::Holder::holder_read( $holder, $p->{'name'} );
ok( ( $queue->()->[-1]{'disposition'} // '' ) eq 'expected_scanner',
    'scanner : declared source class is retained and expected'
);
delete $p->{'expected_sources'};
$p->{'test_next'} = { 'expires' => $ntime->() - 1 };
AMOS7::N7FS::Holder::holder_read( $holder, $p->{'name'} );
ok( ( $queue->()->[-1]{'disposition'} // '' ) eq 'unexpected',
    'self-test : an expired pending window is unexpected'
);
delete $p->{'test_next'};

say ': 7 : nonblocking fanotify frames, process facts and overflow';
my $fan_before = scalar @{ $queue->() };
pipe( my $fan_r, my $fan_w );
sysopen( my $direct, $p->{'path'}, 0 );
my $event = pack( 'L C C S Q< l l', 24, 2, 0, 24, 0x20,
    fileno($direct), $PROCESS_ID );
syswrite( $fan_w, $event );
close $fan_w;
my $fake_fan = { 'fh' => $fan_r, 'buf' => '' };
my ( $events, $fan_why ) = AMOS7::N7FS::Canary::fanotify_poll($fake_fan);
ok( !defined $fan_why && @{$events} == 1,
    'fanotify : one parsed open event without a permission hook' );
$code{'canary.n7fs.observe'}->( $events->[0]->@* );
ok( @{ $queue->() } == $fan_before + 1
        && ( $queue->()->[-1]{'detector'} // '' ) eq 'n7fs.fanotify'
        && ( $queue->()->[-1]{'uid'}      // '' ) == $EFFECTIVE_USER_ID
        && length( $queue->()->[-1]{'exe'} // '' ),
    'fanotify : direct open joins path and available process identity'
);
close $fan_r;

my $live_hits = 0;
my ( $live_fan, $live_why )
    = AMOS7::N7FS::Canary::fanotify_start( [ $p->{'path'} ] );
if ( defined $live_fan ) {
    copy( $p->{'path'}, "$base/direct-copy" ) or die 'direct copy failed';
    my ( $live_events, $live_error )
        = AMOS7::N7FS::Canary::fanotify_poll($live_fan);
    ok( !defined $live_error && @{$live_events} >= 1,
        'fanotify : real source copy produced a notification event' );
    foreach my $live_event ( @{$live_events} ) {
        $code{'canary.n7fs.observe'}->( $live_event->@* );
        $live_hits++;
    }
    AMOS7::N7FS::Canary::fanotify_stop($live_fan);
} else {
    ok( length( $live_why // '' ),
        'fanotify : unavailable live listener has an explicit reason' );
}

pipe( $fan_r, $fan_w );
$event = pack( 'L C C S Q< l l', 24, 2, 0, 24, 0x4000, -1, 0 );
syswrite( $fan_w, $event );
close $fan_w;
$data{'canary'}{'n7fs'}{'fan'} = { 'fh' => $fan_r, 'buf' => '' };
$code{'canary.n7fs.fs.poll'}->();
ok( exists $data{'canary'}{'n7fs'}{'coverage_seen'}
        {'fanotify queue overflow'},
    'fanotify : queue overflow produces explicit degraded coverage'
);
$data{'canary'}{'n7fs'}{'fan_watcher'} = bless { 'live' => 1 }, 'T';
$code{'canary.n7fs.fs.stop'}->();
{
    local $OSNAME = 'unsupported-test';
    my ( $no_fan, $why )
        = AMOS7::N7FS::Canary::fanotify_start( [ $p->{'path'} ] );
    ok( !defined $no_fan && ( $why // '' ) eq 'unsupported platform',
        'fallback : unsupported platform is explicit' );
}
$data{'canary'}{'cfg'}{'n7fs_fanotify'} = 'required';
$status = $code{'canary.n7fs.status'}->();
ok( ( $status->{'mode'} // '' ) eq 'false'
        && $status->{'data'} =~ m{required but unavailable},
    'fallback : required mode reports unmet dependency'
);
$data{'canary'}{'cfg'}{'n7fs_fanotify'} = 'off';

say ': 8 : queue saturation remains a visible evidence gap';
$flush->();
$data{'canary'}{'cfg'}{'queue_max'} = 1;
AMOS7::N7FS::Holder::holder_read( $holder, $p->{'name'} );
AMOS7::N7FS::Holder::holder_read( $holder, $p->{'name'} );
ok( @{ $queue->() } == 1 && ( $data{'canary'}{'gap'}{'count'} // 0 ) == 1,
    'capacity : full queue does not backpressure the holder read'
);
$data{'canary'}{'cfg'}{'queue_max'} = 4096;

say ': 9 : rotation, retired detection, removal and durable history';
my $rotated = $code{'canary.n7fs.rotate'}->( { 'canary_id' => $id } );
ok( ( $rotated->{'mode'} // '' ) eq 'true', 'rotate : true' );
my ($new_id) = grep {
    $ARG ne $id
        && ( $data{'canary'}{'placements'}{$ARG}{'kind'} // '' ) eq 'file'
} keys %{ $data{'canary'}{'placements'} };
my $new_p = $data{'canary'}{'placements'}{$new_id};
ok( defined $new_id && $new_id ne $id && $new_p->{'name'} ne $p->{'name'},
    'rotate : fresh id and fresh content address' );
ok( slurp_raw( $new_p->{'path'} ) ne $content,
    'rotate : fresh decoy content' );
my $retired_before = scalar @{ $queue->() };
AMOS7::N7FS::Holder::holder_read( $holder, $p->{'name'} );
ok( @{ $queue->() } == $retired_before + 1
        && ( $queue->()->[-1]{'canary_id'} // '' ) eq $id,
    'retired : old object remains detect-only'
);
my $removed = $code{'canary.n7fs.remove'}->($id);
ok( ( $removed->{'mode'} // '' ) eq 'true' && !-e $p->{'path'},
    'remove : retired exposure is removed' );
$data{'canary'}{'presence'}{'owner'}{'state'} = 'present';
$flush->();
my @journal = $hits->();
ok( @journal == 17 + $live_hits,
    'journal : every API and filesystem hit appended' );
ok( scalar(
        grep {
                   ( $ARG->{'fields'}{'canary_id'} // '' ) eq $id
                && ( $ARG->{'fields'}{'placement'} // '' ) eq 'joined'
        } @journal
    ) >= 10,
    'journal : hits join the private file placement'
);
ok( $code{'canary.chain.verify'}->('hits')->{'ok'}
        && $code{'canary.chain.verify'}->('lifecycle')->{'ok'},
    'journal : hit and lifecycle BMW chains verify'
);
ok( !scalar(
        grep {
            index(
                join( ' ', values %{ $ARG->{'fields'} } ),
                'ordinary recovery material, verify before use'
                )
                >= 0
        } @journal
    ),
    'journal : decoy file content is never recorded'
);
my $history_before = scalar $hits->();
ok( $history_before > 0 && $code{'canary.chain.verify'}->('hits')->{'ok'},
    'remove : hit history remains intact' );
my ($all_frames) = $code{'canary.store.read'}->('hits');
ok( scalar(
        grep { ( $ARG->{'fields'}{'type'} // '' ) eq 'coverage-degraded' }
            @{$all_frames}
    ) >= 1,
    'journal : reduced coverage has a durable record'
);
ok( scalar(
        grep {
            index(
                $ARG->{'call_args'}{'args'} // '',
                'canary file host-a local at'
                )
                >= 0
        } @sent
    ) >= 1,
    'alarm : existing non-blocking alarm carries generic placement only'
);

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,..,,..,,.,,,.,,.,.,.,,,,,,,,.,,,..,,..,,,,,..,,...,..,,...,,..,,..,,,.,...,
#6UG2C7RHQC3NTEXEQG2CQ3H2HVCS5MDOQBU5SXTFBGKYYAGPTIJOXYTH3HDLIFD7C3HQUEQDFJVBM
#\\\|P2XSVJR5ABL2FR2G6YUZKIALOQKHY4KQM7WCMPYNZJGWYLAQ5HD \ / AMOS7 \ YOURUM ::
#\[7]S5VNCP33AVOUB2UKRPEYWESEECGABZMNCRSY5RJ5K5PFLX2DWUCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
