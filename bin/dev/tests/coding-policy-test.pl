#!/usr/bin/perl
## [:< ##
## standalone coding policy store tests [ temp dir storage, no zenka ] ##

use v5.32;
use strict;
use warnings;
use English    qw| -no_match_vars |;
use open       qw| :encoding(UTF-8) |;
use Cwd        qw| abs_path |;
use File::Temp qw| tempdir |;
use FindBin    qw| $Bin |;
use constant { TRUE => 5, FALSE => 0 };    ## as bin/Protocol-7 ##

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
unshift @INC, "$root/data/lib-path/pm";
require AMOS7::CHKSUM;

my ( %code, %data );
my $ntime = 2455747200000;
$code{'base.ntime'} = sub { return ++$ntime };
$code{'file.read'}  = sub {
    my $path = shift // return undef;
    open( my $fh, '<', $path ) or return undef;
    my $content = do { local $RS = undef; <$fh> };
    close $fh;
    return $content;
};
$code{'file.write'} = sub {
    my ( $path, $content ) = @_;
    open( my $fh, '>', $path ) or return 0;
    print {$fh} $content // '';
    return close($fh) ? 1 : 0;
};

sub load_module {
    my ( $name, $source_name ) = @_;
    $source_name //= $name;
    my $path = "$root/src/$source_name";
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

load_module( 'chk-sum.amos', 'base.chk-sum.amos' );
load_module($ARG) for qw|
    coding.policy.read
    coding.policy.write
    coding.policy.list
    |;

my $scratch = tempdir(
    'protocol-7-coding-' . 'policy-test-XXXXXX',
    TMPDIR  => 1,
    CLEANUP => 1
);
my $store = "$scratch/policies";
$data{'coding.cfg.policy_file'} = $store;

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

ok( ref $code{'coding.policy.read'}->() eq 'HASH'
        && keys %{ $code{'coding.policy.read'}->() } == 0,
    'missing store reads as an empty record set'
);
ok( !defined $code{'coding.policy.write'}->( { 'action' => 'push' } ),
    'incomplete records are refused' );

my $first = $code{'coding.policy.write'}->(
    {   'action'        => 'push base',
        'decision'      => 'yes',
        'scope.kind'    => 'project',
        'scope.value'   => 'protocol-7',
        'conditions'    => "owner said yes\nno force push \\ ever\tnow",
        'validity.type' => 'until-revoked',
        'source.who'    => 'owner',
        'source.reason' => 'routine publication',
    }
);
ok( ref $first eq 'HASH'
        && $first->{'id'} =~ m|\A[A-Z2-7]{7}\z|
        && $first->{'status'} eq 'proposed'
        && $first->{'source.when'} == 2455747200001,
    'write derives an AMOS id and ntime source timestamp'
);
my $stored = $code{'coding.policy.read'}->( $first->{'id'} );
ok( ref $stored eq 'HASH'
        && $stored->{'conditions'} eq $first->{'conditions'}
        && $stored->{'checksum'} eq $first->{'checksum'},
    'read round-trips escaped multiline and unicode-safe values'
);
ok( $code{'file.read'}->($store)        =~ m{^policy\.}m
        && $code{'file.read'}->($store) =~ m{^format = coding-policy-v1$}m
        && $code{'file.read'}->($store) !~ m{^\s*[\{\[]},
    'disk format is native versioned config text'
);

my $second = $code{'coding.policy.write'}->(
    {   'action'          => 'enable multiuser',
        'decision'        => 'ask',
        'scope.kind'      => 'host',
        'scope.value'     => 'local',
        'validity.type'   => 'for-now',
        'validity.review' => 2455747200100,
        'source.who'      => 'owner',
        'source.reason'   => 'review before enabling',
        'status'          => 'active',
    }
);
my $list = $code{'coding.policy.list'}->();
ok( @{$list} == 2
        && $list->[0]{'id'} eq $first->{'id'}
        && $list->[1]{'id'} eq $second->{'id'},
    'list returns records in ntime creation order'
);
ok( @{ $code{'coding.policy.list'}->( { 'status' => 'active' } ) } == 1
        && $code{'coding.policy.list'}->( { 'scope.kind' => 'host' } )
        ->[0]{'id'} eq $second->{'id'},
    'list applies exact field filters'
);
ok( @{  $code{'coding.policy.list'}
            ->( { 'review-due' => 1, 'as-of' => 2455747200099 } )
        } == 0
        && @{
        $code{'coding.policy.list'}
            ->( { 'review-due' => 1, 'as-of' => 2455747200100 } )
        } == 1,
    'for-now records return at their review ntime'
);

my $replacement = $code{'coding.policy.write'}->(
    {   %{$first},
        'id'       => $first->{'id'},
        'status'   => 'active',
        'decision' => 'yes',
    }
);
ok( ref $replacement eq 'HASH'
        && $replacement->{'created'} eq $first->{'created'}
        && $replacement->{'updated'} > $first->{'updated'}
        && keys %{ $code{'coding.policy.read'}->() } == 2,
    'replacement preserves identity and creation ntime without duplication'
);

my $denied = {
    'action'        => 'read credentials',
    'decision'      => 'yes',
    'scope.kind'    => 'data-class',
    'scope.value'   => 'credentials',
    'validity.type' => 'permanent',
    'source.who'    => 'owner',
    'source.reason' => 'must remain fail closed',
};
ok( !defined $code{'coding.policy.write'}->($denied),
    'data-class permission cannot override fail-closed no'
);
$denied->{'decision'} = 'no';
ok( ref $code{'coding.policy.write'}->($denied) eq 'HASH',
    'explicit data-class denial is stored' );

my $until = { %{$denied}, 'scope.kind' => 'command', 'decision' => 'ask' };
$until->{'validity.type'} = 'until';
ok( !defined $code{'coding.policy.write'}->($until),
    'until validity requires an ntime boundary'
);
$until->{'validity.type'} = 'for-now';
delete $until->{'validity.review'};
ok( !defined $code{'coding.policy.write'}->($until),
    'for-now validity requires a review ntime'
);
ok( !defined $code{'coding.policy.write'}
        ->( { %{$first}, 'id' => 'AAAAAAA' } ),
    'replacement of an unknown id is refused'
);

my $text = $code{'file.read'}->($store);
$text =~ s{^policy\.\Q$first->{'id'}\E\.action = .*$}
          {'policy.' . $first->{'id'} . '.action = altered'}me;
$code{'file.write'}->( $store, $text );
ok( !defined $code{'coding.policy.read'}->( $first->{'id'} )
        && keys %{ $code{'coding.policy.read'}->() } == 2,
    'checksum mismatch excludes a modified record'
);
$code{'file.write'}->( $store, "format = wrong\n" );
ok( !defined $code{'coding.policy.read'}->(),
    'an unknown store format fails closed'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,,,,,,,,,,.,.,,,,.,,...,..,,,,.,,,.,..,,,.,,..,,...,...,...,,.,,..,,.,,,.,.,
#TEHHCVINE6T57EYETOBYF7A3WFA5HX4IEGLDGRH2WPJUDWIT52SE7XIP2Y7E2FCXV7TWB6R3HUX5Y
#\\\|HULWTDQ56BAGFOTNOXDOSOFIBA5TUDRNG6SYHDRHCWMQXT6QFNH \ / AMOS7 \ YOURUM ::
#\[7]WGP3IQ43JWB7XJFB5FL7EG623CF63XQVXEUB4XRUDY3G4F5COMAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
