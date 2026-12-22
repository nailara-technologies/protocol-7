#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use Cwd                   qw| abs_path |;
use FindBin               qw| $RealBin |;
use File::Temp            qw| tempdir tempfile |;
use File::Spec::Functions qw| catfile |;

use constant TRUE    => 5;
use constant FALSE   => 0;
use constant UNKNOWN => 2;

our ( %code, %data, %keys, $call, $reply );
my ( $pass, $fail ) = ( 0, 0 );
my @logs;

sub ok ($$) {
    my ( $condition, $label ) = @ARG;
    if ($condition) { $pass++; say "ok   : $label"; return }
    $fail++;
    say "FAIL : $label";
    return;
}

sub slurp ($) {
    my $path = shift;
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    return scalar <$fh>;
}

my $root;

BEGIN {
    $root
        = abs_path(
        File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir )
        );
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

my $loader = slurp( File::Spec->catfile( $root, qw| bin Protocol-7 | ) );
my ($generator)
    = $loader
    =~ m{^##\[ declared parameter validation \]#+\n(.*?)^##\[ end declared parameter validation \]}ms;
die 'loader validation region not found' if not defined $generator;
eval "use v5.32; use strict; use warnings;\n$generator\n1"
    or die "loader validation region : $EVAL_ERROR";

$data{'system'}{'conf_path'} = File::Spec->catdir( $root, 'cfg' );
p7_validation_catalog();
$code{'base.log'} = sub {
    my ( $level, $message ) = @ARG;
    push @logs, [ $level, $message ];
    return TRUE;
};
$code{'base.s_warn'} = sub { return TRUE };

sub reset_validation {
    delete $data{'base'}{'validation'}{'raised'};
    delete $data{'base'}{'validation'}{'override'};
    delete $data{'base'}{'validation'}{'declared'};
    delete $data{'base'}{'validation'}{'rule'};
    delete $data{'base'}{'validation'}{'level'};
    $data{'base'}{'validation'}{'default'} = 'cheap';
    @logs = ();
    return;
}

sub compile_source {
    my ( $name, $source, $generated ) = @_;
    my $translated = p7_syntax__translate($source);
    my $prologue   = '';
    if ( $name =~ m{\.cmd\.} ) {
        $prologue
            = q{my $call = ref $ARG[0] eq 'HASH' ? $ARG[0] : { 'args' => $ARG[0] };};
    }
    my $cref = eval "sub {\n$prologue\n$generated\n# "
        . "line 1 \"$name\"\n$translated\n}";
    die "$name compile : $EVAL_ERROR"
        if not defined $cref or length $EVAL_ERROR;
    $code{$name} = $cref;
    return $cref;
}

sub compile_declared {
    my ( $name, $declaration, $body ) = @_;
    my $source    = "## [:< ##\n\n# name = $name\n$declaration\n\n$body\n";
    my $original  = $source;
    my $generated = p7_validation_expand( $name, \$source );
    my $pending   = $data{'code'}{$name}{'validation_pending'};
    return ( undef, $pending->{'error'} ) if defined $pending->{'error'};
    ok( $source eq $original, "$name leaves signed source untouched" );
    my $cref = compile_source( $name, $source, $generated );
    delete $pending->{'code'};
    $data{'base'}{'validation'}{'declared'}{$name} = $pending;
    return ( $cref, undef );
}

sub warning_of {
    my $code    = shift;
    my $warning = '';
    local $SIG{'__WARN__'} = sub { $warning .= join '', @ARG };
    my $result = $code->();
    return ( $result, $warning );
}

say ': levels and positional contracts';
foreach my $level (qw| off cheap full |) {
    reset_validation();
    $data{'base'}{'validation'}{'default'} = $level;
    my ($validate) = compile_declared(
        'test.level',
        '# declare = path:abs-path, count:int>0, '
            . 'mode?:enum(top|center|bottom)',
        "return 'accepted';"
    );
    ok( $validate->( '/tmp', 2, 'top' ) eq 'accepted',
        "$level accepts valid input" );
    my ( $result, $warning )
        = warning_of( sub { $validate->( 'relative', 0, 'other' ) } );
    if ( $level eq 'full' ) {
        ok( !defined($result), 'full enforces lexical value rules' );
    } else {
        ok( $result eq 'accepted', "$level leaves full values dormant" );
    }
    ( $result, $warning ) = warning_of( sub { $validate->('/tmp') } );
    if ( $level eq 'off' ) {
        ok( $result eq 'accepted', 'off also leaves arity dormant' );
    } else {
        ok( !defined($result) && $warning =~ m{test\.level : arguments},
            "$level checks arity and warns for code origin"
        );
    }
    ( $result, $warning )
        = warning_of( sub { $validate->( '/tmp', 2, 'top', 'extra' ) } );
    ok( $level eq 'off' ? $result eq 'accepted' : !defined($result),
        "$level handles extra arguments by level" );
    ( $result, $warning )
        = warning_of( sub { $validate->( '/tmp', 2, [] ) } );
    ok( $level eq 'off' ? $result eq 'accepted' : !defined($result),
        "$level handles reference shape by level" );
}

reset_validation();
my ($raised)
    = compile_declared( 'test.raised',
    '# declare = path:abs-path, count:int>0 => text',
    "return '';" );
ok( $raised->( 'relative', 0 ) eq '', 'cheap accepts invalid full values' );
$data{'base'}{'validation'}{'raised'}{'test.raised'} = { 'token' => 1 };
my ( $raised_error, $raised_warning )
    = warning_of( sub { $raised->( 'relative', 1 ) } );
ok( $raised_error =~ m{test\.raised : path : expected absolute path},
    'raised cheap code runs full checks through one module flag'
);
ok( length $raised_warning, 'raised broken code warns' );
delete $data{'base'}{'validation'}{'raised'};
$data{'base'}{'validation'}{'default'} = 'full';

my $contracts = [
    [ undef => 'u', 'value:int' ],
    [ false => 'f', 'value:int' ],
    [ text  => 't', 'value:int' ],
    [ reply => 'r', 'value:int' ],
];
foreach my $entry ( @{$contracts} ) {
    my ( $contract, $suffix ) = @{$entry};
    my ($validate) = compile_declared(
        "test.contract.$suffix",
        "# declare = value:int => $contract",
        "return 'accepted';"
    );
    my ( $result, $warning ) = warning_of( sub { $validate->('bad') } );
    ok(   $contract eq 'undef' ? !defined($result)
        : $contract eq 'false' ? $result == FALSE
        : $contract eq 'text'  ? $result =~ m{test\.contract\.t : value}
        : ref $result eq 'HASH' && $result->{'mode'} eq 'false',
        "$contract failure contract"
    );
    ok( length $warning, "$contract broken internal call warns" );
}

say ': declarations, diagnostics, and shared types';
my ( undef, $unknown_error )
    = compile_declared( 'test.bad.unknown', '# declare = value:no-such-type',
    'return 1;' );
ok( $unknown_error
        =~ m{test\.bad\.unknown declaration line 4.*unknown validation type},
    'unknown type is a named compile-time declaration error'
);
my ( undef, $syntax_error )
    = compile_declared( 'test.bad.syntax', '# declare = value:int>=x',
    'return 1;' );
ok( $syntax_error =~ m{invalid numeric bound},
    'invalid constraint fails compilation'
);
my ( undef, $contract_error )
    = compile_declared( 'test.bad.contract',
    '# declare = value:int => banana',
    'return 1;' );
ok( $contract_error =~ m{unknown failure contract},
    'impossible contract fails compilation'
);
my ( undef, $paren_error )
    = compile_declared( 'test.bad.paren', '# declare = value:enum(a|b',
    'return 1;' );
ok( $paren_error =~ m{unbalanced|malformed},
    'unbalanced declaration fails compilation'
);

$data{'base'}{'validation'}{'type'}{'circular-a'}
    = { 'base' => 'circular-b' };
$data{'base'}{'validation'}{'type'}{'circular-b'}
    = { 'base' => 'circular-a' };
my ( undef, $circular_error )
    = compile_declared( 'test.bad.circular', '# declare = value:circular-a',
    'return 1;' );
ok( $circular_error =~ m{circular validation type},
    'circular native types fail compilation'
);
delete $data{'base'}{'validation'}{'type'}{'circular-a'};
delete $data{'base'}{'validation'}{'type'}{'circular-b'};

my ($user_cmd) = compile_declared(
    'test.cmd.user',
    '# declare = call(args:text[1..5], request.token:str secret) => reply',
    "return {'mode' => 'true'};"
);
@logs = ();
my $user_result
    = $user_cmd->( { 'args' => '', 'request' => { 'token' => 'visible' } } );
ok( $user_result->{'mode'} eq 'false',
    'command validation returns mode false'
);
ok( @logs == 1 && $logs[0][0] == 0, 'odd user input logs at level 0' );
ok( $user_result->{'data'} !~ m{visible} && $logs[0][1] !~ m{visible},
    'secret value is absent from reply and log' );
$user_result
    = $user_cmd->( { 'args' => 'okay', 'request' => { 'token' => [] } } );
ok( $user_result->{'data'} =~ m{\[secret\]},
    'secret shape failures are redacted'
);
$user_result = $user_cmd->( { 'args' => 'okay' } );
ok( $user_result->{'data'} =~ m{request\.token.*\[secret\]},
    'missing secret is redacted' );
$user_result
    = $user_cmd->( { 'args' => "a\x01b", 'request' => { 'token' => 'x' } } );
ok( $user_result->{'data'} =~ m{a\\x01b}, 'control characters are escaped' );
$user_result
    = $user_cmd->( { 'args' => 'abcdef', 'request' => { 'token' => 'x' } } );
ok( $user_result->{'data'} =~ m{1 to 5 characters},
    'character bounds run in full mode' );
$user_result
    = $user_cmd->( { 'args' => [], 'request' => { 'token' => 'x' } } );
ok( $user_result->{'data'} =~ m{got 'ARRAY'},
    'references are named without addresses'
);
$user_result = $user_cmd->( { 'request' => { 'token' => 'x' } } );
ok( $user_result->{'data'} =~ m{\[undef\]},
    'undefined is explicit in diagnostics'
);
my $long = 'a' x 120;
$user_result
    = $user_cmd->( { 'args' => $long, 'request' => { 'token' => 'x' } } );
ok( $user_result->{'data'} =~ m|a{55}\.\.'|,
    'diagnostic values shorten to 55 characters'
);

my ($dotted) = compile_declared(
    'test.cmd.dotted',
    '# declare = call(param.paths:abs-path[]+, param.new?:bool) => reply',
    "return {'mode' => 'true'};"
);
ok( $dotted->( { 'param' => { 'paths' => ['/tmp'], 'new' => 1 } } )->{'mode'}
        eq 'true',
    'dotted call fields and arrays accept valid values'
);
ok( $dotted->( { 'param' => { 'paths' => [] } } )->{'mode'} eq 'false',
    'nonempty array constraint is cheap' );
ok( $dotted->( { 'param' => { 'paths' => ['relative'] } } )->{'mode'} eq
        'false',
    'array elements run shared full rules'
);
ok( $dotted->( { 'param' => { 'paths' => [ '/tmp', [] ] } } )->{'data'}
        =~ m{paths\.1},
    'array diagnostic names the element'
);
ok( $dotted->( { 'param' => 'broken' } )->{'mode'} eq 'false',
    'intermediate call shape is checked' );

my ($closed)
    = compile_declared( 'test.closed',
    '# declare = fields:record!(known?:int) => text',
    "return '';" );
ok( length $closed->( { 'other' => 1 } ),
    'closed record refuses unknown keys in cheap mode' );
my ($open)
    = compile_declared( 'test.open',
    '# declare = fields:record(known?:int) => text',
    "return '';" );
ok( $open->( { 'other' => 1 } ) eq '', 'open record passes unrelated keys' );
my ($closed_hash) = compile_declared(
    'test.hash.closed',
    '# declare = hash!(known?:int) => reply',
    "return {'mode' => 'true'};"
);
ok( $closed_hash->( { 'other' => 1 } )->{'mode'} eq 'false',
    'closed hash form refuses unknown keys' );

my $tmp
    = tempdir( 'declared-validation-XXXXXXXX', TMPDIR => 1, CLEANUP => 1 );
my ( $file_fh, $file_path ) = tempfile( DIR => $tmp, UNLINK => 1 );
print {$file_fh} 'validation';
close $file_fh;
my ($vocabulary) = compile_declared(
    'test.vocabulary',
    '# declare = any:any, str:str, text:text, bool:bool, cfg:cfg-bool, '
        . 'int:int, num:num, hash:hash, array:array, code:code, '
        . 'scalar:scalar-ref, regex:regexp, path:abs-path, file:abs-file, '
        . 'dir:abs-dir, ntime:ntime, zenka:zenka-name, slot:slot-name, '
        . 'seed:cred-seed-slot, range:host-range-class, region:host-region, '
        . 'budget:host-traffic-budget, credential:credential-type, '
        . 'secret:secret',
    'return 1;'
);
my $scalar = 'x';
my $regex  = qr{x};
ok( $vocabulary->(
        [],           '',             "line\n", 1,
        'yes',        -7,             '+1.5', {},
        [],           sub {1},        \$scalar,      '(?:ok)',
        $tmp,         $file_path,     $tmp,          '123.45',
        'test-zenka', 'record.use',   'record.use',  'provider-a',
        'de-by',      '1 TB reset 1', 'oauth-token', 'hidden'
    ),
    'shared vocabulary accepts representative valid values'
);
ok( !defined(
        $vocabulary->(
            [],         '',         "bad\x01",     2,
            'maybe',    '1.2',      '1e7',         [],
            {},         'code',     'scalar',      '(',
            'relative', $tmp,       $file_path,    '1e7',
            'Upper',    'bad slot', 'missing-dot', '-bad',
            'USA',      '1 XB',     'unknown',     'hidden'
        )
    ),
    'shared vocabulary rejects representative invalid values'
);

$data{'base'}{'validation'}{'type'}{'test-endpoint'} = {
    'base'   => 'abs-path',
    'match'  => '\\A/run/protocol-7/',
    'expect' => 'test endpoint'
};
my ($derived)
    = compile_declared( 'test.derived', '# declare = path:test-endpoint',
    'return 1;' );
ok( $derived->('/run/protocol-7/socket'),
    'derived native type accepts its overlay'
);
ok( !defined( $derived->('/tmp/socket') ),
    'derived native type retains inherited rules'
);
delete $data{'base'}{'validation'}{'type'}{'test-endpoint'};

say ': undeclared loader equivalence';
foreach my $name (qw| base.cnt_s base.code.exists base.cfg_bool |) {
    my $source    = slurp( File::Spec->catfile( $root, 'src', $name ) );
    my $hooked    = $source;
    my $before    = \%data;
    my $generated = p7_validation_expand( $name, \$hooked );
    my $old_perl  = p7_syntax__translate($source);
    my $new_perl  = p7_syntax__translate($hooked) . $generated;
    ok( $generated eq '' && $old_perl eq $new_perl,
        "$name compiles to identical source through old and hooked paths" );
    my $old_cref = eval "sub {\n$old_perl\n}";
    my $new_cref = eval "sub {\n$new_perl\n}";
    ok( defined $old_cref && defined $new_cref, "$name compiles both ways" );

    if ( $name eq 'base.cnt_s' ) {
        ok( $old_cref->( 1, 2 ) eq $new_cref->( 1, 2 ),
            "$name behavior matches" );
    } elsif ( $name eq 'base.code.exists' ) {
        local $code{'test.present'} = sub {1};
        ok( $old_cref->('test.present') == $new_cref->('test.present'),
            "$name behavior matches" );
    } else {
        ok( $old_cref->('yes') == $new_cref->('yes')
                && $old_cref->('off') == $new_cref->('off'),
            "$name behavior matches"
        );
    }
}

say ': converted examples';
reset_validation();
$data{'base'}{'validation'}{'default'} = 'full';
my $host_source = slurp(
    File::Spec->catfile( $root, 'src', 'host-edit.record.exit_check' ) );
my $host_generated
    = p7_validation_expand( 'host-edit.record.exit_check', \$host_source );
my $host_check = compile_source( 'host-edit.record.exit_check', $host_source,
    $host_generated );
ok( $host_check->( { 'region' => 'de-by', 'traffic_budget' => 'unlimited' } )
        eq '',
    'host record example keeps valid legacy fields'
);
ok( $host_check->( { 'region' => '', 'other' => 'open' } ) eq '',
    'host record example keeps empty values and open records'
);
ok( length $host_check->( { 'region' => 'USA' } ),
    'host record example refuses bad region'
);
ok( length $host_check->( [] ),
    'host record example refuses non-hash input' );

$code{'cred-mesh.util.legacy_consumers'} = sub {
    return [ $_[1]->{'owner'} // () ];
};
$code{'base.ntime'}            = sub {'1.5'};
$code{'file.zenka_dir.write'}  = sub {TRUE};
$code{'base.logs'}             = sub {TRUE};
$data{'cred-mesh'}{'registry'} = {};
my $cred_source
    = slurp( File::Spec->catfile( $root, 'src', 'cred-mesh.register' ) );
my $cred_generated
    = p7_validation_expand( 'cred-mesh.register', \$cred_source );
my $cred_register
    = compile_source( 'cred-mesh.register', $cred_source, $cred_generated );
my $cred_result = $cred_register->(
    { 'slot' => 'session.test', 'type' => 'session-cookie' } );
ok( $cred_result->{'mode'} eq 'true',
    'credential example registers valid input' );
$cred_result
    = $cred_register->( { 'slot' => 'session.test', 'type' => 'invalid' } );
ok( $cred_result->{'mode'} eq 'false',
    'credential declaration owns type refusal'
);
$cred_result = $cred_register->(
    { 'slot' => 'session.test', 'sensitivity' => 'secret' } );
ok( $cred_result->{'mode'} eq 'false',
    'credential declaration owns enum refusal'
);
$cred_result = $cred_register->( [] );
ok( $cred_result->{'mode'} eq 'false',
    'credential declaration owns outer shape'
);

$code{'event.add_timer'}
    = sub { push @logs, [ 'timer', $_[0] ]; return bless {}, 'test_timer' };
$code{'acquire.episodes.notes'} = sub { [] };
$code{'media.transcript.files'} = sub { [] };
my $acquire_source = slurp(
    File::Spec->catfile( $root, 'src', 'acquire.cmd.transcript-search' ) );
my $acquire_generated = p7_validation_expand( 'acquire.cmd.transcript-search',
    \$acquire_source );
my $acquire_search = compile_source( 'acquire.cmd.transcript-search',
    $acquire_source, $acquire_generated );
@logs = ();
my $acquire_result = $acquire_search->( { 'args' => 'needle' } );
ok( $acquire_result->{'mode'} eq 'deferred',
    'transcript example retains deferred reply'
);
@logs           = ();
$acquire_result = $acquire_search->( { 'args' => '' } );
ok( $acquire_result->{'mode'} eq 'false' && @logs == 1 && $logs[0][0] == 0,
    'transcript declaration handles empty user input at level 0'
);
$acquire_result = $acquire_search->( { 'args' => 'x' x 257 } );
ok( $acquire_result->{'mode'} eq 'false',
    'transcript declaration owns length refusal'
);
$acquire_result = $acquire_search->( { 'args' => '(' } );
ok( $acquire_result->{'data'} =~ m{regex pattern does not compile},
    'transcript example retains handwritten regex compilation failure'
);

say ': temporary raise, clear, and fallback';
load_runtime_modules();

sub load_runtime_modules {
    foreach my $name (
        qw| base.validate.match base.validate.reload base.validate.restore
        base.validate.raise base.cmd.validate |
    ) {
        my $source = slurp( File::Spec->catfile( $root, 'src', $name ) );
        compile_source( $name, $source, '' );
    }
    return;
}

reset_validation();
$data{'base'}{'validation'}{'default'} = 'cheap';
$data{'base'}{'validation'}{'level'}   = {
    'test.raise.cheap' => 'cheap',
    'test.raise.off'   => 'off',
    'test.raise.full'  => 'full'
};
my ( $cheap_raise, $cheap_source ) = compile_declared(
    'test.raise.cheap',
    '# declare = path:abs-path',
    "return 'accepted';"
);
$data{'base'}{'validation'}{'default'} = 'off';
my ( $off_raise, $off_source ) = compile_declared(
    'test.raise.off',
    '# declare = path:abs-path',
    "return 'accepted';"
);
$data{'base'}{'validation'}{'default'} = 'full';
my ($full_raise) = compile_declared(
    'test.raise.full',
    '# declare = path:abs-path',
    "return 'accepted';"
);
$cheap_source = "## [:< ##\n\n# name = test.raise.cheap\n# "
    . "declare = path:abs-path\n\nreturn 'accepted';\n";
$off_source = "## [:< ##\n\n# name = test.raise.off\n# "
    . "declare = path:abs-path\n\nreturn 'accepted';\n";

my @timers;
my @interval_calls;
my $reload_fails = FALSE;
$code{'base.loaded_p7_mods'}       = sub {'test'};
$code{'base.reload_whitelist'}     = sub {TRUE};
$code{'base.register_src_deps'}    = sub {TRUE};
$code{'base.register_p7_mod_load'} = sub {TRUE};
$code{'base.interval.next'}        = sub {
    push @interval_calls, $_[0];
    return 0.013;
};
$code{'event.add_timer'} = sub {
    my $timer = bless { 'params' => $_[0] }, 'test_timer';
    push @timers, $timer;
    return $timer;
};
$code{'base.load_code'} = sub {
    my ( $filter, @namespaces ) = @ARG;
    return ( 0, 1 ) if $reload_fails;
    my $loaded = 0;
    foreach
        my $module (qw| test.raise.cheap test.raise.off test.raise.full |) {
        next if $module !~ $filter;
        my $source
            = $module eq 'test.raise.off' ? $off_source : $cheap_source;
        my $generated = p7_validation_expand( $module, \$source );
        compile_source( $module, $source, $generated );
        my $pending = delete $data{'code'}{$module}{'validation_pending'};
        delete $pending->{'code'};
        $data{'base'}{'validation'}{'declared'}{$module} = $pending;
        $loaded++;
    }
    return ( $loaded, 0 );
};
$data{'modules'}{'load'} = 'test';

{

    package test_timer;

    sub cancel {
        $_[0]->{'cancelled'}++;
        return main::TRUE();
    }
}

sub fire_timer {
    my $timer  = shift;
    my $params = $timer->{'params'};
    return $code{ $params->{'handler'} }->( $params->{'data'} );
}

ok( $cheap_raise->('relative') eq 'accepted',
    'cheap module starts with full values dormant'
);
my $raise_reply
    = $code{'base.cmd.validate'}->( { 'args' => 'full test.raise.cheap' } );
ok( $raise_reply->{'mode'} eq 'data' && $raise_reply->{'data'}{'raised'} == 1,
    'validate full raises a cheap declared module'
);
ok( @interval_calls == 1
        && $interval_calls[0]{'type'} eq 'validate-full'
        && ref $interval_calls[0]{'state'} eq 'HASH',
    'raise obtains its delay from base.interval.next'
);
my ( undef, $cheap_full_warning )
    = warning_of( sub { $cheap_raise->('relative') } );
ok( length $cheap_full_warning,
    'raised cheap module rejects full value failures' );
my $status_reply
    = $code{'base.cmd.validate'}->( { 'args' => 'status test.raise.cheap' } );
ok( $status_reply->{'data'}{'matched'} == 1
        && $status_reply->{'data'}{'modules'}[0]{'raised'},
    'status resolves declarations and reports raised state'
);
my $cheap_timer = $timers[-1];
fire_timer($cheap_timer);
ok( !exists $data{'base'}{'validation'}{'raised'}{'test.raise.cheap'}
        && $cheap_raise->('relative') eq 'accepted',
    'timer expiry restores cheap validation without reload'
);
ok(
    (   grep {
            $ARG->[0] == 0 && $ARG->[1] =~ m{restored to cheap.*timer expired}
        } @logs
    ),
    'automatic fallback logs restored level and reason at level 0'
);

$raise_reply
    = $code{'base.cmd.validate'}->( { 'args' => 'full test.raise.cheap' } );
my $clear_reply
    = $code{'base.cmd.validate'}->( { 'args' => 'clear test.raise.cheap' } );
ok( $clear_reply->{'mode'} eq 'data'
        && $clear_reply->{'data'}{'cleared'} == 1,
    'early clear restores a cheap module'
);
ok( $cheap_raise->('relative') eq 'accepted',
    'cleared cheap module accepts dormant values'
);

$raise_reply
    = $code{'base.cmd.validate'}->( { 'args' => 'full test.raise.off' } );
ok( $raise_reply->{'mode'} eq 'data'
        && $raise_reply->{'data'}{'reloaded'} == 1
        && $data{'base'}{'validation'}{'declared'}{'test.raise.off'}{'level'}
        eq 'full',
    'off module raises through a staged full source reload'
);
( undef, my $off_full_warning )
    = warning_of( sub { $code{'test.raise.off'}->('relative') } );
ok( length $off_full_warning, 'reloaded off module executes full checks' );
my $off_timer = $timers[-1];
fire_timer($off_timer);
ok( $data{'base'}{'validation'}{'declared'}{'test.raise.off'}{'level'} eq
        'off' && $code{'test.raise.off'}->('relative') eq 'accepted',
    'off module falls back through another staged reload'
);
ok( !exists $data{'base'}{'validation'}{'override'}{'test.raise.off'},
    'fallback removes the temporary full override' );

$reload_fails = TRUE;
$raise_reply
    = $code{'base.cmd.validate'}->( { 'args' => 'full test.raise.off' } );
ok( $raise_reply->{'mode'} eq 'false',
    'off reload failure returns mode false'
);
ok( !exists $data{'base'}{'validation'}{'override'}{'test.raise.off'}
        && !exists $data{'base'}{'validation'}{'raised'}{'test.raise.off'},
    'off reload failure clears override and raised state'
);
$reload_fails = FALSE;

$raise_reply
    = $code{'base.cmd.validate'}->( { 'args' => 'full test.raise.full' } );
ok( $raise_reply->{'data'}{'already-full'} == 1
        && $raise_reply->{'data'}{'raised'} == 0,
    'configured full module is reported as already full'
);
my $missing_reply
    = $code{'base.cmd.validate'}->( { 'args' => 'full missing.*' } );
ok( $missing_reply->{'mode'} eq 'false',
    'pattern without declared match returns false' );
my $bad_reply
    = $code{'base.cmd.validate'}->( { 'args' => 'full bad..pattern' } );
ok( $bad_reply->{'mode'} eq 'false', 'invalid module pattern returns false' );

say '';
if ($fail) {
    say "[ done ] $pass passed, $fail FAILED";
    exit 1;
}
say "[ done ] $pass checks, all passed";
exit 0;

#,,.,,.,,,,,,,,.,,,,.,..,,.,,,,,.,.,.,..,,.,,,..,,...,...,,,,,.,.,...,.,,,..,,
#XAMEBP53UF5HVUUM323T6SAMRB7OY6V62AIVLUP55PTR4ADQHL4ROVXFEUN7ZNVVROSWSXMWACHNG
#\\\|ROIQURA523KMC42ICW2NHZ4O3F2SA3T6V2VY2N73CWEEMJZEJQO \ / AMOS7 \ YOURUM ::
#\[7]CMZ2A6THNAD67OSZOAQ6UQZ5CGLHGEU6JBHBH4IYZDJZGEWTAQBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
