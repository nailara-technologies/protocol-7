#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;

use Cwd qw| abs_path |;
use File::Spec;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;
use POSIX      qw| _exit |;

BEGIN {
    my $root
        = abs_path(
        File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir )
        );
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
    $main::root = $root;
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

use constant TRUE  => 5;
use constant FALSE => 0;

our %code;
our %data;
my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub compile_module {
    my $name = shift;
    my $path = File::Spec->catfile( $main::root, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path or die "cannot read $path";
    my $source = join '', <$fh>;
    close $fh;
    my $translated = p7_syntax__translate($source);
    my $sub        = eval "use utf8; use open qw| :encoding(UTF-8) "
        . "|; sub {\n$translated\n}";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

sub slurp {
    my $path = shift;
    open my $fh, '<', $path or return '';
    local $INPUT_RECORD_SEPARATOR = undef;
    return <$fh>;
}

my @logs;
$code{'base.log'}
    = sub { push @logs, [ shift, join ' ', @ARG ]; return TRUE };
$code{'base.logs'} = sub {
    my $level = $ARG[0] =~ m|^\d$| ? shift : 1;
    my $fmt   = shift;
    push @logs, [ $level, sprintf $fmt, @ARG ];
    return TRUE;
};
$code{'base.cfg_bool'} = sub {
    return FALSE if not defined $ARG[0];
    return $ARG[0] =~ m{^(?:1|yes|true|on)$}i ? TRUE : FALSE;
};

{

    package X11::Protocol;
    our $new_error       = '';
    our $selection_owner = 0;
    our $wm_check        = '';
    our $last_atom       = '';

    sub new {
        die $new_error if length $new_error;
        return bless {}, shift;
    }
    sub atom              { $last_atom = $_[1]; return $_[1] }
    sub root              { return 42 }
    sub GetSelectionOwner { return $selection_owner }
    sub GetProperty       { return $wm_check }

    package X11::AtomConstants;
    sub WINDOW { return 33 }
}

my $tmp     = tempdir( CLEANUP => 1 );
my $cfg_dir = File::Spec->catdir( $tmp, qw| zenki openbox | );
require File::Path;
File::Path::make_path($cfg_dir);
my $rc_path = File::Spec->catfile( $cfg_dir, 'openbox.minimal.xml' );
open my $rc_fh, '>', $rc_path or die $OS_ERROR;
print {$rc_fh} "<openbox_config/>\n";
close $rc_fh;

my $args_path    = File::Spec->catfile( $tmp, 'openbox.args' );
my $fake_openbox = File::Spec->catfile( $tmp, 'openbox' );
open my $ob_fh, '>', $fake_openbox or die $OS_ERROR;
print {$ob_fh} <<'FAKE_OPENBOX';
#!/usr/bin/env perl
open my $fh, '>', $ENV{'OPENBOX_ARGS'} or die $!;
print {$fh} join( ' ', @ARGV ), "\n";
close $fh;
FAKE_OPENBOX
close $ob_fh;
chmod 0755, $fake_openbox;
$ENV{'OPENBOX_ARGS'} = $args_path;

my @events;
$code{'event.add_timer'} = sub { push @events, $ARG[0]; return TRUE };
$code{'event.add_io'}    = sub { push @events, $ARG[0]; return TRUE };
$code{'event.once'}                  = sub { return TRUE };
$code{'base.sleep'}                  = sub { return TRUE };
$code{'base.zenki.report_child_pid'} = sub { return TRUE };

compile_module('openbox.start_wm');

sub reset_openbox {
    %data = (
        'system' =>
            { 'conf_path' => $tmp, 'zenka' => { 'name' => 'openbox' } },
        'x11'     => { 'display' => ':0' },
        'openbox' => {
            'config_name'      => 'minimal',
            'bin_path'         => $fake_openbox,
            'log_file'         => $rc_path,
            'replace_existing' => FALSE,
        },
    );
    @logs   = ();
    @events = ();
    unlink $args_path;
    $X11::Protocol::new_error       = '';
    $X11::Protocol::selection_owner = 0;
    $X11::Protocol::wm_check        = '';
}

sub reap_openbox {
    my $pid = $data{'child'}{'openbox'}{'pid'} // return;
    waitpid $pid, 0;
}

reset_openbox();
$X11::Protocol::selection_owner = 419;
my $managed = $code{'openbox.start_wm'}->();
ok( $managed == TRUE, 'ICCCM selection owner satisfies openbox dependency' );
ok( !defined $data{'child'}{'openbox'}{'pid'},
    'managed display spawns no openbox'
);
ok( !-e $args_path, 'managed display executes no openbox binary' );
ok( scalar( grep { $_->[0] == 1 && $_->[1] =~ m|WM_S0 owner 419| } @logs ),
    'managed display reports owner once at level 1' );

reset_openbox();
$data{'x11'}{'display'}  = ':7.2';
$X11::Protocol::wm_check = pack 'L', 77;
$code{'openbox.start_wm'}->();
ok( $data{'openbox'}{'display_managed'} == TRUE,
    'EWMH supporting window is the second managed sign'
);
ok( scalar( grep { $_->[1] =~ m|_NET_SUPPORTING_WM_CHECK present| } @logs ),
    'EWMH managed reason is reported' );

reset_openbox();
$code{'openbox.start_wm'}->();
reap_openbox();
my $spawn_args = slurp($args_path);
ok( $spawn_args =~ m|--config-file \Q$rc_path\E|,
    'unmanaged display starts openbox with the selected config' );
ok( $spawn_args !~ m|--replace|, 'replacement stays off by default' );

reset_openbox();
$X11::Protocol::selection_owner = 419;
$data{'openbox'}{'replace_existing'} = 'yes';
$code{'openbox.start_wm'}->();
reap_openbox();
$spawn_args = slurp($args_path);
ok( $spawn_args =~ m|--replace|, 'explicit config permits replacement' );
ok( !exists $data{'openbox'}{'display_managed'},
    'explicit replacement does not take the managed early return' );

reset_openbox();
$data{'x11'}{'display'} = ':9';
my $failure_log = File::Spec->catfile( $tmp, 'display-failure.log' );
my $failure_pid = fork();
if ( $failure_pid == 0 ) {
    $code{'base.logs'} = sub {
        my $level = shift;
        my $fmt   = shift;
        open my $fh, '>>', $failure_log or _exit(90);
        print {$fh} "$level " . sprintf( $fmt, @ARG ), "\n";
        close $fh;
        return TRUE;
    };
    $X11::Protocol::new_error
        = "Can't connect to display :9 at probe line 1.\n";
    $code{'openbox.start_wm'}->();
    _exit(91);
}
waitpid $failure_pid, 0;
ok( $? >> 8 == 1, 'display connection failure exits once with status 1' );
my $failure_text = slurp($failure_log);
ok( index( $failure_text, "0 cannot open display [':9']" ) >= 0,
    'display connection failure has a clear level 0 line'
);

my $mpv_start = slurp(
    File::Spec->catfile( $main::root, qw| cfg zenki mpv start.cfg | ) );
my $openbox_start = slurp(
    File::Spec->catfile( $main::root, qw| cfg zenki openbox start.cfg | ) );
ok( $mpv_start =~ m|^dependencies = cube$|m,
    'mpv zenka startup has only the cube dependency'
);
ok( $openbox_start =~ m|^startup-error.retry-count = 2$|m,
    'openbox startup retries are bounded' );

my @routes;
my @replies;
my @resolve_calls;
my @fork_calls;
my @writes;
$code{'protocol-7.route-send'}   = sub { push @routes, $ARG[0]; return TRUE };
$code{'base.callback.cmd_reply'} = sub { push @replies, [@_];   return TRUE };
$code{'mpv.startup.resolve_x11_info'}
    = sub { push @resolve_calls, 1; return TRUE };
$code{'mpv.startup.job.fork_player'}
    = sub { push @fork_calls, 1; return TRUE };
$code{'mpv.startup.request_geometry'} = sub { return TRUE };
$code{'window.profile.load'}          = sub {
    return { 'x' => 3, 'y' => 5, 'width' => 640, 'height' => 360 };
};
$code{'window.geometry.resolve'} = sub { return '640x360+0+0' };
$code{'mpv.json.command'}        = sub { return join ' ', @_ };
$code{'base.s_write'}            = sub { push @writes, @ARG; return TRUE };

compile_module('mpv.startup.init');
compile_module('mpv.startup.ensure_player');
compile_module('mpv.startup.handler.player_deps');
compile_module('mpv.send_command');

%data = (
    'system' => { 'zenka' => { 'name' => 'mpv', 'mode' => 'stand-alone' } },
    'mpv'    => { 'placement_mode' => '' },
);
$code{'mpv.startup.init'}->();
ok( $data{'mpv'}{'player_lazy'} == TRUE,
    'stand-alone graphical player starts lazy'
);
ok( !@resolve_calls, 'lazy grab startup does not query X-11' );
ok( !exists $data{'system'}{'callbacks'}{'initialized'},
    'lazy grab startup schedules no player open'
);

$code{'mpv.send_command'}->( 'loadfile',            '/tmp/a.mp4', 'replace' );
$code{'mpv.send_command'}->( 'set_property_string', 'pause',      'no' );
ok( @routes == 1, 'buffered player commands request dependencies once' );
ok( $routes[0]{'call_args'}{'args'} eq ':start: openbox',
    'openbox request recursively brings up X-11'
);
ok( @{ $data{'mpv'}{'pending_commands'} } == 2,
    'player commands remain buffered during dependency startup' );

$code{'mpv.startup.handler.player_deps'}->( { 'cmd' => 'TRUE' } );
ok( $data{'mpv'}{'player_deps_ready'} == TRUE,
    'dependency reply arms player startup'
);
ok( @resolve_calls == 1,
    'X-11 details resolve only after dependencies are online' );
ok( @fork_calls == 1, 'ready dependencies open the player directly' );
ok( !exists $data{'system'}{'callbacks'}{'initialized'},
    'lazy dependency reply does not reuse consumed initialized callbacks' );
ok( $data{'mpv'}{'geometry'} eq '640x360+3+5',
    'lazy player keeps saved geometry behavior'
);

%data = (
    'system' => { 'zenka' => { 'name' => 'mpv', 'mode' => 'stand-alone' } },
    'mpv'    => { 'placement_mode' => '' },
);
@routes  = ();
@replies = ();
$code{'mpv.startup.init'}->();
push @{ $data{'mpv'}{'reply_ids'} }, 77;
$code{'mpv.send_command'}->( 'loadfile', '/tmp/a.mp4', 'replace' );
$code{'mpv.startup.handler.player_deps'}->(
    { 'cmd' => 'FALSE', 'call_args' => { 'args' => 'display unavailable' } }
);
ok( @replies == 1 && $replies[0][0] == 77,
    'dependency failure answers the deferred caller'
);
ok( $replies[0][1]{'mode'} eq 'false'
        && $replies[0][1]{'data'} =~ m|display unavailable|,
    'dependency failure returns its reason'
);
ok( !exists $data{'mpv'}{'pending_commands'}
        && !exists $data{'mpv'}{'pending_reply'},
    'dependency failure clears buffered player work'
);

%data = (
    'system' => {
        'zenka' => {
            'name'    => 'mpv',
            'mode'    => 'stand-alone',
            'subname' => 'audio'
        }
    },
    'mpv' => { 'placement_mode' => '' },
);
@resolve_calls = ();
$code{'mpv.startup.init'}->();
ok( !exists $data{'mpv'}{'player_lazy'},
    'audio startup is unchanged and not lazy'
);
ok( !@resolve_calls, 'audio startup still skips X-11' );
ok( $data{'system'}{'callbacks'}{'initialized'}[0] eq
        'mpv.startup.job.fork_player',
    'audio startup still opens through initialized callbacks'
);

say "# $pass passed, $fail failed";
exit( $fail ? 1 : 0 );

#,,.,,,.,,...,..,,.,,,,,,,.,.,,,.,..,,.,.,...,..,,...,..,,...,...,,,.,,,,,.,,,
#UM7MSBUH755ESTMYYYFWYQFGOBUCWAHGYQ246JFK255C2M37AJORFHYMHUILL4IUIXHI7DJTP3VDE
#\\\|I2PB7STYVMVH25Y2L4DU2PZTFXBYMI3O7FQLNBUPBLHIYVRRPOK \ / AMOS7 \ YOURUM ::
#\[7]MWNBOOLNADYC3JUOYH27V4IKCMLRVERZOPCG4WHOURJMCOB6VAAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
