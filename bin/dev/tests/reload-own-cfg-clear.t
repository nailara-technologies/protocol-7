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
my ( $current_start_commands, $reload_start_commands_changed );

$code{'base.log'}  = sub { return TRUE };
$code{'base.logs'} = sub {
    push @log_calls, [@ARG];
    return TRUE;
};
$code{'base.code.exists'}
    = sub { return ( $_[0] // '' ) eq qw| test.config_reloaded | };
$code{'base.current_start_commands'} = sub { return $current_start_commands };
$code{'base.reload_config'}          = sub {
    push @load_states,
        exists $data{'nshell'}{'cfg'} ? qw| present | : qw| cleared |;
    $data{'nshell'}{'cfg'}{'from_file'}    = qw| file |;
    $data{'nshell'}{'cfg'}{'init_default'} = qw| file-wins |;
    $data{'base'}{'zenka'}{'start_commands_changed'}
        = $reload_start_commands_changed
        if defined $reload_start_commands_changed;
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
                'removed'          => qw| old-key |,
                'command_override' => qw| keep |,
                'init_default'     => qw| old-default |,
            },
            'state' => { 'term_cols' => 132 },
        },
    );
    @load_states                   = ();
    @log_calls                     = ();
    $init_calls                    = 0;
    $current_start_commands        = undef;
    $reload_start_commands_changed = undef;
    $reply                         = {};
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
is( $data{'nshell'}{'cfg'}{'command_override'},
    'keep', 'config-only retains intentional command overrides' );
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

seed_data();
$data{'base'}{'zenka'}{'start_commands'}   = [qw| [load_modules] |];
$data{'nshell'}{'cfg'}{'from_new_include'} = qw| kept |;
$current_start_commands
    = [qw| [load_config_file:'zenki/nshell/new'] [load_modules] |];
$reload_start_commands_changed
    = [qw| [load_config_file:'zenki/nshell/new'] |];
$reply  = {};
$result = $code{'base.cmd.reload'}
    ->( { 'args' => qw| init |, 'session_id' => 10 } );
is_deeply( \@load_states, [qw| present |],
    'changed start commands prevent the own cfg clear' );
is( $data{'nshell'}{'cfg'}{'from_new_include'},
    'kept', 'cfg keys from a new include survive until restart' );
is( $data{'nshell'}{'cfg'}{'from_file'}, 'file', 'files still reload' );
like(
    $reply->{'data'},
    qr{start commands changed : restart needed},
    'the restart-needed reply stays'
);
is( scalar(
        grep {
                    $ARG->[0] =~ m|^\d+$|
                and $ARG->[0] == 1
                and $ARG->[1] =~ m|cleared [+] rebuilt|
        } @log_calls
    ),
    0,
    'a preserved own cfg has no cleared and rebuilt log line'
);
is( $init_calls, 1, 'init still runs with changed start commands' );

done_testing();

#,,,,,,.,,..,,..,,..,,.,,,..,,,,,,...,,,,,..,,..,,...,...,...,,,.,.,,,...,...,
#6EPHF7WKZEN2WPCFIKO432F5ZBARUP6C7X4A63BICC4TNIE77CCXPGGGAOTEERJCLPYGZTAKG5FNG
#\\\|7NT5VEKL4XZAX2FCOANEEIRKJS3EZRVRE4TJAKMVNXCTWYV2M2V \ / AMOS7 \ YOURUM ::
#\[7]ZX3UG5IC7FRI7TARLFHTEQQBW6DTK4W4KT2VNNDOAZKB7T5PJKDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
