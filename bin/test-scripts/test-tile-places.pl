#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## tile zenka : move instead of restart, remembered places  runs the real ##
## modules, every command sent is caught by a stand-in                    ##
##                                                                        ##
## P7_TEST_SRC=<dir> : modules found there replace those in src\          ##
## [ the changed modules of an older commit : the tests of them fail ]    ##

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
    die "ok : expected two values" if @ARG != 2;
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
    tile.place.set              tile.request-monitors
    tile.handler.monitors_reply tile.screen-change
    tile.cmd.show-active        tile.cmd.get-underscan
    |;

##[ stand-ins ]##

my ( @sent, @local, %reply, $x11_sid, $write_ok, $monitors );

$code{$ARG} = sub {TRUE}
    for qw| base.log base.logs file.put |;
$code{'protocol-7.command.send.local'} = sub { push @local, shift; TRUE };
$code{'base.sort'}                     = sub { sort keys $_[0]->%* };
$code{'base.reverse-sort'}             = sub { reverse sort keys $_[0]->%* };
$code{'base.ntime'}                    = sub {1};
$code{'base.time'}                     = sub {1};
$code{'protocol-7.route-send'}         = sub {
    my $msg = shift;
    return push @sent, $msg if $msg->{'command'} !~ m|\.get_monitors$|;
    $code{ $msg->{'reply'}{'handler'} }->(    ## answered at once ##
        {   'cmd'    => defined $monitors ? 'SIZE' : 'FALSE',
            'data'   => $monitors,
            'params' => $msg->{'reply'}{'params'}
        }
    );
};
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
    ( @sent, @local, %reply ) = ();
    $monitors = undef;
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
    delete $reply{1};
    my $r = $code{"tile.cmd.$name"}->( { 'args' => $args, 'reply_id' => 1 } );
    return $r->{'mode'} eq 'deferred' ? $reply{1} // $r : $r;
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
    $data{'tile'}{'instance_ids'}{'mpv[l]'} = 7;
    switch_to('b');
    ok( commands() eq 'v7-zenki.restart :wait-up: 7',
        "'$key' changed : restarted by id"
    );
}

foreach my $id ( undef, '700 701' ) {
    desktop(
        'a' => { 'mpv[l]' => {%half} },
        'b' => { 'mpv[l]' => {%right} }
    );
    $data{'tile'}{'window_ids'}{'mpv[l]'}   = $id;
    $data{'tile'}{'instance_ids'}{'mpv[l]'} = 7;
    switch_to('b');
    ok( commands() eq 'v7-zenki.restart :wait-up: 7',
        sprintf 'window id [ %s ] : restarted',
        $id // 'unknown'
    );
}

desktop( 'a' => { 'mpv[l]' => {%half} }, 'b' => { 'mpv[l]' => {%right} } );
$data{'tile'}{'instance_ids'}{'mpv[l]'} = 7;
switch_to('b');
answer( 'FALSE', 'ConfigureWindow error' );
ok( commands() eq 'v7-zenki.restart :wait-up: 7', 'X-11 false : restarted' );
ok( busy(),                                       'waits for the restart' );
answer('TRUE');
ok( ( !@sent and !busy() ), 'transition complete after the restart' );

desktop( 'a' => { 'mpv[l]' => {%half} }, 'b' => { 'mpv[l]' => {%right} } );
$data{'tile'}{'instance_ids'}{'mpv[l]'} = 7;
$x11_sid = undef;
switch_to('b');
ok( scalar( commands() =~ m|^v7-zenki\.restart :wait-up: 7| ),
    'no X-11 zenka : restarted' );
ok( busy(), 'and the transition waits' );

