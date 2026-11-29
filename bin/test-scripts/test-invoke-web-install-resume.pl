#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## model install error resume [ stubbed api replies and timers only ] ##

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
my ( @requests, @timers, @logs, @interval_calls );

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

load_module($ARG)
    for qw| invoke-web.install_watch.arm invoke-web.handler.install_watch
    invoke-web.handler.install_list_reply
    invoke-web.handler.install_resume_reply |;

{

    package FakeTimer;
    sub new       { bless { 'active' => 1 }, shift }
    sub cancel    { $_[0]->{'active'} = 0 }
    sub is_active { $_[0]->{'active'} }
}
{

    package FakeEvent;
    sub new  { bless { 'data' => $_[1] }, $_[0] }
    sub w    { $_[0] }
    sub data { $_[0]->{'data'} }
}

$code{'base.interval.next'} = sub {
    push @interval_calls, $_[0];
    return 3 + scalar @interval_calls;
};
$code{'event.add_timer'} = sub {
    push @timers, $_[0];
    return FakeTimer->new;
};
$code{'base.logs'} = sub {
    my $level = shift;
    push @logs, sprintf shift, @ARG;
    return TRUE;
};
$code{'invoke-web.api_async'} = sub {
    push @requests, [@ARG];
    return TRUE;
};

sub reset_state {
    %data     = ( 'invoke-web' => { 'install_watch' => {} } );
    @requests = @timers = @logs = @interval_calls = ();
}

sub error_job {
    my $id = shift // 10;
    return {
        'id'             => $id,
        'status'         => 'paused',
        'download_parts' => [
            { 'error' => undef,              'error_type' => undef },
            { 'error' => 'connection broke', 'error_type' => 'ReadError' },
        ],
    };
}

sub list_reply {
    my @jobs = @_;
    delete $data{'invoke-web'}{'install_watch'}{'timer'};
    return $code{'invoke-web.handler.install_list_reply'}
        ->( { 'ok' => TRUE, 'data' => \@jobs } );
}

reset_state();
ok( $code{'invoke-web.install_watch.arm'}->(TRUE),
    'the initial check arms a timer' );
is( scalar @timers, 1, 'one initial timer is armed' );
is( $interval_calls[0]->{'type'},
    'invoke-web-install-resume',
    'the configured interval rhythm supplies the delay' );
is( $timers[0]->{'after'}, 4, 'the timer uses the rhythm delay' );
is( $timers[0]->{'data'},
    $interval_calls[0]->{'state'},
    'the interval state travels with the timer event'
);
$code{'invoke-web.handler.install_watch'}
    ->( FakeEvent->new( $timers[0]->{'data'} ) );
is( $requests[0]->[0], 'GET', 'the watch reads the install list' );
is( $requests[0]->[1],
    '/api/v2/models/install', 'the watch uses the model install endpoint' );
ok( $data{'invoke-web'}{'install_watch'}{'pending'},
    'a second list request cannot pile up behind the first'
);

list_reply(
    error_job(10),
    {   'id'             => 11,
        'status'         => 'paused',
        'download_parts' => [ { 'error' => undef, 'error_type' => undef } ],
    },
    { 'id' => 12, 'status' => 'completed', 'download_parts' => [] },
);
my @posts = grep { $_->[0] eq 'POST' } @requests;
is( scalar @posts, 1, 'only the error pause is resumed' );
is( $posts[0]->[1],
    '/api/v2/models/install/10/resume',
    'the resume targets the error job'
);
ok( $data{'invoke-web'}{'install_watch'}{'active'},
    'a deliberate pause is still a nonterminal job to watch'
);
is( scalar @timers, 2, 'a nonterminal list rearms the watch' );
$code{'invoke-web.handler.install_resume_reply'}
    ->( { 'ok' => TRUE, 'params' => $posts[0]->[4] } );
is( $logs[-1],
    'install 10 resumed after a download error : ReadError : 1 of 7',
    'a successful resume logs the required line'
);

reset_state();
list_reply( { 'id' => 11, 'status' => 'paused', 'download_parts' => [] } );
@posts = grep { $_->[0] eq 'POST' } @requests;
is( scalar @posts, 0, 'a pause without part errors is never resumed' );

