#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## tts zenka phase 3 : typed sign \ question events, dedupe and resolution, ##
## spoken patterns, segmented templates with slot vocabularies, the pcm     ##
## composer, quiet hours \ dnd with per-class overrides, restart restore.   ##
## compiles the real src/tts.* modules with the phase 1 translator and a    ##
## real chk-sum.bmw.512.B32, real files in a temp dir. stubbed : routing,   ##
## event loop, stream_child, clock. no zenka started                        ##
use File::Spec;
use File::Temp qw| tempdir |;
use File::Find ();
use IO::Select;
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
use Crypt::Misc qw| encode_b32r |;
use Digest::BMW;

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
    my ( $name, $as ) = @ARG;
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
    $code{ $as // $name } = $sub;
}

opendir( my $dh, "$root_path/src" ) or die;
my @tts = sort grep {m{\Atts\.}} readdir $dh;
closedir $dh;
load_module($ARG) for @tts;
load_module( 'base.chk-sum.bmw.512.B32', 'chk-sum.bmw.512.B32' );
load_module('base.reply.mode_text');
ok( scalar(@tts) > 90, 'all tts modules compile [ ' . scalar(@tts) . ' ]' );

{

    package t::Event;
    sub new  { my ( $c, $d ) = @_; return bless { 'd' => $d }, $c }
    sub w    { return shift }
    sub data { return shift->{'d'} }
}

##[ stubs ]###################################################################

my $NOW = 4200 * 1_000_000;
my ( @LOG, @IDLE, @TIMERS, @CHILDREN, @SENT, @REPLIES, @KEYS, @BACKEND );
my $ROUTE_OK = 1;
my $SPAWN_OK = 1;

