#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## invoke-web non-blocking enqueue [ adopt late answers ] + invoke.cancel ##
## in invoke.ai                                                           ##

use Test::More;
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
our $call;
our @puts;
my ( @sent, @api, @timers, @replies );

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
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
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

## stubs ##
{

    package FakeDb;
    sub new { return bless { 'rows' => {} }, shift }

    sub selectall_arrayref {
        my ( $self, $query, $attr, @bind ) = @_;
        return $self->{'rows'}->{ $bind[0] } // [];
    }

    package FakeEvent;
    sub new  { my ( $c, $d ) = @_; return bless { 'd' => $d }, $c }
    sub w    { return $_[0] }
    sub data { return $_[0]->{'d'} }

    package FakeResp;
    sub new         { my ( $c, $ok ) = @_; return bless { 'ok' => $ok }, $c }
    sub is_success  { return $_[0]->{'ok'} }
    sub status_line { return $_[0]->{'ok'} ? '200 OK' : '500 read timeout' }

    package LWP::UserAgent;
    our $ok = 1;
    sub new { return bless {}, shift }

    sub request {
        my ( $self, $req ) = @_;
        push @main::puts, $req;
        return FakeResp->new($ok);
    }

    package HTTP::Request;
    sub new     { my ( $c, $m, $u ) = @_; return bless { 'url' => $u }, $c }
    sub header  { }
    sub content { $_[0]->{'body'} = $_[1] if @_ > 1; return $_[0]->{'body'} }

    package JSON;

    sub encode_json {
        my $d = shift;
        return join ',', map { "$_=" . join( '+', @{ $d->{$_} } ) } keys %$d;
    }
}

my $db  = FakeDb->new;
my $now = 1000;
$code{'invoke-web.queue.db'} = sub { return $db };
$code{'base.ntime'}          = sub { return 'NT' };
$code{"base.reply.mode_text"}
    = sub { return ( $_[0]->{"mode"}, $_[0]->{"data"} ) };
$code{'base.time'}          = sub { return $now };
$code{'base.logs'}          = sub { return TRUE };
$code{'base.log'}           = sub { return TRUE };
$code{'base.interval.next'} = sub { return 3.1 };
$code{'event.add_timer'}    = sub { push @timers, $_[0]; return TRUE };
$code{'invoke-web.api_async'}
    = sub { push @api, [@_]; return TRUE };
$code{'base.callback.cmd_reply'} = sub { push @replies, [@_]; return TRUE };
$code{'invoke.jobs.save'}        = sub { return TRUE };

load_module($_) for qw|
    invoke-web.batch.submit invoke-web.submit.lookup invoke-web.submit.finish
    invoke-web.submit.schedule_lookup invoke-web.handler.submit_reply
    invoke-web.handler.submit_lookup invoke-web.handler.generate_submitted
    invoke-web.batch.submit_next invoke-web.batch.finish
    invoke-web.batch.reply invoke-web.handler.batch_submitted
    invoke-web.handler.batch_resumed invoke.handler.generate_reply
    |;

my @got;
$code{'t.handler'} = sub { push @got, [@_]; return TRUE };
my $graph = { 'graph' => { 'nodes' => { 'a' => {} } } };

## 1 : a normal answer ##
like(
    $code{'invoke-web.batch.submit'}->( $graph, 't.handler', { 'x' => 1 } ),
    qr{\Ap7-invoke-web-},
    'submit sends without blocking, returns the tag'
);
my $req = $api[-1];
is( $req->[0], 'POST', 'enqueue is a POST' );
is( $req->[3],
    'invoke-web.hand' . 'ler.submit_reply',
    'reply goes to submit_reply'
);
my $dest = $req->[2]->{'batch'}->{'destination'};
like( $dest, qr{\Ap7-invoke-web-NT-\d+\z},
    'the batch carries a destination tag' );
