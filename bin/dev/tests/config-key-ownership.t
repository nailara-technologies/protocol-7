#!/usr/bin/env perl

## brief 130 : real config parser and reload modules over memory files ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use FindBin               qw| $RealBin |;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

our ( %data, %code, $reply, @ZENKA_RUN_CFG_STACK );

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Config             ();
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

sub compile_module {
    my $name = shift;
    my $path = catfile( $root, 'src', $name );
    open( my $fh, '<:encoding(UTF-8)', $path ) or die $OS_ERROR;
    my $src = join( '', <$fh> );
    close($fh);
    my $perl = p7_syntax__translate($src);
    $code{$name}
        = eval "no bytes; sub {\nmy \$call = ref \$ARG[0] eq 'HASH' "
        . "? \$ARG[0] : {};\n# line 1 \"$name\"\n$perl\n}"
        // die "compile $name : $EVAL_ERROR";
}

my $start_name  = qw| zenki/test/zenka.v7 |;
my $first_name  = qw| zenki/test/first |;
my $second_name = qw| zenki/test/second |;
my $host_name   = qw| /etc/protocol-7/host-config/test.cfg |;
my ( %files, @log_calls );

sub config_name {
    my $path = shift;
    $path =~ s{^cfg/}{};
    return $path;
}

$code{'base.log'}  = sub { return TRUE };
$code{'base.logs'} = sub {
    push @log_calls, [@ARG];
    return TRUE;
};
$code{'base.perlmod.loaded'} = sub { return TRUE };
$code{'base.perlmod.load'}   = sub { return TRUE };
$code{'base.cnt_s'}          = sub { return $_[0] == 1 ? '' : 's' };
$code{'base.get_file'}       = sub {
    my $lines = $files{ config_name( $_[0] ) };
    return defined $lines ? @{$lines} : ();
};
$code{'base.get_file.aref'} = sub {
    my ( $path, $error_handler ) = @ARG;
    my $lines = $files{ config_name($path) };
    return $lines      if defined $lines;
    $error_handler->() if defined $error_handler;
    return undef;
};
$code{'base.sort'} = sub {
    return sort keys $_[0]->%* if ref $_[0] eq qw| HASH |;
    return sort @ARG;
};
$code{'base.list_matches'}        = sub { return FALSE };
$code{'base.check_cfg_cmd_alias'} = sub { return $_[0] };
$code{'base.host.config_dir'}
    = sub { return qw| /etc/protocol-7/host-config | };
$code{'base.alias.setup_source_zenka'}             = sub { return TRUE };
$code{'base.agent_code.handler.sig_warn.end_proc'} = sub { };
$code{'base.sig_warn'}                             = sub { };
$code{'base.s_warn'}                               = sub { return TRUE };
$code{'base.exit'}             = sub { die 'unexpected config exit' };
$code{'base.load_host_config'} = sub {
    return TRUE if not exists $files{$host_name};
    return $code{'base.load_config_file'}->($host_name);
};
$code{'base.resolve_key'} = sub {
    my @parts = split m|[.]|, $_[0];
    my $last  = pop @parts;
    my $ref   = \%data;
    foreach my $part (@parts) {
        return undef if ref $ref ne qw| HASH | or not exists $ref->{$part};
        $ref = $ref->{$part};
    }
    return undef if ref $ref ne qw| HASH | or not exists $ref->{$last};
    return {
        'r-type'   => ref $ref->{$last},
        'r-data'   => $ref->{$last},
        'key-href' => $ref,
        'last-key' => $last,
    };
};

compile_module($_) for qw|
    base.config_key_record
    base.current_start_commands
    base.parser.config
    base.execute_zenka_code
    base.load_config_file
    base.extract_values
    base.reload_values
    base.reload_config
    base.cmd.config-keys-list
    |;

%files = (
    $start_name => [
        " .:[ ownership test start ]:.\n",
        "test.cfg.start = start\n",
        "[load_config_file:'zenki/test/first']\n",
        "[load_config_file:'zenki/test/second']\n",
    ],
    $first_name => [
        "test.cfg.first_only = first\n",
        "access.cmd.usr.* = heart\n",
        "base.interval.cfg.type.x = 13\n",
        "test.cfg.dual = first\n",
    ],
    $second_name =>
        [ "test.cfg.second_only = second\n", "test.cfg.dual = second\n", ],
    $host_name => ["test.cfg.host_only = host\n"],
);

