#!/usr/bin/perl
## [:< ##
## standalone tests [ stubbed loader ] : invoke.handler.poll_reply sends a ##
## failure notice for failed \ canceled \ missing items, tts takes it back ##
## to queued with a counted try, stale renders time out back to queued     ##

use v5.32;
use strict;
use warnings;
use utf8;
use English qw| -no_match_vars |;
use open    qw| :std :encoding(UTF-8) |;
use Cwd     qw| abs_path |;
use FindBin qw| $Bin |;
use Test::More;
use JSON ();    ## invoke.ai answers in json [ external format ]
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data, @logs, @sent, @retries, @timers, @saved );
my $now = 1000;

sub load_module {
    my ($name) = @ARG;
    my $path = "$root/src/$name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    my $cref = eval "sub {\nmy \$call = \$ARG[0];\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
}

$code{'base.logs'} = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
$code{'invoke.jobs.save'}       = sub {1};
$code{'invoke.result_image'}    = sub {'x.png'};
$code{'base.time'}              = sub {$now};
$code{'protocol-7.route-send'}  = sub { push @sent, $ARG[0] };
$code{'tts.route_send'}         = sub { push @sent, $ARG[0] };
$code{'tts.requester'}          = sub { { 'id' => 'invoke' } };
$code{'tts.owner'}              = sub {0};
$code{'tts.now'}                = sub {$now};
$code{'tts.avatar.record.save'} = sub { push @saved, $ARG[0] };
$code{'tts.avatar.schedule'}    = sub {1};
$code{'tts.avatar.retry'}       = sub { push @retries, [@ARG] };
$code{'base.interval.next'}     = sub {
    my $c = $data{'base'}{'interval'}{'cfg'}{'type'}{ $ARG[0]{'type'} };
    return $c->{'start'};
};
$code{'event.add_timer'}    = sub { push @timers, $ARG[0]; return 'timer' };
$data{'invoke.outputs_dir'} = '/tmp/out';

load_module($ARG) for qw|
    invoke.handler.poll_reply tts.cmd.avatar-rendered
    tts.avatar.stale_arm tts.handler.avatar_stale
    |;

my $poll = $code{'invoke.handler.poll_reply'};

sub job {
    $data{'invoke.jobs'}{ $ARG[0] } = { 'requester' => $ARG[1] // 'tts' };
}
sub body { '{"status":"' . $ARG[0] . '","error_message":"oom  [x]"}' }

## --- invoke : failed, canceled, missing reach a tts requester --- ##
job(11);
$poll->(
    {   'ok'     => 1,
        'status' => 200,
        'body'   => body('failed'),
        'params' => { 'item_id' => 11 }
    }
);
is( scalar @sent, 1, 'failed : one notice' );
is( $sent[0]{'command'},
    'tts.avatar-rendered', 'failed : existing reply path' );
like(
    $sent[0]{'call_args'}{'args'},
    qr{\A11 -failed invoke\.ai failed : oom x\z},
    'failed : reason cleaned'
);
ok( !exists $data{'invoke.jobs'}{11}, 'failed : job dropped' );

@sent = ();
job(12);
$poll->(
    {   'ok'     => 1,
        'status' => 200,
        'body'   => body('canceled'),
        'params' => { 'item_id' => 12 }
    }
);
like(
    $sent[0]{'call_args'}{'args'},
    qr{\A12 -failed canceled},
    'canceled : notice'
);

@sent = ();
job(13);
$poll->(
    {   'ok'     => 0,
        'status' => 404,
        'body'   => '',
        'params' => { 'item_id' => 13 }
    }
);
like(
    $sent[0]{'call_args'}{'args'},
    qr{\A13 -failed missing},
    'missing : notice'
);
ok( !exists $data{'invoke.jobs'}{13}, 'missing : job dropped' );

@sent = ();
job(14);
$poll->(
    {   'ok'     => 0,
        'status' => 0,
        'error'  => 'refused',
        'params' => { 'item_id' => 14 }
    }
);
is( scalar @sent, 0, 'outage : no notice' );
ok( exists $data{'invoke.jobs'}{14}, 'outage : job kept' );

@sent = ();
job( 15, 'owner' );
$poll->(
    {   'ok'     => 1,
        'status' => 200,
        'body'   => body('failed'),
        'params' => { 'item_id' => 15 }
    }
);
is( scalar @sent, 0, 'non-tts requester : no notice' );

## --- tts : the failure form --- ##
my $rendered = $code{'tts.cmd.avatar-rendered'};
$data{'tts.avatar.rec'} = {
    'elf' => {
        'cand' => {
            'c1' => {
                'state'     => 'rendering',
                'item'      => 11,
                'requested' => 990 * 4200
            },
            'c2' =>
                { 'state' => 'rendering', 'item' => 21, 'requested' => 100 },
        }
    }
};
my $r = $rendered->( { 'args' => '11 -failed invoke.ai failed : oom' } );
is( $r->{'mode'}, 'true', 'failed form accepted' );
my $c1 = $data{'tts.avatar.rec'}{'elf'}{'cand'}{'c1'};
is( $c1->{'state'}, 'queued', 'candidate queued again' );
ok( !exists $c1->{'item'}, 'item cleared' );
is( scalar @retries,       1,    'retry counted' );
is( $retries[0][0]{'cid'}, 'c1', 'retry on the candidate' );
is( $retries[0][1],        'invoke.ai failed : oom', 'retry reason' );
is( $rendered->( { 'args' => '99 -failed x' } )->{'mode'},
    'false', 'unknown item refused' );
is( $rendered->( { 'args' => '11 nopath' } )->{'mode'},
    'false', 'bad path refused' );

## --- tts : stale sweep --- ##
ok( $code{'tts.avatar.stale_arm'}->(), 'sweep armed' );
is( $timers[-1]{'after'}, 1560, 'window from interval type default' );
ok( $code{'tts.avatar.stale_arm'}->(), 'second arm is a no-op' );
is( scalar @timers, 1, 'one timer only' );
@sent = ();
$data{'tts.avatar.rec'}{'elf'}{'cand'}{'c3'}
    = { 'state' => 'rendering', 'item' => 31 };
## ntime clock : 4200 per second. a render 5 s old survives a sweep ##
$data{'tts.avatar.rec'}{'elf'}{'cand'}{'c4'}
    = { 'state' => 'rendering', 'item' => 41, 'requested' => 1795 * 4200 };
$now = 1800 * 4200;
$code{'tts.handler.avatar_stale'}->();
is( $data{'tts.avatar.rec'}{'elf'}{'cand'}{'c4'}{'state'},
    'rendering', 'young render survives' );
my $cand = $data{'tts.avatar.rec'}{'elf'}{'cand'};
is( $cand->{'c2'}{'state'}, 'queued',        'old render queued again' );
is( $sent[0]{'command'},    'invoke.cancel', 'old item cancelled in invoke' );
is( $sent[0]{'call_args'}{'args'}, 21,       'cancel names the item' );
is( $cand->{'c3'}{'state'}, 'rendering', 'unstamped render stamped, kept' );
is( $cand->{'c3'}{'requested'}, 1800 * 4200, 'stamped with now' );
is( scalar @timers,             2,           're-armed while one renders' );
$now = ( 1800 + 1559 ) * 4200;
$code{'tts.handler.avatar_stale'}->();
is( $cand->{'c3'}{'state'}, 'rendering', 'one second short of the window' );
pop @timers;
$now = ( 1800 + 1560 ) * 4200;
$code{'tts.handler.avatar_stale'}->();
is( $cand->{'c3'}{'state'}, 'queued', 'stamped render times out later' );
is( scalar @timers,         2,        'no re-arm when nothing renders' );
is_deeply( $data{'tts.avatar.stale_state'}, {}, 'rhythm reset' );

## --- restore judges persisted ages at once --- ##
$data{'tts.avatar.stale_timer'} = 'timer';
$cand->{'c5'} = { 'state' => 'rendering', 'item' => 51, 'requested' => 1 };
@sent         = ();
ok( $code{'tts.avatar.stale_arm'}->(TRUE), 'arm at once' );
is( $cand->{'c5'}{'state'}, 'queued', 'old persisted render queued at once' );
is( $sent[0]{'call_args'}{'args'}, 51, 'its item cancelled' );

## --- completed without an image --- ##
@sent = ();
$code{'invoke.result_image'} = sub {''};
job(16);
$poll->(
    {   'ok'     => 1,
        'status' => 200,
        'body'   => body('completed'),
        'params' => { 'item_id' => 16 }
    }
);
like(
    $sent[0]{'call_args'}{'args'} // '',
    qr{\A16 -failed completed without an image},
    'no image : notice'
);

done_testing();

#,,..,.,,,...,.,,,...,...,.,,,..,,...,,..,,,,,..,,...,...,..,,,.,,.,,,.,,,.,,,
#DYE3PNBYH7TOCBNIE7UTTUJNTBUJWP6YA7LWXF76FEMG6VPET7ERDUI3KKYR6VE2EPBQWLYNCEDCG
#\\\|LZWD3GRTKQBSJXLKOGRPCQSCKOWVWGBVTQI5NB2C6YFA4AC7E6F \ / AMOS7 \ YOURUM ::
#\[7]3SGNX7ULPSSVK5ENN4BHLK5MAKMWVKT63UKFAY364QCQXPMEJACA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
