#!/usr/bin/env perl
use v5.32;

BEGIN {
    $SIG{__DIE__} = sub { require Carp; Carp::confess(@_) }
        if $ENV{T_TRACE};
}
use strict;
use English;
use warnings;

## usage derived week : month history, rolling 7 days, weekly budget,      ##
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
my $tmp = tempdir( 'usage-week-XXXXXX', 'TMPDIR' => 1, 'CLEANUP' => 1 );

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

## the pace and watch steps are not under test here ##
my %plan_pace;
load_module($ARG) for qw|
    usage.signal.raise usage.anomaly.cfg usage.anomaly.seen usage.anomaly.state
    usage.anomaly.save usage.anomaly.raise usage.anomaly.observe
    usage.anomaly.drift usage.anomaly.recent usage.format.plan
    usage.pace.state usage.pace.observe
    usage.week.mode usage.week.state usage.week.save usage.week.record
    usage.week.derive usage.week.apply
    |;

my $H = 3600;
my $D = 86400;
my $mo_reset;    ## unix epoch of the month reset ##

sub rows {
    my ( $mo, $seven, $five ) = @ARG;
    my @r;
    push @r,
        {
        'window'      => 'mo',
        'used_pct'    => $mo,
        'reset_epoch' => $mo_reset,
        'resets_in'   => $mo_reset - $fake_unix
        }
        if defined $mo;
    push @r,
        {
        'window'      => '7d',
        'used_pct'    => $seven,
        'reset_epoch' => $fake_unix + 5 * $D,
        'resets_in'   => 5 * $D
        }
        if defined $seven;
    push @r,
        {
        'window'      => '5h',
        'used_pct'    => $five // 0,
        'reset_epoch' => $fake_unix + 2 * $H,
        'resets_in'   => 2 * $H
        };
    return { 'rows' => \@r };
}

sub apply {
    my ( $p, $res ) = @ARG;
    $code{'usage.anomaly.observe'}->( $p, $res );
    $code{'usage.week.apply'}->( $p, $res );
    return $res;
}

sub restart {
    delete $data{'usage'}{'anomaly'}{'records'};
    delete $data{'usage'}{'week'}{'records'};
    delete $data{'usage'}{'pace'}{'records'};
}

sub row7 {
    ( grep { $ARG->{'window'} eq '7d' } @{ shift->{'rows'} } )
}

## mode : defaults and cfg ##
ok( $code{'usage.week.mode'}->('kimi') eq 'derived',
    'mode : kimi derived by default' );
ok( $code{'usage.week.mode'}->('claude') eq 'provider',
    'mode : claude provider by default' );
$data{'usage'}{'cfg'}{'provider'}{'claude'}{'week'} = 'derived';
ok( $code{'usage.week.mode'}->('claude') eq 'derived',
    'mode : cfg usage.cfg.provider.claude.week'
);
$data{'usage'}{'cfg'}{'provider'}{'claude'}{'week'} = 'provider';
$data{'usage'}{'cfg'}{'provider'}{'kimi'}{'week'}   = 'provider';
ok( $code{'usage.week.mode'}->('kimi') eq 'provider',
    'mode : cfg overrides the kimi default'
);
delete $data{'usage'}{'cfg'}{'provider'}{'kimi'};

## 10 days of kimi readings every 5 min : 1 % of the month per day ##
my $t0 = $fake_unix;
$mo_reset = $t0 + 22 * $D;
my $res;
for ( my $t = 0; $t <= 10 * $D; $t += 300 ) {
    $fake_unix = $t0 + $t;
    $res       = apply( 'kimi', rows( 10 + $t / $D, 0 ) );
}
my $series = $data{'usage'}{'week'}{'records'}{'kimi'};
ok( @{$series} < 400,
    sprintf 'down-sample : %d points for 10 days of 2880 readings',
    scalar @{$series}
);
ok( ( $fake_unix - 1023228000 ) * 4200 - $series->[0]{'at'} <= 8 * $D * 4200,
    'down-sample : nothing older than 8 days'
);
my @recent
    = grep { ( $fake_unix - 1023228000 ) * 4200 - $ARG->{'at'} < $D * 4200 }
    @{$series};
ok( @recent >= 90 && @recent <= 115,
    sprintf 'down-sample : %d points in the last '
        . 'day [ a step of 13 min, 5 min readings ]',
    scalar @recent
);
my @w = row7($res);
ok( @w == 1 && $w[0]{'derived'},
    'apply : one 7d row, derived, the provider row gone' );
ok( abs( $w[0]{'used_mo'} - 7 ) < 0.05,
    "derive : 7 % of the month in 7 days [ $w[0]{'used_mo'} ]" );
my $weeks  = ( $mo_reset - $fake_unix ) / ( 7 * $D );
my $budget = ( 100 - 20 ) / $weeks;
ok( abs( $w[0]{'budget_mo'} - $budget ) < 0.05,
    sprintf 'derive : budget = rest / weeks left [ %.2f ]', $budget );