%data = (
    'system' => {
        'zenka'     => { 'name' => qw| test | },
        'conf_path' => qw| cfg |,
        'path'      => { 'rel' => { 'cur_zenka_cfg' => $start_name } },
    },
);
@ZENKA_RUN_CFG_STACK = ();

ok( $code{'base.load_config_file'}->($start_name),
    'the real parser loads the start file and includes'
);
ok( $code{'base.load_config_file'}->($host_name), 'the host overlay loads' );
$data{'system'}{'host_config'} = { 'used' => TRUE, 'applied' => TRUE };

is_deeply( $data{'system'}{'config'}{'file_keys'}{$start_name},
    [qw| test.cfg.start |], 'zenka.v7 owns its direct values' );
is_deeply(
    $data{'system'}{'config'}{'file_keys'}{$first_name},
    [   qw| test.cfg.first_only access.cmd.usr.* base.interval.cfg.type.x test.cfg.dual |
    ],
    'include keys stay with the include in load order'
);
is_deeply(
    $data{'system'}{'config'}{'file_keys'}{$second_name},
    [qw| test.cfg.second_only test.cfg.dual |],
    'a second setter owns the same key too'
);
is_deeply(
    $data{'system'}{'config'}{'file_keys'}{$host_name},
    [qw| test.cfg.host_only |],
    'the host overlay owns its values'
);
is_deeply(
    $data{'system'}{'config'}{'file_key_order'},
    [ $start_name, $first_name, $second_name, $host_name ],
    'files appear in first-key load order'
);

my $all_expected = join '',
    map {"$ARG\n"} (
    'zenki/test/zenka.v7 = test.cfg.start',
    'zenki/test/first = test.cfg.first_only '
        . 'access.cmd.usr.* base.interval.cfg.type.x test.cfg.dual',
    'zenki/test/second = test.cfg.second_only test.cfg.dual',
    '/etc/protocol-7/host-config/test.cfg = test.cfg.host_only'
    );
my $command_result = $code{'base.cmd.config-keys-list'}->( { 'args' => '' } );
is( $command_result->{'mode'}, 'size', 'config key listing succeeds' );
is( $command_result->{'data'},
    $all_expected, 'config key listing uses one native line per file' );
$command_result
    = $code{'base.cmd.config-keys-list'}->( { 'args' => $first_name } );
is( $command_result->{'data'},
    "zenki/test/first = test.cfg.first_only access.cmd.usr.* "
        . "base.interval.cfg.type.x test.cfg.dual\n",
    'a file argument selects one ownership line'
);
is( $code{'base.cmd.config-keys-list'}->( { 'args' => qw| missing | } )
        ->{'mode'},
    'false',
    'an unknown file returns a false reply'
);

$data{'base'}{'interval'}{'cfg'}{'type'}{'runtime'} = 99;
$data{'test'}{'state'}{'runtime'} = qw| keep |;

$files{$first_name}  = ["test.cfg.dual = first-new\n"];
$files{$second_name} = ["test.cfg.second_only = second\n"];

sub reload_config {
    @log_calls = ();
    return $code{'base.reload_config'}->();
}

sub ownership_logs {
    my $level = shift;
    return grep {
                $ARG->[0] == $level
            and $ARG->[1] =~ m|^: config ownership dropped|
    } @log_calls;
}

ok( reload_config(), 'config reload succeeds after key removals' );
ok( !exists $data{'base'}{'interval'}{'cfg'}{'type'}{'x'},
    'a removed module-namespace key is dropped'
);
ok( !exists $data{'test'}{'cfg'}{'first_only'},
    'a removed own key is dropped' );
ok( !exists $data{'access'}{'cmd'}{'usr'}{'*'},
    'a removed literal wildcard key is dropped'
);
is( $data{'test'}{'cfg'}{'dual'},
    'first-new', 'the remaining setter supplies a shared key value' );
is( $data{'test'}{'cfg'}{'second_only'},
    'second', 'an unchanged key from another file remains' );
