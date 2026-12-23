#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## orbital reply handlers : real modules, both reply shapes    ##
## [ route-send cmd + call_args.args, hand-built mode \ data ] ##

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

use constant TRUE  => 5;
use constant FALSE => 0;

my $root_path = $main::root_path;
our %data;
our %code;
our $call;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $cond, $name ) = @ARG;
    die "ok() without a name\n" if @ARG != 2;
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

sub compile_source {
    my ( $src, $name ) = @ARG;
    $src =~ s{\n#[^\n]*\z}{\n} while $src =~ m{\n#[,\[\\|:][^\n]*\z};
    my @seg = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $src, -1;
    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $sub = eval qq|#line 1 "src/$name"\nsub { ${\(join '', @seg)} }|;
    die "compile error : $EVAL_ERROR" if $EVAL_ERROR;
    return $sub;
}

sub read_file {
    my $path = shift;
    open my $fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $src = <$fh>;
    close $fh;
    return $src;
}

sub load_module {
    my $name = shift;
    $code{$name} = compile_source( read_file("$root_path/src/$name"), $name );
    return;
}

load_module($_) for qw|
    base.reply.mode_text
    discover.orbital.handler.local_p7ref_reply
    discover.orbital.request_backoff
    external.handler.orbital_connect_reply
    |;

my @logs;
my %called;
$code{'base.logs'} = sub { push @logs, [@ARG]; return };
$code{'base.time'} = sub { return 1000 };
$code{'event.add_timer'}
    = sub { $called{'add_timer'}++; return bless {}, 'fake_timer' };
$code{'external.orbital.push_update'}
    = sub { $called{'push_update'}++; return };
$code{'external.orbital.schedule_retry'}
    = sub { $called{'schedule_retry'}++; return };
$code{'external.orbital.sync_grid_fragment'}
    = sub { $called{'sync_grid'}++; return };

## route-send shape : cmd + call_args.args [ data only for SIZE ] ##
sub routed {
    my ( $cmd, $text, $params, $size ) = @ARG;
    my $call = {
        'sid'       => 'x',
        'cmd'       => $cmd,
        'call_args' => { 'args' => $size ? '' : $text },
        'params'    => $params // {}
    };
    $call->{'data'} = \$text if $size;
    return $call;
}

## hand-built shape : mode + data ##
sub built {
    my ( $mode, $text, $params ) = @ARG;
    return { 'mode' => $mode, 'data' => $text, 'params' => $params // {} };
}

## discover : local p7ref ##
sub reset_discover {
    $data{'discover'}{'cfg'}{'orbital'}{'retry_interval'}     = 13;
    $data{'discover'}{'cfg'}{'orbital'}{'retry_interval_max'} = 900;
    $data{'discover'}{'orbital'}{'retry_interval'}            = 13;
    $data{'discover'}{'orbital'}{'retry_after'}               = 0;
    delete $data{'discover'}{'orbital'}{'local_p7ref'};
    return;
}

for my $shape (
    [ 'routed', sub { routed( 'FALSE', 'nodes not ready' ) } ],
    [ 'built',  sub { built( 'false', 'nodes not ready' ) } ]
) {
    reset_discover();
    my $r = $code{'discover.orbital.handler.local_p7ref_reply'}
        ->( $shape->[1]->() );
    ok( !defined $r, "$shape->[0] FALSE : no p7ref" );
    ok( $data{'discover'}{'orbital'}{'retry_after'} > 0,
        "$shape->[0] FALSE : backs off" );
}

for my $shape (
    [ 'routed', sub { routed( 'SIZE', " NODE:abc:1 \n", {}, 1 ) } ],
    [ 'built',  sub { built( 'size', " NODE:abc:1 \n" ) } ]
) {
    reset_discover();
    $data{'discover'}{'orbital'}{'retry_interval'} = 40;
    my $r = $code{'discover.orbital.handler.local_p7ref_reply'}
        ->( $shape->[1]->() );
    ok( ( $r // '' ) eq 'NODE:abc:1', "$shape->[0] SIZE : p7ref trimmed" );
    ok( $data{'discover'}{'orbital'}{'retry_interval'} == 13,
        "$shape->[0] SIZE : backoff reset" );
}

reset_discover();
$code{'discover.orbital.handler.local_p7ref_reply'}
    ->( routed( 'SIZE', '', {}, 1 ) );
ok( $data{'discover'}{'orbital'}{'retry_after'} > 0,
    'empty p7ref : backs off, not a success'
);

## external : connect step ##
for my $shape (
    [ 'routed', sub { routed( 'TRUE', "tronk added encrypted", @ARG ) } ],
    [ 'built',  sub { built( 'true', "tronk added encrypted", @ARG ) } ]
) {
    %called = ();
    $data{'external'}{'connections'} = { 'n1' => { 'status' => 'pending' } };
    $code{'external.handler.orbital_connect_reply'}
        ->( $shape->[1]->( { 'name' => 'n1' } ) );
    my $c = $data{'external'}{'connections'}{'n1'};
    ok( $c->{'status'} eq 'connected',      "$shape->[0] TRUE : connected" );
    ok( ( $c->{'encrypted'} // 0 ) == TRUE, "$shape->[0] TRUE : encrypted" );
    ok( $called{'sync_grid'}, "$shape->[0] TRUE : grid sync requested" );
}

for my $shape (
    [ 'routed', sub { routed( 'FALSE', 'bad pkey', @ARG ) } ],
    [ 'built',  sub { built( 'false', 'bad pkey', @ARG ) } ]
) {
    %called                          = ();
    @logs                            = ();
    $data{'external'}{'connections'} = { 'n1' => { 'status' => 'pending' } };
    $code{'external.handler.orbital_connect_reply'}
        ->( $shape->[1]->( { 'name' => 'n1' } ) );
    ok( $data{'external'}{'connections'}{'n1'}{'status'} eq 'failed',
        "$shape->[0] FALSE : failed" );
    ok( $called{'schedule_retry'}, "$shape->[0] FALSE : retry scheduled" );
    ok( ( grep { ( $ARG->[-1] // '' ) eq 'bad pkey' } @logs ),
        "$shape->[0] FALSE : reason logged" );
}

## external : grid sync step ##
my $table = "hostname  p7ref  x\n------\nhost-a "
    . " NODE:a:1  z\nhost-b  NODE:b:1  z\n";
for my $shape (
    [ 'routed', sub { routed( 'SIZE', $table, @ARG, 1 ) } ],
    [ 'built',  sub { built( 'size', $table, @ARG ) } ]
) {
    $data{'discover'}{'orbital'}{'known'} = {};
    $code{'external.handler.orbital_connect_reply'}
        ->( $shape->[1]->( { 'name' => 'n1', 'step' => 'grid_sync' } ) );
    my $k = $data{'discover'}{'orbital'}{'known'};
    ok( exists $k->{'host-a'} && exists $k->{'host-b'},
        "$shape->[0] grid sync : two hosts stored"
    );
    ok( ( $k->{'host-a'}{'p7ref'} // '' ) eq 'NODE:a:1',
        "$shape->[0] grid sync : p7ref column"
    );
}

$data{'discover'}{'orbital'}{'known'} = {};
$code{'external.handler.orbital_connect_reply'}->(
    routed(
        'FALSE',
        "host-x NODE:x:1 z\n",
        { 'name' => 'n1', 'step' => 'grid_sync' }
    )
);
ok( !%{ $data{'discover'}{'orbital'}{'known'} },
    'grid sync FALSE : nothing stored'
);

say "\n$pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,,,.,,,,,,.,,,..,,..,.,,,,.,,..,,..,,...,..,,...,..,,,..,..,,,,.,,.,,,..,
#4NWCDY2ND7B6EPX4NTPLHOQRYS2JJ6VXKQGJLJTF2TARJRQBKAL6SQHR3MAJLFIKHZXINQQUJVRXM
#\\\|FEIEUO4KDASEC7KY2NJHWKKICEYS6LQZG2JDT3KWXWAR2EKVYBY \ / AMOS7 \ YOURUM ::
#\[7]MIBCPGMUL3JPR4OHHALTJZZQHTOVTBZ37RM4DSZSELDUKVS4OCAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
