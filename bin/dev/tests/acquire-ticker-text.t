#!/usr/bin/env perl

## useful plain ticker lines, asynchronous inference fallback and cache ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use FindBin               qw| $RealBin |;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use Encode                    ();

our %data;
our %code;

sub encode_b32r { return 'ENCODED' }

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

my $now = 100000;
$code{'base.time'}     = sub { return $now };
$code{'base.n2u_time'} = sub { return $_[0] };
my @sent;
$code{'protocol-7.route-send'} = sub { push @sent, $_[0]; return TRUE };
$code{'base.reply.mode_text'}  = sub {
    return ( $_[0]->{'mode'}, $_[0]->{'data'} // '' );
};
my $updates = 0;
$code{'acquire.ticker.update'} = sub { $updates++; return TRUE };

load_module($_)
    for
    qw| acquire.ticker.text acquire.ticker.infer acquire.ticker.infer_reply |;

my $channel = { 'label' => 'a rather long channel name', 'address' => 'c' };
my $entry   = {
    'id'        => 'one',
    'title'     => "BREAKING: An actual story [SPONSOR] #news #video\n",
    'length'    => 3723,
    'published' => 96400
};
is( $code{'acquire.ticker.text'}->( $channel, $entry ),
    'a rather long : An actual story : 1:02:03 : 1h',
    'noise cleaned and duration and age included'
);
is( $code{'acquire.ticker.text'}
        ->( { 'label' => 'chan' }, { 'title' => 'two', 'id' => 'two' } ),
    'chan : two',
    'missing metadata leaves the compact fallback'
);
is( $code{'acquire.ticker.text'}->(
        { 'label' => 'chan' },
        {   'title' => 'NASA: NEW IMAGES',
            'id'    => 'caps'
        }
    ),
    'chan : Nasa: new images',
    'all-capital title noise is normalized'
);

$code{'acquire.ticker.infer'}->( $channel, $entry );
is( scalar @sent, 0, 'inference is off by default' );
$data{'acquire'}{'cfg'}{'ticker'}{'infer'} = 'on';
ok( $code{'acquire.ticker.infer'}->( $channel, $entry ), 'request queued' );
$code{'acquire.ticker.infer'}->( $channel, $entry );
is( scalar @sent, 1, 'one request per uncached entry' );
is( $sent[0]{'reply'}{'handler'},
    'acquire.ticker.infer_reply', 'inference is asynchronous' );
is( $code{'acquire.ticker.text'}->( $channel, $entry ),
    'a rather long : An actual story : 1:02:03 : 1h',
    'plain line remains while inference waits'
);
$code{'acquire.ticker.infer_reply'}->(
    { 'mode' => 'false', 'params' => { 'id' => 'one' }, 'data' => 'offline' }
);
ok( !exists $data{'acquire'}{'ticker'}{'gists'}{'one'},
    'failed inference leaves no gist' );
$code{'acquire.ticker.infer'}->( $channel, $entry );
$code{'acquire.ticker.infer_reply'}->(
    {   'mode'   => 'true',
        'params' => { 'id' => 'one' },
        'data'   => "A useful gist\n"
    }
);
is( $code{'acquire.ticker.text'}->( $channel, $entry ),
    'a rather long : A useful gist : 1:02:03 : 1h',
    'cached gist replaces only the title'
);
my $requests = scalar @sent;
$code{'acquire.ticker.infer'}->( $channel, $entry );
is( scalar @sent, $requests, 'cached entry never asks again' );
is( $updates,     1,         'successful reply refreshes the ticker' );

done_testing();

#,,,,,,,.,,..,.,,,,.,,,,.,,,.,..,,.,.,,.,,.,,,..,,...,.,.,...,.,,,...,.,.,...,
#RPUXYAWGUD7Y4AWQYM6MPUPL2ANMS4ZKF76SORNHFM3PC4HIHGO2BDTELGJAO5FP2OJR6W7GQ5LTY
#\\\|ROJ5SITAL7XHNO2N5WRFGXPLCJCE5VAAJQMHHDJ2OBQUJEA3VVL \ / AMOS7 \ YOURUM ::
#\[7]5D2PSZ6HVKE42IXT5IT3OASYYNTUCPPBOUFNRIR4KKSGVKSAUMBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
