#!/usr/bin/env perl

use v5.32.0;
use strict;
use warnings;
use English;
use utf8;
use Cwd        qw(abs_path);
use Encode     qw(decode);
use File::Path qw(make_path);
use File::Temp qw(tempdir);
use FindBin;
use constant { TRUE => 5, FALSE => 0 };

binmode( STDOUT, ':encoding(UTF-8)' );

my $script    = abs_path("$FindBin::RealBin/../p7-dir-menu");
my $passed    = 0;
my $failed    = 0;
my $temporary = tempdir( CLEANUP => 1 );
my $root      = "$temporary/root";
my $many      = "$root/many";
my $home      = "$temporary/fake home";

make_path(
    "$root/alpha dir", "$root/Zebra",
    "$root/A&B",       "$root/<tag>",
    "$root/under_dir", "$root/quote'dir",
    "$root/Ångström",  "$root/.hidden_dir",
    $many,             "$home/sub dir",
);

for my $name (
    'file space.txt', 'a&b.txt',     'quote\'file', '<file>',
    'double"file',    'under_score', 'café',        'apple',
    'zebra',          '.hidden_file',
) {
    create_file("$root/$name");
}
create_file("$root/.hidden_dir/inside");
create_file("$home/home file");
create_file("$home/sub dir/nested file");
make_path("$many/visible directory child");
for my $number ( 0 .. 204 ) {
    create_file( sprintf( '%s/file-%03d', $many, $number ) );
}
symlink( '.', "$root/loop" )
    or die "cannot create directory symlink: $OS_ERROR";

ok_test( -x $script, 'script is executable' );

my ( $xml, $status ) = run_menu($root);
ok_test( $status == 0,          'menu command succeeds' );
ok_test( xml_is_balanced($xml), 'xml tags are balanced' );
ok_test(
    $xml =~ m{\A<openbox_pipe_menu>\n  <item label="open folder">},
    'open folder is the first item',
);
ok_test(
    contains(
        $xml,
        '<command>pcmanfm ' . xml_escape( shell_quote($root) ) . '</command>'
    ),
    'open folder quotes its command path',
);
ok_test( contains( $xml, '<separator/>' ), 'separator follows open folder' );
ok_test(
    position( $xml, 'label="alpha dir/"' )
        < position( $xml, 'label="Zebra/"' ),
    'directories sort case-insensitively',
);
ok_test(
    position( $xml, 'label="apple"' ) < position( $xml, 'label="zebra"' ),
    'files sort case-insensitively',
);
ok_test(
    position( $xml, 'label="Zebra/"' ) < position( $xml, 'label="apple"' ),
    'directories precede files',
);
ok_test( contains( $xml, 'label="A&amp;B/"' ), 'ampersand is xml-escaped' );
ok_test(
    contains( $xml, 'label="&lt;tag&gt;/"' ),
    'angle brackets are xml-escaped'
);
ok_test( contains( $xml, 'label="quote&apos;dir/"' ),
    'apostrophe is xml-escaped' );
ok_test( contains( $xml, 'label="double&quot;file"' ),
    'double quote is xml-escaped' );
ok_test(
    contains( $xml, 'label="under__score"' ),
    'underscore is doubled in file label'
);
ok_test(
    contains( $xml, 'label="under__dir/"' ),
    'underscore is doubled in directory label'
);
ok_test( contains( $xml, 'label="café"' ), 'utf-8 file name is preserved' );
ok_test(
    contains( $xml, 'label="Ångström/"' ),
    'utf-8 directory name is preserved'
);

my $quoted_directory = "$root/quote'dir";
my $expected_menu
    = '<menu id="'
    . xml_escape("p7-dir:$quoted_directory")
    . '" label="quote&apos;dir/" execute="'
    . xml_escape( "$script " . shell_quote($quoted_directory) ) . '"/>';
ok_test( contains( $xml, $expected_menu ),
    'nested menu uses absolute script and shell quoting' );

my $quoted_file = "$root/quote'file";
ok_test(
    contains(
        $xml,
        '<command>xdg-open '
            . xml_escape( shell_quote($quoted_file) )
            . '</command>'
    ),
    'file command quotes embedded apostrophe',
);
ok_test( contains( $xml, 'label="loop/"' ),
    'directory symlink is listed as a directory' );
ok_test(
    !contains( $xml, '.hidden_file' ),
    'hidden file is skipped by default'
);
ok_test(
    !contains( $xml, '.hidden_dir' ),
    'hidden directory is skipped by default'
);

my ($all_xml) = run_menu( '-a', $root );
ok_test( contains( $all_xml, 'label=".hidden__file"' ),
    '-a includes hidden files' );
ok_test( contains( $all_xml, 'label=".hidden__dir/"' ),
    '-a includes hidden directories' );
ok_test(
    !contains( $all_xml, 'label="./"' ),
    '-a excludes current directory entry'
);
ok_test( xml_is_balanced($all_xml), 'hidden-entry xml is balanced' );

