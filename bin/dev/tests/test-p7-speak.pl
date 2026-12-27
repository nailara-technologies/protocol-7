#!/usr/bin/env perl
use v5.32;
use strict;
use warnings;
use English;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;
use File::Spec;
use IPC::Open3;
use Symbol qw| gensym |;
use Test::More;

my $speak = "$RealBin/../../p7-speak";
my $tmp   = tempdir( 'p7-speak-test-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
my $log   = "$tmp/calls";
my $fake  = "$tmp/p7c";
open my $fh, '>', $fake or die "cannot write fake p7c : $OS_ERROR";
print {$fh} <<'EOP';
#!/usr/bin/env perl
use strict;
use warnings;
open my $log, '>>', $ENV{'P7_SPEAK_TEST_LOG'} or die $!;
my @logged = map { my $arg = $_; $arg =~ s|\n|\\n|g; $arg } @ARGV;
print {$log} join( "\x{1e}", @logged ), "\n";
close $log;
if ( ( $ENV{'P7_SPEAK_TEST_ERROR'} // '' ) ne '' ) {
    print STDERR $ENV{'P7_SPEAK_TEST_ERROR'}, "\n";
    exit 1;
}
if ( $ARGV[0] eq 'tts.speak' ) {
    print "playing 7 test-ref\n";
} elsif ( $ARGV[0] eq 'tts.status' ) {
    print "reference : test-ref\nstate : ready\nplays : 1\n";
} elsif ( $ARGV[0] eq 'tts.flush' ) {
    print "flushed 2\n";
}
EOP
close $fh;
chmod 0755, $fake or die "cannot chmod fake p7c : $OS_ERROR";

sub run_speak {
    my ( $input, @args ) = @ARG;
    local $ENV{'PATH'}              = "$tmp:$ENV{'PATH'}";
    local $ENV{'P7_SPEAK_TEST_LOG'} = $log;
    my ( $in, $out );
    my $err = gensym;
    my $pid = open3( $in, $out, $err, $speak, @args );
    print {$in} $input;
    close $in;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $stdout = <$out> // '';
    my $stderr = <$err> // '';
    waitpid $pid, 0;
    return ( $CHILD_ERROR >> 8, $stdout, $stderr );
}

sub calls {
    open my $calls, '<', $log or return;
    my @calls = map { chomp; [ split m|\x{1e}|, $ARG, -1 ] } <$calls>;
    close $calls;
    return @calls;
}

sub reset_calls {
    unlink $log;
    delete $ENV{'P7_SPEAK_TEST_ERROR'};
}

my ( $rc, $out, $err ) = run_speak( '', 'hello', 'there', '...', 'friend' );
is( $rc, 0, 'text exits successfully' );
my @seen = calls();
is_deeply(
    $seen[0],
    [ 'tts.speak', 'hello there ... friend' ],
    'text is one tts.speak argument'
);

reset_calls();
( $rc, $out, $err )
    = run_speak( "first paragraph\n\nsecond one\ncontinues\n", '-' );
is( $rc, 0, 'stdin exits successfully' );
@seen = calls();
is( scalar @seen, 2, 'one call per stdin paragraph' );
is_deeply(
    $seen[0],
    [ 'tts.speak', 'first paragraph' ],
    'first stdin phrase'
);
is_deeply(
    $seen[1],
    [ 'tts.speak', "second one continues" ],
    'second stdin phrase'
);

reset_calls();
( $rc, $out, $err ) = run_speak( '', '-test', '-voice', 'alice' );
is( $rc, 0, 'voice test exits successfully' );
@seen = calls();
is_deeply(
    $seen[0],
    [   'tts.speak',
        'voice=alice',
        'the kittens are asleep in the gift '
            . 'box... and the ginger one is dreaming.'
    ],
    'exact test phrase and voice argument'
);

reset_calls();
( $rc, $out, $err ) = run_speak( '', '-flush' );
is( $rc, 0, 'flush exits successfully' );
@seen = calls();
is_deeply( $seen[0], ['tts.flush'], 'flush calls tts.flush' );

{
    reset_calls();
    local $ENV{'P7_SPEAK_TEST_ERROR'} = 'no present audio session for tester';
    ( $rc, $out, $err ) = run_speak( '', 'hello' );
    isnt( $rc, 0, 'tts error has nonzero exit' );
    is( $err,
        "p7-speak : no present audio session for tester\n",
        'tts error is one readable line'
    );
}

reset_calls();
( $rc, $out, $err ) = run_speak( '', '-voice' );
isnt( $rc, 0, 'missing voice value is an error' );
like( $err, qr|p7-speak : -voice needs|, 'missing voice error is readable' );

done_testing;

#,,,.,,..,,..,,,.,,,,,.,,,..,,,.,,..,,...,..,,..,,...,...,.,,,,,.,...,,,,,,,,,
#LKFT2BVSTEUZLUTALB2SXCAP3M6POVUZGPT7LN7TXWBURURHKOWJGFAXOB6MMOO5XHFCNKHNBEMO2
#\\\|HI6YDVIBUTHFKERWDB6EFDG4TMUPSU327PWK3YG5OD7K6RR7QWH \ / AMOS7 \ YOURUM ::
#\[7]62DP7JSPUWU2QQHYPQJ6QKW5UYJOYCNTYNDTFCCIS33NH3YUBCBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
