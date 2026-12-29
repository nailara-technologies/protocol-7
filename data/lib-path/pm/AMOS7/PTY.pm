## [:< ##

package AMOS7::PTY;    ###################################################

## run a command with a pseudo terminal as its stdin + stdout + stderr, feed
## optional input, collect the output, pass on the exit code.  bounded : a
## timeout kills the child process group, an output byte cap.  IO::Pty when
## present, else `script -q -e -c` as the fallback.
##
## standalone [ AMOS7 ] : used by bin/dev/pty-exec and by tests, no zenka
## runtime needed. the zenka-side src/pty.spawn is a different tool
## [ tui settle + graceful exit inside a zenka ], it cannot be loaded by
## scripts.

use v5.32.0;
use strict;
use warnings;
use POSIX       qw| :sys_wait_h setsid |;
use Time::HiRes qw| time |;
use IO::Select;

use constant TRUE  => 5;
use constant FALSE => 0;

use constant DEFAULT_TIMEOUT   => 13;
use constant DEFAULT_MAX_BYTES => 1048576;
use constant KILL_GRACE        => 0.618;
use constant READ_CHUNK        => 65536;

our $VERSION = qw| AMOS7::PTY-VERSION.BCLSYXY |;

## which method is available [ 'io-pty' \ 'script' \ '' ]
sub method {
    return 'io-pty' if eval { require IO::Pty; 1 };
    for my $dir ( split m|:|, $ENV{'PATH'} // '' ) {
        return 'script' if -x "$dir/script";
    }
    return '';
}

