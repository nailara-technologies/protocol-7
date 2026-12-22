#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;

# test script for host-edit's local record source [ lane B1 of
# data/md/design/HOST-SETUP.md ] : compiles the real host-edit.record.*
# and host-edit.source.* modules and drives them with stubs -- the record
# store is a File::Temp dir behind a stubbed base.path.resolve_keywords,
# the pin store a second temp dir behind a stubbed crypt.C25519.key_vars,
# and event.add_timer is a stub queue that PROVES the deferred-reply
# contract [ a 0 s timer, never an inline call ].  no zenka started, no
# network, no real record dirs touched.

use File::Spec;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;
use File::Path qw| make_path |;
use JSON::XS;
use POSIX ();    ## loaded in every zenka : POSIX::strftime in modules ##

use constant TRUE    => 5;
use constant FALSE   => 0;
use constant UNKNOWN => 2;

our %code;
our %data;
our %keys;

my $fail_count = 0;
my $pass_count = 0;

sub ok ($;$) {
    my ( $cond, $label ) = @ARG;
    if ($cond) { $pass_count++; say "  ok   : $label"; return }
    $fail_count++;
    say "  FAIL : $label";
    return;
}

##[ module loader ]###########################################################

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

my $runtime_pragmas
    = q{no bytes; use File::stat; use File::Spec::Functions qw| canonpath catfile catdir |;}
    . q{ use open qw| :encoding(UTF-8) |;};

