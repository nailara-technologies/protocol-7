#!/usr/bin/env perl
## a reused viewer session switched between a directory listing and an ##
## explicit item group keeps no state of the earlier open              ##
use v5.32;
use strict;
use warnings;
use utf8;
use English;
use Cwd qw| abs_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use constant { TRUE => 5, FALSE => 0 };
$OUTPUT_AUTOFLUSH = TRUE;

BEGIN {
    my $up   = File::Spec->updir;
    my $root = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    $main::root_path = $root;
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our %data;
our %code;
our $call;
my $checks = 0;
my $failed = 0;

sub verify {
    my ( $label, $condition ) = @ARG;
    $checks++;
    if ($condition) { say "ok   : $label"; return TRUE }
    $failed++;
    say "FAIL : $label";
    return FALSE;
}

sub compile_module {
    my ($name) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    CORE::open( my $fh, '<:raw', $path ) or die "cannot read $name";
    my $source = join '', <$fh>;
    CORE::close $fh;
    my $compiled = eval 'sub { ' . p7_syntax__translate($source) . ' }';
    die "$name compile : $EVAL_ERROR" if not $compiled;
    return $code{$name} = $compiled;
}

compile_module($ARG) for qw|
    viewer.session.light-reset viewer.session.light-start
    viewer.session.set-items viewer.parent.session-state
    viewer.session.item-at
    |;

## stubs : timers, pushes, routes [ the event loop is not under test ] ##
package FakeTimer {
    sub new       { return bless { 'active' => 5 }, shift }
    sub is_active { return $_[0]->{'active'} }
    sub cancel    { $_[0]->{'active'} = 0 }
}
my @pushed;
$code{'base.ntime'}               = sub { return 1 };
$code{'viewer.session.arm-timer'} = sub {
    my ( $id, $kind ) = @ARG;
    $data{'viewer'}{'sessions'}{$id}{"$kind-timer"} = FakeTimer->new;
    return TRUE;
};
$code{'viewer.parent.push-session'}  = sub { push @pushed, shift; TRUE };
$code{'viewer.open.scan'}            = sub { { 'mode' => 'true' } };
$code{'viewer.open.detail'}          = sub { { 'mode' => 'true' } };
$code{'viewer.session.detail-cache'} = sub {undef};
$data{'viewer'}{'child'}{'active'}   = FALSE;

my $id          = 'TESTID';
my $dir         = tempdir( CLEANUP => 1 );
my $new_session = sub {
    $data{'viewer'}{'sessions'}{$id} = {
        'id'            => $id,
        'items'         => [],
        'item-total'    => 0,
        'window-start'  => 0,
        'current-index' => 0,
    };
};
my $directory_open = sub {
    opendir( my $handle, $dir ) or die "opendir : $OS_ERROR";
    my $started = $code{'viewer.session.light-start'}->(
        $id,
        {   'scan-route'   => 'viewer.open.scan',
            'detail-route' => 'viewer.open.detail',
            'sort-field'   => 'path',
            'scan-state'   => { 'directory' => "$dir/", 'handle' => $handle },
        }
    );
    my $session = $data{'viewer'}{'sessions'}{$id};
    $session->{'natural-sort'}    = TRUE;
    $session->{'image-rotations'} = { "$dir/x.png" => 90 };
    $session->{'light-items'}
        = [ map { { 'path' => "$dir/$_.png", 'image-checksum' => $_ } }
            1 .. 55 ];
    $session->{'item-total'}   = 55;
    $session->{'window-start'} = 21;
    $session->{'list-done'}    = TRUE;
    $session->{'fill-timer'}   = FakeTimer->new;
    return $started;
};
my @group      = map { { 'path' => "$dir/g$_.png" } } 1 .. 3;
my @light_keys = qw|
    windowed light-items light-map light-scan-state detail-route
    detail-cache fill-generation list-done natural-sort image-rotations
    |;

## directory first, then a 3-file group into the same session ##
$new_session->();
verify( 'directory open starts', $directory_open->()->{'mode'} eq 'true' );
my $session = $data{'viewer'}{'sessions'}{$id};
my @timers  = @{$session}{qw| light-timer fill-timer |};
my $handle  = $session->{'light-scan-state'}->{'handle'};
verify( 'light-reset reports true',
    $code{'viewer.session.light-reset'}->($id) == TRUE );
verify(
    'light and fill timers cancelled',
    not grep { $ARG->is_active } @timers
);
verify(
    'old scan handle closed',
    do { no warnings; not defined telldir $handle }
);
my $set = $code{'viewer.session.set-items'}->( $id, [@group] );
verify( 'set-items true', $set->{'mode'} eq 'true' );
verify(
    'items are the 3 files',
    join( ' ', map { $ARG->{'path'} } @{ $session->{'items'} } ) eq
        join( ' ', map { $ARG->{'path'} } @group )
);
verify( "no '$ARG' left", not exists $session->{$ARG} ) for @light_keys;
verify( 'item-total and window-start zero',
    ( $session->{'item-total'} == 0 and $session->{'window-start'} == 0 ) );
my $state = $code{'viewer.parent.session-state'}->($id);
verify(
    'replay state has no absolute index',
    (   not exists $state->{'absolute-index'}
            and $state->{'current-index'} == 0
    )
);
verify(
    'item-at 2 is the third file',
    $code{'viewer.session.item-at'}->( $id, 2 )->{'path'} eq
        $group[2]->{'path'}
);
verify( 'group pushed to the child', grep { $ARG eq $id } @pushed );

## the reverse : a group first, then a directory into the same session ##
$new_session->();
$code{'viewer.session.set-items'}->( $id, [@group] );
$session = $data{'viewer'}{'sessions'}{$id};
$session->{'image-rotations'} = { $group[0]->{'path'} => 180 };
$code{'viewer.session.light-reset'}->($id);
verify( 'group items dropped',     not @{ $session->{'items'} } );
verify( 'group rotations dropped', not exists $session->{'image-rotations'} );
$directory_open->();
verify( 'directory session windowed', $session->{'windowed'} );
verify( 'directory items come from the light list',
    $code{'viewer.session.item-at'}->( $id, 54 )->{'path'} eq "$dir/55.png" );

## an unknown id is harmless ##
verify( 'unknown id gives false',
    $code{'viewer.session.light-reset'}->('NONE') == FALSE );

say "$checks checks, $failed failed";
exit( $failed ? 1 : 0 );

#,,,,,.,,,,..,...,..,,,,,,,,.,..,,...,..,,,.,,..,,...,..,,.,.,,..,,.,,.,.,,,,,
#I4FTEJJ4XOGAEN2LACMG2EHTGYYTKNXBBXY4IJZ33TMBHYQJBK3QDFJX4Q3LOG42JV2IMWJGZM44Y
#\\\|3EZZT5UNXAHK4MESHTQTDCM5UFX73NWC74HCAFDTAIMNHSGMVOR \ / AMOS7 \ YOURUM ::
#\[7]2G6ZEAUKCGNW5GHGQSW5E5AUSMCIEU4HRENT2S72PIOIOODZGQAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
