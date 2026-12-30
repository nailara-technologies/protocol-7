#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## real host-edit modules as the invoking user, with temporary record stores.
## legacy json is fixture input only. no zenka and no real record dir is used.

use File::Spec;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;
use File::stat;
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
    open( my $fh, '<', $src_path ) or die "cannot read $src_path : $OS_ERROR";
    my $src = join '', <$fh>;
    close($fh);
    my $translated = p7_syntax__translate($src);
    my $cref       = eval "sub {\n$prefix\n# line 1 "
        . "\"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR" if not defined $cref;
    $code{$module_name} = $cref;
    return $cref;
}

sub read_file {
    my ($path) = @ARG;
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR;
    my $body = <$fh>;
    close($fh);
    return $body;
}

my $map_text = read_file(
    File::Spec->catfile( $main::root_path, qw| cfg system-user-map | ) );
my ($zenka_user) = $map_text =~ m|^system\.amos-zenka-user\s*=\s*(\S+)|m;
die 'system.amos-zenka-user not found in cfg/system-user-map'
    if not defined $zenka_user;
my $zenka_gid = ( CORE::getpwnam($zenka_user) )[3];
die "configured zenka user not found : $zenka_user"
    if not defined $zenka_gid;
my $invoking_user = getpwuid($EUID);
my $invoking_gid  = ( CORE::getpwnam($invoking_user) )[3];
my %process_gids  = map { $ARG => TRUE } split ' ', "$GID $EGID";
die "$invoking_user is not in the configured zenka group $zenka_gid"
    if not exists $process_gids{$zenka_gid};
my $unavailable_user = qw| nobody |;
my $unavailable_gid  = ( CORE::getpwnam($unavailable_user) )[3];
die 'nobody account or an unshared gid is needed for the failure case'
    if not defined $unavailable_gid
    or exists $process_gids{$unavailable_gid};

my $var_dir
    = tempdir( 'host-edit-group-XXXXXXXX', TMPDIR => 1, CLEANUP => 1 );
my $home_dir
    = tempdir( 'host-edit-home-XXXXXXXX', TMPDIR => 1, CLEANUP => 1 );
my $etc_dir = File::Spec->catdir( $var_dir, qw| etc | );
my @logged;

