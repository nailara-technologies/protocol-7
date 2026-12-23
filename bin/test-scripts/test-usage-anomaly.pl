#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## usage anomalies : early-reset, missed-reset, jump, non-monotonic,       ##
## display-drift, raised once, the native log, the usage.plan line and     ##
## usage.reference. compiles the real src modules -- no zenka started, no  ##
## cube, no provider : the command sender, ntime and the zenka dir are     ##
## stubs, readings are injected by hand, a restart clears memory and reads ##
## the files back.                                                         ##

use File::Spec;
use File::Temp qw| tempdir |;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;

BEGIN {
    my $root = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir(
                $RealBin, File::Spec->updir, File::Spec->updir
            )
        )
    );
    $main::root_path = $root;
    unshift @INC, "$root/data/lib-path/pm";
}

use constant TRUE  => 5;
use constant FALSE => 0;

my $root_path = $main::root_path;

our %data;
our %code;
our $call;

my ( $pass, $fail ) = ( 0, 0 );
$OUTPUT_AUTOFLUSH = 1;

sub ok {
    my ( $cond, $name ) = @ARG;
    if   ($cond) { $pass++; say "ok   - $name" }
    else         { $fail++; say "FAIL - $name" }
    return $cond;
}

## module loading : the same <..> translation the zenka loader does ##

sub translate_code {
    my $code = shift;
    $code =~ s|<\[(\$[A-Za-z]\w*)\]>(?=\s*->)|"\$code{$1}"|eg;
    $code =~ s|<\[(\$[A-Za-z]\w*)\]>|"\$code{$1}->()"|eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $code =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $code;
}