ok( abs( $w[0]{'used_pct'} - 100 * 7 / ( 7 + $budget ) ) < 0.05,
    'derive : used_pct against used + budget' );
ok( grep( { $ARG->{'window'} eq '5h' } @{ $res->{'rows'} } ) == 1,
    'apply : the 5h row stays' );

## restart : the series is read back ##
my $n = @{$series};
restart();
my $back = $code{'usage.week.state'}->()->{'kimi'};
ok( @{$back} == $n, 'restart : series read back from week-history.cfg' );
$res = apply( 'kimi', rows( 20, 0 ) );
@w   = row7($res);
ok( abs( $w[0]{'used_mo'} - 7 ) < 0.05,
    'restart : the derived week unchanged'
);

## fractional last week : the whole rest is the budget ##
$mo_reset = $fake_unix + 3 * $D;
$res      = apply( 'kimi', rows( 20, 0 ) );
@w        = row7($res);
ok( abs( $w[0]{'budget_mo'} - 80 ) < 0.05,
    'derive : last week fractional, budget = month rest' );
ok( $w[0]{'resets_in'} == 3 * $D,
    'derive : resets_in capped by the month reset' );

## the month reset : the fall counts the new value, not a negative ##
$fake_unix += 3 * $D + 600;
$mo_reset = $fake_unix + 30 * $D;
$res      = apply( 'kimi', rows( 0.5, 0 ) );
$fake_unix += 600;
$res = apply( 'kimi', rows( 1.0, 0 ) );
@w   = row7($res);
ok( $w[0]{'used_mo'} > 1 && $w[0]{'used_mo'} < 7,
    "month reset : rises before plus the new month [ $w[0]{'used_mo'} ]" );

## plan : the 7d line marked derived, shares from it ##
my $plan = $code{'usage.format.plan'}->(
    {   'order'   => ['kimi'],
        'results' => { 'kimi' => { 'ok' => 1, 'result' => $res } },
        'now'     => $fake_unix
    }
);
ok( $plan =~ m|7d  :\s+[\d.]+ % left : derived, rolling 7 days|,
    'plan : 7d line marked derived' );
ok( $plan =~ m|of the month used in 7 days|,
    'plan : month used and budget line'
);
ok( $plan =~ m|share per 5h window|,
    'plan : shares run on the derived week' );
ok( $plan !~ m| ; |, 'plan : no semicolon separators' );

## pace : a falling derived percent starts no new record inside a 5h window ##
$code{'usage.pace.observe'}->( 'kimi', $res );
my $start = $data{'usage'}{'pace'}{'records'}{'kimi'}{'start'};
my %low   = %{$res};
my @r2    = map {
    { %{$ARG} }
} @{ $res->{'rows'} };
$_->{'used_pct'} = 0.1 foreach grep { $ARG->{'window'} eq '7d' } @r2;
$code{'usage.pace.observe'}->( 'kimi', { 'rows' => \@r2 } );
ok( $data{'usage'}{'pace'}{'records'}{'kimi'}{'start'} == $start,
    'pace : derived fall is no week reset' );

## week-dropped : provider mode, 7d resets early next to a month row ##
$mo_reset = $fake_unix + 20 * $D;
@sent     = ();
apply( 'claude', rows( 30, 40 ) );
$fake_unix += 300;
my $r = apply( 'claude', rows( 30.2, 0 ) );
ok( ( row7($r) )[0]{'derived'} ? 0 : 1,
    'week-dropped : provider mode keeps the provider row' );
ok( scalar( grep {m|kind=week-dropped|} @sent ), 'week-dropped : raised' );
@sent = ();
$fake_unix += 300;
apply( 'claude', rows( 30.4, 0 ) );
ok( !grep( {m|kind=week-dropped|} @sent ), 'week-dropped : only once' );
@sent = ();
apply( 'other', rows( undef, 40 ) );
$fake_unix += 300;
apply( 'other', rows( undef, 0 ) );
ok( !grep( {m|week-dropped|} @sent ),
    'week-dropped : not without a month row'
);

say "\n$pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,.,,,,,,,,,,,.,,,,,.,.,,,,,.,...,,,.,...,..,,...,...,.,.,.,.,.,.,,..,..,,
#MJ6LXAJ25NBGJM2DOEDMIV2AF7EXOT6T523FODYJGMBSFSIKXLGTCJ7UOAAO6IDVARDFK2BADXJUI
#\\\|VLOLQ7XB3FWCHQE6BAJ7FGTBJJNOGTZVQIR6HTVHF6MAN46FFOG \ / AMOS7 \ YOURUM ::
#\[7]G7HM56UNJKETNRSRHAFMFNJTRWE6O7ZTFMEMTMH5UVR3XB7VICAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
