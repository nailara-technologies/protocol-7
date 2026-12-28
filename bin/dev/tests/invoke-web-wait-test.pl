#!/usr/bin/perl
## [:< ##
## standalone invoke-web queue wait tests ##

use v5.32;
use strict;
use warnings;
use English qw| -no_match_vars |;
use Cwd     qw| abs_path |;
use FindBin qw| $Bin |;
use Test::More;
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code,    %data );
my ( @answers, @timers );

sub load_module {
    my ($name) = @_;
    open( my $fh, '<', "$root/src/$name" ) or die "cannot read $name";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    $src = "my \$call = shift;\n" . $src if $name =~ m|\.cmd\.|;
    my $cref = eval "sub {\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
}

{

    package Fake::Wait::Db;

    sub selectrow_array {
        my ( $self, $sql, undef, $item ) = @_;
        my $row = $self->{$item} // return;
        return ( $row->{'status'}, $row->{'session'}, $row->{'seconds'} );
    }

    sub selectcol_arrayref {
        my ( $self, $sql, undef, $session ) = @_;
        return $self->{'images'}{$session} // [];
    }
}
{

    package Fake::Wait::Event;
    sub w    { return $_[0] }
    sub data { return $_[0]->{'data'} }
}

my $db = bless {
    1 => {
        'status'  => 'completed',
        'session' => 'one',
        'seconds' => 12.4,
    },
    3        => { 'status' => 'in_progress' },
    'images' => { 'one'    => [qw| one.png two.png |] },
    },
    'Fake::Wait::Db';
$code{'invoke-web.queue.db'} = sub { return $db };
$code{'base.interval.next'}
    = sub { return $_[0]->{'state'}->{'after'} // 30 };
$code{'base.time'}               = sub { return 100 };
$code{'base.callback.cmd_reply'} = sub { push @answers, [ $_[0], $_[1] ] };
$code{'event.add_timer'}         = sub {
    my $timer = bless { 'config' => $_[0] }, 'Fake::Wait::Timer';
    push @timers, $timer;
    return $timer;
};
{

    package Fake::Wait::Timer;
    sub cancel { $_[0]->{'cancelled'} = 1 }
}
load_module($ARG) for qw|
    invoke-web.cmd.wait
    invoke-web.wait.check
    invoke-web.wait.finished
    invoke-web.handler.wait_timeout
    |;

my $done
    = $code{'invoke-web.cmd.wait'}->( { 'args' => '1', 'reply_id' => 7 } );
is( $done->{'mode'}, 'size', 'an already finished item answers immediately' );
is( $done->{'data'},
    "1 completed 12 one.png,two.png\n",
    'the immediate row carries status, seconds, and images'
);

my $pending = $code{'invoke-web.cmd.wait'}
    ->( { 'args' => '1,2 timeout=30', 'reply_id' => 8 } );
is( $pending->{'mode'}, 'deferred', 'an open item keeps the reply deferred' );
$code{'invoke-web.wait.finished'}
    ->( { 'item' => 2, 'result' => 'cancelled', 'images' => [] } );
is( scalar @answers, 1, 'the last finishing item releases the wait' );
is( $answers[0][1]{'data'},
    "1 completed 12 one.png,two.png\n2 canceled 0 -\n",
    'the deferred answer keeps input order'
);
ok( $timers[0]{'cancelled'}, 'completion cancels the timeout' );

$code{'invoke-web.cmd.wait'}
    ->( { 'args' => '3 timeout=13', 'reply_id' => 9 } );
$code{'invoke-web.handler.wait_timeout'}
    ->( bless( { 'data' => 9 }, 'Fake::Wait::Event' ) );
is( $answers[1][1]{'mode'},
    'false', 'a timeout reports an unsuccessful wait' );
is( $answers[1][1]{'data'}, "3 open 0 -\n", 'a timeout lists the open item' );

my $invalid
    = $code{'invoke-web.cmd.wait'}->( { 'args' => '1,1', 'reply_id' => 10 } );
is( $invalid->{'mode'}, 'false', 'duplicate item ids are rejected' );

done_testing();

#,,,.,,..,...,,,.,.,,,..,,.,,,.,,,.,.,,,.,.,.,..,,...,...,,..,.,,,,.,,.,.,..,,
#THNSAWQSMYQIHQTN7SOCMKKTAXO75SML7CMXJIIB7GJXILYIE2YAXEO4QM546NKVWCGPZOA572VBW
#\\\|BXR7EDVZUMM3MOCQDJI2FMYQCFK4HCK3SDFM4MC3SEPQIT3FU2I \ / AMOS7 \ YOURUM ::
#\[7]RN7M5Q7XDYZZFOO4LEZXCBBBW4B4ROPYLN2OS6FXWN3GE2VKKUCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