$code{'invoke-web.handler.submit_reply'}->(
    {   'ok'     => TRUE,
        'status' => 200,
        'data'   =>
            { 'item_ids' => [17676], 'batch' => { 'batch_id' => 'b-1' } },
        'params' => $req->[4],
    }
);
is( $got[-1]->[0]->{'ok'},       TRUE,  'queued answer is ok' );
is( $got[-1]->[0]->{'batch_id'}, 'b-1', 'batch id passed on' );
is( $got[-1]->[1]->{'x'},        1,     'caller params passed on' );

## 2 : timeout, but invoke.ai queued it : adopted at once ##
@got = ();
$code{'invoke-web.batch.submit'}->( $graph, 't.handler', {} );
$req                   = $api[-1];
$dest                  = $req->[2]->{'batch'}->{'destination'};
$db->{'rows'}->{$dest} = [ { 'item_id' => 17675, 'batch_id' => 'b-2' } ];
$code{'invoke-web.handler.submit_reply'}
    ->( { 'ok' => FALSE, 'error' => 'timeout', 'params' => $req->[4] } );
is( $got[-1]->[0]->{'ok'}, TRUE, 'timed out but queued : ok' );
ok( $got[-1]->[0]->{'adopted'}, 'late success adopted' );
is( $got[-1]->[0]->{'item_ids'}->[0], 17675, 'adopted item id' );

## 3 : timeout, not yet in the queue : unknown, looked up later ##
@got    = ();
@timers = ();
$code{'invoke-web.batch.submit'}->( $graph, 't.handler', {} );
$req  = $api[-1];
$dest = $req->[2]->{'batch'}->{'destination'};
$code{'invoke-web.handler.submit_reply'}
    ->( { 'ok' => FALSE, 'error' => 'timeout', 'params' => $req->[4] } );
is( scalar @got,           0,   'unknown : no answer to the caller yet' );
is( scalar @timers,        1,   'a lookup timer is armed' );
is( $timers[0]->{'after'}, 3.1, 'delay from base.interval.next' );
$db->{'rows'}->{$dest} = [ { 'item_id' => 17677, 'batch_id' => 'b-3' } ];
$code{'invoke-web.handler.submit_lookup'}
    ->( FakeEvent->new( $timers[0]->{'data'} ) );
is( $got[-1]->[0]->{'item_ids'}->[0],
    17677, 'the lookup adopts the late item' );

## 4 : unknown past the window : reported unknown, not failed ##
@got    = ();
@timers = ();
$code{'invoke-web.batch.submit'}->( $graph, 't.handler', {} );
$req = $api[-1];
$code{'invoke-web.handler.submit_reply'}->(
    {   'ok'     => FALSE,
        'error'  => 'read error: x',
        'params' => $req->[4]
    }
);
$now += 300;
$code{'invoke-web.handler.submit_lookup'}
    ->( FakeEvent->new( $timers[-1]->{'data'} ) );
is( $got[-1]->[0]->{'ok'}, FALSE, 'not found after the window' );
ok( $got[-1]->[0]->{'unknown'}, 'reported as unknown' );

## 5 : invoke.ai answered an error : failed, no timer ##
@got    = ();
@timers = ();
$code{'invoke-web.batch.submit'}->( $graph, 't.handler', {} );
$req = $api[-1];
$code{'invoke-web.handler.submit_reply'}->(
    {   'ok'     => FALSE,
        'status' => 422,
        'data'   => { 'detail' => 'bad graph' },
        'params' => $req->[4]
    }
);
is( $got[-1]->[0]->{'ok'}, FALSE, 'http error fails' );
like(
    $got[-1]->[0]->{'status'},
    qr{422 : bad graph},
    'status carries the detail'
);
is( scalar @timers, 0, 'no lookup after a real answer' );

## 5b : closed without an answer [ status 0, no error ] is unknown ##
@got    = ();
@timers = ();
$code{'invoke-web.batch.submit'}->( $graph, 't.handler', {} );
$req = $api[-1];
$code{'invoke-web.handler.submit_reply'}
    ->( { 'ok' => FALSE, 'status' => 0, 'params' => $req->[4] } );
