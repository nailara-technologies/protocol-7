#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## the production runtime loads the bytes pragma transitively ##
## [ see bin/test-scripts/test-log-send-buffer-bootstrap.pl ] ##
use bytes;

## brief 108 : log lines lost between a zenka and p7-log. the send-buffer   ##
## total 'size' grew with every queued line but the send replies never      ##
## subtracted the sent ones -- past 3x the log buffer size every new line   ##
## trimmed the whole queue [ in-flight line included ] and the reply of     ##
## that in-flight line then shifted the next one : a burst kept only its    ##
## last line, sometimes none. REAL base.log.send-buffer.init \ .add-queue \ ##
## .reply-handler.send-reply, the transport is simulated. no zenka.         ##
##
## P7_TEST_REV=<git rev> compiles the modules of that revision instead ##
## [ P7_TEST_REV=HEAD shows the loss on the code before the fix ]      ##

use File::Spec;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;

BEGIN {
    my $up_dir    = File::Spec->updir;
    my $root_path = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir( $RealBin, $up_dir, $up_dir, $up_dir )
        )
    );
    my $local_lib_path
        = File::Spec->catdir( $root_path, qw| data lib-path pm | );
    die "not found : $local_lib_path" if !-d $local_lib_path;
    unshift( @INC, $local_lib_path );
    $main::root_path = $root_path;
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

use constant TRUE    => 5;
use constant FALSE   => 0;
use constant UNKNOWN => 2;

our %code;
our %data;

my $fail_count = 0;
my $test_count = 0;

sub ok ($;$) {
    my ( $cond, $label ) = @ARG;
    $test_count++;
    if ($cond) { say "  ok   : $label"; return 1 }
    $fail_count++;
    say "  FAIL : $label";
    return 0;
}

my $runtime_pragmas
    = q{no bytes; use File::stat; use open qw| :encoding(UTF-8) |;};

