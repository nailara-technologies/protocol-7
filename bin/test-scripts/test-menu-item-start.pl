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

say sprintf '%d checks, %d failed', $checks, $failed;
exit( $failed ? 1 : 0 );

#,,,,,...,...,...,,,,,,,.,.,,,,,,,,,.,...,..,,..,,...,...,...,,,.,...,,,,,,.,,
#S42AQ5D4Q5WEZ23GR3RFMO4GJXOR2ZVXKFDPJZ6FFW37NMZUEWXBLJJS5M7ATT6W6EBIZMGGDJHZ4
#\\\|KVIU44XUXVG6AH5XWY242MYOGE646ZSZWY3K2NC3LNO7LBBHIHH \ / AMOS7 \ YOURUM ::
#\[7]VIWHZDLPG4KNUPRW3RLTGNVTIGBCOWB3UEI2UJKVBIVIXW4PDOAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
