#!/usr/bin/env perl

## brief 119 : p7-sign-run with a prepared commit, one job from approval to ##
## pushed commit. a throwaway git tree with a stub update-signatures        ##
## [ bin/Protocol-7 ] and a stub pre-commit hook : the staged set is exact  ##
## and other modified files stay untouched, a refused unsigned path stops   ##
## the job before anything is staged, a denial \ hook refusal leaves the    ##
## index as before, a push failure is reported, no message = the old        ##
## behaviour [ :stage:, final at approved ]                                 ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile catdir |;
use File::Path            qw| make_path |;
use File::Temp            qw| tempdir |;
use File::Copy            qw| copy |;
use FindBin               qw| $RealBin |;
use JSON::PP              ();
use utf8;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = abs_path( catfile( $RealBin, qw| .. .. .. | ) );

sub put_file {
    my ( $path, $text ) = @ARG;
    make_path( ( $path =~ m|^(.*)/| )[0] );
    open( my $fh, '>:raw', $path ) or die "$path : $OS_ERROR";
    print {$fh} $text;
    close $fh;
    return;
}

sub slurp {
    my $path = shift;
    open( my $fh, '<:raw', $path ) or return undef;
    local $INPUT_RECORD_SEPARATOR;
    return scalar <$fh>;
}

sub git {
    my ( $tree, @args ) = @ARG;
    open( my $fh, '-|', qw| git -c color.ui=false -C |, $tree, @args )
        or die "git : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR;
    my $out = <$fh> // '';
    close $fh;
    return $out;
}

sub staged {
    return [ sort split m|\n|,
        git( shift, qw| diff --cached --name-only | ) ];
}

