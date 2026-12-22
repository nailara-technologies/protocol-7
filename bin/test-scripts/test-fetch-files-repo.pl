#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use utf8;

use Cwd         qw| abs_path |;
use Digest::SHA qw| sha1_hex sha256_hex |;
use Digest::BMW ();
use File::Path  qw| make_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use JSON::PP   qw| encode_json |;
use JSON::XS   ();
use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up   = File::Spec->updir;
    my $root = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    $main::root_path = $root;
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our ( %data, %code, @ARG, $call );
my ( $checks, $failed ) = ( 0, 0 );
my $tmp       = tempdir( CLEANUP => 1 );
my $models    = "$tmp/models";
my $state_dir = "$tmp/zenka";
make_path( $models, $state_dir );
my ( @http, @routes, @replies, @logs, @commands, @timers );
my ( $clock, $id_counter, $credential_result );
our $free_bytes;
my ( $remote_content, $simulate_transfer, $bad_verify, $lan_result );

sub check ($$) {
    my ( $label, $condition ) = @ARG;
    $checks++;
    if ($condition) { say "ok   : $label"; return TRUE }
    $failed++;
    say "FAIL : $label";
    return FALSE;
}

sub compile_module {
    my ($name) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    CORE::open( my $fh, '<:raw', $path ) or die "cannot read $name";
    my $source = join '', <$fh>;
    CORE::close($fh);
    my $compiled = eval 'sub { ' . p7_syntax__translate($source) . ' }';
    die "$name compile : $EVAL_ERROR" if not $compiled;
    $code{$name} = $compiled;
}

sub write_file {
    my ( $path, $content, $append ) = @ARG;
    ( my $dir = $path ) =~ s|/[^/]+$||;
    make_path($dir) if not -d $dir;
    CORE::open( my $fh, $append ? '>>:raw' : '>:raw', $path )
        or die "cannot write $path : $OS_ERROR";
    print {$fh} $content;
    CORE::close($fh);
}

sub slurp {
    my ($path) = @ARG;
    CORE::open( my $fh, '<:raw', $path ) or return '';
    my $content = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> }
        // '';
    CORE::close($fh);
    return $content;
}

sub lfs_entry {
    my ( $path, $content ) = @ARG;
    return {
        'type' => 'file',
        'path' => $path,
        'size' => length $content,
        'lfs' => { 'oid' => sha256_hex($content), 'size' => length $content },
    };
}

sub git_entry {
    my ( $path, $content ) = @ARG;
    return {
        'type' => 'file',
        'path' => $path,
        'size' => length $content,
        'oid'  => sha1_hex( 'blob ' . length($content) . "\x00" . $content ),
    };
}

sub reset_case {
    delete $data{'fetch-files'}{'repo'};
    delete $data{'fetch.file'};
    @http       = @routes = @replies = @logs = @commands = @timers = ();
    $free_bytes = 8 * 1024**3;
    $credential_result = undef;
    $remote_content    = '';
    $simulate_transfer = TRUE;
    $bad_verify        = FALSE;
    $lan_result        = { 'found' => FALSE };
    $data{'fetch-files'}{'repo'}{'cfg'}{'space_margin'}    = 64;
    $data{'fetch-files'}{'repo'}{'cfg'}{'credential_slot'} = 'huggingface';
}

sub api_ok {
    my ( $entries, $link ) = @ARG;
    my $request = $http[-1] // die 'no stub api request';
    $code{ $request->{'on_done'} }->(
        {   'ok'      => TRUE,
            'status'  => 200,
            'body'    => encode_json($entries),
            'headers' => { defined $link ? ( 'link' => $link ) : () },
            'params'  => $request->{'params'},
        }
    );
}

sub api_gate {
    my $request = $http[-1] // die 'no stub api request';
    $code{ $request->{'on_done'} }->(
        {   'ok'      => FALSE,
            'status'  => 403,
            'body'    => '',
            'headers' => {},
            'params'  => $request->{'params'},
        }
    );
}