reset_state();
list_reply( { 'id' => 12, 'status' => 'completed' } );
ok( !$data{'invoke-web'}{'install_watch'}{'active'},
    'a terminal-only list marks the watch idle'
);
is( scalar @timers, 1, 'an idle list keeps one slow look armed' );
is( $interval_calls[-1]->{'type'},
    'invoke-web-install-idle', 'the idle look uses the idle rhythm' );

## active, then the installs end : the next arm is the idle look ##
reset_state();
list_reply( error_job(13) );
list_reply( { 'id' => 13, 'status' => 'completed' } );
is( $interval_calls[-1]->{'type'},
    'invoke-web-install-idle',
    'installs ending switch the watch to the idle look' );
ok( !$interval_calls[-1]->{'reset'}, 'the idle look carries no reset' );

## still open on the next look : the active rhythm, not the idle one ##
reset_state();
list_reply( { 'id' => 14, 'status' => 'downloading' } );
list_reply( { 'id' => 14, 'status' => 'downloading' } );
is( $interval_calls[-1]->{'type'},
    'invoke-web-install-resume',
    'an install still open keeps the active rhythm' );

## the last resume lies 34 s back : the next look may resume again ##
sub age_resume {
    my $job = $data{'invoke-web'}{'install_watch'}{'jobs'}{ shift() };
    $job->{'at'} -= 34 if $job;
}

## the same pause seen again right away is not resumed twice ##
reset_state();
list_reply( error_job(10) );
list_reply( error_job(10) );
@posts = grep { $_->[0] eq 'POST' } @requests;
is( scalar @posts, 1, 'a pause seen again within 34 s is not resumed twice' );

## a count kept over a reload [ no bytes recorded ] starts fresh ##
reset_state();
$data{'invoke-web'}{'install_watch'}{'jobs'}{10}
    = { 'resumes' => 7, 'notified' => TRUE };
list_reply( error_job(10) );
@posts = grep { $_->[0] eq 'POST' } @requests;
is( scalar @posts, 1,
    'a count carried over a reload does not block resumes' );

## progress since the last resume starts the count again ##
reset_state();
for my $count ( 1 .. 9 ) {
    my $job = error_job(10);
    $job->{'bytes'} = $count * 1000;
    list_reply($job);
    age_resume(10);
}
@posts = grep { $_->[0] eq 'POST' } @requests;
is( scalar @posts, 9, 'resumes that make progress are never limited' );

reset_state();
for my $count ( 1 .. 7 ) {
    list_reply( error_job(10) );
    $code{'invoke-web.handler.install_resume_reply'}
        ->( { 'ok' => TRUE, 'params' => $requests[-1]->[4] } );
    age_resume(10);
}
@posts = grep { $_->[0] eq 'POST' } @requests;
is( scalar @posts, 7, 'seven error pauses produce seven resumes' );
list_reply( error_job(10) );
@posts = grep { $_->[0] eq 'POST' } @requests;
is( scalar @posts, 7, 'seven resumes without progress are the limit' );
my @limit_logs = grep {m{left paused after 7 error resumes}} @logs;
is( scalar @limit_logs,
    1, 'the exhausted job produces one notification line' );
age_resume(10);
list_reply( error_job(10) );
@limit_logs = grep {m{left paused after 7 error resumes}} @logs;
is( scalar @limit_logs, 1, 'later checks do not repeat the notification' );

done_testing();

#,,,,,,,.,.,.,,.,,,,,,.,.,,..,...,..,,,,.,,..,..,,...,...,,..,..,,...,...,,,.,
#EIYTO2B4Z6VYUBCD6KVDPJDRK4KPE3MOW6IUI4ZKEFTTUAJVMY2ZZDJWXCW4E2RZXNU6GIBY2XUTC
#\\\|RIXOK6IEAJTKUTQN6WFF5CCXE2RKS63C44S2BMYRIILBRQD2VAR \ / AMOS7 \ YOURUM ::
#\[7]AXEWP6CCV5746FIZGMIPCP55GQDJ5RAAB75JGGTPTSBFELGDGADA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
