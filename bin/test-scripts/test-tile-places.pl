#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## tile zenka : move instead of restart, remembered places  runs the real ##
## modules, every command sent is caught by a stand-in                    ##
##                                                                        ##
## P7_TEST_SRC=<dir> : modules found there replace those in src\          ##
## [ the two changed modules of an older commit : the move tests fail ]   ##

use Cwd        qw| abs_path |;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use FreezeThaw qw| cmpStr |;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root = abs_path("$RealBin/../..");
my $dir  = tempdir( CLEANUP => 1 );

our ( %code, %data, $call );
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub translate_code {
    my $source = shift;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $source =~ s{<([A-Za-z][-\w]*(?:\.[-\w]+)*)>}{
        chr(36) . qq|data{'| . join( "'}{'", split m|\.|, $1 ) . qq|'}|
    }ge;
    return $source;
}

sub load_module {
    my $name     = shift;
    my $override = ( $ENV{'P7_TEST_SRC'} // '' ) . "/$name";
    my $path     = -f $override ? $override : "$root/src/$name";
    open my $fh, '<:encoding(UTF-8)', $path or return;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $source = <$fh>;
    close $fh;
    my @segments = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $source, -1;

    for ( my $index = 0; $index < @segments; $index += 2 ) {
        $segments[$index] = translate_code( $segments[$index] );
    }
    ## as in a zenka : '$call' is set for commands ##
    my $body = join '', @segments;
    my $set  = $name =~ m|\.cmd\.| ? 'local $call = shift; ' : '';
    $code{$name} = eval "no strict 'refs'; sub { $set$body\n }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
}

load_module($ARG) for qw|
    tile.calculate_coordinates  tile.process-tile-group
    tile.handler.transition     tile.switch-tile-group
    tile.cmd.switch-group       tile.place.check
    tile.place.load             tile.place.save
    tile.place.coordinates      tile.move-window
    tile.handler.move-window_reply
    tile.cmd.set-place          tile.cmd.reset-place
    |;

##[ stand-ins ]##

my ( @sent, %reply, $x11_sid, $write_ok );

$code{$ARG} = sub {TRUE}
    for qw| base.log base.logs file.put protocol-7.command.send.local |;
$code{'base.sort'}                      = sub { sort keys $_[0]->%* };
$code{'base.reverse-sort'}              = sub { reverse sort keys $_[0]->%* };
$code{'base.ntime'}                     = sub {1};
$code{'base.time'}                      = sub {1};
$code{'protocol-7.route-send'}          = sub { push @sent, shift };
$code{'base.zenki.resolve_primary_sid'} = sub { $_[1]->($x11_sid) };
$code{'base.callback.cmd_reply'}        = sub { $reply{ $_[0] } = $_[1] };
$code{'file.zenka_dir.write'}           = sub {
    my ( $name, $sref ) = @ARG;
    return undef if not $write_ok;
    open my $fh, '>', "$dir/$name" or die $OS_ERROR;
    print {$fh} $sref->$*;
    close $fh;
    return length $sref->$*;
};
$code{'file.zenka_dir.load'} = sub {
    my $name = shift;
    open my $fh, '<', "$dir/$name" or return undef;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $content = <$fh>;
    return \$content;
};

## a desktop with group 'a' running, all start-up work done ##
sub desktop {
    my (%groups) = @ARG;
    unlink "$dir/places" if not delete $groups{'keep_places'};
    ( @sent,    %reply )    = ();
    ( $x11_sid, $write_ok ) = ( 42, TRUE );
    %data = (
        'x11' => {
            'screen' => {
                'width'       => 1000,
                'height'      => 500,
                'orientation' => 'landscape'
            }
        },
        'tile' => {
            'cfg_directory'          => $dir,
            'setup'                  => { 'tile'         => \%groups },
            'startup'                => { 'initializing' => 0 },
            'current_tile_group'     => 'a',
            'transition_in_progress' => 0,
            'transition' => { 'status' => { 'zenki' => { 'stop' => {} } } },
        }
    );
    foreach my $name ( sort keys $groups{'a'}->%* ) {
        my $make = $code{'tile.place.coordinates'} // sub { {} };
        $data{'tile'}{'coordinates'}{$name}
            = $make->( $name, $groups{'a'}{$name} );
        $data{'tile'}{'window_ids'}{$name} = '700';
    }
}

sub commands {
    join ' , ', map {"$ARG->{command} $ARG->{call_args}{args}"} @sent;
}

sub answer {    ## reply to the oldest command sent ##
    my ( $cmd, $args ) = @ARG;
    my $msg = shift @sent // return;
    $code{ $msg->{'reply'}{'handler'} }->(
        {   'cmd'       => $cmd,
            'call_args' => { 'args' => $args // '' },
            'params'    => $msg->{'reply'}{'params'}
        }
    );
}

sub command {
    my ( $name, $args ) = @ARG;
    return $code{"tile.cmd.$name"}->( { 'args' => $args, 'reply_id' => 1 } );
}
sub switch_to { command( 'switch-group', shift ) }
sub busy      { $data{'tile'}{'transition_in_progress'} }

my %half  = ( 'left' => '0%',  'width' => '50%', 'fade' => 1 );
my %right = ( 'left' => '50%', 'width' => '50%', 'fade' => 1 );

##[ groups ]##

desktop( 'a' => { 'mpv[l]' => {%half} }, 'b' => { 'mpv[l]' => {%right} } );
switch_to('b');
ok( commands() eq '42.set_geometry 700 500x500+500+0',
    'changed place only : moved, not started [ ' . commands() . ' ]' );
ok( busy(), 'transition waits for the move' );
switch_to('a');
ok( $data{'tile'}{'transition_queue'}->@* == 1, 'next switch is queued' );
answer('TRUE');
ok( commands() eq '42.set_geometry 700 500x500+0+0',
    'only moves : transition completes, the queue continues'
);
answer('TRUE');
ok( !busy(), 'transition complete, queue empty' );
ok( !@sent,  'nothing else was sent' );

desktop( 'a' => { 'mpv[l]' => {%half} }, 'b' => { 'mpv[l]' => {%half} } );
switch_to('b');
ok( ( !@sent and !busy() ), 'identical entry : not touched' );

foreach my $key (qw| fade start_zenki prepare_cmd light_mode right bottom |) {
    desktop(
        'a' => { 'mpv[l]' => {%half} },
        'b' => { 'mpv[l]' => { %right, $key => 'other' } }
    );
    switch_to('b');
    ok( commands() eq 'v7-zenki.start mpv[l]', "'$key' changed : started" );
}

foreach my $id ( undef, '700 701' ) {
    desktop(
        'a' => { 'mpv[l]' => {%half} },
        'b' => { 'mpv[l]' => {%right} }
    );
    $data{'tile'}{'window_ids'}{'mpv[l]'} = $id;
    switch_to('b');
    ok( commands() eq 'v7-zenki.start mpv[l]',
        sprintf 'window id [ %s ] : started',
        $id // 'unknown'
    );
}

desktop( 'a' => { 'mpv[l]' => {%half} }, 'b' => { 'mpv[l]' => {%right} } );
switch_to('b');
answer( 'FALSE', 'ConfigureWindow error' );
ok( commands() eq 'v7-zenki.start mpv[l]', 'X-11 false : started' );
ok( busy(),                                'transition waits for the start' );
answer( 'TRUE', 'job 7' );
answer('TRUE');
ok( ( !@sent and !busy() ), 'transition complete after the start' );

desktop( 'a' => { 'mpv[l]' => {%half} }, 'b' => { 'mpv[l]' => {%right} } );
$x11_sid = undef;
switch_to('b');
ok( commands() eq 'v7-zenki.start mpv[l]', 'no X-11 zenka : started' );
ok( busy(),                                'and the transition waits' );

## refused while a zenka is being stopped : started once, with the others ##
desktop(
    'a' => { 'mpv[l]' => {%half},  'old'    => {} },
    'b' => { 'mpv[l]' => {%right}, 'ticker' => {} }
);
switch_to('b');
ok( commands() eq 'v7-zenki.get-instance-ids old , '
        . '42.set_geometry 700 500x500+500+0',
    'stop and move together'
);
@sent = reverse @sent;
answer( 'FALSE', 'refused' );
ok( commands() eq 'v7-zenki.get-instance-ids old', 'start is held back' );
answer( 'FALSE', 'not online' );
ok( join( ' ', sort map { $ARG->{'call_args'}{'args'} } @sent ) eq
        'mpv[l] ticker',
    'then both are started once'
);
ok( !defined $data{'tile'}{'window_ids'}{'old'},
    'window id of a stopped zenka is dropped'
);
for ( 1 .. 2 ) { answer( 'TRUE', 'job 7' ) }
for ( 1 .. 2 ) { answer('TRUE') }
ok( !busy(), 'mixed transition completes' );

desktop( 'a' => { 'mpv[l]' => {%half} }, 'b' => { 'mpv[l]' => {%right} } );
$data{'tile'}{'startup'}{'initializing'} = 1;
switch_to('b');
ok( commands() !~ m|set_geometry|, 'initializing : no moves' );

##[ places ]##

if ( $code{'tile.cmd.set-place'} ) {

    my @groups = (
        'a' => { 'mpv[l]' => {%half},  'mpv[r]' => {%right} },
        'b' => { 'mpv[l]' => {%right}, 'mpv[r]' => {%right} }
    );
    desktop(@groups);
    my $before = FreezeThaw::freeze( $data{'tile'}{'setup'} );

    my $r = command( 'set-place', 'mpv[l] 10.5 20 30 40' );
    ok( $r->{'mode'} eq 'deferred', 'set-place waits for X-11' );
    ok( commands() eq '42.set_geometry 700 300x200+105+100',
        'set-place moves that one tile' );
    answer('TRUE');
    ok( $reply{1}{'mode'} eq 'true', 'set-place answers true' );
    ok( FreezeThaw::freeze( $data{'tile'}{'setup'} ) eq $before,
        'the group set-up is not changed' );

    switch_to('b');
    ok( ( !@sent and !busy() ), 'remembered place overrides a group switch' );
    $data{'tile'}{'window_ids'}{'mpv[l]'} = undef;
    switch_to('a');
    ok( !@sent, 'same with an unknown window' );

    desktop( @groups, 'keep_places' => 1 );
    ok( $data{'tile'}{'coordinates'}{'mpv[l]'}{'left'} == 105,
        'place is read from file after a restart'
    );
    ok( $data{'tile'}{'coordinates'}{'mpv[r]'}{'left'} == 500,
        'the other tile keeps the place of the group'
    );

    command( 'reset-place', 'mpv[l]' );
    ok( commands() eq '42.set_geometry 700 500x500+0+0', 'reset-place one' );
    answer('FALSE');
    ok( $reply{1}{'mode'} eq 'false', 'refused reset is reported' );
    ok( command( 'reset-place', 'mpv[l]' )->{'mode'} eq 'false',
        'reset-place without a place' );
    ok( command( 'reset-place', '' )->{'mode'} eq 'true',
        'reset-place with none set' );

    command( 'set-place', "mpv[$ARG] -5 0 20 20" ) for qw| l r |;
    ok( commands() =~ m|200x100-50\+0 , |, 'partly off screen is accepted' );
    ( @sent, %reply ) = ();
    command( 'reset-place', '' );
    ok( @sent == 2, 'reset-place all moves both' );
    answer('TRUE');
    ok( !%reply, 'and answers after the last' );
    answer('TRUE');
    ok( $reply{1}{'mode'} eq 'true', 'reset-place all answers true' );
    desktop( @groups, 'keep_places' => 1 );
    ok( !keys $code{'tile.place.load'}->()->%*, 'reset is kept in the file' );

    command( 'set-place', 'l 1 2 3 4' );
    ok( commands() =~ m|30x20\+10\+10|, 'set-place with the short name' );
    command( 'reset-place', 'l' );
    ok( commands() =~ m|500x500\+0\+0|, 'reset-place with the short name' );
    @sent = ();

    $data{'tile'}{'window_ids'}{'mpv[l]'} = undef;
    $r = command( 'set-place', 'mpv[l] 1 2 3 4' );
    ok( ( $r->{'mode'} eq 'true' and !@sent ),
        'set-place, unknown window : remembered, nothing sent' );

    $data{'tile'}{'window_ids'}{'mpv[l]'} = 700;
    command( 'set-place', 'mpv[l] 5 5 5 5' );
    answer('FALSE');
    ok( $reply{1}{'mode'} eq 'false', 'set-place, X-11 false : reported' );

    desktop(@groups);
    $data{'tile'}{'coordinates'}{'foreign'}
        = {qw| left 0 top 0 right 9 bottom 9 |};
    my $n = 0;
    foreach my $bad (
        undef,
        '',
        'mpv[l]',
        'mpv[l] 1 2 3',
        'mpv[l] 1 2 3 4 5',
        'none 1 2 3 4',
        'foreign 1 2 3 4',
        'mpv[l] a 2 3 4',
        'mpv[l] 1% 2 3 4',
        'mpv[l] 1e1 2 3 4',
        "mpv[l] 1 2 3 4\n",
        'mpv[l] 1 2 0 4',
        'mpv[l] 1 2 -3 4',
        'mpv[l] 1 2 101 4',
        'mpv[l] 100 2 3 4',
        'mpv[l] -3 2 3 4',
        'mpv[l] 1 100 3 4',
        'mpv[l] 1 -4 3 4',
        'mpv[l] nan 2 3 4',
        'mpv[l] 1 2 3 .5'
    ) {
        my $result = command( 'set-place', $bad );
        $n++ if $result->{'mode'} ne 'false' or @sent or -e "$dir/places";
    }
    ok( !$n, 'bad input is rejected, nothing sent or written' );

    $write_ok = FALSE;
    $r        = command( 'set-place', 'mpv[l] 1 2 3 4' );
    ok(
        (           $r->{'mode'} eq 'false'
                and !@sent
                and !keys $code{'tile.place.load'}->()->%*
        ),
        'failed write : nothing changed'
    );

    open my $fh, '>', "$dir/places" or die $OS_ERROR;
    print {$fh} "## c\n\nmpv[l] = 1 2 3 4\nbroken\nmpv[r] = 1 2 x 4\nq =\n";
    close $fh;
    desktop( @groups, 'keep_places' => 1 );
    ok( join( ' ', keys $code{'tile.place.load'}->()->%* ) eq 'mpv[l]',
        'bad lines in the file are ignored' );
}

say sprintf '%d passed, %d failed', $pass, $fail;
exit( $fail ? 1 : 0 );

#,,.,,.,,,,.,,,.,,.,.,..,,,,.,,..,,,.,.,.,,,.,..,,...,...,.,,,.,.,.,.,,..,,,.,
#BUSBXBZYFVE3A5FNZCIYTCHVEWTV5GEIFD42GYQUOKKTZHL47IWMUEONTMWG33BCIZWTEW743EUHC
#\\\|3MCIEKC4M4IB53JB5NWGOBUQP7XK6YSPTV32CHJ6SDE6JLMXSJG \ / AMOS7 \ YOURUM ::
#\[7]EOF76FVA7RZBJKLSXJC527RBWVVXMP7HRBJPIA3SDYUEKNLBOYDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