sub current_process {
    my $job = $data{'fetch-files'}{'repo'}{'job'};
    return $job->{'process'} if ref $job eq 'HASH' and $job->{'process'};
    my ($req) = values %{ $data{'fetch-files'}{'repo'}{'pending'} // {} };
    return $req->{'process'} if ref $req eq 'HASH';
    return undef;
}

sub finish_process {
    my $process = current_process() // die 'no current child process';
    my $kind    = ref $data{'fetch-files'}{'repo'}{'job'} eq 'HASH'
        && $data{'fetch-files'}{'repo'}{'job'}{'process'} ? 'job' : 'request';
    my $ctx
        = $kind eq 'job'
        ? $data{'fetch-files'}{'repo'}{'job'}
        : ( values %{ $data{'fetch-files'}{'repo'}{'pending'} } )[0];
    my $event = bless { 'w' => $ctx->{'timer'} }, 'Fixture::Event';
    $code{'fetch-files.repo.handler.process'}->($event);
}

sub start_download {
    my ( $repo, $apply, $extra ) = @ARG;
    return $code{'fetch-files.repo.download'}->(
        {   'reply_id' => 77,
            'args'     => {
                'repo'     => $repo,
                'revision' => 'main',
                'include'  => [],
                'exclude'  => [],
                'apply'    => $apply,
                'cap'      => '',
                %{ $extra // {} },
            },
        }
    );
}

{

    package Fixture::Watcher;
    sub new       { return bless { %{ $_[1] }, 'active' => 1 }, $_[0] }
    sub cancel    { $_[0]->{'active'} = 0; return main::TRUE() }
    sub is_active { return $_[0]->{'active'} ? main::TRUE() : main::FALSE() }
    sub data      { return $_[0]->{'data'} }

    package Fixture::Event;
    sub w { return $_[0]->{'w'} }

    package Filesys::Statvfs;

    sub statvfs {
        return ( 512, 0, 0, 0, int( $main::free_bytes / 512 ), 0, 0, 0 );
    }
}

$code{'base.models_root'}      = sub { return $models };
$code{'base.gen_id'}           = sub { return 'req-' . ++$id_counter };
$code{'base.ntime'}            = sub { return 8_000_000_000 + ++$clock };
$code{'base.time.steady'}      = sub { return $clock += 0.25 };
$code{'base.interval.next'}    = sub { return 0.001 };
$code{'base.perlmod.autoload'} = sub { return TRUE };
$code{'base.s_read'}           = sub {
    my ( $fh, $ref, $max ) = @ARG;
    return read( $fh, $$ref, $max );
};
$code{'base.logs'} = sub {
    my ( $level, $fmt, @args ) = @ARG;
    push @logs, sprintf $fmt, @args;
    return TRUE;
};
$code{'base.callback.cmd_reply'} = sub {
    push @replies, { 'id' => $ARG[0], %{ $ARG[1] } };
    return TRUE;
};
$code{'base.zenki.pause_ondemand_timeout'}  = sub { return TRUE };
$code{'base.zenki.resume_ondemand_timeout'} = sub { return TRUE };
$code{'base.zenki.report_child_pid'}        = sub { return TRUE };
$code{'base.chmod_child.request'}           = sub { return qw| ok | };
$code{'huggingface.lan-check'}              = sub { return $lan_result };
$code{'clients.https.get'}     = sub { push @http,   $ARG[0]; return TRUE };
$code{'protocol-7.route-send'} = sub { push @routes, $ARG[0]; return TRUE };
$code{'format.yaml.load_str'}  = sub { return $credential_result };
$code{'event.add_timer'}       = sub {
    my $timer = Fixture::Watcher->new( $ARG[0] );
    push @timers, $timer;
    return $timer;
};
$code{'chk-sum.bmw.L13-str'} = sub {
    return unpack 'H*', Digest::BMW::bmw_256( $ARG[0] );
};
$code{'file.zenka_dir.write'} = sub {
    my ( $rel, $sref, $mode, $perm ) = @ARG;
    my $path = "$state_dir/$rel";
    write_file( $path, $sref->$* );
    chmod $perm // 0600, $path;
    return length $sref->$*;
};
$code{'file.zenka_dir.load'} = sub {
    my $path = "$state_dir/$ARG[0]";
    return undef if not -f $path;
    my $content = slurp($path);
    return \$content;
};
$code{'fetch-files.repo.spawn'} = sub {
    my ($cmd) = @ARG;
    push @commands, [ @{$cmd} ];
    my $output = '';
    if ( $cmd->[0] eq 'curl' ) {
        my ($part) = map { $cmd->[ $_ + 1 ] }
            grep { $cmd->[$_] eq '--output' } 0 .. $#{$cmd} - 1;
        my $offset = -f $part ? -s $part : 0;
        if ($simulate_transfer) {
            write_file( $part, substr( $remote_content, $offset ), TRUE );
        }
        $output = $offset ? '206' : '200';
    } elsif ( $cmd->[0] eq 'sha256sum' ) {
        my $path = $cmd->[-1];
        my $sum  = $bad_verify ? '0' x 64 : sha256_hex( slurp($path) );
        $output = "$sum  $path\n";
    } elsif ( $cmd->[0] eq 'git' ) {
        my $path    = $cmd->[-1];
        my $content = slurp($path);
        my $sum
            = $bad_verify
            ? '0' x 40
            : sha1_hex( 'blob ' . length($content) . "\x00" . $content );
        $output = "$sum\n";
    } elsif ( $cmd->[0] eq 'scp' ) {
        write_file( $cmd->[-1], $remote_content );
    }
    CORE::open( my $out, '<', \$output ) or die 'scalar stdout';
    my $error = '';
    CORE::open( my $err, '<', \$error ) or die 'scalar stderr';
    return { 'pid' => 999_999, 'out' => $out, 'err' => $err };
};

compile_module($_) for qw|
    base.format.inline-nested.encode base.format.inline-nested.decode |;
$code{'format.inline-nested.encode'}
    = $code{ 'base.format.inli' . 'ne-nested.encode' };
$code{'format.inline-nested.decode'}
    = $code{ 'base.format.inli' . 'ne-nested.decode' };
compile_module($_) for qw|
    fetch-files.repo.util fetch-files.repo.select fetch-files.repo.list
    fetch-files.repo.download fetch-files.repo.request
    fetch-files.repo.fail_request fetch-files.repo.credential
    fetch-files.repo.handler.credential fetch-files.repo.handler.api_response
    fetch-files.repo.list_ready fetch-files.repo.plan
    fetch-files.repo.plan_continue fetch-files.repo.plan_ready
    fetch-files.repo.job fetch-files.repo.process fetch-files.repo.poll.arm
    fetch-files.repo.error fetch-files.repo.rename_file
    fetch-files.repo.handler.process fetch-files.repo.state
    fetch-files.repo.resume fetch-files.repo.cancel fetch-files.repo.status
    fetch-files.cmd.hf-repo-list fetch-files.cmd.hf-repo-download
    fetch-files.cmd.hf-repo-cancel fetch-files.cmd.hf-remove |;

reset_case();
$call = { 'args' => 'owner/pages', 'reply_id' => 1 };
$code{'fetch-files.cmd.hf-repo-list'}->();
api_ok( [ git_entry( 'a.txt', 'a' ) ],
    '</api/models/owner/pages/tree/main?cursor=abc>; rel="next"' );
check(
    'tree api follows the paginated next link',
    @http == 2 && $http[-1]{'url'} =~ m|cursor=abc|
);
api_ok( [ lfs_entry( 'model.gguf', 'model' ) ] );
check(
    'listing includes totals and a short type summary',
    $replies[-1]{'data'}        =~ m|total : 2 files|
        && $replies[-1]{'data'} =~ m|\.gguf\s+1|
        && $replies[-1]{'data'} =~ m|model\.gguf|
);

reset_case();
$call = {
    'args' => "owner/cli -include '*.safetensors' -exclude '*bad*'"
        . ' -revision dev -cap 1M',
    'reply_id' => 8,
};
$code{'fetch-files.cmd.hf-repo-download'}->();
my ($cli_req) = values %{ $data{'fetch-files'}{'repo'}{'pending'} // {} };
check(
    'public download command parses filters, revision and cap',
    $cli_req->{'include'}[0] eq '*.safetensors'
        && $cli_req->{'exclude'}[0] eq '*bad*'
        && $cli_req->{'revision'} eq 'dev'
        && $cli_req->{'cap'} eq '1M'
);

reset_case();
start_download( 'owner/patterns', FALSE,
    { 'include' => [ '*.safetensors', '*.json' ], 'exclude' => ['*bad*'] } );
api_ok(
    [   lfs_entry( 'good.safetensors', 'good' ),
        lfs_entry( 'bad.safetensors',  'bad' ),
        git_entry( 'config.json', '{}' ),
        lfs_entry( 'model.gguf', 'gguf' ),
    ]
);
check(
    'include and exclude patterns select only matching paths',
    $replies[-1]{'data'}        =~ m|^good\.safetensors|m
        && $replies[-1]{'data'} =~ m|^config\.json|m
        && $replies[-1]{'data'} !~ m|^bad\.safetensors|m
        && $replies[-1]{'data'} !~ m|^model\.gguf|m
);

reset_case();
start_download( 'owner/defaults', FALSE );
api_ok(
    [   lfs_entry( 'model-Q8_0.gguf',   'q8' ),
        lfs_entry( 'model-Q4_K_M.gguf', 'q4' ),
        git_entry( '.gitattributes', 'x' ),
    ]
);
check(
    'default plan names git metadata and other quantizations excluded',
    $replies[-1]{'data'}        =~ m|^model-Q4_K_M\.gguf|m
        && $replies[-1]{'data'} =~ m|other quantization|
        && $replies[-1]{'data'} =~ m|git metadata|
);

reset_case();
$free_bytes = 128;
start_download( 'owner/space', FALSE );
api_ok( [ lfs_entry( 'model.bin', 'abcd' ) ] );
check(
    'space refusal includes the required margin',
    $replies[-1]{'mode'} eq 'false'
        && $replies[-1]{'data'} =~ m|insufficient space.*margin|
);

reset_case();
write_file( "$models/owner/skip/model.bin", 'abcd' );
start_download( 'owner/skip', FALSE );
api_ok( [ lfs_entry( 'model.bin', 'abcd' ) ] );
check(
    'same-size LFS file is checked before planning',
    current_process()->{'op'} eq 'verify-existing'
);
finish_process();
check(
    'matching size and HF oid skips an existing complete file',
    $replies[-1]{'data'} =~ m|skip complete| && !grep { $_->[0] eq 'curl' }
        @commands
);

reset_case();
start_download( 'owner/guard', FALSE );
api_ok( [ lfs_entry( '../escape.bin', 'bad' ) ] );
check(
    'repository path traversal is refused',
    $replies[-1]{'mode'} eq 'false'
        && $replies[-1]{'data'} =~ m|unsafe repository path|
);
check( 'path guard creates no escaped target', !-e "$tmp/escape.bin" );

reset_case();
$code{'fetch-files.repo.list'}->(
    {   'args'     => { 'repo' => 'owner/private', 'revision' => 'main' },
        'reply_id' => 2
    }
);
api_gate();
check(
    'gate response resolves only the configured cred-mesh slot',
    @routes == 1
        && $routes[0]{'command'} eq 'cred-mesh.resolve'
        && $routes[0]{'call_args'}{'args'} eq 'huggingface'
);
$code{'fetch-files.repo.handler.credential'}->(
    {   'cmd'    => 'false',
        'data'   => '',
        'params' => $routes[0]{'reply'}{'params'}
    }
);
check(
    'missing gated token explains license acceptance and cred-mesh',
    $replies[-1]{'data'} =~ m|accept the license.*cred-mesh|
);

reset_case();
$code{'fetch-files.repo.list'}->(
    {   'args'     => { 'repo' => 'owner/token', 'revision' => 'main' },
        'reply_id' => 3
    }
);
api_gate();
$credential_result = { 'data' =>
        { 'inject_header' => { 'Authorization' => 'Bearer secret-token' } } };
$code{'fetch-files.repo.handler.credential'}->(
    {   'cmd'    => 'size',
        'data'   => 'opaque',
        'params' => $routes[0]{'reply'}{'params'}
    }
);
check(
    'resolved credential is injected into the retried api request',
    @http == 2
        && $http[-1]{'headers'}{'Authorization'} eq 'Bearer secret-token'
);
check( 'credential value never on a spawned command line',
    !grep { index( $_, 'secret-token' ) >= 0 } map { @{$_} } @commands );
check( 'credential value is never logged',
    !grep { index( $_, 'secret-token' ) >= 0 } @logs );
api_ok( [] );

reset_case();
write_file( "$models/owner/resume/model.bin.part", 'ab' );
$remote_content = 'abcd';
start_download( 'owner/resume', TRUE, { 'cap' => '1M' } );
api_ok( [ lfs_entry( 'model.bin', 'abcd' ) ] );
my $curl = ( grep { $_->[0] eq 'curl' } @commands )[-1];
check(
    'partial file resumes through curl range continuation',
    grep( { $_ eq '--continue-at' } @{$curl} )
        && -s "$models/owner/resume/model.bin.part" == 4
);
check(
    'bandwidth cap reaches the transfer child',
    grep( { $_ eq '--limit-rate' } @{$curl} )
        && grep( { $_ eq '1M' } @{$curl} )
);
check( 'native resumable state is saved in the zenka dir',
    -f "$state_dir/hf-repo-download" );
my $status = $code{'fetch-files.repo.status'}->();
check(
    'hf-status data has per-file totals, rate, eta and cap',
    $status->{'data'}        =~ m|model\.bin|
        && $status->{'data'} =~ m|total :|
        && $status->{'data'} =~ m|eta|
        && $status->{'data'} =~ m|bandwidth cap : 1M|
);
delete $data{'fetch-files'}{'repo'}{'job'};
my $loaded = $code{'fetch-files.repo.state'}->('load');
check(
    'native state reload restores the partial and queue position',
    ref $loaded eq 'HASH'
        && $loaded->{'files'}[0]{'part_bytes'} == 2
        && $loaded->{'current'} == 0
);
write_file( "$models/owner/resume/model.bin.part", 'ab' );
$loaded->{'status'} = 'downloading';
$code{'fetch-files.repo.job'}->();
finish_process();
check( 'completed transfer starts external oid verification',
    current_process()->{'op'} eq 'verify' );
finish_process();
check(
    'verified partial is renamed to its final repository path',
    slurp("$models/owner/resume/model.bin") eq 'abcd'
        && !-e "$models/owner/resume/model.bin.part"
        && $data{'fetch-files'}{'repo'}{'job'}{'status'} eq 'complete'
);

reset_case();
write_file( "$models/owner/gitskip/config.json", '{}' );
start_download( 'owner/gitskip', FALSE );
api_ok( [ git_entry( 'config.json', '{}' ) ] );
finish_process();
check(
    'existing non-LFS content is checked against its git object id',
    $replies[-1]{'data'} =~ m|skip complete|
        && ( grep { $_->[0] eq 'git' } @commands )
);

reset_case();
$remote_content = 'abcd';
$lan_result     = {
    'found' => TRUE,
    'host'  => 'lan-host',
    'path'  => "$models/owner/lan/model.bin",
};
start_download( 'owner/lan', TRUE );
api_ok( [ lfs_entry( 'model.bin', 'abcd' ) ] );
check(
    'a LAN-present repository file uses a LAN copy child',
    ( grep { $_->[0] eq 'scp' } @commands ) && !grep { $_->[0] eq 'curl' }
        @commands
);
finish_process();
finish_process();
check(
    'successful LAN copy is verified and promoted',
    slurp("$models/owner/lan/model.bin") eq 'abcd'
        && $data{'fetch-files'}{'repo'}{'job'}{'status'} eq 'complete'
);

reset_case();
$remote_content = 'abcd';
$bad_verify     = TRUE;
start_download( 'owner/badverify', TRUE );
api_ok( [ lfs_entry( 'model.bin', 'abcd' ) ] );
finish_process();
finish_process();
check(
    'verification failure keeps .part and withholds the final path',
    -f "$models/owner/badverify/model.bin.part"
        && !-e "$models/owner/badverify/model.bin"
        && $data{'fetch-files'}{'repo'}{'job'}{'status'} eq 'error'
        && $data{'fetch-files'}{'repo'}{'job'}{'error'} =~ m|partial kept|
);

reset_case();
$remote_content    = 'abcd';
$simulate_transfer = FALSE;
write_file( "$models/owner/cancel/model.bin.part", '' );
start_download( 'owner/cancel', TRUE );
api_ok( [ lfs_entry( 'model.bin', 'abcd' ) ] );
my $cancelled = $code{'fetch-files.repo.cancel'}->('owner/cancel');
check(
    'cancel stops the job and leaves resumable state',
    $cancelled->{'mode'} eq 'true'
        && $data{'fetch-files'}{'repo'}{'job'}{'status'} eq 'cancelled'
        && -f "$models/owner/cancel/model.bin.part"
);

reset_case();
write_file( "$models/owner/remove/nested/file.bin", 'x' );
$call = { 'args' => 'owner/remove' };
my $removed = $code{'fetch-files.cmd.hf-remove'}->();
check(
    'hf-remove removes an owner and repository directory',
    $removed->{'mode'} eq 'true' && !-e "$models/owner/remove"
);
write_file( "$models/owner/keep/file.bin", 'x' );
$call = { 'args' => 'owner' };
check(
    'hf-remove refuses a publisher directory',
    $code{'fetch-files.cmd.hf-remove'}->()->{'mode'} eq 'false'
        && -f "$models/owner/keep/file.bin"
);

printf "\n: %d checks passed, %d failed\n", $checks - $failed, $failed;
exit( $failed ? 1 : 0 );

#,,..,.,,,.,.,..,,,..,,.,,.,.,.,.,,..,,,.,,..,..,,...,...,,..,,.,,,,,,,.,,,,,,
#643XCV7P5M7T4MUHMSPYOBPSU2AC6XLAIX4ORBUY72AAEMH3A7JGODTH74BRENJMZ5YF235HTIVD6
#\\\|XPBDOUY5UNZSQIXMB4LK76HLGLE3XUGNBDRESKSN526UV6CLZOH \ / AMOS7 \ YOURUM ::
#\[7]QFYMUNQZ5JRYTTU3FROZAYBHBN45GGEK3PUUAKIHHG5OMHGRDYAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
