#!/usr/bin/perl
## [:< ##
## synthetic large viewer lists and child decode lru tests ##

use v5.32;
use strict;
use warnings;
use English qw| -no_match_vars |;
use open    qw| :encoding(UTF-8) |;
use Cwd     qw| abs_path |;
use FindBin qw| $Bin |;
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data );

sub load_module {
    my $name = shift;
    my $path = "$root/src/$name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    my $cref = eval "sub {\n# line 1 \"$name\"\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
    return $cref;
}

load_module($ARG) for qw|
    viewer.session.light-start
    viewer.session.arm-timer
    viewer.session.light-insert
    viewer.session.light-tick
    viewer.session.detail-cache
    viewer.session.window-range
    viewer.session.window-request
    viewer.session.window-push
    viewer.session.fill-tick
    viewer.session.item-at
    viewer.session.show
    viewer.session.sort
    viewer.session.drop
    viewer.parent.session-state
    viewer.window.scale-fit
    viewer.window.image-area
    viewer.window.pixbuf-cache
    viewer.window.neighbour-thumb
    viewer.window.pixbuf-load
    viewer.window.pixbuf-current
    viewer.window.decode-arm
    viewer.window.decode-tick
    |;

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @_;
    if ($condition) {
        $pass++;
        print "ok     - $label\n";
    } else {
        $fail++;
        print "NOT OK - $label\n";
    }
}

{

    package FakeTimer;
    sub new       { return bless { 'active' => 1, %{ $_[1] } }, $_[0] }
    sub is_active { return $_[0]{'active'} }
    sub cancel    { $_[0]{'active'} = 0 }
}
my @interval_types;
$code{'base.interval.next'} = sub {
    push @interval_types, $_[0]{'type'};
    return 0.001;
};
$code{'event.add_timer'}         = sub { return FakeTimer->new( $_[0] ) };
$code{'base.logs'}               = sub { return TRUE };
$code{'viewer.window.watch-arm'} = sub { return TRUE };
my $ntime = 1000;
$code{'base.ntime'}         = sub { return ++$ntime };
$code{'viewer.parent.send'} = sub { return TRUE };
my @pushes;
$code{'viewer.parent.push-session'} = sub {
    push @pushes, $code{'viewer.parent.session-state'}->( $_[0] );
    return TRUE;
};

my ( $max_chunk, @detail_calls ) = ( 0, () );
$code{'test.light-scan'} = sub {
    my $state = shift;
    my @added;
    for my $count ( 1 .. $state->{'budget'} ) {
        last if $state->{'cursor'} >= $state->{'total'};
        my $sequence = $state->{'cursor'}++;
        push @added,
            {
            'image-checksum' => sprintf( 'S%05d', $sequence ),
            'score'          => $sequence % 17,
            'sequence'       => $sequence,
            'available'      => {},
            };
    }
    $max_chunk = @added if @added > $max_chunk;
    return {
        'mode' => 'true',
        'data' => {
            'added' => \@added,
            'done'  => $state->{'cursor'} >= $state->{'total'},
        },
    };
};
$code{'test.item-detail'} = sub {
    my $sum = shift;
    push @detail_calls, $sum;
    my ($sequence) = $sum =~ m|(\d+)|;
    return {
        'mode' => 'true',
        'data' => {
            'path'           => "/images/$sum.png",
            'analysed-path'  => "/thumbs/$sum.png",
            'image-checksum' => $sum,
            'score'          => $sequence % 17,
            'overlay'        => [],
            'votes'          => { 'up' => 0 },
        },
    };
};

sub start_session {
    my ( $id, $total, $budget ) = @_;
    $data{'viewer.sessions'}{$id} = {
        'id'            => $id,
        'name'          => $id,
        'route'         => 'test.action',
        'items'         => [],
        'current-index' => 0,
    };
    return $code{'viewer.session.light-start'}->(
        $id,
        {   'scan-route' => 'test.light-scan',
            'scan-state' => {
                'cursor' => 0,
                'total'  => $total,
                'budget' => $budget,
            },
            'detail-route'      => 'test.item-detail',
            'light-chunk-size'  => $budget,
            'detail-chunk-size' => 3,
        }
    );
}

sub pump_light {
    my $id = shift;
    for my $round ( 1 .. 5000 ) {
        return TRUE
            if $data{'viewer.sessions'}{$id}{'list-done'}
            and not $data{'viewer.sessions'}{$id}{'light-sort-state'};
        $code{'viewer.session.light-tick'}->( { 'id' => $id } );
    }
    die "light listing did not finish";
}