## refused while a zenka is being stopped : started once, with the others ##
desktop(
    'a' => { 'mpv[l]' => {%half},  'old'    => {} },
    'b' => { 'mpv[l]' => {%right}, 'ticker' => {} }
);
$data{'tile'}{'instance_ids'}{'mpv[l]'} = 7;
switch_to('b');
ok( commands() eq 'v7-zenki.get-instance-ids old , '
        . '42.set_geometry 700 500x500+500+0',
    'stop and move together'
);
@sent = reverse @sent;
answer( 'FALSE', 'refused' );
ok( commands() eq 'v7-zenki.get-instance-ids old', 'restart is held back' );
answer( 'FALSE', 'not online' );
ok( join( ' ',
        sort map {"$ARG->{command} $ARG->{'call_args'}{'args'}"} @sent ) eq
        'v7-zenki.restart :wait-up: 7 v7-zenki.start ticker',
    'then restarted and started once'
);
ok( !defined $data{'tile'}{'window_ids'}{'old'},
    'window id of a stopped zenka is dropped'
);
answer('TRUE');
answer( 'TRUE', 'job 7' );
answer('TRUE');
ok( !busy(), 'mixed transition completes' );

desktop( 'a' => { 'mpv[l]' => {%half} }, 'b' => { 'mpv[l]' => {%right} } );
$data{'tile'}{'startup'}{'initializing'} = 1;
switch_to('b');
ok( scalar( commands() !~ m|set_geometry| ), 'initializing : no moves' );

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
    ok( scalar( commands() =~ m|200x100-50\+0 , | ),
        'partly off screen is accepted' );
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
    ok( scalar( commands() =~ m|30x20\+10\+10| ),
        'set-place with the short name'
    );
    command( 'reset-place', 'l' );
    ok( scalar( commands() =~ m|500x500\+0\+0| ),
        'reset-place with the short name'
    );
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

##[ first switch on a desktop ]##

foreach my $keep ( 0, 1 ) {
    desktop(
        'a' => { 'web-browser' => { 'stop_zenki' => 'x' } },
        'b' => { 'mpv[l]'      => {%half} },
        'c' => {}
    );
    $data{'tile'}{'startup'}                 = { 'initializing' => 1 };
    $data{'tile'}{'startup'}{'keep_running'} = 1 if $keep;
    $data{'tile'}{'current_tile_group'}      = undef;
    $data{'tile'}{'transition'}              = {};
    $data{'tile'}{$ARG} = {} for qw| coordinates window_ids |;
    { no warnings; switch_to('b') }
    my $stops = grep { $ARG->{'command'} =~ m|terminate| } @local;

    if ( not $keep ) {
        ok( ( $stops == 2 and commands() =~ m|get-instance-ids| ),
            'first switch, default : stops as before'
        );
        next;
    }
    ok( ( !$stops and commands() eq 'v7-zenki.start mpv[l]' ),
        'first switch, keep_running : only starts [ ' . commands() . ' ]'
    );
    next if $stops;
    ok( !$data{'tile'}{'startup'}{'initializing'}, 'initializing ended' );
    answer( 'TRUE', 'job queued [ID=7]' );
    answer( 'TRUE', "zenka instance '7' is online [42]" );
    ok( !busy(), 'transition completes' );
    switch_to('a');
    ok( commands() eq
            q{42.get-window-ids mpv[l] , v7-zenki.start web-browser},
        'the next switch stops what the group had'
    );

    desktop( 'a' => {}, 'c' => {} );
    $data{'tile'}{'startup'} = { 'initializing' => 1, 'keep_running' => 1 };
    $data{'tile'}{'transition'} = {};
    ok( ( eval { switch_to('c') } and !busy() ),
        'keep_running, empty group : completes'
    );
}

##[ instances tile started ]##

## the same zenka name runs as the user's own : only the id tile started ##
desktop(
    'a' => { 'web-browser' => {} },
    'b' => { 'mpv[l]'      => { %half, 'fade' => 0 } }
);
$data{'tile'}{'instance_ids'}{'web-browser'} = 7;
switch_to('b');
ok( commands() eq 'v7-zenki.notify_offline 7 , v7-zenki.terminate-implicit '
        . '7 , v7-zenki.start mpv[l]',
    'only the instance tile started is stopped'
);
@sent = grep { defined $ARG->{'reply'} } @sent;    ## terminate has none ##
answer('TRUE');
answer( 'TRUE', 'job queued [ID=8]' );
answer( 'TRUE', "zenka instance '8' is online [42]" );
ok( !busy(), 'transition completes' );
ok( $data{'tile'}{'instance_ids'}{'mpv[l]'} == 8,
    'the started instance is remembered'
);
switch_to('a');
ok( commands() eq 'v7-zenki.notify_offline 8 , v7-zenki.terminate-implicit '
        . '8 , v7-zenki.start web-browser',
    'and is stopped by its id on the next switch'
);

