#!/usr/bin/perl
## [:< ##
## standalone invoke-web ui presence and drain tests [ stubbed runtime ] ##

use v5.32;
use strict;
use warnings;
use English    qw| -no_match_vars |;
use open       qw| :encoding(UTF-8) |;
use Cwd        qw| abs_path |;
use FindBin    qw| $Bin |;
use File::Temp qw| tempdir |;
use Test::More;
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data );

package MockInvokeQueueDB;
sub selectrow_array { return ( 0, 0 ) }

package main;

sub load_module {
    my ($name) = @_;
    my $path = "$root/src/$name";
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

my @logs;
my @touches;
$code{'base.logs'} = sub { push @logs, [@_]; return TRUE };
my $activity_touch = load_module('invoke-web.activity.touch');
$code{'invoke-web.activity.touch'} = sub {
    push @touches, $_[0];
    return $activity_touch->(@_);
};
load_module('invoke-web.ui_presence');
$code{'base.time'} = sub { return 1000 };

my $dir = tempdir( CLEANUP => 1 );
my $tcp = "$dir/tcp";
open my $fh, '>', $tcp or die "cannot write $tcp : $OS_ERROR";
print {$fh} <<"END_TCP";
  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt
   0: 00000000:1263 0A000001:ABCD 01 00000000:00000000 00:00000000 00000000
   1: 00000000:1263 0100007F:ABCD 01 00000000:00000000 00:00000000 00000000
   2: 00000000:1263 0B000001:ABCD 0A 00000000:00000000 00:00000000 00000000
   3: 00000000:1264 0A000001:ABCD 01 00000000:00000000 00:00000000 00000000
   4: 0100007F:ABCD 0100007F:1263 01 00000000:00000000 00:00000000 00000000 $UID
   5: 0100007F:ABCD 0100007F:1263 01 00000000:00000000 00:00000000 00000000 0
END_TCP
close $fh;
my $tcp6 = "$dir/tcp6";
open $fh, '>', $tcp6 or die "cannot write $tcp6 : $OS_ERROR";
print {$fh} <<'END_TCP6';
  sl  local_address                         remote_address                        st
   0: 00000000000000000000000000000000:1263 0000000000000000FFFF00000A000001:ABCD 01
   1: 00000000000000000000000000000000:1263 00000000000000000000000001000000:ABCD 01
   2: 00000000000000000000000000000000:1263 0000000000000000FFFF00000100007F:ABCD 01
END_TCP6
close $fh;

$data{'invoke-web.url'}        = 'http://127.0.0.1:4707';
$data{'invoke-web.ui.present'} = 0;
is( $code{'invoke-web.ui_presence'}->( $tcp, $tcp6 ),
    3, 'non-loopback and other-uid peers count, same-uid clients do not' );
is( scalar @logs,  1, 'the first attachment logs once' );
is( $logs[0]->[0], 1, 'attachment logs at level 1' );
like( $logs[0]->[1], qr{attached}, 'attachment is named in the log' );
is_deeply( \@touches, ['ui'], 'attachment updates drain activity' );

$code{'invoke-web.ui_presence'}->( $tcp, $tcp6 );
is( scalar @logs,    1, 'continued attachment does not repeat the log' );
is( scalar @touches, 2, 'continued attachment refreshes drain activity' );

my $empty = "$dir/empty";
open $fh, '>', $empty or die "cannot write $empty : $OS_ERROR";
close $fh;
is( $code{'invoke-web.ui_presence'}->($empty),
    0, 'closed peers detach the ui' );
is( scalar @logs, 2, 'detachment logs once' );
like( $logs[1]->[1], qr{detached}, 'detachment is named in the log' );
$code{'invoke-web.ui_presence'}->($empty);
is( scalar @logs, 2, 'continued detachment does not repeat the log' );

my $db_calls = 0;
$data{'invoke-web.status'}        = 'running';
$data{'invoke-web.index.running'} = FALSE;
$code{'invoke-web.ui_presence'}   = sub { return 1 };
$code{'invoke-web.queue.db'}      = sub { $db_calls++; return undef };
load_module('invoke-web.handler.drain_check');
$code{'invoke-web.handler.drain_check'}->();
is( $db_calls, 0, 'an attached ui prevents the drain path before db work' );

$data{'invoke-web.drain.stopping'} = undef;
$data{'invoke-web.ui.present'}     = 2;
my $stopped = 0;
$code{'invoke-web.cmd.stop'} = sub { $stopped++; return TRUE };
load_module('invoke-web.drain.stop');
$code{'invoke-web.drain.stop'}->( 2000, 0 );
is( $stopped, 0, 'the final stop guard preserves an attached ui' );

$data{'invoke-web.ui.present'}       = 0;
$code{'invoke-web.ui_presence'}      = sub { return 0 };
$code{'invoke-web.session.store'}    = sub { return {} };
$code{'invoke-web.drain.stop'}       = sub { $stopped++; return TRUE };
$data{'invoke-web.drain.idle_after'} = 60;
$data{'invoke-web.activity.last'}    = 900;
$code{'invoke-web.queue.db'}
    = sub { return bless {}, 'MockInvokeQueueDB' };
$code{'invoke-web.handler.drain_check'}->();
is( $stopped, 1, 'an idle drained queue stops after the ui detaches' );

done_testing();

#,,..,,..,.,.,.,,,.,,,...,.,.,.,,,,,.,..,,...,..,,...,...,..,,,,.,.,,,...,,,,,
#6GUCO5H7IIWDEGT6OB4EOJK26DWBJL3WWPZ7RK7KOI2WAPVND2C2Y2YMBYQQNWKNLMMQPURJIC4RW
#\\\|VMHE4LBYG7KAU6ZTVEPPOQ6ZEGPZR26UXDQPOZY55B7TM3F3R5S \ / AMOS7 \ YOURUM ::
#\[7]CXSGS3YBBWLCG7GL2VMYN7VOKXWQ2B43O2FQGTSQTXTESGJ3A4AI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
