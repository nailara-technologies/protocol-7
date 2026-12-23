#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;
use open qw| :encoding(UTF-8) |;
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;

## login-screen display control : fluorescent blend stays dark and never  ##
## grey, slider normalization matches settings.keys, handover only after  ##
## authentication, values only on the wire, the auth path never sees the  ##
## control. gtk widgets, css and timers are stubs : the live look needs a ##
## running greeter [ see the report ]                                     ##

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
no warnings qw| once |;
*main::encode_b32r = \&AMOS7::B32::encode_b32r;

our %data;
our %code;
our %keys;
our $call;
our $ARG;
our @ARG;

my $checks = 0;
my $failed = 0;

sub ok {
    my ( $cond, $label ) = @ARG;
    $checks++;
    $failed++ if not $cond;
    say $cond ? "ok   : $label" : "FAIL : $label";
    return $cond;
}

sub load_module {
    my ($name) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open( my $fh, '<', $path ) or die "cannot read $path";
    local $RS = undef;
    my $src = <$fh>;
    close $fh;
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;
    $code{$name}
        = eval "sub {\n#line 1 $name\n" . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
    return;
}

load_module($ARG) for qw|
    login-screen.display_colors login-screen.display_changed
    login-screen.display_handover settings.keys settings.requester
    |;
ok( TRUE, 'display modules compile' );

##  stubs  ##
require AMOS7::Desktop::Color;
my ( @sent, $applied, @timers );
$code{'base.perlmod.autoload'} = sub {TRUE};
$code{'base.logs'}             = sub {TRUE};
$code{'base.interval.next'}
    = sub { ref $_[0]{'state'} eq 'HASH' ? 0.7 : undef };
$code{'login-screen.display_apply'} = sub { $applied++;        TRUE };
$code{'protocol-7.route-send'}      = sub { push @sent, $_[0]; TRUE };
{
    no warnings qw| redefine once |;
    *Glib::Timeout::add = sub { push @timers, $_[2]; return 13 };
}

##  colors  ##
my %base = (
    'background' => '#000013',
    'panel'      => '#000042',
    'entry'      => '#000042',
    'text'       => '#0055cc',
    'muted'      => '#003a8c',
    'accent'     => '#0055cc',
    'error'      => '#4427ac',
);
my $off = $code{'login-screen.display_colors'}->( \%base, 0, 0 );
ok( $off && $off->{'background'} eq '#000013', 's = 0 keeps the dark base' );
foreach my $s ( 0.5, 1 ) {
    foreach my $hue ( -180, 0, 97 ) {
        my $c = $code{'login-screen.display_colors'}->( \%base, $s, $hue )
            // {};
        my $bg = AMOS7::Desktop::Color::oklch( substr $c->{'background'}
                // '#ffffff', 1 );
        ok( $bg && $bg->[0] < 0.3, "s $s hue $hue : background stays dark" );
        my $grey = grep {
            my $l = AMOS7::Desktop::Color::oklch( substr $c->{$ARG}, 1 );
            not $l or $l->[1] < 0.02
        } keys %base;
        ok( !$grey && keys %$c == keys %base,
            "s $s hue $hue : no role turns grey"
        );
    }
}
my $full = $code{'login-screen.display_colors'}->( \%base, 1, 0 );
ok( $full->{'text'} ne '#0055cc',
    's = 1 moves text to the fluorescent palette' );
ok( !defined $code{'login-screen.display_colors'}->( \%base, 'x', 0 ),
    'refuses a non-numeric s' );

##  normalization parity with settings.keys  ##
foreach my $case (
    [ 'display.s',     0.4567 ],
    [ 'display.hue',   -33.6 ],
    [ 'display.scale', 1.234 ]
) {
    my ( $k, $v ) = @$case;
    $code{'login-screen.display_changed'}->( $k, $v );
    ok( $data{'login-screen'}{'display'}{'values'}{$k}
            == $code{'settings.keys'}->( $k, $v ),
        "$k $v normalized as settings.keys"
    );
}
$code{'login-screen.display_changed'}->( 'display.scale', 9 );
ok( $data{'login-screen'}{'display'}{'values'}{'display.scale'} == 3,
    'out of range clamps to the key range' );
ok( !$code{'login-screen.display_changed'}->( 'auth.user', 1 ),
    'unknown key refused' );
ok( !$code{'login-screen.display_changed'}->( 'display.s', '1;rm' ),
    'text value refused' );
ok( @timers == 1,  'a drag coalesces into one handover timer' );
ok( $applied >= 3, 'each change applies live' );

##  handover gating  ##
$data{'login-screen'}{'state'}        = 'greeter';
$data{'login-screen'}{'session_user'} = undef;
$timers[0]->();
ok( !@sent,
    'before authentication nothing is sent [ pre-login value kept ]' );
ok( keys %{ $data{'login-screen'}{'display'}{'dirty'} } == 3,
    'dirty values kept' );
$data{'login-screen'}{'state'}        = 'session';
$data{'login-screen'}{'session_user'} = 'alice';
ok( $code{'login-screen.display_handover'}->(),
    'handover after authentication' );
my $args = $sent[0]{'call_args'}{'args'} // '';
ok( $sent[0]{'command'} eq 'settings.set', 'sent as settings.set' );
ok( $args eq 'user=alice display.hue -34 display.s 0.46 display.scale 3',
    "values only on the wire [ $args ]" );
ok( !$code{'login-screen.display_handover'}->() && @sent == 1,
    'nothing twice, untouched keys never overwrite the record'
);

##  the settings zenka accepts it from login-screen  ##
$data{'settings'}{'cfg'}{'trusted_callers'} = 'protocol-7-menu login-screen';
$code{'base.session.user'} = sub {'cube'};
my ( $u, $rest )
    = $code{'settings.requester'}
    ->( { 'session_id' => 1, 'args' => "login-screen kind:zenka $args" } );
ok( ( $u // '' ) eq 'alice' && $rest =~ m{\Adisplay\.hue},
    'settings.requester owner = alice' );

for my $k (qw| display.hue display.s display.scale |) {
    my ($v) = $args =~ m{\Q$k\E (\S+)};
    ok( defined $code{'settings.keys'}->( $k, $v ),
        "settings.keys accepts $k $v" );
}

##  auth path isolation  ##
for my $f (qw| login-screen.authenticate login-screen.start_auth_helper |) {
    open( my $fh, '<', "$main::root_path/src/$f" ) or die;
    local $RS = undef;
    ok( <$fh> !~ m{display}, "$f never reads the display control" );
}

say sprintf '%s : %d checks, %d failed', $failed ? 'FAIL' : 'ok',
    $checks, $failed;
exit( $failed ? 1 : 0 );

#,,.,,...,.,,,,..,.,,,,,.,,.,,.,,,.,.,,..,.,.,..,,...,...,.,,,...,,.,,.,,,...,
#BT2TY2HNHJI57YRIBRAIVARLMQRF5FPZ4WV2T7XVFLV4GH7ZG4PJ7YQNCWJDY4KLX4UCOSZGCFC5A
#\\\|MZDDXFQX5YLWPNEYE2Y3I3CQO5IY7S3RTCIH77HNODBKGR7UFVV \ / AMOS7 \ YOURUM ::
#\[7]BC2MBCQL7DV7YXQTLDXOCVEJQDCIBGDFJPYIH5A6PDAYPSDDEQBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
