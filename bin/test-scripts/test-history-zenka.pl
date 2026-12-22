#!/usr/bin/env perl
use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

## temporary sqlite fixtures and native records only, no browser profile ##

use Cwd        ();
use DBI        ();
use File::Path ();
use File::Spec ();
use File::Temp ();
use FindBin    ();

use constant TRUE  => 5;
use constant FALSE => 0;

my $root;
my $tmp;

BEGIN {
    $root = Cwd::abs_path(
        File::Spec->catdir(
            $FindBin::RealBin, File::Spec->updir, File::Spec->updir
        )
    );
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
require AMOS7::CHKSUM;
require Crypt::Misc;

our %data;
our %code;
our $call;
our @ARG;

my ( $pass, $fail ) = ( 0, 0 );
$OUTPUT_AUTOFLUSH = TRUE;

sub check ($$) {
    my ( $condition, $label ) = @ARG;
    if ($condition) {
        $pass++;
        say "ok   : $label";
    } else {
        $fail++;
        say "FAIL : $label";
    }
    return $condition;
}

sub slurp {
    my $path = shift;
    CORE::open( my $fh, '<:raw', $path ) or return undef;
    my $text = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> }
        // '';
    CORE::close($fh);
    return $text;
}

sub put_file {
    my ( $path, $text ) = @ARG;
    CORE::open( my $fh, '>:raw', $path ) or die "test write failed";
    print {$fh} $text;
    CORE::close($fh);
}

sub compile_module {
    my $name = shift;
    my $text = slurp("$root/src/$name") // die "cannot read $name";
    utf8::decode($text);
    my $compiled = eval 'sub { ' . p7_syntax__translate($text) . ' }';
    die "compile error in $name : $EVAL_ERROR" if not $compiled;
    $code{$name} = $compiled;
}

sub make_fixture {
    my ( $profile, $visits ) = @ARG;
    my $dir = File::Spec->catdir( $tmp, $profile );
    File::Path::make_path($dir);
    my $path = File::Spec->catfile( $dir, qw| places.sqlite | );
    my $dbh  = DBI->connect( "dbi:SQLite:dbname=$path", '', '',
        { 'RaiseError' => 1, 'PrintError' => 0, 'sqlite_unicode' => 1 } );
    $dbh->do( 'CREATE TABLE moz_places (id INTEGER '
            . 'PRIMARY KEY, url TEXT, title TEXT)' );
    $dbh->do( 'CREATE TABLE moz_historyvisits (id INTEGER '
            . 'PRIMARY KEY, place_id INTEGER, visit_date INTEGER)' );
    foreach my $index ( 0 .. $#{$visits} ) {
        my ( $url, $title, $visit_time ) = @{ $visits->[$index] };
        my $place_id = $index + 1;
        $dbh->do( 'INSERT INTO moz_places (id, url, title) VALUES (?, ?, ?)',
            undef, $place_id, $url, $title );
        $dbh->do(
            'INSERT INTO moz_historyvisits '
                . '(place_id, visit_date) VALUES (?, ?)',
            undef, $place_id, $visit_time
        );
    }
    $dbh->disconnect;
    return $path;
}

