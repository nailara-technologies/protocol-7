#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

use Cwd        qw| abs_path |;
use File::Copy qw| copy |;
use File::Path qw| make_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use IO::Select;
use POSIX       qw| waitpid |;
use Time::HiRes qw| time sleep |;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );
our %code;
our %data;
our $call;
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
    my $sub = eval "sub { ${\(join '', @segments)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

package FakeIO;
my @all;

sub new {
    my $self = bless { %{ $_[1] }, 'active' => 1 }, $_[0];
    push @all, $self;
    return $self;
}
sub w         { $_[0] }
sub data      { $_[0]{'data'} }
sub cancel    { $_[0]{'active'} = 0 }
sub is_active { $_[0]{'active'} }

sub active {
    @all = grep { $_->{'active'} } @all;
    return @all;
}

package FakeTimer;

sub new {
    return bless { %{ $_[1] }, 'active' => 1 }, $_[0];
}
sub cancel { $_[0]{'active'} = 0 }

package main;
my @sent;
$code{'event.add_io'}                  = sub { FakeIO->new(shift) };
$code{'event.add_timer'}               = sub { FakeTimer->new(shift) };
$code{'base.assert.harmony'}           = sub {TRUE};
$code{'base.log'}                      = sub {TRUE};
$code{'base.logs'}                     = sub {TRUE};
$code{'base.zenki.report_child_pid'}   = sub {TRUE};
$code{'protocol-7.command.send.local'} = sub {TRUE};
$code{'stream_child.user_env'}         = sub { {} };
$code{'protocol-7.route-send'}         = sub {
    push @sent, shift;
    return TRUE;
};

opendir my $src_dir, "$root/src" or die $OS_ERROR;
my @child_modules
    = grep {m{^(?:stream_child\.|base\.interval\.)}} readdir $src_dir;
closedir $src_dir;
load_module($ARG) foreach @child_modules;
load_module($ARG) for qw| whisper.progress whisper.failed whisper.cmd.cancel
    whisper.start_child whisper.cmd.transcribe whisper.stderr whisper.note
    whisper.gone |;

for my $type (qw| media-whisper-stop media-whisper-reap |) {
    $data{'base'}{'interval'}{'cfg'}{'type'}{$type} = {
        'start'  => $type =~ m{stop} ? 0.13 : 0.01,
        'factor' => 1,
        'cap'    => 0.13
    };
}

