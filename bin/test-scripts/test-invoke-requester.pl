#!/usr/bin/env perl
use v5.32.0;
use strict;
use English;
use warnings;

## real invoke modules with stubbed http, routing and timers. no zenka ##
## started                                                             ##
use Cwd qw| abs_path |;
use File::Spec;
use File::Spec::Functions qw| catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;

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
our $get_response;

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
    my $sub = eval 'sub { ' . ( join '', @seg ) . ' }';
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

{

    package Test::Response;

    sub new {
        my ( $class, $success, $content ) = @_;
        return bless { 'success' => $success, 'content' => $content }, $class;
    }
    sub is_success      { return $_[0]->{'success'} }
    sub decoded_content { return $_[0]->{'content'} }
    sub status_line     { return qw| test failure | }

    package LWP::UserAgent;
    sub new { return bless {}, shift }
    sub get { return $main::get_response->() }

    sub request {
        return Test::Response->new( main::TRUE(), qw| submitted | );
    }

    package HTTP::Request;
    sub new     { return bless {}, shift }
    sub header  { return main::TRUE() }
    sub content { return main::TRUE() }

    package Test::Timer;
    sub new       { return bless {}, shift }
    sub is_active { return main::FALSE() }
    sub cancel    { return main::TRUE() }

    package JSON;
    our $decoded;
    sub encode_json { return qw| graph | }

    sub decode_json {
        my $body = shift;
        die qw| malformed json | if $body eq qw| not-json |;
        return $decoded;
    }
}

load_module($ARG) for qw| invoke.init_code invoke.cmd.generate
    invoke.handler.poll_jobs invoke.handler.poll_reply invoke.jobs.path
    invoke.jobs.save invoke.jobs.load invoke.result_image |;
ok( TRUE, 'real invoke modules compile' );

