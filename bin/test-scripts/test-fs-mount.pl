#!/usr/bin/env perl
## filesystem mount commands : fake children, timers, files and udev events
use v5.32.0;
use strict;
use warnings;
use English;

use Test::More;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;

use constant { TRUE => 5, FALSE => 0 };

our %data;
our %code;
our $call;

sub translate_code {
    my $code = shift;
    $code =~ s{<\[(\$\w+)\]>(?=\s*->)}{chr(36).qq|code{$1}|}eg;
    $code =~ s{<\[(\$\w+)\]>}{chr(36).qq|code{$1}->()|}eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $code =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, ${^CAPTURE}[0];
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $code;
}

sub load_src {
    my $name = shift;
    my $path = "$RealBin/../../src/$name";
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR;
    my $src = <$fh>;
    close $fh;
    $src =~ s{^#,,.*}{}ms;
    my @seg = split m{('(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*"|\#[^\n]*)}x,
        $src, -1;

    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $sub
        = eval qq|sub {\n#line 1 "src/$name"\n| . join( '', @seg ) . qq|\n}|;
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

load_src("fs.$ARG") for qw| cmd.mount cmd.unmount cmd.re-mount cmd.is_mounted
    mount.validate is_removable mounted_device mount.start mount.finish
    handler.mount_stderr handler.mount_timeout handler.mount_gone |;
load_src('udev.handler.adm_stdout');
load_src('udev.load_rules');

my $tmp  = tempdir( 'fs-mount-XXXXXX', 'TMPDIR' => 1, 'CLEANUP' => 1 );
my $base = "$tmp/mounts";
mkdir $base or die "$base : $OS_ERROR";
$data{'fs'}{'mount'}{'directory'} = $base;

my $target  = "$base/backup";
my $target2 = "$base/other";
mkdir $ARG or die "$ARG : $OS_ERROR" for $target, $target2;
my $outside = "$tmp/outside";
mkdir $outside or die "$outside : $OS_ERROR";
my $device = "$tmp/usb-stick";
open my $device_fh, '>', $device or die "$device : $OS_ERROR";
print {$device_fh} 'fake block device';
close $device_fh;

my ( @children, @timers, @replies, @logs, @sent, @loaded );
my %mounted;
my $child_id = 0;

$code{'base.log'} = sub {
    my ( $level, $text ) = @ARG;
    push @logs, $text;
    return TRUE;
};
$code{'base.logs'} = sub {
    shift;
    push @logs, sprintf shift, @ARG;
    return TRUE;
};
$code{'base.interval.next'} = sub {
    my $args = shift;
    return $args->{'type'} eq 'fs-mount-timeout' ? 13 : 1;
};
$code{'event.add_timer'} = sub {
    my $timer = bless shift, 'FakeTimer';
    push @timers, $timer;
    return $timer;
};
$code{'base.callback.cmd_reply'} = sub {
    my ( $reply_id, $reply ) = @ARG;
    push @replies, [ $reply_id, $reply ];
    return TRUE;
};
$code{'fs.is_mounted'} = sub {
    my $path = shift;
    return TRUE  if $mounted{$path};
    return FALSE if -d $path;
    return -1;
};
$code{'fs.is_removable'}
    = sub { return ( $ARG[0] // '' ) eq $device ? TRUE : FALSE };
$code{'stream_child.start'} = sub {
    my $in     = shift;
    my $handle = {
        'id'       => ++$child_id,
        'pid'      => 5000 + $child_id,
        'cmd'      => $in->{'cmd'},
        'data'     => $in->{'data'},
        'gone'     => FALSE,
        'signal'   => 0,
        'pend_err' => ''
    };
    my $child = { 'in' => $in, 'handle' => $handle };
    push @children, $child;
    return { 'ok' => TRUE, 'handle' => $handle };
};
$code{'stream_child.stop'} = sub {
    my $handle = shift;
    $handle->{'stopping'} = TRUE;
    return TRUE;
};
$code{'base.cfg_bool'} = sub { return FALSE };
$code{'base.s_read'}   = sub {
    ${ $ARG[1] } = "ACTION=add\n\n";
    return 11;
};
$code{'protocol-7.command.send.local'} = sub {
    push @sent, shift;
    return TRUE;
};
$code{'base.ntime.b32'}         = sub { return 1 };
$code{'base.cnt_s'}             = sub { return '' };
$code{'base.load_section_conf'} = sub {
    push @loaded, $ARG[2];
    return TRUE;
};

sub invoke {
    my ( $name, $args, $reply_id ) = @ARG;
    local $call = { 'args' => $args, 'reply_id' => $reply_id // 1 };
    return $code{$name}->();
}

sub end_child {
    my ( $child, $reason, $exit ) = @ARG;
    my $handle = $child->{'handle'};
    $handle->{'gone'}   = TRUE;
    $handle->{'reason'} = $reason;
    $handle->{'exit'}   = $exit;
    return $code{'fs.handler.mount_gone'}->( $reason, $handle );
}

sub last_reply {
    return @replies ? $replies[-1][1] : undef;
}

## a good removable device mount : options and list-form argv ##
my $reply = invoke( 'fs.cmd.mount', "$device $target ro,noatime", 101 );
is $reply->{'mode'}, 'deferred', 'mount returns before the child ends';
is scalar @replies,  0,          'no immediate mount reply';
is_deeply $children[-1]{'in'}{'cmd'},
    [ '/bin/mount', '-o', 'ro,noatime,nosuid,nodev', '--', $device, $target ],
    'allowed options plus removable safeguards, without a shell';
$mounted{$target} = TRUE;
end_child( $children[-1], 'eof', 0 );
is $replies[-1][0],        101,    'completion uses the original reply route';
is last_reply()->{'mode'}, 'true', 'mount succeeds after child completion';

## a mount from the filesystem table ##
$reply = invoke( 'fs.cmd.mount', $target2, 102 );
is $reply->{'mode'}, 'deferred', 'filesystem-table mount is deferred too';
is_deeply $children[-1]{'in'}{'cmd'}, [ '/bin/mount', '--', $target2 ],
    'filesystem-table mount has only the target';
$mounted{$target2} = TRUE;
end_child( $children[-1], 'eof', 0 );
is last_reply()->{'mode'}, 'true', 'filesystem-table mount succeeds';

## refusals happen before any child is started ##
symlink $target, "$base/link" or die "symlink : $OS_ERROR";
my $escaped = "$tmp/escaped";
mkdir $escaped          or die "$escaped : $OS_ERROR";
mkdir "$escaped/target" or die "$escaped/target : $OS_ERROR";
symlink $escaped, "$base/redirect" or die "symlink : $OS_ERROR";
my $before    = scalar @children;
my @bad_calls = (
    '',
    "relative-device $target",
    "$device $outside",
    "$device $base/../escape",
    "$device $target\nbad",
    "$device $base/link",
    "$device $base/redirect/target",
    "$tmp/missing-device $target",
    "$device $target exec",
    "$device $target ro,rw",
    "$device $base",
    "$device $target ro,,sync"
);

foreach my $args (@bad_calls) {
    ( my $label = $args ) =~ s|\n|\\n|g;
    is invoke( 'fs.cmd.mount', $args, 103 )->{'mode'}, 'false',
        "refused mount arguments [ $label ]";
}
is invoke( 'fs.cmd.mount', "$device $target", '' )->{'mode'}, 'false',
    'a deferred operation needs a reply route';
$mounted{$target} = TRUE;
is invoke( 'fs.cmd.mount', "$device $target", 103 )->{'mode'}, 'false',
    'an already mounted target is refused';
delete $mounted{$target};
is scalar @children, $before, 'refusals never start a child';

## child error text and a false successful exit ##
$reply = invoke( 'fs.cmd.mount', "$device $target", 111 );
$code{'fs.handler.mount_stderr'}
    ->( 'wrong fs type', $children[-1]{'handle'} );
end_child( $children[-1], 'eof', 2 );
is last_reply()->{'mode'}, 'false', 'child failure replies FALSE';
like last_reply()->{'data'}, qr|mount failed \[ exit 2 \] : wrong fs type|,
    'child failure includes its error text';

invoke( 'fs.cmd.mount', "$device $target", 112 );
end_child( $children[-1], 'eof', 0 );
is last_reply()->{'mode'}, 'false', 'exit zero without a mount is a failure';
like last_reply()->{'data'}, qr|target is not mounted|,
    'the missing resulting mount is explained';

## the configured deadline stops the child and answers when it is gone ##
invoke( 'fs.cmd.mount', "$device $target", 121 );
my $timeout = $timers[-1];
is $timeout->{'after'}, 13, 'timeout delay comes from base.interval.next';
$code{'fs.handler.mount_timeout'}
    ->( bless { 'data' => $timeout->{'data'} }, 'FakeEvent' );
ok $children[-1]{'handle'}{'stopping'}, 'timeout stops the child';
$before = scalar @replies;
is scalar @replies, $before,
    'timeout waits for child completion before replying';
end_child( $children[-1], 'given up', 9 );
is $replies[-1][0],        121,     'timeout keeps its reply route';
is last_reply()->{'mode'}, 'false', 'timeout replies FALSE';
like last_reply()->{'data'}, qr|mount timed out|, 'timeout is explicit';

## two requests retain separate children, timers and reply routes ##
%mounted = ();
@replies = ();
invoke( 'fs.cmd.mount', "$device $target",  201 );
invoke( 'fs.cmd.mount', "$device $target2", 202 );
is scalar @replies, 0, 'concurrent requests are both pending';
my ( $first, $second ) = @children[ -2, -1 ];
$mounted{$target}  = TRUE;
$mounted{$target2} = TRUE;
end_child( $second, 'eof', 0 );
end_child( $first,  'eof', 0 );
is_deeply [ map { $ARG->[0] } @replies ], [ 202, 201 ],
    'concurrent replies follow completion order';
is_deeply [ map { $ARG->[1]{'mode'} } @replies ], [ 'true', 'true' ],
    'both concurrent mounts complete successfully';

## a stick is never detached by force : it may still be written to ##
{
    my $mounts = "$tmp/mounts-file";
    open my $fh, '>', $mounts or die;
    print {$fh} "/dev/other $target ext4 rw 0 "
        . "0\n$device $target vfat rw 0 0\n";
    close $fh;
    local $data{'fs'}{'mounts_file'} = $mounts;
    is $code{'fs.mounted_device'}->($target), $device,
        'the device on top is found';
    $mounted{$target} = TRUE;
    my $before = @children;
    invoke( 'fs.cmd.unmount', $target, 71 );
    $children[-1]{'handle'}{'data'}{'stderr'} = 'target is busy';
    end_child( $children[-1], 'eof', 32 );
    is scalar @children,       $before + 1, 'a busy stick is not forced';
    is last_reply()->{'mode'}, 'false',     'but reported';
    like last_reply()->{'data'}, qr{busy.*do not unplug}, 'with a warning';

    $data{'fs'}{'mounts_file'} = '/dev/null';    ## any other disk ##
    $before = @children;
    invoke( 'fs.cmd.unmount', $target, 72 );
    $children[-1]{'handle'}{'data'}{'timed_out'} = TRUE;
    end_child( $children[-1], 'eof', 0 );
    is scalar @children, $before + 1,   'no force after a time limit either';
    is last_reply()->{'mode'}, 'false', 'a time limit is no success';
    $mounted{$target} = FALSE;
}

## unmount, including the forced second child ##
%mounted          = ();
$mounted{$target} = TRUE;
$reply            = invoke( 'fs.cmd.unmount', $target, 211 );
is $reply->{'mode'}, 'deferred', 'unmount is deferred';
is_deeply $children[-1]{'in'}{'cmd'}, [ '/bin/umount', '--', $target ],
    'unmount uses list-form arguments';
delete $mounted{$target};
end_child( $children[-1], 'eof', 0 );
is last_reply()->{'mode'}, 'true', 'unmount succeeds';

$mounted{$target} = TRUE;
invoke( 'fs.cmd.unmount', $target, 212 );
$before = scalar @replies;
end_child( $children[-1], 'eof', 1 );
is scalar @replies, $before,
    'failed unmount starts forced unmount before a reply';
is_deeply $children[-1]{'in'}{'cmd'},
    [ '/bin/umount', '-f', '-l', '--', $target ],
    'forced unmount uses the expected arguments';
delete $mounted{$target};
end_child( $children[-1], 'eof', 0 );
is last_reply()->{'mode'}, 'true',               'forced unmount succeeds';
is last_reply()->{'data'}, 'unmounted [forced]', 'forced result is reported';

## re-mount chains two asynchronous children ##
$mounted{$target} = TRUE;
invoke( 'fs.cmd.re-mount', $target, 221 );
is $children[-1]{'in'}{'cmd'}[0], '/bin/umount', 're-mount unmounts first';
delete $mounted{$target};
end_child( $children[-1], 'eof', 0 );
is $children[-1]{'in'}{'cmd'}[0], '/bin/mount',
    'successful unmount advances to mount';
$mounted{$target} = TRUE;
end_child( $children[-1], 'eof', 0 );
is last_reply()->{'mode'}, 'true', 're-mount completes';
is last_reply()->{'data'}, 're-mount successful',
    're-mount result is reported';

## start and timer-configuration failures are immediate and clear ##
{
    local $code{'stream_child.start'} = sub {
        return { 'error' => 'no child available' };
    };
    $reply = invoke( 'fs.cmd.mount', "$device $target2", 231 );
    is $reply->{'mode'}, 'false', 'spawn failure is not deferred';
    like $reply->{'data'}, qr|no child available|, 'spawn error is returned';
}
{
    local $code{'base.interval.next'} = sub { return undef };
    $before = scalar @children;
    $reply  = invoke( 'fs.cmd.mount', "$device $target2", 232 );
    is $reply->{'mode'}, 'false', 'missing timeout configuration is refused';
    is scalar @children, $before, 'missing timeout starts no child';
}

## mounted status uses the project TRUE value ##
$mounted{$target} = TRUE;
is invoke( 'fs.cmd.is_mounted', $target, 241 )->{'mode'}, 'true',
    'is_mounted accepts TRUE = 5';
delete $mounted{$target};

## a udev action without parameters sends an empty argument string ##
$data{'udev'}{'rules'} = {
    'patterns' => { 'usb' => { 'inserted' => { 'ACTION'  => 'add' } } },
    'actions'  => { 'usb' => { 'inserted' => { 'net.cmd' => 'fs.mount' } } }
};
@sent = ();
$code{'udev.handler.adm_stdout'}->(
    bless { 'data' => { 'pid' => 4242 }, 'fd' => undef },
    'FakeUdevEvent'
);
is scalar @sent,        1, 'parameterless udev action is dispatched';
is $sent[0]{'command'}, 'cube.fs.mount', 'udev command name is retained';
is $sent[0]{'call_args'}{'args'}, '',
    'missing parameters become an empty string';

## one configured string can extend the default udev rule sets ##
for my $name (qw| air-mice U2F-tokens host-backup |) {
    open my $fh, '>', "$tmp/rules-set-up.$name"
        or die "$tmp/rules-set-up.$name : $OS_ERROR";
    print {$fh} '';
    close $fh;
}
$data{'udev'}{'cfg_search_path'} = $tmp;
@loaded = ();
$code{'udev.load_rules'}->('air-mice U2F-tokens host-backup');
is_deeply \@loaded,
    [
    qw| rules-set-up.air-mice rules-set-up.U2F-tokens rules-set-up.host-backup |
    ],
    'udev loads default and host rule-set names from one config value';

done_testing;

package FakeTimer;
sub cancel { $_[0]{'cancelled'} = main::TRUE; return main::TRUE }
sub data   { return $_[0]{'data'} }

package FakeEvent;
sub w    { return $_[0] }
sub data { return $_[0]{'data'} }

package FakeUdevEvent;
sub w    { return $_[0] }
sub data { return $_[0]{'data'} }
sub fd   { return $_[0]{'fd'} }

#,,,,,,,,,,,,,,,.,,..,,..,,..,...,.,,,..,,,,.,..,,...,...,..,,,..,..,,,..,,..,
#5M5KGSRFPOXYMSJLDDD6737I7OMFDHOEVXYL6G2NRHNBNN74FBJDADH3DSWTAG22BOINZPPU7CP7S
#\\\|S6BRWYCZPKZSJ6AH5S3FOXPH5IUN7WVIX32JHUGGSTNABXYYN2P \ / AMOS7 \ YOURUM ::
#\[7]23G25K2QLOM2PDAM3LHNP2KDYQXIIR3YU5WGMPGUMS26R5C6WWDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
