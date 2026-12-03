#!/usr/bin/perl
## [:< ##
## standalone X-11 background set tests [ no display or live commands ] ##

use v5.32;
use strict;
use warnings;
use English    qw| -no_match_vars |;
use File::Path qw| make_path |;
use File::Temp qw| tempdir |;
use Cwd        qw| abs_path |;
use FindBin    qw| $Bin |;
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
BEGIN { unshift @INC, "$FindBin::Bin/../../../data/lib-path/pm" }
use AMOS7::N7FS::Sum qw| bmw_b32 bmw384_bytes |;

my ( %code, %data, $call );
my $tmp = tempdir( CLEANUP => 1 );
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @_;
    if   ($condition) { $pass++; print "ok     - $label\n" }
    else              { $fail++; print "NOT OK - $label\n" }
}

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
}

sub write_file {
    my ( $path, $body ) = @_;
    open( my $fh, '>:raw', $path ) or die "write $path : $OS_ERROR";
    print {$fh} $body;
    close $fh or die "close $path : $OS_ERROR";
}

sub read_file {
    my $path = shift;
    open( my $fh, '<:raw', $path ) or return undef;
    my $body = do { local $RS = undef; <$fh> };
    close $fh;
    return $body;
}

sub mimetype { return 'image/png' }

load_module($ARG) for qw|
    base.format.inline-nested.encode
    base.format.inline-nested.decode
    X-11.background-sets.state
    X-11.background-set.image-list
    X-11.background-sets.image-list
    X-11.cmd.background-set-add
    X-11.cmd.background-set-enable
    X-11.cmd.background-context
    X-11.cmd.background-sets
    X-11.background-image-list
    X-11.cmd.list-backgrounds
    X-11.background.rescue-cache
    |;
$code{'format.inline-nested.encode'}
    = $code{'base.format.inline-nested.encode'};
$code{'format.inline-nested.decode'}
    = $code{'base.format.inline-nested.decode'};

$data{'system.path.zenka-dirs'} = { 'var_P7' => $tmp };
$data{'system.root_path'}       = $root;
$data{'X-11.bg_gfx_directory'}  = "$tmp/default";
make_path( $data{'X-11.bg_gfx_directory'},
    "$tmp/work", "$tmp/opencv/records" );
write_file( "$tmp/default/a.png", 'image a' );
write_file( "$tmp/tagged.png",    'image b' );
write_file( "$tmp/work/c.png",    'image c' );
my $sum_a = bmw_b32( bmw384_bytes('image a') );
my $sum_b = bmw_b32( bmw384_bytes('image b') );
my $sum_c = bmw_b32( bmw384_bytes('image c') );

for my $item ( [ $sum_a, "$tmp/default/a.png" ],
    [ $sum_b, "$tmp/tagged.png" ] ) {
    my ( $sum, $path ) = @{$item};
    my $record = $code{'format.inline-nested.encode'}
        ->( [ [ 'original-path', $path ], [ 'image-checksum', $sum ] ] );
    write_file( "$tmp/opencv/records/$sum.metrics.p7", $record );
}