sub compile_source {
    my $src = shift;
    $src =~ s{\n#[^\n]*\z}{\n} while $src =~ m{\n#[,\[\\|:][^\n]*\z};
    my @seg = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $src, -1;
    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $translated = join '', @seg;
    my $sub        = eval "sub { $translated }";
    die "compile error : $EVAL_ERROR" if $EVAL_ERROR;
    return $sub;
}

sub read_file {
    my $path = shift;
    open my $fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $src = <$fh>;
    close $fh;
    return $src;
}

sub load_module {
    my $name = shift;
    $code{$name}
        = compile_source(
        read_file( File::Spec->catfile( $root_path, 'src', $name ) ) );
}

## stubs : log, command sender, ntime, zenka dir ##

my ( @sent, @logged );
our $fake_unix = 1_800_000_000;
my $tmp = tempdir( 'usage-anomaly-XXXXXX', 'TMPDIR' => 1, 'CLEANUP' => 1 );

$code{'base.log'} = sub {
    push @logged, join ' ', grep {defined} @ARG;
    TRUE;
};
$code{'base.logs'} = sub {
    my @a = @ARG;
    shift @a if $a[0] =~ m|\A\d+\z| and @a > 1;
    my $fmt = shift @a;
    push @logged, @a ? sprintf( $fmt, @a ) : $fmt;
    TRUE;
};
$code{'protocol-7.command.send.local'} = sub {
    my $h = shift;
    push @sent, $h->{'command'} . ' | ' . ( $h->{'call_args'}{'args'} // '' );
    TRUE;
};
$code{'base.ntime'} = sub {
    my $p = shift // 0;
    my $u = length($p) >= 9 ? $p : $main::fake_unix;
    return sprintf '%.0f', ( $u - 1023228000 ) * 4200;
};
$code{'file.zenka_dir.load'} = sub {
    my $path = File::Spec->catfile( $tmp, shift );
    return undef if not -f $path;
    my $s = read_file($path);
    return \$s;
};
$code{'file.zenka_dir.write'} = sub {
    my ( $rel, $sref, $mode ) = @ARG;
    open my $fh, ( $mode // '>' ) . ':encoding(UTF-8)',
        File::Spec->catfile( $tmp, $rel )
        or die "cannot write $rel : $OS_ERROR";
    print {$fh} ${$sref};
    close $fh;
    return TRUE;
};

load_module($ARG) for qw|
    usage.signal.raise usage.anomaly.cfg usage.anomaly.seen usage.anomaly.state
    usage.anomaly.save usage.anomaly.raise usage.anomaly.observe
    usage.anomaly.drift usage.anomaly.recent usage.cmd.reference
    usage.format.plan usage.pace.state
    |;

sub read_rows {
    my ( $provider, @rows ) = @ARG;
    @sent = ();
    return $code{'usage.anomaly.observe'}->(
        $provider,
        {   'rows' => [
                map {
                    {   'window'      => $ARG->[0],
                        'used_pct'    => $ARG->[1],
                        'reset_epoch' => $ARG->[2]
                    }
                } @rows
            ]
        }
    );
}

sub restart {
    delete $data{'usage'}{'anomaly'}{'records'};
}

sub signals {
    grep {m|\Acube\.events\.signal \| usage\.anomaly |} @sent;
}

my $H   = 3600;
my $r7d = $fake_unix + 11 * $H;    ## a 7d reset 11 h ahead ##

## baseline, then the kimi glitch : 30 % to 0 % with 11 h left ##
ok( read_rows( 'kimi', [ '7d', 30.5, $r7d ] ) == 0,
    'first reading : baseline only' );
$fake_unix += 900;
ok( read_rows( 'kimi', [ '7d', 30.9, $r7d ] ) == 0, 'small rise : nothing' );
$fake_unix += 900;
ok( read_rows( 'kimi', [ '7d', 0, $r7d ] ) == 1,
    'drop to 0 before the reset : early-reset'
);
my ($sig) = signals();
ok( defined $sig
        && $sig =~ m|kind=early-reset|
        && $sig =~ m|provider=kimi|
        && $sig =~ m|window=7d|
        && $sig =~ m|before=30\.9|
        && $sig =~ m|after=0\.0|,
    'signal usage.anomaly carries kind provider window before after'
);
ok( defined $sig && $sig !~ m|key=|,
    'the signal leaves the internal key out'
);
ok( scalar( grep {m|\Acube\.notify\.info \| 'usage anomaly' |} @sent ) == 1,
    'cube.notify.info sent once [ send.local strips the first segment ]'
);
my $log = read_file("$tmp/anomaly.log");
ok( $log
        =~ m|\A\d+ kind=early-reset provider=kimi window=7d before=30\.9 after=0\.0 resets_at=\d+|m,
    'anomaly.log : ntime first, the fields in order'
);
ok( $log !~ m| ; | && $log !~ m|[{}]|,
    'anomaly.log : no semicolon separators, no json' );
ok( read_rows( 'kimi', [ '7d', 0, $r7d ] ) == 0,
    'the same reading again : nothing'
);

## a restart reads history and raised keys back ##
restart();
ok( read_rows( 'kimi', [ '7d', 0.4, $r7d ] ) == 0,
    'after restart : history restored, no false drop'
);
my $hist = read_file("$tmp/anomaly-history.cfg");
ok( $hist =~ m|^   kimi\.7d\.h0 = \d+ 30\.5 \d+$|m,
    'history in p7 config style' );

## reference : the website figure against the api ##
$call = { 'args' => 'kimi 7d 30.5' };
@sent = ();
my $reply = $code{'usage.cmd.reference'}->();
ok( $reply->{'mode'} eq 'true' && $reply->{'data'} =~ m|display-drift raised|,
    'reference 30.5 vs 0.4 : display-drift'
);
ok( scalar( grep {m|kind=display-drift|} @sent ) == 1,
    'display-drift signal' );
ok( read_rows( 'kimi', [ '7d', 0.5, $r7d ] ) == 0,
    'the same reference : raised once' );
$call  = { 'args' => 'kimi 7d 1' };
$reply = $code{'usage.cmd.reference'}->();
ok( $reply->{'data'} !~ m|drift raised|,
    'reference within tolerance : nothing'
);
$fake_unix += 1800;
ok( read_rows( 'kimi', [ '7d', 9, $r7d ] ) == 0,
    'growth above the reference later : ordinary use, silent' );
$fake_unix += 1200;
$call  = { 'args' => 'kimi 7d 2' };
$reply = $code{'usage.cmd.reference'}->();
ok( scalar( $reply->{'data'} =~ m|compared at the next| ),
    'a stale last reading : the reference waits'
);
$fake_unix += 300;
ok( read_rows( 'kimi', [ '7d', 9.2, $r7d ] ) == 1
        && ( signals() )[0] =~ m|kind=display-drift|,
    'the next reading right after the reference : drift'
);
$call = { 'args' => 'gemini 7d 12' };
ok( scalar(
        $code{'usage.cmd.reference'}->()->{'data'} =~ m|compared at the next|
    ),
    'reference with no reading at all'
);
$fake_unix += 300;
ok( read_rows( 'gemini', [ '7d', 3, $fake_unix + 50 * $H ] ) == 1
        && ( signals() )[0] =~ m|kind=display-drift|,
    'the first reading binds the reference and compares'
);
$fake_unix += 300;
read_rows( 'gemini', [ '7d', 3.1, $fake_unix + 7 * 24 * $H ] );
ok( !grep( {m|kind=display-drift|} signals() )
        && grep( {m|kind=jump|} signals() ),
    'a moved reset time : jump, the reference retires [ no drift ]'
);
$call = { 'args' => 'kimi 7d banana' };
ok( $code{'usage.cmd.reference'}->()->{'mode'} eq 'false',
    'bad percent refused' );
restart();
ok( scalar(
        read_file("$tmp/anomaly-history.cfg")
            =~ m|^   kimi\.7d\.ref = 2 \d+ \d+$|m
    ),
    'reference kept in the history file'
);

## non-monotonic : a fall above noise, below the drop margin ##
my $r5 = $fake_unix + 3 * $H;
read_rows( 'claude', [ '5h', 40, $r5 ] );
$fake_unix += 600;
ok( read_rows( 'claude', [ '5h', 39.5, $r5 ] ) == 0,
    'fall inside noise : nothing' );
$fake_unix += 600;
ok( read_rows( 'claude', [ '5h', 36.5, $r5 ] ) == 1
        && ( signals() )[0] =~ m|kind=non-monotonic|,
    'fall of 3 inside one window : non-monotonic'
);

## jump : the reset time moves an hour, not passed ##
$fake_unix += 600;
ok( read_rows( 'claude', [ '5h', 37, $r5 + $H ] ) == 1
        && ( signals() )[0] =~ m|kind=jump.*moved=60m|,
    'reset time moved 60 min : jump'
);
$fake_unix += 600;
ok( read_rows( 'claude', [ '5h', 37, $r5 + $H + 300 ] ) == 0,
    'a 5 min move : inside tolerance' );

## normal turn : reset passed, new reset later, used near 0 ##
$fake_unix = $r5 + $H + 300 + 120;
ok( read_rows( 'claude', [ '5h', 0, $fake_unix + 5 * $H ] ) == 0,
    'a scheduled reset : nothing' );

## turns of an idle \ unmoved window are silent ##
my $rq = $fake_unix + 600;
read_rows( 'claude', [ '1h', 3, $rq ] );
$fake_unix = $rq + 60;
ok( read_rows( 'claude', [ '1h', 0, $rq ] ) == 0,
    'reset passed, used 0, old reset time : silent'
);
$fake_unix += 60;
ok( read_rows( 'claude', [ '1h', 0, undef ] ) == 0,
    'reset passed, used 0, no reset time : silent'
);
read_rows( 'claude', [ '2h', 0.2, $fake_unix + 2 * $H ] );
$fake_unix += 900;
ok( read_rows( 'claude', [ '2h', 0.2, $fake_unix + 2 * $H ] ) == 0,
    'idle window with a sliding reset time : no jump'
);

## a second row of the same window code is skipped ##
$fake_unix += 60;
ok( read_rows(
        'claude',
        [ '5h', 0.5, $fake_unix + 5 * $H ],
        [ '5h', 90,  $fake_unix + 2 * $H ]
    ) == 0,
    'duplicate window code : the first row only'
);

## missed-reset : reset time 20 min past, not moved, used high ##
my $r7 = $fake_unix + 600;
read_rows( 'claude', [ '7d', 60, $r7 ] );
$fake_unix = $r7 + 20 * 60;
ok( read_rows( 'claude', [ '7d', 61, $r7 ] ) == 1
        && ( signals() )[0] =~ m|kind=missed-reset|,
    'reset time passed, used stays high : missed-reset'
);
$fake_unix += 900;
ok( read_rows( 'claude', [ '7d', 61, $r7 ] ) == 0,
    'missed-reset raised once' );
$fake_unix += 900;
ok( read_rows( 'claude', [ '7d', 61, $r7 + 1 ] ) == 0,
    'missed-reset : a 1 s jitter of the reset time is the same reset' );
restart();
$fake_unix += 900;
ok( read_rows( 'claude', [ '7d', 61, $r7 - 1 ] ) == 0,
    'missed-reset : still once after a restart'
);

## usage.plan line while recent ##
my $plan = $code{'usage.format.plan'}->(
    {   'order'   => ['kimi'],
        'results' => {
            'kimi' => {
                'ok'     => TRUE,
                'result' => {
                    'rows' => [
                        {   'window'    => '7d',
                            'used_pct'  => 0.5,
                            'resets_in' => 3 * $H
                        }
                    ]
                }
            }
        }
    }
);
ok( $plan =~ m|^ : anomaly : early-reset 7d \d|m,
    'usage.plan shows the early-reset line'
);
ok( $plan =~ m|^ : anomaly : display-drift 7d|m,
    'usage.plan shows the display-drift line'
);
$fake_unix += 800 * 60;
$plan = $code{'usage.format.plan'}->(
    {   'order'   => ['kimi'],
        'results' => {
            'kimi' => {
                'ok'     => TRUE,
                'result' => {
                    'rows' => [
                        {   'window'    => '7d',
                            'used_pct'  => 0.5,
                            'resets_in' => 3 * $H
                        }
                    ]
                }
            }
        }
    }
);
ok( $plan !~ m|anomaly|, 'an old anomaly leaves usage.plan' );

ok( !grep( {m| ; |} @logged ), 'no semicolon separators in log text' );

say "\n$pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,.,.,,.,,.,,,..,,.,.,..,,..,,..,,,,,,.,.,..,,...,...,...,,.,,,,.,...,,.,,
#T57PJOGUVNRTKSTHSOSW66ABQ6NKV6XER3DNXCMFNLDWZBH4LFTS4PSOOMXLYIRFGVJSCW3GQV55K
#\\\|5CEZ575BDWFNO2Y6L7C5XZLFNQVTXSWKGB4TG5AJSKKZ355LDBB \ / AMOS7 \ YOURUM ::
#\[7]GRPO2XL42R4P7MX6DB35ENOYMBXUURBKJJZHXTGVYXH4A7K2B6AA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