sub compile_module {
    my ($module_name) = @ARG;
    my $src;
    if ( length( $ENV{'P7_TEST_REV'} // '' ) ) {
        $src
            = qx|git -C '$main::root_path' show '$ENV{P7_TEST_REV}:src/$module_name'|;
        die "git show failed for $module_name" if $CHILD_ERROR;
    } else {
        my $src_path
            = File::Spec->catfile( $main::root_path, 'src', $module_name );
        open( my $fh, '<', $src_path ) or die "cannot read $src_path : $!";
        $src = join( '', <$fh> );
        close($fh);
    }
    my $translated = p7_syntax__translate($src);
    my $cref       = eval "$runtime_pragmas sub {\n# line 1 "
        . "\"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR" if not defined $cref;
    $code{$module_name} = $cref;
    return $cref;
}

## --- stubs ------------------------------------------------------------- ##
my $idle_armed = FALSE;
$code{'base.s_warn'}         = sub {return};
$code{'base.logs'}           = sub {return};
$code{'base.log'}            = sub {return};
$code{'base.perlmod.loaded'} = sub {TRUE};
$code{'event.add_var'}       = sub { return {} };
$code{'base.sprint_t'}       = sub {'FALSE client not present'};
$code{'base.log.send-buffer.idle-callback-set'}
    = sub { $idle_armed = TRUE; return TRUE };

compile_module($ARG) for qw| base.log.send-buffer.watchers
    base.log.send-buffer.init base.log.send-buffer.add-queue
    base.log.send-buffer.reply-handler.send-reply |;

$data{'buffer'}{'zenka'}
    = { 'log_cmd' => 'p7-log.append', 'max_size' => 1000 };
$data{'system'}{'zenka'}{'name'}        = 'invoke-web';
$data{'system'}{'zenka'}{'initialized'} = TRUE;

$code{'base.log.send-buffer.init'}->('zenka');
my $b_ref = $data{'log'}{'send-buffer'}{'zenka'};
$b_ref->{'paused'} = FALSE;    ## p7-log online ##

## --- simulated transport [ send-idle-callback + p7-log ] --------------- ##
my @written;                   ## lines p7-log wrote, in order ##
my $in_flight;                 ## [ seq, line ] ##

sub add_line {    ## base.buffer.add_line -> add-queue ##
    my $line = shift;
    $code{'base.log.send-buffer.add-queue'}->( 'zenka', \$line );
}

sub send_next {    ## send-idle-callback : data[0] once idle ##
    return if defined $in_flight or not @{ $b_ref->{'data'} };
    $in_flight = [ ++$b_ref->{'send-seq'}, ${ $b_ref->{'data'}[0] } ];
    $b_ref->{'waiting'} = TRUE;
    $idle_armed         = FALSE;
}

sub reply {    ## p7-log wrote the in-flight line : TRUE ##
    return if not defined $in_flight;
    my ( $seq, $line ) = @$in_flight;
    push @written, $line;
    undef $in_flight;
    $code{'base.log.send-buffer.reply-handler.send-reply'}->(
        {   'cmd'    => 'TRUE',
            'params' => { 'name' => 'zenka', 'seq' => $seq }
        }
    );
}

sub drain {
    while (1) { send_next(); last if not defined $in_flight; reply() }
}

my $n = 0;

sub line_of {
    sprintf '33RI%011d 2 invoke-web line %05d %s', ++$n, $n, '.' x 30;
}

say ':: steady traffic, far past 3x the buffer size';

for ( 1 .. 400 ) { add_line(line_of); send_next(); reply() }
ok( @written == 400, 'every line written [ 400 ]' );
ok( ( $b_ref->{'size'} // -1 ) == 0,
    '  :.. queue empty, total back to 0 [ was ' . $b_ref->{'size'} . ' ]' );

say ':: a burst while one line is in flight [ the 17856 case ]';

@written = ();
add_line('33RIX6WCA6XOMTI 1 [invoke.ai] Executing queue item 17855');
send_next();
my @burst = (
    '33RI37XVC2W4WXI 2 image index : 1 new image',
    '33RI37XYKWX2Q7I 1 chain exposure [ item 17855 ] : p99 97 %, stretched',
    '33RI37YYYYYYYYY 1 [invoke.ai] Executing queue item 17856',
    '33RI374UKSX5E6A 2 [invoke.ai] Loaded model',
);
add_line($ARG) for @burst;
drain();
ok( @written == 5,
    'in-flight line + burst all written [ 5, got ' . scalar(@written) . ' ]'
);
ok( ( grep {m|chain exposure \[ item 17855|} @written )
        && ( grep {m|queue item 17856|} @written ),
    '  :.. chain exposure + Executing 17856 present'
);
ok( $written[-1] =~ m|Loaded model|, '  :.. order kept' );

say ':: a genuine flood : widen, then drop with a marker, never silently';

@written = ();
my $limit_before = $b_ref->{'size-limit'};
add_line(line_of);
send_next();    ## one in flight, p7-log stalls ##
my $flood_first = $n;
add_line(line_of) for 1 .. 2000;
my $added = $n - $flood_first + 1;
ok( $b_ref->{'size-limit'} > $limit_before,
    "limit widened [ $limit_before -> $b_ref->{'size-limit'} ]" );
ok( $in_flight->[1] eq ${ $b_ref->{'data'}[0] },
    '  :.. in-flight line kept at the queue front'
);
drain();
my @widen   = grep {m|send-buffer zenka : flood, widened to|} @written;
my @markers = grep {m|send-buffer zenka : \d+ lines dropped|} @written;
my @plain   = grep {m|invoke-web line|} @written;
my $dropped = 0;
$dropped += ( $ARG =~ m|: (\d+) lines dropped| )[0] for @markers;
ok( @widen >= 1,   'widen marker line written [ loud ]' );
ok( @markers >= 1, 'drop marker line written' );
ok( @plain + $dropped == $added,
    sprintf '  :.. written %d + counted dropped %d = added %d',
    scalar @plain,
    $dropped, $added
);
ok( $markers[0] =~ m|\[ \d+ bytes \] : lost, not in the log file|,
    '  :.. marker names bytes and that they are lost'
);
ok( ( $b_ref->{'size'} // -1 ) == 0, '  :.. total back to 0 after drain' );

say '';
say sprintf ':: %d checks, %d failed', $test_count, $fail_count;
exit( $fail_count ? 1 : 0 );

#,,,.,,,,,.,.,...,...,,,,,,.,,,.,,..,,,.,,.,,,..,,...,..,,.,,,,,.,.,,,,,.,..,,
#4M7DA2F3NUNZQQM5LXFJUDXTCGPAIY3OPF5V63LA7OLRNN36MUUFYV6OBVG3MTJOFQA5OEV3EBSGA
#\\\|P73X3NBXIS4XRE26UG6TCRUKSFHKS2LUKNJ3KOEVEMMCPG5PKRI \ / AMOS7 \ YOURUM ::
#\[7]QKJUHXN74XW7NWP77JH7NBPVMMMJDYU6WU7PTOLBAER42VCIYYAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