sub pump_fill {
    my $id = shift;
    for my $round ( 1 .. 1000 ) {
        return TRUE if not $data{'viewer.sessions'}{$id}{'fill'};
        $code{'viewer.session.fill-tick'}->( { 'id' => $id } );
    }
    die "detail fill did not finish";
}

start_session( 'BIG', 10000, 34 );
pump_light('BIG');
ok( $data{'viewer.sessions'}{BIG}{'item-total'} == 10000
        && @{ $data{'viewer.sessions'}{BIG}{'light-items'} } == 10000
        && $max_chunk <= 34
        && @detail_calls == 0,
    'a 10000 item light list advances by one chunk budget per tick'
);

start_session( 'SMALL', 40, 5 );
pump_light('SMALL');
@detail_calls = ();
@pushes       = ();
pump_fill('SMALL');
my $small_state = $pushes[-1];
ok( $data{'viewer.sessions'}{SMALL}{'item-total'} == 40
        && @{ $data{'viewer.sessions'}{SMALL}{'items'} } == 13
        && @detail_calls == 13
        && $small_state->{'item-total'} == 40
        && $small_state->{'absolute-index'} == 0
        && $small_state->{'current-index'} == 0,
    'the first fill sends only a detailed window with the global count'
);

$data{'viewer.sessions'}{BIG}{'speed'} = 0;
my $slow = $code{'viewer.session.window-range'}->( 'BIG', 5000, 1 );
$data{'viewer.sessions'}{BIG}{'speed'} = 4;
my $forward  = $code{'viewer.session.window-range'}->( 'BIG', 5000,  1 );
my $backward = $code{'viewer.session.window-range'}->( 'BIG', 5000, -1 );
ok( $slow->{'size'} == 13
        && $forward->{'size'} == 29
        && $forward->{'start'} == 4993
        && $forward->{'end'} - 5000 == 21
        && $backward->{'start'} == 4979
        && 5000 - $backward->{'start'} == 21,
    'repeated navigation widens and leans the window in each direction'
);

my $older = $code{'viewer.session.window-request'}->( 'SMALL', 20, 1 );
my $newer = $code{'viewer.session.window-request'}->( 'SMALL', 30, 1 );
@detail_calls = ();
@pushes       = ();
pump_fill('SMALL');
ok( $newer->{'data'} > $older->{'data'}
        && !( grep { $_ eq 'S00020' } @detail_calls )
        && $data{'viewer.sessions'}{SMALL}{'current-index'} == 30
        && $pushes[-1]{'absolute-index'} == 30
        && $pushes[-1]{'current-index'} == 3,
    'a newer request drops the stale window and keeps global position'
);

@detail_calls = ();
$code{'viewer.session.sort'}->( 'SMALL', 'score' );
pump_light('SMALL');
my @scores = map { $ARG->{'score'} }
    @{ $data{'viewer.sessions'}{SMALL}{'light-items'} };
my $sorted = 1;
$sorted &&= $scores[$_] <= $scores[ $_ + 1 ] for 0 .. $#scores - 1;
ok( $sorted && @detail_calls == 0,
    'sort reorders only the light list without building details' );
pump_fill('SMALL');
my $dropped_sum
    = $data{'viewer.sessions'}{SMALL}{'light-items'}[0]{'image-checksum'};
$code{'viewer.session.drop'}->( 'SMALL', 0 );
ok( $data{'viewer.sessions'}{SMALL}{'item-total'} == 39
        && !exists $data{'viewer.sessions'}{SMALL}{'light-map'}{$dropped_sum}
        && ( grep { $ARG->{'image-checksum'} eq $dropped_sum }
        @{ $data{'viewer.sessions'}{SMALL}{'light-items'} } ) == 0,
    'dropping removes the item from the light list and global count'
);

$data{'viewer.sessions'}{SMALL}{'detail-cache-max'} = 3;
$code{'viewer.session.detail-cache'}->(
    $data{'viewer.sessions'}{SMALL},
    'put', $_, { 'image-checksum' => $_ }
) for qw| C1 C2 C3 C4 C5 |;
ok( keys %{ $data{'viewer.sessions'}{SMALL}{'detail-cache'} } == 3
        && !exists $data{'viewer.sessions'}{SMALL}{'detail-cache'}{C1}
        && exists $data{'viewer.sessions'}{SMALL}{'detail-cache'}{C5},
    'the parent detail cache evicts least recently used entries'
);

