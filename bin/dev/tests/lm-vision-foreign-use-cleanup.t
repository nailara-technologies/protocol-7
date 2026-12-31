#!/usr/bin/env perl

## foreign inference use holds coding's lease without starving later     ##
## waiters and generated lm-vision scaled copies leave on every terminal ##
## job path                                                              ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;
use HTTP::Request;
use LWP::UserAgent;
use MIME::Base64 qw| encode_base64 |;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our %data;
our %code;
our $call;

sub load_module {
    my $name = shift;
    my $path = catfile( $root, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    my $cref = eval "sub {\n" . p7_syntax__translate($src) . "\n}";
    die "$name : $EVAL_ERROR" if $EVAL_ERROR or ref $cref ne qw| CODE |;
    $code{$name} = $cref;
}

package FakeTimer {
    sub new       { my ( $c, %a ) = @_; bless { %a, 'active' => 1 }, $c }
    sub is_active { $_[0]->{'active'} }
    sub cancel    { $_[0]->{'active'} = 0 }
}

package FakeWatcher {
    sub new       { my ( $c, %a ) = @_; bless {%a}, $c }
    sub w         { $_[0] }
    sub data      { $_[0]->{'data'} }
    sub is_active { $_[0]->{'active'} // 1 }
    sub cancel    { $_[0]->{'active'} = 0 }
}

package FakeResponse {
    sub new         { my ( $c, $ok ) = @_; bless { 'ok' => $ok }, $c }
    sub is_success  { $_[0]->{'ok'} }
    sub status_line { $_[0]->{'ok'} ? '200 ok' : '500 closed' }
    sub content     {'{}'}
}

package main;

my $tmp      = tempdir( CLEANUP => 1 );
my $now      = 4_200_000;
my $now_unix = 1_000_000;
my $next_id  = 0;
my ( @sent, @logs, @replies, @intervals );
my $http_success = 1;

$code{'base.log'}  = sub { push @logs, join ' ', @ARG; TRUE };
$code{'base.logs'} = sub {
    my ( $level, $format, @args ) = @ARG;
    push @logs, sprintf $format, @args;
    TRUE;
};
$code{'base.ntime'}               = sub {$now};
$code{'base.time'}                = sub {$now_unix};
$code{'base.ntime.delta_seconds'} = sub { ( $now - $_[0] ) / 4200 };
$code{'base.interval.next'}       = sub {
    push @intervals, $_[0];
    780;
};
$code{'protocol-7.route-send'} = sub { push @sent, $_[0]; TRUE };
$code{'protocol-7.command.send.local'}
    = sub { push @sent, $_[0]; TRUE };
$code{'base.callback.cmd_reply'}    = sub { push @replies, [@ARG]; TRUE };
$code{'base.gen_id'}                = sub { ++$next_id };
$code{'base.waitpid'}               = sub {TRUE};
$code{'base.wrap_text'}             = sub { $_[2] // '' };
$code{'event.add_timer'}            = sub { FakeTimer->new( %{ $_[0] } ) };
$code{'coding.helper.task_backend'} = sub {'cpu'};
$code{'lm-vision.wait_state'}       = sub {TRUE};
$code{'lm-vision.poll.schedule'}    = sub {TRUE};
$code{'lm-vision.pending.check'}    = sub {TRUE};
$code{'lm-vision.handler.coding_online_reply'} = sub {TRUE};

load_module($ARG) for qw| coding.cmd.inference-use coding.gpu_lease.has_work
    coding.mode.loaded_model_wanted
    lm-vision.scaled_cleanup lm-vision.pending.check
    lm-vision.handler.http_analyze lm-vision.handler.check_completion
    lm-vision.init_code |;

sub scaled_file {
    my $name = shift;
    my $path = catfile( $tmp, "lm-vision-$name.png" );
    open my $fh, '>', $path or die "$path : $OS_ERROR";
    print {$fh} 'scaled';
    close $fh;
    return $path;
}

## fresh foreign use and an in-flight request beyond the ordinary grace ##
$data{'coding'}{'cfg'}{'gpu_lease'}{'foreign_use_minutes'} = 5;
$data{'coding'}{'task'}{'queue'} = {};
{
    local $call = { 'args' => 'lm-vision start request-1' };
    is( $code{'coding.cmd.inference-use'}->()->{'mode'},
        'true', 'inference-use start accepted' );
}
ok( $code{'coding.gpu_lease.has_work'}->(), 'foreign start is gpu work' );
$now += 301 * 4200;
ok( $code{'coding.gpu_lease.has_work'}->(),
    'an in-flight request holds beyond five minutes'
);
{
    local $call = { 'args' => 'lm-vision done request-1' };
    $code{'coding.cmd.inference-use'}->();
}
ok( $code{'coding.gpu_lease.has_work'}->(),
    'completion starts the use grace'
);
$now += 299 * 4200;
ok( $code{'coding.gpu_lease.has_work'}->(), 'the use grace is still fresh' );
$now += 2 * 4200;
ok( !$code{'coding.gpu_lease.has_work'}->(),
    'expired foreign use releases work for a waiter'
);

## a lost done reply cannot hold the lease forever ##
{
    local $call = { 'args' => 'lm-vision start request-2' };
    $code{'coding.cmd.inference-use'}->();
}
$now += 781 * 4200;
ok( !$code{'coding.gpu_lease.has_work'}->(),
    'the in-flight deadline expires a lost request'
);
is( $intervals[-1]->{'type'},
    'coding-gpu-lease-foreign-use',
    'the deadline comes from base.interval.next'
);
{
    local $call = { 'args' => 'lm-vision' };
    $code{'coding.cmd.inference-use'}->();
}
ok( $code{'coding.gpu_lease.has_work'}->(), 'a plain use heartbeat is work' );
$now += 301 * 4200;
ok( !$code{'coding.gpu_lease.has_work'}->(),
    'a plain use heartbeat expires' );

## the same use holds a model switch back [ queue grouping ] ##
{
    local $data{'coding'}{'inference_servers'}
        = { 'gpu' => { 'model' => 'VISION' } };
    my $wanted = $code{'coding.mode.loaded_model_wanted'};
    is( $wanted->('gpu'), 0, 'no use : a model switch may go' );
    local $call = { 'args' => 'lm-vision start request-3' };
    $code{'coding.cmd.inference-use'}->();
    $now += 200 * 4200;
    is( $wanted->('gpu'), 1, 'a running request holds the loaded model' );
    is( $wanted->('cpu'), 0, 'the other backend is free' );
    $call = { 'args' => 'lm-vision done request-3' };
    $code{'coding.cmd.inference-use'}->();
    $now += 80 * 4200;
    is( $wanted->('gpu'), 1, 'and a short time after it' );
    $now += 10 * 4200;
    is( $wanted->('gpu'), 0, 'then a switch may go' );
    $now += 301 * 4200;
}

## guarded scaled cleanup and queued-request failure ##
my $guarded = scaled_file('000000000000001');
$data{'lm-vision'}{'scaled_dir'} = $tmp;
ok( $code{'lm-vision.scaled_cleanup'}->($guarded) && !-e $guarded,
    'a generated scaled copy is removed' );
my $outside = catfile( $tmp, 'original.png' );
open my $outside_fh, '>', $outside or die "$outside : $OS_ERROR";
print {$outside_fh} 'original';
close $outside_fh;
ok( !$code{'lm-vision.scaled_cleanup'}->($outside) && -e $outside,
    'an original image is left alone' );

my $expired_path = scaled_file('000000000000002');
$data{'lm-vision'}{'pending_requests'} = [
    {   'image_path' => $expired_path,
        'reply_id'   => 'expired',
        'queued_at'  => $now_unix - 300,
    }
];
$data{'lm-vision'}{'cached_coding_status'} = {};
$data{'lm-vision'}{'lease_holder'}         = '';
$data{'lm-vision'}{'no_vision_model'}      = FALSE;
is( $code{'lm-vision.pending.check'}->(),
    0, 'the expired queue request ends' );
ok( !-e $expired_path, 'queued expiry removes its scaled copy' );

## http success and error both send done and remove the scaled copy ##
$data{'lm-vision'}{'jobs'}                 = {};
$data{'lm-vision'}{'inference_use'}        = {};
$data{'lm-vision'}{'cached_coding_status'} = {
    'gpu' => { 'url' => 'http://127.0.0.1:8000', 'model_id' => 'vision' } };
$code{'chk-sum.bmw.filesum'} = sub {'sum'};
$code{'chk-sum.elf'}         = sub {'elf'};
$code{'chk-sum.amos'}        = sub {'amos7777777777777'};
$code{'format.json.encode'}  = sub {'{}'};
$code{'format.json.decode'}  = sub {
    {   'choices' => [
            {   'message'       => { 'content' => 'answer' },
                'finish_reason' => 'stop'
            }
        ]
    };
};

for my $success ( TRUE, FALSE ) {
    $http_success = $success;
    my $path = scaled_file( sprintf '%015d', $success ? 3 : 4 );
    @sent = ();
    my $result;
    {
        no warnings 'redefine';
        local *LWP::UserAgent::new = sub { bless {}, 'LWP::UserAgent' };
        local *LWP::UserAgent::request
            = sub { FakeResponse->new($http_success) };
        $result = $code{'lm-vision.handler.http_analyze'}
            ->( { 'image_path' => $path, 'prompt' => 'describe' } );
    }
    is( $result->{'mode'},
        $success ? 'true'                   : 'false',
        $success ? 'http analysis succeeds' : 'http error returned'
    );
    ok( !-e $path,
        $success
        ? 'http success removes the copy'
        : 'http error removes the copy'
    );
    my @use = grep { $ARG->{'command'} eq 'coding.inference-use' } @sent;
    is( scalar @use, 2, 'http terminal path sends start and done' );
    like(
        $use[0]->{'call_args'}{'args'},
        qr{^lm-vision start },
        'start is asynchronous foreign use'
    );
    like(
        $use[1]->{'call_args'}{'args'},
        qr{^lm-vision done },
        'done is asynchronous foreign use'
    );
    ok( !exists $use[0]->{'reply'} && !exists $use[1]->{'reply'},
        'use notifications have no blocking reply handler'
    );
}

## cli process completion also removes the copy ##
my $cli_path = scaled_file('000000000000005');
my $empty    = catfile( $tmp, 'empty' );
open my $empty_fh, '>', $empty or die "$empty : $OS_ERROR";
close $empty_fh;
open my $rdr, '<', $empty or die "$empty : $OS_ERROR";
open my $err, '<', $empty or die "$empty : $OS_ERROR";
$data{'lm-vision'}{'jobs'}{'cli-job'} = {
    'job_id'      => 'cli-job',
    'scaled_path' => $cli_path,
    'status'      => 'running',
    'rdr'         => $rdr,
    'err'         => $err,
    'output'      => '',
    'stderr'      => '',
};
$code{'lm-vision.handler.check_completion'}
    ->( FakeWatcher->new( 'data' => 'cli-job' ) );
ok( !-e $cli_path, 'cli completion removes its scaled copy' );

## init removes day-old copies and keeps fresh or unrelated files ##
my $old_path   = scaled_file('000000000000006');
my $fresh_path = scaled_file('000000000000007');
my $old        = time - 90000;
utime $old, $old, $old_path;
utime $old, $old, $outside;
$code{'base.perlmod.autoload'}      = sub {TRUE};
$code{'base.perlmod.load'}          = sub {TRUE};
$code{'base.parser.ellipse_center'} = sub { $_[0] };
$code{'file.make_path'}             = sub {TRUE};
$code{'file.slurp'}                 = sub {undef};
$data{'system'}{'conf_path'}        = catfile( $tmp, 'missing-config' );
$code{'lm-vision.init_code'}->();
ok( !-e $old_path,  'init removes a scaled copy older than a day' );
ok( -e $fresh_path, 'init keeps a fresh scaled copy' );
ok( -e $outside,    'init leaves unrelated old files alone' );

done_testing();

#,,,.,,.,,..,,..,,,.,,..,,.,.,...,,,,,,,.,,,,,..,,...,...,.,,,,..,...,.,,,,,,,
#B5UBDPNR2RUWL7FWL5C6R6SKVLPP2X7AL35O5L3G5FQPFAAU46KGX6PBUS7EEQE27AKGPZALZVNVU
#\\\|KBHFJKN2K6SILJMMDGZH2CVEZZNF6YZEE5MSSKX2PZXMQRHMTOV \ / AMOS7 \ YOURUM ::
#\[7]J4BOGWBSV2EMKM3BVWTHGKSLFHPIN6GN2Y77IYTIY54JBJQSUOCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