my ($many_xml) = run_menu($many);
my $file_count = () = $many_xml =~ m{<item label="file-}g;
ok_test( $file_count == 200, 'file group is limited to 200 entries' );
ok_test( contains( $many_xml, '<item label="[ 5 more ]"/>' ),
    'overflow reports remaining file count' );
ok_test(
    !contains( $many_xml, 'label="file-204"' ),
    'entries beyond the limit are omitted'
);
ok_test( xml_is_balanced($many_xml), 'limited-menu xml is balanced' );

my ($missing_xml) = run_menu("$temporary/missing");
ok_test( is_unreadable($missing_xml),
    'missing directory returns not-readable menu' );

my $unreadable = "$temporary/unreadable";
make_path($unreadable);
create_file("$unreadable/secret file");
chmod( 0000, $unreadable ) or die "cannot make fixture unreadable: $OS_ERROR";
my ($unreadable_xml) = run_menu($unreadable);
chmod( 0700, $unreadable )
    or die "cannot restore fixture permissions: $OS_ERROR";
ok_test( is_unreadable($unreadable_xml),
    'unreadable directory returns not-readable menu' );
ok_test( xml_is_balanced($unreadable_xml), 'not-readable xml is balanced' );

local $ENV{HOME} = $home;
my ($home_xml) = run_menu('~');
ok_test(
    contains(
        $home_xml,
        '<command>pcmanfm ' . xml_escape( shell_quote($home) ) . '</command>'
    ),
    'tilde expands to fake home',
);
ok_test( contains( $home_xml, 'label="home file"' ),
    'tilde lists fake home contents' );
my ($nested_home_xml) = run_menu('~/sub dir');
ok_test( contains( $nested_home_xml, 'label="nested file"' ),
    'tilde slash path expands to fake home' );

my ( $help_xml, $help_status ) = run_menu('-h');
ok_test( $help_status == 0 && $help_xml =~ m{\Ausage:}, '-h prints usage' );

say ":: $passed passed, $failed failed";
exit( $failed == 0 ? 0 : 1 );

sub run_menu {
    my (@arguments) = @_;
    open( my $handle, '-|', $script, @arguments )
        or die "cannot run $script: $OS_ERROR";
    binmode( $handle, ':raw' );
    local $INPUT_RECORD_SEPARATOR;
    my $output = <$handle>;
    close($handle);
    my $child_status = $CHILD_ERROR >> 8;
    $output = '' if !defined $output;
    return ( decode( 'UTF-8', $output ), $child_status );
}

sub create_file {
    my ($path) = @_;
    open( my $handle, '>', $path ) or die "cannot create $path: $OS_ERROR";
    print {$handle} "fixture\n";
    close($handle) or die "cannot close $path: $OS_ERROR";
}

sub xml_is_balanced {
    my ($xml) = @_;
    my @stack;
    my $saw_tag = FALSE;

    while ( $xml =~ m{<\s*(/?)\s*([A-Za-z_][\w:-]*)([^<>]*)>}g ) {
        my ( $closing, $name, $remainder ) = ( $1, $2, $3 );
        $saw_tag = TRUE;
        next if $remainder =~ m{/\s*\z};
        if ($closing) {
            return FALSE if !@stack || pop(@stack) ne $name;
        } else {
            push @stack, $name;
        }
    }
    return $saw_tag && !@stack;
}

sub is_unreadable {
    my ($xml) = @_;
    return $xml eq "<openbox_pipe_menu>\n  <item label=\"[ "
        . "not readable ]\"/>\n</openbox_pipe_menu>\n";
}

sub contains {
    my ( $text, $fragment ) = @_;
    return index( $text, $fragment ) >= 0;
}

sub position {
    my ( $text, $fragment ) = @_;
    my $position = index( $text, $fragment );
    die "missing expected fragment: $fragment\n" if $position < 0;
    return $position;
}

sub xml_escape {
    my ($text) = @_;
    $text =~ s|&|&amp;|g;
    $text =~ s|<|&lt;|g;
    $text =~ s|>|&gt;|g;
    $text =~ s|"|&quot;|g;
    $text =~ s|'|&apos;|g;
    return $text;
}

sub shell_quote {
    my ($text) = @_;
    $text =~ s{'}{'\\''}g;
    return "'$text'";
}

sub ok_test {
    my ( $condition, $name ) = @_;
    if ($condition) {
        $passed++;
        say "ok   : $name";
    } else {
        $failed++;
        say "FAIL : $name";
    }
}

#,,.,,,.,,.,.,...,,..,,,,,...,,,,,.,,,,,,,,..,..,,...,...,...,..,,,..,..,,,.,,
#3S3Y4NHCIZGW6U2MUX63UB3VWX4EHU2Y4VMAENDW4KEE57LKHNTLQJTPWCQPIFLLDM5WHBIIHC37M
#\\\|BFE37LBAERQN55MB26FH5K5FXLEKXOUSYQ26XR26VILFTXVCHBC \ / AMOS7 \ YOURUM ::
#\[7]ASQ7YSSBPALFTLVPK2CGZA2ZJVJ34G45XNTFCA3SBKFHNOZFUUDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
