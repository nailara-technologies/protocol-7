#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;
use utf8;

## a wall clock set by an hour, seen only by a child process                ##
## [ preloaded shim ] : timers, 'at' timers and curves of the real src      ##
## modules go on evenly on the steady clock. the control run without it     ##
## shows that the jump is real : its timers stop. needs a c compiler, skips ##
## without one.                                                             ##

use Config;
use File::Temp   qw| tempdir |;
use Time::HiRes  ();
use Scalar::Util qw| weaken |;
use FindBin      qw| $RealBin |;

BEGIN { unshift @INC, "$RealBin/../../data/lib-path/pm" }
use constant { TRUE => 5, FALSE => 0 };

our ( %data, %code );
my $src = "$RealBin/../../src";

if ( @ARGV and $ARGV[0] eq 'child' ) { child( @ARGV[ 1 .. 3 ] ); exit 0 }

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $ok, $label ) = @ARG;
    $ok ? $pass++ : $fail++;
    say sprintf '%-5s%s', $ok ? 'ok' : 'FAIL', $label;
}

my $dir = tempdir( CLEANUP => 1 );
open my $c, '>', "$dir/shim.c" or die $OS_ERROR;
print {$c} <<'EOC';
#define _GNU_SOURCE
#include <time.h>
#include <sys/time.h>
#include <sys/syscall.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdlib.h>
static double offset(void) {
    char b[32]; int n, f = open( getenv("SHIM_OFFSET"), O_RDONLY );
    if ( f < 0 ) return 0;
    n = read( f, b, 31 ); close(f);
    if ( n <= 0 ) return 0;
    b[n] = 0; return atof(b);
}
int clock_gettime( clockid_t c, struct timespec *t ) {
    int r = syscall( SYS_clock_gettime, c, t );
    if ( !r && c == CLOCK_REALTIME ) t->tv_sec += (long) offset();
    return r;
}
int gettimeofday( struct timeval *t, void *z ) {
    struct timespec s; clock_gettime( CLOCK_REALTIME, &s );
    t->tv_sec = s.tv_sec; t->tv_usec = s.tv_nsec / 1000; return 0;
}
time_t time( time_t *p ) {
    struct timespec s; clock_gettime( CLOCK_REALTIME, &s );
    if (p) *p = s.tv_sec; return s.tv_sec;
}
EOC
close $c;
if (system( $Config{'cc'}, qw| -shared -fPIC -o |,
        "$dir/shim.so", "$dir/shim.c"
    ) != 0
) {
    say 'skipped : no c compiler';
    exit 0;
}

## built here once, in the foreground : the children find it published ##
require AMOS7::INLINE;
AMOS7::INLINE::compile_inline_source(
    { 'subroutine-name' => 'steady_event_clock', 'foreground' => 1 } );

sub run {
    my ( $steady, $jump ) = @ARG;
    open my $fh, '>', "$dir/offset" or die $OS_ERROR;
    print {$fh} 0;
    close $fh;
    local $ENV{'SHIM_OFFSET'} = "$dir/offset";
    local $ENV{'LD_PRELOAD'}  = "$dir/shim.so";
    my %seen;
    open my $out, '-|', $EXECUTABLE_NAME, $PROGRAM_NAME, 'child', $steady,
        $jump, "$dir/offset"
        or die $OS_ERROR;
    while (<$out>) { push $seen{$1}->@*, $2 if m|^(\S+) (\S+)$| }
    close $out;
    return \%seen;
}

