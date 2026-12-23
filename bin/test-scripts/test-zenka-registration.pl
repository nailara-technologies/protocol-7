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

BEGIN {
    my $root
        = abs_path(
        File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir )
        );
    unshift @INC, File::Spec->catdir( $root, 'data', 'lib-path', 'pm' );
    $main::root = $root;
}

use AMOS7::Zenka::Registration
    qw| check register route_declarations unified_diff |;

my $root = $main::root;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub write_text {
    my ( $path, $text ) = @ARG;
    open my $fh, '>:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    print {$fh} $text;
    close $fh;
}

sub read_text {
    my $path = shift;
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $text = <$fh> // '';
    close $fh;
    return $text;
}

sub run_capture {
    my @command = @ARG;
    my $pid     = open( my $pipe, '-|' ) // die "fork : $OS_ERROR";
    if ( $pid == 0 ) {
        exec @command;
        exit 127;
    }
    local $INPUT_RECORD_SEPARATOR = undef;
    my $output = <$pipe> // '';
    close $pipe;
    return ( $CHILD_ERROR >> 8, $output );
}

my $signature = <<'EOF';
#,,,test-signature-separator
#TESTCHECKSUM
#\\\|TEST \ / AMOS7 \ YOURUM ::
#\[7]TEST 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
EOF

