#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## layout zenka : real modules with stand-ins for every X-11 reply no zenka ##
## or program is started, stopped, or restarted                             ##

use Cwd                   qw| abs_path |;
use File::Path            qw| make_path |;
use File::Spec::Functions qw| catdir catfile |;
use File::Temp            qw| tempdir |;
use FindBin               qw| $RealBin |;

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
    open my $fh, '<:encoding(UTF-8)', $path or die "cannot read $path";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $source = <$fh>;
    close $fh;
    my @segments = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $source, -1;

    for ( my $index = 0; $index < @segments; $index += 2 ) {
        $segments[$index] = translate_code( $segments[$index] );
    }
    my $body = join '', @segments;
    my $set  = $name =~ m|\.cmd\.| ? 'local $call = shift; ' : '';
    $code{$name} = eval "no strict 'refs'; sub { $set$body\n }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
}

load_module($ARG) for qw|
    layout.name_check layout.identity layout.path layout.format_entry
    layout.file.load layout.file.save layout.monitor_for_window
    layout.request-monitors layout.handler.monitors_reply
    layout.request-windows layout.handler.windows_reply
    layout.snapshot layout.move-window layout.handler.move_reply
    layout.cmd.save layout.cmd.list layout.cmd.show layout.cmd.apply
    layout.cmd.delete
    |;

##[ stand-ins ]##

my ( @sent, %reply, $monitors, $windows, $x11_sid, $write_ok );

$code{$ARG} = sub {TRUE}
    for qw| base.log base.logs |;
$code{'base.zenki.resolve_primary_sid'} = sub { $_[1]->($x11_sid) };
$code{'base.callback.cmd_reply'}        = sub { $reply{ $_[0] } = $_[1] };

sub inventory {
    my @lines;
    foreach my $window (@$windows) {
        my @fields = @{$window}{qw| instance class title |};
        foreach my $value (@fields) {
            $value = length $value ? unpack( 'H*', $value ) : '-';
        }
        push @lines, join ' ', @{$window}{qw| id width height x y |}, @fields;
    }
    return join "\n", @lines;
}

$code{'protocol-7.route-send'} = sub {
    my $msg = shift;
    if ( $msg->{'command'} =~ m|\.get_monitors$| ) {
        $code{ $msg->{'reply'}{'handler'} }->(
            {   'cmd'    => defined $monitors ? 'SIZE' : 'FALSE',
                'data'   => $monitors,
                'params' => $msg->{'reply'}{'params'}
            }
        );
    } elsif ( $msg->{'command'} =~ m|\.get-layout-windows$| ) {
        $code{ $msg->{'reply'}{'handler'} }->(
            {   'cmd'    => 'SIZE',
                'data'   => inventory(),
                'params' => $msg->{'reply'}{'params'}
            }
        );
    } else {
        push @sent, $msg;
    }
    return TRUE;
};

$code{'file.zenka_dir.write'} = sub {
    my ( $name, $sref ) = @ARG;
    return undef if not $write_ok;
    my $path = catfile( $dir, 'var', 'layout', $name );
    make_path( catdir( $dir, 'var', 'layout', 'layouts' ) );
    open my $fh, '>', $path or die $OS_ERROR;
    print {$fh} $sref->$*;
    close $fh;
    return length $sref->$*;
};
$code{'file.zenka_dir.load'} = sub {
    my $name = shift;
    my $path = catfile( $dir, 'var', 'layout', $name );
    open my $fh, '<', $path or return undef;
    local $INPUT_RECORD_SEPARATOR = undef;
    my $content = <$fh>;
    close $fh;
    return \$content;
};
$code{'file.zenka_dir.unlink_file'} = sub {
    my $name = shift;
    my $path = catfile( $dir, 'var', 'layout', $name );
    return unlink $path ? $path : undef;
};

sub window {
    my ( $id, $instance, $class, $title, $width, $height, $x, $y ) = @ARG;
    return {
        'id'       => $id,
        'instance' => $instance,
        'class'    => $class,
        'title'    => $title,
        'width'    => $width,
        'height'   => $height,
        'x'        => $x,
        'y'        => $y
    };
}

sub reset_desktop {
    ( @sent,    %reply )    = ();
    ( $x11_sid, $write_ok ) = ( 42, TRUE );
    %data = (
        'system' => {
            'conf_path' => catdir( $dir, 'cfg' ),
            'zenka'     => { 'name' => 'layout' },
            'path'      =>
                { 'zenka-dirs' => { 'var_P7' => catdir( $dir, 'var' ) } }
        }
    );
    make_path( catdir( $dir, 'cfg', 'zenki', $ARG ) )
        for qw| mpv ticker web-browser |;
}

sub commands {
    return join ' , ', map {"$ARG->{command} $ARG->{call_args}{args}"} @sent;
}

sub answer {
    my ( $cmd, $args ) = @ARG;
    my $msg = shift @sent // die 'no command waiting for a reply';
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
    my $r
        = $code{"layout.cmd.$name"}->( { 'args' => $args, 'reply_id' => 1 } );
    return $r->{'mode'} eq 'deferred' ? $reply{1} // $r : $r;
}

