#!/usr/bin/perl
## [:< ##
## standalone jobsite stack statistics tests ##
## [ synthetic postings, no zenka ]          ##

use v5.32;
use strict;
use warnings;
use English     qw| -no_match_vars |;
use open        qw| :encoding(UTF-8) |;
use Cwd         qw| abs_path |;
use FindBin     qw| $Bin |;
use POSIX       ();
use Time::Local qw| timegm |;
use constant { TRUE => 5, FALSE => 0 };    ## as bin/Protocol-7 ##

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
unshift @INC, "$root/data/lib-path/pm";
require AMOS7::CHKSUM;

my ( %code, %data );
my $call;

sub load_module {
    my $name = shift;
    my $path = "$root/src/$name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    my $cref = eval "sub {\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
    return $cref;
}

load_module($ARG) for qw|
    jobsite.stats.terms
    jobsite.stats.matches
    jobsite.stats.collect
    jobsite.stats.format
    jobsite.stats.cmd.stack-stats
    |;

$ENV{'TZ'} = 'UTC';
POSIX::tzset();
my $january = timegm( 0, 0, 12, 15, 0, 2026 );
my $march   = timegm( 0, 0, 12, 15, 2, 2026 );

$data{'jobsite.cfg.stats.terms'} = {
    'linux'      => 'linux',
    'kubernetes' => 'kubernetes k8s kubectl',
    'python'     => 'python',
    'go'         => 'go golang',
    'security'   => 'security sicherheit',
};

my $jobs = {
    'A' => {
        'category'    => 'devops',
        'status'      => 'review',
        'fetched_at'  => $january,
        'title'       => 'Linux platform engineer',
        'description' => "Our company uses Python.\nIhr "
            . "Profil:\nKubernetes, kubectl and Go",
    },
    'B' => {
        'category'    => 'devops',
        'status'      => 'new',
        'fetched_at'  => $january + 86400,
        'description' =>
            "Linux and k8s in the company intro.\nRequirements:\nPython",
    },
    'C' => {
        'category'    => 'devops',
        'status'      => 'review',
        'fetched_at'  => $january + 2 * 86400,
        'description' => 'Windows only, no matching base term',
    },
    'D' => {
        'category'    => 'alpha',
        'status'      => 'trash',
        'fetched_at'  => $march,
        'description' => "Linux operations\nAnforderungen:\nSicherheit",
    },
    'E' => {
        'status'      => 'new',
        'description' => 'Linux security without a fetch timestamp',
    },
};
$data{'jobsite.job.index'} = {
    'A' => 'review',
    'B' => 'new',
    'C' => 'review',
    'D' => 'trash:13',
    'E' => 'new',
};
my $reads = 0;
$code{'jobsite.job.read'} = sub {
    $reads++;
    return $jobs->{ shift // '' };
};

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
    return;
}

sub command {
    my $args = shift // '';
    $call = { 'args' => $args };
    return $code{'jobsite.stats.cmd.stack-stats'}->();
}

my $matches = $code{'jobsite.stats.matches'}
    ->( $jobs->{'A'}, $code{'jobsite.stats.terms'}->() );
ok( $matches->{'kubernetes'}{'count'} == 1
        && $matches->{'kubernetes'}{'required'} == 1
        && $matches->{'kubernetes'}{'weight'} == 3,
    'aliases count once per posting and requirement hits weigh three'
);
ok( $matches->{'python'}{'required'} == 0
        && $matches->{'python'}{'weight'} == 1
        && $matches->{'go'}{'required'} == 1,
    'company mentions and profile hits stay distinct'
);

my $reply = command('');
ok( $reply->{'mode'} eq 'size' && !ref $reply->{'data'},
    'stack-stats returns native text data' );
my $text = $reply->{'data'};
ok( $text =~ m|^selected : 5 : linux postings : 4 : missing fetched_at : 1$|m,
    'all statuses are read and only linux postings form the base'
);
ok( $text
        =~ m|^summary : kubernetes\s+:    2 : required    1 :  50\.0 % : weight     4$|m,
    'summary combines alias counts and weights'
);
ok( $text =~ m|^category : devops : 2$|m
        && $text
        =~ m|^category devops : tool : python\s+:    2 : required    1 : 100\.0 % : weight     4$|m,
    'category counts include each matching posting once'
);
ok( $text        =~ m|^month : 2026-01 : 2$|m
        && $text =~ m|^month : 2026-03 : 1$|m
        && $text =~ m|^month : unknown : 1$|m,
    'month buckets use fetched_at and retain unknown timestamps'
);
ok( $text =~ m|^month 2026-01 : tool : kubernetes\s+:    2|m,
    'monthly term counts are present' );
ok( $reads == 5, 'every selected stored posting is read through job.read' );

my $filtered = command('devops review')->{'data'};
ok( $filtered
        =~ m|^selected : 2 : linux postings : 1 : missing fetched_at : 0$|m
        && $filtered =~ m|^category : devops : 1$|m
        && $filtered !~ m|^month : 2026-03|m,
    'category and status filters apply before aggregation'
);
my $trash = command('all trash')->{'data'};
ok( $trash =~ m|^selected : 1 : linux postings : 1|m
        && $trash =~ m|^month : 2026-03 : 1$|m,
    'the all category alias still includes compressed trash status records'
);
my $usage = command('one two three');
ok( $usage->{'mode'} eq 'false'
        && $usage->{'data'} eq 'usage: jobsite.stack-stats '
        . '[category] [status]',
    'extra arguments return a native usage error'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,.,,...,..,,...,,..,..,,..,,,,.,.,.,..,,,,.,..,,...,...,...,.,,,.,,,..,,.,.,
#5OSWAAFDRQXLXM3KL4V2KVZTYEKCA7GMUKN7APZLBZKY5DO4EP2465WAJTMSQLKCJNP4WQW62XP5U
#\\\|5M5ZM3ZPTKKMGHOLO4VRB35K6WDKRB5KSHMC6MYLBXF2YGDZ7B2 \ / AMOS7 \ YOURUM ::
#\[7]NXLLWW4AVFW7PO7RS4B2QOIJSAFKRBUV23JNN3TFWBUQSFW4QIAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
