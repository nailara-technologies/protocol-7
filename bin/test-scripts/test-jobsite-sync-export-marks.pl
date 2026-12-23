#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;

## the production runtime [ bin/Protocol-7 : use utf8 + Encode ] loads the ##
## bytes pragma transitively ; keep it so compiled modules resolve it.     ##
use bytes;

## jobsite export-mark + last_export_at sync [ QLK ] : drives the REAL      ##
## plugin.web.jobs.sync / jobsite.sync.apply_reverse /                      ##
## jobsite.handler.sync-response / jobsite.sync.push_chunk on synthetic     ##
## state :                                                                  ##
## - export marks are a newest-wins record pair, the mark time IS the       ##
## exported_at batch epoch ; an unmark arrives as a null pair and is        ##
## stamped with the reception epoch                                         ##
## - an older mark [ stale browser, slower host ] never clobbers a newer    ##
## local mark, on the web side [ single + batch path ] and on the jobsite   ##
## side [ apply_reverse ]                                                   ##
## - marks learned by a jobsite ride its ordinary batch push to every       ##
## sync_url and are re-queued as reverse entries on the receiving web, so   ##
## every connected jobsite learns them too                                  ##
## - last_export_at rides every batch body as prefs, max-merges into the    ##
## web-side relay copy and is handed back in the response for the pushing   ##
## jobsite to adopt [ numeric-newest, same rule as  jobsite.cmd.set-prefs ] ##
## - sync_url_roles [ 2026-10-24 incident ] : a 'marks' url only ever       ##
## receives export-mark records + prefs -- never job state, never removal   ##
## signals ; the web side ignores everything but marks in a batch flagged   ##
## role=marks, even from a stale or misconfigured sender                    ##

use File::Spec;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;

BEGIN {
    my $up_dir    = File::Spec->updir;
    my $root_path = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir( $RealBin, $up_dir, $up_dir )
        )
    );
    my $local_lib_path
        = File::Spec->catdir( $root_path, qw| data lib-path pm | );
    die "not found : $local_lib_path" if !-d $local_lib_path;
    unshift( @INC, $local_lib_path );
    $main::root_path = $root_path;
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

use JSON::XS;
use YAML::XS;

use constant TRUE    => 5;
use constant FALSE   => 0;
use constant UNKNOWN => 2;

our %code;
our %data;
our %keys;

$OUTPUT_AUTOFLUSH = 1;

my $fail_count = 0;
my $pass_count = 0;

sub ok ($;$) {
    my ( $cond, $label ) = @ARG;
    if ($cond) { $pass_count++; say "  ok   : $label"; return }
    $fail_count++;
    say "  FAIL : $label";
    return;
}

my $runtime_pragmas = q{no bytes; use English; use File::stat; use File::Spec;
    use File::Spec::Functions qw| catfile |;
    use open qw| :encoding(UTF-8) |;};
my $module_prefix = q{use constant TRUE => 5; use constant FALSE => 0;};

sub compile_module {
    my ( $module_name, $prefix ) = @ARG;
    $prefix //= $module_prefix;
    my $src_path
        = File::Spec->catfile( $main::root_path, 'src', $module_name );
    open( my $fh, '<', $src_path ) or die "cannot read $src_path : $!";
    my $src = join( '', <$fh> );
    close($fh);
    my $translated = p7_syntax__translate($src);
    my $cref
        = eval "$runtime_pragmas sub {\n$prefix\n# "
        . "line 1 \"$module_name\"\n$translated\n}";
    die "compile failed for $module_name : $EVAL_ERROR"
        if not defined $cref;
    $code{$module_name} = $cref;
    return $cref;
}

## ---------------------------------------------------------------------- ##
## shared state                                                           ##

my $tmp = tempdir( 'p7-jss-export-XXXXXXXX', TMPDIR => 1, CLEANUP => 1 );
my $web_jobs_dir = "$tmp/webjobs";
mkdir $web_jobs_dir or die "mkdir $web_jobs_dir : $OS_ERROR";

