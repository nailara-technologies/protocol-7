#!/usr/bin/env perl

## kimi compact usage rows stay unique when both month limits are present ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use FindBin               qw| $RealBin |;
use Test::More;
use Time::Local;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our %data;
our %code;

sub load_module {
    my $name = shift;
    my $path = catfile( $root, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    my $cref = eval "sub {\n" . p7_syntax__translate($src) . "\n}";
    die "$name : $EVAL_ERROR" if $EVAL_ERROR or ref $cref ne qw| CODE |;
    $code{$name} = $cref;
}

my $response = {
    'usages' => {
        'limit_5h' => {
            'used_ratio' => 0.25,
            'reset_time' => '2026-12-23T13:00:00Z'
        },
        'limit_week' => {
            'used_ratio' => 0.5,
            'reset_time' => '2026-12-29T12:00:00Z'
        },
        'limit_month_code' => {
            'used_ratio' => 0.9,
            'reset_time' => '2027-01-01T00:00:00Z'
        },
        'limit_month_total' => {
            'used_ratio' => 0.4,
            'reset_time' => '2027-01-01T00:00:00Z'
        },
    }
};

my $reply;
$data{'usage'}{'provider'}{'kimi'} = {
    'label'   => 'Kimi usage',
    'pending' => {
        'test-request' => {
            'on_result' => 'test.usage.result',
            'started'   => time,
            'params'    => {},
        }
    }
};
$code{'format.json.decode'} = sub {
    is( shift,
        'canned /usages response',
        'handler decodes the response body'
    );
    return $response;
};
$code{'base.logs'}         = sub { return TRUE };
$code{'test.usage.result'} = sub { $reply = shift };

load_module('plugin.usage.kimi.handler.response');
$code{'plugin.usage.kimi.handler.response'}->(
    {   'ok'     => TRUE,
        'body'   => 'canned /usages response',
        'params' => { 'req_id' => 'test-request' },
    }
);

ok( $reply->{'ok'}, 'canned response parses successfully' );
my $rows = $reply->{'result'}->{'rows'};
is( scalar @{$rows}, 3, 'exactly one row per window' );
is_deeply( [ map { $ARG->{'window'} } @{$rows} ],
    [qw| mo 5h 7d |], 'month total, five hour, and week each appear once' );
my ($month) = grep { $ARG->{'window'} eq qw| mo | } @{$rows};
is( $month->{'label'},    'month total', 'month row uses the total limit' );
is( $month->{'used_pct'}, 40, 'month total ratio wins over month code' );

done_testing();

#,,..,,,.,..,,,.,,,..,..,,..,,...,.,.,.,,,,.,,..,,...,...,..,,..,,,.,,,.,,,.,,
#P65KSNK4OUNRTQIO5R4MV77JTG6W763TNKU3K4LEZ5STAUCKPW5UMOG2DQF5EZAIDDTRIBGD7I56E
#\\\|LFM3IUOT3YHXK3SUJNPKZGNTXBK2FKBPKHFVHO46JFYUBW4T6JM \ / AMOS7 \ YOURUM ::
#\[7]XIPVFZCJEBC7OWBGZXIEZDHY3GEHP7PJGVUEFZOSJVTPJDOBGICI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
