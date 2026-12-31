#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use IO::Select;
use POSIX qw| WNOHANG |;

## opencv grab-select worker child [ brief 85 ] : a real forked worker on a ##
## real socketpair, the python pass replaced by a fake run module : queue   ##
## order, busy, worker death, deadline, reply contract, batch form          ##

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = abs_path(
    File::Spec->catdir(
        $RealBin, File::Spec->updir, File::Spec->updir, File::Spec->updir
    )
);
our %code;
our %data;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub translate_code {
    my $source = shift;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>(?=\s*->)|"\$code{$1}"|eg;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>|"\$code{$1}->()"|eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $source =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $source;
}

sub load_module {
    my $name = shift;
    my $path = File::Spec->catfile( $root, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $source = <$fh>;
    close $fh;
    $source =~ s{\n#[^\n]*\z}{\n} while $source =~ m{\n#[,\[\\|:][^\n]*\z};
    my @segments = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $source, -1;

    for ( my $index = 0; $index < @segments; $index += 2 ) {
        $segments[$index] = translate_code( $segments[$index] );
    }
    my $sub = eval "use utf8; use open qw| :encoding(UTF-8) "
        . "|; sub { ${\(join '', @segments)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

package Fake::Watcher {

    sub new {
        my ( $class, %a ) = @_;
        return bless { 'active' => 1, %a }, $class;
    }
    sub cancel    { shift->{'active'} = 0; return }
    sub is_active { return shift->{'active'} }
    sub w         { return shift }
    sub data      { return shift->{'data'} }
}

my ( @timers, @logs, %replies, @reply_order, @paused, @reported );
$code{'base.logs'} = sub {
    shift if $ARG[0] =~ m|^\d$|;
    my $f = shift;
    push @logs, sprintf $f, @ARG;
    return 1;
};
$code{'base.perlmod.load'} = sub {
    eval "require $ARG[0]; $ARG[0]->import; 1" or die $EVAL_ERROR;
    return 1;
};
$code{'base.fork'}        = sub { return fork };
$code{'event.add_signal'} = sub { return 1 };
$code{'event.add_io'}     = sub { return Fake::Watcher->new( %{ $ARG[0] } ) };
$code{'event.del_io'}     = sub { $ARG[0]->cancel if defined $ARG[0]; 1 };
$code{'event.add_timer'}  = sub {
    my $t = Fake::Watcher->new( %{ $ARG[0] } );
    push @timers, $t;
    return $t;
};
$code{'base.interval.next'}                = sub { return 47 };
$code{'base.zenki.pause_ondemand_timeout'} = sub { push @paused, 'pause'; 1 };
$code{'base.zenki.resume_ondemand_timeout'}
    = sub { push @paused, 'resume'; 1 };
$code{'base.zenki.report_child_pid'} = sub { push @reported, $ARG[0]; 1 };
$code{'base.callback.cmd_reply'}     = sub {
    my ( $id, $reply ) = @ARG;
    $replies{$id} = $reply;
    push @reply_order, $id;
    return 1;
};

## fake python pass : 'die' frames end the worker, 'slow' frames sleep past ##
## the test's deadline, others answer the reply contract lines              ##
$code{'opencv.grab-select.run'} = sub {
    my ( $frame, $settings ) = @ARG;
    POSIX::_exit(9) if $frame =~ m|die|;
    sleep 30        if $frame =~ m|slow|;
    ( my $name = $frame ) =~ s{^.*/}{};
    return {
        'mode' => 'size',
        'data' => "size 1920 1080\nplain 1\nlift "
            . "$settings->{'lift'}\nsharpness 12.500\n"
            . (
            defined $settings->{q|crop_path|}
            ? "crop $settings->{q|crop_path|} 1,2,3,4\n"
            : q||
            )
            . "cat 1.0,2.0,3.0,4.0 0.9100 plain\nname $name\n"
    };
};

$code{$ARG} //= sub { return TRUE }
    for qw| opencv.matte.idle.arm base.zenki.pause_ondemand_timeout
    base.zenki.resume_ondemand_timeout |;
load_module($ARG) for qw| opencv.grab-select.parse opencv.grab-select.state
    opencv.grab-select.queue_max opencv.cmd.grab-select
    opencv.cmd.grab-select-batch opencv.grab-select.batch_reply
    opencv.grab-select.pump opencv.grab-select.answer
    opencv.grab-select.worker.fork opencv.grab-select.worker.loop
    opencv.grab-select.handler.worker_io opencv.grab-select.handler.timeout
    opencv.grab-select.worker.gone opencv.grab-select.worker.reaped |;

$data{'opencv'}{'cfg'}{'grab_select'}
    = { 'queue_max' => 4, 'margin' => 0.13 };
$data{'system'}{'zenka'}{'name'} = 'opencv';
my $dir = tempdir( CLEANUP => 1 );
my %frame;
foreach my $name (qw| a b c d e f g die slow h |) {
    $frame{$name} = "$dir/$name.png";
    open my $fh, '>', $frame{$name} or die;
    close $fh;
}

my $state         = $code{'opencv.grab-select.state'}->();
my $next_reply_id = 1;

sub submit {
    my ( $args, $command ) = @ARG;
    my $id    = $next_reply_id++;
    my $reply = $code{ $command // 'opencv.cmd.grab-select' }
        ->( { 'args' => $args, 'reply_id' => $id } );
    return ( $id, $reply );
}

## drive the parent side : select on the worker pipe, call the handler, ##
## reap like the sig_chld handler                                       ##
sub drive {
    my ( $want, $limit ) = @ARG;
    my $until = time + ( $limit // 20 );
    while ( keys(%replies) < $want and time < $until ) {
        while ( ( my $pid = waitpid( -1, WNOHANG ) ) > 0 ) {
            $code{'opencv.grab-select.worker.reaped'}->( $pid, $CHILD_ERROR );
        }
        my $worker = $state->{'worker'} or last;
        my $select = IO::Select->new( $worker->{'fh'} );
        $code{'opencv.grab-select.handler.worker_io'}
            ->( $worker->{'watcher'} )
            if $select->can_read(0.2);
    }
    return keys %replies;
}

## 1. reply contract + parse errors at once ##
my ( undef, $direct ) = submit("$dir/missing.png");
ok( $direct->{'mode'} eq 'false' && $direct->{'data'} eq 'frame not found',
    'missing frame answers at once, no worker' );
ok( !defined $state->{'worker'}, 'no worker forked for a bad frame' );
( undef, $direct ) = submit("$frame{a} lift=7");
ok( $direct->{'data'} eq 'bad option : lift=7', 'bad option at once' );
my ( $first_id, $first ) = submit("$frame{a} lift=1 min=2");
ok( $first->{'mode'} eq 'deferred', 'a good frame answers deferred' );
drive(1);
my $answer = $replies{$first_id} // {};
ok( $answer->{'mode'} eq 'size', 'worker reply keeps mode size' );
( my $crop = $frame{a} ) =~ s{\.png$}{.cats.png};
ok( ( $answer->{'data'} // '' ) eq
        "size 1920 1080\nplain 1\nlift 1\nsharpness 12.500\ncrop "
        . "$crop 1,2,3,4\ncat 1.0,2.0,3.0,4.0 0.9100 plain\nname a.png\n",
    'reply lines pass through unchanged'
);
ok( scalar(@reported) == 1, 'worker pid reported to v7-zenki' );
my $worker_pid = $state->{'worker'}->{'pid'};

## 2. queue order + busy : one in flight + 3 queued = queue_max 4 ##
%replies     = ();
@reply_order = ();
my @ids;
push @ids, ( submit( $frame{$ARG} ) )[0] foreach qw| b c d e |;
my ( undef, $busy ) = submit( $frame{f} );
ok( $busy->{'mode'} eq 'false' && $busy->{'data'} =~ m|^busy : |,
    "over queue_max : $busy->{'data'}" );
drive(4);
ok( "@reply_order" eq "@ids", 'answers in queue order' );
ok( ( grep { $replies{$ARG}->{'mode'} eq 'size' } @ids ) == 4,
    'all queued frames answered' );
ok( $state->{'worker'}->{'pid'} == $worker_pid,
    'one long-lived worker for all frames'
);

## 3. batch frames queue behind live frames ##
%replies     = ();
@reply_order = ();
my $list = "$dir/list.txt";
open my $list_fh, '>', $list or die;
print {$list_fh} "# rescue kittens\n$frame{f} "
    . "lift=0\n\n$dir/nope.png\n$frame{g} crop=0\n";
close $list_fh;
my ( $batch_id, $batch_reply )
    = submit( $list, 'opencv.cmd.grab-select-batch' );
ok( $batch_reply->{'mode'} eq 'deferred', 'batch answers deferred' );
my ($live_id) = submit( $frame{h} );
drive(2);
ok( "@reply_order" eq "$live_id $batch_id",
    'a live frame overtakes queued batch frames'
);
my $batch_text = $replies{$batch_id}->{'data'} // '';
my @blocks     = split m|\n\n|, $batch_text;
ok( $replies{$batch_id}->{'mode'} eq 'size' && @blocks == 3,
    'batch : one block per frame' );
ok( $blocks[0] =~ m|\Aframe \Q$frame{f}\E\nsize 1920 1080\n.*lift 0\n|s,
    'batch block 1 : frame line then grab-select lines' );
ok( $blocks[1] eq "frame $dir/nope.png\nerror frame not found",
    'batch block 2 : parse error as error line' );
ok( $blocks[2] =~ m|^frame \Q$frame{g}\E\n| && $blocks[2] !~ m|cats\.png|,
    'batch block 3 : crop=0 reaches the worker' );

## 4. worker death : its frame answers with an error, the next restarts ##
%replies = ();
my ($die_id)  = submit( $frame{die} );
my ($next_id) = submit( $frame{b} );
drive(2);
ok( ( $replies{$die_id}->{'mode'} // '' ) eq 'false'
        && $replies{$die_id}->{'data'} =~ m|^grab-select worker : |,
    "dead worker frame : $replies{$die_id}->{'data'}"
);
ok( ( $replies{$next_id}->{'mode'} // '' ) eq 'size',
    'next frame answered by a fresh worker'
);
ok( $state->{'worker'}->{'pid'} != $worker_pid, 'worker was restarted' );

## 5. a frame past its deadline : worker stopped, error, next works ##
%replies = ();
my ($slow_id)  = submit( $frame{slow} );
my ($after_id) = submit( $frame{c} );
my $slow_pid   = $state->{'worker'}->{'pid'};
my ($timer)    = grep {
            $ARG->{'active'}
        and $ARG->{'data'}->{'id'} == $state->{'in_flight'}->{'id'}
} @timers;
ok( defined $timer, 'frame deadline armed through base.interval.next' );
$code{'opencv.grab-select.handler.timeout'}->($timer) if defined $timer;
ok( ( $replies{$slow_id}->{'data'} // '' ) =~ m|deadline|,
    'slow frame answers with a deadline error'
);
drive(2);
ok( ( $replies{$after_id}->{'mode'} // '' ) eq 'size',
    'frame after the deadline answered by a new worker'
);
ok( !kill( 0, $slow_pid ) || waitpid( $slow_pid, WNOHANG ) == $slow_pid,
    'hung worker killed' );
ok( !$state->{'in_flight'}
        && !$state->{'queue'}->@*
        && !$state->{'batch'}->@*,
    'queue empty at the end'
);
ok( $paused[-1] eq 'resume', 'on-demand idle timer resumed when idle' );

## 6. a later fork [ batch \ viewer child ] inherits watcher + timer : its ##
## handlers drop the copy, never read, kill or answer                      ##
load_module('opencv.grab-select.inherited');
%replies = ();
my ($queued_id) = submit( $frame{d} );
my $kept_pid    = $state->{'worker'}->{'pid'};
my $inherit_pid = fork;
if ( defined $inherit_pid and $inherit_pid == 0 ) {
    my $worker = $state->{'worker'};
    my $read   = $code{'opencv.grab-select.handler.worker_io'}
        ->( $worker->{'watcher'} );
    my ($copy) = grep { $ARG->{'active'} } @timers;
    $code{'opencv.grab-select.handler.timeout'}->($copy) if defined $copy;
    POSIX::_exit(
        (           !$read
                and !%replies
                and !defined $data{'opencv'}{'grab_select_queue'}{'worker'}
        ) ? 0 : 1
    );
}
waitpid( $inherit_pid, 0 );
ok( $CHILD_ERROR == 0, 'inherited copy dropped quietly in the forked child' );
ok( kill( 0, $kept_pid ), 'worker alive after the inherited copy fired' );
drive(1);
ok( ( $replies{$queued_id}->{'mode'} // '' ) eq 'size',
    'parent still gets its reply' );

## the worker exits when the parent pipe closes ##
my $last_pid = $state->{'worker'}->{'pid'};
close( $state->{'worker'}->{'fh'} );
my $gone = 0;
foreach ( 1 .. 50 ) {
    if ( waitpid( $last_pid, WNOHANG ) == $last_pid ) { $gone = 1; last }
    select( undef, undef, undef, 0.1 );
}
ok( $gone, 'worker exits on parent pipe close' );

say sprintf '%d passed, %d failed', $pass, $fail;
exit( $fail ? 1 : 0 );

#,,.,,...,,..,,..,...,...,.,,,,,.,..,,,,,,.,,,..,,...,...,...,.,,,,,,,.,,,,..,
#2GEPLMM4LOHZEP5O22JKZQ7WBU4VDJN4KLKYTT5MJ3RXHFTBJ7L32VQ33IMQFLZNTA5YFYADXFUIA
#\\\|7EBQYJGIWMWLUUNF4UGO6HPXE3HRXHHON5PK6ZXDKLXW5K2NACJ \ / AMOS7 \ YOURUM ::
#\[7]2PY333RGKY3WY33YD24BS42ESMOUQ5G33ANKNXVBFKXGAWFRUGDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
