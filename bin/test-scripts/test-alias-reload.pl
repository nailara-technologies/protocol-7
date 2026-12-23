#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## source zenka aliases rebuild at start-up and after reload_values applies ##
## the new configuration. generated entries change, foreign aliases stay.   ##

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

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use constant TRUE  => 5;
use constant FALSE => 0;

my $root_path = $main::root_path;
our %code;
our %data;

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $cond, $name ) = @ARG;
    if   ($cond) { $pass++; say "ok   - $name" }
    else         { $fail++; say "FAIL - $name" }
    return $cond;
}

sub load_module {
    my $name = shift;
    my $path = File::Spec->catfile( $root_path, 'src', $name );
    open my $fh, '<', $path or die "cannot read $path : $OS_ERROR";
    my $src = join '', <$fh>;
    close $fh;
    my $translated = p7_syntax__translate($src);
    my $sub        = eval "sub {\n# line 1 \"$name\"\n$translated\n}";
    die "compile error in $name : $EVAL_ERROR" if not defined $sub;
    $code{$name} = $sub;
    return $sub;
}

my @logged;
$code{'base.logs'} = sub {
    my ( $level, $format, @args ) = @ARG;
    push @logged, @args ? sprintf( $format, @args ) : $format;
    return TRUE;
};

my $next_aliases = {};
$code{'base.reload_values'} = sub {
    $data{'setup'}{'aliases'} = { %{$next_aliases} };
    return TRUE;
};
$code{'base.load_host_config'} = sub { return TRUE };

my $setup_aliases = load_module('base.alias.setup_source_zenka');
load_module('base.reload_config');

$data{'system'}{'path'}{'rel'}{'cur_zenka_cfg'} = 'zenki/test/zenka.v7';
$data{'system'}{'config'}{'reload_order'}       = [];
$data{'alias'}                                  = {
    'foreign.keep'   => 'foreign.command',
    'foreign.marker' => 'custom SOURCE_ZENKA'
};
$data{'setup'}{'aliases'} = {
    'source_zenka'     => 'alpha beta',
    'source_zenka_sid' => 'gamma delta'
};

ok( $setup_aliases->() == TRUE, 'start-up : aliases are built' );
ok( $data{'alias'}{'alpha'} eq 'alpha SOURCE_ZENKA'
        && $data{'alias'}{'beta'} eq 'beta SOURCE_ZENKA',
    'start-up : source_zenka entries carry the source name'
);
ok( $data{'alias'}{'gamma'} eq 'gamma SOURCE_ZENKA SOURCE_SID'
        && $data{'alias'}{'delta'} eq 'delta SOURCE_ZENKA SOURCE_SID',
    'start-up : source_zenka_sid entries carry name and session id'
);
ok( $data{'alias'}{'foreign.keep'} eq 'foreign.command'
        && $data{'alias'}{'foreign.marker'} eq 'custom SOURCE_ZENKA',
    'start-up : foreign aliases stay intact'
);
ok( @logged == 1
        && $logged[0] =~ m{0 -> 2 source_zenka, 0 -> 2 source_zenka_sid},
    'start-up : one log line carries both counts'
);

@logged = ();
ok( $setup_aliases->() == FALSE && @logged == 0,
    'unchanged setup : no rewrite log'
);

$data{'alias'}{'alpha'} = 'manually.replaced';
$next_aliases = {
    'source_zenka'     => 'beta added',
    'source_zenka_sid' => 'gamma'
};
@logged = ();
ok( $code{'base.reload_config'}->() == TRUE,
    'reload : configuration succeeds'
);
ok( $data{'alias'}{'added'} eq 'added SOURCE_ZENKA',
    'reload : a new source_zenka command is active'
);
ok( !exists $data{'alias'}{'delta'},
    'reload : a removed generated alias is gone' );
ok( $data{'alias'}{'alpha'} eq 'manually.replaced',
    'reload : a manually replaced entry is foreign and stays'
);
ok( $data{'alias'}{'beta'} eq 'beta SOURCE_ZENKA'
        && $data{'alias'}{'gamma'} eq 'gamma SOURCE_ZENKA SOURCE_SID',
    'reload : retained generated aliases keep their variants'
);
ok( $data{'alias'}{'foreign.keep'} eq 'foreign.command'
        && $data{'alias'}{'foreign.marker'} eq 'custom SOURCE_ZENKA',
    'reload : foreign aliases stay intact'
);
ok( @logged == 1
        && $logged[0] =~ m{1 -> 2 source_zenka, 2 -> 1 source_zenka_sid},
    'reload : one log line reports the changed counts'
);

$next_aliases = {
    'source_zenka'     => 'added',
    'source_zenka_sid' => 'gamma beta'
};
@logged = ();
$code{'base.reload_config'}->();
ok( $data{'alias'}{'beta'} eq 'beta SOURCE_ZENKA SOURCE_SID',
    'reload : a command can move to the sid variant'
);

