#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use FindBin     qw| $RealBin |;
use Crypt::Misc qw| encode_b32r decode_b32r |;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );
unshift @INC, "$root/data/lib-path/pm";
require AMOS7;
require AMOS7::Assert::Truth;
our %code;
our %data;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub translate_code {
    my $source = shift;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $source =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $source;
}

sub load_module {
    my $name = shift;
    my $path = File::Spec->catfile( $root, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $source = <$fh>;
    close $fh;
    $source =~ s{\n#[^\n]*\z}{\n} while $source =~ m{\n#[,\[\\|:][^\n]*\z};
    my @segments = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $source, -1;

    for ( my $index = 0; $index < @segments; $index += 2 ) {
        $segments[$index] = translate_code( $segments[$index] );
    }
    my $sub = eval "sub { ${\(join '', @segments)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

## epoch_v7 : every epoch of the format has an ending that is true, and the ##
## text can be read back                                                    ##

$data{'regex'}{'base'}{'base_32'} = '[A-Z2-7]';
$code{'base.ntime.epoch_dec'} = sub {319.7};
load_module($ARG)
    foreach qw| base.ntime.epoch_timestamp base.ntime.harmonized_epoch |;
my $text  = $code{'base.ntime.harmonized_epoch'};
my $stamp = $code{'base.ntime.epoch_timestamp'};

ok( $text->(319) eq 'V7L36QA1000', 'a known epoch keeps its text' );
ok( $text->() eq 'V7L36QA1000',    'the current one without a parameter' );
ok( $text->(0) eq 'V7L4C7Y1100',   'the first epoch' );

## the ones that had no ending as long as only 13 of 16 were tried ##
ok( scalar AMOS7::Assert::Truth::is_true( $text->($ARG), 0, 1 ),
    sprintf( 'epoch %d is true : %s', $ARG, $text->($ARG) )
) foreach 880, 1493, 2641, 2674;

my $step = ( $ARGV[0] // '' ) eq 'all' ? 1 : 89;    ## all : a minute ##
my ( $checked, $open, $wrong ) = ( 0, 0, 0 );
for ( my $epoch = 0; $epoch <= 385279; $epoch += $step ) {
    my $name = $text->($epoch);
    $checked++;
    $open++ if not scalar AMOS7::Assert::Truth::is_true( $name, 0, 1 );
    $wrong++
        if ( $stamp->($name) // -1 ) != $epoch
        or ( $stamp->( substr( $name, 0, 7 ) ) // -1 ) != $epoch;
}
ok( !$open,  "every one of $checked epochs is true" );
ok( !$wrong, '.. and is read back, with its ending and without' );
ok( $stamp->('<V7L36QA1000>') == 319, 'the older form in < > is read' );
{
    my $refused = 0;
    local $SIG{'__WARN__'} = sub { $refused++ };
    $stamp->($ARG)
        foreach '<V7L36QA1000', 'V7L36QA1000>', 'V7L36QA10000',
        'V7L36QA100';
    ok( $refused == 4, 'half a bracket or another length is refused' );
}

say "epoch v7 : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,,,,,,,,,,.,,,..,,..,.,.,.,.,.,,,,..,.,.,..,,...,..,,..,,,.,,.,,,..,,.,,,
#COJ5QXCPVGNSRL5URTJJY74DRQT6W776FGJUI7TSETFSMPWN3F4AIV2GWESEORO4LLU5XTRKOV2Q6
#\\\|AR3TGTOZ5RNRB7T3AABQCPTWRISIO6U7PTC6OLWPAZYUFQ42HKR \ / AMOS7 \ YOURUM ::
#\[7]HWOIHAHI6PWPEORMXXAXRN6LAOQCSW65TG2NMJV2WIMFPR5P6SBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
