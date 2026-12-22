#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;
use POSIX   ();
use Socket;

use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up   = File::Spec->updir;
    my $root = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    $main::root_path = $root;
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our %data;
our %code;
our @ARG;

my $checks = 0;
my $failed = 0;

sub ok {
    my ( $cond, $label ) = @ARG;
    $checks++;
    if ($cond) { say "ok   : $label"; return TRUE }
    $failed++;
    say "FAIL : $label";
    return FALSE;
}

sub compile_module {
    my ($name) = @ARG;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open( my $fh, '<:raw', $path ) or die "cannot read $name";
    my $source = join( '', <$fh> );
    close($fh);
    my $compiled = eval 'sub { ' . p7_syntax__translate($source) . ' }';
    die "$name compile : $EVAL_ERROR" if not $compiled;
    return $compiled;
}

{

    package Glib::Timeout;
    sub add { my ( $class, $ms, $callback ) = @ARG; return $callback->() }

    package FocusTest::Widget;
    sub new           { return bless { 'text' => '', 'focus' => 0 }, shift }
    sub get_text      { return $ARG[0]->{'text'} }
    sub set_text      { $ARG[0]->{'text'}      = $ARG[1]; return 5 }
    sub set_sensitive { $ARG[0]->{'sensitive'} = $ARG[1]; return 5 }
    sub grab_focus    { $ARG[0]->{'focus'}++; return 5 }
}

my $authenticate = compile_module('login-screen.authenticate');
$code{'login-screen.lock_feedback'}
    = sub { $data{'login-screen'}{'widget'}{'status'}->set_text( $ARG[0] ) };
$code{'login-screen.show_greeter'} = sub {
    $data{'login-screen'}{'state'} = 'greeter';
    return TRUE;
};

## one attempt against a helper that answers with a fixed reply    ##
## [ undef = helper closes without answering, as after a timeout ] ##
sub attempt {
    my (%arg) = @ARG;
    socketpair( my $client, my $server, AF_UNIX(), SOCK_STREAM(),
        PF_UNSPEC() )
        or die 'socketpair';
    my $pid = fork() // die 'fork';
    if ( $pid == 0 ) {
        close($client);
        sysread( $server, my $header, 4 ) == 4 or POSIX::_exit(120);
        sysread( $server, my $frame,  unpack( 'N', $header ) );
        syswrite( $server, $arg{'reply'} ) if defined $arg{'reply'};
        close($server);
        POSIX::_exit(0);
    }
    close($server);
    my $d = $data{'login-screen'} = {};
    $d->{'state'}             = $arg{'state'};
    $d->{'session_user'}      = 'testuser';
    $d->{'lock'}{'grabbed'}   = $arg{'grabbed'} // FALSE;
    $d->{'auth_helper'}{'fh'} = $client;
    $d->{'widget'}{$ARG}      = FocusTest::Widget->new
        for qw| user password button status |;
    $d->{'widget'}{'user'}->set_text('testuser');
    $d->{'widget'}{'password'}->set_text('wrong');
    $authenticate->();
    close($client);
    waitpid( $pid, 0 );
    return $d->{'widget'};
}

foreach my $case (
    [ 'refused attempt',   "WAIT 3\n" ],
    [ 'failed attempt',    "NO\n" ],
    [ 'timed out attempt', undef ]
) {
    my ( $label, $reply ) = @{$case};
    my $w = attempt(
        'state'   => 'locked',
        'grabbed' => TRUE,
        'reply'   => $reply
    );
    ok( $w->{'password'}{'focus'} == 1 && $w->{'password'}{'text'} eq '',
        "locked : $label refocuses and clears the password field"
    );

    $w = attempt( 'state' => 'greeter', 'reply' => $reply );
    ok( $w->{'password'}{'focus'} == 1 && $w->{'password'}{'text'} eq '',
        "greeter : $label refocuses and clears the password field"
    );
}

my $w = attempt( 'state' => 'locked', 'grabbed' => FALSE, 'reply' => "NO\n" );
ok( $w->{'password'}{'focus'} == 0 && $w->{'password'}{'text'} eq '',
    'locked without the grab : text cleared, no focus taken'
);

$w = attempt( 'state' => 'session', 'reply' => "NO\n" );
ok( $w->{'password'}{'focus'} == 0, 'screen not active : no focus steal' );

say "$checks checks, $failed failed";
exit( $failed ? 1 : 0 );

#,,,,,,.,,.,,,.,.,..,,,,,,,,,,..,,,..,...,..,,..,,...,...,..,,.,.,,.,,...,,..,
#EPYEF6WXKDW2M2ZJIB7GQ2DGVKPVXKTES5FTZR7SMPBGNQ7MP3SG2DCBQFSKUREBEGC57LJP72OFA
#\\\|36RJKICQK53BV3O2BAIR5LGE7H5IVXIYHSCGDJ63G3XWMTBPEY5 \ / AMOS7 \ YOURUM ::
#\[7]IVDAHEEAYVAJ3YXRL5L5HW663WETSVISF6SPOJONYTT5OZ66ACCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
