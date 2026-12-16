#!/usr/bin/env perl

## repair mode : a file whose signature does not hold is never counted valid

use v5.32;
use warnings;
use English;
use FindBin;
use lib "$FindBin::RealBin/../../data/lib-path/pm";
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use File::Spec::Functions     qw| catfile |;

use constant { TRUE => 5, FALSE => 0 };

our ( %code, %data, %colors );
$colors{$ARG} = '' for qw| p7_fg_0004 p7_fg_0003 B01 reset |;
$data{'system'}{'zenka'}{'verbosity'}{'console'} = 0;
my ( $passed, $failed, @log ) = ( 0, 0 );

sub ok {
    my ( $good, $name ) = @ARG;
    $good     ? $passed++        : $failed++;
    say $good ? "  ok   : $name" : "  FAIL : $name";
}

sub compile {
    my $name = shift;
    my $path = "$FindBin::RealBin/../../src/$name";
    open my $fh, '<:encoding(UTF-8)', $path or die "$name : $OS_ERROR";
    my $text = do { local $RS = undef; <$fh> };
    $text =~ s|\n#,[,.].*\z||s;
    $code{$name} = eval 'sub {' . p7_syntax__translate($text) . "\n}"
        or die "$name : $EVAL_ERROR";
}

my ( $answer, $report );
$code{'base.log'}  = sub { push @log, $ARG[1]; TRUE };
$code{'base.logs'} = sub { shift; push @log, sprintf shift, @ARG; TRUE };
$code{'base.sort'}                  = sub { sort keys $ARG[0]->%* };
$code{'event.once'}                 = sub {TRUE};
$code{'file.slurp'}                 = sub { $ARG[1]->$* = 'text'; TRUE };
$code{'file.put_bin'}               = sub {TRUE};
$code{'base.parser.ellipse_center'} = sub { $ARG[0] };
$code{'source.extract_sig_body'}
    = sub { { 'was-present' => TRUE, 'structure-was-valid' => TRUE } };
$code{'source.signature_valid'}  = sub { return ( $answer, $report ) };
$code{'source.verify_and_strip'} = sub {
    { 'status' => $answer ? 'valid' : 'invalid', 'report' => $report }
};
compile('sourcecode.verify_file_list');

sub counts {
    ( my $mode, $answer, $report ) = @ARG;
    @log = ();
    my $c = $code{'sourcecode.verify_file_list'}
        ->( ['a.file'], '/tmp', 0, $mode, 'key' );
    return join ' ',
        map { $c->{"${ARG}_count"} } qw| valid unverified invalid |;
}

ok( counts( 'repair', TRUE, { 'signature-is-valid' => TRUE } ) eq '1 0 0',
    'a right signature is valid' );
ok( counts( 'repair', TRUE, { 'signature-is-valid' => FALSE } ) eq '0 1 0',
    'a wrong signature is not' );
ok( ( grep {m|signature wrong, not verified|} @log ), '  :.. and is named' );
ok( counts(
        'repair', TRUE,
        {   'signature-is-valid'       => FALSE,
            'repaired'                 => TRUE,
            'repaired-signature-valid' => FALSE
        }
    ) eq '0 1 0',
    'repaired without a right signature is unverified'
);
ok( ( grep {m|repaired, not verified|} @log ), '  :.. and is named' );
ok( counts(
        'repair', TRUE,
        { 'repaired' => TRUE, 'repaired-signature-valid' => TRUE }
    ) eq '1 0 0',
    'repaired with a right signature is valid'
);
ok( counts( 'repair', TRUE, undef ) eq '0 1 0', 'no report is no proof' );
ok( counts( 'strict', TRUE, { 'signature-is-valid' => TRUE } ) eq '1 0 0',
    'strict : valid as before' );
ok( counts( 'strict', FALSE, { 'signature-is-valid' => FALSE } ) eq '0 0 1',
    'strict : invalid as before' );

printf "\nrepair mode tests : %d passed, %d failed\n", $passed, $failed;
exit( $failed ? 1 : 0 );

#,,,,,..,,,,.,,,,,,,,,,,,,,,.,,..,.,.,,.,,...,..,,...,...,...,,.,,.,.,...,..,,
#B4XHBIBPKZRA7PR4A3TYT3ZJDC4LQSIH3GRKYYH5RYZ6DOPCET56OUQG3LUKHWVWGPNHMLG4AV7RK
#\\\|VF4YWZHXJB7TH46TIVKRZ6REG7VIQ2UAEFAIQRXKR35XUK4X3YL \ / AMOS7 \ YOURUM ::
#\[7]LNLPNAANSA6FJJ72ZIEXJTEZZTKVOE7E74D6BDAAL6HAYQHIB4BQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
