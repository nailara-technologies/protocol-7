#!/usr/bin/perl
## [:< ##
## perl module install output must not send empty lines to the zenka log ##

use v5.32;
use strict;
use warnings;
use English qw| -no_match_vars |;
use open    qw| :encoding(UTF-8) |;
use Cwd     qw| abs_path |;
use FindBin qw| $Bin |;
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data );

sub load_module {
    my $name = shift;
    my $path = "$root/src/$name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    my $cref = eval "sub {\n# line 1 \"$name\"\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
    return $cref;
}

load_module($ARG) for qw|
    base.logs
    base.perlmod.install
    |;

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @_;
    if ($condition) {
        $pass++;
        print "ok     - $label\n";
    } else {
        $fail++;
        print "NOT OK - $label\n";
    }
}

my ( @warnings, @log_messages );
local $SIG{'__WARN__'} = sub { push @warnings, $_[0] };
$code{'base.caller'}       = sub { return qw| perlmod-install-output-test | };
$code{'base.format_error'} = sub { return $_[0] // '' };
$code{'base.s_warn'}       = sub { return TRUE };
$code{'base.log'}          = sub {
    push @log_messages, $_[1];
    return defined $_[1];
};
$code{'base.buffer.add_line'}             = sub { return TRUE };
$code{'base.perlmod.loaded'}              = sub { return TRUE };
$code{'base.debian.install_package'}      = sub { return FALSE };
$code{'base.perlmod.install_cpan_module'} = sub { return 1 };
$code{'file.temp'} = sub { return qw| /unused/pm-src | };

$data{'system.bin_path.cpanm'}    = qw| /unused/cpanm |;
$data{'system.root_path'}         = $root;
$data{'system.host.os.dist.name'} = qw| debian |;
$data{'perlmod.install.stats'}    = {};

{

    package AMOS7::deps::module;
    our $output_handler;

    sub load_known_deps {
        return {
            qw| P7Test::Installer | => {
                'debian' => [qw| libimager-perl cpan:P7Test::Installer |],
                'pm_src' => [qw| installer-stub |],
            },
        };
    }

    sub install_pm_src {
        $output_handler->(undef);
        $output_handler->('');
        $output_handler->(q|stub installer diagnostic|);
        return 0;
    }
}

my $result     = $code{'base.perlmod.install'}->(qw| P7Test::Installer |);
my @undef_logs = grep { not defined $ARG } @log_messages;
my @diagnostics
    = grep { defined $ARG and $ARG =~ m|cpanm : stub installer diagnostic| }
    @log_messages;
my @empty_cpanm_logs
    = grep { defined $ARG and $ARG =~ m|cpanm :\s*$| } @log_messages;

ok( @warnings == 0 && @undef_logs == 0,
    'undefined and empty installer lines cause no log warnings' );
ok( @diagnostics == 1 && @empty_cpanm_logs == 0,
    'a real diagnostic is logged once and empty cpanm lines are dropped' );
ok( ref $result eq qw| HASH |
        && $result->{'failed_cpan'}[0] eq qw| P7Test::Installer |,
    'the installer result still propagates after output filtering'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,,,,.,.,,.,,.,,,.,.,,,.,.,,,..,,...,,.,,,..,..,,...,...,,..,,,.,,,,,..,,.,,,
#MWXGQPKMKO3K4HVZNTNUB3ZB6GKJBP23OAC3N6I6M3LZ4FPR4VZAGCJAG4A7MRNYKVCWHWAYJXKWK
#\\\|5D7BO7MIUPXE3QPZRCJ525JBIS7ELU7DWDSNMWO6XAIBBI4BHOS \ / AMOS7 \ YOURUM ::
#\[7]HHXLCBCSRZQCS2PXMFLFOSJIOYG4SHCUVEOC3Z7UTFOTMTFHNODI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