## an instance tile did not start is left running and only forgotten ##
desktop( 'a' => { 'web-browser' => {} }, 'b' => { 'mpv[l]' => {%half} } );
$data{'tile'}{'startup'}{'keep_running'} = 1;
switch_to('b');
ok( commands() eq 'v7-zenki.start mpv[l]',
    'not started by tile : left running'
);
ok( busy(), 'waits only for the start' );
answer( 'TRUE', 'job queued [ID=9]' );
answer('TRUE');
ok( !busy(), 'transition completes' );

## a changed running entry is restarted, never started beside itself ##
desktop(
    'a' => { 'mpv[l]' => {%half} },
    'b' => { 'mpv[l]' => { %right, 'fade' => 0 } }
);
$data{'tile'}{'instance_ids'}{'mpv[l]'} = 7;
switch_to('b');
ok( commands() eq 'v7-zenki.restart :wait-up: 7',
    'changed : restart by id, no second instance'
);
answer('TRUE');
ok( ( !busy() and !@sent ), 'the restart completes the transition' );

desktop(
    'a' => { 'mpv[l]' => {%half} },
    'b' => { 'mpv[l]' => { %right, 'fade' => 0 } }
);
switch_to('b');
ok( ( !@sent and !busy() ), 'changed, not ours : left running, logged' );

##[ refused starts ]##

foreach my $reason (
    'maximum concurrency reached for ticker[x]',
    "reached configured maximum concurrency for zenka 'ticker'",
    "zenka 'ticker' not started : disabled"
) {
    desktop(
        'a' => { 'ticker[x]' => { 'fade' => 0 } },
        'b' => { 'ticker[x]' => { 'fade' => 1 } }
    );
    switch_to('b');
    answer( 'FALSE', $reason );
    ok( ( !busy() and !@sent ), "refused : completes [ $reason ]" );
    ok( !$data{'tile'}{'transition'}{'status'}{'zenki'}{'start'}{'ticker[x]'},
        'and is not on the list of the next switch' );
}

## stopped instances make room : one retry per refusal ##
desktop(
    'a' => { 'ticker[x]' => {}, 'ticker[y]' => {} },
    'b' => { 'ticker'    => {} }
);
switch_to('b');
answer( 'TRUE', '11' );
answer( 'TRUE', '12' );
my ($start) = grep { $ARG->{'command'} eq 'v7-zenki.start' } @sent;
my @offline = grep { $ARG->{'command'} =~ m|notify_offline| } @sent;
@sent = $start;
answer( 'FALSE', "reached configured maximum concurrency for 'ticker'" );
ok( ( busy() and !@sent ), 'refused while stopping : waits' );
@sent = @offline;
answer('TRUE');
ok( $sent[-1]{'command'} eq 'v7-zenki.start', 'stopped : started again' );
answer('TRUE');
ok( scalar( grep { $ARG->{'command'} eq 'v7-zenki.start' } @sent ) == 1,
    'the second stop does not start it twice' );
$#sent = 0;
answer( 'TRUE', 'job queued [ID=7]' );
answer('TRUE');
ok( !busy(), 'transition completes' );

##[ fading ]##

