#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## invoke-web : invoke.ai back after a planned zenka restart [ marker ], a ##
## submit while invoke.ai is down is held and sent once it is up           ##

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
my ( @api, @timers, @starts, @got, %files );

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
}

my $db           = FakeDb->new;
my $now          = 100000;
my $alive        = FALSE;
my $start_result = { 'mode' => 'size', 'data' => "invoke.ai starting\n" };
$code{'invoke-web.queue.db'}  = sub { return $db };
$code{'base.ntime'}           = sub { return 'NT' };
$code{'base.time'}            = sub { return $now };
$code{'base.logs'}            = sub { return TRUE };
$code{'base.log'}             = sub { return TRUE };
$code{'base.interval.next'}   = sub { return 3.1 };
$code{'event.add_timer'}      = sub { push @timers, $_[0]; return 'T' };
$code{'invoke-web.api_async'} = sub { push @api,    [@_];  return TRUE };
$code{'base.zenki.pause_ondemand_timeout'}  = sub { return TRUE };
$code{'base.zenki.resume_ondemand_timeout'} = sub { return TRUE };
$code{'file.zenka_dir.load'}                = sub {
    return exists $files{ $_[0] } ? \( my $c = $files{ $_[0] } ) : undef;
};
$code{'file.zenka_dir.write'} = sub {
    $files{ $_[0] } = ${ $_[1] };
    return TRUE;
};
$code{'file.zenka_dir.unlink_file'}
    = sub { delete $files{ $_[0] }; return TRUE };
$code{'invoke-web.cmd.start'} = sub {
    push @starts, $_[0];
    $data{'invoke-web'}{'status'} = 'starting'
        if $start_result->{'mode'} ne 'false';
    ## the real one answers held jobs on a failure [ see 12 ] ##
    $code{'invoke-web.submit.unpark'}
        ->( FALSE, "invoke.ai start failed [ $start_result->{'data'} ]" )
        if $start_result->{'mode'} eq 'false';
    return $start_result;
};
$code{'invoke-web.is_alive'}          = sub { return $alive };
$code{'invoke-web.output.read'}       = sub { return TRUE };
$code{'invoke-web.output.stop'}       = sub { return TRUE };
$code{'invoke-web.queue.release'}     = sub { return TRUE };
$code{'invoke-web.recover.unplanned'} = sub { return TRUE };
$code{'invoke-web.recover.requeue'}   = sub { return TRUE };
$code{'invoke-web.start_paused'}      = sub { return 'startup' };

load_module($_) for qw|
    invoke-web.batch.submit invoke-web.submit.lookup invoke-web.submit.finish
    invoke-web.submit.schedule_lookup invoke-web.handler.submit_reply
    invoke-web.submit.park invoke-web.submit.unpark
    invoke-web.submit.unpark_timer invoke-web.handler.submit_unpark
    invoke-web.handler.startup_pause_reply invoke-web.handler.check_health
    invoke-web.restart_marker.write invoke-web.restart_marker.clear
    invoke-web.restart_marker.resume invoke-web.cmd.stop
    |;

$code{'t.handler'} = sub { push @got, [@_]; return TRUE };
my $graph = { 'graph' => { 'nodes' => { 'a' => {} } } };

sub reset_all {
    @api          = @timers = @starts = @got = ();
    %files        = ();
    $alive        = FALSE;
    $start_result = { 'mode' => 'size', 'data' => "invoke.ai starting\n" };
    delete $data{'invoke-web'};
    $data{'invoke-web'}{'status'} = 'idle';
}

sub refused {
    my $req = shift;
    return $code{'invoke-web.handler.submit_reply'}->(
        {   'ok'     => FALSE,
            'error'  => 'connect failed: Connection refused',
            'params' => $req->[4],
        }
    );
}

## 1 : the restart marker ##
reset_all();
$code{'invoke-web.restart_marker.write'}->( 2310, TRUE );
like( $files{'state/invokeai.wanted'},
    qr{\A2310\n100000\n}, 'start writes the marker [ pid, time ]' );
$now += 30;
$code{'invoke-web.restart_marker.write'}->(2310);
like( $files{'state/invokeai.wanted'},
    qr{\n100000\n}, 'refresh is throttled' );
$now += 100;
$data{'invoke-web'}{'pid'} = 2310;
$alive = TRUE;
$code{'invoke-web.handler.check_health'}->();
like( $files{'state/invokeai.wanted'},
    qr{\n100130\n}, 'the health check refreshes it' );