## the stub update-signatures : a footer on every path, the run log lines ##
## the agent would write. P7_TEST_DENY : a denial. :stage: stages, as the ##
## real one does. the title it was handed goes to title.seen              ##
my $protocol_7_stub = <<'STUB';
#!/usr/bin/perl
use strict;
use warnings;
my @args  = @ARGV[ 2 .. $#ARGV ];
my $stage = grep { $_ eq ':stage:' } @args;
my @paths = grep { !/^:/ } @args;
open my $seen, '>', 'title.seen' or die $!;
print {$seen} $ENV{'P7_SIGN_COMMIT_TITLE'} // '';
close $seen;
my $log = $ENV{'XDG_RUNTIME_DIR'} . '/p7-sign-agent/runs.log';
mkdir $ENV{'XDG_RUNTIME_DIR'} . '/p7-sign-agent';
open my $fh, '>>', $log or die $!;
if ( $ENV{'P7_TEST_DENY'} ) {
    print {$fh} "0 request test-run\n0 denied test-run 1\n";
    close $fh;
    print ":. agent run denied, aborting .:\n";
    exit 1;
}
print {$fh} "0 request test-run\n0 begin test-run\n";
foreach my $path (@paths) {
    open my $file, '>>', $path or die "$path : $!";
    print {$file} "#\\[7]STUB 7  DATA SIGNATURE ::\n";
    close $file;
    print {$fh} "0 sign test-run $path\n";
}
## P7_TEST_EXTRA : the run log names one more signed file ##
if ( $ENV{'P7_TEST_EXTRA'} ) {
    open my $file, '>>', $ENV{'P7_TEST_EXTRA'} or die $!;
    print {$file} "#\\[7]STUB 7  DATA SIGNATURE ::\n";
    close $file;
    print {$fh} "0 sign test-run $ENV{'P7_TEST_EXTRA'}\n";
}
print {$fh} "0 end test-run\n";
close $fh;
system qw| git add -- |, @paths if $stage;
print "stub signing complete\n";
STUB

## the stub pre-commit : -dry-check refuses a path holding 'refuse-me', a ##
## commit is refused while hook.refuse exists                             ##
my $pre_commit_stub = <<'STUB';
#!/usr/bin/perl
use strict;
use warnings;
if ( @ARGV and $ARGV[0] eq '-dry-check' ) {
    my @bad;
    my @args = @ARGV[ 1 .. $#ARGV ];
    while ( defined( my $arg = shift @args ) ) {
        if ( $arg eq '-signed' ) { shift @args; next }
        open my $fh, '<', $arg or next;
        local $/;
        push @bad, $arg if <$fh> =~ /refuse-me/;
    }
    exit 0 if not @bad;
    print STDERR "::   - $_\n" foreach @bad;
    exit 1;
}
if ( -e 'hook.refuse' ) { print STDERR "stub hook refuses\n"; exit 1 }
exit 0;
STUB

## the stub update-version : the three version files rewritten ##
my $update_version_stub = <<'STUB';
#!/usr/bin/perl
use strict;
use warnings;
for my $path ( 'cfg/protocol-7.src-ver', 'read-me/md/README.md',
    'read-me/project-identity/source-code-versions.md' ) {
    open my $fh, '>', $path or die "$path : $!";
    print {$fh} "CCCCCCCCCC-00002.0\n";
    close $fh;
}
print "source version :: CCCCCCCCCC-00002.0\n";
STUB

my @bump_files = (
    qw| cfg/protocol-7.src-ver |,
    qw| read-me/md/README.md |,
    qw| read-me/project-identity/source-code-versions.md |
);

## a stub tree : the real p7-sign-run, p7-commit and commit-msg hook ##
sub make_tree {
    ## the tree and its hub under one temp dir : both cleaned up ##
    my $base = tempdir( 'p7-sign-commit-XXXX', TMPDIR => 1, CLEANUP => 1 );
    my $tree = "$base/tree";
    make_path($tree);
    make_path(
        catdir( $tree, qw| bin dev git-hooks | ),
        catdir( $tree, qw| data state | ),
        catdir( $tree, qw| stub-bin | )
    );
    foreach my $tool (qw| p7-sign-run p7-commit |) {
        copy(
            catfile( $root, qw| bin dev |, $tool ),
            catfile( $tree, qw| bin dev |, $tool )
        ) or die "copy $tool : $OS_ERROR";
        chmod 0755, catfile( $tree, qw| bin dev |, $tool );
    }
    ## the hook resolves its helpers from its real place ##
    symlink(
        catfile( $root, qw| bin dev git-hooks commit-msg | ),
        catfile( $tree, qw| bin dev git-hooks commit-msg | )
    ) or die "symlink commit-msg : $OS_ERROR";
    symlink(
        catdir( $root, qw| data lib-path | ),
        catdir( $tree, qw| data lib-path | )
    ) or die "symlink lib-path : $OS_ERROR";
    put_file( catfile( $tree, qw| bin Protocol-7 | ), $protocol_7_stub );
    put_file( catfile( $tree, qw| bin dev git-hooks pre-commit | ),
        $pre_commit_stub );
    put_file( catfile( $tree, qw| bin dev update-version | ),
        $update_version_stub );
    put_file( catfile( $tree, $ARG ), "CCCCCCCCCC-00001.0\n" )
        foreach @bump_files;
    ## p7c stubbed first in PATH : no notice reaches a real zenka ##
    put_file( catfile( $tree, qw| stub-bin p7c | ), "#!/bin/sh\nexit 0\n" );
    chmod 0755, map { catfile( $tree, @{$ARG} ) } [qw| bin Protocol-7 |],
        [qw| bin dev git-hooks pre-commit |], [qw| stub-bin p7c |],
        [qw| bin dev update-version |];
    put_file( catfile( $tree, qw| src example.one | ),  "one\n" );
    put_file( catfile( $tree, qw| src example.two | ),  "two\n" );
    put_file( catfile( $tree, qw| bin c_src tool.c | ), "int x;\n" );
    put_file( catfile( $tree, qw| src other.work | ),   "other\n" );
    put_file( catfile( $tree, qw| .gitignore | ),
        "data/state/\ndata/lib-path\nstub-bin/\nrun/\ntitle.seen\n" );
    git( $tree, qw| init -q -b base | );
    git( $tree, qw| config user.email test@example.invalid | );
    git( $tree, qw| config user.name test | );
    git( $tree, qw| config core.hooksPath /dev/null | );
    git( $tree, qw| add . | );
    git( $tree, qw| commit -qm initial | );
    git( $tree, qw| config core.hooksPath bin/dev/git-hooks | );
    ## the hub remote : a bare repo [ push-failed : a missing one ] ##
    my $hub = "$tree-hub.git";
    system( qw| git init -q --bare |, $hub ) == 0 or die 'git init bare';
    git( $tree, qw| remote add hub |, $hub );
    ## the push remote comes from git config, never a fixed name ##
    my $branch_name = qx|git -C $tree rev-parse --abbrev-ref HEAD|;
    chomp $branch_name;
    git( $tree, qw| config |, "branch.$branch_name.pushRemote", qw| hub | );
    ## work that is not this commit's : modified, unstaged ##
    put_file( catfile( $tree, qw| src other.work | ),   "other changed\n" );
    put_file( catfile( $tree, qw| src example.one | ),  "one changed\n" );
    put_file( catfile( $tree, qw| bin c_src tool.c | ), "int y;\n" );
    return $tree;
}

my $message = "tools : a prepared test commit\n\n- one body line\n";

sub run_job {
    my ( $tree, %opt ) = @ARG;
    my $state = catfile( $tree, qw| data state p7-sign-TEST-1.json | );
    unlink $state;
    my @args = ( '-state', $state );
    if ( defined $opt{'message'} ) {
        put_file( "$state.msg", $opt{'message'} );
        push @args, '-message', "$state.msg";
    }
    push @args, map { ( '-unsigned', $ARG ) } @{ $opt{'unsigned'} // [] };
    push @args, '-no-push' if $opt{'no_push'};
    push @args, @{ $opt{'paths'} // [qw| src/example.one |] };
    my $pid = open( my $fh, '-|' );
    die 'fork' if not defined $pid;
    if ( $pid == 0 ) {
        chdir $tree or die $OS_ERROR;
        $ENV{'XDG_RUNTIME_DIR'} = catdir( $tree, 'run' );
        mkdir $ENV{'XDG_RUNTIME_DIR'};
        $ENV{'PATH'}          = catdir( $tree, 'stub-bin' ) . ":$ENV{'PATH'}";
        $ENV{'P7_TEST_DENY'}  = $opt{'deny'} ? 1 : 0;
        $ENV{'P7_TEST_EXTRA'} = $opt{'extra'} // '';
        open( STDERR, '>&', \*STDOUT );
        exec $^X, catfile( $tree, qw| bin dev p7-sign-run | ), @args;
    }
    local $INPUT_RECORD_SEPARATOR;
    my $out = <$fh> // '';
    close $fh;
    my $rc   = $CHILD_ERROR >> 8;
    my $data = eval { JSON::PP::decode_json( slurp($state) // '' ) } // {};
    return ( $rc, $out, $data );
}

##[ 1 : the full chain ]######################################################

{
    my $tree = make_tree();
    my ( $rc, $out, $state ) = run_job(
        $tree,
        message  => $message,
        unsigned => [qw| bin/c_src/tool.c |],
        paths    => [qw| src/example.one |]
    );
    is( $state->{'status'}, 'pushed', 'full chain ends pushed' )
        or diag $out;
    is( $rc, 0, 'job exit 0' );
    like(
        $state->{'commit'} // '',
        qr|^[0-9a-f]{7,}$|,
        'commit hash in state'
    );
    is( $state->{'pushed'}, 'hub base', 'pushed to hub, current branch' );
    is_deeply(
        [   sort split m|\n|,
            git( $tree, qw| diff-tree --no-commit-id --name-only -r HEAD | )
        ],
        [ sort qw| bin/c_src/tool.c src/example.one |, @bump_files ],
        'the commit holds exactly the signed + version + unsigned paths'
    );
    is( git( $tree, qw| log -1 --format=%s | ),
        "tools : a prepared test commit\n",
        'the prepared message'
    );
    is_deeply( staged($tree), [], 'nothing left staged' );
    is( slurp( catfile( $tree, qw| src other.work | ) ),
        "other changed\n",
        'other modified file untouched'
    );
    like( git( $tree, qw| status --porcelain src/other.work | ),
        qr|^ M|, 'other modified file still unstaged' );
    is( slurp( catfile( $tree, 'title.seen' ) ),
        'tools : a prepared test commit',
        'the title reached the agent call'
    );
    is( git( $tree,           qw| rev-parse HEAD | ),
        git( "$tree-hub.git", qw| rev-parse base | ),
        'the hub has the commit'
    );
}

##[ 2 : refused before the prompt ]###########################################

{
    my $tree = make_tree();
    put_file( catfile( $tree, qw| bin c_src tool.c | ), "refuse-me\n" );
    my ( $rc, $out, $state ) = run_job(
        $tree,
        message  => $message,
        unsigned => [qw| bin/c_src/tool.c |],
    );
    is( $state->{'status'}, 'commit-refused',
        'unsigned refusal : commit-refused' );
    like(
        $state->{'refused_reason'} // '',
        qr|bin/c_src/tool\.c|,
        'the refusal names the file'
    );
    ok( !-e catfile( $tree, 'title.seen' ), 'no sign request was made' );
    is_deeply( staged($tree), [], 'nothing staged on the refusal' );
    isnt( $rc, 0, 'job exit non-zero' );
}

{
    my $tree = make_tree();
    my ( $rc, $out, $state )
        = run_job( $tree, message => ( 'x' x 130 ) . "\n" );
    is( $state->{'status'}, 'commit-refused',
        'a bad message form is refused' );
    is( $state->{'refused_reason'}, 'message form', 'reason : message form' );
    ok( !-e catfile( $tree, 'title.seen' ),
        'refused before the sign request'
    );
}

{
    my $tree = make_tree();
    git( $tree, qw| add src/other.work | );
    my ( $rc, $out, $state ) = run_job( $tree, message => $message );
    is( $state->{'status'}, 'commit-refused', 'foreign staged file refused' );
    like( $state->{'refused_reason'} // '',
        qr|src/other\.work|, 'the foreign file is named' );
    is_deeply( staged($tree), [qw| src/other.work |],
        'the index is as before' );
}

##[ 3 : denial and hook refusal leave the index as before ]###################

{
    my $tree = make_tree();
    my ( $rc, $out, $state )
        = run_job( $tree, message => $message, deny => 1 );
    is( $state->{'status'}, 'denied', 'a denial stays denied' );
    is_deeply( staged($tree), [], 'nothing staged after a denial' );
}

{
    my $tree = make_tree();
    put_file( catfile( $tree, 'hook.refuse' ), '' );
    my $head = git( $tree, qw| rev-parse HEAD | );
    my ( $rc, $out, $state ) = run_job( $tree, message => $message );
    is( $state->{'status'}, 'commit-refused',
        'a hook refusal : commit-refused' );
    like(
        $state->{'report'} // '',
        qr|stub hook refuses|,
        'the hook report kept'
    );
    is_deeply( staged($tree), [], 'unstaged again after the refusal' );
    is( git( $tree, qw| rev-parse HEAD | ), $head, 'no commit made' );
}

##[ 4 : push failure and no push ]############################################

{
    my $tree = make_tree();
    git( $tree, qw| remote set-url hub |, "$tree-missing.git" );
    my ( $rc, $out, $state ) = run_job( $tree, message => $message );
    is( $state->{'status'}, 'push-failed', 'a failed push : push-failed' );
    like(
        $state->{'push_report'} // '',
        qr|git push hub base failed|,
        'the push report kept'
    );
    like(
        $state->{'commit'} // '',
        qr|^[0-9a-f]{7,}$|,
        'the commit itself stands'
    );
    isnt( $rc, 0, 'job exit non-zero' );
}

{
    my $tree = make_tree();
    my ( $rc, $out, $state )
        = run_job( $tree, message => $message, no_push => 1 );
    is( $state->{'status'}, 'committed', '-no-push ends committed' );
    is( $state->{'chain'},  'commit',    'chain commit' );
    is( git( "$tree-hub.git", qw| rev-parse --verify -q base | ),
        '', 'nothing pushed' );
}

##[ 5 : no message = the old behaviour ]######################################

{
    my $tree = make_tree();
    my $head = git( $tree, qw| rev-parse HEAD | );
    my ( $rc, $out, $state ) = run_job($tree);
    is( $state->{'status'}, 'approved', 'no message ends approved' );
    ok( !exists $state->{'chain'}, 'no chain in the state' );
    is_deeply( staged($tree), [qw| src/example.one |],
        ':stage: staged the signed file, as before' );
    is( git( $tree, qw| rev-parse HEAD | ),      $head, 'no commit' );
    is( slurp( catfile( $tree, 'title.seen' ) ), '', 'no title handed on' );
}

##[ 5b : path forms, a utf-8 title, a file the run log adds ]#################

{
    my $tree  = make_tree();
    my $title = "tools : prepared commit über a utf-8 title";
    my $bytes = $title;
    utf8::encode($bytes);
    put_file( catfile( $tree, qw| src example.two | ), "two changed\n" );
    my ( $rc, $out, $state ) = run_job(
        $tree,
        message  => "$bytes\n\n- one body line\n",
        unsigned => [qw| ./bin/c_src/tool.c |],
        paths    => [qw| example.one |],
        extra    => 'src/example.two',
        no_push  => 1
    );
    is( $state->{'status'}, 'committed', 'slash-less \ ./ paths commit' )
        or diag $out;
    is_deeply(
        [   sort split m|\n|,
            git( $tree, qw| diff-tree --no-commit-id --name-only -r HEAD | )
        ],
        [   sort qw| bin/c_src/tool.c src/example.one src/example.two |,
            @bump_files
        ],
        'normalized paths + the file the run log signed are committed'
    );
    is( $state->{'title'}, $title,
        'the utf-8 title reads back from the state' );
    is( slurp( catfile( $tree, 'title.seen' ) ),
        $bytes, 'the agent call gets the title as utf-8 octets' );
}

##[ 5c : a generated file git ignores is dropped and named, not forced ]######

{
    my $tree = make_tree();
    put_file( catfile( $tree, '.gitignore' ), "gen.dot\n" );
    git( $tree, qw| config core.hooksPath /dev/null | );
    git( $tree, qw| add .gitignore | );
    git( $tree, qw| commit -qm ignore | );
    git( $tree, qw| config core.hooksPath bin/dev/git-hooks | );
    put_file( catfile( $tree, 'gen.dot' ), "digraph {}\n" );
    my ( $rc, $out, $state ) = run_job(
        $tree,
        message => $message,
        paths   => [qw| src/example.one |],
        extra   => 'gen.dot',
        no_push => 1
    );
    is( $state->{'status'}, 'committed',
        'an ignored rewritten file does not refuse the commit' )
        or diag $out;
    is( $state->{'ignored'}, 'gen.dot', '  :.. it is named in the state' );
    unlike( git( $tree, qw| diff-tree --no-commit-id --name-only -r HEAD | ),
        qr{gen\.dot}, '  :.. and not committed' );
}

##[ 5d : a rename's old name : a tracked file gone, given as unsigned ]#######

{
    my $tree = make_tree();
    unlink catfile( $tree, qw| bin c_src tool.c | ) or die 'unlink';
    my ( $rc, $out, $state ) = run_job(
        $tree,
        message  => $message,
        paths    => [qw| src/example.one |],
        unsigned => [qw| bin/c_src/tool.c |],
        no_push  => 1
    );
    is( $state->{'status'}, 'committed',
        'a deleted tracked file commits as unsigned' )
        or diag $out;
    is( git( $tree, qw| ls-files -- bin/c_src/tool.c | ),
        '', '  :.. the deletion is in the commit' );
    ( $rc, $out, $state ) = run_job(
        make_tree(),
        message  => $message,
        paths    => [qw| src/example.one |],
        unsigned => [qw| bin/never-there.c |],
        no_push  => 1
    );
    isnt( $state->{'status'} // 'failed',
        'committed', '  :.. a path never tracked is still refused' );
}

##[ 6 : p7-sign-wait waits for the end of the whole chain ]###################

{
    my $dir  = tempdir( 'p7-sign-wait-XXXX', TMPDIR => 1, CLEANUP => 1 );
    my $job  = 'p7-sign-TEST-1';
    my $wait = sub {
        my $state = shift;
        ## a pid that is gone : the waiter reads the file again, once ##
        $state->{'pid'} = 0;
        put_file( "$dir/$job.json", JSON::PP::encode_json($state) );
        local $ENV{'P7_STATE_DIR'}      = $dir;
        local $ENV{'P7_SIGN_WAIT_FAST'} = 1;
        local $ENV{'P7_SESSION_REPORT'} = 'no';
        my $out = qx| $^X "$root/bin/dev/p7-sign-wait" $job 1 2>/dev/null |;
        return ( $CHILD_ERROR >> 8, $out );
    };
    my ( $rc, $out ) = $wait->( { status => 'approved', chain => 'push' } );
    is( $rc, 3, 'approved in a push chain is not final [ timeout ]' );
    ( $rc, $out ) = $wait->( { status => 'committed', chain => 'push' } );
    is( $rc, 3, 'committed in a push chain is not final' );
    ( $rc, $out ) = $wait->( { status => 'committed', chain => 'commit' } );
    is( $rc, 0, 'committed ends a commit chain' );
    ( $rc, $out ) = $wait->(
        {   status => 'pushed',
            chain  => 'push',
            commit => 'abc1234',
            pushed => 'hub base'
        }
    );
    is( $rc, 0, 'pushed ends with 0' );
    like( $out, qr|pushed : hub base|, 'pushed is reported' );
    ( $rc, $out ) = $wait->(
        {   status      => 'push-failed',
            chain       => 'push',
            push_report => 'git push hub base failed'
        }
    );
    is( $rc, 1, 'push-failed ends with 1' );
    ( $rc, $out ) = $wait->(
        {   status         => 'commit-refused',
            chain          => 'push',
            refused_reason => 'message form'
        }
    );
    is( $rc, 1, 'commit-refused ends with 1' );
    like( $out, qr|refused : message form|, 'the reason is reported' );
    ( $rc, $out ) = $wait->( { status => 'approved' } );
    is( $rc, 0, 'approved without a chain stays final' );
}

done_testing();

#,,.,,,.,,,.,,,,.,.,.,,,,,,.,,,,.,,,.,..,,,..,..,,...,...,..,,,..,,,.,.,,,.,,,
#C64ZLG4YQFOEKNABWM6M4ECAJVAWWUDGHKWDBPBGDW5G5EETBL3IKRJSOTWVMUCCVHIYLS44SUJLW
#\\\|PMK7WGRGRYILTR6NI3G7IWLZDBWHFYLWIUOSHFFHZGFCW6EEM2L \ / AMOS7 \ YOURUM ::
#\[7]Q46LLCNXFNMBMTSHLEOGFH7R5YKPBILJ63UUNFHFXD2TE5IXMOAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