my %amos = (
    'a.png'      => 'AAAAAAA',
    'tagged.png' => 'BBBBBBB',
    'c.png'      => 'CCCCCCC'
);
$code{'file.path.chksum.AMOS'} = sub {
    my $path = shift // '';
    ( my $name = $path ) =~ s|^.*/||;
    $name = 'tagged.png' if $name eq $sum_b;
    return $amos{$name};
};
$code{'file.path.chksum.BMW-L13'} = sub {
    return bmw_b32( bmw384_bytes( read_file(shift) // '' ) );
};
$code{'file.all_files'} = sub {
    my $dir = shift;
    opendir( my $fh, $dir ) or return [];
    my @paths = sort map {"$dir/$ARG"} grep {m|\.png$|} readdir $fh;
    closedir $fh;
    return \@paths;
};
$code{'file.read'}  = \&read_file;
$code{'file.write'} = sub {
    my ( $path, $body ) = @_;
    write_file( $path, $body );
    return length $body;
};
$code{'file.make_path'} = sub { make_path( shift() ); return TRUE };
$code{'base.sort'}      = sub { return sort keys %{ shift() } };
$code{'base.s_warn'}    = sub { return TRUE };
$code{'X-11.bg-image.clean-up-cache'}  = sub { return TRUE };
$code{'X-11.bg-image.cached-path.add'} = sub {
    $data{'X-11.cache.bg-images.amos-path-csum'}{ $_[0] } = $_[1];
    return TRUE;
};
$code{'X-11.background.chksum-cache.write_to_disk'} = sub { return TRUE };
$code{'tags.resolve'}                               = sub {
    return { 'mode' => 'true', 'data' => 'TAGBG' };
};
$code{'tags.for-image'} = sub {
    my $sum = shift;
    return {
        'mode' => 'true',
        'data' => $sum eq $sum_b
        ? [ { 'id' => 'TAGBG', 'name' => 'background' } ]
        : []
    };
};
my $state_text;
$code{'file.zenka_dir.load'} = sub {
    return defined $state_text ? \$state_text : undef;
};
$code{'file.zenka_dir.write'} = sub {
    $state_text = ${ $_[1] };
    return length $state_text;
};
my $now = 100;
$code{'base.ntime'} = sub { return $now++ };

$data{'X-11.cache.bg-images.amos-path-csum'} = {};
my $legacy = $code{'X-11.background-image-list'}->();
ok( join( ',', sort keys %{$legacy} ) eq 'AAAAAAA',
    'unconfigured selector keeps the legacy default directory'
);

$call = { 'args' => 'art tag=background' };
my $reply = $code{'X-11.cmd.background-set-add'}->();
ok( $reply->{'mode'} eq 'true', 'tag set is added' );
$call  = { 'args' => "saved list=$sum_a" };
$reply = $code{'X-11.cmd.background-set-add'}->();
ok( $reply->{'mode'} eq 'true', 'saved checksum-list set is added' );
my $union = $code{'X-11.background-sets.image-list'}->();
ok( join( ',', sort keys %{$union} ) eq 'AAAAAAA,BBBBBBB',
    'enabled sets form a checksum-deduplicated union'
);
my $tagged = $code{'X-11.background-image-list'}->(':tagged:');
ok( join( ',', sort keys %{$tagged} ) eq 'BBBBBBB',
    ':tagged: resolves only the background tag set'
);

$call  = { 'args' => "work dir=$tmp/work context=work weight=2" };
$reply = $code{'X-11.cmd.background-set-add'}->();
ok( $reply->{'mode'} eq 'true', 'directory set accepts context and weight' );
$union = $code{'X-11.background-sets.image-list'}->();
ok( keys %{$union} == 2, 'an inactive context does not contribute its set' );
$call = { 'args' => 'work' };
$code{'X-11.cmd.background-context'}->();
$union = $code{'X-11.background-sets.image-list'}->();
ok( keys %{$union} == 3, 'activating a context adds its directory set' );
$call = { 'args' => 'art off' };
$code{'X-11.cmd.background-set-enable'}->();
$union = $code{'X-11.background-sets.image-list'}->();
ok( join( ',', sort keys %{$union} ) eq 'AAAAAAA,CCCCCCC',
    'a set is disabled only in its named context'
);
$call = { 'args' => 'work off' };
$code{'X-11.cmd.background-context'}->();
$union = $code{'X-11.background-sets.image-list'}->();
ok( join( ',', sort keys %{$union} ) eq 'AAAAAAA',
    'deactivating the last extra context restores the default union' );

my $saved_state = $state_text;
$data{'X-11.background.sets'}            = {};
$data{'X-11.background.contexts'}        = { 'default' => TRUE };
$data{'X-11.background.sets.loaded'}     = FALSE;
$data{'X-11.background.sets.configured'} = FALSE;
$code{'X-11.background-sets.state'}->('load');
ok( $data{'X-11.background.sets'}{'art'}{'type'} eq 'tag'
        && $data{'X-11.background.sets'}{'work'}{'weight'} == 2
        && !$data{'X-11.background.contexts'}{'work'},
    'native inline-nested state round-trips sets, weights and contexts'
);
ok( $saved_state !~ m{(?:yaml|json)}i && $saved_state =~ m|set.art.type|,
    'persisted state uses native keys, not json or yaml' );

$call  = { 'args' => ':tagged:' };
$reply = $code{'X-11.cmd.list-backgrounds'}->();
ok( $reply->{'mode'} eq 'size'
        && $reply->{'data'} =~ m|BBBBBBB.*tagged.png|
        && $reply->{'data'} !~ m|a.png|,
    'list-backgrounds :tagged: works without the default directory check'
);
$call  = { 'args' => 'state' };
$reply = $code{'X-11.cmd.background-sets'}->();
ok( $reply->{'data'} =~ m|contexts :|
        && $reply->{'data'} =~ m|art : tag=background|,
    'background-sets reports context and set state'
);

$data{'X-11.background.cache.max-files'} = 2;
my $cache_a = $code{'X-11.background.rescue-cache'}->("$tmp/default/a.png");
my $cache_b = $code{'X-11.background.rescue-cache'}->("$tmp/tagged.png");
my $cache_c = $code{'X-11.background.rescue-cache'}->("$tmp/work/c.png");
ok( defined $cache_a
        && defined $cache_b
        && defined $cache_c
        && !-e $cache_a
        && -e $cache_b
        && -e $cache_c,
    'the bounded rescue cache evicts the oldest reusable image'
);
unlink "$tmp/tagged.png" or die $OS_ERROR;
$cache_a = $code{'X-11.background.rescue-cache'}->("$tmp/default/a.png");
ok( -e $cache_b && !-e $cache_c && -e $cache_a,
    'eviction retains an orphaned cache copy instead of its last copy' );
$tagged = $code{'X-11.background-image-list'}->(':tagged:');
ok( ( values %{$tagged} )[0] eq $cache_b,
    'a missing tagged original resolves to its rescue-cache copy' );
write_file( "$tmp/tagged.png", 'replacement content' );
$cache_c = $code{'X-11.background.rescue-cache'}->("$tmp/work/c.png");
ok( -e $cache_b && -e $cache_c && !-e $cache_a,
    'a replaced original does not make its old cache copy evictable' );
$tagged = $code{'X-11.background-image-list'}->(':tagged:');
ok( ( values %{$tagged} )[0] eq $cache_b,
    'a changed original is never selected under the old image checksum' );

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,..,,,.,,,,,,,.,,,,,.,.,.,,,..,,,..,.,,,..,,..,,...,...,...,..,,,..,,,,,,,.,
#TUTJPKL6YIA3WQNTNEYBCXK6K3QLX4YXB2G6D6CRYR53MGXS25443OA6UDNG62QC2ETMFPOCBUJQC
#\\\|HQJUKCJVDS2HYVFGPSSA3C7UOZNAGJIHKWGCJASHXCKO27X7JPQ \ / AMOS7 \ YOURUM ::
#\[7]7OD2C4KKEVHY6GYE5T3XLH6S3O7N2HDBRQM3HFQCQQ7RPH6K4IAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
