#!/usr/bin/env perl

## brief 129 : translated base.cmd.reload with a simulated file loader and ##
## init pass. no running zenka is reloaded                                 ##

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

our ( %data, %code, $reply );

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

sub compile_module {
    my $name = shift;
    my $path = catfile( $root, 'src', $name );
    open( my $fh, '<:encoding(UTF-8)', $path ) or die $OS_ERROR;
    my $src = join( '', <$fh> );
    close($fh);
    my $perl = p7_syntax__translate($src);
    $code{$name}
        = eval "no bytes; sub {\nmy \$call = shift "
        . "// {};\n# line 1 \"$name\"\n$perl\n}"
        // die "compile $name : $EVAL_ERROR";
}

my ( @load_states, @log_calls );
my $init_calls = 0;

$code{'base.log'}  = sub { return TRUE };
$code{'base.logs'} = sub {
    push @log_calls, [@ARG];
    return TRUE;
};
$code{'base.code.exists'}
    = sub { return ( $_[0] // '' ) eq qw| test.config_reloaded | };
$code{'base.reload_config'} = sub {
    push @load_states,
        exists $data{'nshell'}{'cfg'} ? qw| present | : qw| cleared |;
    $data{'nshell'}{'cfg'}{'from_file'}    = qw| file |;
    $data{'nshell'}{'cfg'}{'init_default'} = qw| file-wins |;
    return TRUE;
};
$code{'base.parser.access_conf'} = sub { return TRUE };
$code{'test.config_reloaded'}    = sub {
    $data{'nshell'}{'cfg'}{'callback_default'} //= qw| callback |;
    return TRUE;
};
$code{'base.init_modules'} = sub {
    $init_calls++;
    $data{'nshell'}{'cfg'}{'init_default'} //= qw| init |;
    $data{'nshell'}{'cfg'}{'init_only'}    //= qw| default |;
    return TRUE;
};
$code{'base.referenced_subroutines.clear_from_disk'} = sub { return TRUE };
$code{'base.perlmods.refresh_stale'}                 = sub { return TRUE };
$code{'base.clear_p7_mods'}                          = sub { return () };
$code{'base.reload_whitelist'}                       = sub { return TRUE };
$code{'base.purge_code'}                             = sub { return TRUE };
$code{'base.load_modules'}                           = sub { return TRUE };
$code{'base.reload_plugins'}                         = sub { return TRUE };
$code{'base.read_from_version_file'} = sub { return qw| same | };
$code{'base.cfg_bool'}               = sub { return FALSE };
$code{'base.cnt_s'}                  = sub { return $_[0] == 1 ? '' : 's' };

compile_module('base.cmd.reload');

sub seed_data {
    %data = (
        'system' => {
            'zenka'     => { 'name' => qw| nshell | },
            'conf_path' => qw| cfg |,
        },
        'base' => {
            'reload'   => { 'success' => { 'clean-code' => FALSE } },
            'interval' => {
                'cfg' => {
                    'type' => { 'tts-player-pos' => { 'start' => 0.021 } }
                }
            },
        },
        'callbacks' => { 'config_reloaded' => [qw| test.config_reloaded |] },
        'pulse'     => { 'cfg' => { 'keep' => qw| module-value | } },
        'nshell'    => {
            'cfg' => {
                'removed'      => qw| old-key |,
                'init_default' => qw| old-default |,
            },
            'state' => { 'term_cols' => 132 },
        },
    );
    @load_states = ();
    @log_calls   = ();
    $init_calls  = 0;
    $reply       = {};
}

seed_data();
my $result = $code{'base.cmd.reload'}
    ->( { 'args' => qw| init |, 'session_id' => 7 } );
is_deeply( \@load_states, [qw| cleared |],
    'init clears before file loading' );
ok( !exists $data{'nshell'}{'cfg'}{'removed'}, 'removed own key stays gone' );
is( $data{'nshell'}{'cfg'}{'from_file'}, 'file', 'file value rebuilt' );
is( $data{'nshell'}{'cfg'}{'init_default'},
    'file-wins', 'file value wins over init default' );
is( $data{'nshell'}{'cfg'}{'init_only'}, 'default', 'init default rebuilt' );
is( $data{'nshell'}{'cfg'}{'callback_default'},
    'callback', 'config callback default rebuilt' );
is( $data{'nshell'}{'state'}{'term_cols'},
    132, 'moved terminal runtime state survives' );
is( $data{'base'}{'interval'}{'cfg'}{'type'}{'tts-player-pos'}{'start'},
    0.021, 'module interval config survives' );
is( $data{'pulse'}{'cfg'}{'keep'},
    'module-value', 'other module cfg survives' );
is( $init_calls,      1,      'init ran once' );
is( $reply->{'mode'}, 'data', 'init reload completed' );
is( scalar(
        grep {
                    $ARG->[0] =~ m|^\d+$|
                and $ARG->[0] == 1
                and $ARG->[1] =~ m|cleared [+] rebuilt|
        } @log_calls
    ),
    1,
    'one level 1 cleared and rebuilt log line'
);

seed_data();
$reply  = {};
$result = $code{'base.cmd.reload'}
    ->( { 'args' => qw| config |, 'session_id' => 8 } );
is_deeply( \@load_states, [qw| present |], 'config-only skips the clear' );
is( $data{'nshell'}{'cfg'}{'removed'},
    'old-key',
    'config-only retains a removed own key and command overrides' );
is( $data{'nshell'}{'cfg'}{'from_file'}, 'file', 'config-only loads files' );
is( $data{'nshell'}{'state'}{'term_cols'}, 132,  'config-only keeps state' );
is( $init_calls, 0, 'config-only does not run init' );
is( scalar(
        grep {
                    $ARG->[0] =~ m|^\d+$|
                and $ARG->[0] == 1
                and $ARG->[1] =~ m|cleared [+] rebuilt|
        } @log_calls
    ),
    0,
    'config-only has no cleared and rebuilt log line'
);

seed_data();
$reply  = {};
$result = $code{'base.cmd.reload'}
    ->( { 'args' => qw| all |, 'session_id' => 9 } );
is_deeply( \@load_states, [qw| cleared |], 'all also clears before loading' );
ok( !exists $data{'nshell'}{'cfg'}{'removed'},
    'all drops the removed own key' );
is( $data{'nshell'}{'cfg'}{'init_only'}, 'default', 'all rebuilds defaults' );
is( $data{'nshell'}{'state'}{'term_cols'}, 132,     'all keeps moved state' );
is( $data{'base'}{'interval'}{'cfg'}{'type'}{'tts-player-pos'}{'start'},
    0.021, 'all keeps module interval config' );
is( $init_calls,      1,      'all runs init once' );
is( $reply->{'mode'}, 'data', 'full reload completed' );

done_testing();

#,,..,,..,,,.,,,,,.,,,,.,,.,,,,..,...,,..,,..,..,,...,...,.,.,,..,..,,,..,.,,,
#YPBMI637OOW7INZ45DTFXDJ5U3VUOD32Z6OWWPAJWP3F2QKE7XSHXLL4U4XEUPGBOJFY2VAAXWKFO
#\\\|SZFO54Z3VCJL6KAZXMWYZQ47N46SLAES35NVN3UMXSOXM4Y52K6 \ / AMOS7 \ YOURUM ::
#\[7]EANPQF5UPJKE5MZARRJVKPBQ2Z4QIIJNCMPARWTJB36PNRHI3QBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