$next_aliases = {};
$code{'base.reload_config'}->();
ok( !exists $data{'alias'}{'beta'}
        && !exists $data{'alias'}{'gamma'}
        && !exists $data{'alias'}{'added'}
        && $data{'alias'}{'alpha'} eq 'manually.replaced'
        && $data{'alias'}{'foreign.keep'} eq 'foreign.command'
        && $data{'alias'}{'foreign.marker'} eq 'custom SOURCE_ZENKA',
    'reload : empty lists remove generated entries and keep foreign ones'
);

## source_zenka_kind : name and cube authentication kind ##
$next_aliases = {
    'source_zenka'      => 'added',
    'source_zenka_kind' => 'epsilon zeta'
};
@logged = ();
$code{'base.reload_config'}->();
ok( $data{'alias'}{'epsilon'} eq 'epsilon SOURCE_ZENKA SOURCE_KIND'
        && $data{'alias'}{'zeta'} eq 'zeta SOURCE_ZENKA SOURCE_KIND',
    'reload : source_zenka_kind entries carry name and kind'
);
ok( @logged == 1 && $logged[0] =~ m{0 -> 2 source_zenka_kind},
    'reload : the log counts source_zenka_kind separately'
);
$next_aliases = { 'source_zenka' => 'added epsilon' };
$code{'base.reload_config'}->();
ok( $data{'alias'}{'epsilon'} eq 'epsilon SOURCE_ZENKA'
        && !exists $data{'alias'}{'zeta'},
    'reload : kind entries are generated, so they move and go away'
);

## source_zenka_kind_sid : name, kind, then the sending session id ##
$next_aliases = {
    'source_zenka_kind'     => 'epsilon',
    'source_zenka_kind_sid' => 'eta'
};
@logged = ();
$code{'base.reload_config'}->();
ok( $data{'alias'}{'eta'} eq 'eta SOURCE_ZENKA SOURCE_KIND sid:SOURCE_SID'
        && $data{'alias'}{'epsilon'} eq 'epsilon SOURCE_ZENKA SOURCE_KIND',
    'reload : source_zenka_kind_sid entries carry name, kind and sid'
);
ok( @logged == 1 && $logged[0] =~ m{0 -> 1 source_zenka_kind_sid},
    'reload : the log counts source_zenka_kind_sid separately'
);
$next_aliases = { 'source_zenka_kind' => 'epsilon' };
$code{'base.reload_config'}->();
ok( !exists $data{'alias'}{'eta'},
    'reload : kind_sid entries are generated, so they go away' );
$next_aliases = {};
$code{'base.reload_config'}->();

my $handler_path
    = File::Spec->catfile( $root_path, 'src', 'base.handler.command' );
open my $handler_fh, '<', $handler_path
    or die "cannot read $handler_path : $OS_ERROR";
my $handler_src = join '', <$handler_fh>;
close $handler_fh;
ok( $handler_src =~ m|\$session->\{'auth'\}\{'method'\}.{0,40}zenka|s
        && $handler_src =~ m{SOURCE_KIND\s*\|\s*=>\s*\$source_kind},
    'handler : SOURCE_KIND comes from the session auth method'
);
ok( $handler_src =~ m{SOURCE_SID\s*\|\s*=>\s*\$id,}
        && $handler_src =~ m{s\|\$ARG\|\$args_map->\{\$ARG\}\|g},
    'handler : SOURCE_SID is replaced anywhere, sid:SOURCE_SID included'
);
ok( $handler_src =~ m{s\{\\A\(\?:kind:},
    'handler : a caller-sent leading kind word is dropped' );

my $init_path = File::Spec->catfile( $root_path, 'src', 'base.init_code' );
open my $init_fh, '<', $init_path or die "cannot read $init_path : $OS_ERROR";
my $init_src = join '', <$init_fh>;
close $init_fh;
ok( $init_src =~ m{<\[base\.alias\.setup_source_zenka\]>;},
    'start-up : base.init_code calls the shared helper'
);

my @missing;
for my $path ( glob("$root_path/cfg/zenki/*/subroutines.load-early") ) {
    open my $fh, '<', $path or die "cannot read $path : $OS_ERROR";
    my @lines = <$fh>;
    close $fh;
    next if !grep {m{^base\.(?:init_code|reload_config)$}} @lines;
    push @missing, $path
        if !grep {m{^base\.alias\.setup_source_zenka$}} @lines;
}
ok( !@missing, 'load-early : every affected zenka compiles the helper' );
say "missing : $_" for @missing;

say sprintf ':: %d checks, %d failed', $pass + $fail, $fail;
exit( $fail ? 1 : 0 );

#,,..,,,.,.,.,...,..,,...,...,,.,,..,,.,.,.,,,..,,...,...,.,.,.,,,.,,,.,.,,..,
#YJ6VKKCCAQOMUM4GGJZCM5GIWEUE564GIH65SVUXUTUS4TWTIQW7Y6JHZBWSDRM73E4FJ45FF2UJ6
#\\\|PDCDLURAU765EW2UZYRXUYLTLCOKJONTOPLASH4EBB7BJASP75Y \ / AMOS7 \ YOURUM ::
#\[7]VRAFSWBLDLPXPGJA4GT53XYOITRPWFPSEO6KXQZIOX56FOUFJYCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
