#!/usr/bin/env perl
use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

## memory.write and its commands against temporary trees only. the classifier,
## clock, and git tracking check are stubs ; no zenka or private tree is used.

use Cwd        ();
use File::Path ();
use File::Spec ();
use File::Temp ();
use FindBin    ();

use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = Cwd::abs_path(
        File::Spec->catdir(
            $FindBin::RealBin, File::Spec->updir, File::Spec->updir
        )
    );
}

our %data;
our %code;
our $call;
my ( $pass, $fail ) = ( 0, 0 );
$OUTPUT_AUTOFLUSH = 1;

sub ok {
    my ( $cond, $label ) = @ARG;
    if ($cond) {
        $pass++;
        say "ok   - $label";
    } else {
        $fail++;
        say "FAIL - $label";
    }
    return $cond;
}

sub slurp {
    my $path = shift;
    CORE::open( my $fh, '<:raw', $path ) or return undef;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $content = <$fh> // '';
    CORE::close $fh;
    return $content;
}

sub spew {
    my ( $path, $content ) = @ARG;
    CORE::open( my $fh, '>:raw', $path )
        or die "test write failed : $OS_ERROR";
    print {$fh} $content;
    CORE::close $fh;
}

sub translate_code {
    my $source = shift;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>(?=\s*->)|"\$code{$1}"|eg;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>|"\$code{$1}->()"|eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $source =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $source;
}