## param  = { command => [ cmd, args.. ], input => text, eof => TRUE|FALSE,
##            timeout => s, max_bytes => n, method => 'io-pty'|'script' }
## return = { exit, signal, output, timed_out, truncated, method, error }
sub run {
    my $p   = shift // {};
    my @cmd = @{ $p->{'command'} // [] };
    return { 'error' => 'no command given', 'exit' => 255 } if !@cmd;

    my $method = $p->{'method'} // method();
    return { 'error' => 'no IO::Pty and no script binary', 'exit' => 255 }
        if $method eq '';

    my %o = (
        'input' => $p->{'input'},
        'eof'   => $p->{'eof'} // ( defined $p->{'input'} ? TRUE : FALSE ),
        'timeout'   => $p->{'timeout'}   // DEFAULT_TIMEOUT,
        'max_bytes' => $p->{'max_bytes'} // DEFAULT_MAX_BYTES,
    );

    my $res
        = $method eq 'io-pty'
        ? _run_io_pty( \@cmd, \%o )
        : _run_script( \@cmd, \%o );
    $res->{'method'} = $method;
    return $res;
}

sub _run_io_pty {
    my ( $cmd, $o ) = @_;
    require IO::Pty;
    my $pty = IO::Pty->new or return { 'error' => "pty : $!", 'exit' => 255 };

    my $pid = fork;
    return { 'error' => "fork : $!", 'exit' => 255 } if !defined $pid;

    if ( $pid == 0 ) {
        ## child : own session
        ## [ make_slave_controlling_terminal runs setsid ], the pty slave
        ## becomes the controlling terminal
        $pty->make_slave_controlling_terminal;
        my $slave = $pty->slave;
        close $pty;
        open STDIN,  '<&', $slave or POSIX::_exit(127);
        open STDOUT, '>&', $slave or POSIX::_exit(127);
        open STDERR, '>&', $slave or POSIX::_exit(127);
        close $slave if fileno($slave) > 2;
        { exec { $cmd->[0] } @$cmd; }
        print STDERR "exec $cmd->[0] : $!\n";
        POSIX::_exit(127);
    }

    $pty->close_slave;
    $pty->blocking(0);
    return _collect( $pid, $pty, $pty, $o );
}

sub _run_script {
    my ( $cmd, $o ) = @_;
    my $line = join ' ', map { _shell_quote($_) } @$cmd;

    pipe my $in_r, my $in_w
        or return { 'error' => "pipe : $!", 'exit' => 255 };
    pipe my $out_r, my $out_w
        or return { 'error' => "pipe : $!", 'exit' => 255 };

    my $pid = fork;
    return { 'error' => "fork : $!", 'exit' => 255 } if !defined $pid;

    if ( $pid == 0 ) {
        setsid();
        close $in_w;
        close $out_r;
        open STDIN,  '<&', $in_r  or POSIX::_exit(127);
        open STDOUT, '>&', $out_w or POSIX::_exit(127);
        open STDERR, '>&', $out_w or POSIX::_exit(127);
        { exec 'script', '-q', '-e', '-c', $line, '/dev/null'; }
        POSIX::_exit(127);
    }
    close $in_r;
    close $out_w;
    $out_r->blocking(0);
    return _collect( $pid, $in_w, $out_r, $o );
}

## feed input, read until eof \ timeout \ byte cap, reap, return the result
sub _collect {
    my ( $pid, $wfh, $rfh, $o ) = @_;
    my $deadline = time + $o->{'timeout'};
    my %r = ( 'output' => '', 'timed_out' => FALSE, 'truncated' => FALSE );

    if ( defined $o->{'input'} ) {
        syswrite $wfh, $o->{'input'};
    }
    if ( $o->{'eof'} ) {
        ## ctrl-d on a pty \ close the pipe for script
        if ( $wfh == $rfh ) { syswrite $wfh, "\x04" }
        else                { close $wfh }
    }

    my $sel = IO::Select->new($rfh);
    my $status;
    while (TRUE) {
        my $left = $deadline - time;
        if ( $left <= 0 ) { $r{'timed_out'} = TRUE; last }
        if ( $sel->can_read($left) ) {
            my $n = sysread $rfh, my $buf, READ_CHUNK;
            last if !$n;    ## eof \ EIO when the slave side is gone
            my $room = $o->{'max_bytes'} - length $r{'output'};
            if ( length $buf > $room ) {
                $r{'output'} .= substr $buf, 0, $room;
                $r{'truncated'} = TRUE;
                last;
            }
            $r{'output'} .= $buf;
        }
        if ( waitpid( $pid, WNOHANG ) == $pid ) {
            $status = $?;
            ## drain what is left
            while ( $sel->can_read(0) ) {
                my $n = sysread $rfh, my $buf, READ_CHUNK;
                last if !$n;
                my $room = $o->{'max_bytes'} - length $r{'output'};
                if ( length $buf > $room ) {
                    $r{'output'} .= substr $buf, 0, $room;
                    $r{'truncated'} = TRUE;
                    last;
                }
                $r{'output'} .= $buf;
            }
            last;
        }
    }

    if ( !defined $status ) {
        if ( $r{'timed_out'} or $r{'truncated'} ) {
            ## kill the whole child group, term first, kill after a short
            ## grace
            kill 'TERM', -$pid;
            my $until = time + KILL_GRACE;
            while ( time < $until ) {
                last
                    if waitpid( $pid, WNOHANG ) == $pid
                    and defined( $status = $? );
                select undef, undef, undef, 0.05;
            }
            if ( !defined $status ) {
                kill 'KILL', -$pid;
                waitpid $pid, 0;
                $status = $?;
            }
        } else {
            waitpid $pid, 0;
            $status = $?;
        }
    }
    close $rfh;

    $r{'signal'} = $status & 127;
    $r{'exit'}   = $r{'signal'} ? 128 + $r{'signal'} : $status >> 8;
    $r{'exit'}   = 124 if $r{'timed_out'};
    return \%r;
}

sub _shell_quote {
    my $s = shift;
    return $s if $s =~ m|\A[\w./=:,+-]+\z|;
    $s =~ s|'|'\\''|g;
    return "'$s'";
}

1;

#,,.,,...,,,,,.,,,..,,,.,,,..,,,.,.,,,,,.,,.,,..,,...,...,,..,,.,,.,,,,.,,...,
#ZGK3GI2VIKCZJXO7ES6TM7ZZINZYPU2PIBCDDUB7UCWHHEFEUWZ7FQVTMUL7S5ETJVP42JYD6VQHK
#\\\|SOLAMVCEJHWJFVAD4AB3MLRPT5GAWEPNKN2XCSNTHWBZJDWJ7J7 \ / AMOS7 \ YOURUM ::
#\[7]JWSYLOXDX3YCTSTURXN7ZOF6MRTN72IVPUW3MCDNJPZWYHJRCEDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
