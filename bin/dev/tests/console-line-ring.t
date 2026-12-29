#!/usr/bin/env perl

## console line ring : writes, whole-line trims, flood widening, restart, ##
## native ntime lookup and the base.buffer.add_line exact-fit boundary    ##

use v5.32;
use utf8;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;
use Test::More;
use Encode qw| encode |;
use Fcntl  qw| SEEK_SET O_WRONLY O_CREAT O_APPEND |;

our ( %data, %code, %colors );
our $call;
use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Console::Search    ();
use AMOS7::Console::Notes     ();
use AMOS7::NTIME              qw| ntime_to_b32 b32_to_ntime unix_to_ntime |;
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

binmode( Test::More->builder->$ARG, ':encoding(UTF-8)' )
    for qw| output failure_output todo_output |;

sub compile_module {
    my $name = shift;
    open( my $fh, '<:encoding(UTF-8)', "$root/src/$name" ) or die $OS_ERROR;
    my $src = join( '', <$fh> );
    close($fh);
    my $perl = p7_syntax__translate($src);
    $code{$name} = eval "no bytes; sub {\n# line 1 \"$name\"\n$perl\n}"
        // die "compile $name : $EVAL_ERROR";
}

compile_module($ARG)
    for qw| v7-zenki.stdout_log.write v7-zenki.setup_stdout_redir
    v7-zenki.callback.stdout_log_rotate v7-zenki.cmd.console-search
    v7-zenki.console-notes.store base.buffer.add_line |;

my $now = 4200000000;
$code{'base.ntime'}                     = sub { return ++$now };
$code{'base.ntime_BASE32_to_numerical'} = sub { return b32_to_ntime(shift) };
$code{'base.encode_ntime_to_B32'}       = sub { return ntime_to_b32(shift) };
$code{'base.logs'}                      = sub { return TRUE };
$code{'base.log'}                       = sub { return TRUE };
$code{'base.s_warn'}                    = sub { return TRUE };
$code{'base.str.os_err'}                = sub { return "$OS_ERROR" };
$code{'base.perlmod.loaded'}            = sub { return TRUE };
$code{'base.perlmod.load'}              = sub { return TRUE };
$code{'base.path-set-up.check-zenka-paths'} = sub { return TRUE };

my $dir  = tempdir( CLEANUP => 1 );
my $file = catfile( $dir, 'HOSTAAA' );

sub reset_ring {
    my %arg = @ARG;
    open( my $fh, '>:raw', $file ) or die $OS_ERROR;
    close($fh);
    open( $fh, '>>:encoding(UTF-8)', $file ) or die $OS_ERROR;
    $fh->autoflush(1);
    my $max = $arg{'max'} // 64;
    $data{'v7-zenki'}{'stdout_log'} = {
        fh               => $fh,
        path             => $file,
        lines            => [],
        bytes            => 0,
        write_count      => 0,
        overrun          => 0,
        max_size         => $max,
        max_size_initial => $max,
        rotate_to        => $arg{'rotate_to'} // $max,
        'ring-ceiling'   => $arg{'ceiling'}   // $max,
        check_every      => 1,
        drift_count      => 0,
    };
}

sub raw_file {
    open( my $fh, '<:raw', $file ) or die $OS_ERROR;
    my $text = join( '', <$fh> );
    close($fh);
    return $text;
}

##[ writer ]##################################################################

reset_ring( max => 64 );
ok( $code{'v7-zenki.stdout_log.write'}->("alpha\nβ"), 'multi-line write' );
my $ring = $data{'v7-zenki'}{'stdout_log'}{'lines'};
is( scalar $ring->@*, 2, 'one entry per newline' );
is_deeply(
    [ map { $ARG->[1] } $ring->@* ],
    [ 6, 3 ],
    'byte lengths include each newline'
);
is( $data{'v7-zenki'}{'stdout_log'}{'byte_sum'}, 9, 'running byte total' );
is( $data{'v7-zenki'}{'stdout_log'}{'write_count'},
    1, 'writer increments the watcher counter' );
