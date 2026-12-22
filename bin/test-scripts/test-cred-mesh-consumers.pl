#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;

## cred-mesh per-slot consumers : the real resolve \ rotate \ register \
## consumer_check modules, a consumer resolves, a non-consumer is refused and
## audited, the caller named by the cube alias is the one checked

use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up = File::Spec->updir;
    $main::root_path = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    unshift @INC,
        File::Spec->catdir( $main::root_path, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use YAML::XS                  ();

our ( %data, %code, $ARG, @ARG, $call );
my ( $checks, $failed ) = ( 0, 0 );

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $checks++;
    $failed++ if not $cond;
    say $cond ? "ok   : $label" : "FAIL : $label";
}

sub slurp {
    my $path = File::Spec->catfile( $main::root_path, @ARG );
    open( my $fh, '<:encoding(UTF-8)', $path ) or die "cannot read $path";
    local $RS = undef;
    return scalar <$fh>;
}

foreach my $name (
    qw| cred-mesh.consumer_check cred-mesh.resolve cred-mesh.rotate
    cred-mesh.register cred-mesh.cmd.resolve cred-mesh.cmd.rotate
    cred-mesh.util.legacy_consumers cred-mesh.seed_registry |
) {
    my $src = slurp( 'src', $name );
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;    ## signature block off ##
    $code{$name} = eval 'sub { ' . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
}

## stubs : what the zenka runtime gives ##
my ( @logs, @writes, %store, @strm );
$code{'base.logs'}  = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
$code{'base.ntime'} = sub {'1.5'};
$code{'base.ntime.b32'}       = sub {'NTIMEB32'};
$code{'file.zenka_dir.write'} = sub {
    push @writes, [ $ARG[0], ${ $ARG[1] }, $ARG[2] ];
    return length ${ $ARG[1] };
};
$code{'cred-mesh.store.local'} = sub {
    my ( $op, $slot, $value ) = @ARG;
    return $store{$slot} if $op eq 'read';
    $store{$slot} = $value;
    return TRUE;
};
$code{'cred-mesh.util.perform_auth'} = sub { { 'header' => "auth:$ARG[1]" } };
$code{'cred-mesh.handler.rotation_strm'} = sub { push @strm, $ARG[0] };

$data{'system'}{'zenka'}{'name'}       = 'cred-mesh';
$data{'cred-mesh'}{'registry'}         = {};
$data{'cred-mesh'}{'rotation_log'}     = [];
$data{'cred-mesh'}{'cfg'}{'audit_log'} = 'audit.log';

my $audits = sub {
    grep { $ARG->[0] eq 'audit.log' } @writes;
};
my $last_audit = sub { my @l = $audits->(); return @l ? $l[-1][1] : '' };

## register : holder + consumers, legacy owner becomes the consumer ##
my $r = $code{'cred-mesh.register'}->(
    {   'slot'      => 'session.example',
        'type'      => 'session-cookie',
        'consumers' => [qw| proxy |],
    }
);
ok( $r->{'mode'} eq 'true', 'register with a consumer list' );
my $meta = $data{'cred-mesh'}{'registry'}{'session.example'};
ok( $meta->{'holder'} eq 'cred-mesh',       'holder defaults to cred-mesh' );
ok( "@{ $meta->{'consumers'} }" eq 'proxy', 'consumers kept' );
ok( !exists $meta->{'owner'},               'no owner field written' );

$code{'cred-mesh.register'}->(
    { 'slot' => 'atom.udt-psk', 'type' => 'psk', 'owner' => 'transport' } );
ok( "@{ $data{'cred-mesh'}{'registry'}{'atom.udt-psk'}{'consumers'} }" eq
        'transport',
    'legacy owner becomes the one consumer'
);
$code{'cred-mesh.register'}->( { 'slot' => 'bare.slot' } );
$store{$ARG} = "value-$ARG" for qw| session.example atom.udt-psk bare.slot |;

