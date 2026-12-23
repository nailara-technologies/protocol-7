#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use FindBin qw| $RealBin |;

use constant TRUE  => 5;
use constant FALSE => 0;
use constant τ     => 8 * atan2( 1, 1 );

my $root = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );
our %code;
our %data;
our $call;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub translate_code {
    my $source = shift;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>(?=\s*->)|"\$code{$1}"|eg;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>|"\$code{$1}->()"|eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $source =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $source;
}

my $load_count = 0;

sub load_module {
    my $name = shift;
    $load_count++;
    say "# module $load_count $name" if $ENV{'DEBUG_MPV_FADE'};
    my $path = File::Spec->catfile( $root, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $source = <$fh>;
    close $fh;
    $source =~ s{\n#[^\n]*\z}{\n} while $source =~ m{\n#[,\[\\|:][^\n]*\z};
    my @segments = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $source, -1;

    for ( my $index = 0; $index < @segments; $index += 2 ) {
        $segments[$index] = translate_code( $segments[$index] );
    }
    my $sub = eval "use utf8; sub { ${\(join '', @segments)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

package Fake::Timer {
    sub new       { return bless { 'active' => 1 }, shift }
    sub is_active { return shift->{'active'} }
    sub cancel    { shift->{'active'} = 0; return }
    sub w         { return shift }
}

my $now = 1000;
my ( @sent, @replies );
$code{'base.time'}               = sub { return $now };
$code{'base.time.steady'}        = sub { return $now };
$code{'base.log'}                = sub { return 1 };
$code{'base.logs'}               = sub { return 1 };
$code{'event.add_timer'}         = sub { return Fake::Timer->new };
$code{'mpv.send_command'}        = sub { push @sent,    $ARG[-1]; return };
$code{'base.callback.cmd_reply'} = sub { push @replies, [@ARG];   return };

load_module($ARG)
    for qw| base.calc_gauss base.curve.register base.curve.cancel
    base.curve.eval base.curve.init base.curve.tick
    mpv.handler.audio_fade mpv.cmd.fade
    mpv.handler.event.property-change.volume |;

## the loader hands a command its argument as $call ##
my $fade_code = $code{'mpv.cmd.fade'};
$code{'mpv.cmd.fade'} = sub { local $call = shift; $fade_code->() };

sub reset_state {
    %data = (
        'mpv' => {
            'current'      => { 'volume' => 77, 'volume_target' => 77 },
            'start_volume' => 77,
            'startup'      => { 'volume_initialized' => 1 },
        }
    );
    @sent = @replies = ();
    return;
}

## run the curve timer, the player reports each level it was given ##
sub run_for {
    my $end = $now + shift;
    while ( $now < $end ) {
        $now += 0.05;
        my $timer  = $data{'base'}{'curve'}{'timer'} // last;
        my $before = @sent;
        $code{'base.curve.tick'}->($timer);
        $code{'mpv.handler.event.property-change.volume'}
            ->( { 'data' => $sent[-1] } )
            if @sent > $before;
    }
    return;
}

reset_state();
$code{'mpv.cmd.fade'}->( { 'args' => '20', 'reply_id' => 1 } );
run_for(2.2);
ok( ( $sent[-1] < 77 and $sent[-1] > 20 ), 'half way between both levels' );
ok( $data{'mpv'}{'current'}{'volume_target'} == 20,
    'the target survives the levels passing by'
);
run_for(5);
ok( $sent[-1] == 20, 'the exact target is reached' );
ok( ( @replies == 1 and $replies[0][1]{'mode'} eq 'true' ),
    'one reply, when done' );
ok( !defined $data{'base'}{'curve'}{'timer'}, 'the timer stops when idle' );

reset_state();
my $done = 0;
$code{'mpv.cmd.fade'}->(
    {   'args'          => '0',
        'on_done_extra' => sub {
            $code{'mpv.cmd.fade'}
                ->( { 'args' => '77', 'on_done_extra' => sub { $done++ } } );
        }
    }
);
my $mark;
for ( 1 .. 300 ) {
    run_for(0.05);
    $mark //= @sent if @sent and $sent[-1] == 0;
}
ok( defined $mark, 'fade, then fade : silent in between' );
ok( ( defined $mark and @sent > $mark and $sent[$mark] < 3 ),
    'the second fade starts from silence' );
ok( ( $sent[-1] == 77 and $done == 1 ), 'and it runs to its end' );

reset_state();
$code{'mpv.cmd.fade'}->( { 'args' => '0',  'reply_id' => 1 } );
$code{'mpv.cmd.fade'}->( { 'args' => '77', 'reply_id' => 2 } );
run_for(8);
ok( $sent[-1] == 77, 'fading back at once stops the first fade' );
ok( @replies == 2,   'both callers get a reply' );

reset_state();
my $reply = $code{'mpv.cmd.fade'}->( { 'args' => '77' } );
ok( ( $reply->{'mode'} eq 'true' and !@sent ),
    'nothing to do at the same level'
);

reset_state();
$code{'mpv.cmd.fade'}->( { 'args' => '-7' } );
run_for(8);
ok( $sent[-1] == 70, 'a relative level' );

say "$pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,..,,,.,...,,.,,.,,,..,,.,.,.,,,,,,,.,.,.,,,..,,...,...,..,,...,,.,,.,,,...,
#GYOGQO56T7CVDCSYEZC6RFSAV5BSLQOUCG6WO6W4BTCOBMD7AWWMK7CTPZM4OHKFWRAIAOXFYJFV6
#\\\|NW2Y5URE6LGA7SDTUOPNUM4GWOJPYLZQQA5V2WAXHZTJG4WSGO6 \ / AMOS7 \ YOURUM ::
#\[7]U73VTKD4THMLTW25BOYUDRRFIK7SYZVWXIPXYTX5DX3XHNSEWCDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
