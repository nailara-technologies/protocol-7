#!/usr/bin/perl
## [:< ##
## standalone viewer fork safety tests [ brief 77 ] : the parent reads     ##
## image sizes from file headers and starts no gdk pixbuf loader thread, a ##
## child forked after that loads its first pixbuf, and an extra display    ##
## child alone marks the parent's cube session authenticated  usage :      ##
## viewer-fork-safety-test.pl [ -display :N ]                              ##
## [ x display : the child pixbuf part also inits gtk there ]              ##

use v5.32;
use strict;
use warnings;
use English    qw| -no_match_vars |;
use Cwd        qw| abs_path |;
use FindBin    qw| $Bin |;
use File::Temp qw| tempdir |;
use POSIX      qw| _exit |;
use Socket;
## as bin/Protocol-7 ##
use constant { TRUE => 5, FALSE => 0, UNKNOWN => 2 };

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
my $display;
$display = $ARGV[1] if ( $ARGV[0] // '' ) =~ m|^-?-display\z|;

my ( %code, %data, @logs );
$code{'base.logs'}
    = sub { push @logs, sprintf( $_[1], @_[ 2 .. $#_ ] ); TRUE };
$code{'base.perlmod.autoload'} = sub { eval "require $_[0]" or die $@ };
$code{'base.perlmod.load'}     = sub {TRUE};

sub load_module {
    my ($name) = @_;
    my $path = "$root/src/$name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    my $cref = eval "sub {\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    return $code{$name} = $cref;
}
load_module($ARG) for qw| viewer.open.image-info viewer.child.fork |;

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @_;
    if   ($condition) { $pass++; print "ok     - $label\n" }
    else              { $fail++; print "NOT OK - $label\n" }
}

sub threads { my @t = glob "/proc/$$/task/*"; return scalar @t }

sub spew {
    my ( $path, $bytes ) = @_;
    open( my $fh, '>:raw', $path ) or die "cannot write $path : $OS_ERROR";
    print {$fh} $bytes;
    close $fh;
    return $path;
}

my $dir = tempdir( CLEANUP => 1 );

## header probe : sizes from hand made headers ##
my %headers = (
    'a.gif'  => 'GIF89a' . pack( 'vv', 321, 123 ) . "\0" x 24,
    'b.webp' => 'RIFF'
        . pack( 'V', 99 )
        . 'WEBPVP8 '
        . pack( 'V', 10 )
        . "\0\0\0\x9d\x01\x2a"
        . pack( 'vv', 640, 480 )
        . "\0" x 4,
    'c.webp' => 'RIFF'
        . pack( 'V', 99 )
        . 'WEBPVP8L'
        . pack( 'V', 10 ) . "\x2f"
        . pack( 'V', ( 300 - 1 ) | ( ( 200 - 1 ) << 14 ) )
        . "\0" x 8,
    'd.webp' => 'RIFF'
        . pack( 'V', 99 )
        . 'WEBPVP8X'
        . pack( 'V', 10 )
        . "\0" x 4
        . substr( pack( 'V', 1919 ), 0, 3 )
        . substr( pack( 'V', 1079 ), 0, 3 )
        . "\0" x 4,
    'e.bmp' => 'BM'
        . "\0" x 12
        . pack( 'V',    40 )
        . pack( 'l<l<', 77, -55 )
        . "\0" x 8,
    'f.jpg' => "\xff\xd8\xff\xe1"
        . pack( 'n', 18 ) . 'Exif'
        . "\0" x 12
        . "\xff\xc2"
        . pack( 'n',  11 ) . "\x08"
        . pack( 'nn', 600, 800 ) . "\x03"
        . "\0" x 6,
);
my %expected = (
    'a.gif'  => '321 123',
    'b.webp' => '640 480',
    'c.webp' => '300 200',
    'd.webp' => '1920 1080',
    'e.bmp'  => '77 55',
    'f.jpg'  => '800 600',
);
foreach my $name ( sort keys %headers ) {
    my $info = $code{'viewer.open.image-info'}
        ->( spew( "$dir/$name", $headers{$name} ) );
    ok( ref $info eq 'HASH'
            && join( ' ', @{ $info->{'image-size'} // [] } ) eq
            $expected{$name},
        "header size $name"
    );
}
ok( !defined $code{'viewer.open.image-info'}
        ->( spew( "$dir/g.txt", "plain text, no image\n" ) ),
    'no image : undef'
);
ok( !defined $code{'viewer.open.image-info'}->("$dir/missing.png"),
    'missing file : undef' );
ok( !defined $code{'viewer.open.image-info'}
        ->( spew( "$dir/empty.png", '' ) ),
    'empty .png : undef'
);
ok( !defined $code{'viewer.open.image-info'}
        ->( spew( "$dir/text.png", "no png at all, only text here\n" ) ),
    'text named .png : undef'
);
ok( !defined $code{'viewer.open.image-info'}
        ->( spew( "$dir/cut.jpg", substr( $headers{'f.jpg'}, 0, 24 ) ) ),
    'jpeg cut before its frame header : undef'
);

## a real png built here                                                   ##
## [ a pixbuf save would start the loader threads in this parent itself ], ##
## gtk loaded, then the probe : no new thread                              ##
require Compress::Zlib;
my $rows  = ( "\0" . "\x40" x 111 ) x 29;    ## filter byte + 37 rgb pixels ##
my $chunk = sub {
    my ( $type, $body ) = @_;
    return
          pack( 'N', length $body )
        . $type
        . $body
        . pack( 'N', Compress::Zlib::crc32( $type . $body ) );
};
my $png = spew( "$dir/real.png",
          "\x89PNG\r\n\x1a\n"
        . $chunk->( 'IHDR', pack( 'NNCCCCC', 37, 29, 8, 2, 0, 0, 0 ) )
        . $chunk->( 'IDAT', Compress::Zlib::compress($rows) )
        . $chunk->( 'IEND', '' ) );
require Gtk3;
Gtk3->import;
my @formats = Gtk3::Gdk::Pixbuf::get_formats();
my $before  = threads();
my $info    = $code{'viewer.open.image-info'}->($png);
ok( join( ' ', @{ $info->{'image-size'} // [] } ) eq '37 29',
    'a real png : header size' );
ok( threads() == $before,
    "image-info starts no thread [ $before before, " . threads() . ' after ]'
);
my $tif       = spew( "$dir/h.tiff", "II*\0" . "\0" x 28 );
my $tiff_info = $code{'viewer.open.image-info'}->($tif);
ok( ref $tiff_info eq 'HASH' && !exists $tiff_info->{'image-size'},
    'a loader extension without a header probe : listed, no size'
);
ok( threads() == $before, 'the extension fallback starts no thread' );

## the child after the probe : its first pixbuf load returns ##
my $pid = fork;
die "fork failed : $OS_ERROR" if not defined $pid;
if ( !$pid ) {
    alarm 13;
    if ( defined $display ) { $ENV{'DISPLAY'} = $display; Gtk3::init() }
    my $pixbuf = eval { Gtk3::Gdk::Pixbuf->new_from_file($png) };
    _exit( $pixbuf && $pixbuf->get_width == 37 ? 0 : 3 );
}
waitpid( $pid, 0 );
ok( $CHILD_ERROR == 0,
    'a child forked after image-info loads its pixbuf [ status '
        . ( ( $CHILD_ERROR & 127 ) == 14 ? 'hung' : $CHILD_ERROR >> 8 )
        . ' ]'
);

## viewer.child.fork, extra display, parent side : base.fork stubbed ##
$data{'user.cube.session'} = { 'CUBE' => {} };
$data{'session'}{'CUBE'} = { 'user' => 'cube' };
my @inits;
$code{'event.add_signal'}            = sub {TRUE};
$code{'base.zenki.report_child_pid'} = sub {TRUE};
$code{'base.fork'}                   = sub {4242};
$code{'base.session.init'}           = sub { push @inits, [@_]; 'VCHILD' };
my $forked = $code{'viewer.child.fork'}->(':3413');
ok( ( $forked // 0 ) == 4242, 'display fork returns the child pid' );
ok( ( $data{'session'}{'CUBE'}{'authenticated'} // '' ) eq 'yes',
    'display child alone : the cube session is authenticated'
);
ok( ( $data{'session'}{'VCHILD'}{'authenticated'} // '' ) eq 'yes'
        && ( $inits[0][3] // '' ) eq 'vchild',
    'its own session : vchild, authenticated'
);
ok( ( $data{'viewer.displays'}->{':3413'}->{'session-id'} // '' ) eq 'VCHILD',
    'registry entry keeps the vchild session id'
);
ok( !defined $data{'viewer.child.session-id'},
    'the main child registry stays untouched'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,,,,...,,,,,,,,,,,,,,.,,.,.,,,,,,..,...,.,.,..,,...,...,,,,,,.,,,,.,,..,.,.,
#RLFJ6OMTCC7IOYG5D5IQE5UWF2CSAPGCTRP5EWW2BE7SZR3BCYXA5BCRYBLKFRBTEIMTUMCJYBWUC
#\\\|LD34AD2SR7FXJXNWE2LGIEEEGXAPQVOMANUE2XEXHK7M4C3EFMS \ / AMOS7 \ YOURUM ::
#\[7]H7OCZXPNOVFBKBSQ4TNJE2M3KZUBBFO4JPHC7MC4NQQ7QJH7B2CQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
