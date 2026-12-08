#!/usr/bin/perl
## [:< ##
## mail archive never overwrites, vhost copy mode installs and updates ##
## [ the real modules, scratch dirs, no zenka ]                        ##

use v5.32.0;
use strict;
use warnings;
use English               qw| -no_match_vars |;
use Cwd                   ();
use File::Copy            qw| copy |;
use File::Path            ();
use File::Spec::Functions qw| catfile canonpath |;
use File::Temp            qw| tempdir |;
use FindBin;
use Digest::BMW;
use Crypt::Misc qw| encode_b32r |;
use YAML::XS    ();
use constant { TRUE => 5, FALSE => 0 };

my $root = Cwd::abs_path("$FindBin::Bin/../..");
our ( %code, %data );
my ( $passed, $failed ) = ( 0, 0 );

sub load_module {
    my ( $name, $source ) = @ARG;
    open( my $fh, '<', "$root/src/$source" ) or die $source;
    my $src = do { local $RS; <$fh> };
    $src =~ s|<\[([\w\-\.]+)\]>->|\$code{'$1'}->|g;
    $src =~ s|<\[([\w\-\.]+)\]>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|<\[([\w\-\.]+)\]>|\$code{'$1'}->()|g;
    $src =~ s|<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)>|\$data{'$1'}|g;
    $code{$name} = eval "sub { my \$call = \$ARG[0]; $src\n}"
        or die "$source : $EVAL_ERROR";
}

sub ok {
    my ( $is_ok, $name ) = @ARG;
    $is_ok ? $passed++ : $failed++;
    say sprintf '%s %s', $is_ok ? 'ok    ' : 'FAILED', $name;
}

sub put {
    my ( $path, $text ) = @ARG;
    open( my $fh, '>:raw', $path ) or die "$path : $OS_ERROR";
    print {$fh} $text;
    close $fh;
}

sub get {
    open( my $fh, '<:raw', shift ) or return '';
    local $RS;
    return <$fh>;
}

my $ntime = 1;
$code{'base.ntime'} = $code{'base.ntime.b32'} = sub { $ntime++ };
$code{'base.time'}  = sub { time() };
$code{'base.log'}   = $code{'base.logs'} = $code{'base.s_warn'} = sub { };
$code{'base.str.os_err'}     = sub {"$OS_ERROR"};
$code{'base.cnt_s'}          = sub {''};
$code{'base.sort'}           = sub { sort @ARG };
$code{'file.make_path'}      = sub { File::Path::make_path(shift) };
$code{'httpd.scan_site_dir'} = sub { };
$code{'file.put'}            = $code{'file.put_bin'}
    = sub { put( $ARG[0], ref $ARG[1] ? $ARG[1]->$* : $ARG[1] ); TRUE };
## stand-ins : amos names as given, L13 as the plain bmw start ##
$code{'smtpd.internal.message_id_hash'} = sub {
    length $ARG[0] ? substr( encode_b32r( $ARG[0] ), 0, 7 ) : 'unknown';
};
$code{'chk-sum.bmw.L13-str'}
    = sub { substr( encode_b32r( Digest::BMW::bmw_512(shift) ), 0, 13 ) };
$code{'chk-sum.bmw.ctx'} = sub { Digest::BMW->new(shift) };
load_module( 'chk-sum.bmw.filesum', 'base.chk-sum.bmw.filesum' );
load_module( 'file.all_files',      'base.file.all_files' );
load_module( 'file.copy',           'base.file.copy' );
load_module( $ARG,                  $ARG )
    foreach qw| smtpd.archive httpd.cmd.update-vhosts |,
    qw| httpd.cmd.install-vhosts |;

##[ mail ]####################################################################

my $mail_dir = tempdir( CLEANUP => 1 );
$data{'smtpd.cfg.store_dir'}    = $mail_dir;
$data{'smtpd.cfg.compress_raw'} = 0;
$data{'smtpd.mail_index'}       = [];
my %seen;
my $deliver = sub {
    my ( $id, $raw ) = @ARG;
    my $mail = $code{'smtpd.archive'}
        ->( { 'message_id' => $id, '_raw' => $raw, 'subject' => $raw } );
    return $mail->{'raw_path'};
};
my @mails = map { [ $deliver->( $ARG->@* ), $ARG->[1] ] } [ '', 'first' ],
    [ '', 'second' ], [ '', 'second' ],
    [ '<a@b>', 'original' ], [ '<a@b>', 'forged' ], [ '<a@b>', 'forged' ];
$seen{ $ARG->[0] }++ foreach @mails;
ok( keys %seen == @mails, 'six mails, six files' );
ok( !( grep { get( $ARG->[0] ) ne $ARG->[1] } @mails ),
    'every mail kept its own content' );
