#!/usr/bin/perl
## [:< ##
## standalone opencv character ring tests [ scratch records, no zenka ] ##

use v5.32;
use strict;
use warnings;
use English    qw| -no_match_vars |;
use open       qw| :encoding(UTF-8) |;
use Cwd        qw| abs_path |;
use File::Path qw| make_path |;
use File::Temp qw| tempdir |;
use FindBin    qw| $Bin |;

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
unshift @INC, "$root/data/lib-path/pm";
require AMOS7::CHKSUM;

my ( %code, %data );

$code{'file.read'} = sub {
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
    my $cref = eval "sub {\n$src\n}";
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
    opencv.ring.layout
    opencv.cmd.ring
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

my $scratch = tempdir(
    'protocol-7-opencv' . '-ring-test-XXXXXX',
    TMPDIR  => 1,
    CLEANUP => 1
);
my $record_dir = "$scratch/records";
make_path($record_dir);
$data{'opencv.record_dir'}        = $record_dir;
$data{'opencv.ring.hand_path'}    = "$scratch/ring-hand.p7";
$data{'opencv.face.cosine_limit'} = 0.363;

my $sum_a = 'A' x 77;
my $sum_b = 'B' x 77;
$code{'file.write'}->(
    "$record_dir/$sum_a.faces.p7",
    $code{'format.inline-nested.encode'}->(
        [   [ 'format',              'protocol-7 opencv detection v1' ],
            [ 'image-checksum',      $sum_a ],
            [ 'source-path',         '/images/a.png' ],
            [ 'detection.0.rect',    '1 2 30 40' ],
            [ 'detection.0.feature', '1 0' ],
            [ 'detection.1.rect',    '5 6 30 40' ],
            [ 'detection.1.feature', '0.99 0.01' ],
            [ 'detection.2.rect',    '7 8 30 40' ],
            [ 'detection.2.feature', '1 0.001' ],
            [ 'detection.3.rect',    '9 10 30 40' ],
            [ 'detection.3.feature', '0 0' ],
        ]
    )
);
$code{'file.write'}->(
    "$record_dir/$sum_b.faces.p7",
    $code{'format.inline-nested.encode'}->(
        [   [ 'format',              'protocol-7 opencv detection v1' ],
            [ 'image-checksum',      $sum_b ],
            [ 'source-path',         '/images/b.png' ],
            [ 'detection.0.rect',    '3 4 30 40' ],
            [ 'detection.0.feature', '0 1' ],
            [ 'detection.1.rect',    '11 12 30 40' ],
            [ 'detection.1.feature', '0.01 0.99' ],
        ]
    )
);

my $loaded = $code{'opencv.ring.load'}->();
ok( $loaded->{'mode'} eq 'true' && $loaded->{'data'}->@* == 6,
    'load reads every face feature from both records'
);
my $first = $loaded->{'data'}[0];
ok( $first->{'image-checksum'} eq $sum_a
        && $first->{'source-path'} eq '/images/a.png'
        && $first->{'index'} == 0
        && join( ',', $first->{'rect'}->@* ) eq '1,2,30,40'
        && join( ',', $first->{'feature'}->@* ) eq '1,0',
    'loaded entries retain identity, geometry and features'
);

my $grouped = $code{'opencv.ring.group'}->( $loaded->{'data'}, {} );
my @counts  = sort { $a <=> $b }
    map { scalar $ARG->{'members'}->@* } $grouped->{'data'}->@*;
ok( $grouped->{'mode'} eq 'true'
        && $grouped->{'data'}->@* == 2
        && join( ',', @counts ) eq '2,3',
    'cosine components form two clear characters and ignore zero norm'
);

my $first_id = $grouped->{'data'}[0]{'id'};
my $identity = join "\n",
    map { $ARG->{'key'} } $grouped->{'data'}[0]{'members'}->@*;
ok( $first_id eq $code{'chk-sum.amos'}->( \$identity ),
    'character id hashes sorted member keys'
);
my $reordered
    = $code{'opencv.ring.group'}->( [ reverse $loaded->{'data'}->@* ], {} );
ok( join( ',', map { $ARG->{'id'} } $reordered->{'data'}->@* ) eq
        join( ',', map { $ARG->{'id'} } $grouped->{'data'}->@* ),
    'grouping and ids are independent of input order'
);

my $merged = $code{'opencv.ring.group'}
    ->( $loaded->{'data'}, { 'merge' => [ [ "$sum_a.0", "$sum_b.0" ] ] }, );
ok( $merged->{'data'}->@* == 1 && $merged->{'data'}[0]{'members'}->@* == 5,
    'must-link joins otherwise separate characters' );

my $split = $code{'opencv.ring.group'}->(
    $loaded->{'data'},
    {   'merge' => [ [ "$sum_a.0", "$sum_a.1" ] ],
        'split' => [ [ "$sum_a.0", "$sum_a.1" ] ],
    },
);
my $split_ok = $split->{'data'}->@* == 3;
foreach my $character ( $split->{'data'}->@* ) {
    my %keys = map { $ARG->{'key'} => 1 } $character->{'members'}->@*;
    $split_ok = 0 if $keys{"$sum_a.0"} && $keys{"$sum_a.1"};
}
ok( $split_ok, 'cannot-link wins over must-link and transitive similarity' );

my $empty = $code{'opencv.ring.group'}->( [], {} );
ok( $empty->{'mode'} eq 'true' && $empty->{'data'}->@* == 0,
    'empty input produces no characters' );

my $layout       = $code{'opencv.ring.layout'}->( $grouped->{'data'} );
my $layout_again = $code{'opencv.ring.layout'}->( $grouped->{'data'} );

sub coordinates {
    my $reply = shift;
    return join '|', map {
        join ':', $ARG->{'id'}, $ARG->{'x'}, $ARG->{'y'},
            map { join( ',', $ARG->{'key'}, $ARG->{'x'}, $ARG->{'y'} ) }
            $ARG->{'members'}->@*
    } $reply->{'data'}->@*;
}
my $in_bounds = 1;
foreach my $character ( $layout->{'data'}->@* ) {
    $in_bounds = 0
        if grep { $ARG < 0 || $ARG > 1 } $character->{'x'}, $character->{'y'};
    foreach my $member ( $character->{'members'}->@* ) {
        $in_bounds = 0
            if grep { $ARG < 0 || $ARG > 1 } $member->{'x'}, $member->{'y'};
    }
}
ok( $layout->{'mode'} eq 'true' && $in_bounds,
    'layout coordinates are normalized'
);
ok( coordinates($layout) eq coordinates($layout_again),
    'layout is deterministic' );

my $command = $code{'opencv.cmd.ring'}->( { 'args' => '' } );
ok( $command->{'mode'} eq 'size'
        && $command->{'data'} =~ m|^faces : 6\ncharacters : 2\n|
        && $command->{'data'} =~ m|character \w+ : members 3 : centre|,
    'command returns the text ring summary'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,.,,.,.,.,,,,,,,,,.,.,,,,.,,,,,,.,.,.,,,...,..,,...,...,...,,.,,,..,,,,,.,.,
#BJDSITQBRXO7243SDEB3ZVWQIHORLRL2NZI57BFRAQ6OO45MDNWRHKUL23IOAVAAQIDZSWTEMI6VU
#\\\|JIVZQPFIBG5O2ISNEJVAZIAPXD72W5YE6DDDZEED45J4MFWOXZX \ / AMOS7 \ YOURUM ::
#\[7]VVHROZTFRY7XCOAWFKC343ICSXG6LPE25DKBMOK7GW22HVQEOSBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
