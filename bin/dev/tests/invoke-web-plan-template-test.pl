#!/usr/bin/perl
## [:< ##
## standalone invoke-web plan template tests [ stubbed zenka dir, sqlite ] ##

use v5.32;
use strict;
use warnings;
use utf8;
use English    qw| -no_match_vars |;
use open       qw| :std :encoding(UTF-8) |;
use Cwd        qw| abs_path |;
use FindBin    qw| $Bin |;
use File::Temp qw| tempdir |;
use File::Path qw| make_path |;
use DBI;
use DBD::SQLite;
use JSON::XS;
use Test::More;
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data, @logs, @submitted, @replies );
our $call;

sub load_module {
    my ($name) = @_;
    my $path = "$root/src/$name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    my $cref = eval "sub {\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
    return $cref;
}

my $tmp   = tempdir( CLEANUP => 1 );
my $zdir  = "$tmp/zenka";
my $json  = JSON::XS->new->canonical(1)->utf8(0);
my $ntime = 0;

$code{'base.logs'} = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
$code{'base.ntime'}   = sub { return sprintf 'NT%05d',   ++$ntime };
$code{'chk-sum.amos'} = sub { return sprintf 'TEST%05d', $ntime };
$code{'base.callback.cmd_reply'} = sub {
    push @replies, $_[1];
    return TRUE;
};
$code{'format.json.encode'} = sub { $json->encode(shift) };
$code{'format.json.decode'} = sub {
    my $parsed = eval { $json->decode(shift) };
    return $parsed // {};
};
$code{'file.zenka_dir.write'} = sub {
    my ( $rel, $sref, undef, undef, $layer ) = @ARG;
    ( my $dir = "$zdir/$rel" ) =~ s{/[^/]+\z}{};
    make_path($dir);
    open( my $fh, '>', "$zdir/$rel.tmp" ) or return undef;
    binmode $fh, $layer // ':raw';
    print {$fh} $sref->$*;
    close $fh or return undef;
    rename "$zdir/$rel.tmp", "$zdir/$rel" or return undef;
    return length $sref->$*;
};
$code{'file.zenka_dir.load'} = sub {
    my ( $rel, $layer ) = @ARG;
    open( my $fh, '<', "$zdir/$rel" ) or return undef;
    binmode $fh, $layer // ':raw';
    my $text = do { local $RS = undef; <$fh> };
    close $fh;
    return \$text;
};

## the live queue db [ session_queue + models ] ##
my $live = DBI->connect( "dbi:SQLite:dbname=$tmp/invokeai.db",
    '', '', { 'RaiseError' => 1, 'sqlite_unicode' => 1 } );
$live->do('CREATE TABLE session_queue ( item_id INTEGER PRIMARY '
        . 'KEY, status TEXT, session_id TEXT, session TEXT )' );
$live->do('CREATE TABLE models ( id TEXT PRIMARY KEY )');
$live->do( 'INSERT INTO models VALUES (?)', undef, $ARG )
    for qw| qwen-image-2-1-key vae-key sdxl-key |;
$code{'invoke-web.queue.db'}     = sub {$live};
$code{'invoke-web.batch.submit'} = sub {
    my ( $session, $handler, $params ) = @ARG;
    push @submitted, $session;
    $code{$handler}->(
        { 'ok' => 1, 'item_ids' => [900], 'batch_id' => 'batch-900' },
        $params
    );
    return 'destination-900';
};

load_module($ARG) for qw|
    invoke-web.state_name
    invoke-web.plan_template.base
    invoke-web.plan_template.path
    invoke-web.plan_template.load
    invoke-web.plan_template.save
    invoke-web.plan_template.from_session
    invoke-web.plan_template.seed
    invoke-web.batch.session
    invoke-web.handler.generate_submitted
    invoke-web.cmd.generate
    |;

sub graph {
    my ( $base, $prompt, $vae ) = @ARG;
    return {
        'id'    => 'g',
        'nodes' => {
            'prompt' => {
                'id'    => 'prompt',
                'type'  => 'string',
                'value' => $prompt
            },
            'loader' => {
                'id'    => 'loader',
                'type'  => 'qwen_image_2_1_model_loader',
                'model' => { 'key' => "$base-key",       'base' => $base },
                'vae'   => { 'key' => $vae // 'vae-key', 'base' => $base },
            },
            'encoder' => {
                'id'     => 'encoder',
                'type'   => 'qwen_image_2_1_text_encoder',
                'prompt' => $prompt
            },
            'denoise' => {
                'id'    => 'denoise',
                'type'  => 'denoise_latents',
                'steps' => 20,
                'seed'  => 1
            },
        },
        'edges' => [
            {   'source' => { 'node_id' => 'prompt', 'field' => 'value' },
                'destination' =>
                    { 'node_id' => 'encoder', 'field' => 'prompt' },
            },
            {   'source'      => { 'node_id' => 'encoder' },
                'destination' => {
                    'node_id' => 'denoise',
                    'field'   => 'positive_conditioning'
                },
            },
        ],
    };
}

sub add_row {
    my ( $dbh, $item, $status, $session_id, $graph ) = @ARG;
    $dbh->do(
        'INSERT INTO session_queue VALUES (?,?,?,?)',
        undef,
        $item,
        $status,
        $session_id,
        $json->encode( { 'id' => $session_id, 'graph' => $graph } )
    );
}

sub generate {
    @replies = ();
    local $call = {
        'args'     => 'base=qwen-image-2-1 key=qwen-key prompt=' . shift,
        'reply_id' => 'test-reply'
    };
    my $reply = $code{'invoke-web.cmd.generate'}->();
    return $reply->{'mode'} eq 'deferred' ? $replies[0] : $reply;
}

## base helper ##
is( $code{'invoke-web.plan_template.base'}->( graph('qwen-image-2-1') ),
    'qwen-image-2-1', 'base comes from the model loader' );
is( $code{'invoke-web.plan_template.base'}->( { 'nodes' => {} } ),
    undef, 'no loader : no base' );
is_deeply( [ $code{'invoke-web.plan_template.path'}->('../x') ],
    [], 'an unsafe base gives no path' );

## empty queue, no template, no backups : the planner says so ##
$data{'invoke-web.queue_backup_dir'} = "$tmp/backups";
mkdir "$tmp/backups";
my $reply = generate('a cat');
is( $reply->{'mode'}, 'false', 'nothing to plan from fails' );
like( $reply->{'data'}, qr{saved template}, 'the reason names both sources' );

## a render that is done saves, the session row read by session id ##
add_row( $live, 17655, 'in_progress', 'sess-a',
    graph( 'qwen-image-2-1', 'früh 春' ) );
is( $code{'invoke-web.plan_template.from_session'}->('sess-a'),
    'qwen-image-2-1', 'a done render saves its template' );
ok( -f "$zdir/state/plan-template.qwen-image-2-1.graph",
    'graph file under state/' );
my $loaded = $code{'invoke-web.plan_template.load'}->('qwen-image-2-1');
is( $loaded->{'item'}, 17655, 'record keeps the item' );
is( $loaded->{'graph'}->{'nodes'}->{'prompt'}->{'value'},
    'früh 春', 'non-ascii text round-trips' );
open( my $rec, '<:encoding(UTF-8)',
    "$zdir/state/plan-template.qwen-image-2-1" )
    or die;
my $record = do { local $RS = undef; <$rec> };
close $rec;
like( $record, qr{^item = 17655$}m, 'record is native p7 lines' );
unlike( $record, qr{[{}]}, 'no json in the native record' );

## the stats handler saves on done alone ##
load_module('invoke-web.handler.stats_record');
my @hooked;
{
    my $real = $code{'invoke-web.plan_template.from_session'};
    $code{'invoke-web.plan_template.from_session'}
        = sub { push @hooked, shift; return undef };
    foreach my $result (qw| failed cancelled suspicious done |) {
        my $event
            = bless {
            'render' => { 'session' => "s-$result", 'result' => $result } },
            'StubEvent';
        eval { $code{'invoke-web.handler.stats_record'}->($event) };
    }
    $code{'invoke-web.plan_template.from_session'} = $real;
}
is_deeply( \@hooked, ['s-done'], 'only a done render saves a template' );

## older items never replace a newer template, newer ones do ##
add_row( $live, 17000, 'completed', 'sess-old',
    graph( 'qwen-image-2-1', 'old' ) );
is( $code{'invoke-web.plan_template.from_session'}->('sess-old'),
    undef, 'an older item keeps the newer template' );
add_row( $live, 17700, 'completed', 'sess-new',
    graph( 'qwen-image-2-1', 'new' ) );
$code{'invoke-web.plan_template.from_session'}->('sess-new');
is( $code{'invoke-web.plan_template.load'}->('qwen-image-2-1')->{'item'},
    17700, 'a newer item replaces the template' );

## the queue wins over the template ##
@submitted = ();
$reply     = generate('queue first');
like( $reply->{'data'}, qr{queued},              'plans from the queue' );
like( $logs[-1],        qr{template item 17700}, 'queue session used' );

## empty queue : the saved template ##
$live->do('DELETE FROM session_queue');
$reply = generate('from saved');
is( $reply->{'mode'}, 'true', 'plans from the saved template' );
like( $logs[-1], qr{template item saved-17700}, 'saved template is named' );
is( $submitted[-1]->{'graph'}->{'nodes'}->{'loader'}->{'model'}->{'key'},
    'qwen-key', 'requested model goes into the loader' );

## variants keep their own templates ##
$data{'invoke-web.variant_active'} = 'v7';
is( $code{'invoke-web.plan_template.load'}->('qwen-image-2-1'),
    undef, 'another variant has no template yet' );

## seed from a backup : model keys checked, newest usable row ##
my $backup = DBI->connect( "dbi:SQLite:dbname=$tmp/backups/b1.db",
    '', '', { 'RaiseError' => 1, 'sqlite_unicode' => 1 } );
$backup->do( 'CREATE TABLE session_queue ( item_id INTEGER PRIMARY '
        . 'KEY, status TEXT, session_id TEXT, session TEXT )' );
add_row( $backup, 300, 'completed', 'b-300',
    graph( 'qwen-image-2-1', 'stale keys', 'gone-vae' ) );
add_row( $backup, 200, 'pending', 'b-200',
    graph( 'qwen-image-2-1', 'good keys' ) );
add_row( $backup, 150, 'completed', 'b-150',
    graph( 'qwen-image-2-1', 'completed keys' ) );
$backup->disconnect;
$reply = generate('seeded');
is( $reply->{'mode'}, 'true', 'empty queue and template : seeded' );
my $seeded = $code{'invoke-web.plan_template.load'}->('qwen-image-2-1');
is( $seeded->{'item'}, 150,
    'uninstalled model key skipped, completed beats a newer pending row' );
like( $seeded->{'source'}, qr{^seed b1\.db$}, 'seed source recorded' );
ok( -f "$zdir/state/plan-template.qwen-image-2-1.graph.v7",
    'variant file name' );

## a corrupt graph file : no template, no die ##
open( my $bad, '>', "$zdir/state/plan-template.qwen-image-2-1.graph.v7" )
    or die;
print {$bad} '{ broken';
close $bad;
my $none
    = eval { $code{'invoke-web.plan_template.load'}->('qwen-image-2-1') };
is( $EVAL_ERROR, '',    'a corrupt file does not die' );
is( $none,       undef, 'a corrupt file gives no template' );

done_testing();

package StubEvent;
sub w    { return $_[0] }
sub data { return $_[0] }

#,,..,,..,.,.,.,,,,,,,,,,,.,.,..,,...,.,.,,..,..,,...,...,,..,,,.,.,.,,,,,...,
#DUOWIBG2XYUNXABTXQSX2QV6U2K2PWKGGO4LWLCEYTFNJRKUEKWBU5WEU7ISSNQ7I5B6ESNEVEHJK
#\\\|YY6CJ2IXWO362FVVQSJCDD62QXQYHE3UHS5MZTA77CPQGLQYPK7 \ / AMOS7 \ YOURUM ::
#\[7]7BRHZ3I5LO2JACQSJGL2B3Q7FQZGXEK5HSHQHFJ63B52WHKYEQCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
