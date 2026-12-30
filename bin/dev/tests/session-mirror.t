#!/usr/bin/env perl

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

## claude sessions between two hosts : who is ahead, what stays untouched ##

use Test::More;
use FindBin    qw| $RealBin |;
use File::Path qw| make_path |;
use File::Temp qw| tempdir |;

my $box  = tempdir( 'CLEANUP' => 1 );
my $tool = "$RealBin/../../session-mirror";
my $near = "$box/near/.claude/projects/-work-near";
my $far  = "$box/far/.claude/projects/-work-far";
make_path( $near, "$box/work/far/bin",
    map {"$box/$ARG/.claude/sessions"} qw| near far | );

sub put {
    my ( $path, $text, $time ) = @ARG;
    make_path( $path =~ s|/[^/]+\z||r );
    open( my $fh, '>', $path ) or die "$path : $OS_ERROR";
    print {$fh} $text;
    close $fh;
    utime $time, $time, $path if $time;
}

sub get {
    open( my $fh, '<', shift ) or return undef;
    local $INPUT_RECORD_SEPARATOR = undef;
    return scalar <$fh>;
}
put( "$box/ssh", <<"SCRIPT" );
#!/bin/sh
while [ \$# -gt 0 ]; do
  case "\$1" in -o) shift 2;; -*) shift;; *) break;; esac
done
shift
export P7_SESSION_HOME=$box/far P7_SESSION_PROJECT=/work/far
exec "\$@"
SCRIPT
chmod 0755, "$box/ssh";
symlink $tool, "$box/work/far/bin/session-mirror";

sub mirror {
    local $ENV{'P7_SESSION_HOME'}    = "$box/near";
    local $ENV{'P7_SESSION_PROJECT'} = '/work/near';
    local $ENV{'P7_SESSION_SSH'}     = "$box/ssh";
    my $out = qx|$tool @ARG far:$box/work/far 2>&1|;
    return ( $CHILD_ERROR >> 8, $out );
}
my $id    = sub { sprintf '%08x-0000-0000-0000-000000000000', shift };
my $start = qq|{"type":"user","entrypoint":"cli"}\n|;
my $say   = sub {qq|{"type":"assistant","text":"$_[0]"}\n|};
my $exit  = qq|{"type":"cost-state"}\n{"type":"bridge-session"}\n|;

put( "$near/" . $id->(1) . '.jsonl',              "${start}one\n" );
put( "$near/" . $id->(1) . '/tool-results/a.txt', "result\n" );
put( "$far/" . $id->(2) . '.jsonl',               "${start}two\n" );
put( "$near/" . $id->(3) . '.jsonl',
    qq|{"type":"user","entrypoint":"sdk-cli"}\n| );
put( "$near/" . $id->(4) . '.jsonl',
    qq|{"type":"mode","entrypoint":"cli"}\n| );

my ( $rc, $out ) = mirror('-try');
like( $out, qr|sent 1 : fetched 1 : same 0|, 'a try names both' );
ok( !-e "$far/" . $id->(1) . '.jsonl', 'and changes nothing' );
( $rc, $out ) = mirror();
is( $rc,                                   0, 'a run' ) or diag $out;
is( get( "$far/" . $id->(1) . '.jsonl' ),  "${start}one\n", 'sent' );
is( get( "$near/" . $id->(2) . '.jsonl' ), "${start}two\n", 'fetched' );
is( get( "$far/" . $id->(1) . '/tool-results/a.txt' ),
    "result\n", 'with the files beside it' );
ok( !-e "$far/" . $id->(3) . '.jsonl', 'a dispatched run stays' );
ok( !-e "$far/" . $id->(4) . '.jsonl', 'one without a message stays' );
is( ( stat( "$far/" . $id->(1) . '.jsonl' ) )[2] & 07777,
    0600, 'readable for the user only' );
( $rc, $out ) = mirror();
like( $out, qr|sent 0 : fetched 0 : same 2|, 'nothing left to do' );

