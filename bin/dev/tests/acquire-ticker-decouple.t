#!/usr/bin/env perl

## acquire never blocks on the ticker : stub cube, ticker absent \ present ##
## \ leaving mid-batch                                                     ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use FindBin               qw| $RealBin |;
use Test::More;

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
    open my $fh, qw| < |, $path or die "$path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    my $cref = eval "sub {\n" . p7_syntax__translate($src) . "\n}";
    die "$name : $EVAL_ERROR" if $EVAL_ERROR or ref $cref ne qw| CODE |;
    $code{$name} = $cref;
}

{

    package P7TestTimer;
    sub new       { return bless { 'active' => 1 }, shift }
    sub cancel    { $_[0]->{'active'} = 0 }
    sub is_active { return $_[0]->{'active'} }
}

my @timers;
my $now = 1000;
$code{'event.add_timer'} = sub {
    my $timer = P7TestTimer->new;
    push @timers, { 'args' => shift, 'timer' => $timer };
    return $timer;
};
$code{'base.log'}             = sub { return TRUE };
$code{'base.logs'}            = sub { return TRUE };
$code{'base.time'}            = sub { return $now };
$code{'base.reply.mode_text'} = sub { return ( $_[0]->{'mode'} // '' ) };

## stub cube : ticker present or not, route-send fails after n sends ##
my %cube = ( 'ticker' => FALSE, 'fail_after' => undef, 'held' => FALSE );
my @sent;
my @held_replies;
$code{'protocol-7.route-send'} = sub {
    my $msg = shift;
    if ( $msg->{'command'} eq qw| present | ) {
        push @sent, $msg;
        my $reply = { 'mode' => $cube{'ticker'} ? 'true' : 'false' };
        if ( $cube{'held'} ) { push @held_replies, $reply; return TRUE }
        push @held_replies, $reply;
        return TRUE;
    }
    return FALSE
        if defined $cube{'fail_after'} and $cube{'fail_after'}-- <= 0;
    ## a send in present-only mode to an absent ticker would wake it ##
    $cube{'woken'}++ if not $cube{'ticker'};
    push @sent, $msg;
    return TRUE;
};

load_module($_) for qw|
    base.interval.rhythm.non-linear base.interval.next
    acquire.ticker.update acquire.ticker.flush acquire.ticker.present_reply |;

$data{'base'}{'interval'}{'cfg'}{'type'}{'acquire-ticker'}
    = { 'start' => 1.3, 'factor' => 1.2, 'cap' => 34, 'cap_jitter' => 0.3 };
$data{'base'}{'interval'}{'cfg'}{'type'}{'acquire-ticker-presence'}
    = { 'start' => 1.3, 'factor' => 1, 'cap' => 1.3, 'cap_jitter' => 0 };
$data{'acquire'}{'transcript'}{'jobs'} = {};

sub set_new {
    my $title = shift;
    $data{'acquire'}{'channels'} = {
        'c' => {
            'label'   => 'chan',
            'address' => 'a',
            'new'     => [ { 'title' => $title } ]
        }
    };
}

sub fire_timers {
    my @due = grep { $_->{'timer'}->is_active } @timers;
    @timers = ();
    foreach my $t (@due) {
        $t->{'timer'}->cancel;
        $code{ $t->{'args'}{'handler'} }->();
    }
    return scalar @due;
}

sub deliver_replies {
    my @r = @held_replies;
    @held_replies = ();
    $code{'acquire.ticker.present_reply'}->($_) for @r;
}

sub status_sends {
    grep { $_->{'command'} =~ m{^ticker\.} } @sent;
}

## 1 : ticker absent ##
set_new('one');
is( $code{'acquire.ticker.update'}->(), TRUE, 'update returns at once' );
is( scalar(@sent),                      0,    'update itself sends nothing' );
set_new('two');
$code{'acquire.ticker.update'}->();
is( scalar(@timers), 1, 'one batch timer for two updates' );
ok( $timers[0]{'args'}{'after'} > 0, 'delay from base.interval.next' );
is( $data{'acquire'}{'ticker'}{'pending'}{'acquire'},
    'acquire :. new : chan : two .:',
    'newer line replaced the older'
);
fire_timers();
deliver_replies();
is( scalar( status_sends() ), 0, 'nothing sent to an absent ticker' );
ok( !$cube{'woken'}, 'absent ticker never woken' );
ok( scalar(@timers), 'queue re-armed while ticker away' );

## 2 : ticker present ##
$cube{'ticker'} = TRUE;
$now += 2;
fire_timers();
deliver_replies();
my @st = status_sends();
is( scalar(@st), 1, 'one status line sent when present' );
is( $st[0]{'call_args'}{'args'},
    'acquire acquire :. new : chan : two .:',
    'newest line sent'
);
ok( !exists $st[0]{'reply'}, 'status send is fire-and-forget' );
@sent = ();
$code{'acquire.ticker.update'}->();
fire_timers();
deliver_replies();
is( scalar( status_sends() ), 0, 'unchanged line not resent' );

## 3 : ticker going away mid-batch ##
set_new('three');
$data{'acquire'}{'ticker'}{'pending'}{'other'} = 'x';
$cube{'fail_after'}                            = 0;
@sent                                          = ();
$code{'acquire.ticker.update'}->();
fire_timers();
deliver_replies();
is( scalar( status_sends() ), 0, 'failed send dropped nothing silently' );
ok( exists $data{'acquire'}{'ticker'}{'pending'}{'acquire'},
    'line kept for later' );
ok( scalar(@timers), 're-armed after a failed send' );
$cube{'ticker'}     = FALSE;
$cube{'fail_after'} = undef;
$now += 2;
fire_timers();
deliver_replies();
is( scalar( status_sends() ), 0, 'no send after it left' );
ok( !$cube{'woken'}, 'still never woken' );

## 4 : lost presence reply expires ##
$cube{'held'} = TRUE;
$now += 2;
fire_timers();
@held_replies = ();    ## reply lost ##
ok( $data{'acquire'}{'ticker'}{'presence'}{'pending'}, 'presence pending' );
$now += 2;
$cube{'held'}   = FALSE;
$cube{'ticker'} = TRUE;
$code{'acquire.ticker.update'}->();
fire_timers();
deliver_replies();
ok( scalar( status_sends() ) >= 1, 'lost reply expired, line delivered' );

## 5 : mode off + wake ##
@sent = ();
$data{'acquire'}{'cfg'}{'ticker'}{'mode'} = 'off';
set_new('four');
$code{'acquire.ticker.update'}->();
fire_timers();
is( scalar(@sent), 0, 'off : nothing sent' );
$data{'acquire'}{'cfg'}{'ticker'}{'mode'} = 'wake';
$cube{'ticker'} = FALSE;
$code{'acquire.ticker.update'}->();
fire_timers();
ok( $cube{'woken'}, 'wake : sends without presence check' );
ok( !grep( { $_->{'command'} eq 'present' } @sent ), 'wake : no present' );

done_testing();

#,,,.,...,,,,,,..,...,.,.,,..,...,,,,,.,.,..,,..,,...,...,,.,,.,.,,..,,,.,...,
#PLWPIKHV7DEZLYMISK7UQMK2RAGUVEUJ6KSU5U3OFJXHYTHV6TDLH4OHFY5ZRIAWDY5TSFTF2BLFW
#\\\|CQ7JTZB6OBP6P6A42K3ZDGHU6EDPL4Z6GAGUYUOIJPKJUBI33Q5 \ / AMOS7 \ YOURUM ::
#\[7]JD3GXZVVANVV5KN52HQP2RZUCMIPYVJTX33O67HU53EV374KZMDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