my @logs;
my @timers;
my @sent;
my @requests;
my $tmp = tempdir( 'invoke-requester-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
$data{'system'}{'path'}{'zenka-dirs'}{'var_P7'} = $tmp;
$data{'system'}{'zenka'}{'name'} = qw| invoke |;
mkdir catfile( $tmp, qw| invoke | )
    or die "cannot make invoke var dir : $OS_ERROR";
$code{'base.perlmod.autoload'} = sub { return TRUE };
$code{'base.logs'}             = sub { push @logs, $ARG[1]; return TRUE };
$code{'event.add_timer'}       = sub {
    push @timers, $ARG[0];
    return Test::Timer->new();
};
$code{'base.path-set-up.check-zenka-paths'} = sub { return TRUE };
$code{'base.session.user'} = sub { return $data{'test'}{'session_user'} };
$code{'base.time'}         = sub { return 1000 };
$code{'base.prng.harmonic_seed'} = sub { return 13 };
$code{'invoke.api.build_graph'}  = sub { return { 'graph' => TRUE } };
$code{'protocol-7.route-send'}   = sub {
    push @sent, $ARG[0];
    return TRUE;
};
my %queue_body = (
    'in_progress' => q|{"status":"in_progress"}|,
    'completed'   =>
        q|{"status":"completed","session":{"results":{"prepared-l2i":{"image":{"image_name":"intermediate.png"}},"prepared-save":{"image":{"image_name":"avatar.png"}}},"source_prepared_mapping":{"source-l2i":["prepared-l2i"],"source-save":["prepared-save"]},"graph":{"nodes":{"source-l2i":{"is_intermediate":true},"source-save":{"is_intermediate":false}}},"executed_history":["prepared-l2i","prepared-save"]}}|,
    'canceled' => q|{"status":"canceled"}|,
    'failed'   => q|{"status":"failed","error":"test error"}|,
    'non-json' => q|not-json|,
);
my %queue_item = (
    'in_progress' => { 'status' => qw| in_progress | },
    'completed'   => {
        'status'  => qw| completed |,
        'session' => {
            'results' => {
                'prepared-l2i' =>
                    { 'image' => { 'image_name' => 'intermediate.png' } },
                'prepared-save' =>
                    { 'image' => { 'image_name' => 'avatar.png' } },
            },
            'source_prepared_mapping' => {
                'source-l2i'  => ['prepared-l2i'],
                'source-save' => ['prepared-save'],
            },
            'graph' => {
                'nodes' => {
                    'source-l2i'  => { 'is_intermediate' => TRUE },
                    'source-save' => { 'is_intermediate' => FALSE },
                }
            },
            'executed_history' => [qw| prepared-l2i prepared-save |],
        },
    },
    'canceled' => { 'status' => qw| canceled | },
    'failed'   => { 'status' => qw| failed |, 'error' => 'test error' },
);
my $poll_state = qw| in_progress |;
$code{'clients.http.request'} = sub {
    my $request = shift;
    push @requests, $request;
    my $item = $request->{'params'}{'item_id'};
    $JSON::decoded = $queue_item{$poll_state};
    $code{ $request->{'on_done'} }->(
        {   'ok'     => TRUE,
            'status' => 200,
            'body'   => $queue_body{$poll_state},
            'params' => { 'item_id' => $item },
        }
    );
    return TRUE;
};
$get_response = sub { return Test::Response->new( TRUE, qw| version | ) };

{
    local $ENV{'HOME'} = qw| /home/zenka-user |;
    $data{'invoke'}{'cfg'}{'outputs_dir'} = qw| ~/configured/images |;
    $code{'invoke.init_code'}->();
    ok( $data{'invoke'}{'outputs_dir'} eq
            qw| /home/zenka-user/configured/images |,
        'an explicit outputs directory expands the zenka home'
    );

    delete $data{'invoke'}{'cfg'}{'outputs_dir'};
    $code{'invoke.init_code'}->();
    ok( $data{'invoke'}{'outputs_dir'} eq
            qw| /home/zenka-user/.invokeai-v7/outputs/images |,
        'the v7 install root supplies the outputs directory fallback'
    );

    my $invoke_root = catfile( $tmp, qw| invoke-root | );
    mkdir $invoke_root or die "cannot make invoke root : $OS_ERROR";
    $data{'external'}{'models'}{'invokeai'}{'root'} = $invoke_root;
    $data{'invoke'}{'cfg'}{'outputs_dir'}
        = qw| ~/.invokeai-v7/outputs/images |;
    open my $yaml_fh, '>', catfile( $invoke_root, qw| invokeai.yaml | )
        or die "cannot write invokeai.yaml : $OS_ERROR";
    print {$yaml_fh} "outputs_dir: 'gallery/images'\n";
    close $yaml_fh;
    $code{'invoke.init_code'}->();
    ok( $data{'invoke'}{'outputs_dir'} eq "$invoke_root/gallery/images",
        'a relative invokeai.yaml outputs_dir resolves below the install root'
    );

    open $yaml_fh, '>', catfile( $invoke_root, qw| invokeai.yaml | )
        or die "cannot write invokeai.yaml : $OS_ERROR";
    print {$yaml_fh} "outputs_dir: ~/yaml-images\n";
    close $yaml_fh;
    $code{'invoke.init_code'}->();
    ok( $data{'invoke'}{'outputs_dir'} eq qw| /home/zenka-user/yaml-images |,
        'invokeai.yaml outputs_dir expands the zenka home'
    );

    open $yaml_fh, '>', catfile( $invoke_root, qw| invokeai.yaml | )
        or die "cannot write invokeai.yaml : $OS_ERROR";
    print {$yaml_fh} "host: 127.0.0.1\n";
    close $yaml_fh;
    $code{'invoke.init_code'}->();
    ok( $data{'invoke'}{'outputs_dir'} eq "$invoke_root/outputs/images",
        'an install without outputs_dir uses its default images directory'
    );
    delete $data{'external'}{'models'}{'invokeai'}{'root'};
}

open my $cfg_fh, '<',
    File::Spec->catfile( $root_path, qw| cfg zenki invoke zenka.v7 | )
    or die "cannot read invoke zenka.v7 : $OS_ERROR";
my @cfg_lines = <$cfg_fh>;
close $cfg_fh;
ok( grep( {
            m{^invoke\.cfg\.outputs_dir\s*=\s*
                ~/\.invokeai-v7/outputs/images\s*$}x
    } @cfg_lines ),
    'the public config carries only a home-relative v7 outputs path'
);

sub generate_job {
    my ( $item, $args, $user, $param, $base ) = @ARG;
    $data{'invoke'}{'jobs'}        = {};
    $data{'invoke'}{'model_cache'} = {
        qw| test-model | => {
            'key'  => qw| model-key |,
            'base' => $base // qw| sdxl |,
            'hash' => qw| model-hash |,
        }
    };
    $data{'invoke'}{'default_model'} = qw| test-model |;
    $data{'test'}{'session_user'}    = $user;
    $JSON::decoded                   = {
        'batch'    => { 'batch_id' => "batch-$item" },
        'item_ids' => [$item]
    };
    local $call = { 'args' => $args, 'session_id' => 73 };
    $call->{'param'} = $param if $param;
    my $reply = $code{'invoke.cmd.generate'}->();
    return ( $reply, $data{'invoke'}{'jobs'}{$item} );
}

my $plain = 'prompt=network kitten width=48';
my ( $reply, $job )
    = generate_job( 731, "tts kind:zenka $plain", qw| cube | );
ok( $reply->{'mode'} eq qw| true |
        and ( $job->{'requester'} // '' ) eq qw| tts |,
    'the cube alias names the tts requester'
);
ok( $job->{'prompt'} eq 'network kitten'
        and $job->{'status'} eq qw| pending |,
    'the alias prefix is stripped before the arguments are parsed'
);
my $saved_jobs = $code{'invoke.jobs.load'}->();
ok( -f catfile( $tmp, qw| invoke jobs.p7 | )
        and $saved_jobs->{731}{'prompt'} eq 'network kitten'
        and $saved_jobs->{731}{'requester'} eq qw| tts |,
    'queued jobs are saved and loaded back from the native record'
);

( $reply, $job ) = generate_job( 732, "tts kind:child $plain", qw| cube | );
ok( ( $job->{'requester'} // '' ) eq qw| tts |,
    'a tts child announced by the cube keeps the tts requester' );

( $reply, $job ) = generate_job( 733, "tts kind:zenka $plain", qw| owner | );
ok( !exists $job->{'requester'},
    'a direct session cannot supply a requester with alias words' );

( $reply, $job )
    = generate_job( 734, "owner kind:user network kitten", qw| cube | );
ok( !exists $job->{'requester'} and $job->{'prompt'} eq 'network kitten',
    'a human user announced by the cube gets no requester'
);

( $reply, $job )
    = generate_job( 735, "notify kind:zenka kind:zenka $plain", qw| cube | );
ok( ( $job->{'requester'} // '' ) eq qw| notify |
        and $job->{'prompt'} eq 'network kitten',
    'spoofed kind words after the cube prefix are dropped'
);

( $reply, $job )
    = generate_job( 736, $plain, qw| cube |,
    { 'route_source' => qw| tts | } );
ok( !exists $job->{'requester'} and $job->{'prompt'} eq 'network kitten',
    'a call without an announced zenka '
        . 'behaves as before, route_source ignored'
);

my $plan_item = 740;
foreach my $plan_base (qw| sd-1 sd-2 sdxl flux qwen-image-2-1 |) {
    @sent = ();
    ( $reply, $job )
        = generate_job( ++$plan_item,
        'seed=42 template=avatar.kitten@R5 prompt=network kitten',
        qw| owner |, undef, $plan_base );
    my $routed
        = $reply->{'mode'} eq qw| deferred |
        and @sent == 1
        and $sent[0]->{'command'} eq qw| invoke-web.generate |
        and $sent[0]->{'call_args'}{'args'}
        =~ m{\Abase=\Q$plan_base\E .*\Qtemplate=avatar.kitten\@R5\E };
    ok( $routed, 'templated model base uses the invoke-web plan' );
}
@sent = ();
( $reply, $job )
    = generate_job( 750, 'template=not-a-revision prompt=network kitten',
    qw| owner | );
ok( $reply->{'mode'} eq qw| false |
        and $reply->{'data'} eq 'invalid template'
        and scalar(@sent) == 0,
    'a malformed template revision is rejected before either plan'
);

open my $alias_fh, '<',
    File::Spec->catfile( $root_path, qw| cfg zenki cube command_aliases | )
    or die "cannot read command_aliases : $OS_ERROR";
my $alias_text = do { local $INPUT_RECORD_SEPARATOR = undef; <$alias_fh> };
close $alias_fh;
$alias_text =~ s{\\\n}{ }g;
my ($kind_list)
    = $alias_text =~ m{^setup\.aliases\.source_zenka_kind\s*=([^\n]*)}m;
ok( grep( { $ARG eq qw| invoke.generate | } split m{\s+}, $kind_list // '' ),
    'invoke.generate is listed in source_zenka_kind'
);

sub poll_job {
    my ( $item, $requester, $status, $load_saved ) = @ARG;
    $data{'invoke'}{'jobs'} = {
        $item => {
            'status'    => qw| pending |,
            'queued_at' => 990,
            ( defined $requester ? ( 'requester' => $requester ) : () )
        }
    };
    $code{'invoke.jobs.save'}->();
    $data{'invoke'}{'jobs'} = $code{'invoke.jobs.load'}->() if $load_saved;
    $data{'invoke'}{'outputs_dir'} = qw| /srv/invoke/images |;
    $poll_state                    = $status;
    @sent                          = ();
    @requests                      = ();
    $code{'invoke.handler.poll_jobs'}->();
    return \@sent;
}

my $sent = poll_job( 731, qw| tts |, qw| completed | );
ok( @{$sent} == 1
        and $sent->[0]{'command'} eq qw| tts.avatar-rendered |
        and $sent->[0]{'call_args'}{'args'} eq
        '731 /srv/invoke/images/avatar.png',
    'completion sends the item and absolute image path to tts'
);
ok( !keys %{ $data{'invoke'}{'jobs'} }, 'the completed job is removed' );

$sent = poll_job( 732, qw| tts.child |, qw| completed | );
ok( @{$sent} == 1
        and $sent->[0]{'call_args'}{'args'} eq
        '732 /srv/invoke/images/avatar.png',
    'a tts child receives the same completion notice'
);

$sent = poll_job( 733, undef, qw| completed | );
ok( @{$sent} == 0 and !keys %{ $data{'invoke'}{'jobs'} },
    'a legacy job completes without a route-send'
);

$sent = poll_job( 734, qw| notify |, qw| completed | );
ok( @{$sent} == 0, 'another requester does not trigger the tts hook' );

$sent = poll_job( 735, qw| tts |, qw| failed | );
ok( @{$sent} == 1
        && $sent->[0]{'call_args'}{'args'} =~ m{\A735 -failed }
        && !keys %{ $data{'invoke'}{'jobs'} },
    'a failed tts job sends one -failed notice and is removed'
);

$sent = poll_job( 736, qw| tts |, qw| in_progress | );
ok( @{$sent} == 0 and exists $data{'invoke'}{'jobs'}{736},
    'an in-progress tts job remains queued without a notice'
);
ok( @requests == 1 and $requests[0]{'quiet'},
    'the poll request sets the quiet flag'
);

$sent = poll_job( 737, qw| tts |, qw| canceled | );
ok( @{$sent} == 1
        && $sent->[0]{'call_args'}{'args'} =~ m{\A737 -failed canceled}
        && !keys %{ $data{'invoke'}{'jobs'} },
    'a canceled tts job sends one -failed notice and is removed'
);

$sent = poll_job( 738, qw| tts |, qw| completed |, TRUE );
ok( @{$sent} == 1
        and $sent->[0]{'call_args'}{'args'} eq
        '738 /srv/invoke/images/avatar.png',
    'a job completed while down notifies on the first poll after loading'
);

my $non_json_error = '';
{
    local $EVAL_ERROR;
    eval { $sent = poll_job( 739, qw| tts |, qw| non-json | ) };
    $non_json_error = $EVAL_ERROR;
}
ok( !$non_json_error
        and @{$sent} == 0
        and exists $data{'invoke'}{'jobs'}{739},
    'a non-json poll body waits without dying or notifying'
);

say "passed $pass, failed $fail";
exit( $fail ? 1 : 0 );

#,,..,.,,,,.,,,.,,,.,,...,,,,,...,..,,.,.,,..,..,,...,...,...,...,..,,...,,,.,
#TZ5ZLCFLH6HUQNUNYTHUEQOBRZKG5ATPL5SEIVNGNZFZXR3UOJ7Q5J6PS2FOX463BFHAB5A33FJQG
#\\\|DW4XDTLTMS6MO5EBEKRMGO3NHB6FLGUE2GF67TGHIIW4AMXBQOT \ / AMOS7 \ YOURUM ::
#\[7]GQWPKXCXJZVIIW32ZBBQFQA53OIJRGFTJDP6OT5DHHVP6RIM3ECI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