ok( defined $ring->[0]->[0] && defined $ring->[1]->[0],
    'native ntime on each new line' );
is( raw_file(), encode( 'UTF-8', "alpha\nβ\n" ), 'utf-8 bytes written' );

##[ whole-line trim and absolute numbering ]##################################

reset_ring( max => 6, rotate_to => 6 );
$code{'v7-zenki.stdout_log.write'}->($ARG) for qw| α β γ δ |;
my $inode = ( stat($file) )[1];
ok( $code{'v7-zenki.callback.stdout_log_rotate'}->(), 'line ring trim' );
is( raw_file(), encode( 'UTF-8', "γ\nδ\n" ), 'trim keeps whole utf-8 lines' );
is( ( stat($file) )[1], $inode, 'trim keeps the inode for tail -F' );
is( $data{'v7-zenki'}{'stdout_log'}{'overrun'}, 2, 'two dropped lines' );
is_deeply(
    [ map { $ARG->[1] } $data{'v7-zenki'}{'stdout_log'}{'lines'}->@* ],
    [ 3, 3 ],
    'array shifted in sync with the file'
);
is( $data{'v7-zenki'}{'stdout_log'}{'byte_sum'}, 6, 'byte total after trim' );

##[ line-map view and stamp lookup ]##########################################

my $stamp = ntime_to_b32( $now - 1 );
$call->{'args'} = 'ring-view=1';
my $view = $code{'v7-zenki.cmd.console-search'}->();
is( $view->{'mode'}, 'size', 'line-map view reply' );
like(
    $view->{'data'},
    qr| : 0000002 :\. 0 : [A-Z2-7]+\n|,
    'absolute line, offset and ntime-b32'
);
like( $view->{'data'}, qr| : 0000003 :\. 3 : |, 'next offset and line' );

$call->{'args'} = "stamp=$stamp window=1";
my $resolved = $code{'v7-zenki.cmd.console-search'}->();
is( $resolved->{'mode'}, 'size', 'stamp reply' );
like(
    $resolved->{'data'},
    qr| : 2 : exact : \Q$stamp\E : |,
    'binary search finds the stamped absolute line'
);
like(
    $resolved->{'data'},
    qr| : 3 : window : |,
    'window comes from the file'
);
ok( $code{'v7-zenki.stdout_log.write'}->('ε'), 'write after reopen' );
is( raw_file(),
    encode( 'UTF-8', "γ\nδ\nε\n" ),
    'reopened handle retains the utf-8 layer'
);

##[ restart fill and external-write reconciliation ]##########################

open( my $restart_fh, '>:encoding(UTF-8)', $file ) or die $OS_ERROR;
say {$restart_fh} 'old';
say {$restart_fh} 'κ';
close($restart_fh);
$data{'v7-zenki'}{'stdout_log'}{'lines'}    = [];
$data{'v7-zenki'}{'stdout_log'}{'byte_sum'} = 0;
is( $code{'v7-zenki.setup_stdout_redir'}->('restart'),
    2, 'restart counts existing lines once' );
is_deeply(
    $data{'v7-zenki'}{'stdout_log'}{'lines'},
    [ [ undef, 4 ], [ undef, 3 ] ],
    'restart entries have unknown time and exact byte lengths'
);
open( $restart_fh, '>>:raw', $file ) or die $OS_ERROR;
print {$restart_fh} "outside\n";
close($restart_fh);
$code{'v7-zenki.setup_stdout_redir'}->('resync');
is( scalar $data{'v7-zenki'}{'stdout_log'}{'lines'}->@*,
    3, 'external append enters the ring' );
is( $data{'v7-zenki'}{'stdout_log'}{'lines'}->[2]->[0],
    undef, 'external line time is unknown' );
is( $data{'v7-zenki'}{'stdout_log'}{'drift_count'},
    1, 'external write is marked as a gap' );

##[ flood widening ]##########################################################

