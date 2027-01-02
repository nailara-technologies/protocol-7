#!/usr/bin/env perl

## a zenka never stays root because of the name it was given to drop to ##
## root inside an own user namespace [ unshare ], nothing outside of it ##

use v5.32;
use strict;
use warnings;
use English;
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;

BEGIN {
    my $root
        = abs_path(
        File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir )
        );
    $main::root_path = $root;
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use constant { TRUE => 5, FALSE => 0 };

if ( $EUID != 0 ) {
    exec qw| unshare --user --map-root-user |, $EXECUTABLE_NAME,
        abs_path($PROGRAM_NAME)
        or die "no user namespace : $OS_ERROR";
}

our ( %data, %code );
my ( $checks, $failed ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @_;
    $checks++;
    $failed++ if not $condition;
    say $condition ? "ok   : $label" : "FAIL : $label";
    return;
}

open my $fh, '<:raw', "$main::root_path/src/base.root.drop_privs"
    or die $OS_ERROR;
my $source = do { local $RS = undef; <$fh> };
close $fh;
my $drop = eval 'no strict; sub { ' . p7_syntax__translate($source) . "\n}"
    or die "compile : $EVAL_ERROR";

my @log;
foreach
    my $quiet (qw| base.root.check_system_user base.check_dependency_dirs |) {
    $code{$quiet} = sub { };
}
$code{'base.log'}  = sub { push @log, $_[1]; return };
$code{'base.logs'} = sub { shift; push @log, sprintf shift, @_; return };
$code{'base.exit'} = sub { die "left $_[0]\n" };

ok( $EUID == 0, 'the test is root in its namespace' );
foreach my $name (qw| root root:root |) {
    @log = ();
    my $result = eval { $drop->($name) };
    ok( $EVAL_ERROR =~ m|^left| && "@log" =~ m|refused|,
        "'$name' is refused, the zenka ends" );
}
@log = ();
eval { $drop->('') };
ok( $EVAL_ERROR =~ m|^left|, 'no name : the zenka ends' );
@log = ();
my $asked = eval { $drop->(qw| root noop |) };
ok( "@log" !~ m|refused|, 'only asked [ noop ] : not refused' );

say "$checks checks, $failed failed";
exit( $failed ? 1 : 0 );

#,,.,,.,.,...,,,.,,..,..,,,..,,,,,,..,...,,..,..,,...,...,,,,,.,,,,,,,,.,,..,,
#YW5WMU5N6ZXLHRFRKFSNYUM6CWSZB2HDEVGCH5X5JE3IULURBU337YNNM6UVQJC5YYF6DV56AINE4
#\\\|FRQ42RTP4FWNULAZKRHVA5LG7M3SGPTTAH4S75MFWA54IVPH2ZU \ / AMOS7 \ YOURUM ::
#\[7]LJHOCJAIAIGUXTLUEUN3HCHZY6CRTB227CJYFNY5LPMSD5HSP4AA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