sub pump_until {
    my ( $until, $maximum ) = @ARG;
    my $end = time + ( $maximum // 5 );
    while ( time < $end ) {
        return TRUE if $until->();
        my @watchers = FakeIO::active();
        last if not @watchers;
        my $read = IO::Select->new;
        $read->add( $_->{'fd'} ) foreach @watchers;
        my ($ready) = IO::Select->select( $read, undef, undef, 0.1 );
        foreach my $watcher (@watchers) {
            next if not $watcher->is_active;
            my $hit = grep { $_ == $watcher->{'fd'} } @{$ready};
            $code{ $watcher->{'handler'} }->($watcher) if $hit;
        }
    }
    return $until->();
}

my $audio_dir = tempdir( 'p7-whisper-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
my $audio     = "$audio_dir/segment-00000.wav";
open my $wav, '>:raw', $audio or die "audio fixture : $OS_ERROR";
print {$wav} "fake wav\n";
close $wav;

for my $path (
    'relative/audio.wav',     "$audio_dir/other.wav",
    "$audio_dir/missing.wav", "$audio.wav"
) {
    $call = { 'args' => "job $path 0" };
    my $reply = $code{'whisper.cmd.transcribe'}->();
    ok( $reply->{'mode'} eq 'false'
            && $reply->{'data'} eq 'invalid audio path',
        "path : refused $path"
    );
}

my $fake = tempdir( 'p7-whisper-test-bin-XXXXXX', TMPDIR => 1, CLEANUP => 1 )
    . '/fake-whisper.pl';
copy( "$root/data/test-fixtures/media/fake-whisper.pl", $fake )
    or die $OS_ERROR;
chmod 0755, $fake;
$ENV{'P7_WHISPER_FIXTURE'}
    = "$root/data/test-fixtures/media/jupiter-transcript.vtt";
$data{'whisper'}{'cfg'}{'path'}   = $EXECUTABLE_NAME;
$data{'whisper'}{'cfg'}{'engine'} = 'openai';
my $old_start = $code{'stream_child.start'};
$code{'stream_child.start'} = sub {
    my $args = shift;
    splice @{ $args->{'cmd'} }, 1, 0, $fake;
    return $old_start->($args);
};

$call = { 'args' => "job-one $audio 0" };
my $started = $code{'whisper.cmd.transcribe'}->();
ok( $started->{'mode'} eq 'true' && $started->{'data'} eq 'started',
    'transcribe : valid audio starts and answers at once'
);
my $run        = $data{'whisper'}{'active'};
my $output_dir = $run->{'tmp'};
$call = { 'args' => "job-two $audio 0" };
my $busy = $code{'whisper.cmd.transcribe'}->();
ok( $busy->{'mode'} eq 'false' && $busy->{'data'} eq 'busy',
    'transcribe : a second run is refused while one is active'
);
@sent = ();
$code{'whisper.stderr'}->( 'progress = 47%',    $run->{'handle'} );
$code{'whisper.stderr'}->( 'progress = 47.9%',  $run->{'handle'} );
$code{'whisper.stderr'}->( 'progress = 48%',    $run->{'handle'} );
$code{'whisper.stderr'}->( 'Thank you.',        $run->{'handle'} );
$code{'whisper.stderr'}->( 'error: bad decode', $run->{'handle'} );
ok( $run->{'error'} eq 'error: bad decode',
    'errors : transcript lines are ignored and real error lines are kept' );
my @progress
    = grep { $ARG->{'command'} eq 'acquire.transcript-progress' } @sent;
ok( @progress == 2
        && $progress[0]{'call_args'}{'args'} eq 'job-one 47'
        && $progress[1]{'call_args'}{'args'} eq 'job-one 48',
    'progress : routed only when the whole percent changes'
);
pump_until(
    sub {
        grep { $ARG->{'command'} eq 'acquire.transcript-done' } @sent;
    }
);
my ($done) = grep { $ARG->{'command'} eq 'acquire.transcript-done' } @sent;
ok( $done->{'call_args'}{'param'}{'id'} eq 'job-one'
        && $done->{'call_args'}{'data'} =~ m{^WEBVTT}
        && $done->{'call_args'}{'data'} =~ m{My name is Wes},
    'done : the vtt travels as a multiline routed payload'
);
ok( !defined $data{'whisper'}{'active'} && !-d $output_dir,
    'done : active state and the private output directory are removed'
);
ok( waitpid( $run->{'handle'}{'pid'}, 0 ) == -1,
    'done : the whisper child is reaped'
);

$call = { 'args' => "job-cancel $audio 0" };
$code{'whisper.cmd.transcribe'}->();
my $cancel_run = $data{'whisper'}{'active'};
my $cancel_dir = $cancel_run->{'tmp'};
$call = { 'args' => 'wrong-job' };
my $wrong_cancel = $code{'whisper.cmd.cancel'}->();
$call = { 'args' => 'job-cancel' };
my $cancel = $code{'whisper.cmd.cancel'}->();
ok( $wrong_cancel->{'mode'} eq 'false' && $cancel->{'mode'} eq 'true',
    'cancel : only the active job id stops the child' );
pump_until(
    sub {
        grep { $ARG->{'command'} eq 'acquire.transcript-failed' } @sent;
    }
);
ok(        !defined $data{'whisper'}{'active'}
        && !-d $cancel_dir
        && scalar(
        grep {
                   $ARG->{'command'} eq 'acquire.transcript-failed'
                && $ARG->{'call_args'}{'args'} eq 'job-cancel '
                . 'whisper cancelled'
        } @sent
        ),
    'cancel : cleanup and failure reporting follow child exit'
);

my $venv = tempdir( 'p7-whisper-venv-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
make_path( "$venv/bin",
    "$venv/lib/python3.13/site-packages/nvidia/cudnn/lib" );
symlink $EXECUTABLE_NAME, "$venv/bin/python" or die "python link : $OS_ERROR";
my $runner = "$venv/faster-whisper.py";
open my $runner_fh, '>:encoding(UTF-8)', $runner or die $OS_ERROR;
print {$runner_fh} "# test runner\n";
close $runner_fh;
my ( $engine_args, $engine_handle, @engine_logs );
$code{'base.log'} = sub { push @engine_logs, $_[1]; TRUE };
local $code{'stream_child.start'} = sub {
    $engine_args   = shift;
    $engine_handle = { 'id' => 'engine-test' };
    return { 'ok' => TRUE, 'handle' => $engine_handle };
};
my $engine_run = {
    'audio'  => $audio,
    'tmp'    => "$venv/out",
    'engine' => 'faster'
};
local $data{'whisper'}{'cfg'}{'venv'}   = $venv;
local $data{'whisper'}{'cfg'}{'python'} = "$venv/bin/python";
local $data{'whisper'}{'cfg'}{'runner'} = $runner;
my $faster_started = $code{'whisper.start_child'}->($engine_run);
ok( $faster_started->{'ok'}
        && $engine_args->{'cmd'}[0] eq "$venv/bin/python"
        && $engine_args->{'env'}{'LD_LIBRARY_PATH'} =~ m{nvidia/cudnn/lib},
    'faster : the venv python runner receives its cuda library path'
);
$engine_run->{'engine'} = 'faster';
local $data{'whisper'}{'cfg'}{'runner'} = "$venv/missing.py";
my $fallback_started = $code{'whisper.start_child'}->($engine_run);
ok( $fallback_started->{'ok'}
        && $engine_run->{'engine'} eq 'openai'
        && @engine_logs == 1,
    'faster : a missing installation falls back once to openai-whisper'
);

say "whisper zenka : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,.,,,,,,,,,,,,.,...,.,.,...,,,.,,,,,.,.,.,.,..,,...,...,,,.,..,,.,,,..,,...,
#SL3ZBW57LLJZ4TLSHZISMUZN5J4SXJ43QAFCQKTIW54RGKCGPTGIAXFSHFY444CSPFFM5EA7QGXAM
#\\\|Y55UHECMUSWI7UMD64ZTN2S2CCJ7ZRKMHKG455I3UZ7ONL5SYFV \ / AMOS7 \ YOURUM ::
#\[7]PN5LR5T6VYJKD3Q5KZTRE4LQFTD5L3E4ZBV2ZAKYQ5XWNID4R6BA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