$code{'base.logs'} = sub {
    my ( $lvl, $fmt, @a ) = @ARG;
    push @LOG, sprintf( $fmt, map { $ARG // '' } @a );
    return TRUE;
};
$code{'base.log'}                = sub { push @LOG, $ARG[1] // ''; TRUE };
$code{'base.s_warn'}             = sub { push @LOG, $ARG[0] // ''; TRUE };
$code{'base.ntime'}              = sub {$NOW};
$code{'base.interval.next'}      = sub {1.3};
$code{'file.which'}              = sub {undef};
$code{'pulse.wsl.select_server'} = sub { return { 'native' => TRUE } };
$code{'event.add_idle'} = sub { push @IDLE, shift; return { 'idle' => 1 } };
$code{'event.add_timer'}
    = sub { push @TIMERS, shift; return { 'timer' => 1 } };
$code{'event.add_io'}       = sub { return undef };
$code{'stream_child.start'} = sub {
    my $in = shift;
    return { 'error' => 'spawn refused' } if not $SPAWN_OK;
    my $h = { %{$in}, 'stdin' => '', 'pid' => 4000 + @CHILDREN };
    push @CHILDREN, $h;
    return { 'ok' => TRUE, 'handle' => $h };
};
$code{'stream_child.write'}    = sub { $ARG[0]{'stdin'} .= $ARG[1]; TRUE };
$code{'stream_child.close_in'} = sub { $ARG[0]{'closed_in'} = TRUE; TRUE };
$code{'stream_child.gone'}     = sub {
    my ( $h, $reason ) = @ARG;
    return FALSE                              if $h->{'gone'}++;
    $code{ $h->{'on_gone'} }->( $reason, $h ) if defined $h->{'on_gone'};
    return TRUE;
};
$code{'stream_child.stop'} = sub {
    my $h = shift;
    $h->{'stopped'} = TRUE;
    return $code{'stream_child.gone'}->( $h, 'gone' );
};

$data{'tts'}{'clock'} = sub {$NOW};
$data{'tts'}{'test'}{'route_send'} = sub {
    my $p = shift;
    push @SENT, $p;
    return $ROUTE_OK;
};
$data{'tts'}{'test'}{'cmd_reply'} = sub { push @REPLIES, [@ARG]; TRUE };
$data{'tts'}{'test'}{'host_busy'} = FALSE;

## record every cache key input and every backend text ##
my $real_key = $code{'tts.cache.key'};
$code{'tts.cache.key'} = sub { push @KEYS, $ARG[0]; $real_key->(@ARG) };
my $real_stub = $code{'tts.backend.stub.start'};
$code{'tts.backend.stub.start'} = sub {
    push @BACKEND, $ARG[1];
    $real_stub->(@ARG);
};

sub run_idle {
    my $limit = shift // 100000;
    while ( @IDLE and $limit-- > 0 ) {
        my $w = shift @IDLE;
        $code{ $w->{'handler'} }->( $w->{'params'} );
    }
}

sub player_end {    ## the active player child exits ##
    my $exit = shift // 0;
    my $e    = $data{'tts'}{'play'}{'active'} or return FALSE;
    my $h    = $e->{'handle'};
    $code{'tts.player.note'}->( 'exit', { 'exit' => $exit }, $h );
    return $code{'stream_child.gone'}->( $h, 'eof' );
}

##[ environment ]#############################################################

my $tmp = tempdir( 'tts-phase3-XXXXXX', TMPDIR => 1, CLEANUP => 1 );

sub fresh {
    my %cfg = @ARG;
    my $dir = tempdir( 'run-XXXXXX', DIR => $tmp );
    CORE::chmod( 0700, $dir );
    for (qw| cache cache/once state |) { mkdir "$dir/$ARG", 0700 }
    my $test  = $data{'tts'}{'test'};
    my $clock = $data{'tts'}{'clock'};
    my $cfg   = {
        'voice' => {
            'cpu-female' => {
                'kind'     => 'built-in',
                'backend'  => 'stub',
                'model'    => 'm1',
                'revision' => 1,
                'traits'   => 'female elf-like light'
            },
            'cpu-male' => {
                'kind'     => 'built-in',
                'backend'  => 'stub',
                'model'    => 'm2',
                'revision' => 1,
                'traits'   => 'male'
            },
            'ref-voice' => {
                'kind'    => 'reference',
                'backend' => 'stub',
                'model'   => 'm1',
                'consent' => 'AMOS user recorded consent 2026-12-22',
                'ref_sum' => 'A' x 103
            },
            'ref-noconsent' => {
                'kind'    => 'reference',
                'backend' => 'stub',
                'model'   => 'm1',
                'ref_sum' => 'A' x 103
            }
        },
        'default_voice' => 'cpu-female',
        'compose'       => { 'lead_ms' => 0, 'one_pass_chars' => 0 },
        'allow'         => {
            'coding' => 'user-blocking user-command',
            'claude' => 'user-command',
            'kimi'   => 'user-command',
            'menu'   => 'user-blocking'
        },
        'voice_select' => 'claude kimi',
        'pattern'      => {
            '0130' => {
                'match' => 'signing job %job:id% ready with %n:count% files',
                'say'   => 'a signing job ready with %n% files'
            },
            '0260' => {
                'match' => 'commit %c:commit% ready',
                'say'   => 'commit ready'
            },
            '0390' => {
                'match' => '%n:count% files changed in %p:path%',
                'say'   => '%n% files changed'
            },
            '0520' => {
                'match'    => 'job %j:id% finished at %t:id%',
                'say'      => 'a job finished a moment ago',
                'relative' => 1
            }
        },
        'cache' => {
            'budget_bytes' => 10_000_000,
            'pin_share'    => 0.7,
            'band'         => {
                '1' => {
                    'name'      => 'small',
                    'max_bytes' => 2000,
                    'hours'     => 2184
                },
                '2' => {
                    'name'      => 'medium',
                    'max_bytes' => 20000,
                    'hours'     => 312
                },
                '3'        => { 'name'  => 'large', 'hours' => 26 },
                'relative' => { 'hours' => 1 }
            }
        },
        'play' => {
            'max' => {
                'elf'           => 2,
                'user-command'  => 2,
                'user-blocking' => 2,
                'notification'  => 2
            }
        },
        %cfg
    };
    %data = (
        'tts' => {
            'cfg'     => $cfg,
            'test'    => $test,
            'clock'   => $clock,
            'path'    => { 'data' => $dir, 'cache' => "$dir/cache" },
            'ref'     => {},
            'play'    => { 'queue' => [] },
            'cache'   => { 'index' => {} },
            'stats'   => {},
            'counter' => { 'seq' => 0 }
        }
    );
    @LOG = @IDLE = @TIMERS = @CHILDREN = @SENT = @REPLIES = @KEYS = @BACKEND
        = ();
    $ROUTE_OK = 1;
    $SPAWN_OK = 1;
    return $dir;
}

my $who = sub {
    my ( $id, $route, %o ) = @ARG;
    return { 'id' => $id, 'route' => $route // 'cube', %o };
};
my $submit = sub {
    my ( $text, $id, %o ) = @ARG;
    return $code{'tts.request.submit'}->(
        {   'text'      => $text,
            'priority'  => $o{'priority'} // 'notification',
            'requester' => $who->( $id, $o{'route'}, %{ $o{'who'} // {} } ),
            map { exists $o{$ARG} ? ( $ARG => $o{$ARG} ) : () }
                qw| voice cache pinned sensitive |
        }
    );
};
my $rec = sub { $data{'tts'}{'ref'}{ shift() } };

##[ phase 3 config ]##########################################################

my %P3 = (
    'allow' => {
        'coding' => 'user-blocking user-command',
        'tts'    => 'user-blocking user-command'
    },
    'amos_user_via_cube' => 1,
    'event'              => {
        'sign-request' => {
            'class'    => 'signing',
            'priority' => 'user-blocking',
            'template' => 'sign-request'
        },
        'user-question' => {
            'class'     => 'user-question',
            'priority'  => 'user-blocking',
            'template'  => 'user-question',
            'producers' => 'protocol-7-menu'
        },
        'task-failed' => {
            'class'    => 'failure',
            'priority' => 'notification',
            'template' => 'task-failed',
            'deadline' => 780
        },
        'media-available' => {
            'class'    => 'media-availability',
            'priority' => 'notification',
            'template' => 'media-available',
            'deadline' => 780
        }
    },
    'class'    => { 'media-availability' => { 'low_value' => 1 } },
    'template' => {
        'sign-request' => {
            1 => 'fixed a signing request is waiting',
            2 => 'fixed@count with',
            3 => 'count count',
            4 => 'unit count file files'
        },
        'user-question' => {
            1 => 'fixed a',
            2 => 'label type question-type',
            3 => 'fixed question is waiting for you',
            4 => 'fixed@options with',
            5 => 'count options',
            6 => 'unit options option options'
        },
        'task-failed'     => { 1 => 'fixed a task failed' },
        'media-available' => {
            1 => 'count count',
            2 => 'unit count episode episodes',
            3 => 'fixed available'
        }
    },
    'vocab'         => { 'question-type' => 'choice decision confirm' },
    'vocab_numbers' => 20,
    'quiet'         => { 'hours'       => '22-7' },
    'render'        => { 'max_pending' => 400 },
    'play'          => {
        'max' => {
            'elf'           => 7,
            'user-command'  => 7,
            'user-blocking' => 7,
            'notification'  => 7
        }
    }
);
my $CUBE = $who->('cube');
my $ev   = sub {
    my ( $kind, $id, $slots, $w ) = @ARG;
    return $code{'tts.event.submit'}->(
        {   'kind'      => $kind,
            'id'        => $id,
            'slots'     => $slots // {},
            'requester' => $w     // $CUBE
        }
    );
};
my $queue_for = sub {
    my $class = shift;
    return
        grep { ( $ARG->{'class'} // '' ) eq $class }
        @{ $data{'tts'}{'play'}{'queue'} };
};
my $day   = sub { $data{'tts'}{'test'}{'minute'} = 13 * 60 };
my $night = sub { $data{'tts'}{'test'}{'minute'} = 23 * 60 };
my $cmd   = sub {
    my ( $name, $args ) = @ARG;
    local $call = { 'args' => $args, 'session_id' => undef };
    $data{'tts'}{'test'}{'session_user'} = 'cube';
    return $code{"tts.cmd.$name"}->();
};
my $state_text = sub {
    my $dir = shift;
    open my $fh, '<', "$dir/state/refs.p7" or return '';
    local $INPUT_RECORD_SEPARATOR = undef;
    my $t = <$fh>;
    close $fh;
    return $t;
};
my $render_all = sub {
    for ( 1 .. 400 ) {
        run_idle();
        last
            if not grep { $ARG->{'state'} =~ m{queued|rendering} }
            values %{ $data{'tts'}{'ref'} };
        $code{'tts.render.kick'}->();
    }
};

##[ dedupe : one request per sign job and per question ]######################

{
    fresh(%P3);
    $night->();    ## held : nothing starts playing during the checks ##
    my $r = $ev->( 'sign-request', 'sign-4711', { 'count' => 3 } );
    ok( $r->{'ok'} && $r->{'state'} eq 'held', 'sign request held at night' );
    my $r2 = $ev->( 'sign-request', 'sign-4711', { 'count' => 3 } );
    ok( $r2->{'ok'} && $r2->{'state'} eq 'duplicate',
        'repeated sign polling is a duplicate'
    );
    ok( scalar( $queue_for->('signing') ) == 1,
        'exactly one user-blocking sign entry'
    );
    my $q = $ev->(
        'user-question', 'q-77',
        { 'type' => 'decision', 'options' => 2 },
        $who->('protocol-7-menu')
    );
    ok( $q->{'ok'}, 'question from protocol-7-menu accepted' );
    ok( !$ev->( 'user-question', 'q-78', {}, $who->('random-zenka') )->{'ok'},
        'unknown producer refused'
    );
    ok( !$ev->( 'sign-request', 'sign-1', {}, $who->('random-zenka') )
            ->{'ok'},
        'sign kind refused for a generic zenka'
    );
    my $res = $code{'tts.event.resolve'}
        ->( 'user-question', 'q-77', $who->('protocol-7-menu') );
    ok( $res->{'ok'} && $res->{'state'} eq 'cancelled',
        'answered question cancels its queued speech'
    );
    ok( scalar( $queue_for->('user-question') ) == 0,
        'no question entry left' );
    my $again = $ev->(
        'user-question', 'q-77',
        { 'type' => 'decision' },
        $who->('protocol-7-menu')
    );
    ok( $again->{'ok'} && $again->{'state'} eq 'resolved',
        'already answered question never speaks again'
    );
    ok( scalar( $queue_for->('user-question') ) == 0,
        'still no question entry' );
    my $c = $cmd->( 'speak-event', 'kind=sign-request id=x hello world' );
    ok( $c->{'mode'} eq 'false', 'free text in speak-event refused' );
    $c = $cmd->( 'speak-event', 'kind=sign-request id=sign-9 count=2' );
    ok( $c->{'mode'} eq 'true' && $c->{'data'} eq 'held',
        'speak-event replies at once [ held ]'
    );
    $c = $cmd->( 'speak-event',
        'kind=sign-request id=sign-9 state=resolved' );
    ok( $c->{'mode'} eq 'true' && $c->{'data'} eq 'cancelled',
        'sign resolution through the command' );
}

##[ no path, diff, key or raw id reaches speech ]#############################

{
    my $dir = fresh(%P3);
    $night->();
    my $raw = 'J7X9K2QZ55';
    ok( !$ev->( 'sign-request', $raw, { 'path' => 'src/x.y' } )->{'ok'},
        'a path slot is refused [ unknown slot ]' );
    ok( !$ev->( 'sign-request', 'src/x.y' )->{'ok'},
        'a path as event id is refused' );
    ok( !$ev->( 'sign-request', $raw, { 'diff' => 'abc' } )->{'ok'},
        'a diff slot is refused' );
    my $r = $ev->( 'sign-request', $raw, { 'count' => 'sk-abcdefghijkl' } );
    ok( $r->{'ok'}, 'a bad count value only drops the slot' );
    $r = $ev->( 'user-question', 'q-1', { 'type' => 'secret-type' } );
    ok( $r->{'ok'}, 'an unknown label value only drops the slot' );
    $render_all->();
    my $all = join "\n", @KEYS, @BACKEND, @LOG, $state_text->($dir);
    ok( index( $all, $raw ) < 0,
        'raw event id in no key, backend, log, state' );
    ok( index( $all, 'sk-abcdefghijkl' ) < 0, 'rejected slot value nowhere' );
    ok( index( $all, 'secret-type' ) < 0,     'unknown label value nowhere' );
    ok( index( $all, 'src/x.y' ) < 0,         'path nowhere' );
    ok( ( grep { $ARG eq 'a signing request is waiting' } @BACKEND ) == 1,
        'fixed sign phrase rendered once' );
}

##[ spoken patterns ]#########################################################

{
    fresh(%P3);
    my $s = sub { $code{'tts.text.sanitize'}->(shift)->{'text'} // '' };
    ok( $s->('signing job a1b2c3d4e5 ready with 3 files') eq
            'a signing job ready with three files',
        'pattern : a signing job, three files'
    );
    ok( $s->('commit 9f8e7d6c5b4a ready') eq 'commit ready',
        'pattern : commit ready' );
    ok( $s->('job ab12cd34 finished at XY12ZW34') eq
            'a job finished a moment ago',
        'pattern : a moment ago'
    );
    my $a = $submit->( 'commit 9f8e7d6c5b4a ready', 'coding' );
    my $b = $submit->( 'commit 1a2b3c4d5e6f ready', 'coding' );
    ok( $a->{'reference'} eq $b->{'reference'},
        'distinct raw commits share one reference'
    );
    my $rel
        = $code{'tts.text.sanitize'}->('job ab12cd34 finished at XY12ZW34');
    ok( $rel->{'relative'}, 'relative-time entry flagged [ short band ]' );
}

##[ segments, vocabulary, composer ]##########################################

{
    my $dir = fresh(%P3);
    $day->();
    ## long enough segments for a real cross-fade at every join ##
    $data{'tts'}{'cfg'}{'backend'}{'stub'}{'repeat'} = 200;
    my $n = $code{'tts.prerender.vocab'}->();
    ok( $n > 20, "vocabulary and fixed segments seeded [ $n ]" );
    my @pinned = grep { $ARG->{'pinned'} } values %{ $data{'tts'}{'ref'} };
    ok( @pinned >= $n, 'seeded segments are pinned' );
    $render_all->();
    @BACKEND = ();
    my $r = $ev->( 'sign-request', 'sign-1', { 'count' => 3 } );
    ok( $r->{'ok'}, 'covered sign event accepted' );
    ok( !@BACKEND,  'a fully covered message runs no inference' );
    my $parent = $rec->( $r->{'ref'} );
    ok( $parent && $parent->{'state'} eq 'ready' && $parent->{'composed'},
        'parent composed from cached segments' );
    my $profile = $code{'tts.voice.resolve'}->( undef, FALSE );
    my $key     = $real_key->(
        $code{'tts.text.sanitize'}
            ->('a signing request is waiting with three files')->{'text'},
        $profile
    );
    ok( $r->{'ref'} eq "tts.$key", 'parent ref equals the one-pass ref' );
    my $one = $submit->( 'a signing request is waiting with three files',
        'coding' );
    ok( $one->{'reference'} eq $r->{'ref'} && $one->{'state'} eq 'ready',
        'one-pass request reuses the composed parent' );
    my $file = $code{'tts.cache.path'}->( $r->{'ref'} );
    ok( defined $file && -s $file, 'parent has its own cache file' );
    my $mode = ( CORE::stat($file) )[2] & 07777;
    ok( $mode == 0600, sprintf( 'parent file mode 0600 [ %o ]', $mode ) );
    my $sum = 0;

    foreach
        my $t ( 'a signing request is waiting', 'with', 'three', 'files' ) {
        my $sr = $submit->( $t, 'coding' );
        $sum += -s $code{'tts.cache.path'}->( $sr->{'reference'} );
    }
    my $fade = int( 22050 * 8 / 1000 ) * 2;
    ok( -s $file == $sum - 3 * $fade,
        'join keeps every sample but the cross-faded overlap' );
    ## partly covered : only the missing slot renders ##
    @BACKEND = ();
    my $p = $ev->( 'sign-request', 'sign-2', { 'count' => 42 } );
    ok( $p->{'ok'} && $rec->( $p->{'ref'} )->{'state'} eq 'composing',
        'partly covered parent waits as composing' );
    $render_all->();
    ok( "@BACKEND" eq 'forty two', 'only the uncovered slot rendered' );
    ok( $rec->( $p->{'ref'} )->{'state'} eq 'ready', 'then composed' );
    ## a repeated message from another event shares the parent ##
    my $p2 = $ev->( 'sign-request', 'sign-3', { 'count' => 42 } );
    ok( $p2->{'ref'} eq $p->{'ref'}, 'distinct events share one parent' );
    ## mixed profiles refused ##
    @BACKEND = ();
    my $seg = $submit->( 'fifty', 'coding' );
    $render_all->();
    $rec->( $seg->{'reference'} )->{'render_profile'}
        = { %{$profile}, 'id' => 'other-voice' };
    @BACKEND = ();
    my $m = $ev->( 'sign-request', 'sign-4', { 'count' => 50 } );
    ok( $rec->( $m->{'ref'} )->{'state'} eq 'queued',
        'mixed voice segments refused : one-pass render'
    );
    $render_all->();
    ok( "@BACKEND" eq 'a signing request is waiting with fifty files',
        'fallback renders the whole sanitized text once'
    );
}

##[ a waiting request is said again until it is answered ]####################

{
    fresh(%P3);
    $day->();
    $data{'tts'}{'cfg'}{'event'}{'sign-request'}{'remind'} = 2;
    $code{'tts.prerender.vocab'}->();
    $render_all->();
    my $due = sub {
        grep { $ARG->{'handler'} eq 'tts.handler.remind' } @TIMERS;
    };
    my $fire = sub {
        my ($timer) = $due->();
        @TIMERS = grep { $ARG->{'handler'} ne 'tts.handler.remind' } @TIMERS;
        $code{'tts.handler.remind'}->( t::Event->new( $timer->{'data'} ) );
        $render_all->();
        $code{'tts.play.pump'}->();
    };
    my $speaks = sub { defined $data{'tts'}{'play'}{'active'} };

    $ev->( 'sign-request', 'sign-a', { 'count' => 2 } );
    $render_all->();
    $code{'tts.play.pump'}->();
    ok( $speaks->() && !$due->(), 'no reminder before it was spoken' );
    player_end();
    ok( $due->() == 1, 'spoken and not answered : a reminder waits' );
    $fire->();
    ok( $speaks->(), '.. and says it again' );
    player_end();
    $fire->();
    player_end();
    ok( !$due->(), '.. as often as configured, no more' );

    $ev->( 'sign-request', 'sign-b', { 'count' => 2 } );
    $render_all->();
    $code{'tts.play.pump'}->();
    player_end();
    ok( $due->() == 1, 'the next request has its own' );
    $code{'tts.event.resolve'}->( 'sign-request', 'sign-b', $CUBE );
    $fire->();
    ok( !$speaks->(), 'an answered request is not said again' );

    delete $data{'tts'}{'cfg'}{'event'}{'sign-request'}{'remind'};
    $ev->( 'sign-request', 'sign-c', { 'count' => 2 } );
    $render_all->();
    $code{'tts.play.pump'}->();
    player_end();
    ok( !$due->(), 'without the setting there is no reminder' );
}

##[ quiet hours, dnd, overrides, mute ]#######################################

{
    fresh(%P3);
    $night->();
    $code{'tts.prerender.vocab'}->();
    $render_all->();
    $ev->( 'sign-request', 'sign-1', { 'count' => 1 } );
    $code{'tts.play.pump'}->();
    ok( !defined $data{'tts'}{'play'}{'active'}, 'signing held at night' );
    ok( ( grep { $ARG->{'handler'} eq 'tts.handler.quiet_wake' } @TIMERS ),
        'quiet wake timer through base.interval.next' );
    ok( $cmd->( 'speech-override', 'media-availability on' )->{'mode'} eq
            'false',
        'low-value class has no override'
    );
    $cmd->( 'speech-override', 'user-question on' );
    $code{'tts.play.pump'}->();
    ok( !defined $data{'tts'}{'play'}{'active'},
        'another class override does not free signing'
    );
    $cmd->( 'speech-override', 'signing on' );
    ok( defined $data{'tts'}{'play'}{'active'},
        'signing speaks at night once its own override is on' );
    player_end();
    $ev->( 'media-available', 'm-1', { 'count' => 2 } );
    $code{'tts.play.pump'}->();
    ok( !defined $data{'tts'}{'play'}{'active'},
        'low-value class stays held with work overrides on' );
    $NOW += 800 * 4200;
    $code{'tts.play.pump'}->();
    ok( !$queue_for->('media-availability'),
        'held notification expires at its deadline'
    );
    ## mute wins ##
    $code{'tts.mute.set'}->(TRUE);
    $ev->( 'sign-request', 'sign-2', { 'count' => 2 } );
    $code{'tts.play.pump'}->();
    ok( !defined $data{'tts'}{'play'}{'active'}, 'global mute wins' );
    $code{'tts.mute.set'}->(FALSE);
    ok( defined $data{'tts'}{'play'}{'active'}, 'unmute plays held signing' );
    player_end();
    ## timed dnd by day ##
    $day->();
    $cmd->( 'speech-override', 'signing off' );
    $cmd->( 'dnd',             'on 1' );
    $ev->( 'sign-request', 'sign-3', { 'count' => 3 } );
    ok( !defined $data{'tts'}{'play'}{'active'}, 'dnd holds signing by day' );
    $NOW += 61 * 4200;
    $code{'tts.handler.quiet_wake'}->();
    ok( defined $data{'tts'}{'play'}{'active'},
        'timed dnd ends, held plays' );
    player_end();
    ## resolved user-blocking held entry never plays ##
    $night->();
    $ev->( 'sign-request', 'sign-5', { 'count' => 5 } );
    $code{'tts.event.resolve'}->( 'sign-request', 'sign-5', $CUBE );
    $day->();
    $code{'tts.play.pump'}->();
    ok( !defined $data{'tts'}{'play'}{'active'},
        'resolved held request never speaks'
    );
    ## a held entry does not preempt current playback ##
    $submit->( 'hello there', 'coding', 'priority' => 'user-command' );
    $render_all->();
    my $hr
        = $submit->( 'hello there', 'coding', 'priority' => 'user-command' );
    $code{'tts.play.submit'}
        ->( { 'ref' => $hr->{'reference'}, 'priority' => 'user-command' } );
    ok( defined $data{'tts'}{'play'}{'active'}, 'AMOS user command plays' );
    $night->();
    $ev->( 'sign-request', 'sign-6', { 'count' => 6 } );
    ok( ( $data{'tts'}{'play'}{'active'}{'priority'} // '' ) eq
            'user-command',
        'held user-blocking does not preempt'
    );
}

##[ restart restore ]#########################################################

{
    my $dir = fresh(%P3);
    $night->();
    $ev->( 'sign-request', 'sign-1', { 'count' => 2 } );
    $ev->( 'user-question', 'q-1', {}, $who->('protocol-7-menu') );
    $code{'tts.event.resolve'}
        ->( 'user-question', 'q-1', $who->('protocol-7-menu') );
    $cmd->( 'speech-override', 'failure on' );
    $cmd->( 'dnd',             'on' );
    my $text = $state_text->($dir);
    ok( $text =~ m{event\.[A-Z2-7]+\.slot\.count = 2},
        'event slots persisted [ validated only ]'
    );
    ok( index( $text, 'sign-1' ) < 0, 'raw event id not persisted' );
    my $cfg = $data{'tts'}{'cfg'};
    $data{'tts'}{'events'} = {};
    $data{'tts'}{'play'}{'queue'} = [];
    delete $data{'tts'}{'override'};
    $data{'tts'}{'dnd'}{'until'} = 0;
    $code{'tts.state.load'}->();
    $code{'tts.event.restore'}->();
    ok( scalar( $queue_for->('signing') ) == 1,
        'held sign request restored' );
    ok( !$queue_for->('user-question'), 'resolved question stays quiet' );
    ok( $data{'tts'}{'override'}{'failure'}, 'override restored' );
    ok( $data{'tts'}{'dnd'}{'until'} == -1,  'dnd restored' );
    ok( $ev->( 'user-question', 'q-1', {}, $who->('protocol-7-menu') )
            ->{'state'} eq 'resolved',
        'resolved memory survives restart'
    );
}

##[ spoken events settle, a real restart composes from the loaded cache ]#####

{
    my $dir = fresh(%P3);
    $day->();
    $code{'tts.prerender.vocab'}->();
    $render_all->();
    my $s1 = $ev->( 'sign-request', 'sign-1', { 'count' => 2 } );
    ok( defined $data{'tts'}{'play'}{'active'}, 'day : sign request plays' );
    player_end();
    my $k1 = $code{'tts.event.key'}->( 'sign-request', 'sign-1' );
    ok( $data{'tts'}{'events'}{$k1}{'state'} eq 'spoken',
        'event settles as spoken after playback'
    );
    $night->();
    $ev->( 'sign-request', 'sign-2', { 'count' => 3 } );
    $ev->( 'task-failed',  't-1',    {} );
    my $k3 = $code{'tts.event.key'}->( 'task-failed', 't-1' );
    ## rebuild %data from the files alone ##
    my $cfg = $data{'tts'}{'cfg'};
    %data = (
        'tts' => {
            'cfg'     => $cfg,
            'test'    => $data{'tts'}{'test'},
            'clock'   => $data{'tts'}{'clock'},
            'path'    => { 'data' => $dir, 'cache' => "$dir/cache" },
            'ref'     => {},
            'play'    => { 'queue' => [] },
            'cache'   => { 'index' => {} },
            'stats'   => {},
            'counter' => { 'seq' => 0 }
        }
    );
    @BACKEND = ();
    $code{'tts.cache.load'}->();
    $code{'tts.state.load'}->();
    $code{'tts.event.restore'}->();
    ok( !exists $data{'tts'}{'events'}{'restore'}, 'no stray restore key' );
    ok( scalar( $queue_for->('signing') ) == 1,
        'restart : only the held sign request is queued again' );
    ok( $data{'tts'}{'events'}{$k1}{'state'} eq 'spoken',
        'restart : the spoken one stays silent'
    );
    ok( $data{'tts'}{'events'}{$k3}{'state'} eq 'dropped',
        'restart : an old notification is dropped, not replayed'
    );
    my ($q) = $queue_for->('signing');
    ok( $rec->( $q->{'ref'} )->{'state'} eq 'ready' && !@BACKEND,
        'restart : composed from loaded cache segments, no inference'
    );
    $day->();
    $code{'tts.play.pump'}->();
    ok( defined $data{'tts'}{'play'}{'active'},
        'restart : held one plays by day'
    );
    ok( $ev->( 'sign-request', 'sign-1', { 'count' => 2 } )->{'state'} eq
            'duplicate',
        'restart : a spoken event is still a duplicate'
    );
}

##[ notify do-not-disturb is shared ]#########################################

{
    my $dir = fresh(%P3);
    $day->();
    my $f = "$dir/notify-dnd";
    $data{'tts'}{'cfg'}{'quiet'}{'notify_dnd_file'} = $f;
    my $write = sub {
        my ( $on, $until, $mtime ) = @ARG;
        open my $fh, '>', $f or die;
        print {$fh} "# notify zenka : do-not-disturb "
            . "state\ndnd.on = $on\ndnd.until = $until\n";
        close $fh;
        utime $mtime, $mtime, $f;
    };
    $data{'tts'}{'test'}{'wall'} = 1_800_000_000;
    $write->( 'yes', 0, 1000 );
    ok( $code{'tts.quiet.active'}->() eq 'dnd',
        'notify dnd on : speech held'
    );
    $write->( 'yes', 1_800_000_060, 1001 );
    ok( $code{'tts.quiet.active'}->() eq 'dnd', 'notify timed dnd : held' );
    $data{'tts'}{'test'}{'wall'} = 1_800_000_061;
    ok( $code{'tts.quiet.active'}->() eq '',
        'notify timed dnd expired : open'
    );
    $write->( 'no', 0, 1002 );
    ok( $code{'tts.quiet.active'}->() eq '', 'notify dnd off : open' );
    delete $data{'tts'}{'test'}{'wall'};
}

##[ the shipped zenka.v7 templates and patterns ]#############################

{
    my %cfg;
    open my $fh, '<', "$root_path/cfg/zenki/tts/zenka.v7" or die;
    my $buf = '';
    while ( my $line = <$fh> ) {
        chomp $line;
        last if $line =~ m{\A#,,};
        if ( $line =~ s{\\\s*\z}{} ) { $buf .= $line . ' '; next }
        $line = $buf . $line;
        $buf  = '';
        next if $line !~ m{\A\s*tts\.cfg\.(\S+)\s*=\s*(.*?)\s*\z};
        my ( $path, $value ) = ( $1, $2 );
        my @k = split m{\.}, $path;
        my $h = \%cfg;
        $h = $h->{ shift @k } //= {} while @k > 1;
        $h->{ $k[0] } = $value;
    }
    close $fh;
    fresh(
        'event'         => $cfg{'event'},
        'class'         => $cfg{'class'},
        'template'      => $cfg{'template'},
        'vocab'         => $cfg{'vocab'},
        'vocab_numbers' => $cfg{'vocab_numbers'},
        'pattern'       => $cfg{'pattern'},
        'allow'         => $cfg{'allow'},
        'render'        => { 'max_pending' => 400 }
    );
    $day->();
    my %slots = (
        'sign-request' => [
            { 'count' => 3 },
            'a signing request is waiting with three files'
        ],
        'user-question' => [
            { 'type' => 'decision', 'options' => 1 },
            'a decision question is waiting for you with one option'
        ],
        'task-failed' =>
            [ { 'zenka' => 'coding' }, 'a task failed in coding' ],
        'media-available' => [ { 'count' => 2 }, 'two episodes available' ]
    );
    foreach my $kind ( sort keys %{ $cfg{'event'} } ) {
        my $t   = $cfg{'event'}{$kind}{'template'};
        my $seg = $code{'tts.template.segments'}->( $t, $slots{$kind}[0] );
        my $txt = join ' ',
            map { $ARG->{'text'} } @{ $seg->{'segments'} // [] };
        ok( $seg->{'ok'} && $txt eq $slots{$kind}[1],
            "shipped template $kind : $txt"
        );
        ok( $code{'tts.text.sanitize'}->($txt)->{'text'} eq $txt,
            "shipped template $kind survives the sanitizer unchanged"
        );
    }
    my %fixture = (
        '0130' => [
            'signing job a1b2c3d4e5 ready with 4 files',
            'a signing job ready with four files'
        ],
        '0140' => [
            'signing request ab12cd34 for 2 files',
            'a signing request for two files'
        ],
        '0150' =>
            [ 'signing job ab12cd34 approved', 'a signing job was approved' ],
        '0260' => [ 'commit 9f8e7d6c5b4a ready',  'commit ready' ],
        '0270' => [ 'commit 9f8e7d6c5b4a pushed', 'commit pushed' ],
        '0390' => [ '3 files changed in src/a/b', 'three files changed' ],
        '0400' => [
            'question q12ab34 is waiting', 'a question is waiting for you'
        ],
        '0520' => [
            'job ab12cd34 finished at XY12ZW34',
            'a job finished a moment ago'
        ],
        '0530' => [ 'task t12ab34 failed', 'a task failed' ],
        '0540' =>
            [ '5 new episodes available', 'five new episodes available' ],
        '0650' =>
            [ 'checksum ' . ( 'A' x 52 ) . ' verified', 'checksum verified' ]
    );
    foreach my $o ( sort keys %{ $cfg{'pattern'} } ) {
        my $fx = $fixture{$o};
        ok( defined $fx, "fixture for shipped pattern $o" ) or next;
        my $r = $code{'tts.text.sanitize'}->( $fx->[0] );
        ok( ( $r->{'text'} // '' ) eq $fx->[1] && $r->{'pattern'} eq $o,
            "shipped pattern $o : $fx->[1]" );
    }
    my $n = $code{'tts.prerender.vocab'}->();
    ok( $n >= 100, "shipped vocabulary seeds in batches [ $n first call ]" );
}

say "\n$pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,,,.,,,.,.,.,...,,..,...,,,.,,..,.,.,...,..,,...,..,,,..,,..,,..,.,.,,,,,
#FLZ5QHRT2AXZK2B4OVYDAC753QCSPQEOHUY6Y4SGMZP6HHQOOOQMIJ4BH7VSSQHI6NS7E6QMWUSDS
#\\\|XT6ABDYD2VJ4H7JNSP3GIETZBAKKF6EU7YQNS5NOVJBT5YNJH7K \ / AMOS7 \ YOURUM ::
#\[7]C44CXM5T6GQRW3CVGJ35CIANWG46TI5QRVEY74CBJOOZ6QGCYUDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
