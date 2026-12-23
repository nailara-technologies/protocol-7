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
write_text(
    "$scratch/src/demo.data",
    <<'EOF'
## [:< ##

# name = demo.data

my $cmd = shift;
my $subscription = { 'command' => $cmd };
EOF
);
write_text(
    "$scratch/src/demo.defaults",
    <<'EOF'
## [:< ##

# name = demo.defaults

<demo.cfg.notify_command> //= qw| notify.configured |;
EOF
);
write_text(
    "$scratch/src/demo.configured",
    <<'EOF'
## [:< ##

# name = demo.configured

$code{'protocol-7.route-send'}->(
    { 'command' => <demo.cfg.notify_command> }
);
EOF
);

my ( $outgoing, undef, $warnings, $dynamic )
    = route_declarations( $scratch, 'demo' );
ok( ( join ' ', @$outgoing ) eq
        'coding.tts-render-ready notify.configured notify.info',
    'headers and constant template defaults add exact outgoing routes'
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

my ( $channels_outgoing, undef, undef, $channels_dynamic )
    = route_declarations( $root, 'channels' );
ok( ( grep { $ARG eq qw| tts.speech-spec | } @$channels_outgoing ) == 1,
    'channels resolves its configured speech renderer default'
);
ok( ( join ' ', @$channels_dynamic ) eq '',
    'channels data command ids are not unresolved route-sends' );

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

## literal commands : the first word is the command, parent.* is a link ##
write_text(
    "$scratch/src/demo.literal",
    <<'EOF'
## [:< ##

# name = demo.literal

$code{'protocol-7.route-send'}
    ->( { 'command' => 'v7-zenki.login-session-locked no' } );
$code{'protocol-7.command.send.local'}->( { 'command' => qw| parent.key | } );
$code{'protocol-7.route-send'}->( { 'command' => qw| X-11.dpms-force-off | } );
EOF
);
my ($literal_outgoing) = route_declarations( $scratch, 'demo' );
my %literal = map { $ARG => 1 } @$literal_outgoing;
ok( $literal{'v7-zenki.login-session-locked'} && !$literal{'no'},
    'arguments of a literal command are not read as commands'
);
ok( $literal{'X-11.dpms-force-off'} ? 1 : 0, 'a qw literal command is read' );
ok( !$literal{'parent.key'}, 'a parent.* command needs no cube grant' );

my $login      = check( 'login-screen', { 'root' => $root } );
my $login_gaps = join ' ', map { $ARG->{'gaps'}->@* } $login->{'places'}->@*;
ok( $login_gaps !~ m{unresolved route-send|lacks (?:yes|no)\b},
    'login-screen route-sends resolve without argument words'
);
ok( !$login->{'declaration_errors'}->@*,
    'login-screen has no declaration error blocking register' );

my $menu = check( 'protocol-7-menu', { 'root' => $root } );
my ($menu_auth) = grep { $ARG->{'id'} eq 'cube auth' } $menu->{'places'}->@*;
ok( $menu_auth->{'ok'} ? 1 : 0,
    'a comma separated auth value holding :zenka: is complete' );
ok(
    (   !grep { $ARG->{'relative'} eq 'cfg/zenki/cube/auth.zenki' }
            $menu->{'changes'}->@*
    ),
    'no second :zenka: is proposed for a comma separated auth value'
);

say "\npassed $pass failed $fail";
exit( $fail ? 1 : 0 );

#,,,.,,,.,,,,,,,,,,.,,.,,,.,.,..,,...,,,.,,,,,..,,...,..,,,.,,,..,..,,.,,,.,,,
#AL6J6VHXDC4ZG6ESZ6XXTND7TNVTYDYUWQGHERJTMZXZXFHVJY4WUSDEXYT4ERVFZHNSH6WAA5RPQ
#\\\|G2IECHQTADKNSXQ5QRR36WBHK2QJ2HP4O6QHNVCYENELMKQN2AH \ / AMOS7 \ YOURUM ::
#\[7]YQLMEYBEKQNMDCCOYKJCNMI7LUYPNDWDY32EKXS6W56PPDX46QAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
