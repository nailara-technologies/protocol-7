#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## real record listing and supervisor modules with a temporary unreadable
## hosts dir. no zenka, network, timer or real host record is used.

use File::Spec;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;

use constant TRUE  => 5;
use constant FALSE => 0;

our %code;
our %data;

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
    my ($module_name) = @ARG;
    my $src_path
        = File::Spec->catfile( $main::root_path, 'src', $module_name );
    open( my $fh, '<', $src_path ) or die "cannot read $src_path : $OS_ERROR";
    my $src = join '', <$fh>;
    close($fh);
    my $translated = p7_syntax__translate($src);
    my $cref       = eval "sub {\n# line 1 \"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR" if not defined $cref;
    $code{$module_name} = $cref;
    return $cref;
}

die 'permission-denied opendir requires an unprivileged invoking user'
    if $EUID == 0;

my $var_dir = tempdir(
    'link-records-per' . 'mission-XXXXXXXX',
    TMPDIR  => 1,
    CLEANUP => 1
);
my $hosts_dir = File::Spec->catdir( $var_dir, qw| host-edit hosts | );
mkdir File::Spec->catdir( $var_dir, qw| host-edit | ), 0750
    or die "cannot create host-edit fixture : $OS_ERROR";
mkdir $hosts_dir, 0000 or die "cannot create hosts fixture : $OS_ERROR";

$data{'system'}{'path'}{'zenka-dirs'}{'var_P7'} = $var_dir;
$data{'external'}{'links'}{'host-a'}
    = { qw| supervised | => TRUE, qw| state | => qw| up | };

my @logged;
my @retries;
$code{'base.logs'} = sub {
    push @logged, [@ARG];
    return TRUE;
};
$code{'base.str.os_err'} = sub { return $OS_ERROR };
compile_module('link.records.list');

my $records = $code{'link.records.list'}->(qw| link |);
ok( !defined $records, 'unreadable hosts dir returns a list failure' );
my @open_logs = grep {
           $ARG->[0] == 0
        && $ARG->[1] =~ m|cannot open %s : %s|
        && $ARG->[2] =~ m|hosts$|
} @logged;
ok( scalar @open_logs == 1,
    'record listing logs one clear level 0 open failure' );
ok( scalar( grep { $ARG->[3] =~ m|permission|i } @open_logs ),
    'record listing names the permission reason' );

$code{'link.supervisor.teardown'} = sub { return TRUE };
$code{'link.supervisor.retry'}    = sub {
    push @retries, [@ARG];
    return TRUE;
};
compile_module('link.supervisor.connect');
@logged = ();
my $connected = $code{'link.supervisor.connect'}->('host-a');
my $entry     = $data{'external'}{'links'}{'host-a'};
ok( !$connected, 'permission-denied connect cycle does not report success' );
ok( $entry->{'supervised'}, 'permission failure keeps the link supervised' );
ok( $entry->{'state'} eq qw| error |
        && $entry->{'fail_why'} =~ m|permission|i,
    'supervisor state is error and names the permission'
);
ok( scalar @retries == 1
        && $retries[0][0] eq 'host-a'
        && $retries[0][1] eq qw| transport |,
    'permission failure schedules the normal transport retry'
);
ok( !scalar( grep { $ARG->[1] =~ m|record gone| } @logged ),
    'permission failure never reports record gone'
);
@open_logs = grep {
           $ARG->[0] == 0
        && $ARG->[1] =~ m|cannot open %s : %s|
        && $ARG->[2] =~ m|hosts$|
} @logged;
ok( scalar @open_logs == 1,
    'supervisor scan emits one record-open permission line' );

chmod 0750, $hosts_dir or die "cannot restore fixture mode : $OS_ERROR";

say '';
if ( $fail_count == 0 ) {
    say sprintf '[ done ] %d checks, all passed', $pass_count;
    exit 0;
}
say sprintf '[ done ] %d passed, %d FAILED', $pass_count, $fail_count;
exit 1;

#,,,,,...,.,,,.,.,,.,,...,...,..,,.,.,,.,,,,.,..,,...,...,.,,,,,,,...,...,,.,,
#2PGSOU2LBWDJIPA67EASNZFA5HYRFM34SGMFNTQR75D5GAEIOONTV7JMUPJW6J4GDXHN5WEBFT52S
#\\\|4MVVPGOAFB7FRUQGV32E6TXSDQIWRZ76L2EQV3UIPRJICTLQQJR \ / AMOS7 \ YOURUM ::
#\[7]JJ7MKW4WGKUQBUZ47GAP465JTO3Y5XJ4ZY5LDIHJKOYPSWWPFQAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
