#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;

## real record modules with a temporary store. legacy json is test input and
## the comparison oracle only. no zenka started and no real records touched.

use File::Spec;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;
use File::stat ();
use JSON::XS;
use POSIX ();

use constant TRUE  => 5;
use constant FALSE => 0;

our %code;
our %data;
our %keys;

my $fail_count = 0;
my $pass_count = 0;

sub ok ($;$) {
    my ( $cond, $label ) = @ARG;
    if ($cond) { $pass_count++; say "  ok   : $label"; return }
    $fail_count++;
    say "  FAIL : $label";
    return;
}

BEGIN {
    my $up_dir    = File::Spec->updir;
    my $root_path = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir( $RealBin, $up_dir, $up_dir )
        )
    );
    unshift @INC, File::Spec->catdir( $root_path, qw| data lib-path pm | );
    $main::root_path = $root_path;
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

sub compile_module {
    my ( $module_name, $prefix ) = @ARG;
    $prefix //= '';
    my $src_path
        = File::Spec->catfile( $main::root_path, 'src', $module_name );
    open( my $fh, '<', $src_path ) or die "cannot read $src_path : $!";
    my $src = join '', <$fh>;
    close($fh);
    my $translated = p7_syntax__translate($src);
    my $cref       = eval "sub {\n$prefix\n# line 1 "
        . "\"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR" if not defined $cref;
    $code{$module_name} = $cref;
    return $cref;
}

my $var_dir
    = tempdir( 'host-edit-native-XXXXXXXX', TMPDIR => 1, CLEANUP => 1 );
my $hosts_dir = File::Spec->catdir( $var_dir, qw| hosts | );

