#!/usr/bin/perl
## [:< ##

## tests for AMOS7::PTY \ bin/dev/pty-exec : tty seen, input fed, timeout,
## byte cap, exit code passed on -- both methods when present

use v5.32.0;
use strict;
use warnings;
use FindBin;
BEGIN { unshift @INC, "$FindBin::Bin/../../../data/lib-path/pm" }
use Test::More;
use AMOS7::PTY;

my $tty_probe = 'print -t STDIN ? "in=yes " : "in=no "; '
    . 'print -t STDOUT ? "out=yes\n" : "out=no\n"';

## without the helper : no tty
my $plain = qx{ $^X -e '$tty_probe' </dev/null | cat };
like $plain, qr/in=no out=no/, 'no tty without the helper';

my @methods = grep { AMOS7::PTY::method() eq 'io-pty' || $_ eq 'script' }
    qw| io-pty script |;
@methods = grep { $_ ne 'script' || -x '/usr/bin/script' || -x '/bin/script' }
    @methods;

for my $m (@methods) {
    my $r = AMOS7::PTY::run(
        { 'command' => [ $^X, '-e', $tty_probe ], 'method' => $m } );
    like $r->{'output'}, qr/in=yes out=yes/,
        "$m : stdin and stdout are a tty";
    is $r->{'exit'}, 0, "$m : exit 0";

    $r = AMOS7::PTY::run(
        {   'command' =>
                [ $^X, '-e', 'print -t STDERR ? "err=yes" : "err=no"' ],
            'method' => $m
        }
    );
    like $r->{'output'}, qr/err=yes/, "$m : stderr is a tty";

    $r = AMOS7::PTY::run(
        {   'command' => [
                $^X, '-e', 'my $l = <STDIN>; chomp $l; print "got [$l]\n"'
            ],
            'input'  => "kitten\n",
            'method' => $m
        }
    );
    like $r->{'output'}, qr/got \[kitten\r?\]/, "$m : input fed";

    $r = AMOS7::PTY::run(
        { 'command' => [ $^X, '-e', 'exit 7' ], 'method' => $m } );
    is $r->{'exit'}, 7, "$m : exit code passed on";

    my $t0 = time;
    $r = AMOS7::PTY::run(
        { 'command' => [ 'sleep', '30' ], 'timeout' => 1, 'method' => $m } );
    ok $r->{'timed_out'}, "$m : timeout flagged";
    is $r->{'exit'}, 124, "$m : timeout exit 124";
    cmp_ok time - $t0, '<', 5, "$m : timeout bounded";

    $r = AMOS7::PTY::run(
        { 'command' => ['yes'], 'max_bytes' => 377, 'method' => $m } );
    ok $r->{'truncated'}, "$m : byte cap flagged";
    is length $r->{'output'}, 377, "$m : output capped at 377 bytes";
}

## front end passes the exit code on
my $fe = "$FindBin::Bin/../pty-exec";
system $fe, '-quiet', '--', $^X, '-e', 'exit 5';
is $? >> 8, 5, 'pty-exec passes the exit code on';

## -plain : the console engine strips the escapes, pty line ends become \n ##
my $coloured
    = qx{$fe -quiet -- $^X -e 'print "\e[1;38;2;9;9;200mblue\e[0m line\n"'};
like $coloured, qr{\e\[}, 'without -plain the escapes stay';
my $plain_out
    = qx{$fe -quiet -plain -- $^X -e 'print "\e[1;38;2;9;9;200mblue\e[0m line\n"'};
is $plain_out, "blue line\n", '-plain : no escapes, \\r\\n as \\n';

done_testing;

#,,.,,.,.,,.,,,,.,,.,,,,,,,..,,..,,..,,,,,...,..,,...,...,.,.,.,,,,..,,..,,.,,
#ONPXLGSBX3Z36LKBW3DOLGZ4QLQQZ3PDFLTOZEETEHUH4BNL5WEMIKEPLCURAZFPBXMWF4W7QYUKW
#\\\|MXZYZA7QIPTTRKJ7OS4HIIQMIXP3UGJZYDPFNQ3XITCVAKOX3U4 \ / AMOS7 \ YOURUM ::
#\[7]GETDUN3K4IO5DKQV6M76JIRMQJGXDG3OXF4NVNH744D33CTKSYBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
