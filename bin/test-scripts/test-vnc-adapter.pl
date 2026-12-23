#!/usr/bin/env perl
use v5.32;
use strict;
use warnings;
use English;
use File::Spec;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;
use Test::More;

use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up = File::Spec->updir;
    $main::root_path
        = File::Spec->rel2abs( File::Spec->catdir( $RealBin, $up, $up ) );
    unshift @INC,
        File::Spec->catdir( $main::root_path, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our ( %data, %code, $ARG, @ARG, $call );

sub slurp {
    my $path = File::Spec->catfile( $main::root_path, @ARG );
    open my $fh, '<', $path or die "cannot read $path";
    local $RS = undef;
    return scalar <$fh>;
}

for my $name (
    qw| vnc-adapter.init_code vnc-adapter.args vnc-adapter.backend.open
    vnc-adapter.cmd.share vnc-adapter.cmd.stop vnc-adapter.cmd.status
    vnc-adapter.cmd.presence-gone vnc-adapter.share.stop
    vnc-adapter.handler.presence_snapshot vnc-adapter.handler.idle
    vnc-adapter.timer.arm vnc-adapter.timer.cancel |
) {
    my $source = slurp( 'src', $name );
    $code{$name} = eval 'sub { ' . p7_syntax__translate($source) . "\n }"
        or die "$name compile : $EVAL_ERROR";
}

my $tmp      = tempdir( CLEANUP => 1 );
my $stub     = File::Spec->catfile( $tmp, 'x11vnc' );
my $argv_log = File::Spec->catfile( $tmp, 'argv' );
open my $stub_fh, '>', $stub or die $OS_ERROR;
print {$stub_fh} <<'STUB';
#!/usr/bin/env perl
use strict;
use warnings;
open my $fh, '>', $ENV{'VNC_STUB_ARGV'} or die $!;
print {$fh} join( "\n", @ARGV ), "\n";
close $fh;
STUB
close $stub_fh;
chmod 0700, $stub or die $OS_ERROR;
local $ENV{'VNC_STUB_ARGV'} = $argv_log;

my ( @logs, @children, @sent, @timers );
$code{'base.logs'} = sub {
    push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ];
};
$code{'base.log'}                = sub { push @logs, $ARG[1] };
$code{'base.prng.chars-anum'}    = sub {'p7OneTimePassword0123456789abcde'};
$code{'file.zenka_dir.run_path'} = sub {$tmp};
$code{'protocol-7.route-send'}   = sub { push @sent, $ARG[0] };
$code{'base.interval.next'}      = sub {
    is $ARG[0]->{'type'}, 'vnc-share-idle', 'idle uses its named rhythm';
    return 780;
};
$code{'event.add_timer'} = sub {
    push @timers, $ARG[0];
    return bless {}, 'TestTimer';
};
sub TestTimer::cancel { }
my $backend_open = $code{'vnc-adapter.backend.open'};
$code{'vnc-adapter.backend.open'}  = sub {TRUE};
$code{'vnc-adapter.backend.close'} = sub {TRUE};
$code{'base.get_homedir'}          = sub {$tmp};
$code{'base.perlmod.autoload'}     = sub {TRUE};
{
    no warnings qw| once |;
    *AMOS7::InputRouter::X11::p7ir_marker = sub {TRUE};
}
$code{'stream_child.start'} = sub {
    my $args = shift;
    push @children, { 'cmd' => [ $args->{'cmd'}->@* ], 'stopped' => FALSE };
    system          { $args->{'cmd'}[0] } $args->{'cmd'}->@*;
    return          { 'ok' => TRUE, 'handle' => $children[-1] };
};
$code{'stream_child.stop'} = sub { shift->{'stopped'} = TRUE };

$data{'session'}{42}{'user'} = 'host-b-link';
$data{'vnc-adapter'}{'cfg'} = {
    'x11vnc'         => $stub,
    'port'           => 5900,
    'clipboard-mode' => 'off',
    'control-peers'  => 'host-b-link',
};
$code{'vnc-adapter.init_code'}->();

sub command {
    my ( $name, $args ) = @ARG;
    local $call = { 'args' => $args, 'session_id' => 42 };
    return $code{"vnc-adapter.cmd.$name"}->();
}

