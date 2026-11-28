#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## safe bucket gates and queued-action scope derivation, no zenka started ##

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
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $cond, $name ) = @ARG;
    if   ($cond) { $pass++; say "ok   - $name" }
    else         { $fail++; say "FAIL - $name" }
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

load_module($ARG) for qw| events.bucket.parse_args events.bucket.action_route
    events.bucket.gate.parse events.bucket.gate.holds
    events.bucket.gate.check events.cmd.bucket-add
    coding.queue_action.scope coding.queue_action.add
    coding.safe_check.next coding.handler.safe_check
    coding.handler.safe_check_guard |;

my $gate = $code{'events.bucket.gate.parse'}->('safe:host');
ok( $gate->{'kind'} eq 'safe'
        && $gate->{'scope'} eq 'host'
        && $gate->{'text'} eq 'safe:host',
    'parse : safe host'
);
$gate = $code{'events.bucket.gate.parse'}->('safe:zenka=invoke-web');
ok( $gate->{'kind'} eq 'safe'
        && $gate->{'scope'} eq 'zenka=invoke-web'
        && $gate->{'text'} eq 'safe:zenka=invoke-web',
    'parse : safe zenka'
);
$gate = $code{'events.bucket.gate.parse'}
    ->('safe:files=src/events.fire+cfg/zenki/events/zenka.v7');
ok( $gate->{'kind'} eq 'safe'
        && $gate->{'scope'} eq
        'files=src/events.fire+cfg/zenki/events/zenka.v7'
        && $gate->{'text'} eq
        'safe:files=src/events.fire+cfg/zenki/events/zenka.v7',
    'parse : safe file list is normalized once'
);
ok( defined $code{'events.bucket.gate.parse'}->('safe:files=a++b')->{'error'}
        && defined $code{'events.bucket.gate.parse'}->('safe:zenka=BAD')
        ->{'error'}
        && defined $code{'events.bucket.gate.parse'}->('safe:other')
        ->{'error'},
    'parse : malformed safe scopes are refused'
);
$gate = $code{'events.bucket.gate.parse'}->('claude:5h<60');
ok( $gate->{'kind'} eq 'budget'
        && $gate->{'provider'} eq 'claude'
        && $gate->{'window'} eq '5h'
        && $gate->{'percent'} == 60,
    'parse : budget gates are unchanged'
);

my $holds = $code{'events.bucket.gate.holds'}->( $gate, 'holds' );
ok( !$holds->{'open'}, 'holds : a budget does not read a safe answer' );
$gate  = $code{'events.bucket.gate.parse'}->('safe:host');
$holds = $code{'events.bucket.gate.holds'}->( $gate, 'holds' );
ok( $holds->{'open'} && $holds->{'readable'},
    'holds : holds opens a safe gate'
);
$holds = $code{'events.bucket.gate.holds'}
    ->( $gate, 'not : render running ; sign run pending' );
ok( !$holds->{'open'}
        && $holds->{'readable'}
        && $holds->{'reading'} eq 'render running ; sign run pending',
    'holds : not closes with all reasons as the reading'
);
$holds = $code{'events.bucket.gate.holds'}->( $gate, 'unclear' );
ok( !$holds->{'open'} && !$holds->{'readable'},
    'holds : a malformed answer is closed and unreadable'
);

my $scope = $code{'coding.queue_action.scope'}->('invoke-web.reload all');
ok( $scope eq 'zenka=invoke-web',
    'scope : a zenka reload derives its zenka' );
$scope = $code{'coding.queue_action.scope'}->('v7-zenki.restart invoke-web');
ok( $scope eq 'zenka=invoke-web', 'scope : restart derives its zenka' );
$scope
    = $code{'coding.queue_action.scope'}->('v7-zenki.start_once invoke-web');
ok( $scope eq 'zenka=invoke-web', 'scope : start_once derives its zenka' );
$scope = $code{'coding.queue_action.scope'}->('coding.list-tools');
ok( $scope eq 'host', 'scope : another command defaults to host' );
$scope = $code{'coding.queue_action.scope'}
    ->( 'coding.apply-staged', 'files=src/a+src/b' );
