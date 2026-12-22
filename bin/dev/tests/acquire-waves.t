#!/usr/bin/env perl

## current work preempts persistent waves walking backwards by publication ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use FindBin               qw| $RealBin |;
use Storable              qw| dclone |;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our %data;
our %code;

sub load_module {
    my $name = shift;
    my $path = catfile( $root, 'src', $name );
    open my $fh, qw| < |, $path or die "$path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    my $cref = eval "sub {\n" . p7_syntax__translate($src) . "\n}";
    die "$name : $EVAL_ERROR" if $EVAL_ERROR or ref $cref ne qw| CODE |;
    $code{$name} = $cref;
}

$code{'base.cfg_bool'} = sub { return $_[0] ? TRUE : FALSE };
$code{'base.time'}     = sub { return 1000 };
my $saves = 0;
$code{'acquire.records.save'}  = sub { $saves++; return TRUE };
$code{'acquire.backfill.next'} = sub { return TRUE };
$code{'acquire.embed.next'}    = sub { return TRUE };
my @started;
$code{'acquire.transcript.site.start'} = sub {
    push @started, $_[0];
    return TRUE;
};

load_module($_) for qw|
    acquire.backfill.pick acquire.backfill.idle acquire.transcript.pump
    acquire.record.decode |;

$data{'acquire'}{'cfg'}{'backfill_wave_size'} = 2;
$data{'acquire'}{'transcript'}{'jobs'}        = {};
$data{'acquire'}{'transcript'}{'order'}       = [];
$data{'acquire'}{'channels'}{'c'}             = {
    'address'  => 'c',
    'label'    => 'chan',
    'backfill' => [
        map { { 'id' => "e$_", 'published' => $_, 'state' => 'pending' } }
            qw| 500 400 300 200 100 |
    ]
};

sub take_id {
    my $pick = $code{'acquire.backfill.pick'}->(TRUE);
    return undef if not defined $pick;
    my $id = $pick->{'entry'}{'id'};
    delete $data{'acquire'}{'transcript'}{'jobs'}{$id};
    return $id;
}

is( take_id(), 'e500', 'newest backlog entry starts the first wave' );
my $saved = dclone( $data{'acquire'}{'backfill'}{'wave_state'} );
$data{'acquire'}{'transcript'}{'jobs'}{'current'} = {
    'entry' => { 'id' => 'current' },
    'state' => 'queued'
};
$data{'acquire'}{'transcript'}{'order'} = ['current'];
ok( !$code{'acquire.backfill.idle'}->(),
    'current work makes backfill idle false'
);
$code{'acquire.transcript.pump'}->();
is_deeply( \@started, ['current'],
    'current entry preempts the remaining wave' );
is_deeply( $data{'acquire'}{'backfill'}{'wave_state'},
    $saved, 'preemption leaves the wave untouched' );
$data{'acquire'}{'transcript'}{'order'} = [];
delete $data{'acquire'}{'transcript'}{'active'};
delete $data{'acquire'}{'transcript'}{'jobs'}{'current'};

$data{'acquire'}{'backfill'}{'wave_state'} = { 'ids' => [] };
$data{'acquire'}{'backfill'}{'wave_state'} = dclone($saved);
is( take_id(), 'e400', 'saved wave resumes with its remaining entry' );
is( take_id(), 'e300', 'next wave starts one slice older' );
is( take_id(), 'e200', 'second wave retains newest-first order' );
is( take_id(), 'e100', 'oldest slice follows' );
ok( $saves >= 5, 'each taken wave entry persists its state' );

my $pairs = [
    [ 'ids',              "c e300\nc e200" ],
    [ 'cursor-published', 200 ],
    [ 'cursor-address',   'c' ],
    [ 'cursor-id',        'e200' ]
];
$code{'format.inline-nested.decode'} = sub {
    return { 'inline_path' => 'acquire.backfill-wave', 'pairs' => $pairs };
};
my $decoded = $code{'acquire.record.decode'}->('record');
is_deeply(
    $decoded->{'backfill_wave'}{'ids'},
    [ 'c e300', 'c e200' ],
    'native record restores wave membership'
);
is( $decoded->{'backfill_wave'}{'cursor_published'},
    200, 'native record restores the older-wave cursor' );

done_testing();

#,,.,,...,..,,,,.,.,.,.,.,,..,,,,,,..,,,.,,,.,..,,...,...,,..,,,,,,,.,.,,,,,,,
#3BEO4L7W55O3IF2CRNA625GTGAMGABVG6IFAWIIWMRZE5A2BXD7CMYLABBDZBSHAP7S466S7YEQFM
#\\\|VD7BQYG4LDV6TIH73IUJLJ56BFU7LJJJ7AZODGHJUA5KKLCLZHB \ / AMOS7 \ YOURUM ::
#\[7]UMOEBZ4V7QNXY3KQXZ5UCPMIGX2R3RRO7TFUGHRVAV6KHMATCCBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
