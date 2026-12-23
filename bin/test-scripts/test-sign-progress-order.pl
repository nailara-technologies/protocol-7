#!/usr/bin/perl
use v5.32.0;
use strict;
use English;
use warnings;
use utf8;

## sign-gate progress : one sorted pass, also when formatting retries ##

use File::Spec;
use Cwd        qw| abs_path |;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;

my $root = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );
my $format_code = "$root/bin/format-code";
my $work_dir    = tempdir(
    'sign-progress-order-XXXXXX',
    'TMPDIR'  => 1,
    'CLEANUP' => 1
);
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $cond, $name ) = @ARG;
    if   ($cond) { $pass++; say "ok   - $name" }
    else         { $fail++; say "FAIL - $name" }
    return $cond;
}

sub run_capture {
    my @cmd = @ARG;
    my $pid = open( my $fh, '-|' );
    die "capture fork failed : $OS_ERROR" if not defined $pid;
    if ( $pid == 0 ) {
        open( STDERR, '>&', \*STDOUT ) or die "capture stderr : $OS_ERROR";
        exec @cmd;
        die "exec $cmd[0] : $OS_ERROR";
    }
    my $out = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> // '' };
    close $fh;
    return ( $out, $CHILD_ERROR );
}

sub write_file {
    my ( $path, $text ) = @ARG;
    open( my $fh, '>', $path ) or die "$path : $OS_ERROR";
    print {$fh} $text;
    close $fh;
    return;
}

sub progress_entries {
    my $out = shift;
    $out =~ s{\e\[[\d;]*m}{}g;
    my @parts = $out =~ m|:::\[([: ]{13})\]::\[ ([^]\r\n]+?) *\]:\.|g;
    my @entries;
    while (@parts) {
        my ( $bar, $path ) = splice @parts, 0, 2;
        push @entries, { 'width' => $bar =~ tr|:||, 'path' => $path };
    }
    return \@entries;
}

sub check_progress {
    my ( $out, $paths, $label ) = @ARG;
    my $entries  = progress_entries($out);
    my @expected = sort { length $a <=> length $b or $b cmp $a } $paths->@*;
    my @got      = map  { $ARG->{'path'} } $entries->@*;
    ok( scalar @got == scalar @expected, "$label : one bar per file" );
    my %seen;
    my $duplicates = grep { $seen{$ARG}++ } @got;
    ok( $duplicates == 0, "$label : no repeated file bars" );
    ok( join( "\n", @got ) eq join( "\n", @expected ),
        "$label : path-length order" );
    my @widths = map  { $ARG->{'width'} } $entries->@*;
    my $resets = grep { $widths[$ARG] < $widths[ $ARG - 1 ] } 1 .. $#widths;
    ok( $resets == 0, "$label : monotonic progress" );
    return;
}

my @valid_paths;
foreach my $num ( 1 .. 35 ) {
    my $path = sprintf '%s/file-%02d-%s.pl', $work_dir, $num, 'x' x $num;
    write_file( $path,
              "#!/usr/bin/perl\nuse v5.32.0;\nuse "
            . "strict;\nuse warnings;\nmy \$value = $num;\n" );
    push @valid_paths, $path;
}
my $invalid_path = "$work_dir/invalid.pl";
write_file( $invalid_path,
          "#!/usr/bin/perl\nuse v5.32.0;\nuse "
        . "strict;\nuse warnings;\nmy \$value = ;\n" );

my @direct_input = reverse @valid_paths;
my ( $direct_out, $direct_status )
    = run_capture( $format_code, '-c', @direct_input );
ok( $direct_status == 0, 'direct -c exits 0' );
check_progress( $direct_out, \@valid_paths, 'direct -c' );

my @gate_paths = ( @valid_paths, $invalid_path );
my ( $silent_out, $silent_status )
    = run_capture( $format_code, '-c', '-report', '-silent', @gate_paths );
ok( $silent_status >> 8 == 1, 'silent report retains the failure status' );
ok( $silent_out eq '',        'silent report has no progress or findings' );

my $retry_out = '';
my $retry_status;
foreach my $format_pass ( 1 .. 3 ) {
    my ( $format_out, undef )
        = run_capture( $format_code, '-r', '-silent', @gate_paths );
    $retry_out .= $format_out;
    my ( $check_out, $check_status )
        = run_capture( $format_code, '-c', '-report', '-silent',
        @gate_paths );
    $retry_out .= $check_out;
    $retry_status = $check_status;
    last if $retry_status == 0;
}
my ( $report_out, $report_status )
    = run_capture( $format_code, '-c', '-report', @gate_paths );
$retry_out .= $report_out;
ok( $retry_status >> 8 == 1,  'persistent errors exhaust all retries' );
ok( $report_status >> 8 == 1, 'the visible report retains the failure' );
check_progress( $retry_out, \@gate_paths, 'retrying agent gate' );
( my $plain_report = $report_out ) =~ s{\e\[[\d;]*m}{}g;
ok( $plain_report =~ m{1 of 36 files need action},
    'the final report counts the invalid file once'
);

open( my $source_fh, '<', "$root/src/sourcecode.console.update-signatures" )
    or die "update-signatures source : $OS_ERROR";
my $source = do { local $INPUT_RECORD_SEPARATOR = undef; <$source_fh> };
close $source_fh;
ok( index( $source,
        'system( $format_code, qw| -r -silent |, @source_paths )' ) >= 0,
    'the agent formatting retries use silent mode'
);
ok( index( $source,
        'system( $format_code, qw| -c -report -silent |, @source_paths )' )
        >= 0,
    'the agent status retries use silent mode'
);
my $visible_call = 'system( $format_code, qw| -c -report |, @source_paths )';
my $visible_pos  = index( $source, $visible_call );
ok( $visible_pos >= 0, 'the agent has one final visible report' );
ok( $visible_pos >= 0
        and index( $source, 'my $parallel_sign_threshold' ) > $visible_pos,
    'the ordered report finishes before parallel workers start'
);

say "\n$pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,..,,.,,,,,.,,.,,.,.,...,..,,..,,..,,.,.,..,,...,...,.,,,.,,,,,.,,,,,..,,
#A4BQ6EYG6GWGZEXQRYP4ZR7MRMD3YFGCDFWOBVXF2WDEB6U6OGLOBW3KEI44HV2YAIHSKPPAZM3C2
#\\\|FKNRTIAC6EOVEAOU7ILQKI7I2BB2MBS53V7EHBCB4USLGLPH364 \ / AMOS7 \ YOURUM ::
#\[7]7WSURL6CEGSEKYMUWPNLDOB3PZXEGLFL7M2PE3Q5BYPYHJ5SZQDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
