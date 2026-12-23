#!/usr/bin/env perl
use v5.32.0;
use strict;
use English;
use warnings;

## real invoke modules with stubbed http, routing and timers. no zenka ##
## started                                                             ##
use Cwd qw| abs_path |;
use File::Spec;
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

    package JSON;
    our $decoded;
    sub encode_json { return qw| graph | }
    sub decode_json { return $decoded }
}

load_module($ARG)
    for qw| invoke.init_code invoke.cmd.generate invoke.handler.poll_jobs |;
ok( TRUE, 'real invoke modules compile' );

my @logs;
my @timers;
my @sent;
$code{'base.perlmod.autoload'} = sub { return TRUE };
$code{'base.logs'}             = sub { push @logs,   $ARG[1]; return TRUE };
$code{'event.add_timer'}       = sub { push @timers, $ARG[0]; return TRUE };
$code{'base.session.user'}     = sub { return $data{'test'}{'session_user'} };
$code{'base.time'}             = sub { return 1000 };
$code{'base.prng.harmonic_seed'} = sub { return 13 };
$code{'invoke.api.build_graph'}  = sub { return { 'graph' => TRUE } };
$code{'protocol-7.route-send'}   = sub {
    push @sent, $ARG[0];
    return TRUE;
};
$get_response = sub { return Test::Response->new( TRUE, qw| version | ) };

{
    local $ENV{'HOME'} = qw| /home/zenka-user |;
    $data{'invoke'}{'cfg'}{'outputs_dir'} = qw| /configured/images |;
    $code{'invoke.init_code'}->();
    ok( $data{'invoke'}{'outputs_dir'} eq qw| /configured/images |,
        'install cfg selects the outputs directory' );

    delete $data{'invoke'}{'cfg'}{'outputs_dir'};
    $code{'invoke.init_code'}->();
    ok( $data{'invoke'}{'outputs_dir'} eq
            qw| /home/zenka-user/.invokeai/outputs/images |,
        'zenka home supplies the outputs directory fallback'
    );
}

open my $cfg_fh, '<',
    File::Spec->catfile( $root_path, qw| cfg zenki invoke zenka.v7 | )
    or die "cannot read invoke zenka.v7 : $OS_ERROR";
my @cfg_lines = <$cfg_fh>;
close $cfg_fh;
ok( grep( {
            m{^invoke\.cfg\.outputs_dir\s*=\s*
                /home/taeki/\.invokeai/outputs/images\s*$}x
    } @cfg_lines ),
    'the current install keeps its existing outputs path'
);

sub generate_job {
    my ( $item, $args, $user, $param ) = @ARG;
    $data{'invoke'}{'jobs'}        = {};
    $data{'invoke'}{'model_cache'} = { qw| test-model | =>
            { 'key' => qw| model-key |, 'base' => qw| sdxl | } };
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
    my ( $item, $requester, $status ) = @ARG;
    $data{'invoke'}{'jobs'} = {
        $item => {
            'status'    => qw| pending |,
            'queued_at' => 990,
            ( defined $requester ? ( 'requester' => $requester ) : () )
        }
    };
    $data{'invoke'}{'outputs_dir'} = qw| /srv/invoke/images |;
    $JSON::decoded = {
        'status' => $status,
        'output' => { 'image' => { 'image_name' => 'avatar.png' } },
        'error'  => 'test error'
    };
    @sent = ();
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
ok( @{$sent} == 0 and !keys %{ $data{'invoke'}{'jobs'} },
    'a failed tts job sends no rendered notice'
);

$sent = poll_job( 736, qw| tts |, qw| pending | );
ok( @{$sent} == 0 and exists $data{'invoke'}{'jobs'}{736},
    'a pending tts job remains queued without a notice'
);

say "passed $pass, failed $fail";
exit( $fail ? 1 : 0 );

#,,.,,,.,,,,.,,,.,,,,,...,.,,,..,,..,,,,,,..,,..,,...,...,.,,,..,,..,,,,.,.,,,
#IGXWBTVNIG44DQMBYTSF4PBQFMSX5ARRZKZ5VU5A4BLEPXLO7A6NXMCSZD2CIPSZ4NHRPJKDNWJN4
#\\\|AQ3Y3KORJTLWHVLGZ4HKKIX3KIHDPEADZHATV2AQAVE4KNOK2HZ \ / AMOS7 \ YOURUM ::
#\[7]WKYQDWZ4XRGHKXRPMAZ25YNZ3AQTNDNAM2D6B6NNSVKHUA5O6ABY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