foreach my $assigned ( '700', undef ) {
    desktop( 'a' => { 'mpv' => { 'fade' => 1 } }, 'b' => { 'x' => {} } );
    $data{'tile'}{'window_ids'}{'mpv'} = $assigned;
    switch_to('b');
    ok( commands() eq '42.get-window-ids mpv', 'window ids are asked for' )
        if $assigned;
    answer( 'TRUE', '699 700' );    ## 699 : a title with 'mpv' in it ##
    answer( 'TRUE', '11' );
    my ($fade) = grep { $ARG->{'command'} =~ m|fade_out| } @sent;
    ok( $fade->{'call_args'}{'args'} eq '0.8 ' . ( $assigned // 0 ),
        'only assigned windows fade [ ' . $fade->{'call_args'}{'args'} . ' ]'
    );
}

##[ no active group ]##

desktop( 'a' => {} );
$data{'tile'}{'current_tile_group'} = undef;
ok( command($ARG)->{'mode'} eq 'false', "$ARG : clean false" )
    for qw| show-active get-underscan |;
$data{'tile'}{'current_tile_group'} = 'a';
ok( command('show-active')->{'data'} eq 'a', 'show-active : group name' );

##[ monitors ]##

sub three_monitors {
    desktop( 'a' => { 'mpv[l]' => {%half} }, @ARG );
    $data{'x11'}{'screen'}->@{qw| width height |} = ( 5360, 2940 );
    $monitors = "0 1860 1920 1080\n1920 1080 3440 1440\n1062 0 1920 1080";
}
three_monitors();

my $r = command( 'set-place', 'mpv[l] 0 0 10 10' );
ok( ( $r->{'mode'} eq 'false' and !@sent and !-e "$dir/places" ),
    'place on no monitor : rejected' );
@sent = ();
command( 'set-place', 'mpv[l] 10 60 30 30' );
ok( commands() eq '42.set_geometry 700 1608x882+536+1764',
    'without monitor : percent of the screen'
);
@sent = ();
command( 'set-place', 'mpv[l] 50 25 50 50 3440x1440+1920+1080' );
ok( commands() eq '42.set_geometry 700 1720x720+3640+1440',
    'percent of a monitor [ ' . commands() . ' ]'
);
@sent = ();

foreach my $bad (qw| 800x600+0+0 HDMI-1 1920x1080 |) {
    $r = command( 'set-place', "mpv[l] 0 0 50 50 $bad" );
    ok( ( $r->{'mode'} eq 'false' and !@sent ), "monitor '$bad' : rejected" );
}

## restart : the group is processed before X-11 answered ##
three_monitors( 'keep_places' => 1 );
$data{'tile'}{'window_ids'} = {};
my $left = sub { $data{'tile'}{'coordinates'}{'mpv[l]'}{'left'} };
ok( $left->() == 0, 'monitors unknown : place of the group' );
if ( $code{'tile.request-monitors'} ) {
    $code{'tile.request-monitors'}->();
    ok( $left->() == 3640, 'monitors known : remembered place' );

    ## the monitor is removed ##
    $monitors = '0 1860 1920 1080';
    $code{'tile.screen-change'}->('1920 2940');
    my $c = $code{'tile.place.coordinates'}->( 'mpv[l]', {%half} );
    ok( $c->{'left'} == 0, 'monitor gone : place of the group' );
    open my $fh, '<', "$dir/places" or die $OS_ERROR;
    ok( scalar(
            join( '', <$fh> ) =~ m|^mpv\[l\] = 50 25 50 50 3440x1440\+|m
        ),
        'the saved line stays'
    );
    $monitors .= "\n1920 1080 3440 1440";
    $code{'tile.screen-change'}->('5360 2940');
    $c = $code{'tile.place.coordinates'}->( 'mpv[l]', {%half} );
    ok( $c->{'left'} == 3640, 'monitor back : remembered place' );
}

say sprintf '%d passed, %d failed', $pass, $fail;
exit( $fail ? 1 : 0 );

#,,,,,.,.,,.,,,,.,...,,,.,..,,.,.,,..,,,.,.,.,..,,...,...,.,.,..,,..,,,.,,.,,,
#VKG2TEQPG6JY6V3JOPWPOVAOJO6JYALX6WYYYFH4LKM5KPX7HB33SEO5N3FHMZO6UY5CRBNJDR2JY
#\\\|GG2ER466QJ5KEFAXKKTJSBFNS5R63CEDM2PS2PMJGWSMZU6WDSV \ / AMOS7 \ YOURUM ::
#\[7]G3PUO5ST62UJ6OJD46JTIUTGDBNX6NTK3JMGSGY3IF2PMVKKNSAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
