#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

use Cwd        qw| abs_path |;
use File::Path qw| make_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;

BEGIN {
    my $root
        = abs_path(
        File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir )
        );
    unshift @INC, File::Spec->catdir( $root, 'data', 'lib-path', 'pm' );
    $main::root = $root;
}

use AMOS7::Zenka::Registration qw| check route_declarations |;

my $root = $main::root;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub write_text {
    my ( $path, $text ) = @ARG;
    open my $fh, '>:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    print {$fh} $text;
    close $fh;
}

my $scratch = tempdir( 'p7-route-header-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
make_path( "$scratch/src", "$scratch/cfg/zenki/demo" );
write_text(
    "$scratch/src/demo.dynamic",
    <<'EOF'
## [:< ##

# name = demo.dynamic
# route-send = notify.info coding.tts-render-ready
# route-send+ = *.tts-render-ready

my $command = shift;
$code{'protocol-7.route-send'}->( { 'command' => $command } );

# route-send = ignored.after-code
EOF
);
write_text(
    "$scratch/src/demo.undeclared",
    <<'EOF'
## [:< ##

# name = demo.undeclared

my $command = shift;
$code{'protocol-7.route-send'}->( { 'command' => $command } );
EOF
);

my ( $outgoing, undef, $warnings, $dynamic )
    = route_declarations( $scratch, 'demo' );
ok( ( join ' ', @$outgoing ) eq 'coding.tts-render-ready notify.info',
    'header and continuation add exact outgoing routes'
);
ok( ( grep { $ARG eq qw| ignored.after-code | } @$outgoing ) == 0,
    'route headers are read only before module code'
);
ok( ( grep { $ARG eq qw| *.tts-render-ready | } @$outgoing ) == 0,
    'a declaration pattern never becomes an outgoing grant'
);
ok( ( join ' ', @$warnings )
        =~ m{route-send pattern needs grant decision : \*\.tts-render-ready \[ src/demo\.dynamic \]},
    'a declaration pattern is reported for a grant decision'
);
ok( ( join ' ', @$dynamic ) eq
        'unresolved route-send command in src/demo.undeclared',
    'a declaration resolves only its own dynamic module'
);

my ( $tts_outgoing, undef, $tts_warnings, $tts_dynamic )
    = route_declarations( $root, 'tts' );
my %tts_command = map { $ARG => 1 } @$tts_outgoing;
ok( ( join ' ', @$tts_dynamic ) eq '',
    'all six tts dynamic route-send gaps are resolved' );
ok(
    (   !grep { not $tts_command{$ARG} }
            qw| invoke.generate lm-vision.analyze_image notify.avatar viewer.avatar
            notify.warn notify.info coding.tts-render-ready mcp.tts-render-ready |
    ),
    'the six tts headers declare every exact target'
);
ok( ( grep { $ARG eq qw| *.tts-render-ready | } @$tts_outgoing ) == 0,
    'the tts requester pattern stays out of outgoing grants'
);
ok( ( join ' ', @$tts_warnings ) =~ m{\*\.tts-render-ready},
    'check discovery retains the tts requester pattern warning'
);

my $plan = check( 'tts', { 'root' => $root } );
my ($access_place)
    = grep { $ARG->{'id'} eq 'cube access' } $plan->{'places'}->@*;
my @access_gaps = $access_place->{'gaps'}->@*;
ok( ( grep {m|unresolved route-send command|} @access_gaps ) == 0,
    'check tts has no unresolved route-send access gap'
);
ok( ( grep {m|\Q*.tts-render-ready\E|} @access_gaps ) == 0,
    'check tts does not request a wildcard access grant'
);
ok( ( join ' ', @access_gaps )
        =~ m|access\.cmd\.usr\.tts lacks viewer\.avatar|,
    'the deliberately ungranted viewer target remains an exact gap'
);
my $access_diff = join '', map { $ARG->{'diff'} }
    grep { $ARG->{'relative'} eq qw| cfg/zenki/cube/access.zenki | }
    $plan->{'changes'}->@*;
ok( $access_diff !~ m|\Q*.tts-render-ready\E|,
    'the proposed access diff contains no wildcard grant'
);

say "\npassed $pass failed $fail";
exit( $fail ? 1 : 0 );

#,,..,.,.,.,.,..,,,,,,,,,,...,,,.,.,,,..,,...,..,,...,...,,..,..,,.,,,,..,,,.,
#MDRKPWS76WZGDUCOOZ5IEDO33ZH26OOII4JCJTU7H43T3XKSNILHJXBNVV75A5T4LSPL6TFWBZYW6
#\\\|MSDT3Q73ETBZ2GUM77FO4FRLUOVYEQCGXJYZYZFCZASKQQ2VWCM \ / AMOS7 \ YOURUM ::
#\[7]UMSFLR2AOB2GG73YCWXU753U7M5Q5RUXQDJW2OGVT3Q7XWZ4MCCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
