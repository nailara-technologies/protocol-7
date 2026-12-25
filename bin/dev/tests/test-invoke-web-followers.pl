#!/usr/bin/perl
## [:< ##
## standalone invoke-web follower liveness and listing tests ##

use v5.32;
use strict;
use warnings;
use English qw| -no_match_vars |;
use Cwd     qw| abs_path |;
use FindBin qw| $Bin |;
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data );
my ( @logs, @routes, @closed, @pushed );
my $ntime = 2455747200000;

$code{'base.ntime'} = sub { return ++$ntime };
$code{'base.logs'}
    = sub { push @logs, sprintf( $_[1], @_[ 2 .. $#_ ] ); return TRUE };
$code{'base.stream.open'} = sub {
    my $arg = shift;
    return { 'sid' => $arg->{'sid'}, 'cmd_id' => $arg->{'cmd_id'} };
};
$code{'base.stream.close'} = sub {
    my $handle = shift;
    push @closed, "$handle->{'sid'}:$handle->{'cmd_id'}";
    return TRUE;
};
$code{'base.stream.push'} = sub {
    my ( $handle, $payload ) = @_;
    push @pushed, "$handle->{'sid'}:$handle->{'cmd_id'}";
    return length ${$payload};
};
$code{'protocol-7.route-send'}   = sub { push @routes, $_[0]; return TRUE };
$code{'base.callback.cmd_reply'} = sub { return TRUE };

sub load_module {
    my $name = shift;
    my $path = "$root/src/$name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    $src = "my \$call = shift;\n" . $src if $name =~ m|\.cmd\.|;
    my $cref = eval "sub {\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
}

load_module($ARG) for qw|
    invoke-web.cmd.follow-renders
    invoke-web.cmd.follow-list
    invoke-web.follow.check
    invoke-web.handler.follow_check
    invoke-web.follow.push
    |;

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @_;
    if   ($condition) { $pass++; print "ok     - $label\n" }
    else              { $fail++; print "NOT OK - $label\n" }
}

sub follow {
    my ( $args, $sid, $cmd_id ) = @_;
    return $code{'invoke-web.cmd.follow-renders'}->(
        {   'args'       => $args,
            'session_id' => $sid,
            'command_id' => $cmd_id,
        }
    );
}

sub push_render {
    return $code{'invoke-web.follow.push'}->(
        {   'result' => 'done',
            'item'   => 42,
            'images' => [ { 'name' => 'one.png' } ],
        }
    );
}

$data{'invoke-web.root'} = '/srv/invoke';
follow( 'N6I2WLY :0', 4, 10 );
follow( 'N6I2WLY :1', 4, 11 );
ok( keys %{ $data{'invoke-web.followers'} } == 1
        && $data{'invoke-web.followers'}{'N6I2WLY'}{'display'} eq ':1'
        && $data{'invoke-web.followers'}{'N6I2WLY'}{'handle'}{'cmd_id'} == 11,
    'same session and display registration replaces without duplication'
);
ok( ( grep { $_ eq '4:10' } @closed ),
    'replacement closes the previous stream'
);

my $listed = $code{'invoke-web.cmd.follow-list'}->( { 'args' => '' } );
ok( $listed->{'mode'} eq 'size'
        && $listed->{'data'} =~ m{^session\s+display\s+since}
        && $listed->{'data'} =~ m{N6I2WLY\s+:1\s+\d+},
    'follow-list shows session, display and since'
);

follow( 'OTHERID :2', 5, 20 );
@routes = ();
ok( push_render() == 2
        && @routes == 1
        && $routes[0]{'command'} eq 'list'
        && $routes[0]{'call_args'}{'args'} eq 'sessions ^(?:4|5)$',
    'push asks cube about both target sessions'
);
my $check = $routes[0]{'reply'};
$code{'invoke-web.handler.follow_check'}->(
    {   'cmd'  => 'SIZE',
        'data' => "usid protocol type mode uname "
            . "since\n4 unix STRM up viewer 1\n",
        'params' => $check->{'params'},
    }
);
ok( exists $data{'invoke-web.followers'}{'N6I2WLY'}
        && !exists $data{'invoke-web.followers'}{'OTHERID'},
    'a target missing from the cube session list is removed'
);
ok( ( grep {m{OTHERID session gone : dropped \[ 1 remaining \]}} @logs ),
    'stale removal logs the remaining follower count' );

@logs   = ();
@routes = ();
follow( 'OTHERID :2', 5, 20 );
push_render();
$check = $routes[0]{'reply'};
follow( 'OTHERID :3', 5, 21 );
$code{'invoke-web.handler.follow_check'}->(
    {   'cmd'  => 'SIZE',
        'data' => "usid protocol type mode uname "
            . "since\n4 unix STRM up viewer 1\n",
        'params' => $check->{'params'},
    }
);
ok( $data{'invoke-web.followers'}{'OTHERID'}{'handle'}{'cmd_id'} == 21
        && !scalar( grep {m{OTHERID session gone}} @logs ),
    'a late liveness reply cannot remove a replacement registration'
);

@routes = ();
push_render();
$check = $routes[0]{'reply'};
$code{'invoke-web.handler.follow_check'}->(
    {   'cmd'       => 'FALSE',
        'call_args' => { 'args' => 'client not present' },
        'params'    => $check->{'params'},
    }
);
ok( !keys %{ $data{'invoke-web.followers'} },
    'a cube route error drops the checked unreachable followers' );
$listed = $code{'invoke-web.cmd.follow-list'}->( { 'args' => '' } );
ok( $listed->{'data'} eq "no render followers\n",
    'follow-list handles an empty registry'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,..,,,.,,,.,..,,..,,.,.,.,.,,..,,.,,..,,.,.,..,,...,...,.,,,,..,,.,,.,,,,,.,
#RYUK6GJA3353VB2737T2NEYPEB7I7ZONGRXKA7BXT4ZTGCEBJAGQJP6BPJVH75OEPSGJ5HQ3YSXSC
#\\\|6TJOCQTKSZ4WI5C7JICZ34TR73VP5EGHBS4TYLRHRVHKBIXP6GG \ / AMOS7 \ YOURUM ::
#\[7]5LB4ML6GQ5ITAPVKK2RLCR5D6VEAJDFDVZPOG6655Z3I6552S4DQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