## 2 : zenka start, no pid file, fresh marker : started as kind restart ##
delete $data{'invoke-web'};
@timers = ();
$now += 20;
ok( $code{'invoke-web.restart_marker.resume'}->(), 'fresh marker : resumed' );
is( $data{'invoke-web'}{'recover'}{'kind'},
    'restart', 'recovery kind restart [ resumes like any start ]' );
is( $data{'invoke-web'}{'recover'}{'old_pid'},
    2310, 'the old pid is waited for' );
is( $timers[-1]->{'handler'},
    'invoke-web.handler.recover_restart',
    'start through recover_restart'
);
is( $timers[-1]->{'after'}, 3.1, 'delay from base.interval.next' );
ok( !exists $files{'state/crash-restarts'}, 'crash budget untouched' );

## 3 : a stale marker [ terminate long ago ] : no start ##
delete $data{'invoke-web'};
@timers = ();
$now += 5000;
ok( !$code{'invoke-web.restart_marker.resume'}->(), 'stale marker ignored' );
is( scalar @timers, 0, 'stale marker : no timer' );
ok( !defined $data{'invoke-web'}{'recover'}, 'stale marker : no recovery' );

## 4 : a deliberate stop clears it : the next zenka start starts nothing ##
reset_all();
$code{'invoke-web.restart_marker.write'}->( 77, TRUE );
$call = { 'args' => '' };
$code{'invoke-web.cmd.stop'}->();
ok( !exists $files{'state/invokeai.wanted'}, 'stop removes the marker' );
ok( !$code{'invoke-web.restart_marker.resume'}->(), 'after stop : no start' );

## 5 : invoke.ai disappears : the marker stays [ v7 TERMs both ] ##
reset_all();
$code{'invoke-web.restart_marker.write'}->( 88, TRUE );
$data{'invoke-web'}{'pid'} = 88;
$code{'invoke-web.handler.check_health'}->();
ok( exists $files{'state/invokeai.wanted'},
    'a disappeared invoke.ai keeps the marker'
);

## 6 : two submits while down : one start, both sent after ready ##
reset_all();
my $d1
    = $code{'invoke-web.batch.submit'}->( $graph, 't.handler', { 'n' => 1 } );
my $r1 = $api[-1];
my $d2
    = $code{'invoke-web.batch.submit'}->( $graph, 't.handler', { 'n' => 2 } );
my $r2 = $api[-1];
ok( refused($r1), 'refused submit 1 : held' );
ok( refused($r2), 'refused submit 2 : held' );
is( scalar @got,    0, 'no failure to the callers' );
is( scalar @starts, 1, 'one start for both' );
is( scalar $data{'invoke-web'}{'submit_parked'}->@*, 2, 'two jobs held' );
@api = ();
$data{'invoke-web'}{'status'} = 'running';
$code{'invoke-web.handler.startup_pause_reply'}
    ->( { 'ok' => TRUE, 'params' => { 'attempt' => 1 } } );
my @posts = grep { $_->[1] =~ m{enqueue_batch} } @api;
is( scalar @posts, 2, 'both sent after the startup pause' );
is_deeply(
    [ map { $_->[2]->{'batch'}->{'destination'} } @posts ],
    [ $d1, $d2 ],
    'sent with their own destination tags'
);
$code{'invoke-web.handler.submit_reply'}->(
    {   'ok'     => TRUE,
        'data'   => { 'item_ids' => [11], 'batch' => { 'batch_id' => 'b' } },
        'params' => $_->[4],
    }
) for @posts;
is( scalar @got, 2, 'both callers answered' );
is_deeply( [ map { $_->[0]->{'ok'} } @got ], [ TRUE, TRUE ], 'both queued' );
is_deeply( [ map { $_->[1]->{'n'} } @got ], [ 1, 2 ], 'caller params kept' );

## 7 : start fails : the held job fails with the reason ##
reset_all();
$start_result = { 'mode' => 'false', 'data' => 'binary not usable' };
$code{'invoke-web.batch.submit'}->( $graph, 't.handler', {} );
refused( $api[-1] );
is( $got[-1]->[0]->{'ok'}, FALSE, 'start failure : the caller fails' );
like(
    $got[-1]->[0]->{'status'},
    qr{start failed \[ binary not usable \]},
    'start failure : reason passed on'
);

## 8 : ended before ready : every held job fails ##
reset_all();
$code{'invoke-web.batch.submit'}->( $graph, 't.handler', {} );
refused( $api[-1] );
$code{'invoke-web.batch.submit'}->( $graph, 't.handler', {} );
refused( $api[-1] );
is( scalar @starts, 1, 'second submit joins the start' );
$data{'invoke-web'}{'pid'} = 999;
$code{'invoke-web.handler.check_health'}->();
is( scalar @got, 2, 'invoke.ai ended : both callers answered' );
is_deeply(
    [ map { $_->[0]->{'ok'} } @got ],
    [ FALSE, FALSE ],
    'invoke.ai ended : both failed'
);