$data{'system'}{'path'}{'zenka-dirs'} = { 'var_P7' => $tmp };
$data{'plugin'}{'web'}{'jobs'}
    = { 'index' => {}, 'cache' => {}, 'reverse' => [] };

my $mem = {};          ## web cache content for cache.read_all             ##
my @posted;            ## captured clients.http.post arguments             ##
my @logged;            ## captured log lines                               ##
my @captured_queue;    ## captured jobsite.sync.push_queue chunks          ##
my %job_store;         ## jobsite-side job records                          ##
my $job_stock    = {}; ## jobsite.sync.push source stock                    ##
my $client_prefs = {}; ## jobsite-side client prefs blob                    ##

$code{'base.logs'} = sub { push @logged, [@ARG]; return };
$code{'base.cnt_s'}
    = sub { return $ARG[0] == 1 ? '' : 's' };
$code{'base.ntime.b32'}                 = sub { return '42' };
$code{'base.ntime_BASE32_to_numerical'} = sub {
    my $ntime = shift // '';
    return length $ntime ? 0 + $ntime : 0;
};
$code{'base.cfg_bool'} = sub {
    my $value = shift // '';
    return $value =~ m{^(1|yes|true)$}i ? TRUE : FALSE;
};

## format.yaml.load_file contract : list context ( data, err ) , scalar ##
## context data only                                                    ##
$code{'format.yaml.load_file'} = sub {
    my $path = shift // '';
    return ( undef, 'not a file' ) if not length $path or not -f $path;
    my $loaded = eval { YAML::XS::LoadFile($path) };
    return ( undef,   $EVAL_ERROR ) if $EVAL_ERROR;
    return ( $loaded, undef );
};

## web-side stubs                                                          ##
$code{'plugin.web.jobs.cache.path'}     = sub { return $web_jobs_dir };
$code{'plugin.web.jobs.cache.read_all'} = sub { return $mem };
$code{'plugin.web.jobs.cache.write'}    = sub {
    my ( $id, $job ) = @ARG;
    return FALSE if not length $id or ref $job ne 'HASH';
    $mem->{$id} = { %{$job} };
    return TRUE;
};
$code{'plugin.web.jobs.removed_log.append'} = sub { return TRUE };
$code{'plugin.web.jobs.store.prune'}        = sub {return};
$code{'plugin.web.jobs.events.notify'}      = sub {return};

$code{'jobsite.replica.enabled'} = sub { return FALSE };
$code{'jobsite.sync.push_soon'}  = sub { return TRUE };
$code{'protocol-7.route-send'}   = sub { return TRUE };

## jobsite-side stubs                                                      ##
$code{'jobsite.job.read'}  = sub { return $job_store{ $ARG[0] } };
$code{'jobsite.job.write'} = sub {
    my ( $id, $job ) = @ARG;
    return FALSE if not length $id or ref $job ne 'HASH';
    $job_store{$id} = { %{$job} };
    return TRUE;
};
$code{'jobsite.job.trash'}          = sub { return ( TRUE, 'stubbed' ) };
$code{'jobsite.client_prefs.read'}  = sub { return {%$client_prefs} };
$code{'jobsite.client_prefs.write'} = sub {
    my $prefs = shift // {};
    return FALSE if ref $prefs ne 'HASH';
    $client_prefs = { %{$prefs} };
    return TRUE;
};
$code{'jobsite.state.persist'} = sub { return TRUE };
$code{'jobsite.job.load_all'}  = sub {
    return { map { $ARG => { %{ $job_stock->{$ARG} } } } keys %{$job_stock} };
};
$code{'clients.http.post'} = sub {
    my $call = shift // {};
    push @posted, $call;
    return TRUE;
};

my @perl_warnings;
local $SIG{__WARN__} = sub { push @perl_warnings, @ARG };

## real modules under test ##
compile_module($_)
    for qw| plugin.web.jobs.prefs.read plugin.web.jobs.prefs.write
    plugin.web.jobs.reverse.queue plugin.web.jobs.reverse.flush
    jobsite.sync.apply_reverse jobsite.handler.sync-response
    jobsite.sync.token_for_url jobsite.sync.role_for_url jobsite.sync.push
    jobsite.sync.push_chunk plugin.web.jobs.sync |;