ok( $scope eq 'files=src/a+src/b', 'scope : an explicit file scope wins' );
ok( ref $code{'coding.queue_action.scope'}->( 'x.y', 'files=a++b' ) eq 'HASH',
    'scope : an invalid explicit scope is refused'
);

my ( @pending, @timers, %replies );
my $route_ok = TRUE;
$code{'protocol-7.route-send'} = sub {
    push @pending, shift;
    return $route_ok;
};
$code{'base.interval.next'} = sub {13};
$code{'base.reply.mode_text'}
    = sub { my $r = shift; return ( $r->{'mode'}, $r->{'text'} ) };
$code{'base.callback.cmd_reply'}
    = sub { $replies{ $ARG[0] } = $ARG[1]; TRUE };

{

    package FakeTimer;
    sub new    { bless { 'active' => 1 }, $_[0] }
    sub cancel { $_[0]{'active'} = 0 }
}
$code{'event.add_timer'} = sub {
    my $args = shift;
    push @timers, $args;
    return FakeTimer->new;
};

{

    package FakeEvent;
    sub new  { bless { 'data' => $_[1] }, $_[0] }
    sub w    { $_[0] }
    sub data { $_[0]->{'data'} }
}

my $state = {
    'reply_id' => 77,
    'reasons'  => [],
    'checks'   => [
        {   'source'  => 'models',
            'command' => 'models.gpu-lease-state',
            'kind'    => 'lease'
        }
    ]
};
$code{'coding.safe_check.next'}->($state);
$code{'coding.handler.safe_check'}->(
    {   'mode'   => 'size',
        'text'   => 'unknown',
        'params' => $pending[-1]->{'reply'}{'params'}
    }
);
$code{'coding.handler.safe_check'}->(
    {   'mode'   => 'size',
        'text'   => "enabled : yes\nholder  : none\n",
        'params' => $pending[-1]->{'reply'}{'params'}
    }
);
ok( $replies{77}{'data'} eq 'holds' && !defined $state->{'guard'},
    'safe-check : a remote idle answer completes and clears its guard'
);

@pending = @timers = ();
$state   = {
    'reply_id' => 78,
    'reasons'  => [],
    'checks'   => [
        {   'source'  => 'invoke-web',
            'command' => 'invoke-web.queue',
            'kind'    => 'render'
        }
    ]
};
$code{'coding.safe_check.next'}->($state);
$code{'coding.handler.safe_check_guard'}
    ->( FakeEvent->new( $timers[0]->{'data'} ) );
$code{'coding.handler.safe_check_guard'}
    ->( FakeEvent->new( $timers[1]->{'data'} ) );
ok( $replies{78}{'data'} eq 'not : invoke-web not reachable',
    'safe-check : no remote answer fails closed'
);

$route_ok = FALSE;
my $answer = $code{'coding.safe_check.next'}->(
    {   'reply_id' => 79,
        'reasons'  => [],
        'checks'   => [
            {   'source'  => 'models',
                'command' => 'models.gpu-lease-state',
                'kind'    => 'lease'
            }
        ]
    }
);
ok( $answer->{'data'} eq 'not : models not reachable' && !exists $replies{79},
    'safe-check : an unroutable source '
        . 'fails closed at once, returned directly'
);