my $reply = command( 'share', ':0' );
is $reply->{'mode'}, 'true', 'view-only share starts';
my ($reply_pass_path) = $reply->{'data'} =~ m{password-file=(\S+)};
ok defined $reply_pass_path, 'password file reference returned to the viewer';
unlike $reply->{'data'}, qr{password=}, 'reply never contains the password';
my $password = 'p7OneTimePassword0123456789abcde';
is $children[0]{'cmd'}[0], $stub, 'stub x11vnc command used';
ok( ( grep { $ARG eq '-localhost' } $children[0]{'cmd'}->@* ),
    'server bound to localhost' );
ok( ( grep { $ARG eq '-viewonly' } $children[0]{'cmd'}->@* ),
    'view-only is the default' );
ok( ( grep { $ARG eq '-noclipboard' } $children[0]{'cmd'}->@* ),
    'clipboard is off by default' );
ok( !( grep { index( $ARG, $password ) >= 0 } $children[0]{'cmd'}->@* ),
    'password never on the x11vnc command line [ /proc cmdline ]'
);
my ($pass_arg) = grep {m{^rm:/}} $children[0]{'cmd'}->@*;
my $pass_path = defined $pass_arg ? substr( $pass_arg, 3 ) : '';
ok( ( -f $pass_path and ( ( stat $pass_path )[2] & 07777 ) == 0600 ),
    'password file is 0600, handed over as -passwdfile rm:'
);
is $reply_pass_path, $pass_path, 'viewer receives the existing password file';
ok( do {
        open my $pf, '<', $pass_path;
        my $l = <$pf> // '';
        chomp $l;
        $l eq $password;
    },
    'password file holds the one-time password'
);
ok( !( grep { index( $ARG, $password ) >= 0 } @logs ),
    'password never appears in logs' );
is $sent[0]{'command'}, 'subscribe-presence',
    'requesting peer presence subscribed';
is $timers[0]{'after'}, 780, 'idle timer armed in minute-scale seconds';

my $status = command( 'status', '' );
ok( $status->{'data'} !~ m{password}, 'status never reveals the password' );
$reply = command( 'presence-gone', 'host-b-link NOTICE' );
is $reply->{'mode'}, 'true', 'presence notice accepted';
ok $children[0]{'stopped'}, 'presence-gone stops x11vnc';
is $data{'vnc-adapter'}{'state'}, 'idle', 'presence-gone ends share state';

@children = @timers = ();
$reply    = command( 'share', ':0 view-only' );
is $reply->{'mode'}, 'true', 'second share starts after presence stop';
$code{'vnc-adapter.handler.idle'}->();
ok $children[0]{'stopped'}, 'idle handler stops x11vnc';
is $data{'vnc-adapter'}{'state'}, 'idle', 'idle timeout ends share state';

@children = ();
$reply    = command( 'share', ':0 control' );
is $reply->{'mode'}, 'true', 'explicit owner-granted control starts';
ok( !( grep { $ARG eq '-viewonly' } $children[0]{'cmd'}->@* ),
    'granted control omits view-only' );
command( 'stop', '' );
$data{'vnc-adapter'}{'cfg'}{'control-peers'} = '';
$reply = command( 'share', ':0 control' );
is $reply->{'mode'}, 'false', 'control refused without explicit owner grant';

my $bad = $code{'vnc-adapter.args'}->(
    {   'display'       => ':0',
        'port'          => 5900,
        'password_file' => "$tmp/x.pass",
    }
);
ok( ( grep { $ARG eq 'x11vnc' } @$bad ), 'argument builder defaults x11vnc' );
ok( !defined $code{'vnc-adapter.args'}->(
        { 'display' => ':0', 'port' => 5900, 'password_file' => 'relative' }
    ),
    'a relative password file path is refused'
);

{
    no warnings qw| once redefine |;
    local *AMOS7::InputRouter::X11::attach = sub { die 'attach failed' };
    delete $data{'vnc-adapter'}{'backend'};
    ok !$backend_open->(':0'), 'X11 attach exception becomes a failed open';
}

done_testing();

#,,,.,,,,,...,,.,,,.,,,,.,,..,,,,,,,.,.,,,,,.,..,,...,...,.,.,,,,,,..,.,,,...,
#I5YR3FBMYLXITHC56Z6YOWAX4AOTSC2NYTSICGFE7ZERACKNJ5LZEGNB6UZQCXQN3SOZAU7ZEZY5O
#\\\|WDQEQQRXNEXZ624PFUXF6XBMPTQHNLGLIAPJ76KQC3RCY74KKS3 \ / AMOS7 \ YOURUM ::
#\[7]6RQOD6STUOA2T3KTEVA6KEECUFLONK7MRMWYK5U5WUYDFKJCFUCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
