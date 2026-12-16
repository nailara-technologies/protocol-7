#!/usr/bin/env perl

use v5.32.0;
use strict;
use English;
use warnings;
use bytes;

## the zenka status feed : v7-zenki.watch_status [ sender ] and
## base.zenki.watch_status [ subscriber ] joined in one process, REAL modules,
## only the stream, route and timer calls are stand-ins. starts nothing.

use FindBin qw| $RealBin |;
use lib "$RealBin/../../data/lib-path/pm";
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

use constant TRUE  => 5;
use constant FALSE => 0;

our %code;
our %data;
our $call;

my ( $pass, $fail ) = ( 0, 0 );

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $cond ? $pass++ : $fail++;
    say $cond ? 'ok   - ' : 'FAIL - ', $label;
}

foreach my $name (
    qw| v7-zenki.status_feed.line v7-zenki.status_feed.push
    v7-zenki.zenka.cmd.watch_status
    base.zenki.watch_status base.zenki.watch_status.reply |
) {
    open( my $fh, '<', "$RealBin/../../src/$name" )
        or die "$name : $OS_ERROR";
    my $source = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> };
    $source = p7_syntax__translate($source);
    $code{$name} = eval "no bytes; sub {\n$source\n}" or die $EVAL_ERROR;
}

my ( @streams, @routes, @timers, @locals, @logs );
my $gone = FALSE;
%code = (
    %code,
    'base.logs'        => sub { push @logs,    \@ARG },
    'base.stream.open' => sub { push @streams, $ARG[0]; $ARG[0] },
    'base.stream.push' => sub {
        my ( $stream, $text ) = @ARG;
        return 0 if $gone or $stream->{'gone'};
        push @{ $stream->{'sent'} }, $text->$*;
        return length $text->$*;
    },
    'zenka.get_id' =>
        sub { $ARG[0] =~ m{^(?:coding|mpv|memory)$} ? 7 : undef },
    'v7-zenki.instance_ids' =>
        sub { keys $data{'v7-zenki'}{'zenka'}{'instance'}->%* },
    'protocol-7.route-send' => sub { push @routes, $ARG[0] },
    'base.interval.next'    => sub { return 13 },
    'event.add_timer'       => sub { push @timers,        $ARG[0] },
    'strm.local.register'   => sub { push @locals,        $ARG[1]; TRUE },
    'test.handler'          => sub { push @main::changes, $ARG[0] },
);
our @changes;

my $instances = $data{'v7-zenki'}{'zenka'}{'instance'} = {
    '11' => { 'zenka_name' => 'coding', 'status' => 'online' },
    '12' => {
        'zenka_name' => 'mpv',
        'subname'    => 'audio-0',
        'status'     => 'starting'
    },
};

sub watch {
    $call = { 'args' => shift, 'session_id' => 1, 'command_id' => 2 };
    return $code{'v7-zenki.zenka.cmd.watch_status'}->();
}

sub change {
    my ( $id, $new ) = @ARG;
    my $old = $instances->{$id}{'status'};
    $instances->{$id}{'status'} = $new;
    $code{'v7-zenki.status_feed.push'}->( $id, $old );
}

## the sender ##
ok( watch('')->{'mode'} eq 'false',       'no name is refused' );
ok( watch('nosuch')->{'mode'} eq 'false', 'an unknown zenka is refused' );
ok( !@streams,                            'a refusal opens no stream' );
ok( watch('coding memory')->{'mode'} eq 'deferred', 'a watch is accepted' );
ok( $streams[0]{'sent'}[0] eq "coding - online 11\nmemory - offline -\n",
    'the current status comes first, without an instance it is offline'
);
watch('mpv[audio-0]');
watch('mpv');
watch('*');
change( 11, 'restart' );
change( 12, 'online' );
ok( "@{ $streams[0]{'sent'} }[1 .. $#{ $streams[0]{'sent'} }]" ne ''
        && $streams[0]{'sent'}[-1] eq "coding online restart 11\n"
        && @{ $streams[0]{'sent'} } == 2,
    'a watcher gets the changes of its zenki only'
);
ok( $streams[$ARG]{'sent'}[-1] eq "mpv[audio-0] starting online 12\n",
    "subname : watcher $ARG gets it" )
    foreach 1 .. 3;
ok( @{ $streams[3]{'sent'} } == 3, '* gets all changes' );
$streams[0]{'gone'} = TRUE;
change( 11, 'starting' );
ok( @{ $data{'v7-zenki'}{'status_feed'}{'watchers'} } == 3,
    'a watcher whose stream is gone drops out'
);

## the subscriber ##
my $want = { 'zenki' => 'coding', 'handler' => 'test.handler' };
$code{'base.zenki.watch_status'}->($want);
ok( !@routes, 'nothing is sent before the cube session is up' );
$ARG->() foreach @{ $data{'system'}{'callbacks'}{'initialized'} };
$data{'system'}{'callbacks'}{'initialized_run'} = TRUE;
$code{'base.zenki.watch_status'}->($want);
ok( @routes == 1, 'the same watch twice opens one stream' );
my $params = $routes[0]{'reply'}{'params'};
my $reply  = $code{'base.zenki.watch_status.reply'};
$reply->(
    { 'cmd' => 'STRM', 'args' => 'open', 'cmd_id' => 5, 'params' => $params }
);
ok( @locals == 1, 'the open stream gets a consumer' );
my $local = { 'buf' => "coding - online 11\ncoding onl" };
$locals[0]{'watcher'}->($local);
ok( @changes == 1 && $changes[0]{'new'} eq 'online', 'one whole line' );
$local->{'buf'} .= "ine restart 11\n";
$locals[0]{'watcher'}->($local);
ok( @changes == 2
        && "@{ $changes[1] }{qw| zenka old new instance |}" eq
        'coding online restart 11',
    'a line split over two frames'
);
$locals[0]{'on_eof'}->();
ok( @timers == 1 && @routes == 1, 'the end of the stream sets a timer' );
$timers[0]{'cb'}->();
ok( @routes == 2, 'the timer opens the stream again' );
$reply->(
    {   'cmd'       => 'FALSE',
        'call_args' => { 'args' => 'denied' },
        'params'    => $params
    }
);
ok( @timers == 2 && $logs[-1][-1] eq 'denied',
    'a refusal is logged and tried again'
);

say "status watch tests : $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,,.,.,,,..,,.,,,.,.,,,,,.,,,,..,.,,,...,,,,,..,,...,..,,.,.,,,,,,,.,,.,,,,.,
#64IC3SV3FYGHKNZPLZXFJK63VFW3CS5CLWABFZLJWIETRYN4TAVIKZNUTM6223RZQWRYW5YH2G374
#\\\|B33NSMQDBQUTSPY72OR6XVZKL4AMJTTE6L3XBA7ZPA7ULTKQNMI \ / AMOS7 \ YOURUM ::
#\[7]4YLPIKPH3M4E2KWG4DRISXREJJ7M6QOR4J2N7PHX24EZKNFWMEAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