ok( !( grep { not -f $ARG->{'yaml_path'} } $data{'smtpd.mail_index'}->@* ),
    'every index entry has its own file' );
ok( $mails[3][0] =~ m|/[A-Z2-7]{7}\.eml\.xz$|,
    'a first mail keeps the plain name get-mail looks for' );

##[ vhost ]###################################################################

my $web = tempdir( CLEANUP => 1 );
my ( $source, $target ) = ( "$web/source", "$web/target" );
File::Path::make_path("$source/sub/deep");
put( "$source/index.html",      'one' );
put( "$source/sub/deep/a.css",  'css' );
put( "$source/.vhost-manifest", 'manifest' );
$data{'httpd.vhosts.merge_needed'} = {};
$data{'httpd.vhosts.registry'}  = { 'test' => { 'source_path' => $source } };
$data{'httpd.vhosts.installed'} = {
    'test' => {
        'install_mode' => 'copy-autoupdate',
        'install_path' => $target,
    }
};

## the copy loop of install-vhosts needs a dns match : use its own source ##
open( my $fh, '<', "$root/src/httpd.cmd.install-vhosts" ) or die;
my $install_src = do { local $RS; <$fh> };
my ($copy_code)
    = $install_src
    =~ m|(        ## copy all files from source.+?)\n    \}\n\n    unless|s;
ok( defined $copy_code, 'copy part of install-vhosts found' );
$copy_code =~ s|<\[([\w\-\.]+)\]>->|\$code{'$1'}->|g;
my $install
    = eval 'sub { my ( $source_path, $install_path, $hostname )'
    . ' = @ARG; my ( $httpd_user, $httpd_group, $install_ok,'
    . ' %file_checksums );'
    . "$copy_code\n return ( \$install_ok, \\%file_checksums ) }"
    or die $EVAL_ERROR;
symlink $source, $target;    ## was installed symlinked before ##
my ( $is_installed, $sums ) = $install->( $source, $target, 'test' );
ok( $is_installed, 'copy install succeeds' );
ok( !-l $target
        && get("$target/sub/deep/a.css") eq 'css'
        && get("$source/index.html") eq 'one',
    'all files copied, the old link replaced, the source intact'
);
ok( !-e "$target/.vhost-manifest", 'manifest not copied' );
$data{'httpd.vhosts.installed'}{'test'}{'file_checksums'} = $sums;

my $update = sub { $code{'httpd.cmd.update-vhosts'}->( {} )->{'data'} };
ok( $update->() =~ m|^updated 0 .* 0 merge|, 'nothing changed, no update' );
foreach my $text (qw| two three |) {    ## the second one got stuck before ##
    put( "$source/index.html", $text );
    $update->();
    ok( get("$target/index.html") eq $text, "source change '$text' arrives" );
}
put( "$target/index.html", 'local' );
put( "$source/index.html", 'four' );
ok( $update->() =~ m|1 merge| && get("$target/index.html") eq 'local',
    'a local change is kept and reported' );
ok( $update->() =~ m|1 merge| && get("$target/index.html") eq 'local',
    'also the second time' );
put( "$target/index.html", 'four' );
$update->();
ok( !keys $data{'httpd.vhosts.merge_needed'}{'test'}->%*,
    'a resolved merge is forgotten' );
put( "$source/sub/new.js", 'js' );
$update->();
ok( get("$target/sub/new.js") eq 'js', 'a new file arrives' );
$data{'httpd.vhosts.installed'}{'test'}{'install_mode'} = 'copy';
put( "$source/index.html", 'five' );
ok( $update->() =~ m|0 merge| && get("$target/index.html") eq 'four',
    'manual copy mode applies nothing' );
put( "$source/index.html", 'six' );
ok( $update->() =~ m|0 merge|, 'and does not report a merge next time' );

say "mail archive, vhost copy : $passed passed, $failed failed";
exit( $failed ? 1 : 0 );

#,,,,,...,..,,,..,..,,,.,,,..,..,,,..,,.,,,..,..,,...,...,.,,,,,,,..,,,..,...,
#W23CPK2JG4IQPQFL26CT7FTIXBNXM7HJX5LAZBZAUCQCEMF3XNNSKCP53UJHKESPE32HF2HJ6CSNU
#\\\|464SOUIKOMIQBHMEIUZRABJIIJKHGL54GRH3ORYSMI3AN4C7PCZ \ / AMOS7 \ YOURUM ::
#\[7]DNB5PTE2WEAOSQWUCSXOK6OZDGUFP4B32CLGYCLH4ZJXVNQVL2CA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