sub command {
    my ( $name, $args ) = @ARG;
    $call = { 'args' => $args // '' };
    return $code{$name}->();
}

sub file_mode {
    return ( CORE::stat(shift) )[2] & 07777;
}

$tmp = File::Temp::tempdir(
    'p7-history-zenka-XXXXXX',
    'TMPDIR'  => 1,
    'CLEANUP' => 1
);
my $var_dir    = File::Spec->catdir( $tmp,     qw| var history | );
my $visits_dir = File::Spec->catdir( $var_dir, qw| visits | );
File::Path::make_path( $visits_dir, { 'mode' => 0750 } );
CORE::chmod( 0750, $visits_dir );

my @logs;
my %loaded;
$code{'base.perlmod.loaded'} = sub { $loaded{ $ARG[0] } // FALSE };
$code{'base.perlmod.load'}   = sub {
    my $module = shift;
    ( my $file = "$module.pm" ) =~ s|::|/|g;
    require $file;
    $loaded{$module} = TRUE;
    return TRUE;
};
$code{'file.zenka_dir.data_path'} = sub {$var_dir};
$code{'chk-sum.bmw.384.B32'}      = sub {
    Crypt::Misc::encode_b32r( Digest::BMW::bmw_384( ${ shift(@ARG) } ) );
};
$code{'base.u2n_time'} = sub {
    my ( $unix, $precision ) = @ARG;
    return undef if ( $unix // '' ) !~ m|^\d+(?:\.\d+)?$|;
    my $ntime = sprintf '%.*f', $precision // 0,
        ( $unix - 1023228000 ) * 4200;
    $ntime =~ s|\.?0+$||;
    return $ntime;
};
$code{'base.encode_ntime_to_B32'} = sub {
    my @parts = split m|\.|, shift // '';
    $parts[1] = '7' . $parts[1] if @parts == 2;
    return Crypt::Misc::encode_b32r( pack 'w*', @parts );
};
$code{'base.logs'} = sub {
    my $level  = shift;
    my $format = shift;
    push @logs, sprintf( $format, @ARG );
    return TRUE;
};

compile_module($ARG) foreach qw|
    history.storage.dir history.record.key history.record.encode
    history.record.read history.record.write history.records
    history.cmd.import-places history.cmd.search history.cmd.stats
    history.init_code
    |;

$data{'history'}{'cfg'}{'page-size'} = 1;
check( $code{'history.init_code'}->() == TRUE, 'init succeeds' );
check( $code{'history.storage.dir'}->() eq $visits_dir,
    'storage stays in the zenka var dir' );
my $empty_stats = command( 'history.cmd.stats', '' );
check( $empty_stats->{'data'} eq "records = 0\n", 'empty stats' );
my $empty_search = command( 'history.cmd.search', '' );
check( $empty_search->{'mode'} eq qw| false |, 'empty search refused' );

my $first_time   = 1767225600123456;
my $middle_time  = 1767300000000000;
my $unicode_time = 1767311111222333;
my $first_db     = make_fixture(
    'profile-one',
    [   [ 'https://example.test/alpha', 'Alpha overview', $first_time ],
        [ 'https://example.test/alpha', 'Alpha overview', $middle_time ],
        [   'https://other.test/Br%C3%BCche', "Brüche & Fernsehen\n第二",
            $unicode_time
        ]
    ]
);
my $source_before = slurp($first_db);
my $first_import  = command( 'history.cmd.import-places', $first_db );
check(
    $first_import->{'mode'} eq qw| true |
        && $first_import->{'data'}
        =~ m|^imported 3 visits \[ 0 duplicate, 0 invalid \] source profile-one$|,
    'three fixture visits imported'
);
check( slurp($first_db) eq $source_before, 'source sqlite file unchanged' );

my @record_files = sort glob "$visits_dir/*.p7";
check( @record_files == 3, 'one native record per visit' );
check( ( grep { file_mode($ARG) == 0640 } @record_files ) == 3,
    'record files are 0640' );
check( ( grep {m|/[^/]+-[A-Z2-7]{77}\.p7$|} @record_files ) == 3,
    'record names carry ntime and BMW-384 ids' );
my %before_repeat = map { $ARG => slurp($ARG) } @record_files;
my $repeat        = command( 'history.cmd.import-places', $first_db );
check(
    $repeat->{'data'} =~ m|^imported 0 visits \[ 3 duplicate, 0 invalid \]|,
    'repeated import adds nothing' );
@record_files = sort glob "$visits_dir/*.p7";
check( @record_files == 3, 'repeated import keeps record count' );
check( ( grep { slurp($ARG) ne $before_repeat{$ARG} } @record_files ) == 0,
    'repeated import leaves records byte-identical' );

my $records = $code{'history.records'}->();
check(
    @{$records} == 3
        && $records->[0]->{'visit-time'} == $unicode_time
        && $records->[-1]->{'visit-time'} == $first_time,
    'records load newest first'
);
check( $records->[0]->{'title'} eq "Brüche & Fernsehen\n第二",
    'UTF-8 title and newline round trip' );
check( $records->[0]->{'source'} eq 'profile-one',
    'source profile id stored' );

my $page_one = command( 'history.cmd.search', 'example' );
check(
    $page_one->{'data'} =~ m|^page = 1\nmatches = 2\n|
        && $page_one->{'data'} =~ m|next = page=2|,
    'search reports one page and next page'
);
my @result_lines = grep {m{ \| }} split m|\n|, $page_one->{'data'};
check(
    @result_lines == 1
        && index( $result_lines[0], $records->[1]->{'ntime'} ) >= 0,
    'first result is the newest match'
);
my $page_two = command( 'history.cmd.search', 'example page=2' );
@result_lines = grep {m{ \| }} split m|\n|, $page_two->{'data'};
check(
    @result_lines == 1
        && index( $result_lines[0], $records->[-1]->{'ntime'} ) >= 0,
    'second page has the older match'
);
my $unicode_search = command( 'history.cmd.search', 'fernsehen' );
check(
    $unicode_search->{'data'} =~ m|matches = 1|
        && $unicode_search->{'data'} =~ m|Brüche & Fernsehen 第二|,
    'title search is case-insensitive and reply newlines are safe'
);
my $url_search = command( 'history.cmd.search', 'OTHER.TEST/BR' );
check( $url_search->{'data'} =~ m|matches = 1|, 'url search matches' );
my $all_words = command( 'history.cmd.search', 'alpha absent' );
check( $all_words->{'data'} =~ m|matches = 0|,
    'all search words must match' );

my $second_time = 1767400000000000;
my $second_db   = make_fixture(
    'profile-two',
    [   [ 'https://example.test/alpha', 'Alpha overview', $first_time ],
        [ 'https://second.test/unique', 'Second profile', $second_time ]
    ]
);
my $second_import = command( 'history.cmd.import-places', $second_db );
check(
    $second_import->{'data'}
        =~ m|^imported 1 visits \[ 1 duplicate, 0 invalid \] source profile-two$|,
    'dedup key excludes source profile as specified'
);
my $stats = command( 'history.cmd.stats', '' );
check(
    $stats->{'data'}        =~ m|^records = 4$|m
        && $stats->{'data'} =~ m|^source\.profile-one = 3$|m
        && $stats->{'data'} =~ m|^source\.profile-two = 1$|m,
    'stats count records per source'
);
$records = $code{'history.records'}->();
check(
    $stats->{'data'} =~ m|^newest = \Q$records->[0]->{'ntime'}\E$|m
        && $stats->{'data'} =~ m|^oldest = \Q$records->[-1]->{'ntime'}\E$|m,
    'stats report newest and oldest ntime'
);

my $damaged_name = 'AAAAAAAAAAAAA-' . ( 'A' x 77 ) . '.p7';
my $damaged_path = File::Spec->catfile( $visits_dir, $damaged_name );
put_file( $damaged_path, "url = private-marker\ninvalid line\n" );
@logs    = ();
$records = $code{'history.records'}->();
check( @{$records} == 4, 'damaged native record skipped' );
check(
    @logs == 1 && $logs[0] !~ m|private-marker|,
    'damaged record log omits record content'
);
my $missing = command( 'history.cmd.import-places', "$tmp/missing.sqlite" );
check( $missing->{'mode'} eq qw| false |, 'missing sqlite file refused' );
my $invalid_db = File::Spec->catfile( $tmp, qw| invalid.sqlite | );
put_file( $invalid_db, "not a sqlite database\n" );
my $invalid_reply
    = eval { command( 'history.cmd.import-places', $invalid_db ) };
check(
    defined $invalid_reply
        && $invalid_reply->{'mode'} eq qw| false |
        && length($EVAL_ERROR) == 0,
    'malformed sqlite copy returns a clean error'
);

my $access = slurp("$root/cfg/zenki/history/zenka.v7") // '';
check(
    ( grep { $access =~ m|\b\Q$ARG\E\b| } qw| import-places search stats | )
        == 3,
    'all commands wired in cube access list'
);
my $start = slurp("$root/cfg/zenki/history/start.cfg") // '';
check(
    $start =~ m|^start\.on-demand\s+= 1$|m
        && $start =~ m|set_ondemand_timeout:420|,
    'on-demand start and idle timeout configured'
);
my $whitelist = slurp("$root/cfg/zenki/history/subroutines.load-early") // '';
check(
    (   grep { $whitelist =~ m|^\Q$ARG\E$|m }
            qw| history.cmd.import-places history.cmd.search history.cmd.stats |
    ) == 3,
    'all commands present in subroutine whitelist'
);

say "checks : " . ( $pass + $fail );
say "passed : $pass";
say "failed : $fail";
exit( $fail ? 1 : 0 );

#,,.,,,,.,,..,...,.,,,,.,,.,.,,..,.,.,.,.,,,,,..,,...,..,,..,,.,.,.,,,,.,,...,
#SVUJMORXHJ7BCTKRQFJLECJ3LWXXIQOGF4LENJ6HGW56RKJLRGFCL4FMQ6E4WNSAZKPEWKSEVUJ7U
#\\\|GPW3A26IZ2JZ5TZC73T2WH6GO4WQK3R3PZGPD2W54H7DDDQGSHA \ / AMOS7 \ YOURUM ::
#\[7]ZYEDVVLSSQOHA24LLA26SVQ53TWJ7FTYUCTCOF6OEUVLIUNXD4DY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