close( $data{'v7-zenki'}{'stdout_log'}{'fh'} );
reset_ring( max => 10, rotate_to => 5, ceiling => 40 );
$code{'v7-zenki.stdout_log.write'}->('flood line');
$code{'v7-zenki.callback.stdout_log_rotate'}->();
is( $data{'v7-zenki'}{'stdout_log'}{'max_size'},
    20, 'flood doubles max size' );
like(
    raw_file(),
    qr|stdout log flood : widened to 20 bytes \[ cap 40 \]|,
    'one loud console line reports widening'
);
$code{'v7-zenki.callback.stdout_log_rotate'}->();
is( $data{'v7-zenki'}{'stdout_log'}{'max_size'}, 40, 'widening reaches cap' );
$code{'v7-zenki.callback.stdout_log_rotate'}->();
is( $data{'v7-zenki'}{'stdout_log'}{'max_size'}, 40,
    'cap is never exceeded' );
cmp_ok( $data{'v7-zenki'}{'stdout_log'}{'overrun'},
    '>', 0, 'past the cap whole lines trim normally' );
close( $data{'v7-zenki'}{'stdout_log'}{'fh'} );

##[ notes store mode ]########################################################

$data{'system'}{'path'}{'zenka-dirs'}{'var_P7'} = $dir;
$data{'system'}{'zenka'}{'name'}                = 'v7-zenki';
$data{'system'}{'admin-user'}                   = '';
my $notes_dir = catfile( $dir, 'v7-zenki', 'notes' );
mkdir( catfile( $dir, 'v7-zenki' ) );
mkdir($notes_dir);
ok( $code{'v7-zenki.console-notes.store'}->( 'save', [] ),
    'empty notes store saves' );
is( ( stat( catfile( $notes_dir, 'console-notes' ) ) )[2] & 0777,
    0640, 'notes store is group readable' );

##[ base.buffer.add_line exact fit ]##########################################

%data = ( buffer => { fit => { max_size => 13747 } } );
$code{'base.buffer.add_line'}->( 'fit', 'a' x 6000 );
$code{'base.buffer.add_line'}->( 'fit', 'b' x 7745 );
is( $data{'buffer'}{'fit'}{'size'},
    13747, 'two lines exactly fit the buffer' );
is( scalar $data{'buffer'}{'fit'}{'data'}->@*,
    2, 'exact fit keeps both lines' );
is( $data{'buffer'}{'fit'}{'overrun'}{'count'} // 0,
    0, 'exact fit drops nothing' );

##[ bin console-search asks v7-zenki first ]##################################

my $bin_dir = catfile( $dir, 'bin' );
mkdir($bin_dir);
my $p7c = catfile( $bin_dir, 'p7c' );
open( my $fake, '>:raw', $p7c ) or die $OS_ERROR;
print {$fake} <<'SH';
#!/bin/sh
stamp=${2#stamp=}
printf ': console-search : %s : 1 console lines\n' "$stamp"
printf ': console HOSTAAA : 7 : exact : STAMP : host.v7-zenki : from ring\n'
SH
close($fake);
chmod( 0755, $p7c );
my $current = ntime_to_b32( unix_to_ntime(time) );
my $out
    = `PATH=$bin_dir:\$PATH $^X $root/bin/console-search -stamp $current 2>&1`;
is( $CHILD_ERROR >> 8, 0, 'standalone stamp handoff succeeds' );
like( $out, qr|from ring|, 'standalone prints the v7-zenki answer' );

done_testing();

#,,.,,...,.,,,.,.,.,,,,..,..,,,,.,,,,,..,,,,.,..,,...,...,,..,..,,.,,,.,.,,,,,
#BYMMOCBYIAQCT7RPHEMERF4FINW53OX6V524YEZK4KA24I4YAWUKHO4UUF7ZI2XM5IX2MWYDLCGFU
#\\\|2AQGXTAH567TS7EXJR3R5OE777HD6DRP7RXBU7TDTCSIMXP5JOD \ / AMOS7 \ YOURUM ::
#\[7]FS52WVHT7M53ZGS3HOSH2T7IFECNKYSEYLDA26SZNL5IR3V3GIBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
