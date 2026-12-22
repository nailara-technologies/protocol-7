#!/usr/bin/env perl
use v5.24;
use strict;
use English;
use warnings;

## nameserv zone-diff : a fake resolver supplies every answer, no network ##

use File::Spec;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;
use Net::DNS;
use Net::DNS::Packet;
use Net::DNS::RR;

BEGIN {
    my $up = File::Spec->updir;
    my $root
        = abs_path(
        File::Spec->rel2abs( File::Spec->catdir( $RealBin, $up, $up ) ) );
    unshift( @INC, File::Spec->catdir( $root, qw| data lib-path pm | ) );
    $main::root_path = $root;
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

use constant TRUE  => 5;
use constant FALSE => 0;

our %code;
our %data;
our %keys;
our $call;

my ( $test_count, $fail_count ) = ( 0, 0 );

sub ok ($;$) {
    my ( $cond, $label ) = @ARG;
    $test_count++;
    if ($cond) { say "  ok   : $label"; return 1 }
    $fail_count++;
    say "  FAIL : $label";
    return 0;
}

my $runtime_pragmas
    = q{no bytes; use File::stat; use open qw| :encoding(UTF-8) |;};
my $module_name = qw| nameserv.cmd.zone-diff |;
my $src_path = File::Spec->catfile( $main::root_path, 'src', $module_name );
open my $fh, '<', $src_path or die "cannot read $src_path : $ERRNO";
my $src = join '', <$fh>;
close $fh;
my $cref
    = eval "$runtime_pragmas sub {\n"
    . q{my $call = ref $ARG[0] eq 'HASH' ? $ARG[0] : { 'args' => $ARG[0] };}
    . "\n# line 1 \"$module_name\"\n"
    . p7_syntax__translate($src) . "\n}";
die "compile failed for $module_name : $EVAL_ERROR" if not defined $cref;
$code{$module_name} = $cref;

our @queries;
our %answers;
our %timeouts;

package Net::DNS::Resolver {
    no warnings qw| redefine |;

    sub new {
        my $class = shift;
        return bless { params => {@_} }, $class;
    }

    sub recurse {
        my $self = shift;
        $self->{'recurse'} = shift;
        return 1;
    }

    sub query {
        my $self    = shift;
        my $name    = lc shift;
        my $type    = uc shift;
        my @servers = @{ $self->{'params'}{'nameservers'} // [] };
        my $key     = join ' ', $name, $type;
        $key .= join ' ', '', @servers if @servers;
        push @main::queries,
            {
            key       => $key,
            servers   => \@servers,
            recursive => $self->{'recurse'}
            };
        return undef if $main::timeouts{$key};
        my $packet = Net::DNS::Packet->new( $name, $type );
        $packet->header->rcode(qw| NOERROR |);

        for my $value ( @{ $main::answers{$key} // [] } ) {
            $packet->push(
                answer => Net::DNS::RR->new("$name 60 IN $type $value") );
        }
        return $packet;
    }

    sub errorstring { return qw| fake resolver failure | }
}

package main;

my $zone_records = [
    {   name  => 'example.org',
        type  => qw| A |,
        value => '192.0.2.1'
    },
    {   name  => 'example.org',
        type  => qw| NS |,
        value => 'NS1.EXAMPLE.ORG'
    },
    {   name  => 'example.org',
        type  => qw| TXT |,
        value => '"v=spf1 ip4:192.0.2.1 -all"'
    },
    {   name  => 'www.example.org',
        type  => qw| A |,
        value => '192.0.2.10'
    },
    {   name  => 'mail.example.org',
        type  => qw| A |,
        value => '192.0.2.20'
    },
];
$data{'nameserv'}{'zones'} = {
    'example.org' => {
        serial  => 77,
        ttl     => 3900,
        records => $zone_records
    }
};

%answers = (
    'example.org NS'            => [ 'ns1.example.org.', 'ns2.example.org.' ],
    'ns1.example.org A'         => ['192.0.2.53'],
    'ns2.example.org A'         => ['192.0.2.54'],
    'example.org A 192.0.2.53'  => ['192.0.2.1'],
    'example.org NS 192.0.2.53' => ['ns1.example.org.'],
    'example.org TXT 192.0.2.53'        => ['"v=spf1 ip4:192.0.2.2 -all"'],
    'www.example.org A 192.0.2.53'      => ['192.0.2.11'],
    '_dmarc.example.org TXT 192.0.2.53' => ['"v=DMARC1; p=reject"'],
    'default._domainkey.example.org TXT 192.0.2.53' => ['"v=DKIM1; k=rsa"'],
    '_acme-challenge.www.example.org CNAME 192.0.2.53' =>
        ['challenge.example.org.'],
);

$call = { args => 'example.org' };
my $result = $code{$module_name}->($call);
say "result : $result->{'mode'} : $result->{'data'}" if $ENV{'P7_DEBUG'};
my @lines = split m|\n|, $result->{'data'} // '';
ok( $result->{'mode'} eq qw| size |, 'differences return size mode' );
ok( ( grep {m|^only-ours mail\.example\.org A \[ 192\.0\.2\.20 \]$|} @lines )
        == 1,
    'missing live address is only-ours'
);
ok( ( grep {m|^only-live _dmarc\.example\.org TXT |} @lines ) == 1,
    'missing local dmarc is only-live' );
ok( ( grep {m|^only-live default\._domainkey\.example\.org TXT |} @lines )
        == 1,
    'usual dkim selector is queried'
);
ok( ( grep {m|^only-live _acme-challenge\.www\.example\.org CNAME |} @lines )
        == 1,
    'challenge cname under a local host is queried'
);
ok(
    (   grep {
            m|^differs www\.example\.org A ours \[ 192\.0\.2\.10 \] live \[ 192\.0\.2\.11 \]$|
        } @lines
    ) == 1,
    'changed address reports both values'
);
ok( ( grep {m|^differs example\.org TXT ours .* live |} @lines ) == 1,
    'changed spf reports both values' );
ok( scalar @lines == 6, 'equal and absent rrsets produce no lines' );
ok(
    (   grep { !$_->{'recursive'} && $_->{'servers'}[0] eq '192.0.2.53' }
            @queries
    ) > 6,
    'live records use direct delegated server queries'
);
ok(
    (   grep { $_->{'key'} eq 'example.org NS' && $_->{'recursive'} }
            @queries
    ) == 1,
    'delegation discovery uses the recursive resolver'
);
ok( $data{'nameserv'}{'zones'}{'example.org'}{'records'} == $zone_records
        && $data{'nameserv'}{'zones'}{'example.org'}{'serial'} == 77,
    'loaded zone state is untouched'
);

@queries = ();
$call    = { args => 'example.org' };
$result  = $code{$module_name}->($call);
ok( join( ' ', map { $_->{'key'} } @queries ) !~ m{192\.0\.2\.54},
    'a successful authoritative answer avoids another server'
);

$timeouts{'mail.example.org A 192.0.2.53'} = TRUE;
$timeouts{'mail.example.org A 192.0.2.54'} = TRUE;
$result                                    = $code{$module_name}->($call);
ok( $result->{'mode'} eq qw| false |
        && $result->{'data'} eq
        'cannot resolve live record: mail.example.org A',
    'authoritative lookup failure is not reported as only-ours'
);
delete $timeouts{'mail.example.org A 192.0.2.53'};
delete $timeouts{'mail.example.org A 192.0.2.54'};

$call   = { args => 'missing.example.org' };
$result = $code{$module_name}->($call);
ok( $result->{'mode'} eq qw| false |
        && $result->{'data'} eq 'zone not found: missing.example.org',
    'unknown zone is refused'
);

$call   = { args => '' };
$result = $code{$module_name}->($call);
ok( $result->{'mode'} eq qw| false |
        && $result->{'data'} eq 'usage: zone-diff <zone>',
    'missing zone prints usage'
);

say '';
say "passed : " . ( $test_count - $fail_count ) . "  failed : $fail_count";
exit( $fail_count ? 1 : 0 );

#,,.,,,,,,.,,,,.,,,,.,.,,,,..,,.,,...,.,.,.,,,..,,...,...,.,,,,,.,,,.,...,.,,,
#C4P3LI76U7Q5MMC53XMQNB2EVQTYDDSKOSAAOM4H53Q6EQ4KWKE6A35FSZIEFZPFXYGOZSXCWO5O6
#\\\|NYKUKRW23AXWFV76LA362ZBFYT3EOM73C5P3DJNMSODNLAWZVZC \ / AMOS7 \ YOURUM ::
#\[7]H4UY2YR4QYA3LHXSM5JUPEJ2R3E6T4BDH54LXJENNI56E2D7JMAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