is( scalar @got,    0, 'empty close : no answer yet' );
is( scalar @timers, 1, 'empty close : looked up later' );

## 5c : same generate again while unknown : adopted, no second POST ##
load_module('invoke-web.cmd.generate');
$code{'chk-sum.amos'} = sub { return 'FP' };
$data{'invoke-web'}{'generate_pending'}
    = { 'FP' => { 'state' => 'unknown', 'destination' => 'dX' } };
$db->{'rows'}->{'dX'} = [ { 'item_id' => 900, 'batch_id' => 'bX' } ];
my $posts = scalar @api;
$call = {
    'args'     => 'base=qwen-image-2-1 seed=7 prompt=a cat',
    'reply_id' => 'g1'
};
my $g = $code{'invoke-web.cmd.generate'}->();
is( $g->{'data'}, 'queued [item:900 batch:bX]',
    'retry adopts the late item' );
is( scalar @api, $posts, 'no second enqueue' );
ok( !exists $data{'invoke-web'}{'generate_pending'}{'FP'}, 'record cleared' );

$data{'invoke-web'}{'generate_pending'}
    = { 'FP' => { 'state' => 'sending', 'reply_ids' => ['g0'] } };
$call = {
    'args'     => 'base=qwen-image-2-1 seed=7 prompt=a cat',
    'reply_id' => 'g2'
};
$g = $code{'invoke-web.cmd.generate'}->();
is( $g->{'mode'}, 'deferred', 'retry while sending joins' );
@replies = ();
$code{'invoke-web.handler.generate_submitted'}->(
    { 'ok'          => TRUE, 'item_ids' => [901], 'batch_id' => 'bY' },
    { 'fingerprint' => 'FP' }
);
is_deeply(
    [ map { $_->[0] } @replies ],
    [ 'g0', 'g2' ],
    'both callers answered'
);

## 5d : timer path never blocks on the model inventory ##
load_module('invoke-web.queue.stash-dependencies');
$code{'invoke-web.api'} = sub { die 'blocking api from a timer' };
my $deps = $code{ 'invoke-web.queue.stas' . 'h-dependencies' }
    ->( $db, { 'models' => 'm1' }, TRUE );
is( $deps->{'error'},
    'model inventory loading',
    'no cache : async refresh, skip'
);
is( $api[-1]->[3],
    'invoke-web.handler.m' . 'odel_inventory_reply',
    'inventory asked async'
);
$data{'invoke-web'}{'model_inventory'}
    = { 'time' => $now, 'data' => [ { 'key' => 'm1' } ] };
$deps = $code{ 'invoke-web.queue.s' . 'tash-dependencies' }
    ->( $db, { 'models' => 'm1' }, TRUE );
is_deeply( $deps->{'missing'}, [], 'cached inventory used' );

$data{'invoke-web'}{'generate_pending'} = {
    'F1' => { 'state' => 'sending', 'reply_ids' => ['r1'] },
    'F2' => { 'state' => 'sending', 'reply_ids' => ['r2'] }
};
## 6 : generate reply carries item and batch, invoke keeps the batch id ##
$code{'invoke-web.handler.generate_submitted'}->(
    { 'ok' => TRUE, 'item_ids' => [42], 'batch_id' => 'b-42' },
    { 'fingerprint' => 'F1', 'base' => 'qwen-image-2-1' }
);
is( $replies[-1]->[1]->{'data'},
    'queued [item:42 batch:b-42]',
    'generate answer'
);
$code{'invoke.handler.generate_reply'}
    ->( { 'mode' => 'true', 'data' => $replies[-1]->[1]->{'data'} }, {} );
is( $data{'invoke'}{'jobs'}{42}{'batch_id'},
    'b-42', 'invoke stores the batch id' );
