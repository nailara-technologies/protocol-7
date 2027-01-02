#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use Cwd        qw| abs_path |;

## clicked menu entries : who carries the command out

use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up = File::Spec->updir;
    $main::root_path = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    unshift @INC,
        File::Spec->catdir( $main::root_path, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our ( %data, %code, %keys );
my ( $checks, $failed ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @ARG;
    $checks++;
    $failed++ if not $condition;
    say sprintf '%s : %s', $condition ? 'ok  ' : 'FAIL', $label;
}

my ( @sent, @timer, @own );
$code{'base.logs'}             = sub {TRUE};
$code{'event.add_timer'}       = sub { push @timer, shift };
$code{'protocol-7.route-send'} = sub { push @sent,  shift };
$code{'protocol-7-menu.cmd.pending-question-open'} = sub { push @own, shift };

open my $fh, '<:raw', "$main::root_path/src/protocol-7-menu.item.start"
    or die "cannot read the module : $OS_ERROR";
my $source = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> };
close $fh;
my $start = eval 'sub {' . p7_syntax__translate($source) . "\n}"
    or die $EVAL_ERROR;

foreach my $form ( '', 'p7c ' ) {
    @timer = @own = @sent = ();
    my $how = $start->("${form}protocol-7-menu.pending-question-open");
    ok( $how eq 'own' && @timer == 1 && @sent == 0 && @own == 0,
        "own command [ '$form' ] : called here, after the menu closed"
    );
    $timer[0]{'cb'}->();
    ok( @own == 1, 'and it runs' );
}

ok( $start->('p7c tts.speak one two') eq 'network'
        && $sent[0]{'command'} eq 'tts.speak'
        && $sent[0]{'call_args'}{'args'} eq 'one two',
    'another zenka : over the connection, with its arguments'
);

my $file = tempdir( 'CLEANUP' => TRUE ) . '/made';
@sent = ();
ok( $start->("sleep 1 ; touch $file") eq 'program' && !-e $file,
    'a program : does not hold up the menu' );
my $waited = 0;
select undef, undef, undef, 0.13 while !-e $file and $waited++ < 42;
ok( -e $file && @sent == 0,  'and it runs' );
ok( !defined $start->('  '), 'an empty command does nothing' );

## the window an answer leads to ##
my @begun;
$code{'protocol-7-menu.item.start'} = sub { push @begun, shift };
open $fh, '<:raw', "$main::root_path/src/protocol-7-menu.answer.next"
    or die "cannot read the module : $OS_ERROR";
$source = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> };
close $fh;
my $next = eval 'sub {' . p7_syntax__translate($source) . "\n}"
    or die $EVAL_ERROR;
my $found = { 'next' => 'host-edit host-b 192.0.2.13' };
$next->( $found, $ARG ) foreach 'later', 'not ours';
ok( @begun == 0, 'later, not ours : no window' );
$next->( $found, 'add' );
ok( "@begun" eq 'xterm -e p7-host-edit add-offer host-b 192.0.2.13',
    'add : host-edit with the host' );

foreach my $wrong (
    '',
    'sh host-b 192.0.2.13',
    'host-edit host-b;id 192.0.2.13',
    'host-edit host-b $(id)',
    'host-edit -e 192.0.2.13',
    "host-edit host-b 192.0.2.13\n",
    'host-edit host-b 192.0.2.13 x'
) {
    $next->( { 'next' => $wrong }, 'add' );
    ok( @begun == 1, 'nothing starts for : ' . $wrong =~ s{\n}{\\n}r );
}

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,,.,,.,,.,,,..,,,,.,,..,...,..,,.,.,.,.,.,,,..,,...,...,.,.,,.,,,,,,,..,..,,
#4YCYDTRQPXJ4GD7INMAN7I3Y62DF3MD4BFRJAZMOXVT3NPSVDSNKW5URS4HM2SEAJSIBHUET2BB52
#\\\|GA2L45WOW2K7O24KNOEANTAW7W2UPKVXILXKJAXILDQ7DLDVWW4 \ / AMOS7 \ YOURUM ::
#\[7]4EPQF26Z4LVJYFX55LPVAIKZCR4VEE2FODDS76K35BB7W7N26CBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
