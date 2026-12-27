#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## tts source_zenka : exact cube aliases, trusted announced requesters and ##
## argument parsing for every speech \ render request. direct mcp and user ##
## calls keep their session path. real command sources, stubbed services   ##
use File::Spec;
use File::Temp qw| tempdir |;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;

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

our %data;
our %code;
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
    open my $fh, '<', File::Spec->catfile( $root_path, 'src', $name )
        or die "cannot read $name : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $src = <$fh>;
    close $fh;
    $src =~ s{\n#[^\n]*\z}{\n} while $src =~ m{\n#[,\[\\|:][^\n]*\z};
    my @seg = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $src, -1;
    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $translated = join '', @seg;
    my $sub        = eval "sub { $translated }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

my @requests = qw| speak prepare play speak-event speech-publish speech-spec
    speech-replay retry cancel-render |;
load_module('tts.args');
load_module('tts.amos_user');
load_module('tts.requester');
load_module('tts.event.allowed');
load_module('tts.notice.send');
load_module('tts.cmd.speech-override');
load_module("tts.cmd.$ARG") for @requests;
ok( @requests == 9, 'all nine request command sources compile' );

##[ exact cube aliases ]######################################################

my @aliases;
open my $afh, '<', "$root_path/cfg/zenki/cube/command_aliases"
    or die "cannot read command_aliases : $OS_ERROR";
my $in_aliases = FALSE;
while ( my $line = <$afh> ) {
    if ( $line =~ m{^setup\.aliases\.source_zenka\s*=\s*(.*)$} ) {
        $in_aliases = TRUE;
        push @aliases, grep { $ARG ne '\\' } split m{\s+}, $1;
        next;
    }
    next if not $in_aliases;
    last if $line =~ m{^\#};
    push @aliases, grep { $ARG ne '\\' } split m{\s+}, $line;
}
close $afh;
@aliases = grep {m{\Atts\.}} @aliases;
## target-register carries the caller name for the presence user ##
my @expected = sort map {"tts.$ARG"} @requests, 'target-register';
ok( !@aliases, 'no tts request is left on the plain source_zenka list' );
my %kind_aliases;
open $afh, '<', "$root_path/cfg/zenki/cube/command_aliases"
    or die "cannot read command_aliases : $OS_ERROR";
$in_aliases = FALSE;

while ( my $line = <$afh> ) {
    if ( $line =~ m{^setup\.aliases\.(\w+)\s*=\s*(.*)$} ) {
        my ( $list, $rest ) = ( $1, $2 );
        $in_aliases = $list =~ m{\Asource_zenka_kind(?:_sid)?\z};
        $line       = $rest;
    }
    next if not $in_aliases;
    next if $line =~ m{^\#};
    $kind_aliases{$ARG} = TRUE for grep {m{\Atts\.}} split m{\s+}, $line;
}
close $afh;
ok( join( ' ', sort keys %kind_aliases ) eq join( ' ', @expected ),
    'tts requests use the source_zenka_kind [ _sid ] lists'
);

##[ requester source name for the speech target ]#############################
{
    local $data{'tts'}{'test'}{'session_user'} = 'cube';
    my $c   = { 'args' => 'taeki kind:user hello', 'session_id' => 'cube' };
    my $who = $code{'tts.requester'}->( $c, undef, TRUE );
    ok( $who->{'id'} eq 'cube' && ( $who->{'source'} // '' ) eq 'taeki',
        'a user call stays cube and keeps its name as source'
    );
    $c   = { 'args' => 'notify kind:zenka hello', 'session_id' => 'cube' };
    $who = $code{'tts.requester'}->( $c, undef, TRUE );
    ok( ( $who->{'source'} // '' ) eq 'notify',
        'a zenka call keeps its name as source'
    );
    $c = {
        'args'       => 'taeki kind:user sid:42 hello sid:7',
        'session_id' => 'cube'
    };
    $who = $code{'tts.requester'}->( $c, undef, TRUE );
    ok( ( $who->{'sid'} // '' ) eq '42' && $c->{'args'} eq 'hello sid:7',
        'the cube-set sid after the kind is taken, a later one stays text'
    );
    $c   = { 'args' => 'taeki sid:42 hello', 'session_id' => 'cube' };
    $who = $code{'tts.requester'}->( $c, undef, TRUE );
    ok( !defined $who->{'sid'}, 'a sid without a cube kind word is ignored' );
}

##[ requester trust and direct caller paths ]#################################

my $session_user = qw| unknown |;
$code{'base.session.user'}        = sub {$session_user};
$data{'system'}{'root_path'}      = $root_path;
$data{'tts'}{'cfg'}{'mcp_agents'} = 'claude kimi';
$data{'tts'}{'cfg'}{'task_zenki'} = 'coding';
$data{'tts'}{'cfg'}{'event'}      = {
    'sign-request'  => { 'class' => 'signing' },
    'user-question' => {
        'class'     => 'user-question',
        'producers' => 'protocol-7-menu'
    },
    'task-failed' => { 'class' => 'failure', 'producers' => 'coding' }
};

sub requester {
    my ( $user, $args, $announced, %extra ) = @ARG;
    $session_user = $user;
    my $c = { 'args' => $args, 'session_id' => 42, %extra };
    local $call = $c;
    my $who = $code{'tts.requester'}->( $c, undef, $announced );
    return ( $who, $c );
}

my ( $who, $c ) = requester(
    'cube', 'acquire acquire priority=elf hello',
    TRUE,   'param' => { 'route_source' => 'impersonator' }
);
ok( $who->{'id'} eq 'acquire'
        && $who->{'session_user'} eq 'cube'
        && $c->{'args'} eq 'priority=elf hello',
    'announced name wins and a repeated source word is dropped'
);
( $who, $c ) = requester( 'cube', 'coding corr=c-7 task=task-9 hello', TRUE );
ok( $who->{'id'} eq 'coding'
        && $who->{'route'} eq 'task'
        && $who->{'correlation'} eq 'c-7'
        && $who->{'task'} eq 'task-9'
        && $c->{'args'} eq 'corr=c-7 task=task-9 hello',
    'announced coding request keeps its task route and correlation'
);
( $who, $c ) = requester(
    'cube', 'unix-root priority=user-command acquire words',
    TRUE,   'param' => { 'route_source' => 'acquire' }
);
ok( $who->{'id'} eq 'cube'
        && $who->{'route'} eq 'cube'
        && $c->{'args'} eq 'priority=user-command acquire words',
    'human p7c caller stays cube and ignores a spoofed zenka source'
);
( $who, $c ) = requester(
    'cube', 'unknown-human acquire words',
    TRUE,   'param' => { 'route_source' => 'acquire' }
);
ok( $who->{'id'} eq 'cube' && $c->{'args'} eq 'acquire words',
    'unknown announced names fail closed to the human cube path'
);

my ( $notice_target, $notify_list );
$code{'tts.route_send'} = sub {
    $notice_target = shift;
    return TRUE;
};
$code{'tts.notice.to_notify_list'} = sub {
    $notify_list = { 'ref' => $ARG[0], 'who' => $ARG[1] };
    return TRUE;
};
$code{'tts.notice.send'}->(
    {   'ref'   => 'tts.HUMAN',
        'state' => 'ready',
        'subs'  => {
            $who->{'id'} => {
                'route'  => $who->{'route'},
                'notice' => 'pending'
            }
        }
    }
);
ok( !defined($notice_target)
        && $notify_list->{'who'} eq 'cube'
        && $notify_list->{'ref'} eq 'tts.HUMAN',
    'human render notice uses the notify list, never a user command target'
);

##[ cube-forwarded authentication kind ]######################################

( $who, $c ) = requester( 'cube', 'acquire kind:zenka hello', TRUE );
ok( $who->{'id'} eq 'acquire' && $c->{'args'} eq 'hello',
    'kind:zenka from the cube earns the zenka identity without files'
);
( $who, $c ) = requester( 'cube', 'unknown-zenka kind:zenka hello', TRUE );
ok( $who->{'id'} eq 'unknown-zenka' && $c->{'args'} eq 'hello',
    'kind:zenka wins over the file rule for an unlisted name'
);
( $who, $c ) = requester( 'cube', 'coding kind:user hello', TRUE );
ok( $who->{'id'} eq 'cube' && $c->{'args'} eq 'hello',
    'kind:user keeps a zenka-named caller on the human cube path'
);
( $who, $c ) = requester( 'cube', 'unix-root kind:user kind:zenka hi', TRUE );
ok( $who->{'id'} eq 'cube' && $c->{'args'} eq 'hi',
    'a caller-sent kind word after the cube kind is dropped'
);
( $who, $c )
    = requester( 'cube', 'unix-root kind:user unix-root kind:zenka hi',
    TRUE );
ok( $who->{'id'} eq 'cube' && $c->{'args'} eq 'hi',
    'a spoofed name and kind pair is dropped like the name'
);
( $who, $c ) = requester( 'cube', 'acquire kind:other hello', TRUE );
ok( $who->{'id'} eq 'acquire' && $c->{'args'} eq 'hello',
    'an unknown kind word is dropped and the file rule decides'
);

my $zenki_tmp
    = tempdir( 'tts-source-zenki-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
for my $name (qw| unix-root zenka-a |) {
    mkdir "$zenki_tmp/$name";
    open my $fh, '>', "$zenki_tmp/$name/zenka.v7" or die $OS_ERROR;
    close $fh;
}
mkdir "$zenki_tmp/cube";
open my $ufh, '>', "$zenki_tmp/cube/access.users" or die $OS_ERROR;
say {$ufh} 'access.cmd.usr.unix-root = ** ..*.**';
close $ufh;
open my $zfh, '>', "$zenki_tmp/cube/auth.zenki" or die $OS_ERROR;
say {$zfh} 'auth.setup.usr.unix-root = :zenka: :unix:root';
say {$zfh} 'auth.setup.usr.zenka-a = :zenka:';
close $zfh;
{
    local $data{'tts'}{'test'}{'zenki_root'} = $zenki_tmp;
    ( $who, $c ) = requester( 'cube', 'unix-root AMOS user words', TRUE );
    ok( $who->{'id'} eq 'cube' && $c->{'args'} eq 'AMOS user words',
        'access.users wins when the same name also allows zenka auth'
    );
    ( $who, $c ) = requester( 'cube', 'zenka-a render words', TRUE );
    ok( $who->{'id'} eq 'zenka-a' && $c->{'args'} eq 'render words',
        'auth.zenki zenka method earns a zenka requester identity'
    );
}
( $who, $c ) = requester( 'claude', 'corr=c-1', TRUE, 'data' => 'body text' );
ok( $who->{'id'} eq 'claude'
        && $who->{'route'} eq 'mcp'
        && $who->{'correlation'} eq 'c-1'
        && $c->{'args'} eq 'corr=c-1',
    'direct mcp caller keeps its session identity and arguments'
);
( $who, $c ) = requester( 'unix-root', 'root words', TRUE );
ok( $who->{'id'} eq 'unix-root'
        && $who->{'route'} eq 'cube'
        && $c->{'args'} eq 'root words',
    'direct user arguments are not consumed as a zenka name'
);
( $who, $c ) = requester( 'cube', 'user-question on', FALSE );
ok( $who->{'id'} eq 'cube' && $c->{'args'} eq 'user-question on',
    'unaliased cube commands keep their original first argument'
);
( $who, $c )
    = requester( 'cube', 'corr=c-2', FALSE,
    'param' => { 'route_source' => 'claude.node' } );
ok( $who->{'id'} eq 'cube' && $who->{'route'} eq 'cube',
    'a param route_source is ignored : an unaliased cube call stays cube' );
( $who, $c )
    = requester( 'cube', 'claude kind:zenka sid:s-77 corr=c-3 hi', TRUE );
ok( $who->{'id'} eq 'claude'
        && $who->{'route'} eq 'mcp'
        && $who->{'sid'} eq 's-77'
        && $c->{'args'} eq 'corr=c-3 hi',
    'the cube alias gives id, kind and sending session'
);

sub invoke {
    my ( $name, $user, $command_call ) = @ARG;
    $session_user = $user;
    $command_call->{'session_id'} = 42;
    local $call = $command_call;
    return $code{"tts.cmd.$name"}->($command_call);
}

##[ prepare and speak ]#######################################################

my ( $request, $play, $event, $resolve, $spec, $cancel );
$code{'tts.request.submit'} = sub {
    $request = shift;
    return {
        'ok'        => TRUE,
        'reference' => 'tts.REQUEST',
        'state'     => 'queued'
    };
};
$c = { 'args' => 'acquire acquire priority=elf corr=a-1 text here' };
my $r = invoke( 'prepare', 'cube', $c );
ok( $r->{'mode'} eq 'true'
        && $request->{'text'} eq 'text here'
        && $request->{'priority'} eq 'elf'
        && $request->{'requester'}{'id'} eq 'acquire'
        && $request->{'requester'}{'correlation'} eq 'a-1',
    'prepare strips both prefix words before options and utterance text'
);
$c = { 'args' => 'acquire impersonator words' };
invoke( 'prepare', 'cube', $c );
ok( $request->{'requester'}{'id'} eq 'acquire'
        && $request->{'text'} eq 'impersonator words',
    'a caller-sent name stays text and never replaces the announced name'
);
$c = { 'args' => 'corr=c-3', 'data' => 'private body' };
invoke( 'prepare', 'claude', $c );
ok( $request->{'requester'}{'id'} eq 'claude'
        && $request->{'requester'}{'route'} eq 'mcp'
        && $request->{'text'} eq 'private body',
    'unprefixed mcp prepare keeps its body and correlation path'
);

my @priority;
$code{'tts.priority.allowed'} = sub {
    push @priority, [ $ARG[0], $ARG[1] ];
    return TRUE;
};
$code{'tts.play.command'} = sub {
    ( $call, my $ref, my $prio, $play, my $opt ) = @ARG;
    return { 'mode' => 'deferred', 'ref' => $ref, 'priority' => $prio };
};
$c = { 'args' => 'coding priority=user-command say this' };
$r = invoke( 'speak', 'cube', $c );
ok( $r->{'mode'} eq 'deferred'
        && $request->{'text'} eq 'say this'
        && $request->{'requester'}{'id'} eq 'coding'
        && $play->{'id'} eq 'coding'
        && $r->{'priority'} eq 'user-command',
    'speak keeps announced priority and requester through playback'
);
@priority = ();
$c        = {
    'args'  => 'unix-root acquire words',
    'param' => { 'route_source' => 'acquire' }
};
$r = invoke( 'speak', 'cube', $c );
ok( $r->{'mode'} eq 'deferred'
        && $request->{'text'} eq 'acquire words'
        && $request->{'requester'}{'id'} eq 'cube'
        && $play->{'id'} eq 'cube'
        && $r->{'priority'} eq 'user-command'
        && $priority[0][0] eq 'cube',
    'AMOS user p7c speak keeps user-command and never adopts a spoofed zenka'
);
$c = { 'args' => 'acquire tts.REQUEST' };
$r = invoke( 'play', 'cube', $c );
ok( $r->{'ref'} eq 'tts.REQUEST' && $play->{'id'} eq 'acquire',
    'play strips the announced name before its reference'
);

##[ typed events ]############################################################

$code{'tts.event.submit'} = sub {
    $event = shift;
    return { 'ok' => FALSE, 'error' => 'producer not allowed' }
        if not $code{'tts.event.allowed'}
        ->( $event->{'requester'}{'id'}, $event->{'kind'} );
    return { 'ok' => TRUE, 'state' => 'queued' };
};
$code{'tts.event.resolve'} = sub {
    return { 'ok' => FALSE, 'error' => 'producer not allowed' }
        if not $code{'tts.event.allowed'}->( $ARG[2]{'id'}, $ARG[0] );
    $resolve = { 'kind' => $ARG[0], 'event_id' => $ARG[1], 'who' => $ARG[2] };
    return { 'ok' => TRUE, 'state' => 'resolved' };
};
$c = {
    'args'  => 'protocol-7-menu kind=user-question id=q-1 count=2',
    'param' => { 'route_source' => 'impersonator' }
};
$r = invoke( 'speak-event', 'cube', $c );
ok( $r->{'mode'} eq 'true'
        && $event->{'kind'} eq 'user-question'
        && $event->{'id'} eq 'q-1'
        && $event->{'slots'}{'count'} == 2
        && $event->{'requester'}{'id'} eq 'protocol-7-menu',
    'speak-event authorizes the announced producer and keeps typed slots'
);
$c = { 'args' => 'coding kind=task-failed id=t-1 state=resolved' };
invoke( 'speak-event', 'cube', $c );
ok( $resolve->{'who'}{'id'} eq 'coding',
    'event resolution uses the announced producer' );
$c = {
    'args'  => 'unix-root kind=sign-request id=sign-amos-user',
    'param' => { 'route_source' => 'acquire' }
};
$r = invoke( 'speak-event', 'cube', $c );
ok( $r->{'mode'} eq 'true'
        && $event->{'kind'} eq 'sign-request'
        && $event->{'requester'}{'id'} eq 'cube',
    'AMOS user sign request keeps cube '
        . 'producer authorization after p7c prefix'
);
$c = {    'args' => 'unix-root kind=sign-request '
        . 'id=sign-amos-user state=resolved' };
$r = invoke( 'speak-event', 'cube', $c );
ok( $r->{'mode'} eq 'true' && $resolve->{'who'}{'id'} eq 'cube',
    'AMOS user sign resolution also remains authorized as cube'
);
$c = { 'args' => 'unix-root kind=user-question id=amos-user-q-1' };
$r = invoke( 'speak-event', 'cube', $c );
ok( $r->{'mode'} eq 'true'
        && $event->{'kind'} eq 'user-question'
        && $event->{'requester'}{'id'} eq 'cube',
    'user-question keeps its former cube producer authorization'
);

$code{'tts.state.save'} = sub {TRUE};
$code{'tts.play.pump'}  = sub {TRUE};
$c                      = { 'args' => 'signing on' };
$r                      = invoke( 'speech-override', 'cube', $c );
ok( $r->{'mode'} eq 'true'
        && $r->{'data'} eq 'signing=on'
        && $data{'tts'}{'override'}{'signing'} == TRUE,
    'AMOS user quiet-hours override keeps its unaliased cube path'
);

##[ speech publication and specification ]####################################

my @amos_user;
my $real_amos_user = $code{'tts.amos_user'};
$code{'tts.amos_user'} = sub {
    push @amos_user, $ARG[0] // '';
    return $real_amos_user->(@ARG);
};
$code{'tts.speech.spec'} = sub {
    $spec = { 'text' => $ARG[0], 'voice' => $ARG[1] };
    return {
        'ok'    => TRUE,
        'ref'   => 'tts.SPEECH',
        'voice' => 'cpu-female',
        'bytes' => 13,
        'sum'   => 'speech-sum',
        'text'  => $ARG[0]
    };
};
$code{'channels.envelope.new'}    = sub { { 'event.id' => 'ev-1' } };
$code{'channels.envelope.encode'} = sub {'encoded'};
$code{'tts.route_send'}           = sub {TRUE};
$code{'tts.speech.subscribe'}     = sub {TRUE};
$c = { 'args' => 'acquire voice=cpu-female publish this' };
$r = invoke( 'speech-publish', 'cube', $c );
ok( $r->{'mode'} eq 'true'
        && $spec->{'text'} eq 'publish this'
        && $spec->{'voice'} eq 'cpu-female',
    'speech-publish strips the announced name before voice and text'
);
ok( join( ' ', @amos_user ) eq 'acquire cube',
    'speech-publish retains AMOS user authorization from the cube transport'
);
$c = { 'args' => 'channels voice=cpu-female specification text' };
$r = invoke( 'speech-spec', 'cube', $c );
ok( $r->{'mode'} eq 'size'
        && $spec->{'text'} eq 'specification text'
        && $spec->{'voice'} eq 'cpu-female',
    'speech-spec does not treat its payload as the caller identity'
);

##[ replay, retry and cancellation ]##########################################

$data{'tts'}{'speech'}{'events'}{'notify.ev-1'} = { 'play' => 'first' };
$code{'tts.speech.note'}                        = sub {TRUE};
$code{'tts.speech.play'}                        = sub {
    my $id = shift;
    return { 'ok' => TRUE, 'id' => $id };
};
@amos_user = ();
$c         = {
    'args'  => 'root notify.ev-1',
    'param' => { 'route_source' => 'acquire' }
};
$r = invoke( 'speech-replay', 'cube', $c );
ok( $r->{'mode'} eq 'true'
        && $r->{'data'} eq 'replaying notify.ev-1 notify.ev-1'
        && join( ' ', @amos_user ) eq 'cube',
    'AMOS user speech-replay ignores spoofed '
        . 'source and uses tts.amos_user as cube'
);

$data{'tts'}{'ref'}{'tts.FAILED'} = {
    'state' => 'failed',
    'text'  => 'again',
    'subs'  => { 'acquire' => { 'notice' => 'sent' } }
};
$code{'tts.text.sanitize'} = sub { { 'ok' => TRUE, 'text' => $ARG[0] } };
$code{'tts.render.kick'}   = sub {TRUE};
$code{'tts.state.save'}    = sub {TRUE};
$c                         = { 'args' => 'acquire tts.FAILED' };
$r                         = invoke( 'retry', 'cube', $c );
ok( $r->{'mode'} eq 'true'
        && $r->{'data'} eq 'tts.FAILED queued'
        && $data{'tts'}{'ref'}{'tts.FAILED'}{'state'} eq 'queued',
    'retry resolves the reference after the announced name'
);

$code{'tts.render.cancel_for'} = sub {
    $cancel = { 'ref' => $ARG[0], 'id' => $ARG[1] };
    return { 'ok' => TRUE };
};
$c = { 'args' => 'acquire tts.SHARED' };
$r = invoke( 'cancel-render', 'cube', $c );
ok( $r->{'mode'} eq 'true'
        && $cancel->{'ref'} eq 'tts.SHARED'
        && $cancel->{'id'} eq 'acquire',
    'cancel-render removes a subscription for the announced requester'
);

say '';
say "passed $pass failed $fail";
exit( $fail ? 1 : 0 );

#,,..,...,,,.,,.,,,..,...,..,,,..,,..,,,.,,,,,..,,...,...,...,.,,,..,,,.,,,.,,
#QJBWRRUE5KI7KZZLETPFW4S7SLJEIRAASA227QL2SHIGPJQCUKSEX3ZZEVUZZLL7NC77HHGZ4HR22
#\\\|DMNOUWYKILA7NRN5TL77M56ZOD3QAVB6LEEVCKOWBLOX7GXOVY3 \ / AMOS7 \ YOURUM ::
#\[7]CAWIYOYJ3J65JRGG6OJ6XIJX4KCCI4RKI7NDEXFIPHHQR7M5UGAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