$code{'invoke-web.handler.generate_submitted'}->(
    { 'ok'          => FALSE, 'unknown' => TRUE, 'status' => 'unknown : x' },
    { 'fingerprint' => 'F2' }
);
like(
    $replies[-1]->[1]->{'data'},
    qr{\Asubmit unknown},
    'unknown stays unknown'
);
is( $data{'invoke-web'}{'generate_pending'}{'F2'}{'state'},
    'unknown', 'unknown record kept' );
$code{'invoke.handler.generate_reply'}->(
    { 'mode'     => 'false', 'data' => $replies[-1]->[1]->{'data'} },
    { 'reply_id' => 'ir' }
);
like(
    $replies[-1]->[1]->{'data'},
    qr{\Asubmit unknown},
    'invoke passes unknown through'
);

## 7 : batch chain : two items, then the deferred reply ##
@replies = ();
my $r = $code{'invoke-web.batch.submit_next'}->(
    {   'queue' => [
            { 'session' => $graph, 'name' => 'n1', 'index' => 1 },
            { 'session' => $graph, 'name' => 'n2', 'index' => 2 }
        ],
        'output'    => [],
        'submitted' => [],
        'total'     => 2,
        'series'    => 's',
        'reply_id'  => 'rb',
    }
);
is( $r->{'mode'}, 'deferred', 'batch answers deferred' );

foreach my $id ( 501, 502 ) {
    $code{'invoke-web.handler.submit_reply'}->(
        {   'ok'   => TRUE,
            'data' =>
                { 'item_ids' => [$id], 'batch' => { 'batch_id' => "b$id" } },
            'params' => $api[-1]->[4],
        }
    );
}
is( scalar @replies, 1, 'one deferred batch reply' );
like(
    $replies[0]->[1]->{'data'},
    qr{queued n1 : 501.*queued n2 : 502.*2 items queued}s,
    'batch reply lists both items'
);

## 8 : invoke.cancel cancels in invoke.ai ##
load_module('invoke.cmd.cancel');
$data{'invoke'}{'url'}  = 'http://i';
$data{'invoke'}{'jobs'} = {
    '7' => { 'batch_id' => 'bA' },
    '8' => { 'batch_id' => '' },
};
@puts = ();
local $LWP::UserAgent::ok = 1;
$call = { 'args' => 'all' };
my $res = $code{'invoke.cmd.cancel'}->();
is( $res->{'mode'}, 'true', 'cancel all succeeds' );
my @urls = map { $_->{'url'} } @puts;
ok( ( grep {m{/cancel_by_batch_ids\z}} @urls ),
    'batch ids cancelled in invoke.ai'
);
ok( ( grep {m{/i/8/cancel\z}} @urls ),
    'a planned job without batch id cancelled by item' );
is( scalar keys %{ $data{'invoke'}{'jobs'} },
    0, 'tracking dropped after confirmation' );

$data{'invoke'}{'jobs'} = { '9' => { 'batch_id' => '' } };
$LWP::UserAgent::ok     = 0;
$call                   = { 'args' => '9' };
$res                    = $code{'invoke.cmd.cancel'}->();
is( $res->{'mode'}, 'false', 'a refused cancel is reported' );
ok( exists $data{'invoke'}{'jobs'}{9},
    'a refused cancel keeps the tracking' );

done_testing();

#,,,.,...,,,.,,,.,.,,,,,.,,,.,,,,,,,.,.,.,..,,..,,...,...,...,..,,.,.,,,.,,..,
#KEQ6DPJPSTXXGLE5APMMMUH24E6JVTX2RMOZLUR3FSWYPKYAP7OQSNXTOOT3UAJWD72PYKMQTH5AE
#\\\|53DXI76L5FVUJE5JRQPL3JB5AYLJ36TQM4FAFWXHP3HW2ZC7OJB \ / AMOS7 \ YOURUM ::
#\[7]B4JUAGPC4T6KIAS2R4E35YW3Z6MTBO3U2YQLNPGA5UR7NSREIEBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
