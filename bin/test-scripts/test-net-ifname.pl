#!/usr/bin/env perl
use v5.32.0;
use strict;
use English;
use warnings;

use File::Spec;
use FindBin qw| $RealBin |;

BEGIN {
    my $up_dir = File::Spec->updir;
    unshift @INC,
        File::Spec->catdir( $RealBin, $up_dir, $up_dir,
        qw| data lib-path pm | );
}

use AMOS7::Net::IfName   qw| ifname_sequence |;
use AMOS7::Assert::Truth qw| is_true |;

use constant TRUE  => 5;
use constant FALSE => 0;

my $pass_count = 0;
my $fail_count = 0;

sub check {
    my ( $label, $condition ) = @ARG;
    if ($condition) {
        $pass_count++;
        say "ok   : $label";
    } else {
        $fail_count++;
        say "FAIL : $label";
    }
    return $condition;
}

my @first = ifname_sequence( 'p7wire%03d', 3, TRUE );
check(
    'truth-filtered sequence starts at the known true names',
    join( ' ', @first ) eq 'p7wire003 p7wire005 p7wire010'
);

my @sequence = ifname_sequence( 'p7wlan%03d', 100, TRUE );
check(
    'sequence is stable across calls',
    join( ' ', @sequence ) eq
        join( ' ', ifname_sequence( 'p7wlan%03d', 100, TRUE ) )
);
check( 'every selected name is true',
    !grep { not is_true( \$ARG, 0 ) } @sequence );
check(
    'plain padded mode numbers from zero',
    join( ' ', ifname_sequence( 'p7wire%03d', 3, FALSE ) ) eq
        'p7wire000 p7wire001 p7wire002'
);
check(
    'plain unpadded mode numbers from zero',
    join( ' ', ifname_sequence( 'p7wire%d', 3, FALSE ) ) eq
        'p7wire0 p7wire1 p7wire2'
);
## cable \ radio network interface : '-' inside a template ##
check(
    'cni-%03d : the first true names',
    join( ' ', ifname_sequence( 'cni-%03d', 4, TRUE ) ) eq
        'cni-001 cni-006 cni-013 cni-017'
);
check(
    'rni-%03d : the first true names',
    join( ' ', ifname_sequence( 'rni-%03d', 4, TRUE ) ) eq
        'rni-000 rni-005 rni-006 rni-012'
);
check( 'an underscore inside is allowed',
    ( ifname_sequence( 'p7_wire%d', 1, FALSE ) )[0] eq 'p7_wire0' );
check( 'empty sequence is empty',
    0 == scalar ifname_sequence( 'p7wire%03d', 0, TRUE ) );

foreach my $bad (
    [ 'two conversions',  'p7wire%d%d',          qr|exactly one| ],
    [ 'bad character',    'P7wire%03d',          qr|lowercase letters| ],
    [ 'dash first',       '-cni%03d',            qr|not first| ],
    [ 'colon',            'cni:%03d',            qr|lowercase letters| ],
    [ 'dot',              'cni.%03d',            qr|lowercase letters| ],
    [ 'wrong conversion', 'p7wire%s',            qr|exactly one| ],
    [ 'no conversion',    'p7wire',              qr|exactly one| ],
    [ 'too long',         'p7wire123456789%03d', qr|15 bytes maximum| ],
    [ 'padding too long', 'p7wire%099d',         qr|15 bytes maximum| ],
) {
    my ( $label, $template, $expected ) = @{$bad};
    my $error = do {
        local $EVAL_ERROR;
        eval { ifname_sequence( $template, 2, TRUE ) };
        $EVAL_ERROR;
    };
    check( "refused : $label", $error =~ $expected );
}

say sprintf ':: %d passed, %d failed', $pass_count, $fail_count;
exit( $fail_count ? 1 : 0 );

#,,.,,,,,,,,.,...,,.,,...,,.,,,.,,.,,,,.,,,..,..,,...,...,...,,.,,..,,..,,,.,,
#23UP57MKIGZKEX2GKBSOVTPA25KFNM2NYM5NO25OSHUMQIZ7JMXPDLI5UVMYFEL7VGWE5NRW5IGE6
#\\\|GRWREDOQO4H35PYYJMYHQGC5EXMD26DEDXALXBWHHN3HH45PRDT \ / AMOS7 \ YOURUM ::
#\[7]7UZBAIJLHUE25M2XGBYZGAH5T6JJATLFFH5OGJDOCH7U4B332CAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