my $near = sub { abs( ( $ARG[0] // 99 ) - $ARG[1] ) < 0.35 };

foreach my $jump ( 3600, -3600 ) {
    my $r    = run( 1, $jump );
    my $name = sprintf 'clock set %+d s', $jump;
    ok( $r->{'steady'}->[0], "$name : the loop runs on the steady clock" );
    ok( $near->( $r->{'after'}->[0], 2 ), "$name : after 2 s fires on time" );
    ok( @{ $r->{'tick'} // [] } >= 9,     "$name : the interval goes on" );
    my @curve = @{ $r->{'curve'} // [] };
    my $back  = grep { $curve[$ARG] < $curve[ $ARG - 1 ] } 1 .. $#curve;
    my $step  = 0;

    foreach my $at ( 1 .. $#curve ) {
        my $d = $curve[$at] - $curve[ $at - 1 ];
        $step = $d if $d > $step;
    }
    ok( @curve > 9 && $back == 0 && $step < 25 && $curve[-1] == 100,
        "$name : a fade runs evenly to its end [ largest step $step ]"
    );
    ok( $near->( $r->{'curve-end'}->[0], 3 ), "$name : and takes 3 s" );
    if ( $jump > 0 ) {
        ok( defined $r->{'day'} && $r->{'day'}->[0] < 2.6,
            "$name : a time of day that passed meanwhile fires"
        );
        ok( !defined $r->{'later'},
            "$name : a later time of day waits for it" );
    } else {
        ok( !defined $r->{'day'},
            "$name : a time of day waits for the wall clock" );
    }
}

my $old = run( 0, -3600 );
ok( !$old->{'steady'}->[0]
        && !defined $old->{'after'}
        && @{ $old->{'tick'} // [] } == 3,
    'control : on the wall clock the timers stop'
);

say "\n$pass passed, $fail failed";
exit( $fail ? 1 : 0 );

##[ CHILD ]###################################################################

sub child {
    my ( $steady, $jump, $offset_file ) = @ARG;
    $OUTPUT_AUTOFLUSH = 1;
    require Event;
    ## constants of bin/Protocol-7 ##
    eval 'use utf8; sub π () { 4 * atan2 1, 1 } sub τ () { 8 * atan2 1, 1 } 1'
        or die $EVAL_ERROR;
    Event->import;
    $code{'base.time'}
        = sub { sprintf '%.*f', shift // 7, Time::HiRes::time() };
    $code{'base.log'} = sub { };
    $code{'base.logs'}
        = sub { my ( $l, $f, @a ) = @ARG; warn sprintf "$f\n", @a };
    $code{'base.s_warn'}        = sub { warn join ' ', @ARG, "\n" };
    $code{'base.interval.next'} = sub { return 0.3 };
    load_module($ARG) for qw| base.time.steady base.event.steady_clock
        base.event.follow_wall_clock base.event.follow_wall_clock.check
        base.event.add_timer base.curve.eval base.curve.init
        base.curve.register base.curve.tick |;

    my $begin = $code{'base.time.steady'}->(3);
    my $t   = sub { sprintf '%.2f', $code{'base.time.steady'}->(3) - $begin };
    my $say = sub { say join ' ', @ARG };
    $say->( 'steady', $steady && $code{'event.steady_clock'}->() ? 1 : 0 );
    ## a module loaded later must not bring the wall clock back ##
    Event->import;

    my $wall = Time::HiRes::time();
    $code{'event.add_timer'}->($ARG) for {
        'after' => 2, 'cb' => sub { $say->( 'after', $t->() ) }
    }, {'after'    => 0.4,
        'interval' => 0.4,
        'cb'       => sub { $say->( 'tick', $t->() ) }
    };
    our @keep = map { $code{'event.add_timer'}->($ARG) }
        { 'at' => $wall + 1800, 'cb' => sub { $say->( 'day',   $t->() ) } },
        { 'at' => $wall + 7200, 'cb' => sub { $say->( 'later', $t->() ) } };
    $code{'base.curve.register'}->(
        {   'id'       => 'fade',
            'from'     => 0,
            'to'       => 100,
            'duration' => 3,
            'callback' => sub { $say->( 'curve', sprintf '%.1f', shift ) },
            'on_done'  => sub { $say->( 'curve-end', $t->() ) }
        }
    );

    ## the jump and the end come from outside : the loop may stand still ##
    my $parent = $PID;
    if ( not fork ) {
        select undef, undef, undef, 1.5;
        open my $fh, '>', $offset_file or die;
        print {$fh} $jump;
        close $fh;
        select undef, undef, undef, 3;
        kill 'KILL', $parent;
        require POSIX;
        POSIX::_exit(0);
    }
    Event::loop();
    return;
}

sub load_module {
    my $name = shift;
    open my $fh, '<:encoding(UTF-8)', "$src/$name" or die "$name : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $text = <$fh>;
    $text =~ s{\n#,,.*\z}{\n}s;
    my @seg = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x, $text,
        -1;
    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] =~ s|<\[([\w.-]+)\]>(?=->)|\$code{'$1'}|g;
        $seg[$i] =~ s|<\[([\w.-]+)\]>|\$code{'$1'}->()|g;
        $seg[$i] =~ s{<([a-z][\w.-]*)>}
            {'$data{\'' . join( q|'}{'|, split m|\.|, $1 ) . q|'}|}ge;
        $seg[$i] =~ s{\$data\{\\'}{\$data\{'}g;
    }
    my $sub = eval 'use utf8; use feature "state"; no strict "refs"; sub { '
        . join( '', @seg ) . "\n}";
    die "compile error in $name : $EVAL_ERROR" if not $sub;
    ## as base.event.pre_init : base.event.x is event.x, and only that ##
    $name =~ s|^base\.event\.|event.|;
    $code{$name} = $sub;
    return;
}

#,,..,.,,,...,,.,,.,.,...,.,.,..,,,,.,,..,...,..,,...,...,,..,...,,,,,...,,,,,
#BOUCXZ6LKTSXNMI5RO4JZW24WVINUGGXBPMITL7WVUDE34D3EGZODBIEXNQI36FD5RZJEPZ6HEHRU
#\\\|X52UENWO44WDM22MUMIPRCBUMCBPIKCDTTWZO6NJFF2K6O2SZBR \ / AMOS7 \ YOURUM ::
#\[7]RH67N3OZVHQKOLURJTWDNU2BVUPRJNVPPJCWBLXRR7K5HGWXPSAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
