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
my %gone;
$code{'base.stream.push'} = sub {
    my ( $handle, $payload ) = @_;
    ## a stream cube closed [ receiver gone ] is gated : push returns 0 ##
    return 0 if $gone{"$handle->{'sid'}:$handle->{'cmd_id'}"};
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
@pushed = ();
ok( push_render() == 2 && @pushed == 2 && !@routes,
    'push reaches both followers and asks cube nothing'
);

$gone{'5:20'} = TRUE;
@logs = ();
ok( push_render() == 1
        && exists $data{'invoke-web.followers'}{'N6I2WLY'}
        && !exists $data{'invoke-web.followers'}{'OTHERID'},
    'a follower whose stream was closed is dropped on the next push'
);
ok( ( grep {m{OTHERID gone : dropped \[ 1 remaining \]}} @logs ),
    'the drop logs the remaining follower count' );

follow( 'OTHERID :3', 5, 21 );
ok( push_render() == 2
        && $data{'invoke-web.followers'}{'OTHERID'}{'handle'}{'cmd_id'} == 21,
    'a new registration from the same session is pushed again'
);

$gone{'4:11'} = TRUE;
$gone{'5:21'} = TRUE;
push_render();
ok( !keys %{ $data{'invoke-web.followers'} },
    'all closed streams leave an empty registry'
);
$listed = $code{'invoke-web.cmd.follow-list'}->( { 'args' => '' } );
ok( $listed->{'data'} eq "no render followers\n",
    'follow-list handles an empty registry'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,..,,,.,...,.,,,..,,.,.,,.,,.,.,,.,,.,.,...,..,,...,...,,,.,,,.,,.,,,,,,.,.,
#3K7SGFHTFFUXIS4EQ35PHSSJD4C6ZXL7D3IKOPZZ2NBM7OT3EFTHDQC6DELRGJKGCBRSR4SU7YN6K
#\\\|YXQL2GVI64ZLP5K3GP7VEUZ5PTK4WTFTVLPKYVIB3AAGQNK2FML \ / AMOS7 \ YOURUM ::
#\[7]7WR27C4JSYYSYNXTOPPBVKHHRUGV52DCY6ZZZVTIFLGGYHYEREDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
