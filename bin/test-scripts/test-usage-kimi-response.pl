#!/usr/bin/env perl
use v5.32;
use strict;
use English;

## kimi /usages response : the 2026-12-23 live payload [ usage = 7d, limits ##
## = 5h, usages with real ratios incl. the monthly limit ] parses to 7d \   ##
## 5h \ mo rows, the 2026-09 placeholder guard holds, usage.plan shows the  ##
## month horizon, usage.watch takes one row per window code.  compiles the  ##
## real src modules -- no zenka, no cube, no network : the decoded payload  ##
## is handed in through a format.json.decode stub                           ##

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
        read_file( File::Spec->catfile( $root_path, q{src}, $name ) ) );
}

## stubs ##
my ( @logged, @signals, $payload );
$code{'base.logs'}             = sub { push @logged, "@ARG"; TRUE };
$code{'format.json.decode'}    = sub {$payload};
$code{'usage.format.duration'} = sub { ( shift // 0 ) . 's' };
$code{'usage.pace.state'}      = sub { {} };
$code{'usage.anomaly.recent'}  = sub { () };
$code{'usage.watch.arm'}       = sub {TRUE};
$code{'usage.signal.raise'}    = sub { push @signals, $ARG[0]; TRUE };
require Time::Local;

load_module($ARG) for qw| plugin.usage.kimi.handler.response
    usage.format.plan usage.watch.observe usage.watch.thresholds |;

my $now = time;
my $iso = sub {
    my @t = gmtime( $now + shift );
    sprintf '%04d-%02d-%02dT%02d:%02d:%02dZ', $t[5] + 1900, $t[4] + 1,
        @t[ 3, 2, 1, 0 ];
};

sub run_payload {
    $payload = shift;
    my $got;
    $code{'test.on_result'} = sub { $got = shift };
    $data{'usage'}{'provider'}{'kimi'}{'pending'}{'r1'}
        = { 'on_result' => 'test.on_result', 'started' => time };
    $code{'plugin.usage.kimi.handler.response'}
        ->( { 'ok' => 1, 'body' => 'x', 'params' => { 'req_id' => 'r1' } } );
    return $got;
}

## the live 2026-12-23 payload ##
my $live = {
    'usage' => {
        'limit'     => 100,
        'remaining' => 100,
        'resetTime' => $iso->( 5 * 86400 )
    },
    'limits' => [
        {   'window' =>
                { 'duration' => 300, 'timeUnit' => 'TIME_UNIT_MINUTE' },
            'detail' => {
                'limit'     => 100,
                'remaining' => 95,
                'resetTime' => $iso->(9000)
            }
        }
    ],
    'usages' => {
        'limit_5h' =>
            { 'used_ratio' => 0.0494, 'reset_time' => $iso->(9000) },
        'limit_month_code' =>
            { 'used_ratio' => 0.3081, 'reset_time' => $iso->( 22 * 86400 ) },
        'limit_month_total' =>
            { 'used_ratio' => 0.3081, 'reset_time' => $iso->( 22 * 86400 ) },
    },
};
my $r = run_payload($live);
ok( $r && $r->{'ok'}, 'live payload parses' );
my @rows = @{ $r->{'result'}{'rows'} // [] };
my %by   = map { $_->{'label'} => $_ } @rows;
ok( @rows == 4, 'four rows : 7d, 5h, month code, month total' );
ok( ( grep { ( $_->{'window'} // '' ) eq '5h' } @rows ) == 1,
    'limit_5h is covered by the limits row, not added twice'
);
ok( ( $by{'month total'}{'window'} // '' ) eq 'mo', 'month total = mo' );
ok( ( $by{'month code'}{'window'}  // '' ) eq 'mo', 'month code = mo' );
ok( abs( $by{'month total'}{'used_pct'} - 30.81 ) < 0.001,
    'month used_pct = 100 * used_ratio' );
ok( abs( $by{'month total'}{'resets_in'} - 22 * 86400 ) <= 2,
    'month reset from reset_time' );

## the 2026-09 placeholder payload : zero ratios next to real rows add ##
## nothing                                                             ##
my %old = %$live;
$old{'usages'} = { map { $_ => { 'used_ratio' => 0 } }
        qw| limit_5h limit_month_code limit_month_total | };
$r = run_payload( \%old );
ok( @{ $r->{'result'}{'rows'} } == 2, 'zero placeholders add no rows' );

## usages alone still parses [ the old compact schema ] ##
$r = run_payload( { 'usages' => { 'limit_5h' => { 'used_ratio' => 0.5 } } } );
ok( $r->{'ok'}
        && @{ $r->{'result'}{'rows'} } == 1
        && $r->{'result'}{'rows'}[0]{'window'} eq '5h',
    'usages-only payload : 5h row'
);

## usage.plan : the month window and its horizon ##
$r = run_payload($live);
my $plan = $code{'usage.format.plan'}->(
    {   'order'   => ['kimi'],
        'now'     => $now,
        'results' => { 'kimi' => $r }
    }
);
ok( scalar $plan =~ m{: mo  :\s+69\.2 % left}, 'plan lists the mo window' );
ok( scalar $plan =~ m{weeks before the month reset : 3\.1},
    'plan month weeks' );
ok( scalar $plan =~ m{share per week : 22\.0 % of the month},
    'plan month share' );
ok( scalar $plan =~ m{share per 5h window}, 'plan 7d shares still there' );

## usage.watch : one row per window code, no false crossings ##
$code{'usage.watch.observe'}->( 'kimi', $r->{'result'} );
my %m = %{ $r->{'result'} };
$m{'rows'} = [
    map {
        {%$_}
    } @rows
];
$_->{'label'} eq 'month total' and $_->{'used_pct'} = 99 for $m{'rows'}->@*;
@signals = ();
$code{'usage.watch.observe'}->( 'kimi', \%m );
ok( !@signals,
    'a second mo row [ month total ] raises no threshold crossing' );

say "\n$pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,,.,,..,.,,,,,.,..,,,,.,,,.,,..,..,,..,,.,.,..,,...,..,,...,...,..,,..,,,..,
#RV5IFQ5NC7BKUKRLGQHW7IGFGUCTK4YYLZTXUNZF57LMTOQG56PTHH2GKWHDWMYKXIQKDDNB5U5DC
#\\\|CTUDLPIZVM2LXJW726AOAFK6UD6KCHRGB2BOTCY5P67ED6DXS7S \ / AMOS7 \ YOURUM ::
#\[7]HTB36QXOTKSUDHFHRSSQ6GXKP37QWB7OZPFV4HSP76XDCT5OQECI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
