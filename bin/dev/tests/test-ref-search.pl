#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = abs_path(
    File::Spec->catdir(
        $RealBin, File::Spec->updir, File::Spec->updir, File::Spec->updir
    )
);
our %code;
our %data;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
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
    my $sub = eval "use utf8; use open qw| :encoding(UTF-8) "
        . "|; sub { ${\(join '', @segments)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}
load_module($ARG) for qw| ref-search.parse_args ref-search.decode_response
    ref-search.provider.openverse ref-search.provider.pexels ref-search.prefilter
    ref-search.dedup ref-search.rank ref-search.policy ref-search.record |;

my $opt
    = $code{'ref-search.parse_args'}->( '"a kitten in nature" count=4 '
        . 'start=200 subject=cat '
        . 'min_px=1024 mode=litter '
        . 'origin=zenka :loose:' );
ok( $opt->{'query'} eq 'a kitten in nature', 'quoted query parsing' );
ok( $opt->{'count'} == 4 && $opt->{'start'} == 200 && $opt->{'loose'},
    'numeric options and loose flag' );
ok( $opt->{'subject'} eq 'cat'
        && $opt->{'mode'} eq 'litter'
        && $opt->{'origin'} eq 'zenka',
    'subject, mode and origin parsing'
);
ok( $code{'ref-search.parse_args'}->('kitten count=0')->{'error'},
    'zero count refused' );
ok( $code{'ref-search.parse_args'}->('kitten mode=other')->{'error'},
    'unknown mode refused' );

## provider replies, inline : no unsigned data files ##
my %fixture = (
    'openverse' => <<'FIXTURE_END',
{"result_count":2,"results":[{"id":"a","title":"kitten","foreign_landing_url":"https://example.test/a","creator":"Alice","url":"https://images.test/a.jpg","thumbnail":"https://images.test/a-thumb.jpg","width":2400,"height":1600,"license":"cc0","license_version":"1.0"},{"id":"bad","url":"not-a-url"}]}
FIXTURE_END
    'pexels' => <<'FIXTURE_END',
{"total_results":1,"photos":[{"id":42,"width":3000,"height":2000,"url":"https://pexels.test/42","photographer":"Bob","alt":"cat outdoors","src":{"original":"https://images.test/b.jpg","medium":"https://images.test/b-medium.jpg"}}]}
FIXTURE_END
);

foreach my $provider (qw| openverse pexels |) {
    my $body  = $fixture{$provider};
    my $items = $code{"ref-search.provider.$provider"}->($body);
    ok( ref $items eq 'ARRAY' && @$items == 1,
        "$provider fixture normalisation"
    );
    ok( $items->[0]{'w'} >= 2000 && $items->[0]{'page'} =~ m|^https:|,
        "$provider size and page fields" );
    ok( length $items->[0]{'author'} && length $items->[0]{'license'},
        "$provider author and license fields" );
}
my $small   = { 'w' => 512,  'h' => 512 };
my $good    = { 'w' => 2000, 'h' => 1400 };
my $metrics = {
    'decoded'         => TRUE,
    'sharpness'       => 50,
    'subject_present' => TRUE,
    'subject_area'    => 0.31
};
ok( $code{'ref-search.prefilter'}->( $small, $opt, $metrics ) =~ m|min_px|,
    'original short side filter' );
ok( !$code{'ref-search.prefilter'}->( $good, $opt, $metrics ),
    'passing prefilter metrics' );
$metrics->{'subject_area'} = 0.29;
ok( $code{'ref-search.prefilter'}
        ->( $good, { %$opt, 'loose' => FALSE }, $metrics ) =~ m|30 percent|,
    'strict subject area is 30 percent'
);
$metrics->{'subject_area'} = 0.4;
my @dup = (
    { %$good, 'dhash' => 'aaaaaaaabbbbcccc' },
    { %$good, 'dhash' => 'aaaaaaaabbbbcccd' },
    { %$good, 'dhash' => '0000000011112222' }
);
my $kept = $code{'ref-search.dedup'}->( \@dup, 5 );
ok( @$kept == 2, 'dHash hamming deduplication' );
my @rank = (
    {   'query_score'  => 0.2,
        'like_score'   => 0.8,
        'sharpness'    => 40,
        'subject_area' => 0.4
    },
    {   'query_score'  => 0.9,
        'like_score'   => 0.1,
        'sharpness'    => 40,
        'subject_area' => 0.4
    }
);
my $scene = $code{'ref-search.rank'}->( \@rank, 'scene' );
ok( $scene->[0]{'query_score'} == 0.9, 'scene ranking weights query' );
my $litter = $code{'ref-search.rank'}->( \@rank, 'litter' );
ok( $litter->[0]{'like_score'} == 0.8, 'litter ranking weights references' );
ok( !$code{'ref-search.policy'}->( 'user', FALSE )->{'error'},
    'user origin accepts api providers' );
ok( $code{'ref-search.policy'}->( 'zenka', FALSE )->{'note'}
        =~ m|pexels skipped|,
    'absent pexels key is noted'
);
ok( $code{'ref-search.policy'}->( 'browser', TRUE )->{'error'},
    'browser origin policy rejected' );

my $dir  = tempdir( CLEANUP => 1 );
my $path = File::Spec->catfile( $dir, 'image.jpg' );
open my $image, '>', $path or die $OS_ERROR;
close $image;
my $why = $code{'ref-search.record'}->(
    $path,
    {   'full'     => 'https://images.test/a.jpg',
        'page'     => 'https://example.test/a',
        'license'  => 'cc0',
        'author'   => 'Alice',
        'provider' => 'openverse',
        'bmw384'   => 'BMW-TEST',
        'score'    => 0.5,
        'reason'   => 'fixture'
    }
);
ok( !$why && -f "$path.p7", 'native record writing' );
open my $record, '<', "$path.p7" or die $OS_ERROR;
my $record_body = do { local $INPUT_RECORD_SEPARATOR = undef; <$record> };
close $record;
ok( $record_body =~ m|source_url = 'https://images.test/a.jpg'|
        && $record_body =~ m|checksum = 'BMW-TEST'|,
    'record provenance and BMW checksum'
);

say "pass $pass : fail $fail";
exit( $fail ? 1 : 0 );

#,,,,,,.,,.,.,..,,,.,,.,,,.,.,.,,,.,.,,.,,.,.,..,,...,...,...,,,,,..,,.,.,.,.,
#3ELOKQG72U7MNKSASM6RJASKEWC4YL2NGMKUAIERB2GRBOB6KYFFIITSOOFO6AY3EXPRHI4MYDGFC
#\\\|QFTNYBBMEMFCG4ZX5HFTLLPBB72L3L36RW4UIYQ5PDCIJYFWHBL \ / AMOS7 \ YOURUM ::
#\[7]NHWYQFYIAFETNXLC4PP6UEEORHQRIWWBQZDJAJ3ZEACY6QSYKSCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