## continued there, then here ##
my $one = "${start}one\n";
put( "$far/" . $id->(1) . '.jsonl', $one . $say->('far') );
( $rc, $out ) = mirror();
is( get( "$near/" . $id->(1) . '.jsonl' ),
    $one . $say->('far'),
    'continued there : fetched'
);
put( "$near/" . $id->(1) . '.jsonl', $one . $say->('far') . $say->('near') );
( $rc, $out ) = mirror();
is( get( "$far/" . $id->(1) . '.jsonl' ),
    $one . $say->('far') . $say->('near'),
    'continued here : sent'
);

## only closed here after the copy, continued there ##
put( "$near/" . $id->(1) . '.jsonl', $one . $exit x 9 );
put( "$far/" . $id->(1) . '.jsonl',  $one . $say->('far') );
( $rc, $out ) = mirror();
is( $rc, 0, 'state written on exit is no message' ) or diag $out;
is( get( "$near/" . $id->(1) . '.jsonl' ),
    $one . $say->('far'),
    'the side with more messages wins'
);
put( "$near/" . $id->(1) . '.jsonl', $one . $say->('far') . $exit );
( $rc, $out ) = mirror();
like( $out, qr|sent 0 : fetched 0 : same 2|, 'the same messages : same' );

## continued on both ##
my $two = "${start}two\n";
put( "$near/" . $id->(2) . '.jsonl', $two . $say->('near, longer') );
put( "$far/" . $id->(2) . '.jsonl',  $two . $say->('far') );
( $rc, $out ) = mirror();
is( $rc, 1, 'apart is an error' );
like( $out, qr|apart   ${\$id->(2)}|, 'and named' );
is( get( "$near/" . $id->(2) . '.jsonl' ),
    $two . $say->('near, longer'),
    'here kept'
);
is( get( "$far/" . $id->(2) . '.jsonl' ),
    $two . $say->('far'), 'there kept' );

## open ones stay ##
foreach my $side (qw| near far |) {
    my $file = "$box/$side/.claude/sessions/1.json";
    put( $file, qq|{"pid":$PID,"sessionId":"${\$id->(1)}"}| );
    put( "$near/" . $id->(1) . '.jsonl', "${start}one\nfar\nnear\n$side\n" );
    ( $rc, $out ) = mirror();
    like( $out, qr|open    ${\$id->(1)}|, "open on $side : left alone" );
    unlike( get( "$far/" . $id->(1) . '.jsonl' ),
        qr|$side\n\z|a, 'unchanged' )
        if $side eq 'far';
    unlink $file;
}
## another version there : nothing may look missing and be overwritten ##
{
    my $before = get( "$far/" . $id->(1) . '.jsonl' );
    unlink "$box/work/far/bin/session-mirror";
    put( "$box/work/far/bin/session-mirror",
              "#!/bin/sh\necho dir $far\necho session "
            . $id->(1)
            . " 1 2 0 new\n" );
    chmod 0755, "$box/work/far/bin/session-mirror";
    ( $rc, $out ) = mirror();
    ok( $rc != 0 && $out =~ m|another version|,
        'another version is refused' );
    is( get( "$far/" . $id->(1) . '.jsonl' ), $before, 'and nothing sent' );
}
( $rc, $out ) = mirror('extra');
is( $rc, 2, 'a wrong call shows the usage' );
done_testing();

#,,.,,,.,,,.,,..,,..,,,..,,..,,,.,,.,,.,.,,,,,..,,...,...,.,.,..,,,,.,,,.,,..,
#MVHIO3RAJUMXAEVN2WJJOPQSO5NI3FSLBEMJHZYKNRJKIH2L4ND26RQPVL2MYQZJ24BLPHNCXZY7M
#\\\|GCJP65OI6AHMDWFVNKGEPFNUCHZMY3UNR5VEJPJTOA2NXHL4BFK \ / AMOS7 \ YOURUM ::
#\[7]X7ISILUAXOUUFLGCCLZAX3TPMM7ONOIEA6WQ7U6CXRXDCG67TABI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
