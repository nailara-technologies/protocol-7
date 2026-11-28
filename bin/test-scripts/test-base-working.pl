#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## base.working registry, generic command and the two first adopters ##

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

load_module($ARG) for qw| base.cfg_bool base.working.add base.working.remove
    base.working.list base.cmd.working invoke-web.working
    jobsite.working.sync |;

sub answer {
    return $code{'base.cmd.working'}->()->{'data'} =~ s{\n\z}{}r;
}

%data = ( 'system' => { 'zenka' => { 'name' => 'example' } } );
ok( answer() eq 'unknown', 'command : unadopted zenka answers unknown' );
ok( !$code{'base.working.add'}->( 'bad key', 'text' )
        && !$code{'base.working.add'}->( 'good', "two\nlines" )
        && answer() eq 'unknown',
    'registry : invalid keys and multiline text do not adopt'
);
ok( $code{'base.working.add'}->( 'render', 'item 7' )
        && answer() eq 'working : render item 7',
    'command : the first add adopts and reports the item'
);
$code{'base.working.add'}->( 'queue', '2 pending' );
ok( answer() eq "working : queue 2 pending\nworking : render item 7",
    'command : registry items are sorted, one per line'
);
my $items = $code{'base.working.list'}->();
ok( ref $items eq 'ARRAY' && @$items == 2, 'list : both items are returned' );
$code{'base.working.remove'}->('render');
$code{'base.working.remove'}->('queue');
ok( answer() eq 'idle', 'command : removing the last item leaves idle' );

%data = (
    'system'  => { 'zenka' => { 'name' => 'example' } },
    'example' => {
        'cfg' => { 'working_adopted' => 'yes', 'working_hook' => 'test.hook' }
    }
);
$code{'test.hook'} = sub { [] };
ok( answer() eq 'idle',
    'command : config adoption with an empty hook is idle' );
$code{'test.hook'} = sub {
    [ { 'key' => 'scan', 'text' => '3 categories' } ];
};
ok( answer() eq 'working : scan 3 categories',
    'command : an adopted hook contributes items'
);
$code{'test.hook'} = sub { die "no state\n" };
ok( answer() eq 'unknown', 'command : a failed hook cannot claim idle' );

{

    package FakeQueue;
    sub new             { bless {}, shift }
    sub selectrow_array {2}
}
$code{'invoke-web.queue.db'} = sub { FakeQueue->new };
$code{'invoke-web.api'}      = sub { die "working called the api\n" };
%data                        = (
    'system'     => { 'zenka' => { 'name' => 'invoke-web' } },
    'invoke-web' => {
        'cfg' => {
            'working_adopted' => 'yes',
            'working_hook'    => 'invoke-web.working'
        },
        'status'   => 'running',
        'render'   => { 'item' => 42 },
        'progress' => '3/20'
    }
);
ok( answer() eq "working : queue 2 pending\n"
        . 'working : render item 42 [ 3 of 20 steps ]',
    'invoke-web : item id, steps and pending count use local state'
);
$data{'invoke-web'}{'render'}{'done'} = TRUE;
$code{'invoke-web.queue.db'} = sub {undef};
ok( answer() eq 'working : queue pending count unavailable',
    'invoke-web : unreadable pending state stays a reason'
) or say '#   ' . answer();
$data{'invoke-web'}{'status'} = 'idle';
ok( answer() eq 'idle', 'invoke-web : a stopped process reports no work' );

%data = (
    'system'  => { 'zenka' => { 'name' => 'jobsite' } },
    'jobsite' => {
        'cfg'   => { 'working_adopted' => 'yes' },
        'cycle' => 'assessing'
    }
);
$code{'jobsite.working.sync'}->();
ok( answer() eq 'working : cycle assessing',
    'jobsite : an assessment cycle is registered'
);
$data{'jobsite'}{'cycle'} = 'scanning';
$code{'jobsite.working.sync'}->();
ok( answer() eq 'working : cycle scanning', 'jobsite : a scan replaces it' );
$data{'jobsite'}{'cycle'} = 'idle';
$code{'jobsite.working.sync'}->();
ok( answer() eq 'idle', 'jobsite : returning to idle removes the cycle' );

say "1..", $pass + $fail;
say "# pass $pass fail $fail";
exit( $fail ? 1 : 0 );

#,,.,,..,,...,,..,,,.,,.,,.,.,,..,.,,,,..,,,.,..,,...,.,.,..,,,.,,...,,..,...,
#5Y635DJP5TJNAMUKVV3CKXDLLV6TRQI33IUMAHX2NC7NJYZJOGY77IKEEAOZCOE2ZQERB5R4GKRBM
#\\\|ETSZNEYB7XSL7K76MP72RLT3MUDOQRPHSDRFBFZQLXEQMV432MP \ / AMOS7 \ YOURUM ::
#\[7]5XUFXFG3GPHWZPIOQ6E7UWIEKJDQYNVVVHNUQTXU7352T4F6QEAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