$code{'base.logs'}       = sub { return TRUE };
$code{'base.str.os_err'} = sub { return $OS_ERROR };
$code{'base.prng.chars-anum'}
    = sub { return 'a' x ( $ARG[0] // 8 ) };
$code{'base.path.resolve_keywords'} = sub {
    my $path = shift // '';
    $path =~ s|^\[VAR_P7\]|$var_dir|;
    return $path;
};

compile_module('base.format.inline-nested.encode');
compile_module('base.format.inline-nested.decode');
$code{'format.inline-nested.encode'}
    = $code{'base.format.inline-nested.encode'};
$code{'format.inline-nested.decode'}
    = $code{'base.format.inline-nested.decode'};
compile_module('format.json.decode');
compile_module('host-edit.record.name_valid');
compile_module('host-edit.record.path');
compile_module('host-edit.record.encode');
compile_module('host-edit.record.decode');
compile_module('host-edit.record.read');
compile_module('host-edit.record.write');
compile_module( 'host-edit.cmd.migrate-native', 'my $call = shift;' );

my $expected = {
    qw| name |    => 'legacy-a',
    qw| created | => 123,
    qw| updated | => 456,
    qw| fields |  => {
        qw| name |       => 'legacy-a',
        qw| addresses |  => [ '192.0.2.13', '2001:db8::13' ],
        qw| ssh |        => 'user@192.0.2.13',
        qw| ssh_port |   => '42',
        qw| transports | => [qw| tcp ssh:plain |],
        qw| roles |      => [qw| link exit |],
        qw| region |     => 'de'
    }
};

sub read_file {
    my ($path) = @ARG;
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR;
    my $body = <$fh>;
    close($fh);
    return $body;
}

sub put_json {
    my ( $name, $envelope ) = @ARG;
    my $path = File::Spec->catfile( $hosts_dir, "$name.json" );
    open( my $fh, '>', $path ) or die "cannot write $path : $OS_ERROR";
    print {$fh} JSON::XS->new->canonical->encode($envelope);
    close($fh);
    return $path;
}

mkdir $hosts_dir, 0750 or die "cannot create $hosts_dir : $OS_ERROR";
my $legacy_path = put_json( 'legacy-a', $expected );
my $native_path = File::Spec->catfile( $hosts_dir, qw| legacy-a.p7 | );

say ': legacy read and native round trip';
my $before = read_file($legacy_path);
my $read   = $code{'host-edit.record.read'}->('legacy-a');
ok( JSON::XS->new->canonical->encode($read) eq
        JSON::XS->new->canonical->encode($expected),
    'legacy json read returns the same parsed envelope'
);
ok( read_file($legacy_path) eq $before && !-e $native_path,
    'legacy read never rewrites the record' );

my ( $written, $error )
    = $code{'host-edit.record.write'}->( 'legacy-a', $read );
ok( $written == TRUE, 'native write succeeds' );
ok( -f $native_path && !-e $legacy_path,
    'next write replaces legacy json with native p7' );
ok( read_file($native_path) !~ m|^\s*\{|,
    'stored representation is native rather than json' );
$read = $code{'host-edit.record.read'}->('legacy-a');
ok( JSON::XS->new->canonical->encode($read) eq
        JSON::XS->new->canonical->encode($expected),
    'native round trip equals the json parse'
);

say ': migration dry run and apply';
my $legacy_b = { %{$expected}, qw| name | => 'legacy-b' };
$legacy_b->{'fields'}
    = { %{ $expected->{'fields'} }, qw| name | => 'legacy-b' };
put_json( 'legacy-b', $legacy_b );
my $result = $code{'host-edit.cmd.migrate-native'}->( { qw| args | => '' } );
ok( $result->{'mode'} eq qw| true |
        && $result->{'data'} =~ m|pending : legacy-b|,
    'dry run lists the pending legacy record'
);
ok( -f File::Spec->catfile( $hosts_dir, qw| legacy-b.json | )
        && !-e File::Spec->catfile( $hosts_dir, qw| legacy-b.p7 | ),
    'dry run writes nothing'
);

$result
    = $code{'host-edit.cmd.migrate-native'}->( { qw| args | => '-apply' } );
ok( $result->{'mode'} eq qw| true |
        && $result->{'data'} =~ m|converted : legacy-b|,
    'apply reports the converted record'
);
ok( -f File::Spec->catfile( $hosts_dir, qw| legacy-b.p7 | )
        && !-e File::Spec->catfile( $hosts_dir, qw| legacy-b.json | ),
    'apply converts json to native p7'
);
$read = $code{'host-edit.record.read'}->('legacy-b');
ok( JSON::XS->new->canonical->encode($read) eq
        JSON::XS->new->canonical->encode($legacy_b),
    'migrated native record equals the json parse'
);

$result = $code{'host-edit.cmd.migrate-native'}->( { qw| args | => '' } );
ok( $result->{'data'} =~ m|dry run : converted 0 - later 0 - unreadable 0|,
    'a resumed dry run has no pending records' );

## a host that was found opens with its fields filled in ##
compile_module($ARG) foreach qw| host-edit.record.default_fields
    host-edit.record.name_is_host hints.candidate hints.sanity
    hints.ssh_config host-edit.console.add-offer |;
$code{'base.ntime'} = sub { return 'NTIME' };
my @opened;
$code{'form.console.start'} = sub { push @opened, shift; return TRUE };
my $offer = sub {
    my $printed = '';
    open( my $fh, '>', \$printed ) or die;
    my $before = select $fh;
    $code{'host-edit.console.add-offer'}->(shift);
    select $before;
    return $printed;
};
local $ENV{'HOME'} = $var_dir;
mkdir "$var_dir/.ssh";
open( my $ssh_fh, '>', "$var_dir/.ssh/config" ) or die;
print {$ssh_fh} "Host host-q\n  HostName 192.0.2.14\n  Port 2222\n";
close($ssh_fh);

$offer->('host-p 192.0.2.13');
my $made = $code{'host-edit.record.read'}->('host-p')->{'fields'};
ok( "@opened" eq 'host-p'
        && $made->{'addresses'}[0] eq '192.0.2.13'
        && $made->{'ssh'} eq '192.0.2.13',
    'found host : address and ssh filled in, the form opens'
);
$offer->('host-q 192.0.2.14');
ok( $code{'host-edit.record.read'}->('host-q')->{'fields'}{'ssh'} eq 'host-q',
    'an alias of the ssh config is taken'
);
$offer->('host-p 192.0.2.66');
ok( $code{'host-edit.record.read'}->('host-p')->{'fields'}{'addresses'}[0] eq
        '192.0.2.13' && @opened == 3,
    'a known host keeps its address, whatever the network says'
);

foreach my $wrong (
    '',
    'host-r',
    '../x 192.0.2.1',
    'host-r 192.0.2.1 x',
    '-oX 192.0.2.1',
    'host-r $(id)'
) {
    my $said = $offer->($wrong);
    ok( $said =~ m|usage| && @opened == 3, "refused : '$wrong'" );
}

say '';
if ( $fail_count == 0 ) {
    say sprintf '[ done ] %d checks, all passed', $pass_count;
    exit 0;
}
say sprintf '[ done ] %d passed, %d FAILED', $pass_count, $fail_count;
exit 1;

#,,.,,..,,,..,...,,..,,..,.,.,,..,.,.,,,.,.,,,..,,...,...,...,,,,,,..,.,.,...,
#LL4V53JKFGOIN334TRCXGMEXC622K4OLGGYFSWSUUR4SKAWN2U6NBM5X6ADJEBXPZZ52CLXEMMQX2
#\\\|IX2FGNO5PAIHMEUF3PAGMXG2BEVTIH3ZFRZN2INZJ46CEYMCLCT \ / AMOS7 \ YOURUM ::
#\[7]CK55UGN35AFU5Z6ZPUIY4GCDOAGQD2NYCQWJ6B4YEM7NHRO64YDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