sub compile_module {
    my ( $module_name, $prefix ) = @ARG;
    $prefix //= '';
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

sub register_stub {
    my ( $name, $cref ) = @ARG;
    $code{$name} = $cref;
    return;
}

##[ stubbed environment ]#####################################################

my $var_dir
    = tempdir( 'host-edit-var-XXXXXXXX', TMPDIR => TRUE, CLEANUP => 1 );
my $n_dir = tempdir( 'host-edit-n-XXXXXXXX', TMPDIR => TRUE, CLEANUP => 1 );
my $hosts_dir   = File::Spec->catdir( $var_dir, qw| hosts | );
my $servers_dir = File::Spec->catdir( $n_dir,   qw| remote-keys servers | );
my $owners_dir  = File::Spec->catdir( $n_dir,   qw| remote-keys owners | );

register_stub( 'base.logs',            sub { return TRUE } );
register_stub( 'base.str.os_err',      sub { return $OS_ERROR } );
register_stub( 'base.str.eval_error',  sub { return $EVAL_ERROR } );
register_stub( 'base.buffer.add_line', sub { return TRUE } );
register_stub( 'base.ntime',           sub { return time } );
register_stub( 'base.sort',            sub { return sort @_ } );
register_stub(
    'base.prng.chars-anum',
    sub {
        my $len = shift;
        join '', map { chr( 97 + int rand 26 ) } 1 .. $len;
    }
);
register_stub(
    'base.path.resolve_keywords',
    sub {
        my $path = shift // '';
        $path =~ s|^\[VAR_P7\]|$var_dir|;
        return $path;
    }
);
register_stub( 'crypt.C25519.key_vars',
    sub { return { qw| known_hosts_dir |, $servers_dir } } );

## the deferred-reply proof : senders must register a 0 s timer whose callback
## alone delivers the reply -- an inline call would defeat the engine's async
## contract and would be visible here as a delivery made before the drain
my @timer_queue;

register_stub(
    'event.add_timer',
    sub {
        my $params = shift;
        push @timer_queue, $params;
        return bless {}, 'FakeTimer';
    }
);

sub drain_timers {
    my @replies;
    while ( my $params = shift @timer_queue ) {
        die 'deferred reply is not a 0 s timer'
            if not defined $params->{'after'}
            or $params->{'after'} != 0;
        push @replies, $params;
    }
    return @replies;
}

sub deliver_timers {
    my @queue = @_ ? @_ : drain_timers();
    my @fired;
    foreach my $params (@queue) {
        die 'deferred reply is not a 0 s timer'
            if not defined $params->{'after'}
            or $params->{'after'} != 0;
        push @fired, $params->{'cb'}->();
    }
    return @fired;
}

## reply handlers : plain subs registered under their engine names
my @reply_log;

sub make_collector {
    my $label = shift;
    register_stub(
        $label,
        sub {
            my ($info) = @ARG;
            push @reply_log, [ $label, $info ];
            return TRUE;
        }
    );
    return $label;
}

my $collector = make_collector('test.reply_handler');

$data{'form'}{'source'}   = { qw| not_found_fmt |, q{host '%s' not found} };
$data{'form'}{'cube_sid'} = 42;

compile_module('host-edit.record.name_valid');
compile_module('host-edit.record.path');
compile_module('host-edit.record.read');
compile_module('host-edit.record.write');
compile_module('host-edit.record.field_names');
compile_module('host-edit.record.name_is_host');
compile_module('host-edit.record.default_fields');
compile_module('host-edit.record.exit_check');
compile_module('host-edit.record.exit_candidates');
compile_module('host-edit.trust.pin_state');
compile_module('base.file.all_files');
$code{'file.all_files'} = $code{'base.file.all_files'};
compile_module('format.json.encode');
compile_module('format.json.decode');
compile_module('base.format.inline-nested.encode');
compile_module('base.format.inline-nested.decode');
$code{'format.inline-nested.encode'}
    = $code{'base.format.inline-nested.encode'};
$code{'format.inline-nested.decode'}
    = $code{'base.format.inline-nested.decode'};
compile_module('host-edit.record.encode');
compile_module('host-edit.record.decode');
compile_module('format.yaml.dump_str');
register_stub(
    'format.yaml.dump_str_fn',
    sub {
        my ($payload) = @ARG;
        ## capture the payload for shape assertions, emit a marker the reply
        ## handler sees as data
        $data{'test'}{'yaml_payload'} = $payload;
        return "YAML_STUB\n";
    }
);
$data{'format'}{'yaml'}{'dump_str_fn'} = $code{'format.yaml.dump_str_fn'};
compile_module('host-edit.source.value_get');
compile_module('host-edit.source.value_all');
compile_module('host-edit.source.value_set');
compile_module('host-edit.source.create_default');
compile_module('host-edit.source.field_options');
compile_module('host-edit.source.secret_hold');
compile_module('host-edit.source.secret_release');

##[ the name rule ]###########################################################

say ': name rule';

my $name_valid = $code{'host-edit.record.name_valid'};

ok( $name_valid->('zz-test'),   'zz-test is a valid host name' );
ok( $name_valid->('a'),         'single char name is valid' );
ok( $name_valid->( 'a' x 63 ),  '63 chars is valid [ the {0,62} ceiling ]' );
ok( !$name_valid->(''),         'empty name is invalid' );
ok( !$name_valid->('Abc'),      'uppercase is invalid' );
ok( !$name_valid->('-lead'),    'leading dash is invalid' );
ok( !$name_valid->('.lead'),    'leading dot is invalid' );
ok( !$name_valid->('x/y'),      'path separator is invalid' );
ok( !$name_valid->( 'a' x 64 ), '64 chars is invalid' );
ok( !defined $code{'host-edit.record.path'}->('x/y'),
    'path returns undef for an invalid name'
);

## a record named after its host : the name is also its default address ##
my $name_is_host = $code{'host-edit.record.name_is_host'};
ok( $name_is_host->('host-a.example.net'),
    'dotted host name counts as a host'
);
ok( !$name_is_host->('zz-test'),     'undotted label is not a host' );
ok( !$name_is_host->('a_b.example'), "'_' is not a host-name character" );
ok( !$name_is_host->('a-.example'),  'label ending in a dash is not a host' );
ok( !$name_is_host->('example.'),    'trailing dot is not a host' );

my $default_fields = $code{'host-edit.record.default_fields'};
ok( join( q{,}, @{ $default_fields->('host-a.example.net')->{'addresses'} } )
        eq 'host-a.example.net',
    'default_fields prefills a host-named record with its name as address'
);
ok( !@{ $default_fields->('zz-test')->{'addresses'} },
    'default_fields leaves addresses empty for an undotted label'
);

##[ create_default : deferred reply + on-disk shape ]#########################

say ': create_default';

$code{'host-edit.source.create_default'}->( 'zz-test', $collector );

my @pending = drain_timers();
ok( scalar @pending == 1,
    'create_default registered exactly one deferred reply' );
ok( scalar @reply_log == 0, 'no reply was delivered inline' );

deliver_timers(@pending);
ok( scalar @reply_log == 1, 'the reply arrived through the timer' );
my $info = $reply_log[0][1];
ok( uc( $info->{'cmd'} ) eq qw| TRUE |, 'create_default replied TRUE' );

my $record_path = File::Spec->catfile( $hosts_dir, qw| zz-test.p7 | );
ok( -f $record_path, 'zz-test.p7 exists under the hosts dir' );
ok( ( File::stat::stat($record_path)->mode & 07777 ) == 0640,
    'record file mode is 0640 [ group : link supervisor ]'
);
my @leftover_tmp
    = ( glob("$hosts_dir/.*.tmp.*"), glob("$hosts_dir/*.tmp.*") );
ok( scalar @leftover_tmp == 0,
    'no temp file left behind [ temp + rename completed ]' );

my $json = do {
    open( my $fh, '<', $record_path ) or die $!;
    local $INPUT_RECORD_SEPARATOR = undef;
    <$fh>;
};
my $envelope = $code{'host-edit.record.decode'}->($json);
ok( ( ref $envelope eq qw| HASH | and $envelope->{'name'} eq 'zz-test' ),
    'envelope carries the record name' );
ok(
    (           $envelope->{'fields'}{'name'} eq 'zz-test'
            and $envelope->{'fields'}{'transports'}->[0] eq 'tcp'
    ),
    'default fields seeded [ name + tcp transport ]'
);
my $created = $envelope->{'created'};

## refuses to overwrite an existing record
$code{'host-edit.source.create_default'}->( 'zz-test', $collector );
deliver_timers();
$info = $reply_log[-1][1];
ok(
    (   uc( $info->{'cmd'} ) eq qw| FALSE |
            and $info->{'call_args'}{'args'} eq
            "host 'zz-test' record exists already"
    ),
    'create_default refuses an existing record'
);

##[ value_get : not-found wording + trust columns never stored ]##############

say ': value_get';

$code{'host-edit.source.value_get'}->( 'no-such', $collector );
deliver_timers();
$info = $reply_log[-1][1];
ok(
    (   uc( $info->{'cmd'} ) eq qw| FALSE |
            and $info->{'call_args'}{'args'} eq "host 'no-such' not found"
    ),
    'missing record replies the source not_found_fmt wording'
);

$code{'host-edit.source.value_get'}->( 'zz-test', $collector );
deliver_timers();
$info = $reply_log[-1][1];
ok(
    (   uc( $info->{'cmd'} ) eq qw| SIZE |
            and $info->{'data'} eq "YAML_STUB\n"
    ),
    'value_get replied SIZE with the yaml payload in data'
);
my $payload = $data{'test'}{'yaml_payload'};
ok( ( ref $payload eq qw| HASH | and ref $payload->{'fields'} eq qw| HASH | ),
    'payload is the record envelope the engine parses'
);
ok(
    (           $payload->{'fields'}{'trust'} eq q{not contacted yet}
            and $payload->{'fields'}{'owner_trust'} eq q{no owner configured}
    ),
    'no pin + no owner renders not-contacted-yet columns'
);

$json = do {
    open( my $fh, '<', $record_path ) or die $!;
    local $INPUT_RECORD_SEPARATOR = undef;
    <$fh>;
};
$envelope = $code{'host-edit.record.decode'}->($json);
ok(
    (           not exists $envelope->{'fields'}{'trust'}
            and not exists $envelope->{'fields'}{'owner_trust'}
    ),
    'trust columns were display-only : nothing extra stored'
);

##[ value_set : re-filter + created preserved + deferred reply ]##############

say ': value_set';

my $fields_in = {
    qw| name |       => 'ignored-label',
    qw| addresses |  => ['127.0.0.1:42'],
    qw| ssh |        => 'test@127.0.0.1',
    qw| ssh_port |   => '42',
    qw| transports | => [qw| tcp ssh:plain |],
    qw| owner |      => 'test-owner',
    qw| roles |      => [qw| peer |],
    qw| trust |      => 'forged display column',
    qw| extra |      => 'not in the vocabulary',
};
my $json_in = JSON::XS->new->encode($fields_in);

$code{'host-edit.source.value_set'}->( 'zz-test', $json_in, $collector );
@pending = drain_timers();
ok( scalar @pending == 1, 'value_set registered one deferred reply' );
deliver_timers(@pending);
$info = $reply_log[-1][1];
ok(
    (   uc( $info->{'cmd'} ) eq qw| TRUE |
            and $info->{'call_args'}{'args'} eq "host 'zz-test' stored"
    ),
    'value_set replied TRUE with the stored wording'
);

$json = do {
    open( my $fh, '<', $record_path ) or die $!;
    local $INPUT_RECORD_SEPARATOR = undef;
    <$fh>;
};
$envelope = $code{'host-edit.record.decode'}->($json);
ok(
    (           $envelope->{'fields'}{'addresses'}->[0] eq '127.0.0.1:42'
            and $envelope->{'fields'}{'transports'}->[1] eq 'ssh:plain'
    ),
    'lists round-tripped through the write'
);
ok(
    (           not exists $envelope->{'fields'}{'trust'}
            and not exists $envelope->{'fields'}{'extra'}
    ),
    'value_set re-filtered unknown + trust keys out'
);
ok( $envelope->{'fields'}{'name'} eq 'zz-test',
    'the record name stayed authoritative'
);
ok( $envelope->{'created'} == $created,
    'created timestamp preserved across the update' );
ok( ( File::stat::stat($record_path)->mode & 07777 ) == 0640,
    'update kept the 0640 mode' );
my @leftover_upd = glob("$hosts_dir/*.tmp.*");
ok( scalar @leftover_upd == 0, 'no temp file left behind after the update' );

$code{'host-edit.source.value_set'}->( 'Bad Name', $json_in, $collector );
deliver_timers();
$info = $reply_log[-1][1];
ok( uc( $info->{'cmd'} ) eq qw| FALSE |,
    'value_set rejects an invalid name' );

##[ trust columns read the client pin store ]#################################

say ': trust columns';

File::Path::make_path( $servers_dir, $owners_dir );
my $key_id = 'A' x 77;
{
    my $pin_path
        = File::Spec->catfile( $servers_dir, qw| 127.0.0.1_42.public | );
    open( my $fh, '>', $pin_path ) or die $!;
    print {$fh} join( qq|\n|, $key_id, 'test-leaf.cube', '424242' );
    close($fh);
}
my $owner_pin_path
    = File::Spec->catfile( $owners_dir, qw| test-owner.public | );
{
    open( my $ofh, '>', $owner_pin_path ) or die $!;
    close($ofh);
}

$code{'host-edit.source.value_get'}->( 'zz-test', $collector );
deliver_timers();
$payload = $data{'test'}{'yaml_payload'};

ok( $payload->{'fields'}{'trust'} eq sprintf(
        q{key %s · %s · certified %s},
        'AAAAAAA', 'test-leaf.cube', '1970-01-05'
    ),
    'trust column shows label + leaf + the certified date [ since ]'
);
ok( $payload->{'fields'}{'owner_trust'} eq 'owner pin test-owner present',
    'owner pin presence detected' );

## the RECORD's pin wins over another host's pin at the same address ##
## [ p-7-r -host names a tunnelled pin after the record ]            ##
{
    my $record_pin
        = File::Spec->catfile( $servers_dir, qw| zz-test_42.public | );
    open( my $fh, '>', $record_pin ) or die $!;
    print {$fh} join( qq|\n|, 'B' x 77, 'zz-test.cube', '7' );
    close($fh);
    $code{'host-edit.source.value_get'}->( 'zz-test', $collector );
    deliver_timers();
    $payload = $data{'test'}{'yaml_payload'};
    ok( $payload->{'fields'}{'trust'} eq sprintf(
            q{key %s · %s · certified %s},
            'BBBBBBB', 'zz-test.cube', '1970-01-01'
        ),
        'record pin [ zz-test_42 ] wins over the address pin [ 127.0.0.1_42 ]'
    );

    ## a first-contact pin has since 0 : no owner statement, no date shown ##
    open( $fh, '>', $record_pin ) or die $!;
    print {$fh} join( qq|\n|, 'C' x 77, 'zz-test.cube', '0' );
    close($fh);
    $code{'host-edit.source.value_get'}->( 'zz-test', $collector );
    deliver_timers();
    $payload = $data{'test'}{'yaml_payload'};
    ok( $payload->{'fields'}{'trust'} eq q{key CCCCCCC · zz-test.cube},
        'since 0 [ first contact ] : no date in the trust column'
    );
    unlink $record_pin;
}

unlink File::Spec->catfile( $servers_dir, qw| 127.0.0.1_42.public | );
$code{'host-edit.source.value_get'}->( 'zz-test', $collector );
deliver_timers();
$payload = $data{'test'}{'yaml_payload'};
ok( $payload->{'fields'}{'trust'} eq q{not contacted yet},
    'pin removed -> not contacted yet again' );

##[ exit fields : role exit records ]#########################################

say ': exit fields';

my $exit_check = $code{'host-edit.record.exit_check'};

ok( $exit_check->( {} ) eq '', 'a record without the exit fields is valid' );
ok( $exit_check->( { qw| range_class | => '', qw| region | => '' } ) eq '',
    'empty exit fields are valid [ unset ]' );
ok( $exit_check->(
        {   qw| range_class |    => 'provider-a',
            qw| region |         => 'de-by',
            qw| traffic_budget | => '1 TB reset 1'
        }
    ) eq '',
    'a full exit statement is valid'
);
ok( $exit_check->( { qw| traffic_budget | => 'unlimited' } ) eq '',
    'unlimited is a valid budget' );
ok( $exit_check->( { qw| region | => 'us' } ) eq '', 'two letter region' );

foreach my $bad (
    [ qw| range_class |,    'Provider A' ],
    [ qw| range_class |,    '-lead' ],
    [ qw| region |,         'usa' ],
    [ qw| region |,         'US' ],
    [ qw| traffic_budget |, '1 TB reset 32' ],
    [ qw| traffic_budget |, 'lots' ],
    [ qw| traffic_budget |, '1 XB' ],
    [ qw| traffic_budget |, '500' ],
    [ qw| region |,         ['us'] ],
) {
    ok( length $exit_check->( { $bad->[0] => $bad->[1] } ),
        sprintf 'refused : %s %s',
        $bad->[0], ref $bad->[1] ? 'list' : "'$bad->[1]'"
    );
}

my %names = map { $ARG => TRUE } $code{'host-edit.record.field_names'}->();
ok(
    (           $names{'range_class'}
            and $names{'region'}
            and $names{'traffic_budget'}
    ),
    'field_names carries the three exit fields'
);
my $fresh = $default_fields->('exit-a.example.net');
ok( ( $fresh->{'range_class'} eq '' and $fresh->{'traffic_budget'} eq '' ),
    'default_fields starts the exit fields empty' );

## value_set : stored, survives a read, refuses a bad value without a write
my $exit_in = JSON::XS->new->encode(
    {   qw| roles |          => [qw| exit |],
        qw| addresses |      => ['192.0.2.7'],
        qw| range_class |    => 'provider-a',
        qw| region |         => 'de',
        qw| traffic_budget | => 'unlimited'
    }
);
$code{'host-edit.source.value_set'}->( 'exit-a', $exit_in, $collector );
deliver_timers();
ok( uc( $reply_log[-1][1]{'cmd'} ) eq qw| TRUE |, 'exit record stored' );
my $exit_record = $code{'host-edit.record.read'}->('exit-a');
ok(
    (           $exit_record->{'fields'}{'range_class'} eq 'provider-a'
            and $exit_record->{'fields'}{'region'} eq 'de'
            and $exit_record->{'fields'}{'traffic_budget'} eq 'unlimited'
            and $exit_record->{'fields'}{'roles'}[0] eq 'exit'
    ),
    'exit fields survive a write and a read'
);

$code{'host-edit.source.value_set'}->(
    'exit-a', JSON::XS->new->encode( { qw| region | => 'germany' } ),
    $collector
);
deliver_timers();
$info = $reply_log[-1][1];
ok(
    (   uc( $info->{'cmd'} ) eq qw| FALSE |
            and $info->{'data'} =~ m|invalid region 'germany'|
    ),
    'value_set refuses a bad region and names it'
);
$exit_record = $code{'host-edit.record.read'}->('exit-a');
ok( $exit_record->{'fields'}{'region'} eq 'de',
    'a refused value_set leaves the stored record unchanged' );

## an old record written without the fields still reads and rewrites
$code{'host-edit.source.value_set'}->(
    'old-plain',
    JSON::XS->new->encode( { qw| addresses | => ['192.0.2.9'] } ), $collector
);
deliver_timers();
ok( uc( $reply_log[-1][1]{'cmd'} ) eq qw| TRUE |,
    'a record without the exit fields is still accepted'
);

## detection offers, never writes
$code{'host-edit.source.value_set'}->(
    'exit-b',
    JSON::XS->new->encode(
        {   qw| roles |     => [qw| exit |],
            qw| addresses | => ['192.0.2.8'],
            qw| region |    => 'us'
        }
    ),
    $collector
);
deliver_timers();
my $b_before = do {
    open( my $fh, '<', File::Spec->catfile( $hosts_dir, qw| exit-b.p7 | ) )
        or die $!;
    local $INPUT_RECORD_SEPARATOR = undef;
    <$fh>;
};
my @offers = $code{'host-edit.record.exit_candidates'}
    ->( 'exit-b', { qw| addresses | => { qw| 192.0.2.8 | => 'as64500' } } );
my %by_source = map { $ARG->{'source'} => $ARG } @offers;
ok( $by_source{'detected as64500'}{'value'} eq 'as64500',
    'detection offers the detected label with its source'
);
ok(
    (   grep {
                    $ARG->{'source'} eq 'record exit-a'
                and $ARG->{'field'} eq 'range_class'
        } @offers
    ),
    'the class of another record is offered'
);
ok(
    (   !grep {
            $ARG->{'current'} ne ( $ARG->{'field'} eq 'region' ? 'us' : '' )
        } @offers
    ),
    'every candidate carries the value the record holds now'
);
my $b_after = do {
    open( my $fh, '<', File::Spec->catfile( $hosts_dir, qw| exit-b.p7 | ) )
        or die $!;
    local $INPUT_RECORD_SEPARATOR = undef;
    <$fh>;
};
ok( $b_before eq $b_after, 'offering candidates wrote nothing' );
ok( !( grep { $ARG->{'source'} eq 'record exit-b' } @offers ),
    'a record never offers itself' );

##[ value_all : newline-joined listing ]######################################

say ': value_all';

$code{'host-edit.source.create_default'}->( 'aa-second', $collector );
deliver_timers();
$code{'host-edit.source.value_all'}->($collector);
@pending = drain_timers();
ok( scalar @pending == 1, 'value_all registered one deferred reply' );
deliver_timers(@pending);
$info = $reply_log[-1][1];
ok(
    (   uc( $info->{'cmd'} ) eq qw| SIZE |
            and $info->{'data'} eq "aa-second\nexit-a\nexi"
            . "t-b\nold-plain\nzz-test"
    ),
    'value_all returns the sorted newline-joined names'
);

##[ field_options + secret senders ]##########################################

say ': field_options + secrets';

$code{'host-edit.source.field_options'}->($collector);
deliver_timers();
$info = $reply_log[-1][1];
my %vocabulary = map { split m|\s+| }
    grep {length} split m|\n|, $info->{'data'};
ok(
    (           uc( $info->{'cmd'} ) eq qw| SIZE |
            and $vocabulary{'addresses'} eq qw| list |
            and $vocabulary{'ssh'} eq qw| line |
            and not exists $vocabulary{'trust'}
    ),
    'vocabulary advertises shapes and never the trust columns'
);

$code{'host-edit.source.secret_hold'}->( 'n', 'AAAA', $collector );
deliver_timers();
$info = $reply_log[-1][1];
ok( $info->{'data'} =~ m|^\s*<<|,
    'secret hold replies the engine-detected not-supported failure shape' );

$code{'host-edit.source.secret_release'}->( 'n', $collector );
deliver_timers();
$info = $reply_log[-1][1];
ok( $info->{'data'} =~ m|^\s*<<|,
    'secret release replies the same failure shape' );

##[ summary ]#################################################################

say '';
if ( $fail_count == 0 ) {
    say sprintf '[ done ] %d checks, all passed', $pass_count;
    exit 0;
}
say sprintf '[ done ] %d passed, %d FAILED', $pass_count, $fail_count;
exit 1;

#,,,,,..,,...,...,.,,,.,,,..,,.,.,...,,..,,,.,..,,...,...,..,,,,.,...,.,.,,.,,
#T4B23SMJQLB5FVQJ5TBEXIR7ECGQKSHPF3GVYSAYHAJJG347K5GETG4HUM3OHDGUK3WVDDPHBYDUO
#\\\|7V2AF272G47KXLIUJ77GKXVK5SJW2AH6SXUUZTN74VINRW3VP4V \ / AMOS7 \ YOURUM ::
#\[7]QSBI4X3PWBMR6ISWY3SEJVCULRWIOKCXQXZQ3L5W2WMT5MHM7WBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
