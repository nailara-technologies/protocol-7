#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use FindBin    qw| $RealBin |;
use Cwd        qw| abs_path |;
use List::Util qw| uniq |;

## who may use the credential commands of cred-mesh : the tracked access
## set-up goes through the real mask compiler and the real check

use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up = File::Spec->updir;
    $main::root_path = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    unshift @INC,
        File::Spec->catdir( $main::root_path, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our ( %data, %code, $ARG, @ARG );
my ( $checks, $failed ) = ( 0, 0 );

sub ok {
    my ( $cond, $label ) = @ARG;
    $checks++;
    $failed++ if not $cond;
    say $cond ? "ok   : $label" : "FAIL : $label";
}

sub encode_b32r { return unpack( 'H*', $ARG[0] // '' ) }

sub slurp {
    my $path = File::Spec->catfile( $main::root_path, @ARG );
    open( my $fh, '<:raw', $path ) or die "cannot read $path";
    local $RS = undef;
    return scalar <$fh>;
}

foreach my $name (qw| base.parser.access_conf base.has_access |) {
    $code{$name}
        = eval 'sub { '
        . p7_syntax__translate( slurp( 'src', $name ) ) . ' }'
        or die "$name compile : $EVAL_ERROR";
}
$code{'base.log'}                     = $code{'base.logs'} = sub { };
$code{'base.cfg_bool'}                = sub { $ARG[0] ? TRUE : FALSE };
$code{'base.code.exists'}             = sub {FALSE};
$code{'base.access.special-user-map'} = sub { $ARG[0] };
$code{'base.eval.comp_regex'}         = sub {qr{$ARG[0]}};
$code{'base.reverse-sort'}            = sub {
    my @list = ref $ARG[0] eq qw| HASH | ? keys $ARG[0]->%* : @ARG;
    return reverse sort @list;
};
$data{'regex'}{'base'}{'usr_str'}               = qr{[\w\-.<>]};
$data{'regex'}{'base'}{'cmdrp'}                 = qr{[\w\-.]};
$data{'system'}{'access'}{'wildcards'}{'allow'} = TRUE;

my $config = slurp(qw| cfg zenki cube access.zenki |);
$config =~ s|\s*\\\n\s*| |g;
foreach my $line ( split m|\n|, $config ) {
    next if $line !~ m|^\s*access\.cmd\.usr\.(\S+)\s*=\s*(.+)$|;
    my ( $user, $mask ) = ( $1, $2 );
    $mask =~ s|\s*#.*$||;
    $data{'access'}{'cmd'}{'usr'}{$user} = $mask;
}
my @users = sort keys $data{'access'}{'cmd'}{'usr'}->%*;
ok( @users > 20, 'the access set-up is read' );
$code{'base.parser.access_conf'}->();

my $may = sub { $code{'base.has_access'}->(@ARG) };
ok( $may->( 'stranger',  'whoami' ),        'the list for everyone works' );
ok( !$may->( 'stranger', 'v7-zenki.stop' ), 'what is not listed is refused' );

my %needs = (
    qw| proxy |     => { 'cred-mesh.resolve' => TRUE },
    qw| transport | => { 'cred-mesh.resolve' => TRUE },
);
my @commands = map {"cred-mesh.$ARG"} qw|
    resolve rotate approve list-slots ui-show interactive-up interactive-down
    interactive-refresh interactive-select-view interactive-action
    interactive-input |;

foreach my $command (@commands) {
    my @extra
        = grep { $may->( $ARG, $command ) and not $needs{$ARG}{$command} }
        'stranger', grep { $ARG ne '*' } @users;
    ok( !@extra, "$command : nobody without a need" );
    say "       [ @extra ]" if @extra;
}
foreach my $user ( sort keys %needs ) {
    ok( $may->( $user, $ARG ), "$user keeps $ARG" )
        foreach sort keys $needs{$user}->%*;
}

say '';
say ":: $checks checks, $failed failed";
exit( $failed ? 1 : 0 );

#,,,.,,,.,.,,,,.,,,..,,,.,...,.,.,,..,.,.,,.,,..,,...,...,...,,,.,,.,,...,.,,,
#AYYO66KVFRWXTIO2U6NRC3PGWLSVBN2EPNFNCM7HW4A3DUDQ2W4PHY7BI3MWSGY4CLBREUAAYECHY
#\\\|TOO5YME3G4LKYHQSUDCYTUDEMCMMQS6YPR5ZS6AMPFGLTSLMN2W \ / AMOS7 \ YOURUM ::
#\[7]O6SUO25V6NBM2ZXXMD7GY7OD5CT3EMVJ7KKU5IH36DJQVIDSOIBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
