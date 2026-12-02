#!/usr/bin/perl
## [:< ##
## standalone viewer ring plugin tests [ fake cairo, no display ] ##

use v5.32;
use strict;
use warnings;
use English qw| -no_match_vars |;
use open    qw| :encoding(UTF-8) |;
use Cwd     qw| abs_path |;
use FindBin qw| $Bin |;
use constant { TRUE => 5, FALSE => 0 };    ## as bin/Protocol-7 ##

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my ( %code, %data );

sub load_module {
    my $name = shift;
    my $path = "$root/src/$name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    my $cref = eval "sub {\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
    return $cref;
}

load_module($ARG) for qw|
    plugin.viewer.ring.geometry
    plugin.viewer.ring.attach
    plugin.viewer.ring.render
    |;

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @_;
    if ($condition) {
        $pass++;
        print "ok     - $label\n";
    } else {
        $fail++;
        print "NOT OK - $label\n";
    }
}

my $layout = [
    {   'id'      => 'character-a',
        'x'       => 0.5,
        'y'       => 0.5,
        'members' => [
            { 'key' => 'image-a.0', 'x' => 0.55, 'y' => 0.5 },
            { 'key' => 'image-a.1', 'x' => 0.5,  'y' => 0.55 },
        ],
    },
    {   'id'      => 'character-b',
        'x'       => 0.2,
        'y'       => 0.5,
        'members' => [ { 'key' => 'image-b.0', 'x' => 0.2, 'y' => 0.55 } ],
    },
];
my $area = { 'x' => 100, 'y' => 200, 'width' => 200, 'height' => 100 };
my $geometry
    = $code{'plugin.viewer.ring.geometry'}->( $layout, $area, 'image-a.0' );
ok( $geometry->[0]{'x'} == 200
        && $geometry->[0]{'y'} == 250
        && $geometry->[0]{'members'}[0]{'x'} == 210
        && $geometry->[0]{'members'}[0]{'y'} == 250,
    'geometry maps layout numbers directly into the image area'
);
ok( $geometry->[0]{'current'} == 1
        && $geometry->[0]{'members'}[0]{'current'} == 1
        && $geometry->[0]{'members'}[1]{'current'} == 0
        && $geometry->[1]{'current'} == 0,
    'geometry highlights only the current member and its character'
);
my $item_geometry = $code{'plugin.viewer.ring.geometry'}
    ->( $layout, $area, { 'member-key' => 'image-b.0' } );
ok( $item_geometry->[1]{'members'}[0]{'current'} == 1
        && $item_geometry->[0]{'current'} == 0,
    'geometry accepts the current viewer item as highlight identity'
);
my $invalid = $code{'plugin.viewer.ring.geometry'}->(
    [   { 'id' => 'bad', 'x' => 'not-numeric', 'y' => 0.5, 'members' => [] },
        $layout->[0],
    ],
    $area, ''
);
ok( @{$invalid} == 1
        && @{ $code{'plugin.viewer.ring.geometry'}->( $layout, {}, '' ) }
        == 0,
    'geometry rejects malformed coordinates and unusable areas'
);

{

    package Viewer::Test::Ring::Cairo;
    sub new    { return bless { 'calls' => [], 'restore' => 0 }, shift }
    sub record { push @{ $_[0]->{'calls'} }, $_[1]; return 1 }
    sub save           { $_[0]->record('save') }
    sub restore        { $_[0]->{'restore'}++; $_[0]->record('restore') }
    sub set_line_width { $_[0]->record("width:$_[1]") }
    sub set_font_size  { $_[0]->record("font:$_[1]") }

    sub set_source_rgba {
        $_[0]->record( 'colour:' . join( ',', @_[ 1 .. 4 ] ) );
    }
    sub move_to    { $_[0]->record("move:$_[1],$_[2]") }
    sub line_to    { $_[0]->record("line:$_[1],$_[2]") }
    sub close_path { $_[0]->record('close') }
    sub stroke     { $_[0]->record('stroke') }
    sub show_text  { $_[0]->record("text:$_[1]") }

    sub arc {
        die "cairo arc failed\n" if $_[0]->{'fail'};
        $_[0]->record("arc:$_[1],$_[2]");
    }
}

