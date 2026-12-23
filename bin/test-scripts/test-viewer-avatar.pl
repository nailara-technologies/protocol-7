#!/usr/bin/env perl
## viewer.avatar : argument forms, avatar dir path check, newest wins, ##
## ended by origin, replay after a child start, child fade and hold    ##
## [ stubs only : no gtk window, no zenka runtime ]                    ##
use v5.32;
use strict;
use warnings;
use utf8;
use English;
use Cwd qw| abs_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use constant { TRUE => 5, FALSE => 0, UNKNOWN => 2 };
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
my ( $checks, $failed ) = ( 0, 0 );

sub verify {
    my ( $label, $condition ) = @_;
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
    viewer.avatar.dir viewer.avatar.path-check viewer.avatar.parse
    viewer.avatar.push viewer.cmd.avatar viewer.parent.replay
    viewer.child.cmd.avatar-show viewer.child.cmd.avatar-hide
    viewer.avatar.fade-arm viewer.avatar.fade-tick viewer.avatar.fade-out
    viewer.avatar.hold-tick viewer.cmd.params
    |;

## stubs ##
my $now = 100;
my ( @sent, @timers, @logs );
my $child_starts = 0;
$code{'base.time.steady'}      = sub { return $now };
$code{'base.perlmod.autoload'} = sub { eval "require $ARG[0]"; return TRUE };
$code{'base.logs'}             = sub { push @logs, [@ARG];     return TRUE };
$code{'base.interval.next'}    = sub {
    my $args = shift;
    return { 'viewer-avatar-hold' => 34, 'viewer-fade' => 0.021 }
        ->{ $args->{'type'} };
};
$code{'viewer.parent.send'} = sub {
    return FALSE if not $data{'viewer'}{'child'}{'ready'};
    push @sent, [@ARG];
    return TRUE;
};
$code{'viewer.child.start'}         = sub { $child_starts++; return TRUE };
$code{'viewer.window.place'}        = sub { return { 'mode' => 'false' } };
$code{'viewer.parent.push-session'} = sub { return TRUE };

package StubTimer {
    sub new { my ( $c, %a ) = @_; return bless { %a, 'active' => 1 }, $c }
    sub is_active { return $_[0]->{'active'} }
    sub cancel    { $_[0]->{'active'} = 0 }
    sub w         { return $_[0] }
    sub data      { return $_[0]->{'data'} }
}
$code{'event.add_timer'} = sub {
    my $t = StubTimer->new( %{ $ARG[0] } );
    push @timers, $t;
    return $t;
};

## avatar dir with one good image, one outside, one symlink out ##
my $tmp = tempdir( CLEANUP => 1 );
my $dir = "$tmp/var/tts/avatars";
CORE::mkdir($_) for "$tmp/var", "$tmp/var/tts", $dir, "$tmp/other";
for my $file ( "$dir/kit-AAAA-large.png", "$tmp/other/evil.png" ) {
    CORE::open( my $fh, '>:raw', $file ) or die;
    print {$fh} "\x89PNG";
    CORE::close $fh;
}
CORE::symlink( "$tmp/other/evil.png", "$dir/link-large.png" );
$data{'system'}{'path'}{'zenka-dirs'} = { 'var_P7' => "$tmp/var" };
my $good = "$dir/kit-AAAA-large.png";

## dir ##
verify( 'dir derived from var_P7', $code{'viewer.avatar.dir'}->() eq $dir );

## parse ##
my $p = $code{'viewer.avatar.parse'};
my $r = $p->("$good kitten 7");
verify(
    'owner form path speaker seconds',
    $r->{'mode'} eq 'true'
        && $r->{'data'}{'speaker'} eq 'kitten'
        && $r->{'data'}{'duration'} == 7
);
$r = $p->("$good 4.5");
verify(
    'owner form seconds without speaker',
    $r->{'mode'} eq 'true'
        && $r->{'data'}{'duration'} == 4.5
        && not defined $r->{'data'}{'speaker'}
);
$r = $p->("started tts tts:g12-34 $good speaker=elf.one");
verify(
    'tts form started',
    $r->{'mode'} eq 'true'
        && $r->{'data'}{'origin'} eq 'tts'
        && $r->{'data'}{'speaker'} eq 'elf.one'
        && $r->{'data'}{'path'} eq $good
);
$r = $p->('ended tts tts:g12-34 /x.png');
verify( 'tts form ended',       $r->{'data'}{'state'} eq 'ended' );
verify( 'empty refused',        $p->('')->{'mode'} eq 'false' );
verify( 'two speakers refused', $p->("$good a b")->{'mode'} eq 'false' );
verify( 'zero seconds refused', $p->("$good 0")->{'mode'} eq 'false' );

## path check ##
my $c = $code{'viewer.avatar.path-check'};
verify( 'good image accepted', $c->($good)->{'mode'} eq 'true' );
verify( 'relative refused',    $c->('kit.png')->{'mode'} eq 'false' );
verify( 'dot dot refused',
    $c->("$dir/../../../other/evil.png")->{'mode'} eq 'false' );
verify( 'outside dir refused',
    $c->("$tmp/other/evil.png")->{'mode'} eq 'false' );
verify( 'symlink out refused',
    $c->("$dir/link-large.png")->{'data'} =~ m|outside| );
verify( 'non png refused', $c->("$dir/kit.jpg")->{'mode'} eq 'false' );
verify( 'missing refused', $c->("$dir/none.png")->{'mode'} eq 'false' );

## command : child not ready -> queued, child started ##
my $cmd = sub {
    local $call = { 'args' => shift };
    $code{'viewer.cmd.avatar'}->();
};
$r = $cmd->("started tts tts:g1-01 $good");
verify(
    'queued while no child',
    $r->{'mode'} eq 'true' && $r->{'data'} =~ m|queued| && $child_starts == 1
);
verify( 'hold from interval type',
    $data{'viewer'}{'avatar'}{'current'}{'hold'} == 34 );

## replay after child-ready pushes it ##
$data{'viewer'}{'child'}{'ready'} = TRUE;
$now += 4;
$code{'viewer.parent.replay'}->();
verify(
    'replay pushes the waiting avatar',
    @sent == 1
        && $sent[0][0] eq 'avatar.show'
        && $sent[0][1]{'param'}{'hold'} == 30
);

## newest wins, ended only for the shown origin ##
@sent = ();
$cmd->("$good kitten 500");
verify(
    'duration capped at max',
    $sent[-1][1]{'param'}{'hold'} == 89
        && $sent[-1][1]{'param'}{'serial'} == 2
);
$r = $cmd->('ended tts tts:g1-01 /x.png');
verify( 'ended of a replaced origin ignored',
    $r->{'data'} eq 'no avatar shown' && @sent == 1 );
$cmd->("started notify notify:g2-02 $good");
$r = $cmd->('ended notify notify:g2-02 /x.png');
verify( 'ended of the shown origin hides',
    $sent[-1][0] eq 'avatar.hide' && $sent[-1][1]{'param'}{'serial'} == 3 );
$r = $cmd->("$dir/link-large.png");
verify( 'command refuses traversal', $r->{'mode'} eq 'false' );

## child side : fade, hold, newest serial ##
$data{'viewer'}{'avatar'}{'window'} = {
    'serial'     => 5,
    'phase'      => 'shown',
    'alpha'      => 1,
    'canvas'     => bless( {}, 'StubCanvas' ),
    'gtk-window' => bless( {}, 'StubCanvas' ),
};
{
    no strict 'refs';
    *{'StubCanvas::queue_draw'} = sub { };
    *{'StubCanvas::hide'}       = sub { $_[0]{'hidden'} = 1 };
}
my $hide = sub {
    local $call = { 'param' => { 'serial' => shift } };
    $code{'viewer.child.cmd.avatar-hide'}->();
};
verify( 'older hide ignored', $hide->(4)->{'data'} =~ m|replaced| );
verify( 'shown hide fades',   $hide->(5)->{'data'} =~ m|fading| );
my $w = $data{'viewer'}{'avatar'}{'window'};
$now += 0.4;
$code{'viewer.avatar.fade-tick'}->();
verify( 'alpha falls during fade out',
    $w->{'alpha'} < 1 && $w->{'alpha'} > 0 );
$now += 1;
$code{'viewer.avatar.fade-tick'}->();
verify(
    'fade out ends hidden',
    $w->{'phase'} eq 'hidden'
        && $w->{'alpha'} == 0
        && $w->{'gtk-window'}{'hidden'}
);

$w->{'phase'} = 'shown';
my $hold = StubTimer->new( 'data' => { 'serial' => 5 } );
$code{'viewer.avatar.hold-tick'}->($hold);
verify( 'hold end starts fade out', $w->{'phase'} eq 'out' );
$w->{'phase'} = 'shown';
$code{'viewer.avatar.hold-tick'}
    ->( StubTimer->new( 'data' => { 'serial' => 3 } ) );
verify( 'stale hold ignored', $w->{'phase'} eq 'shown' );

local $call = { 'param' => { 'serial' => 1, 'path' => $good, 'hold' => 5 } };
$data{'viewer'}{'window'}{'ready'} = TRUE;
verify( 'older show ignored',
    $code{'viewer.child.cmd.avatar-show'}->()->{'data'} =~ m|older| );

say "\n$checks checks, $failed failed";
exit( $failed ? 1 : 0 );

#,,,,,,,.,.,.,,..,,.,,,..,.,,,..,,..,,...,,.,,..,,...,...,.,,,,,,,.,.,.,.,,..,
#ZH26YBYLKS3JJYF4VTXFYRF4HHDHTPM6LG2RQMN65NPQY4ZDAQ63IX3DHQX7WPVW6ZORU2BE4Y46I
#\\\|T2WWDVVPKPSUH64O3G5F276MKX4RN2DOQLPECFCPL7X42DLX26O \ / AMOS7 \ YOURUM ::
#\[7]MZDZWKGXW2MO54YEVSSPU7P2BTHBE7MDYD7XV7H7QKFDBNWGNKBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
