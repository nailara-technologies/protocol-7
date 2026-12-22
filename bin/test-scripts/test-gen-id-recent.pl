#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;

## base.gen_id recent exclusion : an id issued within the window is never
## issued again for the same hash, even after it was freed ; pruned after it

use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up = File::Spec->updir;
    $main::root_path = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    unshift @INC,
        File::Spec->catdir( $main::root_path, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use AMOS7::Assert::Truth      ();

our ( %data, %code, $ARG, @ARG );
my ( $checks, $failed ) = ( 0, 0 );

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $checks++;
    $failed++ if not $cond;
    say $cond ? "ok   : $label" : "FAIL : $label";
}

my $path = File::Spec->catfile( $main::root_path, qw| src base.gen_id | );
open( my $fh, '<:encoding(UTF-8)', $path ) or die "cannot read $path";
my $src = do { local $RS = undef; <$fh> };
$src =~ s|\n#[,.]{70,}.*\z|\n|s;
$code{'base.gen_id'} = eval 'sub { ' . p7_syntax__translate($src) . "\n }"
    or die "compile : $EVAL_ERROR";

## scripted prng : each id is drawn from a queue [ first digit, rest ] ##
my @queue;
{

    package FakePrng;
    sub string_from { my ( $self, $set, $len ) = @_; return shift @queue }
}
$data{'base'}{'prng'}{'fortuna'} = bless {}, 'FakePrng';

my $now = 1_000_000;
$code{'base.ntime'} = sub {$now};
my @warns;
local $SIG{__WARN__} = sub { push @warns, $_[0] };

my %list;
my $draw = sub {    ## queue ids as [ head, tail ] pairs ##
    @queue = map { ( substr( $ARG, 0, 1 ), substr( $ARG, 1 ) ) } @ARG;
    return $code{'base.gen_id'}->( \%list, 99, undef, 0, 13 );
};

my $a = $draw->('1234567');
ok( defined $a && $a eq '1234567', 'first id issued' );
$list{$a} = 1;
delete $list{$a};    ## session closed : id freed ##

my $b = $draw->( '1234567', '7654321' );
ok( defined $b && $b eq '7654321', 'freed id skipped within the window' );

$now += 14 * 60 * 4200;    ## past 13 minutes ##
my $c = $draw->('1234567');
ok( defined $c && $c eq '1234567', 'id issuable again after the window' );

my %other;
@queue = ( '1', '234567' );
my $d = $code{'base.gen_id'}->( \%other, 99, undef, 0, 13 );
ok( defined $d && $d eq '1234567', 'other hash has its own recent set' );

my %plain;
@queue = ( '7', '654321', '7', '654321' );
my $e1 = $code{'base.gen_id'}->( \%plain, 99, undef, 0 );
my $e2 = $code{'base.gen_id'}->( \%plain, 99, undef, 0 );
ok( $e1 eq $e2, 'no window given : behaviour unchanged' );

ok( !defined $code{'base.gen_id'}->( \%plain, 99, undef, 0, 'x' ),
    'bad window refused' );

## flood : many recent ids -> one loud warning, then quiet for a minute ##
my %flood;
for my $n ( 1 .. 30 ) {
    @queue = ( '1', sprintf( '%06d', $n ) );
    $code{'base.gen_id'}->( \%flood, 99, undef, 0, 13 );
}
my @fw = grep {m|possible flood|} @warns;
ok( @fw == 1, 'crowded recent set warns loudly once' );
@warns = ();
$now += 61 * 4200;
@queue = ( '1', '999999' );
$code{'base.gen_id'}->( \%flood, 99, undef, 0, 13 );
ok( ( grep {m|possible flood|} @warns ) == 1, 'warns again after a minute' );

say "\n:: $checks checks, $failed failed";
exit( $failed ? 1 : 0 );

#,,,,,,.,,..,,,,,,..,,,.,,..,,,.,,,,,,.,,,..,,..,,...,...,,,.,.,.,..,,..,,...,
#AZEED3MWW4XCGQRODENFWEV6BSS6NYNPTWJG7GHNZ5UO5DNCR4KMKJNSGTKWU6D6YDV4TVVOWFAKM
#\\\|JN7GGSUCDFKMTBCMEFII3IOQIDIQDXGQAWVX2R2OIWJNCFEWNY7 \ / AMOS7 \ YOURUM ::
#\[7]ZLRDGBUO3ANBBQ4GHZDZVQVNWSRUW4LXNZ4WECO3CKNOCIYIIQAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