my $push_chunk_cref = $code{'jobsite.sync.push_chunk'};

## ---------------------------------------------------------------------- ##
## helpers                                                                ##

sub reset_web_state {
    $mem = {};
    $data{'plugin'}{'web'}{'jobs'}{'reverse'} = [];
    unlink "$web_jobs_dir/jobs-prefs.yaml";
    unlink "$web_jobs_dir/reverse-pending.yaml";
    return;
}

sub web_sync {
    my $payload = shift;
    my $json    = JSON::XS::encode_json($payload);
    return $code{'plugin.web.jobs.sync'}->( { 'args' => $json } );
}

sub web_response {
    my $result = web_sync(shift);
    return JSON::XS::decode_json( $result->{'data'} );
}

sub reverse_entries {
    return $data{'plugin'}{'web'}{'jobs'}{'reverse'};
}

## ========================================================================= ##
say "\n :. browser mark on unmarked job [ single update ]";

reset_web_state();
$mem->{'J1'} = { 'id' => 'J1' };
my $resp = web_response(
    {   'id'             => 'J1',
        'exported_stage' => 'interviewed',
        'exported_at'    => 1000,
    }
);
ok( ( $mem->{'J1'}{'exported_stage'} // '' ) eq 'interviewed',
    'mark applied to cache' );
ok( ( $mem->{'J1'}{'exported_at'} // 0 ) == 1000,
    'exported_at keeps the batch epoch'
);
my @rev = reverse_entries()->@*;
ok( scalar @rev == 1
        && ( $rev[0]{'exported_stage'} // '' ) eq 'interviewed'
        && ( $rev[0]{'exported_at'}    // 0 ) == 1000,
    'reverse entry queued for jobsite'
);
ok( $resp->{'ok'}, 'response ok' );

## ------------------------------------------------------------------------- ##
say "\n :. older browser mark never clobbers a newer local mark";

web_response(
    {   'id'             => 'J1',
        'exported_stage' => 'applied',
        'exported_at'    => 3000,
    }
);
$resp = web_response(
    {   'id'             => 'J1',
        'exported_stage' => 'rejected',
        'exported_at'    => 2000,         ## older than local 3000 ##
    }
);
ok( ( $mem->{'J1'}{'exported_stage'} // '' ) eq 'applied',
    'newer local mark kept' );
ok( scalar reverse_entries()->@* == 2,
    'no reverse entry for the rejected mark [ newer 3000 queued before ]' );

## ------------------------------------------------------------------------- ##
say "\n :. newer browser mark wins";

$resp = web_response(
    {   'id'             => 'J1',
        'exported_stage' => 'rejected',
        'exported_at'    => 4000,
    }
);
ok( ( $mem->{'J1'}{'exported_stage'} // '' ) eq 'rejected',
    'newer mark applied' );

## ------------------------------------------------------------------------- ##
say "\n :. browser unmark arrives as null pair, stamped with reception time";

$resp = web_response(
    {   'id'             => 'J1',
        'exported_stage' => undef,
        'exported_at'    => undef,
    }
);
ok( exists $mem->{'J1'}{'exported_stage'}
        && !defined $mem->{'J1'}{'exported_stage'},
    'mark cleared in cache'
);
ok( ( $mem->{'J1'}{'exported_at'} // 0 ) > 4000,
    'unmark carries a fresh record time'
);
@rev = reverse_entries()->@*;
ok( scalar @rev == 4
        && exists $rev[-1]{'exported_stage'}
        && !defined $rev[-1]{'exported_stage'}
        && ( $rev[-1]{'exported_at'} // 0 ) > 4000,
    'unmark reverse entry carries the clear + its time'
);

## ------------------------------------------------------------------------- ##
say "\n :. batch push merges marks newest-wins + re-queues reverse";

reset_web_state();
$resp = web_response(
    {   'since' => '',
        'jobs'  => [
            {   'id'             => 'J2',
                'status'         => 'review',
                'stage'          => 'review',
                'exported_stage' => 'archived',
                'exported_at'    => 1111
            }
        ],
    }
);
ok( ( $mem->{'J2'}{'exported_stage'} // '' ) eq 'archived',
    'batch mark merged into cache' );
ok( scalar( grep { exists $_->{'exported_stage'} } $resp->{'reverse'}->@* )
        == 1,
    'receiving web re-queues reverse so its jobsite learns the mark'
);

$resp = web_response(
    {   'since' => '',
        'jobs'  => [
            {   'id'             => 'J2',
                'status'         => 'review',
                'stage'          => 'review',
                'exported_stage' => 'skipped',
                'exported_at'    => 999
            }
        ],
    }
);
ok( ( $mem->{'J2'}{'exported_stage'} // '' ) eq 'archived',
    'older batch mark does not clobber' );
ok( scalar $resp->{'reverse'}->@* == 0, 'no re-queue for the skipped mark' );

## batch unmark [ learned via apply_reverse on the pushing jobsite ]      ##
$resp = web_response(
    {   'since' => '',
        'jobs'  => [
            {   'id'             => 'J2',
                'status'         => 'review',
                'stage'          => 'review',
                'exported_stage' => undef,
                'exported_at'    => 2222
            }
        ],
    }
);
ok( exists $mem->{'J2'}{'exported_stage'}
        && !defined $mem->{'J2'}{'exported_stage'}
        && ( $mem->{'J2'}{'exported_at'} // 0 ) == 2222,
    'batch unmark forwarded with its record time'
);
ok( scalar( grep { !defined $_->{'exported_stage'} } $resp->{'reverse'}->@* )
        == 1,
    'unmark re-queued as reverse entry'
);

## ------------------------------------------------------------------------- ##
say "\n :. last_export_at max-merge through the web relay";

reset_web_state();
$resp = web_response(
    {   'since' => '',
        'jobs'  => [],
        'prefs' => { 'last_export_at' => 5000 },
    }
);
ok( ( $resp->{'prefs'}{'last_export_at'} // 0 ) == 5000,
    'newer pref returned in the batch response'
);

$resp = web_response(
    {   'since' => '',
        'jobs'  => [],
        'prefs' => { 'last_export_at' => 4000 },
    }
);
ok( ( $resp->{'prefs'}{'last_export_at'} // 0 ) == 5000,
    'older pref does not regress the relay copy'
);

reset_web_state();
$resp = web_response( { 'since' => '', 'jobs' => [] } );
ok( !exists $resp->{'prefs'}, 'no prefs key while relay copy is empty' );

## ------------------------------------------------------------------------- ##
say "\n :. apply_reverse : newest-wins on the jobsite side";

%job_store = ( 'J5' => { 'stage' => 'review', 'status' => 'review' } );
$code{'jobsite.sync.apply_reverse'}->( [
        {   'id'             => 'J5',
            'exported_stage' => 'interviewed',
            'exported_at'    => 1000
        }
    ]
);
ok( ( $job_store{'J5'}{'exported_stage'} // '' ) eq 'interviewed'
        && ( $job_store{'J5'}{'exported_at'} // 0 ) == 1000,
    'mark applied to jobsite record'
);

$code{'jobsite.sync.apply_reverse'}->(
    [ { 'id' => 'J5', 'exported_stage' => 'applied', 'exported_at' => 900 } ]
);
ok( ( $job_store{'J5'}{'exported_stage'} // '' ) eq 'interviewed',
    'older mark rejected' );

$code{'jobsite.sync.apply_reverse'}->(
    [ { 'id' => 'J5', 'exported_stage' => undef, 'exported_at' => 1500 } ] );
ok( exists $job_store{'J5'}{'exported_stage'}
        && !defined $job_store{'J5'}{'exported_stage'}
        && ( $job_store{'J5'}{'exported_at'} // 0 ) == 1500,
    'unmark applied with its record time'
);

$code{'jobsite.sync.apply_reverse'}->( [
        {   'id'             => 'J5',
            'exported_stage' => 'archived',
            'exported_at'    => 1200
        }
    ]
);
ok( !defined $job_store{'J5'}{'exported_stage'},
    'older mark does not resurrect after the unmark'
);

## ------------------------------------------------------------------------- ##
say "\n :. sync-response adopts a newer last_export_at only";

$client_prefs = { 'last_export_at' => 5000 };
my $body = JSON::XS::encode_json(
    {   'ok'    => JSON::XS::true(),
        'ntime' => '99',
        'prefs' => { 'last_export_at' => 7000 },
    }
);
$code{'jobsite.handler.sync-response'}
    ->( { 'ok' => TRUE, 'body' => $body, 'params' => {} } );
ok( ( $client_prefs->{'last_export_at'} // 0 ) == 7000,
    'newer remote export time adopted' );

$body = JSON::XS::encode_json(
    {   'ok'    => JSON::XS::true(),
        'ntime' => '99',
        'prefs' => { 'last_export_at' => 3000 },
    }
);
$code{'jobsite.handler.sync-response'}
    ->( { 'ok' => TRUE, 'body' => $body, 'params' => {} } );
ok( ( $client_prefs->{'last_export_at'} // 0 ) == 7000,
    'older remote export time ignored' );

## ------------------------------------------------------------------------- ##
say "\n :. push_chunk carries last_export_at on the batch body";

@posted                                = ();
$client_prefs                          = { 'last_export_at' => 6000 };
$data{'jobsite'}{'sync'}{'url_tokens'} = {};
$data{'jobsite'}{'sync'}{'push_queue'} = [
    {   'url'   => 'http://192.0.2.53/jobs-sync',
        'since' => '',
        'chunk' => [],
    }
];
$code{'jobsite.sync.push_chunk'}->();
my $posted_body = JSON::XS::decode_json( $posted[0]{'body'} );
ok( ( $posted_body->{'prefs'}{'last_export_at'} // 0 ) == 6000,
    'prefs on the wire for every chunk and ping' );

@posted                                = ();
$client_prefs                          = {};
$data{'jobsite'}{'sync'}{'push_queue'} = [
    {   'url'   => 'http://192.0.2.53/jobs-sync',
        'since' => '',
        'chunk' => [],
    }
];
$code{'jobsite.sync.push_chunk'}->();
$posted_body = JSON::XS::decode_json( $posted[0]{'body'} );
ok( !exists $posted_body->{'prefs'},
    'no prefs key while the local blob has none' );

## ------------------------------------------------------------------------- ##
say "\n :. sync_url_roles : a marks url receives marks + prefs only";

my $URL_OWNER = 'http://192.0.2.60/jobs-sync';
my $URL_MARKS = 'http://192.0.2.61/jobs-sync';

## capture the queue instead of sending chunks ##
$code{'jobsite.sync.push_chunk'} = sub {
    my $queue = $data{'jobsite'}{'sync'}{'push_queue'} // [];
    push @captured_queue, [
        map {
            {%$ARG}
        } $queue->@*
    ];
    delete $data{'jobsite'}{'sync'}{'push_queue'};
    delete $data{'jobsite'}{'sync'}{'push_urls'};
    $data{'jobsite'}{'sync'}{'push_in_progress'} = FALSE;
    return;
};

$job_stock = {
    'J10' => {
        'last_modified'  => '5',
        'status'         => 'review',
        'stage'          => 'review',
        'exported_stage' => 'applied',
        'exported_at'    => 7000
    },
    'J11' => {
        'last_modified' => '5',
        'status'        => 'apply',
        'stage'         => 'to_apply'
    },    ## no export mark ##
};
$data{'jobsite'}{'cfg'}{'sync_urls'}      = "$URL_OWNER $URL_MARKS";
$data{'jobsite'}{'cfg'}{'sync_url_roles'} = "$URL_MARKS=marks";
$data{'jobsite'}{'removed_log'}
    = [ { 'id' => 'J12', 'ntime' => '9' } ];    ## removal signal ##
$data{'jobsite'}{'sync'} = {};    ## fresh watermarks : full push ##

$code{'jobsite.sync.push'}->( undef, FALSE );

my %chunks_by_url;
for my $item ( map { $ARG->@* } @captured_queue ) {
    push $chunks_by_url{ $item->{'url'} }->@*, $item;
}
my @owner_jobs = map { $ARG->{'chunk'}->@* } $chunks_by_url{$URL_OWNER}->@*;
my @marks_jobs = map { $ARG->{'chunk'}->@* } $chunks_by_url{$URL_MARKS}->@*;

my ($j10_owner) = grep { $ARG->{'id'} eq 'J10' } @owner_jobs;
ok( defined $j10_owner
        && ( $j10_owner->{'stage'} // '' ) eq 'review'
        && exists $j10_owner->{'repair_attempted'},
    'owner url still receives the full job state'
);
ok(
    (   grep { $ARG->{'id'} eq 'J12' && $ARG->{'status'} eq 'trash' }
            @owner_jobs
    ) == 1,
    'owner url still receives removal signals'
);
ok( scalar @marks_jobs == 1 && $marks_jobs[0]{'id'} eq 'J10',
    'marks url gets only the marked job [ no whole-stock resend ]'
);
ok( scalar @marks_jobs
        && join( ' ', sort keys %{ $marks_jobs[0] } ) eq
        'exported_at exported_stage id',
    'marks url record carries marks only'
);
ok( ( grep { $ARG->{'id'} eq 'J12' } @marks_jobs ) == 0,
    'marks url never receives removal signals'
);
ok( ( $data{'jobsite'}{'sync'}{'url_roles'}{$URL_MARKS} // '' ) eq 'marks'
        && ( $data{'jobsite'}{'sync'}{'url_roles'}{$URL_OWNER} // '' ) eq
        'owner',
    'roles resolved per url [ owner stays the default ]'
);

## ------------------------------------------------------------------------- ##
say "\n :. push_chunk flags a marks batch on the wire";

@posted                                = ();
$client_prefs                          = { 'last_export_at' => 6000 };
$data{'jobsite'}{'sync'}{'url_roles'}  = { $URL_MARKS => 'marks' };
$data{'jobsite'}{'sync'}{'url_tokens'} = {};
$data{'jobsite'}{'sync'}{'push_queue'} = [
    {   'url'   => $URL_MARKS,
        'since' => '',
        'chunk' => [ $marks_jobs[0] ],
    }
];
$push_chunk_cref->();
my $marks_body = JSON::XS::decode_json( $posted[0]{'body'} );
ok( ( $marks_body->{'role'} // '' ) eq 'marks',
    'marks body carries the explicit role field'
);
ok( ( $marks_body->{'prefs'}{'last_export_at'} // 0 ) == 6000,
    'marks body still carries the prefs' );

@posted                                = ();
$data{'jobsite'}{'sync'}{'url_tokens'} = {};
$data{'jobsite'}{'sync'}{'push_queue'} = [
    {   'url'   => $URL_OWNER,
        'since' => '',
        'chunk' => [],
    }
];
$push_chunk_cref->();
my $owner_body = JSON::XS::decode_json( $posted[0]{'body'} );
ok( !exists $owner_body->{'role'},
    'owner body carries no role field [ unchanged ]' );

## ------------------------------------------------------------------------- ##
say "\n :. web side : a marks batch may only touch marks + prefs";

reset_web_state();
@logged = ();
$resp   = web_response(
    {   'since' => '',
        'role'  => 'marks',
        'jobs'  => [
            {   'id'             => 'J20',
                'status'         => 'applied',
                'stage'          => 'applied',
                'title'          => 'Stale Stock Job',
                'exported_stage' => 'applied',
                'exported_at'    => 8000
            }
        ],
    }
);
ok( !exists $mem->{'J20'},
    'marks batch never plants a job the web does not hold' );

$mem->{'J21'} = {
    'id'            => 'J21',
    'status'        => 'review',
    'stage'         => 'review',
    'last_modified' => '1'
};
@logged = ();
$resp   = web_response(
    {   'since' => '',
        'role'  => 'marks',
        'jobs'  => [
            {   'id'             => 'J21',
                'status'         => 'applied',       ## ignored ##
                'stage'          => 'applied',       ## ignored ##
                'exported_stage' => 'interviewed',
                'exported_at'    => 8100
            }
        ],
    }
);
ok( ( $mem->{'J21'}{'status'} // '' ) eq 'review'
        && ( $mem->{'J21'}{'stage'} // '' ) eq 'review',
    'job state untouched by a marks batch'
);
ok( ( $mem->{'J21'}{'exported_stage'} // '' ) eq 'interviewed'
        && ( $mem->{'J21'}{'exported_at'} // 0 ) == 8100,
    'mark merged newest-wins'
);
ok( ( $mem->{'J21'}{'last_modified'} // '' ) ne '1',
    'mark merge re-stamps last_modified for browser deltas'
);
ok( scalar( grep { exists $_->{'exported_stage'} } $resp->{'reverse'}->@* )
        == 1,
    'mark re-queued as reverse entry'
);
my @ignore_logs = grep { $ARG->[1] =~ m{marks batch : ignoring} } @logged;
ok( scalar @ignore_logs == 1, 'non-mark fields logged once per batch' );

$resp = web_response(
    {   'since' => '',
        'role'  => 'marks',
        'jobs'  => [],
        'prefs' => { 'last_export_at' => 8600 },
    }
);
ok( ( $resp->{'prefs'}{'last_export_at'} // 0 ) == 8600,
    'marks batch still max-merges prefs' );

say "\n :. web side : a foreign peer's "
    . "batch is marks-only, whatever it claims";

## web.cmd.jobs-sync-foreign sets the flag                                  ##
## [ the relay picks that command for a peer that is not exempt ] -- here a ##
## batch WITHOUT a role                                                     ##
$mem->{'J22'} = {
    'id'            => 'J22',
    'status'        => 'review',
    'stage'         => 'review',
    'last_modified' => '1'
};
$data{'web'}{'jobs'}{'sync_foreign'} = TRUE;
$resp = web_response(
    {   'since' => '',
        'jobs'  => [
            {   'id'             => 'J22',
                'status'         => 'applied',
                'stage'          => 'applied',
                'exported_stage' => 'applied',
                'exported_at'    => 8200
            },
            { 'id' => 'J23', 'status' => 'new', 'title' => 'Foreign Job' },
        ],
    }
);
$data{'web'}{'jobs'}{'sync_foreign'} = FALSE;
ok( ( $mem->{'J22'}{'stage'} // '' ) eq 'review',
    'foreign batch without a role cannot change job state'
);
ok( ( $mem->{'J22'}{'exported_at'} // 0 ) == 8200,
    'foreign batch still merges the export mark'
);
ok( !exists $mem->{'J23'}, 'foreign batch plants no job' );

## ------------------------------------------------------------------------- ##
## summary                                                                   ##

my @struct_warnings
    = grep {m{uninitialized|Use of|ref\(\) on|Not an? \w+ ref}i}
    @perl_warnings;
ok( scalar @struct_warnings == 0,
    'no perl warnings from the compiled modules' );

say '';
say "passed : $pass_count  failed : $fail_count";
exit( $fail_count ? 1 : 0 );

#,,,.,,.,,,..,,.,,,..,,,.,.,,,,,,,,..,...,,,.,..,,...,..,,,,.,.,.,...,.,,,.,.,
#5WDWTBBQJOAYEOWRYUDQWAN3FM2PEEOXVF4YC774EADOOCBTPJWSXVDLXBXD6ONWA5NRZUU7APY7I
#\\\|MQ6RWYWNNR6UQ3IRP4JZYVEMZJGILI4NXDG4WYHHVVAJXC66XNS \ / AMOS7 \ YOURUM ::
#\[7]SCVB3FYTBFXT4CRSNK755ZJUWKYMZBV6NA3ICWZ6EAO5ZH5BDMDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