## presence, working, then the source on unknown ; lease targets stay ##
## scoped                                                             ##
$route_ok = TRUE;
my $run_check = sub {
    my ( $id, $check, $present, $text, $working ) = @ARG;
    $working //= 'unknown';
    @pending = @timers = ();
    my $s = { 'reply_id' => $id, 'reasons' => [], 'checks' => [$check] };
    $code{'coding.safe_check.next'}->($s);
    my $first = $pending[-1];
    $code{'coding.handler.safe_check'}->(
        {   'mode'   => $present ? 'true' : 'false',
            'text'   => '',
            'params' => $first->{'reply'}{'params'}
        }
    );
    if ($present) {
        $code{'coding.handler.safe_check'}->(
            {   'mode'   => 'size',
                'text'   => $working,
                'params' => $pending[-1]->{'reply'}{'params'}
            }
        );
        if ( length( $check->{'command'} // '' )
            and $working !~ m{\A(?:idle|working\s*:)} ) {
            $code{'coding.handler.safe_check'}->(
                {   'mode'   => 'size',
                    'text'   => $text,
                    'params' => $pending[-1]->{'reply'}{'params'}
                }
            );
        }
    }
    return ( $first, $replies{$id}{'data'}, [@pending] );
};
my $lease = {
    'source'  => 'models',
    'command' => 'models.gpu-lease-state',
    'kind'    => 'lease',
    'holder'  => 'invoke-web'
};
my ( $first, $data )
    = $run_check->( 80, {%$lease}, TRUE, "holder   : coding\n" );
ok( $first->{'command'} eq 'present'
        && $first->{'call_args'}{'args'} eq 'models',
    'safe-check : presence is asked before the source'
);
ok( $data eq 'holds', 'safe-check : a lease held by another zenka holds' );
( undef, $data )
    = $run_check->( 81, {%$lease}, TRUE, "holder   : invoke-web\n" );
ok( $data eq 'not : gpu lease held by invoke-web',
    'safe-check : a lease held by the target blocks'
);
( undef, $data ) = $run_check->(
    82,
    {   'source'  => 'invoke-web',
        'command' => 'invoke-web.queue',
        'kind'    => 'render'
    },
    FALSE, ''
);
ok( $data eq 'holds', 'safe-check : an absent zenka is not asked, it holds' );
my $cycle = {
    'source'  => 'jobsite',
    'command' => 'jobsite.status',
    'kind'    => 'cycle'
};
( undef, $data ) = $run_check->(
    83, {%$cycle}, TRUE,
    "\n .: jobsite scan :.\n :\n :  cycle        : assessing\n"
);
ok( $data eq 'not : jobsite cycle assessing',
    'safe-check : a running jobsite cycle blocks'
);
( undef, $data ) = $run_check->(
    84, {%$cycle}, TRUE,
    "\n .: jobsite scan :.\n :\n :  cycle        : idle\n"
);
ok( $data eq 'holds', 'safe-check : an idle jobsite holds' );

my $sent;
( undef, $data, $sent ) = $run_check->(
    85,
    {   'source'  => 'invoke-web',
        'command' => 'invoke-web.queue',
        'kind'    => 'render'
    },
    TRUE, '', 'idle'
);
ok( $data eq 'holds'
        && @$sent == 2
        && $sent->[1]{'command'} eq 'invoke-web.working',
    'safe-check : working idle skips the legacy render probe'
);
( undef, $data, $sent ) = $run_check->(
    86,
    {   'source'  => 'invoke-web',
        'command' => 'invoke-web.queue',
        'kind'    => 'render'
    },
    TRUE, '',
    "working : render item 42 [ 3 of 20 steps ]\nworking : queue 2 pending"
);
ok( $data eq 'not : invoke-web render item 42 [ 3 of '
        . '20 steps ] ; invoke-web queue 2 pending' && @$sent == 2,
    'safe-check : working items are reasons and skip the legacy probe'
);
( undef, $data ) = $run_check->(
    87, { 'source' => 'example', 'command' => '', 'kind' => 'working' },
    TRUE, '', 'unknown'
);
ok( $data eq 'not : example state unknown',
    'safe-check : unknown without a legacy probe fails closed by name' );
( undef, $data ) = $run_check->(
    88, { 'source' => 'example', 'command' => '', 'kind' => 'working' },
    TRUE, '', 'idle'
);
ok( $data eq 'holds', 'safe-check : a generic zenka can adopt and be idle' );

@pending = @timers = ();
$state   = {
    'reply_id' => 89,
    'reasons'  => [],
    'checks'   =>
        [ { 'source' => 'example', 'command' => '', 'kind' => 'working' } ]
};
$code{'coding.safe_check.next'}->($state);
$code{'coding.handler.safe_check'}->(
    {   'mode'   => 'true',
        'text'   => '',
        'params' => $pending[-1]->{'reply'}{'params'}
    }
);
$code{'coding.handler.safe_check_guard'}
    ->( FakeEvent->new( $timers[1]->{'data'} ) );
ok( $replies{89}{'data'} eq 'not : example state unknown',
    'safe-check : an unanswered generic working probe fails closed by name' );

my @bucket_call;
$code{'base.ntime.b32'} = sub {'AAAAAAA'};
$code{'park.send'}      = sub { @bucket_call = @ARG; TRUE };
$answer                 = $code{'coding.queue_action.add'}->(
    {   'command'  => 'invoke-web.reload all',
        'to'       => 'notify',
        'scope'    => 'zenka=invoke-web',
        'limit'    => 233,
        'reply_id' => ''
    }
);
ok( $bucket_call[0] eq 'bucket-add'
        && $bucket_call[1] =~ m{\Agate=| gate="safe:zenka=invoke-web"}
        && $bucket_call[1] =~ m{not_after=\d+}
        && $bucket_call[1] =~ m{on_finish="coding\.queue-outcome }
        && $bucket_call[1] =~ m{coding\.queue-run action-AAAAAAA01 notify},
    'queue-action : one bucket entry carries run, gate, limit and outcome'
);

$code{'events.plugin.known'}    = sub {qw| send-command |};
$code{'events.access.route_ok'} = sub {TRUE};
$code{'events.bucket.cycle'}    = sub {undef};
$code{'events.source.arm_all'}  = sub {TRUE};
$code{'events.source.disarm'}   = sub {TRUE};
$code{'events.bucket.save'}     = sub {TRUE};
$code{'events.bucket.gate.arm'} = sub {TRUE};
$code{'events.bucket.get'}      = sub {
    my $owner = shift;
    return $data{'events'}{'buckets'}{$owner} //= {
        'entries' => {},
        'order'   => []
    };
};
$code{'events.bucket.evaluate'} = sub {TRUE};
local $call = { 'args' => 'coding ' . $bucket_call[1] };
$answer = $code{'events.cmd.bucket-add'}->();
my $entry
    = $data{'events'}{'buckets'}{'coding'}{'entries'}{'action-AAAAAAA01'};
ok( $answer->{'mode'} eq 'true'
        && $entry->{'budget'} eq 'safe:zenka=invoke-web'
        && $entry->{'not_after'} > time
        && $entry->{'action'}{'on_finish_states'} eq 'failed,missed,'
        . 'blocked,skipped',
    'bucket-add : gate= accepts safe and keeps its deadline and finish hook'
) or say "#   $answer->{'data'}";
local $call
    = {
          'args' => 'coding bad action=send-command command=coding.queue-run '
        . 'budget=claude:5h<60 gate=safe:host' };
$answer = $code{'events.cmd.bucket-add'}->();
ok( $answer->{'mode'} eq 'false'
        && $answer->{'data'} =~ m{only one of budget= and gate=},
    'bucket-add : budget= and gate= cannot disagree'
);

@pending  = @timers = ();
$route_ok = TRUE;
$code{'events.bucket.gate.check'}->( 'coding', $entry );
ok( $pending[-1]->{'command'} eq 'coding.safe-check'
        && $pending[-1]->{'call_args'}{'args'} eq 'zenka=invoke-web',
    'gate.check : a safe gate asks coding.safe-check with its scope'
);

load_module('events.bucket.evaluate');
$entry->{'not_after'} = time - 1;
my ( $final_state, $final_result );
$code{'events.bucket.finish'} = sub {
    ( undef, undef, $final_state, $final_result ) = @ARG;
    TRUE;
};
$code{'events.bucket.evaluate'}->('coding');
ok( $final_state eq 'missed' && $final_result =~ m{safe wait limit passed},
    'deadline : an expired safe wait ends missed, never fired'
);

say "1..", $pass + $fail;
say "# pass $pass fail $fail";
exit( $fail ? 1 : 0 );

#,,..,,,,,,,,,,,.,,..,...,,,,,,.,,.,,,,..,,,.,..,,...,...,,.,,,,,,,,.,.,,,..,,
#IJTTIIS3FV566QNQ72SHCV7AQ23VEIL6ASC6Q3CSTUSMY6HNNORYM2BUQRIA6QIGWDTEH4DLFXTUO
#\\\|MVC6EMZXB43ZOYDPUTQYCM5W5R6FXQHEYERFUJWW426OZBO5B4A \ / AMOS7 \ YOURUM ::
#\[7]57JLNAJKFCDMWSRIR7UKYEHODPA74FICZB67WOQ3OH34GQ6QXCDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