sub scratch_tree {
    my $zenka = shift // 'registration-demo';
    my $scratch
        = tempdir( 'p7-registration-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
    make_path(
        "$scratch/bin/dev",          "$scratch/cfg/zenki/cube",
        "$scratch/cfg/zenki/$zenka", "$scratch/data/lib-path"
    );
    for my $tool (qw| gen-sub-whitelist dep-graph |) {
        copy( "$root/bin/dev/$tool", "$scratch/bin/dev/$tool" )
            or die $OS_ERROR;
        chmod 0755, "$scratch/bin/dev/$tool";
    }
    symlink( "$root/src", "$scratch/src" ) or die "src link : $OS_ERROR";
    symlink( "$root/data/lib-path/pm", "$scratch/data/lib-path/pm" )
        or die "pm link : $OS_ERROR";
    write_text(
        "$scratch/cfg/zenki/$zenka/zenka.v7",
        <<'EOF'
.:[ registration test zenka ]:.

access.cmd.usr.cube = commands heart ping
modules.load = net protocol io.unix

[load_modules:<modules.load>]
[init_modules]
[zenka.loop]
EOF
    );
    write_text( "$scratch/cfg/zenki/cube/auth.zenki",
        "# keep this auth comment\n\nauth.setup.usr.existing = :zenka:\n\n"
            . $signature );
    write_text( "$scratch/cfg/zenki/cube/access.zenki",
        "# keep this access comment\n\naccess.cmd.usr.* = heart\n\n"
            . $signature );
    write_text(
        "$scratch/cfg/zenki/$zenka/subroutines.load-early",
        "# generated test list\n\nbase.log\n\n" . $signature
    );
    return $scratch;
}

my $scratch   = scratch_tree();
my $name      = 'registration-demo';
my $opts      = { 'root' => $scratch, 'usr' => ['operator'], 'apply' => 1 };
my @protected = map {"$scratch/cfg/zenki/$_"}
    qw| cube/auth.zenki cube/access.zenki registration-demo/subroutines.load-early |;
my %before = map { $ARG => read_text($ARG) } @protected;

my $initial = check( $name, $opts );
ok( !$initial->{'complete'} && $initial->{'places'}->@* == 4,
    'check names all four incomplete places' );
ok( ( join '', map { $_->{'gaps'}->@* } $initial->{'places'}->@* )
        =~ m|auth\.setup\.usr\.registration-demo|,
    'check reports the missing zenka authentication'
);
ok( ( join '', map { $_->{'gaps'}->@* } $initial->{'places'}->@* )
        =~ m|start\.cfg is missing|,
    'check reports the missing v7 start configuration'
);
ok( read_text($ARG) eq $before{$ARG}, "check leaves $ARG unchanged" )
    for @protected;

my $listed = register( $name, { %$opts, 'apply' => 0 } );
ok( !$listed->{'applied'} && $listed->{'changes'}->@* == 4,
    'a full register without apply lists four changes'
);
ok( read_text($ARG) eq $before{$ARG}, "register without apply leaves $ARG" )
    for @protected;

my $registered = register( $name, $opts );
ok( $registered->{'changes'}->@* == 4,
    'register writes exactly the four registration files' );
ok( ( join '', map { $_->{'diff'} } $registered->{'changes'}->@* )
        =~ m|^--- a/cfg/zenki/cube/auth\.zenki$|m,
    'register returns a unified diff per changed file'
);

my $auth = read_text("$scratch/cfg/zenki/cube/auth.zenki");
ok( $auth =~ m|auth\.setup\.usr\.registration-demo = :zenka:|
        && $auth =~ m|# keep this auth comment|,
    'authentication is added without removing comments'
);
ok( index( $auth, 'auth.setup.usr.r' . 'egistration-demo' )
        < index( $auth, $signature ),
    'authentication is inserted before the signature footer'
);
my $access = read_text("$scratch/cfg/zenki/cube/access.zenki");
ok( $access
        =~ m|^\#\# access\.cmd\.usr\.registration-demo = \[ no own grants : access\.cmd\.usr\.\* applies \]$|m
    ? 1
    : 0,
    'a zenka with no route-sends gets the no-own-grants note'
);
ok( $access !~ m|^access\.cmd\.usr\.registration-demo\s*=|m ? 1 : 0,
    'no empty outbound assignment is written' );
ok( check( $name, $opts )->{'complete'} ? 1 : 0,
    'the note counts as reviewed for check'
);
my $scratch_access = AMOS7::Config::Reader->read( 'zenki/cube/access.zenki',
    { 'root' => $scratch, 'host_overlay' => 0 } );
my $operator_grant = $scratch_access->get('access.cmd.usr.operator') // '';
ok( $operator_grant eq 'registration-demo.ping registration-demo.heart '
        . 'registration-demo.commands',
    'only the named user receives the declared command grants'
);
ok( $access !~ m|access\.cmd\.usr\.unnamed|,
    'no unnamed user grant is created'
);
ok( index( $access, 'access.cmd.usr.operator' )
        < index( $access, $signature ),
    'access grants are inserted before the signature footer'
);
ok( read_text($ARG) =~ m|\Q$signature\E\z|,
    "signature footer stays byte-identical in $ARG"
) for @protected;
ok( read_text("$scratch/cfg/zenki/registration-demo/start.cfg")
        =~ m|start_mode = stdin-zenka|,
    'v7 start configuration is generated'
);

my $complete = check( $name, $opts );
my ($whitelist_place)
    = grep { $_->{'id'} eq 'subroutines' } $complete->{'places'}->@*;
ok( $whitelist_place->{'detail'} ne '0 generated subs',
    'follow-up checks read the existing start configuration'
);
if (not ok(
        $complete->{'complete'}, 'scratch registration passes a fresh check'
    )
) {
    say ":: $_->{'id'} : " . join( ' ; ', $_->{'gaps'}->@* )
        for $complete->{'places'}->@*;
}
my %registered_text = map { $ARG => read_text($ARG) } @protected;
my $again           = register( $name, $opts );
if (not ok( $again->{'changes'}->@* == 0, 'a second register is idempotent' )
) {
    say ":: second write : $_->{'relative'}\n$_->{'diff'}"
        for $again->{'changes'}->@*;
}
ok( read_text($ARG) eq $registered_text{$ARG},
    "idempotent register leaves $ARG unchanged"
) for @protected;

my $invalid
    = eval { check( '../registration-demo', { 'root' => $scratch } ) };
ok( !defined $invalid && $EVAL_ERROR =~ m|invalid zenka or user name|,
    'path-like zenka names are refused' );
my $wildcard
    = eval { register( $name, { 'root' => $scratch, 'usr' => ['*'] } ) };
ok( !defined $wildcard && $EVAL_ERROR =~ m|invalid zenka or user name|,
    'wildcard user grants are refused' );
my $missing = eval { check( 'missing-demo', { 'root' => $scratch } ) };
ok( !defined $missing
        && $EVAL_ERROR =~ m|has no cfg/zenki/missing-demo directory|,
    'a name without a zenka directory is refused'
);

my $refused_root = scratch_tree('whisper');
make_path("$refused_root/cfg/zenki/acquire");
my $refused            = check( 'whisper', { 'root' => $refused_root } );
my $declaration_errors = join ' ', $refused->{'declaration_errors'}->@*;
my $undeclared_seen    = $declaration_errors
    =~ m{acquire route-sends undeclared whisper\.cancel};
ok( $undeclared_seen,
    'check names a caller command missing from the declared command list' );
my $refused_auth_path = "$refused_root/cfg/zenki/cube/auth.zenki";
my $refused_auth      = read_text($refused_auth_path);
my $refused_register
    = eval { register( 'whisper', { 'root' => $refused_root } ) };
my $refused_error     = $EVAL_ERROR;
my $refused_unchanged = read_text($refused_auth_path) eq $refused_auth;
ok( !defined $refused_register
        && $refused_error =~ m|route-sends undeclared|
        && $refused_unchanged,
    'register refuses undeclared route-sends before writing anything'
);
say ":: refusal error : $refused_error"
    if defined $refused_register
    or $refused_error !~ m|route-sends undeclared|;

my ( $outgoing, $callers ) = route_declarations( $root, 'whisper' );
ok( ( join ' ', @$outgoing ) eq
        'acquire.transcript-done acquire.transcript-failed '
        . 'acquire.transcript-progress v7-zenki.gone_child',
    'route discovery finds every whisper outbound command'
);
ok( ( join ' ', $callers->{'acquire'}->@* ) eq
        'whisper.cancel whisper.transcribe',
    'route discovery finds the acquire caller grants'
);

my $diff = unified_diff( "one\ntwo\nthree\n", "one\nTWO\nthree\n",
    'a/test', 'b/test' );
ok( $diff        =~ m|@@ -1,3 \+1,3 @@|
        && $diff =~ m|^-two$|m
        && $diff =~ m|^\+TWO$|m,
    'unified diff retains context and changed lines'
);

my ( $cli_exit, $cli_out )
    = run_capture( "$root/bin/admin/zenka-register", 'check', 'whisper' );
my @cli_sub_gaps = $cli_out =~ m|subroutine not whitelisted : (\S+)|g;
ok( $cli_exit == 0
        && !@cli_sub_gaps
        && $cli_out =~ m|registration \.+ complete \[ whisper \]|,
    'the real whisper cli check has no scanner false positives'
);
my ( undef, $tts_out )
    = run_capture( "$root/bin/admin/zenka-register", 'check', 'tts' );
ok( $tts_out        !~ m|base\.file\.zenka_dir\.unlink_file|
        && $tts_out !~ m|base\.slot\.init_code|
        && $tts_out =~ m|registration \.+ complete \[ tts \]|,
    'a defined-guarded namespace init is no lifecycle entry, helpers stay out'
);

for my $guarded_zenka (qw| settings notify channels |) {
    my ( undef, $guarded_out )
        = run_capture( "$root/bin/admin/zenka-register",
        'check', $guarded_zenka );
    ok( $guarded_out !~ m{base\.(?:slot|locales|dependency|path-template)\.}
            && $guarded_out
            =~ m|registration \.+ complete \[ \Q$guarded_zenka\E \]|,
        "guarded base init adds no lifecycle gaps to $guarded_zenka"
    );
}
my $channels_plan = check( 'channels', { 'root' => $root } );
my ($channels_subs)
    = grep { $ARG->{'id'} eq 'subroutines' } $channels_plan->{'places'}->@*;
my $channels_sub_gaps = join ' ', $channels_subs->{'gaps'}->@*;
ok( $channels_sub_gaps
        !~ m{channels\.segments\.|base\.chk-sum\.bmw\.224\.B32},
    'co-loaded segment subs and their exclusive dependency stay deferred'
);
my ($bad_root_exit) = run_capture(
    "$root/bin/admin/zenka-register", 'register',
    'whisper',                        '--root',
    "$scratch/no-such-root"
);
ok( $bad_root_exit != 0,
    'an invalid cli root never falls back to the checkout' );

my $cli_scratch = scratch_tree();
my ( $register_exit, $register_out )
    = run_capture( "$root/bin/admin/zenka-register",
    'register', $name, '--root', $cli_scratch, '--usr', 'operator',
    '--apply' );
ok( $register_exit == 0
        && $register_out =~ m|^--- a/cfg/zenki/cube/access\.zenki$|m
        && $register_out =~ m|p7c v7-zenki\.reload init|
        && $register_out
        =~ m|no signing, start, stop, restart or reload was run|,
    'cli registration prints diffs and print-only next steps'
);
my ( $scratch_check_exit, $scratch_check_out )
    = run_capture( "$root/bin/admin/zenka-register",
    'check', $name, '--root', $cli_scratch, '--usr', 'operator' );
ok( $scratch_check_exit == 0
        && $scratch_check_out
        =~ m|registration complete \[ registration-demo \]|,
    'cli scratch registration passes its follow-up check'
);

## a full register adds missing load-early names, hand names stay ##
{
    my $hand_root = scratch_tree();
    my $path      = "$hand_root/cfg/zenki/$name/subroutines.load-early";
    my $text      = read_text($path);
    $text =~ s|^base\.log$|base.log\nhand.added|m;
    write_text( $path, $text );
    register( $name,
        { 'root' => $hand_root, 'usr' => ['operator'], 'apply' => 1 } );
    my $after = read_text($path);
    ok( $after =~ m|^hand\.added$|m ? 1 : 0,
        'a full register keeps load-early names added by hand' );
    ok( $after =~ m|^base\.log\nhand\.added\n|m ? 1 : 0,
        'the existing order of load-early stays'
    );
}

## -grant \ -caller : named by hand, wildcards refused ##
{
    my $grant_plan = eval {
        register(
            $name,
            {   %$opts,
                'grant'  => ['cube.list'],
                'caller' => ['operator2=ping']
            }
        );
    };
    ok( $grant_plan ? 1 : 0, 'register accepts -grant and -caller' );
    my $after = read_text("$scratch/cfg/zenki/cube/access.zenki");
    ok( $after =~ m|^access\.cmd\.usr\.registration-demo = cube\.list$|m
        ? 1
        : 0,
        'a grant replaces the no-own-grants note with the real line'
    );
    ok( $after !~ m|no own grants| ? 1 : 0,
        'the note is gone once grants exist'
    );
    ok( $after =~ m|^access\.cmd\.usr\.operator2 = registration-demo\.ping$|m
        ? 1
        : 0,
        'a caller entry grants exactly the named command'
    );
    ok( scalar( @{ $grant_plan->{'by_hand'} // [] } ) == 2 ? 1 : 0,
        'both entries are listed as by hand' );
    ok( !eval { register( $name, { %$opts, 'grant' => ['cube.*'] } ); 1 }
        ? 1
        : 0,
        'a wildcard grant is refused'
    );
    ok( !eval {
            register( $name, { %$opts, 'caller' => ['x=undeclared-cmd'] } );
            1;
        } ? 1 : 0,
        'a caller for an undeclared command is refused'
    );
}

## -add-cmd \ -del-cmd : one line edited, sorted [ base.sort ] and wrapped ##
{
    my $auth_path     = "$scratch/cfg/zenki/cube/auth.zenki";
    my $early_path    = "$scratch/cfg/zenki/$name/subroutines.load-early";
    my $before_access = read_text("$scratch/cfg/zenki/cube/access.zenki");
    my %untouched = map { $ARG => read_text($ARG) } $auth_path, $early_path;
    my $plan      = eval {
        register(
            $name,
            {   'root'    => $scratch,
                'add_cmd' => [ 'operator=cube.list', 'operator=x.yy' ],
                'del_cmd' => ['operator=registration-demo.heart']
            }
        );
    };
    ok( $plan ? 1 : 0, 'register accepts -add-cmd and -del-cmd' );
    my $cfg = AMOS7::Config::Reader->read( 'zenki/cube/access.zenki',
        { 'root' => $scratch, 'host_overlay' => 0 } );
    my $line = $cfg->get('access.cmd.usr.operator') // '';
    ok( $line eq 'x.yy list registration-demo.ping '
            . 'registration-demo.commands' ? 1 : 0,
        'the edited line holds the right commands in base.sort order'
    );
    ok( scalar( grep {m{^(?:adds|removes) }} @{ $plan->{'by_hand'} // [] } )
            == 3 ? 1 : 0,
        'each edit is listed as by hand'
    );
    ok( scalar( $plan->{'changes'}->@* ) == 1
            && $plan->{'changes'}->[0]->{'relative'} eq
            'cfg/zenki/cube/access.zenki' ? 1 : 0,
        '-add-cmd changes only the cube access file'
    );
    ok( read_text($ARG) eq $untouched{$ARG} ? 1 : 0,
        "-add-cmd leaves $ARG unchanged" )
        for sort keys %untouched;
    my %old_lines = map  { $ARG => 1 } split m|\n|, $before_access;
    my @new_lines = grep { not $old_lines{$ARG} } split m|\n|,
        read_text("$scratch/cfg/zenki/cube/access.zenki");
    ok(
        (           @new_lines == 1
                and $new_lines[0] =~ m|^access\.cmd\.usr\.operator |
        ) ? 1 : 0,
        '-add-cmd rewrites exactly the one grant line'
    );
    my $own = register( $name,
        { 'root' => $scratch, 'add_cmd' => ['cube.list=cube.list'] } );
    my $own_cfg = AMOS7::Config::Reader->read( 'zenki/cube/access.zenki',
        { 'root' => $scratch, 'host_overlay' => 0 } );
    ok( ( $own_cfg->get("access.cmd.usr.$name") // '' ) =~ m|\bcube\.list\b|
        ? 1
        : 0,
        '<cmd>=<cmd> adds to the own grant line'
    );
    ok( !eval {
            register( $name,
                { 'root' => $scratch, 'add_cmd' => ['cube.list=x.yy'] } );
            1;
        } ? 1 : 0,
        'two different commands around = are refused'
    );
    ok( !eval {
            register( $name,
                { %$opts, 'add_cmd' => ['operator=cube.list'] } );
            1;
        } ? 1 : 0,
        '-add-cmd together with -usr is refused'
    );
    my $again = register(
        $name,
        {   'root'    => $scratch,
            'add_cmd' => [ 'operator=cube.list', 'operator=x.yy' ],
            'del_cmd' => ['operator=registration-demo.heart']
        }
    );
    ok( scalar( $again->{'changes'}->@* ) == 0 ? 1 : 0,
        'a sorted line stays unchanged on the next register'
    );
    ok( !eval {
            register( $name,
                { 'root' => $scratch, 'add_cmd' => ['cube.*'] } );
            1;
        }
        ? 1
        : 0,
        'a wildcard -add-cmd is refused'
    );
}

## reformat : the baseline by the rules, only order and wrapping change ##
{
    my $path = "$scratch/cfg/zenki/cube/access.zenki";
    my $text = read_text($path);
    my ( $body, $sig ) = $text =~ m{\A(.*?)(\n\#,.*)\z}s;
    $body //= $text;
    $sig  //= '';
    open my $fh, '>:encoding(UTF-8)', $path or die "$!";
    print {$fh} $body,
        "\naccess.cmd.usr.zz-sort = b.long-command a.cmd c.c \\\n",
        "                         a.cmd2\n",
        "access.cmd.usr.zz-kept = y.y \\\n  x.x # keep this note\n",
        $sig;
    close $fh;
    my $check = eval { AMOS7::Zenka::Registration::reformat( $opts, 0 ) };
    ok(
        (   $check
                and grep { $ARG eq 'access.zenki : access.cmd.usr.zz-sort' }
                $check->{'differ'}->@*
        ) ? 1 : 0,
        'reformat -check names a line out of order'
    );
    ok( read_text($path) =~ m{b\.long-command a\.cmd c\.c} ? 1 : 0,
        'reformat -check writes nothing' );
    ok(
        (   grep { $ARG eq 'access.zenki : access.cmd.usr.zz-kept' }
                $check->{'skipped'}->@*
            )
        ? 1
        : 0,
        'a grant line with a comment inside is skipped'
    );
    AMOS7::Zenka::Registration::reformat( $opts, 1 );
    my $after = read_text($path);
    ok( $after
            =~ m{^access\.cmd\.usr\.zz-sort = c\.c a\.cmd a\.cmd2 b\.long-command$}m
        ? 1
        : 0,
        'reformat writes base.sort order'
    );
    ok( $after =~ m{x\.x \# keep this note} ? 1 : 0,
        'the skipped line keeps its comment'
    );
    ok( $after =~ m{\Q$signature\E\z} ? 1 : 0,
        'reformat keeps the signature footer'
    );
    my $again = AMOS7::Zenka::Registration::reformat( $opts, 0 );
    ok( scalar( $again->{'differ'}->@* ) == 0 ? 1 : 0,
        'a reformatted file follows the rules'
    );
}

say "zenka registration : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,,.,,.,,,,,,.,.,...,,..,,..,,,.,...,,..,,,.,..,,...,...,..,,,,,,,,.,,.,,...,
#AYVJSR6GNLSBOGB74RWTK5IP42EZ3CRVGGOVQ2QJDQNWINJLS2JI5DT7YHGPWN4NBRMIBQTQJYH4C
#\\\|GYE3QYN4WULFXUGKZO2WVECNNSNPIR6IOHG5YTZW4ZVVKJFA7SZ \ / AMOS7 \ YOURUM ::
#\[7]66IJC5CGGNYNP7ALADZC6GP5E6JOHCMT4H5WIKLT6VXSNMRPIUAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