{

    package FakeCanvas;
    sub new                  { return bless { 'draws' => 0 }, shift }
    sub get_allocated_width  { return 640 }
    sub get_allocated_height { return 480 }
    sub queue_draw           { $_[0]{'draws'}++ }

    package Gtk3::Gdk::Pixbuf;
    our @loads;

    sub new_from_file {
        my ( $class, $path ) = @_;
        push @loads, $path;
        return bless { 'path' => $path, 'w' => 1000, 'h' => 500 }, $class;
    }
    sub get_width                  { return $_[0]{'w'} }
    sub get_height                 { return $_[0]{'h'} }
    sub apply_embedded_orientation { return $_[0] }

    sub scale_simple {
        my ( $self, $width, $height ) = @_;
        return bless {
            'path'   => $self->{'path'},
            'w'      => $width,
            'h'      => $height,
            'scaled' => 1,
            },
            ref $self;
    }

    package Gtk3::Gdk::PixbufAnimation;
    our @ISA = qw| Gtk3::Gdk::Pixbuf |;
    sub is_static_image  { return 1 }
    sub get_static_image { return $_[0] }
}
$data{'viewer.window.decode-cache-size'} = 3;
my @decode_items = map {
    my $sum = sprintf 'S%05d', $_;
    $code{'test.item-detail'}->($sum)->{'data'};
} 0 .. 4;
$data{'viewer.sessions'}{DECODE} = {
    'current-index' => 0,
    'direction'     => 1,
    'items'         => \@decode_items,
    'window'        => {
        'canvas'                => FakeCanvas->new,
        'decode-cache'          => {},
        'decode-order'          => [],
        'decode-interval-state' => {},
    },
};
my $decode_session = $data{'viewer.sessions'}{DECODE};
my $area  = $code{'viewer.window.image-area'}->( $decode_session, 640, 480 );
my $first = $code{'viewer.window.pixbuf-current'}
    ->( 'DECODE', $decode_items[0], $area );
ok( $first->{'path'} eq '/thumbs/S00000.png'
        && $first->{'scaled'}
        && !
        exists $decode_session->{'window'}{'decode-cache'}
        {'full:/images/S00000.png'},
    'a missing full image shows its scaled thumbnail before decoding'
);
$code{'viewer.window.decode-tick'}->( { 'id' => 'DECODE' } );
my $replacement = $code{'viewer.window.pixbuf-current'}
    ->( 'DECODE', $decode_items[0], $area );
ok( $replacement->{'path'} eq '/images/S00000.png'
        && $replacement->{'scaled'},
    'the decoded full image replaces the thumbnail'
);
$data{'viewer.window.decode-ahead-count'} = 2;
$code{'viewer.window.decode-tick'}->( { 'id' => 'DECODE' } ) for 1 .. 2;
$code{'viewer.window.pixbuf-load'}
    ->( 'DECODE', $decode_items[$_], $area, 'full' )
    for 3, 4;
my $decode_cache = $decode_session->{'window'}{'decode-cache'};
ok( keys %{$decode_cache} <= 3
        && exists $decode_cache->{'full:/images/S00000.png'}
        && !exists $decode_cache->{'full:/images/S00001.png'}
        && exists $decode_cache->{'full:/images/S00004.png'}
        && ( grep { not $ARG->{'pixbuf'}->{'scaled'} }
        values %{$decode_cache} ) == 0,
    'predictive decoding scales ahead and enforces the child pixbuf lru'
);
ok( ( grep { $_ eq 'viewer-decode-ahead' } @interval_types ) > 0
        && ( grep { $_ eq 'viewer-light-list' } @interval_types ) > 0
        && ( grep { $_ eq 'viewer-detail-fill' } @interval_types ) > 0,
    'all light, fill and decode timers use their interval types'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,..,.,.,.,,,,.,,.,,,..,,,,.,.,,,,,,,,..,,..,..,,...,.,.,.,.,.,,,,..,,..,,..,
#FPNUMTFOUWWG7Y4NWWJ5OEKFG35GX6WA37VEOMMSHOXWLKYSARB6TGWMCP52VETABFMA46JX2GA5U
#\\\|QJWSXILAO53YUOXXE5PJQX52WRHAHJJ2ITDOCSSDFYOHUYK4S46 \ / AMOS7 \ YOURUM ::
#\[7]NM34KKTJI273OTG6X75UIVPUGHNQYM6ALMBDAE4OLXOTD3YYNEDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