my @loads;
$code{'base.load_plugins'}          = sub { push @loads, @_; return 0 };
$code{'base.logs'}                  = sub { return TRUE };
$data{'viewer.sessions'}{'PLAIN77'} = { 'plugins' => ['metrics'] };
my $plain = $code{'plugin.viewer.ring.attach'}->('PLAIN77');
ok( $plain->{'mode'} eq 'true' && @loads == 0,
    'a session without the ring plugin does not load it'
);

$data{'viewer.sessions'}{'RING777'} = {
    'plugins'       => ['ring'],
    'current-index' => 0,
    'items' => [ { 'key' => 'image-a.0', 'ring-layout' => $layout }, ],
};
my $attached       = $code{'plugin.viewer.ring.attach'}->('RING777');
my $attached_again = $code{'plugin.viewer.ring.attach'}->('RING777');
ok( $attached->{'mode'} eq 'true'
        && $attached_again->{'data'} eq 'ring ready'
        && join( ',', @loads ) eq 'plugin.viewer.ring'
        && $data{'viewer.plugin.ring.ready'},
    'a named ring session loads its plugin once'
);

my $context  = Viewer::Test::Ring::Cairo::->new;
my $rendered = $code{'plugin.viewer.ring.render'}
    ->( $data{'viewer.sessions'}{'RING777'}, $context, $area );
my $calls = join "\n", @{ $context->{'calls'} };
ok( $rendered
        && $calls =~ m|arc:200,250|
        && $calls =~ m|arc:210,250|
        && $calls =~ m|colour:0\.2,0\.9,1,0\.98|
        && $calls =~ m|text:character-a|
        && $calls =~ m|text:character-b|
        && $context->{'restore'} == 1,
    'renderer draws characters, members and the current highlight'
);

my $plain_context = Viewer::Test::Ring::Cairo::->new;
$code{'plugin.viewer.ring.render'}
    ->( $data{'viewer.sessions'}{'PLAIN77'}, $plain_context, $area );
ok( @{ $plain_context->{'calls'} } == 0,
    'renderer leaves sessions which did not request it untouched' );

delete $data{'viewer.plugin.ring.ready'};
$data{'viewer.sessions'}{'FAIL777'} = { 'plugins' => ['plugin.viewer.ring'] };
$code{'base.load_plugins'} = sub { die "plugin source failed\n" };
my $failed = $code{'plugin.viewer.ring.attach'}->('FAIL777');
ok( $failed->{'mode'} eq 'true'
        && exists $data{'viewer.sessions'}{'FAIL777'}
        && $data{'viewer.plugin.ring.disabled'} =~ m|plugin source failed|
        && !exists $data{'viewer.plugin.ring.ready'},
    'load failure disables only the ring plugin and keeps its session'
);

my $disabled_context = Viewer::Test::Ring::Cairo::->new;
$code{'plugin.viewer.ring.render'}
    ->( $data{'viewer.sessions'}{'RING777'}, $disabled_context, $area );
ok( @{ $disabled_context->{'calls'} } == 0,
    'a disabled plugin performs no later rendering'
);

delete $data{'viewer.plugin.ring.disabled'};
my $broken_context = Viewer::Test::Ring::Cairo::->new;
$broken_context->{'fail'} = 1;
my $survived = $code{'plugin.viewer.ring.render'}
    ->( $data{'viewer.sessions'}{'RING777'}, $broken_context, $area );
ok( $survived
        && exists $data{'viewer.sessions'}{'RING777'}
        && $data{'viewer.plugin.ring.disabled'} =~ m|cairo arc failed|
        && $broken_context->{'restore'} == 1,
    'render failure is contained and restores the cairo context'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,,,,.,.,.,,,,,.,,..,...,.,.,,,.,,,.,.,,,,,,,..,,...,..,,..,,...,...,.,,,,..,
#YZ64FQIE7CIKIV6JL574EZXLRMQ6DYMGH2EUYECN72K6H4HXA6FFLW67FDA663567BGSVNWRVQU4U
#\\\|V4TTNICIKXSM772FQBVQIX25S3YMQNVWB3OG4RYCY2BHHVFXC76 \ / AMOS7 \ YOURUM ::
#\[7]IOEPCGVJBW2LU3ZD7RQBYCZC7QNKKX2QXCUU5JT7AZ7ED3NMYQAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