## 9 : a user stop fails the held jobs ##
reset_all();
$code{'invoke-web.batch.submit'}->( $graph, 't.handler', {} );
refused( $api[-1] );
$code{'invoke-web.cmd.stop'}->();
like( $got[-1]->[0]->{'status'}, qr{stopped}, 'stop : held job failed' );

## 10 : running but refused [ just after ready ] : retried, no start ##
reset_all();
$data{'invoke-web'}{'status'} = 'running';
$code{'invoke-web.batch.submit'}->( $graph, 't.handler', {} );
refused( $api[-1] );
is( scalar @starts, 0, 'running : no second start' );
is( $timers[-1]->{'handler'},
    'invoke-web.handler.submit_unpark',
    'running : resend timer armed'
);
@api = ();
$code{'invoke-web.handler.submit_unpark'}->();
is( scalar @api, 1, 'the timer sends the held job' );

## 11 : refused seven times : reported ##
for ( 2 .. 8 ) {
    refused( $api[-1] );
    $code{'invoke-web.handler.submit_unpark'}->();
}
is( $got[-1]->[0]->{'ok'}, FALSE, 'eighth refusal : failed' );
like( $got[-1]->[0]->{'status'}, qr{connect failed}, 'the refusal reported' );

## 12 : a start released later [ gpu lease grant ] fails : held job fails ##
reset_all();
$data{'invoke-web'}{'gpu_lease'}{'start_waiting'} = { 'args' => '' };
$code{'invoke-web.batch.submit'}->( $graph, 't.handler', {} );
refused( $api[-1] );
is( scalar @starts, 0, 'lease wait on its way : no second start' );
is( scalar @got,    0, 'lease wait : the job stays held' );
{
    my $stub = $code{'invoke-web.cmd.start'};
    load_module('invoke-web.cmd.start');
    $data{'models'}{'cfg'}{'gpu_lease'}{'enabled'} = 0;
    $code{'base.cfg_bool'}           = sub { return $_[0] ? TRUE : FALSE };
    $data{'invoke-web'}{'binary_ok'} = FALSE;
    delete $data{'invoke-web'}{'gpu_lease'}{'start_waiting'};
    $code{'invoke-web.cmd.start'}->( { 'args' => '' } );    ## the grant ##
    $code{'invoke-web.cmd.start'} = $stub;
}
is( $got[-1]->[0]->{'ok'}, FALSE, 'late start failure : the job fails' );
like(
    $got[-1]->[0]->{'status'},
    qr{binary not usable},
    'late start failure : reason passed on'
);

## 13 : a restart start ends before ready : the record is dropped, the next ##
## submit starts invoke.ai again                                            ##
reset_all();
$data{'invoke-web'}{'recover'} = { 'kind' => 'restart' };
$data{'invoke-web'}{'pid'}     = 555;
$data{'invoke-web'}{'status'}  = 'starting';
$code{'invoke-web.batch.submit'}->( $graph, 't.handler', {} );
refused( $api[-1] );
is( scalar @starts, 0, 'recovery on its way : held, no start' );
$code{'invoke-web.handler.check_health'}->();
ok( !defined $data{'invoke-web'}{'recover'},
    'ended before ready : the recovery record is dropped' );
is( $got[-1]->[0]->{'ok'}, FALSE, 'ended before ready : the job fails' );
$code{'invoke-web.batch.submit'}->( $graph, 't.handler', {} );
refused( $api[-1] );
is( scalar @starts, 1, 'a new submit starts invoke.ai again' );

## 14 : the stop of a cuda recovery restart keeps jobs and marker ##
reset_all();
$code{'invoke-web.restart_marker.write'}->( 66, TRUE );
$data{'invoke-web'}{'status'}  = 'starting';
$data{'invoke-web'}{'recover'} = { 'kind' => 'gpu', 'restart' => TRUE };
$code{'invoke-web.batch.submit'}->( $graph, 't.handler', {} );
refused( $api[-1] );
my $kid = fork // die "fork : $OS_ERROR";
if ( not $kid ) { sleep 30; exit 0 }
$data{'invoke-web'}{'pid'} = $kid;
$alive = TRUE;
$code{'invoke-web.cmd.stop'}->( {} );    ## gpu_pause_reply's stop ##
waitpid $kid, 0;
is( scalar @got, 0, 'recovery stop : the held job stays held' );
ok( exists $files{'state/invokeai.wanted'}, 'recovery stop : marker kept' );
$alive = FALSE;
$code{'invoke-web.cmd.stop'}->();        ## a user stop drops the recovery ##
like( $got[-1]->[0]->{'status'} // '',
    qr{stopped}, 'a user stop of a pending recovery fails the job' );