##[ save and inspect ]##

reset_desktop();
$monitors = "0 0 1000 800\n1000 0 1200 900";
$windows  = [
    window( 101, 'mpv[l]',      'mpv',     'player', 400, 300, 1100, 100 ),
    window( 102, 'ticker[old]', 'ticker',  'news',   200, 200, 1300, 50 ),
    window( 103, 'web-browser', 'browser', 'web',    300, 200, 20,   30 ),
    window(
        104, 'firefox', 'Firefox', 'Project : Protocol-7',
        500, 350,       1050,      400
    )
];

my $r = command( 'save', 'work' );
ok( $r->{'mode'} eq 'true', 'save records the open windows' );
ok( -f catfile( $dir, 'var', 'layout', 'layouts', 'work' ),
    'save writes the native file in the zenka var directory'
);

my $expected = join "\n",
    'window:Firefox:Project : Protocol-7 = 1200x900+1000+0 50 400 500 350',
    'zenka:mpv[l] = 1200x900+1000+0 100 100 400 300',
    'zenka:ticker[old] = 1200x900+1000+0 300 50 200 200',
    'zenka:web-browser = 1000x800+0+0 20 30 300 200';
$r = command( 'show', 'work' );
ok( $r->{'data'} eq $expected,
    'show returns identities and relative geometry' );
ok( command( 'list', '' )->{'data'} eq 'work',
    'list returns the saved name' );

##[ apply only to windows that still exist ]##

$monitors = '1000 0 1200 900';
$windows  = [
    window( 201, 'mpv[l]',  'mpv',     'moved elsewhere',      40, 40, 0, 0 ),
    window( 202, 'firefox', 'Firefox', 'Project : Protocol-7', 50, 50, 0, 0 ),
    window( 203, 'web-browser', 'browser', 'web',              30, 30, 0, 0 ),
    window( 999, 'other',       'Other',   'not in layout',    10, 10, 0, 0 )
];

$r = command( 'apply', 'work' );
ok( $r->{'mode'} eq 'deferred', 'apply waits for the move replies' );
ok( commands() eq '42.set_geometry 202 500x350+1050+400 '
        . ', 42.set_geometry 201 400x300+1100+100',
    'apply moves only the two matching windows on a present monitor'
);
answer('TRUE');
ok( !exists $reply{1}, 'apply does not reply before the last move' );
answer('TRUE');

my @lines = split m|\n|, $reply{1}{'data'};
ok( @lines == 4, 'apply returns one line per saved entry' );
ok( $lines[0] eq 'moved window:Firefox:Project : Protocol-7 '
        . ': 1200x900+1000+0 500x350+1050+400',
    'a non-zenka window is matched by class and title head'
);
ok( $lines[1] eq 'moved zenka:mpv[l] : 1200x900+1000+0 400x300+1100+100',
    'the existing zenka window is moved' );
ok( $lines[2] eq 'missing zenka:ticker[old]',
    'a window absent now is missing and is not started'
);
ok( $lines[3] eq 'skipped zenka:web-browser : monitor 1000x800+0+0 is gone',
    'a gone monitor is skipped even though its window exists'
);
ok( scalar( commands() !~ m|\b999\b| ),
    'a window outside the layout is left alone'
);

##[ names and deletion ]##

foreach my $bad ( '', 'Bad', 'bad_name', 'bad/name', 'a' x 41, "bad\n" ) {
    foreach my $name (qw| save show apply delete |) {
        $r = command( $name, $bad );
        $fail++, say "FAIL - $name rejects invalid name"
            if $r->{'mode'} ne 'false';
        $pass++, say "ok   - $name rejects invalid name"
            if $r->{'mode'} eq 'false';
    }
}
ok( !@sent, 'bad names cause no X-11 geometry request' );
ok( command( 'delete', 'work' )->{'mode'} eq 'true',
    'delete removes the file' );
ok( command( 'list', '' )->{'data'} eq 'no saved layouts',
    'the deleted layout is no longer listed' );
ok( command( 'show', 'work' )->{'mode'} eq 'false',
    'show reports a missing layout' );

say sprintf '%d passed, %d failed', $pass, $fail;
exit( $fail ? 1 : 0 );

#,,.,,..,,,.,,..,,,,.,,,,,.,.,,.,,,,.,,.,,,..,..,,...,...,,..,,.,,,.,,.,,,..,,
#JQXEI3TU6KJLMVO3WDMNUKZRISSSTO6WWDVOVPM23IXSRVBGTETBCYEGOWGKJFNZ4RLMR7IRIKQD4
#\\\|FGBMDNPDYITHVIW2EW7J6PSEUCYGU4TQOW3R2O4ILYVKFDR4NRP \ / AMOS7 \ YOURUM ::
#\[7]RVKU674MJG47QKIYGUNKU2PBGT3NGDH4IRLX3VDFHMI42E3HCKAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
