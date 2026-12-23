#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## plugin reload, start command comparison and the reload reply ##

use File::Spec;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;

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

use AMOS7::Config;
use constant TRUE  => 5;
use constant FALSE => 0;

my $root_path = $main::root_path;
our %code;
our %data;
our $call;
our $reply;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $cond, $name ) = @ARG;
    if   ($cond) { $pass++; say "ok   - $name" }
    else         { $fail++; say "FAIL - $name" }
    return $cond;
}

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

sub load_module {
    my $name = shift;
    my $path = File::Spec->catfile( $root_path, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $src = <$fh>;
    close $fh;
    $src =~ s{\n#[^\n]*\z}{\n} while $src =~ m{\n#[,\[\\|:][^\n]*\z};
    my @seg = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $src, -1;

    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $sub = eval "sub { ${\(join '', @seg)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

my @logged;

sub fmt_log {
    my @a     = @ARG;
    my $level = $a[0] =~ m|\A\d+\z| && @a > 1 ? shift @a : 1;
    my $fmt   = shift @a;
    return "[$level] " . ( @a ? sprintf( $fmt, @a ) : $fmt );
}

$code{'base.log'}  = sub { push @logged, fmt_log(@ARG); TRUE };
$code{'base.logs'} = sub { push @logged, fmt_log(@ARG); TRUE };
$code{'base.s_warn'}
    = sub { push @logged, 'warn ' . sprintf( shift, @ARG ); TRUE };
$code{'base.perlmod.loaded'}          = sub {TRUE};
$code{'base.perlmod.load'}            = sub {TRUE};
$code{'base.access.special-user-map'} = sub {undef};
$code{'base.cnt_s'}                   = sub {''};

load_module($ARG)
    for qw| base.parser.config base.reload_values base.reload_plugins
    base.cmd.reload |;

## startup command lines are captured, quoted brackets are not commands ##

my $cfg_name  = 'zenki/test/zenka.v7';
my @start_cfg = (
    'modules.load = base',
    '[load_modules:<modules.load>]',
    "literal = '[not.a.command]'",
    '[init_modules]',
    '[root.drop_privs:<system.amos-zenka-user>]'
);
%data = (
    'system' => {
        'zenka' => { 'name' => 'test', 'verbosity' => { 'console' => 0 } },
        'path'  => { 'rel'  => { 'cur_zenka_cfg' => $cfg_name } },
        'conf_path' => '/cfg'
    },
    'base' => {
        'config_parser' => {
            'cfg_name' => $cfg_name,
            'cfg_type' => 'start_cfg'
        }
    }
);
$code{'base.load_modules'}    = sub {TRUE};
$code{'base.code.exists'}     = sub {FALSE};
$code{'base.load_plugins'}    = sub {0};
$code{'base.init_modules'}    = sub {TRUE};
$code{'base.root.drop_privs'} = sub {TRUE};
$code{'base.parser.config'}->( \@start_cfg );
my $snapshot = $data{'base'}{'zenka'}{'start_commands'};
ok( ref $snapshot eq 'ARRAY' && @{$snapshot} == 3,
    'startup : the zenka.v7 command lines are kept'
);
ok( !grep( {m{not\.a\.command}} @{$snapshot} ),
    'startup : a quoted bracket string is not a command'
);

my @current_cfg = @start_cfg;
$code{'base.get_file'}       = sub {@current_cfg};
$code{'base.extract_values'} = sub { scalar @{ $_[1] } };
@logged                      = ();
ok( $code{'base.reload_values'}->( '', $cfg_name )
        && !exists $data{'base'}{'zenka'}{'start_commands_changed'},
    'reload : unchanged start commands stay quiet'
);

$current_cfg[3] = '[init_modules:extra]';
push @current_cfg, '[base.get_session_id]';
@logged = ();
$code{'base.reload_values'}->( '', $cfg_name );
my $changed = $data{'base'}{'zenka'}{'start_commands_changed'};
ok( ref $changed eq 'ARRAY'
        && grep( { $ARG eq '[init_modules:extra]' } @{$changed} )
        && grep( { $ARG eq '[base.get_session_id]' } @{$changed} )
        && grep( { $ARG eq 'removed : [init_modules]' } @{$changed} ),
    'reload : changed, new and removed command lines are reported'
);
ok( scalar(
        grep {m{\[0\] zenka\.v7 start commands changed : restart needed \[}}
            @logged
    ) == 1,
    'reload : the restart warning is one level 0 log line'
);

## new namespaces and new modules of a known namespace load before reload ##

my @source_files = qw|
    plugin.events.action.send-command
    plugin.events.action.notify
    plugin.events.source.timetable
    plugin.other.action.foo
    base.log
    |;
my @load_calls;
$code{'base.code.file_list'} = sub {@source_files};
$code{'base.sort'}           = sub {
    my @items;
    foreach my $item (@ARG) {
        push @items, ref $item eq 'HASH' ? keys %{$item} : $item;
    }
    return sort @items;
};
$code{'base.load_plugins'} = sub {
    push @load_calls, 'new:' . join( ',', @_ );
    foreach my $name (@_) {
        $data{'plugins'}{'status'}{$name} //= {};
        $code{$name} = sub {TRUE};
    }
    return 0;
};
$code{'base.load_code'} = sub {
    push @load_calls, 'reload:' . join( ',', @_ );
    return ( scalar @_, 0 );
};

%data = (
    'plugins' => {
        'load'   => 'plugin.events plugin.other',
        'status' => { 'plugin.events' => {} }
    },
    'callbacks' =>
        { 'end_code' => [ 'plugin.events.action.send-command', 'base.end' ] }
);
$code{'plugin.events.action.send-command'} = sub {TRUE};
$code{'plugin.events.source.timetable'}    = sub {TRUE};
@load_calls                                = ();
@logged                                    = ();
ok( $code{'base.reload_plugins'}->(), 'plugins : reload succeeds' );
ok( join( ' ', $data{'plugins'}{'reload'}{'stats'}->@{ 'new', 'reloaded' } )
        eq '2 2',
    'plugins : two new modules and two known modules are counted'
);
ok( @load_calls == 2
        && $load_calls[0] eq
        'new:plugin.events.action.notify,plugin.other.action.foo'
        && $load_calls[1] eq 'reload:plugin.events.action.send-command,'
        . 'plugin.events.source.timetable',
    'plugins : concrete new modules load before the known modules reload'
) or say "#   @load_calls";
ok( exists $data{'plugins'}{'status'}{'plugin.events.action.notify'}
        && exists $data{'plugins'}{'status'}{'plugin.other.action.foo'},
    'plugins : new modules join the status registry'
);
ok( join( ' ', $data{'callbacks'}{'end_code'}->@* ) eq 'base.end',
    'plugins : only plugin end callbacks are purged'
);
ok( scalar( grep {m{reload_plugins : 2 new, 2 reloaded}} @logged ) == 1,
    'plugins : the counts are logged' );

$data{'plugins'}{'load'} = 'plugin.events';
@load_calls              = ();
@logged                  = ();
$code{'base.reload_plugins'}->();
ok( scalar(
        grep {
            m{plugin 'plugin.other.action.foo' removed from plugins.load, still loaded}
        } @logged
        ) == 1
        && exists $code{'plugin.other.action.foo'},
    'plugins : a removed entry stays loaded and is logged'
);
ok( $load_calls[0] =~ m{plugin.other.action.foo},
    'plugins : the removed entry is still reloaded'
);

push @source_files, 'plugin.events.action.deferred';
$code{'plugin.events.action.deferred'}                          = sub {TRUE};
$data{'code'}{'plugin.events.action.deferred'}{'deferred_stub'} = 1;
@load_calls                                                     = ();
$code{'base.reload_plugins'}->();
ok( $load_calls[0] eq 'new:plugin.events.action.deferred',
    'plugins : a deferred new module is loaded for real'
);

## the command reply carries counts and the restart notice ##

$code{'base.reload_plugins'} = sub {
    $data{'plugins'}{'reload'}{'stats'} = { 'new' => 2, 'reloaded' => 4 };
    return TRUE;
};
$data{'base'}{'zenka'}{'start_commands_changed'} = ['[init_modules:extra]'];
$call  = { 'args' => 'plugins', 'session_id' => 7 };
$reply = {};
$code{'base.cmd.reload'}->();
ok( $reply->{'data'}
        =~ m{plugin reload  \[ success \] \[ 2 new, 4 reloaded \]},
    'reply : plugin counts are included'
);
ok( $reply->{'data'} =~ m{zenka\.v7 start commands changed : restart needed},
    'reply : the restart notice is included'
);

say "1..", $pass + $fail;
say "# pass $pass fail $fail";
exit( $fail ? 1 : 0 );

#,,..,...,,.,,..,,,..,..,,,,.,..,,.,.,,,,,,.,,..,,...,...,,,,,,,,,,.,,...,...,
#W5KWIWXJ2ZXM2QYHOW33XARFF3UAKDCN75JHFSHT2TKLPCV4VD4K4IQHMN36AX6J2I5H4YYL42WLW
#\\\|MTS6T7OF6XQZAVG5O462UW6O544I5HXJTPRV3VOITLLVJKE6RHR \ / AMOS7 \ YOURUM ::
#\[7]JCORJWDHXXJ36H5K3KJWWUZAPO56ESFPQZYTXLA2AQULHTRNDMCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