sub load_module {
    my $name   = shift;
    my $source = slurp("$root/src/$name");
    utf8::decode($source);
    my @segments = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $source, -1;
    for ( my $at = 0; $at < @segments; $at += 2 ) {
        $segments[$at] = translate_code( $segments[$at] );
    }
    my $sub = eval 'sub { ' . join( '', @segments ) . ' }';
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

my $tmp = File::Temp::tempdir(
    'p7-memory-write-XXXXXX',
    'TMPDIR'  => 1,
    'CLEANUP' => 1
);
my $public  = "$tmp/public";
my $private = "$tmp/private";
File::Path::make_path( $public, $private, { 'mode' => 0700 } );
$data{'system'}{'root_path'} = "$tmp/unused-root";
$data{'system'}{'zenka-user'}{'current'} = 'no-such-test-user';

my $ntime = 17000000000000000;
$code{'base.ntime'}            = sub { return $ntime++ };
$code{'base.parser.timestamp'} = sub {
    my ( $mode, $stamp ) = @ARG;
    return '' if $mode ne qw| date | or $stamp !~ m|^\d{13,}|;
    return '2026-12-16';
};
use lib "$FindBin::RealBin/../../data/lib-path/pm";
require AMOS7::CHKSUM;
$code{'chk-sum.amos'} = sub { AMOS7::CHKSUM::amos_chksum(shift) };
require Crypt::Misc;
$code{'base.ntime.b32'}
    = sub { Crypt::Misc::encode_b32r( pack 'w', $ntime++ ) };
$code{'base.ntime.B32_2_unix'}
    = sub { unpack 'w', Crypt::Misc::decode_b32r(shift) };
$code{'base.logs'} = sub { };
my $tracked = FALSE;
$code{'memory.entry.tracked'} = sub {$tracked};
$code{'memory.classify'}      = sub {
    my ( $text, $kind ) = @ARG;
    if ( $text =~ m{private-marker} ) {
        return {
            'private' => TRUE,
            'rules'   => { 'token' => { 'private-marker' => 1 } }
        };
    }
    return {
        'private' => TRUE,
        'rules'   => { 'kind-user' => { 'user' => 1 } }
        }
        if ( $kind // '' ) eq qw| user |;
    return { 'private' => FALSE, 'rules' => {} };
};

load_module($ARG) foreach qw|
    memory.entry.dirs memory.entry.path_ok memory.entry.find memory.entry.read
    memory.entry.encode memory.entry.save memory.entry.near memory.write
    memory.entry.chksum memory.entry.by_chksum memory.append
    memory.history memory.cmd.history
    memory.cmd.append memory.cmd.write memory.cmd.close memory.cmd.prio memory.cmd.move
    |;

my $dirs = { 'public_dir' => $public, 'private_dir' => $private };
$data{'memory'}{'cfg'}{'write_public_dir'}  = $public;
$data{'memory'}{'cfg'}{'write_private_dir'} = $private;

sub write_entry {
    return $code{'memory.write'}->( { %{$dirs}, 'agent' => 'tester', @ARG } );
}

sub command {
    my ( $name, $args, $body ) = @ARG;
    ## the dirs in a message must be without effect ##
    $call = {
        'args'  => $args // '',
        'data'  => $body // '',
        'param' => {
            'public_dir'  => "$tmp/from-message",
            'private_dir' => "$tmp/from-message"
        }
    };
    return $code{$name}->();
}

sub find_entry {
    my $id = shift;
    return $code{'memory.entry.find'}->( { %{$dirs}, 'id' => $id } );
}

sub read_entry {
    my $id    = shift;
    my $found = find_entry($id);
    return $found if ref $found eq qw| HASH | and defined $found->{'error'};
    return undef  if not defined $found;
    return $code{'memory.entry.read'}->($found);
}

sub file_mode {
    my $path = shift;
    return ( stat($path) )[2] & 07777;
}

## public routing, id derivation, near entries, and collision safety ##
my $first = write_entry(
    'text' => "Alpha rollout plan\nschedule the generic rollout in stages" );
ok( !defined $first->{'error'}, 'public write succeeds' );
ok( $first->{'where'} eq qw| public | && $first->{'state'} eq qw| new |,
    'public write is routed and new' );
my $first_id = 'project-2026-12-16-alpha-rollout-plan';
ok( $first->{'id'} eq $first_id, 'kind and date prefix the project id' );
ok( -f "$public/$first_id.md",   'public entry uses the public directory' );
ok( file_mode("$public/$first_id.md") == 0664, 'public mode is 0664' );
my $first_content = slurp("$public/$first_id.md");
ok( $first_content =~ m{^  state: open$}m
        && $first_content =~ m{^  raised: 17000000000000000$}m,
    'new project has state and ntime metadata'
);

my $second = write_entry(
    'text' => "Alpha rollout plan\nschedule the generic rollout in stages" );
ok( $second->{'id'} eq "$first_id-2", 'an existing id gains a short suffix' );
ok( ( grep { $ARG eq $first_id } @{ $second->{'near'} } ),
    'a similar entry is returned as near' );
ok( slurp("$public/$first_id.md") eq $first_content,
    'the colliding write does not overwrite the first entry'
);

## body channel, private routing, and safe acknowledgement text ##
my $private_ack = command(
    'memory.cmd.write',
    'kind=project agent=tester',
    "Deployment credential\nprivate-marker belongs in the private tree"
);
my $private_id = 'project-2026-12-16-deployment-credential';
ok( $private_ack->{'mode'} eq qw| true |
        && $private_ack->{'data'} =~ m|^stored \Q$private_id\E private new|,
    'body channel text is stored privately'
);
ok( $private_ack->{'data'} =~ m|\[ token \]|,
    'the private acknowledgement names only the rule'
);
ok( index( $private_ack->{'data'}, 'private-marker' ) < 0,
    'the acknowledgement omits matched text' );
ok( file_mode("$private/$private_id.md") == 0600, 'private mode is 0600' );

## update, unknown frontmatter, and signature removal ##
my $with_unknown = $first_content;
$with_unknown =~ s{^  seen: .*$}{$&\n  custom: keep\nowner: alice}m;
$with_unknown .= "#,,,.,,,,.\n#TEST-SIGNATURE\n";
spew( "$public/$first_id.md", $with_unknown );
my $updated = write_entry(
    'id'   => $first_id,
    'text' => "Alpha rollout plan revised\nschedule "
        . "the revised rollout safely"
);
ok( $updated->{'state'} eq qw| updated | && !$updated->{'moved'},
    'an explicit id updates in place' );
my $updated_content = slurp("$public/$first_id.md");
ok( $updated_content =~ m{^  custom: keep$}m
        && $updated_content =~ m{^owner: alice$}m,
    'update preserves unknown frontmatter fields'
);
ok( index( $updated_content, '#,,' ) < 0
        && index( $updated_content, 'TEST-SIGNATURE' ) < 0,
    'update strips the old signature block'
);

## close and priority use the same preserving write path ##
my $closed = command( 'memory.cmd.close', $first_id );
ok( $closed->{'mode'} eq qw| true |
        && $closed->{'data'} eq "closed $first_id done",
    'close command succeeds'
);
my $closed_entry = read_entry($first_id);
ok( $closed_entry->{'metadata'}->{'state'} eq qw| done |,
    'close sets state to done' );
my $old_raised  = $closed_entry->{'metadata'}->{'raised'};
my $prioritized = command( 'memory.cmd.prio', "$first_id 3" );
my $prio_entry  = read_entry($first_id);
ok( $prioritized->{'mode'} eq qw| true |
        && $prio_entry->{'metadata'}->{'prio'} == 3,
    'priority command stores the new priority'
);
ok( $prio_entry->{'metadata'}->{'raised'} > $old_raised,
    'priority command refreshes raised with ntime'
);

## public to private update, tracking acknowledgement, and explicit reverse ##
$tracked = TRUE;
my $move_ack = command(
    'memory.cmd.write',
    "kind=project id=$first_id agent=tester",
    "Alpha rollout plan revised\nprivate-marker now requires private routing"
);
ok( $move_ack->{'mode'} eq qw| true |
        && $move_ack->{'data'} =~ m|\[ stays in the git history \]$|,
    'tracked public to private move acknowledges git history'
);
ok( index( $move_ack->{'data'}, 'private-marker' ) < 0,
    'move acknowledgement still omits matched text'
);
ok( !-e "$public/$first_id.md" && -f "$private/$first_id.md",
    'private update moves the public file' );

my $refused = command( 'memory.cmd.move', "$first_id public" );
ok( $refused->{'mode'} eq qw| false |
        && $refused->{'data'} =~ m|public move refused \[ token \]|,
    'classified private entry refuses a public move'
);
ok( index( $refused->{'data'}, 'private-marker' ) < 0
        && -f "$private/$first_id.md",
    'refusal leaks no match and leaves the entry private'
);
my $forced = command( 'memory.cmd.move', "$first_id public force" );
ok( $forced->{'mode'} eq qw| true | && -f "$public/$first_id.md",
    'force performs the explicit public move' );
ok( file_mode("$public/$first_id.md") == 0664,
    'public move restores public permissions'
);
my $back = command( 'memory.cmd.move', "$first_id private" );
ok( $back->{'data'} =~ m|\[ stays in the git history \]$|
        && -f "$private/$first_id.md",
    'explicit private move reports tracking and moves the file'
);
my $stays_private = write_entry(
    'id'   => $first_id,
    'text' => "Alpha rollout plan revised\nall deployment details are generic"
);
ok( $stays_private->{'where'} eq qw| private |,
    'an update never moves a private entry to public'
);

## refusal cases and symlink protection ##
ok( write_entry( 'text' => "  \n" )->{'error'} eq 'memory text is empty',
    'empty text is refused' );
ok( write_entry( 'text' => 'x' x ( 256 * 1024 + 1 ) )->{'error'} eq
        'memory text exceeds 256 KB',
    'text over 256 KB is refused'
);
ok( write_entry( 'id' => '../escape', 'text' => 'bad id' )->{'error'} eq
        'invalid entry id',
    'parent components in ids are refused'
);
ok( write_entry( 'id' => 'a/b', 'text' => 'bad id' )->{'error'} eq
        'invalid entry id',
    'slashes in ids are refused'
);
ok( write_entry( 'kind' => 'other', 'text' => 'unknown kind' )->{'error'} eq
        'invalid memory kind',
    'unknown kinds are refused'
);
ok( write_entry( 'id' => 'missing-entry', 'text' => 'missing update' )
        ->{'error'} eq 'entry not found',
    'an explicit missing id is not created silently'
);

spew( "$tmp/link-target.md", 'unchanged' );
symlink( "$tmp/link-target.md", "$public/linked.md" );
my $link_result = write_entry( 'id' => 'linked', 'text' => 'linked update' );
ok( $link_result->{'error'} eq 'symlink path refused'
        && slurp("$tmp/link-target.md") eq 'unchanged',
    'a symlink entry is refused without changing its target'
);
File::Path::make_path("$tmp/real-dir");
symlink( "$tmp/real-dir", "$tmp/link-dir" );
my $link_dir_result = $code{'memory.write'}->(
    {   'public_dir'  => "$tmp/link-dir",
        'private_dir' => $private,
        'agent'       => 'tester',
        'text'        => 'linked directory'
    }
);
ok( $link_dir_result->{'error'} eq 'symlink path refused',
    'a symlink directory component is refused'
);

## derived non-project kind and bounded near list ##
my $feedback = write_entry( 'text' => "Feedback: small acknowledgements\nHow "
        . "to apply: keep replies short" );
ok( $feedback->{'id'} =~ m|^feedback-|,
    'a missing kind is derived from simple text hints' );
for my $number ( 1 .. 4 ) {
    my $near
        = write_entry(
              'text' => "Shared rollout checklist variant $number\n"
            . 'schedule generic rollout checks with staging and verification'
        );
    ok( @{ $near->{'near'} } <= 3, "near list is bounded at write $number" );
}

ok( !glob("$public/.memory-write-*.tmp")
        && !glob("$private/.memory-write-*.tmp"),
    'atomic writes leave no temporary files'
);

ok( !-e "$tmp/from-message", 'dirs named in a message are ignored' );

## one tree for all agents : found in every folder, updated in place ##
{
    local $data{'memory'}{'cfg'}       = { 'write_private_dir' => $private };
    local $data{'system'}{'root_path'} = "$tmp/tree";
    my $folder = "$tmp/tree/data/ai-mem/other";
    File::Path::make_path($folder);
    spew( "$folder/feedback-kept.md",
              "---\nname: linked-name\ndescription: \"a \\\"quoted\\\" "
            . "title\"\nextra: 1\nmetadata:\n  type: feedback\n  "
            . "origin: x\n---\n\nbody\n#,,.,,\n#SIG\n" );
    my $reply = command( 'memory.cmd.prio', 'feedback-kept 2' );
    my $text  = slurp("$folder/feedback-kept.md") // '';
    ok( $reply->{'mode'} eq 'true' && $text =~ m|^  prio: 2$|m,
        'an entry of another agent is updated in its folder'
    );
    ok( !-e "$tmp/tree/data/ai-mem/shared", 'the update creates no copy' );
    ok( $text =~ m|^name: linked-name$|m,   'an update keeps the link name' );
    ok( $text =~ m|^metadata:\n(?:  .*\n)*  origin: x\n|m
            && $text =~ m|^extra: 1$|m,
        'unknown fields stay below their parent'
    );
    ok( $text =~ m|"quoted"| && $text !~ m|\\"|, 'quoted title unescaped' );
    ok( $text =~ m|^body$|m  && $text !~ m|SIG|, 'signature block dropped' );
    my $list = $code{'memory.entry.near'}
        ->( { 'title' => 'quoted title kept', 'where' => 'public' } );
    ok( !( grep {m|^private|} @{$list} ),
        'no private id for a public entry' );
}

{    ## p7c sends longer texts as body : words in front of it or as header ##
    foreach my $case (
        [   'front-words',
            {   'data' =>
                    "kind=feedback agent=claude front words\nsome text\n"
            }
        ],
        [   'header-words',
            {   'data'  => "header words\nsome text\n",
                'param' => { 'kind' => 'feedback', 'agent' => 'claude' }
            }
        ]
    ) {
        ( my $id, $call ) = @{$case};
        my $reply = $code{'memory.cmd.write'}->();
        my $text  = slurp("$public/feedback-$id.md") // '';
        ok( $reply->{'mode'} eq 'true'
                && $text =~ m|^  type: feedback$|m
                && $text !~ m|kind=|,
            "words reach the entry : $id"
        );
    }
}

{    ## append : by checksum, by id, stale and repeated parts ##
    $tracked = FALSE;
    my $ack
        = command( 'memory.cmd.write', 'kind=feedback', "long one\npart 1" );
    my ( $id, $sum ) = $ack->{'data'} =~ m|stored (\S+) public new (\S+)|;
    ok( ( $sum // '' ) =~ m|^[A-Z2-7]{7}$|, 'write returns a checksum' );
    my $file   = "$public/$id.md";
    my $add    = command( 'memory.cmd.append', '', "$sum\npart 2\n" );
    my ($next) = $add->{'data'} =~ m|appended \Q$id\E public (\S+)|;
    ok( defined $next && $next ne $sum, 'append by checksum, a new one' );
    my $again = command( 'memory.cmd.append', '', "$sum\npart 2\n" );
    ok( $again->{'mode'} eq 'false' && $again->{'data'} =~ m|\Q$next\E|,
        'the same part again is refused, with the current checksum'
    );
    command( 'memory.cmd.prio', "$id 2" );
    $data{'memory'}{'history_lines'} = undef;
    $add = command( 'memory.cmd.append', "$next part 3" );
    ok( $add->{'mode'} eq 'true',
        'a priority change or a restart keeps the checksum valid' );
    $add = command( 'memory.cmd.append', "$id part 4" );
    ok( $add->{'mode'} eq 'true', 'append by id' );
    ok( scalar( slurp($file) =~ m|part 1\npart 2\npart 3\npart 4\n| ),
        'all parts in order, once' );
    ok( scalar( slurp($file) =~ m|^  prio: 2$|m ), 'the priority is kept' );
    command( 'memory.cmd.append', "$id b\xc3\xa4r" );
    ok( scalar( slurp($file) =~ m|b\xc3\xa4r\n| ), 'umlauts are kept' );
    ok( command( 'memory.cmd.append', 'AAAAAAA text' )->{'mode'} eq 'false',
        'an unknown checksum is refused' );
    $add = command( 'memory.cmd.append', "$id private-marker here" );
    ok( $add->{'data'} =~ m|^appended \S+ private |
            && !-e $file
            && -f "$private/$id.md",
        'a private part moves the whole entry'
    );
}

{    ## the write history ##
    my $file = "$private/.memory-writes";
    ok( file_mode($file) == 0600, 'the history is private' );
    my @lines = split m|\n|, slurp($file);
    my $re
        = qr{^[A-Z2-7]{8,20} (?:write|append) (?:public|private) [A-Z2-7]{7} \S+$};
    ok( !( grep { $ARG !~ $re } @lines ),
        'base32 ntime, one line per write' );
    my ( $old, $new ) = map { ( split ' ' )[3] } @lines[ -2, -1 ];
    my $out = command( 'memory.cmd.history', '2' )->{'data'};
    ok( scalar( $out =~ m|\A\S* *\Q$new\E \* .*\n.*\Q$old\E   .*\n\z| ),
        'newest first, only the last checksum of an entry is marked'
    );
    $out = command( 'memory.cmd.history', $old )->{'data'};
    ok( scalar( $out =~ m|\Q$old\E   | ), 'an old checksum stays unmarked' );

    my $one = "ABCDEFGH write public AAAAAAA old-one\n";
    open( my $fh, '>:raw', $file ) or die $OS_ERROR;
    print {$fh} "broken line\n", $one x 5168;
    close($fh);
    $data{'memory'}{'history_lines'} = undef;
    command( 'memory.cmd.write', 'kind=feedback', "after many\ntext" );
    @lines = split m|\n|, slurp($file);
    ok( @lines == 2584 && $lines[-1] =~ m|feedback-after-many$|,
        'a long history is cut to the newest lines'
    );
    ok( file_mode($file) == 0600 && !-e "$file.new", 'and stays private' );
}

printf "memory.write tests : %d passed, %d failed\n", $pass, $fail;
CORE::exit( $fail ? 1 : 0 );

#,,.,,.,,,,,.,,..,,,,,.,,,.,,,,,.,..,,..,,..,,..,,...,...,,..,,,.,...,,,,,..,,
#RFFCZCNWY47TOCJQR2EBJROS6RQVVAZUCGP4OXRQNVSSN4UOXFHFDBQ6F2UPKM72WB243JN2FWLNQ
#\\\|HW6CKFDOXIQIE5HFHCEBAVDPZLY6XRQITI26UQ66U3FNGLW3ZH2 \ / AMOS7 \ YOURUM ::
#\[7]YVVWEBCB6U42B7ELTZ7WXULX2BX5N5QHOUWSQUYHWY3PDO2VZWDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
