#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## missing event action plugins warn once and notify once until recovered ##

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
}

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

my ( @logged, @notices, @ran );

sub fmt_log {
    my @a     = @ARG;
    my $level = $a[0] =~ m|\A\d+\z| && @a > 1 ? shift @a : 1;
    my $fmt   = shift @a;
    return "[$level] " . ( @a ? sprintf( $fmt, @a ) : $fmt );
}

$code{'base.log'}           = sub { push @logged, fmt_log(@ARG); TRUE };
$code{'base.logs'}          = sub { push @logged, fmt_log(@ARG); TRUE };
$code{'dependency.ok'}      = sub {TRUE};
$code{'events.notify.send'} = sub {
    push @notices, $_[0]{'text'};
    return 'aware';
};

load_module($ARG)
    for qw| events.plugin.missing events.plugin.registry events.fire |;

sub add_action {
    my $type = shift;
    $code{"plugin.events.action.$type"} = sub {
        {   'name'     => $type,
            'kind'     => 'action',
            'describe' => 'test action',
            'run'      => sub { push @ran, $type; TRUE }
        }
    };
}

sub fire_missing {
    return $code{'events.fire'}->(
        {   'ev_id'   => 1,
            'ev_type' => 'at',
            'entry'   => {
                'name'   => 'test-entry',
                'action' => { 'type' => 'send-command' }
            }
        }
    );
}

sub level_zero {
    return grep {m{\A\[0\]}} @logged;
}

%data = ();
$code{'events.plugin.registry'}->();
fire_missing();
fire_missing();
ok( level_zero() == 1 && @notices == 1,
    'empty registry : repeated fires produce one warning and one notice' );
ok( $notices[0] eq 'events : no action plugins loaded',
    'empty registry : the notice names the missing registry'
);

add_action('send-command');
ok( fire_missing() && join( ' ', @ran ) eq 'send-command',
    'recovery : the action runs when its plugin appears'
);
ok( !exists $data{'events'}{'plugin'}{'missing'}{'*'},
    'recovery : the empty registry warning is re-armed'
);

delete $code{'plugin.events.action.send-command'};
add_action('notify');
fire_missing();
fire_missing();
my @type_logs    = grep {m{no action plugin 'send-command' loaded}} @logged;
my @type_notices = grep {m{no action plugin 'send-command' loaded}} @notices;
ok( @type_logs == 1 && @type_notices == 1,
    'missing type : a non-empty registry warns and notifies once per type' );

add_action('send-command');
$code{'events.plugin.registry'}->();
delete $code{'plugin.events.action.send-command'};
fire_missing();
@type_logs    = grep {m{no action plugin 'send-command' loaded}} @logged;
@type_notices = grep {m{no action plugin 'send-command' loaded}} @notices;
ok( @type_logs == 2 && @type_notices == 2,
    'missing type : recovery and loss produces a fresh warning and notice' );

delete $code{'plugin.events.action.notify'};
$code{'events.plugin.registry'}->();
ok( scalar( grep {m{no action plugins loaded}} @notices ) == 2,
    'empty registry : recovery and loss produces a fresh notice'
);

say "1..", $pass + $fail;
say "# pass $pass fail $fail";
exit( $fail ? 1 : 0 );

#,,,,,,.,,..,,,.,,..,,,.,,..,,,.,,..,,,,.,,,,,..,,...,...,.,.,,..,.,,,...,..,,
#CBUOY4GHPOVHEDP2OP7FAGI3DLUNY2OWME44L5AGIKMEZFPWNO3UL34BOUHE2EAQSUZULEUEE3RSQ
#\\\|PFCYRFMT5JA4HWCDVSX6ZABO7JMIWGM2NWZOEF4DTRMHYPAQDCC \ / AMOS7 \ YOURUM ::
#\[7]ULNOXAHE6QCZ2A4Y44HMT3FZHZTYKJDWBEUWWPSVU4LS5HCBBGAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