ok( !exists $files{'state/invokeai.wanted'}, 'user stop : marker removed' );

## 15 : invoke zenka : generate while invoke.ai is down is held ##
{

    package FakeHttp;
    sub new        { my ( $c, $ok ) = @_; return bless { 'ok' => $ok }, $c }
    sub is_success { return $_[0]->{'ok'} }

    package LWP::UserAgent;
    our $up = 0;
    sub new { return bless {}, shift }
    sub get { return FakeHttp->new($up) }
}
my ( @routed, @replied, @regen );
$code{'protocol-7.route-send'}   = sub { push @routed,  $_[0]; return TRUE };
$code{'base.callback.cmd_reply'} = sub { push @replied, [@_];  return TRUE };
$code{'base.session.user'}       = sub { return '' };
$code{'base.reply.mode_text'}
    = sub { return ( $_[0]->{'mode'}, $_[0]->{'data'} ) };
load_module($_) for qw| invoke.cmd.generate invoke.held.add
    invoke.held.release invoke.handler.held_poll
    invoke.handler.held_start_reply |;
$data{'invoke'}{'url'} = 'http://127.0.0.1:9';
@timers = ();
my $gen = $code{'invoke.cmd.generate'};
$call = { 'args' => 'prompt=a cat', 'reply_id' => 'r1' };
is( $gen->()->{'mode'}, 'deferred', 'invoke.generate held, not failed' );
$call = { 'args' => 'prompt=a dog', 'reply_id' => 'r2' };
$gen->();
is( scalar @routed,          1, 'one invoke-web.start for both' );
is( $routed[0]->{'command'}, 'invoke-web.start', 'start through invoke-web' );
is( $timers[-1]->{'handler'}, 'invoke.handler.held_poll', 'poll armed' );
$code{'invoke.handler.held_poll'}->();
is( scalar @replied, 0, 'still down : still held' );
$code{'invoke.cmd.generate'} = sub {
    push @regen, $_[0];
    return { 'mode' => 'deferred' };
};
$LWP::UserAgent::up = 1;
$code{'invoke.handler.held_poll'}->();
is_deeply(
    [ map { $_->{'reply_id'} } @regen ],
    [ 'r1', 'r2' ],
    'up : both calls run again'
);
ok( $regen[0]->{'invoke_held'}, 'marked held [ no second hold ]' );
$code{'invoke.cmd.generate'} = $gen;
$LWP::UserAgent::up          = 0;
$call = { 'args' => 'prompt=x', 'reply_id' => 'r3', 'invoke_held' => TRUE };
is( $gen->()->{'mode'}, 'false', 'a held call down again fails' );
@routed = @replied = ();
$call   = { 'args' => 'prompt=y', 'reply_id' => 'r4' };
$gen->();
$code{'invoke.handler.held_start_reply'}
    ->( { 'mode' => 'false', 'data' => 'binary not usable' } );
is( $replied[-1]->[0], 'r4', 'refused start : the held caller answered' );
like(
    $replied[-1]->[1]->{'data'},
    qr{start failed \[ binary not usable \]},
    'refused start : reason passed on'
);
$call = { 'args' => 'prompt=z', 'reply_id' => 'r5' };
$gen->();
$now += 5000;
$code{'invoke.handler.held_poll'}->();
like(
    $replied[-1]->[1]->{'data'},
    qr{not reachable \[ \d+ s after},
    'past the max wait : failed'
);

done_testing();

#,,..,.,,,,.,,...,,,,,.,.,..,,..,,.,,,.,.,..,,..,,...,...,,.,,,,,,..,,,,,,,,,,
#NMLRKX3NNDYNI3UAPUBHJA2VJXU23EIATZTIJRSSQUVM24J7HIYCI6NWDN7VRT5LDL6LLLTVO7DEG
#\\\|VLVZEWVZDB4AWXOYAMCMDNWNZAH4MQ35KOCVND6TYWKQ4BMQUHP \ / AMOS7 \ YOURUM ::
#\[7]XADY36YEOQHIXM2OPF5QJKXXALPU2W23XEQ3WQUEURAYTSOSNQBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