$code{'base.logs'} = sub {
    push @logged, [@ARG];
    return TRUE;
};
$code{'base.str.os_err'}             = sub { return $OS_ERROR };
$code{'base.perlmod.load'}           = sub { return TRUE };
$code{'base.get_homedir'}            = sub { return $home_dir };
$code{'base.path.register_keywords'} = sub { return TRUE };
$code{'file.zenka_dir.data_path'}    = sub {
    return $ARG[0] ? $etc_dir : $var_dir;
};
$code{'base.prng.chars-anum'}       = sub { return 'a' x ( $ARG[0] // 8 ) };
$code{'base.path.resolve_keywords'} = sub {
    my $path = shift // '';
    $path =~ s|^\[VAR_P7\]|$var_dir|;
    $path =~ s|^\[ETC_P7\]|$etc_dir|;
    return $path;
};

$data{'host-edit'}{'cfg'}{'record_group_user'} = $zenka_user;
## keys.init_code rewrites the zenka user in the console : the record group ##
## must not follow it                                                       ##
$data{'system'}{'amos-zenka-user'} = scalar getpwuid($EUID);
$data{'host-edit'}{'unix_user'}    = $invoking_user;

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
compile_module('host-edit.init_code');
compile_module( 'host-edit.cmd.migrate-native', 'my $call = shift;' );

my $hosts_dir = File::Spec->catdir( $var_dir, qw| hosts | );
my $envelope  = {
    qw| name |    => 'host-a',
    qw| created | => 123,
    qw| updated | => 456,
    qw| fields |  => {
        qw| name |      => 'host-a',
        qw| addresses | => ['192.0.2.1'],
        qw| roles |     => [qw| link |]
    }
};

say ': invoking user and configured group';
ok( $code{'host-edit.init_code'}->() == TRUE,
    'real init_code succeeds as the invoking user'
);
foreach my $dir ( $var_dir, $hosts_dir ) {
    my $stat = stat($dir);
    ok( defined $stat && $stat->gid == $zenka_gid,
        "configured group on $dir" );
    ok( defined $stat && ( $stat->mode & 07777 ) == 02750,
        "setgid group mode on $dir" );
}
my ( $written, $error )
    = $code{'host-edit.record.write'}->( 'host-a', $envelope );
ok( $written == TRUE, 'record write succeeds as the invoking user' );
my $record_path = File::Spec->catfile( $hosts_dir, qw| host-a.p7 | );
my $record_stat = stat($record_path);
ok( defined $record_stat && $record_stat->gid == $zenka_gid,
    'record file has the configured group' );
ok( defined $record_stat && ( $record_stat->mode & 07777 ) == 0640,
    'record file has mode 0640' );

say ': write repairs group drift';
foreach my $dir ( $var_dir, $hosts_dir ) {
    chown -1, $invoking_gid, $dir or die "chown $dir : $OS_ERROR";
    chmod 02750, $dir or die "chmod $dir : $OS_ERROR";
}
( $written, $error )
    = $code{'host-edit.record.write'}->( 'host-a', $envelope );
ok( $written == TRUE, 'write after group drift succeeds' );
foreach my $dir ( $var_dir, $hosts_dir ) {
    my $stat = stat($dir);
    ok( defined $stat && $stat->gid == $zenka_gid,
        "write restores configured group on $dir"
    );
}
$record_stat = stat($record_path);
ok( defined $record_stat && $record_stat->gid == $zenka_gid,
    'rewrite keeps the configured record group'
);

say ': failed group change is not silent';
my $restricted_dir
    = tempdir( 'host-edit-restricted-XXXXXXXX', TMPDIR => 1, CLEANUP => 1 );
my $restricted_hosts = File::Spec->catdir( $restricted_dir, qw| hosts | );
mkdir $restricted_hosts, 0750 or die "mkdir $restricted_hosts : $OS_ERROR";
pipe( my $restricted_in, my $restricted_out )
    or die "restricted result pipe : $OS_ERROR";
my $pid = fork();
die 'fork failed' if not defined $pid;

if ( $pid == 0 ) {
    close($restricted_in);
    $var_dir = $restricted_dir;
    $data{'host-edit'}{'cfg'}{'record_group_user'} = $unavailable_user;
    my $init_result = $code{'host-edit.init_code'}->() ? 1 : 0;
    my $data_gid    = ( CORE::stat($restricted_dir) )[5]   // -1;
    my $hosts_gid   = ( CORE::stat($restricted_hosts) )[5] // -1;
    my $group_log
        = grep { $ARG->[0] == 0 && $ARG->[1] =~ m|path group failed| }
        @logged;
    my ( $write_result, $write_error )
        = $code{'host-edit.record.write'}->( 'host-a', $envelope );
    $write_result = $write_result ? 1 : 0;
    my $restricted_record
        = File::Spec->catfile( $restricted_hosts, qw| host-a.p7 | );
    my $write_gid = ( CORE::stat($restricted_record) )[5] // -1;
    $write_error = length( $write_error // '' ) ? 1 : 0;
    print {$restricted_out} "$init_result $data_gid $hosts_gid $group_log "
        . "$write_result $write_gid $write_error\n";
    close($restricted_out);
    POSIX::_exit(0);
}
close($restricted_out);
my $restricted_result = join '', <$restricted_in>;
close($restricted_in);
waitpid $pid, 0;
chomp $restricted_result;
my ($init_result,  $data_gid,  $hosts_gid, $group_log,
    $write_result, $write_gid, $write_error
) = split ' ', $restricted_result;
say "  restricted init : $restricted_result";
ok( $CHILD_ERROR == 0, 'restricted-group init child completed' );
ok( defined $init_result && !$init_result && $group_log,
    'init refuses and logs a group change it cannot complete'
);
ok( defined $data_gid
        && $data_gid == $invoking_gid
        && defined $hosts_gid
        && $hosts_gid == $invoking_gid,
    'a failed group change leaves the prior groups visible'
);
ok( defined $write_result && !$write_result && $write_error,
    'record write returns the group error instead of false success'
);
ok( defined $write_gid && $write_gid == -1,
    'refused group change leaves no wrongly grouped record' );

say ': migration dry run and apply on host-a and host-b';
$var_dir = tempdir( 'host-edit-migrate-XXXXXXXX', TMPDIR => 1, CLEANUP => 1 );
$hosts_dir = File::Spec->catdir( $var_dir, qw| hosts | );
mkdir $hosts_dir, 0750 or die "mkdir $hosts_dir : $OS_ERROR";
foreach my $name (qw| host-a host-b |) {
    my $legacy = {
        %{$envelope},
        qw| name |   => $name,
        qw| fields | => { %{ $envelope->{'fields'} }, qw| name | => $name }
    };
    my $path = File::Spec->catfile( $hosts_dir, "$name.json" );
    open( my $fh, '>', $path ) or die "cannot write $path : $OS_ERROR";
    print {$fh} JSON::XS->new->canonical->encode($legacy);
    close($fh);
}
my $result = $code{'host-edit.cmd.migrate-native'}->( { qw| args | => '' } );
ok( $result->{'mode'} eq qw| true |
        && $result->{'data'} =~ m|pending : host-a|
        && $result->{'data'} =~ m|pending : host-b|,
    'dry run lists host-a and host-b'
);
ok( !-e File::Spec->catfile( $hosts_dir, qw| host-a.p7 | )
        && !-e File::Spec->catfile( $hosts_dir, qw| host-b.p7 | ),
    'dry run writes no native records'
);
$result
    = $code{'host-edit.cmd.migrate-native'}->( { qw| args | => '-apply' } );
ok( $result->{'mode'} eq qw| true |
        && $result->{'data'} =~ m|converted : host-a|
        && $result->{'data'} =~ m|converted : host-b|,
    'apply converts host-a and host-b'
);
foreach my $name (qw| host-a host-b |) {
    my $native = File::Spec->catfile( $hosts_dir, "$name.p7" );
    my $legacy = File::Spec->catfile( $hosts_dir, "$name.json" );
    my $stat   = stat($native);
    ok( -f $native && !-e $legacy,
        "$name changed from legacy json to native p7" );
    ok( defined $stat && $stat->gid == $zenka_gid,
        "$name native record has the configured group"
    );
}
foreach my $dir ( $var_dir, $hosts_dir ) {
    my $stat = stat($dir);
    ok( defined $stat && $stat->gid == $zenka_gid,
        "migration leaves configured group on $dir"
    );
}

say '';
if ( $fail_count == 0 ) {
    say sprintf '[ done ] %d checks, all passed', $pass_count;
    exit 0;
}
say sprintf '[ done ] %d passed, %d FAILED', $pass_count, $fail_count;
exit 1;

#,,,.,,,,,,..,.,.,,,.,,..,.,.,..,,...,.,,,,,.,..,,...,...,...,...,,,.,,..,..,,
#FLTJJ6E4TYASBNZNWLLAKIYKOD3USFQMXZS3VV3J7GNLMLNZ4XJEH7YQOKZKL35SSZF763H3DH3UA
#\\\|N6LVVJK4GB3NK575HKWWAGSHE72TSO2EIXNGFUIW6DS4VASMRU5 \ / AMOS7 \ YOURUM ::
#\[7]FUGVH5KQYF6E2VTHYLBP7Q4T5BUZJAKLDOTPI5QNJZDGY647A6AY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
