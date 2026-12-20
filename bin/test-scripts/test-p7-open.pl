#!/usr/bin/env perl
use v5.32;
use strict;
use warnings;
use utf8;
use English;
use Cwd        qw| abs_path |;
use File::Path qw| make_path |;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use IPC::Open3;
use IO::Select;
use Symbol qw| gensym |;
use Test::More;

my $root = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );
my $open = File::Spec->catfile( $root, 'bin', 'p7-open' );
my $tmp  = tempdir( CLEANUP => 1 );
my $mock = File::Spec->catdir( $tmp, 'bin' );
my $home = File::Spec->catdir( $tmp, 'home' );
make_path( $mock, $home );
my $log = File::Spec->catfile( $tmp, 'routes.log' );

sub put_bytes {
    my ( $path, $bytes ) = @ARG;
    CORE::open( my $fh, '>:raw', $path ) or die "$path : $OS_ERROR";
    print {$fh} $bytes;
    CORE::close $fh;
}

sub routes {
    return '' if not -f $log;
    CORE::open( my $fh, '<:raw', $log ) or die $OS_ERROR;
    my $text = join '', <$fh>;
    CORE::close $fh;
    return $text;
}

sub run_open {
    my (%args) = @ARG;
    unlink $log;
    local %ENV = %ENV;
    $ENV{'PATH'}           = "$mock:$ENV{'PATH'}";
    $ENV{'P7_OPEN_NOTIFY'} = '0';
    $ENV{'DISPLAY'}        = ':fixture';
    $ENV{'HOME'}           = $home;
    $ENV{'PRIMARY'}        = $args{'primary'}   // '';
    $ENV{'CLIPBOARD'}      = $args{'clipboard'} // '';
    $ENV{'P7_OPEN_CONFIG'} = $args{'config'} if defined $args{'config'};
    my ( $in, $out, $error );
    my $pid = open3( $in, $out, $error = gensym, $open,
        @{ $args{'args'} // [] } );
    CORE::close $in;
    my $selector = IO::Select->new( $out, $error );
    my ( $stdout, $stderr ) = ( '', '' );

    while ( my @ready = $selector->can_read ) {
        foreach my $fh (@ready) {
            my $read = sysread( $fh, my $bytes, 65536 );
            $selector->remove($fh) if not $read;
            if ($read) {
                $fh == $out ? ( $stdout .= $bytes ) : ( $stderr .= $bytes );
            }
        }
    }
    waitpid $pid, 0;
    return ( $CHILD_ERROR >> 8, $stdout, $stderr, routes() );
}

my $p7c = <<'MOCK';
#!/usr/bin/env perl
use strict;
use warnings;
local $/;
my $body = <STDIN> // '';
open my $fh, '>>:raw', $ENV{'ROUTE_LOG'} or die $!;
print {$fh} join(' ', @ARGV), "\n", $body;
close $fh;
print "viewer : fixture\n" if $ARGV[0] eq 'viewer.open+';
MOCK
put_bytes( File::Spec->catfile( $mock, 'p7c' ), $p7c );
chmod 0755, File::Spec->catfile( $mock, 'p7c' );
my $xsel = <<'MOCK';
#!/usr/bin/env perl
use strict;
use warnings;
print $ARGV[0] eq '-po' ? $ENV{'PRIMARY'} : $ENV{'CLIPBOARD'};
MOCK
put_bytes( File::Spec->catfile( $mock, 'xsel' ), $xsel );
chmod 0755, File::Spec->catfile( $mock, 'xsel' );
local $ENV{'ROUTE_LOG'} = $log;

my $png       = File::Spec->catfile( $tmp, 'one pixel.data' );
my $png_bytes = pack 'H*',
    '89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c489000000'
    . '0d49444154789c6360f8cfc00000030101009bdd85cd0000000049454e44ae4260'
    . '82';
put_bytes( $png, $png_bytes );
my $home_png = File::Spec->catfile( $home, 'home image.png' );
put_bytes( $home_png, $png_bytes );

my ( $status, $stdout, $stderr, $routes ) = run_open( args => [$png] );
is( $status, 0, 'image exits successfully' );
like( $stderr, qr/^image -> viewer$/m, 'image decision is visible' );
like( $routes, qr/viewer\.open\+/,     'image routes through p7-view' );
like( $routes, qr/\Q$png\E/, 'p7-view receives the absolute image path' );

( $status, $stdout, $stderr, $routes )
    = run_open( args => [ 'file://' . $png =~ s| |%20|gr ] );
like( $routes, qr/\Q$png\E/, 'file URL percent decoding preserves spaces' );

( $status, $stdout, $stderr, $routes )
    = run_open( args => ["  '$png'\n\"~\/home image.png\"\n"] );
like( $routes, qr/\Q$png\E/,
    'quotes and surrounding whitespace are removed' );
like( $routes, qr/\Q$home_png\E/, 'tilde expands and a newline adds a path' );

( $status, $stdout, $stderr, $routes )
    = run_open( primary => $png, clipboard => 'wrong' );
like( $routes, qr/\Q$png\E/, 'primary selection is the default input' );
( $status, $stdout, $stderr, $routes )
    = run_open( primary => '', clipboard => $png );
like( $routes, qr/\Q$png\E/, 'clipboard is the fallback input' );

( $status, $stdout, $stderr, $routes ) = run_open( args => [$tmp] );
like( $stderr, qr/directory -> viewer/, 'directory decision is visible' );
like( $routes, qr/viewer\.open\+/,      'directory opens in the viewer' );

my $text = File::Spec->catfile( $tmp, 'plain.txt' );
put_bytes( $text, 'plain local text' );
chmod 0755, $text;
( $status, $stdout, $stderr, $routes ) = run_open( args => [$text] );
like(
    $stderr,
    qr/^no viewer for text\/plain$/m,
    'unsupported content has one clear notice'
);
is( $routes, '', 'text is neither executed nor dispatched' );

my $missing = File::Spec->catfile( $tmp, 'missing' );
( $status, $stdout, $stderr, $routes ) = run_open( args => [$missing] );
like( $stderr, qr/^path missing : \Q$missing\E$/m, 'missing path is clear' );
is( $routes, '', 'missing path has no route' );
( $status, $stdout, $stderr, $routes )
    = run_open( args => ['file://remotehost/etc/passwd'] );
is( $routes, '', 'remote file URL is never followed' );

my $custom = File::Spec->catfile( $tmp, 'custom.handlers' );
put_bytes( $custom, "text/plain route text text.open\n" );
( $status, $stdout, $stderr, $routes )
    = run_open( args => [$text], config => $custom );
like(
    $stderr,
    qr/text\/plain -> text/,
    'configured type decision is visible'
);
like(
    $routes,
    qr/^text\.open \Q$text\E/m,
    'new MIME handler needs only a config entry'
);

my $ffmpeg;
foreach my $directory ( split m|:|, $ENV{'PATH'} ) {
    my $program = File::Spec->catfile( $directory, 'ffmpeg' );
    next if not -f $program or not -x $program;
    $ffmpeg = $program;
    last;
}
SKIP: {
    skip 'ffmpeg is unavailable', 2 if not defined $ffmpeg;
    my $ogg  = File::Spec->catfile( $tmp, 'tiny.ogg' );
    my $made = system(
        $ffmpeg, qw| -loglevel error -f lavfi
            -i anullsrc=r=8000:cl=mono -t 0.02 -c:a libvorbis -y |, $ogg
    );
    skip 'ffmpeg cannot create the ogg fixture', 2 if $made or not -s $ogg;
    ( $status, $stdout, $stderr, $routes ) = run_open( args => [$ogg] );
    like( $stderr, qr/audio -> mpv/, 'audio decision uses file content' );
    like(
        $routes,
        qr/^mpv\.append-play \Q$ogg\E/m,
        'audio routes to mpv append-play'
    );
}

( $status, $stdout, $stderr, $routes ) = run_open( args => [ $png, $text ] );
like(
    $stderr,
    qr/^usage : p7-open \[path\]/,
    'more than one argument is usage'
);
is( $routes, '', 'usage error dispatches nothing' );

done_testing();

#,,.,,,..,...,...,.,.,,,.,.,.,,..,...,,..,,.,,..,,...,...,,.,,,,,,,..,.,,,.,,,
#2CSIIOLI3HXQRUK6HIH2BQIGDYZ73T4D2WB2O5OVKCPYGV7QUYQY3I46V3GLBJHW627HFMOJLFZPS
#\\\|25APPDGXS4BHQMXIVGCKMKRENDKMRSAGCGBFK2YW5CJR673XRKT \ / AMOS7 \ YOURUM ::
#\[7]6WWSH4GURHTHP3QVIFAQFNZSNT4PTGR4NHL6ZY2XVYZQVWOUFMBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