is( $data{'base'}{'interval'}{'cfg'}{'type'}{'runtime'},
    99, 'an unowned module runtime key survives' );
is( $data{'test'}{'state'}{'runtime'},
    'keep', 'unowned runtime state survives' );
is( $data{'test'}{'cfg'}{'host_only'}, 'host', 'the host key remains' );
my @summary_logs = ownership_logs(1);
is( scalar @summary_logs,  1, 'one level 1 ownership summary per reload' );
is( $summary_logs[0]->[2], 3, 'the summary counts all three dropped keys' );
my @key_logs = ownership_logs(2);
is( scalar @key_logs, 1, 'one level 2 line lists dropped keys' );
like(
    $key_logs[0]->[2],
    qr|base[.]interval[.]cfg[.]type[.]x|,
    'the dropped module key is logged at level 2'
);
like( $key_logs[0]->[2],
    qr|test[.]cfg[.]first_only|, 'the dropped own key is logged at level 2' );
like( $key_logs[0]->[2],
    qr|access[.]cmd[.]usr[.][*]|, 'the wildcard key is logged at level 2' );
ok( !exists $data{'system'}{'config'}{'reload_previous_keys'},
    'previous ownership is only transient reload state'
);

$files{$start_name} = [
    " .:[ ownership test start ]:.\n",
    "test.cfg.start = start\n",
    "[load_config_file:'zenki/test/first']\n",
];

ok( reload_config(), 'config reload succeeds after include removal' );
ok( !exists $data{'test'}{'cfg'}{'second_only'},
    'a removed include drops its remaining unique key'
);
is( $data{'test'}{'cfg'}{'dual'},
    'first-new', 'a shared key survives removal of its other include' );
is( $data{'base'}{'interval'}{'cfg'}{'type'}{'runtime'},
    99, 'include removal still leaves runtime keys alone' );
ok( !exists $data{'system'}{'config'}{'file_keys'}{$second_name},
    'the removed include leaves the ownership table'
);
ok( !grep { $ARG eq $second_name }
        @{ $data{'system'}{'config'}{'file_key_order'} },
    'the removed include leaves file load order'
);
@summary_logs = ownership_logs(1);
is( scalar @summary_logs,  1, 'include removal has one level 1 summary' );
is( $summary_logs[0]->[2], 1, 'include removal drops one key' );
@key_logs = ownership_logs(2);
is( scalar @key_logs, 1, 'include removal has one level 2 key line' );
is( $key_logs[0]->[2],
    'test.cfg.second_only', 'the removed include key is logged at level 2' );
ok( exists $data{'base'}{'zenka'}{'start_commands_changed'},
    'the changed include list keeps its restart-needed state'
);
unlike( $code{'base.cmd.config-keys-list'}->( { 'args' => '' } )->{'data'},
    qr|zenki/test/second|, 'the read command omits the removed include' );

ok( reload_config(), 'an unchanged reload succeeds' );
@summary_logs = ownership_logs(1);
is( scalar @summary_logs,     1, 'an unchanged reload also has one summary' );
is( $summary_logs[0]->[2],    0, 'an unchanged reload reports zero drops' );
is( scalar ownership_logs(2), 0, 'zero drops have no level 2 key line' );
is( $data{'test'}{'cfg'}{'dual'},
    'first-new', 'an unchanged reload keeps the remaining setter value' );
is( $data{'test'}{'state'}{'runtime'},
    'keep', 'an unchanged reload keeps runtime state' );

done_testing();

#,,,.,.,.,,.,,,,.,.,,,.,.,..,,...,,.,,.,.,,.,,..,,...,...,...,,,,,,..,..,,,,.,
#OI4R2REM4V7SAF7VR47SYDF5LYVVCMAFALWRBSWWCG7YKG3AHMAUI7SK4Y4KHWYC6LALKWO5SDDKM
#\\\|IMJ2PCYDCFBOGWTL5BOFTH4TSNBDHETZV4526MVVD3B67ZD2EEW \ / AMOS7 \ YOURUM ::
#\[7]27FDMON35I5WB3WKTN6KSKLMQAJHX4GLFA7D3Y4MUULI4ISDHADA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
