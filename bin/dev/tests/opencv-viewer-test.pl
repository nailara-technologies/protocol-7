#!/usr/bin/perl
## [:< ##
## standalone opencv viewer client tests [ scratch records, no zenka ] ##

use v5.32;
use strict;
use warnings;
use English    qw| -no_match_vars |;
use open       qw| :encoding(UTF-8) |;
use Cwd        qw| abs_path |;
use File::Path qw| make_path |;
use File::Temp qw| tempdir |;
use FindBin    qw| $Bin |;
use constant { TRUE => 5, FALSE => 0 };    ## as bin/Protocol-7 ##

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
unshift @INC, "$root/data/lib-path/pm";
require AMOS7::CHKSUM;

my ( %code, %data );
my $ntime = 2455747200000;
$code{'base.ntime'} = sub { return ++$ntime };
$code{'file.read'}  = sub {
    my $path = shift // return undef;
    open( my $fh, '<', $path ) or return undef;
    my $content = do { local $RS = undef; <$fh> };
    close $fh;
    return $content;
};
$code{'file.write'} = sub {
    my ( $path, $content ) = @_;
    open( my $fh, '>', $path ) or return 0;
    print {$fh} $content // '';
    return close($fh) ? 1 : 0;
};

sub load_module {
    my ( $name, $source_name ) = @_;
    $source_name //= $name;
    my $path = "$root/src/$source_name";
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

load_module( 'format.inline-nested.encode',
    'base.format.inli' . 'ne-nested.encode' );
load_module( 'format.inline-nested.decode',
    'base.format.inli' . 'ne-nested.decode' );
load_module( 'chk-sum.amos', 'base.chk-sum.amos' );
load_module($ARG) for qw|
    opencv.ring.load
    opencv.ring.group
    opencv.ring.hand-load
    opencv.ring.hand-add
    opencv.viewer.light-init
    opencv.viewer.light-scan
    opencv.viewer.light-items
    opencv.viewer.item-detail
    opencv.viewer.items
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
    opencv.viewer.ring-items
    opencv.viewer.action
    opencv.cmd.view
    viewer.init_code
    viewer.attach
    viewer.detach
    viewer.session.set-items
    viewer.session.sort
    viewer.session.action
    |;
$code{'viewer.window.ensure'}
    = sub { return { 'mode' => 'false', 'data' => 'window test stub' } };
$code{'viewer.window.open'}
    = sub { return { 'mode' => 'true', 'data' => 'window test stub' } };
$code{'viewer.parent.send'}         = sub { return TRUE };
$code{'viewer.parent.push-session'} = sub { return TRUE };
$code{'base.interval.next'}         = sub { return 0.001 };
$code{'opencv.votes.read'}          = sub { return {} };
$code{'event.add_timer'}            = sub {
    return bless { 'active' => 1, %{ $_[0] } }, 'FakeTimer';
};

{

    package FakeTimer;
    sub is_active { return $_[0]{'active'} }
    sub cancel    { $_[0]{'active'} = 0 }
}

sub pump_session {
    my $id = shift;
    for my $round ( 1 .. 1000 ) {
        $code{'viewer.session.light-tick'}->( { 'id' => $id } )
            if not $data{'viewer.sessions'}{$id}{'list-done'}
            or $data{'viewer.sessions'}{$id}{'light-sort-state'};
        $code{'viewer.session.fill-tick'}->( { 'id' => $id } )
            if $data{'viewer.sessions'}{$id}{'fill'};
        return TRUE
            if $data{'viewer.sessions'}{$id}{'list-done'}
            and not $data{'viewer.sessions'}{$id}{'light-sort-state'}
            and not $data{'viewer.sessions'}{$id}{'fill'};
    }
    die "viewer session did not finish its chunks";
}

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

my $scratch = tempdir(
    'protocol-7-opencv' . '-viewer-test-XXXXXX',
    TMPDIR  => 1,
    CLEANUP => 1
);
my $record_dir = "$scratch/records";
my $image_dir  = "$scratch/images";
make_path( $record_dir, $image_dir );
$data{'opencv.record_dir'}        = $record_dir;
$data{'opencv.ring.hand_path'}    = "$scratch/ring-hand.p7";
$data{'opencv.face.cosine_limit'} = 0.363;
$code{'viewer.init_code'}->();

my $sum_a = 'A' x 77;
my $sum_b = 'B' x 77;
my $sum_c = 'C' x 77;
$code{'file.write'}->( "$image_dir/" . lc($_) . '.png', '' )
    for $sum_a, $sum_b, $sum_c;

sub write_record {
    my ( $sum, $kind, @extra ) = @_;
    $code{'file.write'}->(
        "$record_dir/$sum.$kind.p7",
        $code{'format.inline-nested.encode'}->(
            [   [ 'format',         'protocol-7 opencv detection v1' ],
                [ 'image-checksum', $sum ],
                [ 'source-path',    "$image_dir/" . lc($sum) . ".png" ],
                @extra,
            ]
        )
    );
}
write_record(
    $sum_a, 'faces',
    [ 'detection.0.rect',    '1 2 30 40' ],
    [ 'detection.0.score',   '0.91' ],
    [ 'detection.0.feature', '1 0' ],
);
write_record(
    $sum_a, 'cats',
    [ 'detection.0.rect',  '5 6 20 21' ],
    [ 'detection.0.score', '0.72' ],
);
write_record(
    $sum_a, 'nsfw',
    [ 'detection.0.rect',  '7 8 10 11' ],
    [ 'detection.0.score', '0.33' ],
    [ 'detection.0.label', 'FEET_EXPOSED' ],
);
write_record(
    $sum_a, 'metrics',
    [ 'metrics.blur',       '4.5' ],
    [ 'metrics.brightness', '120' ],
);
write_record(
    $sum_b, 'faces',
    [ 'detection.0.rect',    '3 4 30 40' ],
    [ 'detection.0.score',   '0.82' ],
    [ 'detection.0.feature', '0 1' ],
);
write_record( $sum_b, 'metrics', [ 'metrics.blur', '20' ] );
write_record( $sum_c, 'metrics', [ 'metrics.blur', '10' ] );

my $items = $code{'opencv.viewer.items'}->();
ok( $items->{'mode'} eq 'true' && $items->{'data'}->@* == 3,
    'record scan builds one item per image' );
my $item_a = $items->{'data'}[0];
ok( $item_a->{'path'} eq $image_dir . '/' . lc($sum_a) . '.png'
        && $item_a->{'image-checksum'} eq $sum_a
        && $item_a->{'metrics.blur'} == 4.5
        && $item_a->{'metrics.brightness'} == 120,
    'items retain source identity and flat metrics fields'
);
my %classes = map { $ARG->{'colour-class'} => $ARG } $item_a->{'overlay'}->@*;
ok( join( ',', sort keys %classes ) eq 'cat,face,nsfw'
        && join( ',', $classes{'face'}->{'rect'}->@* ) eq '1,2,30,40'
        && $classes{'face'}->{'score'} == 0.91
        && $classes{'face'}->{'member-key'} eq "$sum_a.0"
        && $classes{'nsfw'}->{'label'} eq 'FEET_EXPOSED',
    'face, cat and nsfw overlays have native geometry and colour classes'
);
ok( !exists $item_a->{'tags'}, 'unloaded tag modules leave tags absent' );
my $selected = $code{'opencv.viewer.items'}->( [$sum_b] );
ok( $selected->{'data'}->@* == 1
        && $selected->{'data'}[0]{'image-checksum'} eq $sum_b,
    'an explicit checksum list selects records'
);
$code{'tags.for-image'} = sub {
    return {
        'mode' => 'true',
        'data' => [ { 'id' => 'TAGTEST', 'name' => 'review' } ]
    };
};
$selected = $code{'opencv.viewer.items'}->( [$sum_a] );
ok( $selected->{'data'}[0]{'tags'}[0]{'name'} eq 'review',
    'loaded tag modules add effective tags as free fields'
);
delete $code{'tags.for-image'};

my $faces_view = $code{'opencv.cmd.view'}->( { 'args' => 'faces' } );
my ($faces_id) = $faces_view->{'data'} =~ m|^session : ([A-Z2-7]{7})$|m;
ok( $faces_view->{'mode'} eq 'size'
        && $faces_view->{'data'} =~ m|^items : 0$|m
        && $faces_view->{'data'} =~ m|^listing : active$|m
        && $faces_view->{'data'} =~ m|^window : .+$|m
        && defined $faces_id,
    'faces command returns its session before the first chunk completes'
);
pump_session($faces_id);
ok( $data{'viewer.sessions'}{$faces_id}{'item-total'} == 2
        && $data{'viewer.sessions'}{$faces_id}{'items'}->@* == 2,
    'chunked faces listing fills the first detail window'
);

my $sorted_view
    = $code{'opencv.cmd.view'}->( { 'args' => 'metrics-sort blur' } );
my ($sorted_id) = $sorted_view->{'data'} =~ m|^session : ([A-Z2-7]{7})$|m;
pump_session($sorted_id);
my @sorted_paths = map { $ARG->{'path'} }
    $data{'viewer.sessions'}{$sorted_id}{'items'}->@*;
ok( join( ',', @sorted_paths ) eq join( ',',
        $image_dir . '/' . lc($sum_a) . '.png',
        $image_dir . '/' . lc($sum_c) . '.png',
        $image_dir . '/' . lc($sum_b) . '.png' ),
    'metrics-sort uses the session numeric sort on metric fields'
);

my @tag_calls;
$code{'tags.image.set'} = sub {
    push @tag_calls, [@_];
    return { 'mode' => 'true', 'data' => 'set' };
};
$code{'tags.image.unset'} = sub {
    push @tag_calls, [@_];
    return { 'mode' => 'true', 'data' => 'unset' };
};
my $routed = $code{'viewer.session.action'}
    ->( $faces_id, 0, 'tag-set', 'review', 'allow' );
ok( $routed->{'data'} eq "opencv.viewer.action $faces_id "
        . "0 tag-set review allow",
    'session core routes the action to the opencv client'
);
my $tag_set = $code{'opencv.viewer.action'}
    ->( $faces_id, 0, 'tag-set', 'review', 'allow' );
my $tag_unset
    = $code{'opencv.viewer.action'}->( $faces_id, 0, 'tag-unset', 'review' );
ok( $tag_set->{'mode'} eq 'true'
        && $tag_unset->{'mode'} eq 'true'
        && $tag_calls[0][0] eq $sum_a
        && $tag_calls[0][1] eq 'review'
        && !$tag_calls[0][2]
        && $tag_calls[1][0] eq $sum_a,
    'tag actions call set and unset for the selected image'
);
my @created_tags;
$code{'tags.resolve'}
    = sub { return { 'mode' => 'false', 'data' => 'none' } };
$code{'tags.create'} = sub {
    push @created_tags, $_[0];
    return { 'mode' => 'true', 'data' => 'TAGBG' };
};
$code{'opencv.viewer.action'}
    ->( $faces_id, 0, 'tag-set', 'background', 'allow' );
ok( join( ',', @created_tags ) eq 'background'
        && $tag_calls[-1][1] eq 'background',
    'the built-in background tag is created on first use'
);

my $linked = $code{'opencv.viewer.action'}
    ->( $faces_id, 0, 'same-character', $sum_b );
my $hand = $code{'opencv.ring.hand-load'}->();
ok( $linked->{'mode'} eq 'true'
        && -f "$scratch/ring-hand.p7"
        && $hand->{'data'}{'must-link'}->@* == 1
        && join( ' ', $hand->{'data'}{'must-link'}[0]->@* ) eq
        "$sum_a.0 $sum_b.0",
    'same-character stores a native must-link hand entry'
);
my $ring_items = $code{'opencv.viewer.ring-items'}->();
ok( $ring_items->{'mode'} eq 'true'
        && $ring_items->{'data'}->@* == 2
        && $ring_items->{'data'}[0]{'ring-character-id'} eq
        $ring_items->{'data'}[1]{'ring-character-id'}
        && $ring_items->{'data'}[0]{'ring-member-index'} == 0
        && $ring_items->{'data'}[1]{'ring-member-index'} == 1,
    'ring items share a linked character and expose member positions'
);
my $ring_view = $code{'opencv.cmd.view'}->( { 'args' => 'ring' } );
ok( $ring_view->{'mode'} eq 'size' && $ring_view->{'data'} =~ m|^items : 2$|m,
    'ring command fills a session from ring items'
);

my $unlinked = $code{'opencv.viewer.action'}
    ->( $faces_id, 0, 'not-same-character', 1 );
$hand = $code{'opencv.ring.hand-load'}->();
ok( $unlinked->{'mode'} eq 'true'
        && $hand->{'data'}{'cannot-link'}->@* == 1
        && $hand->{'data'}{'cannot-link'}[0][1] eq "$sum_b.0",
    'not-same-character resolves another item and stores cannot-link'
);
$ring_items = $code{'opencv.viewer.ring-items'}->();
ok( $ring_items->{'data'}[0]{'ring-character-id'} ne
        $ring_items->{'data'}[1]{'ring-character-id'},
    'ring grouping reads the cannot-link hand entry'
);
my $unknown = $code{'opencv.viewer.action'}->( $faces_id, 0, 'unknown' );
ok( $unknown->{'mode'} eq 'false', 'unknown actions return false' );

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,.,,..,,..,,.,,,,..,,..,...,...,,,.,.,,,.,.,..,,...,...,.,.,,.,,,..,..,,,..,
#DELKZVYIJRS7BLFGXVTSOZ5DDH3YLQLBNZJEZA6AZYVYCOZZZ2VWP5UT2RWDCHF2BEIXZJCGVQA36
#\\\|SYYSZUJKT3XC6CJ7B6PBNDSMW7ZW3S5FY7OQLXUZVHL7UCYRJ42 \ / AMOS7 \ YOURUM ::
#\[7]PSQDQFFKXJEPRTY5KDKMUFXT2BBEPRUMLVY5DZTR5JK7YN4RCCDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