## resolve : aliased args form, consumer ##
@writes = ();
$r = $code{'cred-mesh.resolve'}->( { 'args' => 'proxy session.example' } );
ok( ref $r eq 'HASH' && $r->{'mode'} eq 'size',
    'consumer resolves [ size reply ]'
);
my $payload = YAML::XS::Load( $r->{'data'} // '' );
ok( $payload->{'data'}{'header'} eq 'auth:value-session.example',
    'consumer gets the auth result' );
ok( $payload->{'holder'} eq 'cred-mesh', 'reply names the holder' );
ok( !$audits->(), 'no audit line for an allowed resolve' );

## resolve : non-consumer refused and audited ##
@logs = @writes = ();
$r = $code{'cred-mesh.resolve'}->( { 'args' => 'weather session.example' } );
ok( !defined $r, 'non-consumer is refused' );
my @a = $audits->();
ok( @a == 1
        && $a[0][1]
        =~ m{^NTIMEB32 refused resolve session.example weather : not a consumer\n\z},
    'refusal is audited'
);
ok( $a[0][2] eq '>>',                        'audit file is appended' );
ok( ( grep {m|REFUSED for weather|} @logs ), 'refusal is logged' );
ok( $data{'cred-mesh'}{'access_audit'}[-1] =~ m|weather|,
    'audit kept in memory' );
ok( !( grep {m|value-|} map { $ARG->[1] } @writes ),
    'no value in the audit' );

## a single word is not aliased : caller not named ##
@writes = ();
ok( !defined $code{'cred-mesh.resolve'}->( { 'args' => 'session.example' } ),
    'unaliased args form is refused'
);
ok( $last_audit->() =~ m|caller not named|, 'unnamed caller audited' );

## slot without a consumer list : only the holder ##
@writes = ();
ok( !defined $code{'cred-mesh.resolve'}->( { 'args' => 'proxy bare.slot' } ),
    'slot without consumers refuses a zenka'
);
ok( $last_audit->() =~ m|no consumer list|, 'reason : no consumer list' );
ok( ref $code{'cred-mesh.resolve'}->( { 'slot' => 'bare.slot' } ) eq 'HASH',
    'local call in the holder resolves' );

## console wrapper : cube puts the caller first ##
local $call = { 'args' => 'transport atom.udt-psk' };
$r = $code{'cred-mesh.cmd.resolve'}->();
ok( $r->{'mode'} eq 'size', 'cmd.resolve : consumer resolves' );
$call = { 'args' => 'proxy atom.udt-psk' };
$r    = $code{'cred-mesh.cmd.resolve'}->();
ok( $r->{'mode'} eq 'false', 'cmd.resolve : non-consumer refused' );

## rotate ##
@writes = ();
$call   = { 'args' => 'weather session.example newvalue test' };
$r      = $code{'cred-mesh.cmd.rotate'}->();
ok( $r->{'mode'} eq 'false', 'non-consumer may not rotate' );
ok( $store{'session.example'} eq 'value-session.example', 'value unchanged' );
ok( $last_audit->() =~ m|refused rotate session.example weather|,
    'rotate refusal audited' );

$call = { 'args' => 'proxy session.example newvalue test' };
$r    = $code{'cred-mesh.cmd.rotate'}->();
ok( $r->{'mode'} eq 'true',                  'consumer rotates' );
ok( $store{'session.example'} eq 'newvalue', 'value rotated' );
ok( $data{'cred-mesh'}{'rotation_log'}[-1]{'actor'} eq 'proxy',
    'rotation log names the caller' );
ok( "@strm" eq 'session.example', 'subscribers notified' );

$r = $code{'cred-mesh.rotate'}
    ->( { 'slot' => 'bare.slot', 'new_value' => 'x', 'reason' => 'ui' } );
ok( $r->{'mode'} eq 'true', 'local rotate in the holder' );

## legacy owner cred-mesh : session -> proxy, other -> transport ##
$code{'cred-mesh.register'}
    ->( { 'slot' => 'session.legacy', 'owner' => 'cred-mesh' } );
$code{'cred-mesh.register'}->(
    { 'slot' => 'atom.legacy', 'owner' => 'cred-mesh', 'type' => 'psk' } );
$store{$ARG} = "value-$ARG" for qw| session.legacy atom.legacy |;
ok( $code{'cred-mesh.resolve'}->( { 'args' => 'proxy session.legacy' } ),
    'legacy session slot : proxy resolves' );
ok( !$code{'cred-mesh.resolve'}->( { 'args' => 'weather session.legacy' } ),
    'legacy session slot : weather refused' );
ok( $code{'cred-mesh.resolve'}->( { 'args' => 'transport atom.legacy' } ),
    'legacy other slot : transport resolves' );

## legacy seed twice : second run unchanged, rotated \ revoked kept ##
my $seed_yaml = "slots:\n  - slot: openweathermap.api-key\n "
    . "   owner: weather\n    type: api-key\n";
$code{'base.host.config_dir'} = sub {'/nonexistent-cred-mesh-test'};
$code{'file.zenka_dir.load'}  = sub { \$seed_yaml };
$code{'format.yaml.load_str'} = sub { ( YAML::XS::Load( $ARG[0] ), undef ) };
$code{'cred-mesh.seed_registry'}->();
my $wx = $data{'cred-mesh'}{'registry'}{'openweathermap.api-key'};
ok( $wx && "@{ $wx->{'consumers'} }" eq 'weather',
    'legacy seed : owner -> consumer' );
$wx->{'rotated'}                     = '7.7';
$wx->{'revoked'}                     = TRUE;
$data{'cred-mesh'}{'seed'}{'loaded'} = FALSE;
@logs                                = ();
$code{'cred-mesh.seed_registry'}->();
ok( ( grep {m|0 registered : 1 unchanged|} @logs ),
    'legacy seed : second start changes nothing'
);
$wx = $data{'cred-mesh'}{'registry'}{'openweathermap.api-key'};
ok( $wx->{'revoked'} && $wx->{'rotated'} eq '7.7',
    'rotated \\ revoked survive' );
$data{'cred-mesh'}{'registry'}{'openweathermap.api-key'}{'type'} = 'psk';
$code{'cred-mesh.register'}
    ->( { 'slot' => 'openweathermap.api-key', 'owner' => 'weather' } );
ok( $data{'cred-mesh'}{'registry'}{'openweathermap.api-key'}{'revoked'},
    're-registration keeps revoked' );

## cube alias set-up names the caller ##
my $aliases = slurp(qw| cfg zenki cube command_aliases |);
$aliases =~ s|\s*\\\n\s*| |g;
my ($line) = $aliases =~ m|^setup\.aliases\.source_zenka\s*=\s*(.+)$|m;
my %alias  = map { $ARG => TRUE } split m|\s+|, $line // '';
ok( $alias{'cred-mesh.resolve'}, 'cube alias : cred-mesh.resolve' );
ok( $alias{'cred-mesh.rotate'},  'cube alias : cred-mesh.rotate' );

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,.,,..,,,,,,.,.,,..,,,.,.,.,,..,,.,,,..,.,.,..,,...,...,..,,...,.,,,,,,,...,
#SF6XFO5VCX7ULHTAIQ2UNFW4KFNWQ32KJK5OER6VBRNH3Y757HLTEGTCVIEPVMORTOQFZYWGC5DV4
#\\\|GE6PRWX2LUXU3R27FKCJAHU4LUBV33NBJ2HDQSKPBCOZMC3KFOC \ / AMOS7 \ YOURUM ::
#\[7]6HHEYPO36G72V3ABZXKQS4EHCIRSGZEYB5BP65DL7NFC6N3YZUAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
