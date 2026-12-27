#!/usr/bin/perl

use v5.32;
use strict;
use warnings;
use English qw| -no_match_vars |;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;
use Test::More;
use constant { TRUE => 5, FALSE => 0 };

my $root = abs_path("$RealBin/../../..") or die 'cannot locate project root';

BEGIN {
    my $root = abs_path("$FindBin::RealBin/../../..");
    unshift @INC, "$root/data/lib-path/pm";
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our ( %code, %data, $call );
my @logs;

sub load_module {
    my $name = shift;
    my $path = "$root/src/$name";
    open( my $fh, '<:encoding(UTF-8)', $path )
        or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; readline $fh };
    close $fh;
    my $cref = eval "sub {\n" . p7_syntax__translate($src) . "\n}";
    die "$name : $EVAL_ERROR" if $EVAL_ERROR or ref $cref ne qw| CODE |;
    $code{$name} = $cref;
}

$code{'base.perlmod.autoload'} = sub { };
$code{'base.list.init'}        = sub { };
$code{'base.logs'}             = sub { push @logs, [ $_[0], $_[1] ] };
$code{$_}                      = sub { }
    for qw|
    channels.lane.cfg_defaults channels.forward.cfg_defaults
    channels.speech.cfg_defaults channels.recording.cfg_defaults
    |;

load_module('channels.init_code');
$data{'system'}{'AMOS-user'}          = 'configured-user';
$data{'channels'}{'cfg'}{'amos_user'} = 'new-user';
$data{'channels'}{'cfg'}{'owner'}     = 'legacy-user';
$code{'channels.init_code'}->();
is( $data{'channels'}{'cfg'}{'amos_user'},
    'new-user', 'new key takes precedence' );
ok( !scalar( grep { $ARG->[0] == 1 } @logs ),
    'no fallback log with new key' );

%data = ( 'system' => { 'AMOS-user' => 'configured-user' } );
$data{'channels'}{'cfg'}{'owner'} = 'legacy-user';
@logs = ();
$code{'channels.init_code'}->();
is( $data{'channels'}{'cfg'}{'amos_user'},
    'legacy-user', 'legacy key read once' );
is( scalar( grep { $ARG->[0] == 1 } @logs ),
    1, 'fallback emits one level 1 log' );

my @sent;
$code{'protocol-7.command.send.local'} = sub { push @sent, shift; return 1 };
load_module('channels.client.presence_subscribe');
my $sub = {
    'subject'  => 'test-subject',
    'category' => 'notify',
    'channel'  => 'notify',
};
is( $code{'channels.client.presence_subscribe'}->($sub),
    TRUE, 'subject subscription accepted' );
is( $sent[0]{'call_args'}{'args'},
    'test-subject', 'wire argument is subject' );
is( $sent[0]{'reply'}{'params'}{'subject'},
    'test-subject', 'reply params use subject' );
is( $data{'channels'}{'client'}{'presence_args'}{'test-subject'},
    $sub, 'presence arguments keyed by subject' );

$code{'base.ntime'}                = sub {100};
$code{'channels.client.subscribe'} = sub { return TRUE };
load_module('channels.client.presence_apply');
$data{'system'}{'node'}{'name'} = 'LOCAL';
is( $code{'channels.client.presence_apply'}->(
        { 'subject' => 'test-subject', 'state' => 'present', 'ntime' => 42 }
    ),
    TRUE,
    'subject presence applies'
);
is( $sent[1]{'call_args'}{'args'},
    'test-subject local present 42 local',
    'presence snapshot forwards subject identity'
);

load_module('channels.client.presence_reply');
$code{'base.ntime_BASE32_to_numerical'} = sub { return 77 };
@sent = ();
is( $code{'channels.client.presence_reply'}->(
        {   'cmd'    => 'SIZE',
            'params' => { 'subject' => 'test-subject' },
            'data'   => "present test-subject 2A\ngone other-subject 2A",
        }
    ),
    TRUE,
    'subject snapshot reply accepted'
);
is( $sent[0]{'call_args'}{'args'},
    'test-subject local present 77 local',
    'snapshot filters and applies the requested subject'
);

load_module('channels.client.presence_present');
load_module('channels.client.presence_gone');
$code{'channels.client.presence_present'}->('test-subject 2A');
is( $sent[1]{'call_args'}{'args'},
    'test-subject local present 77 local',
    'present notice keeps subject flow'
);
$data{'channels'}{'client'}{'subscriptions'}{'notify'} = { 'cmd' => 9 };
$code{'strm.local.cancel'} = sub { };
$code{'channels.client.presence_gone'}->('test-subject 2A');
is( $sent[2]{'call_args'}{'args'},
    'test-subject local gone 77 local',
    'gone notice keeps subject flow'
);

load_module('channels.speech.target');
$data{'channels'}{'cfg'}{'amos_user'} = 'speech-subject';
$data{'channels'}{'presence'}{'speech-subject'}{'local'}
    = { 'state' => 'present', 'ntime' => 88 };
load_module('channels.presence.current');
is( $code{'channels.speech.target'}->(),
    'local', 'speech target reads channels.cfg.amos_user' );

done_testing();

#,,,,,.,.,,..,,,.,,..,.,,,,,,,.,.,..,,.,.,,.,,..,,...,...,...,,,.,...,...,,,.,
#ZZG7Y37EWINDCRLJKXL6NXXWR62NXDR5YENTC6KLS32DOTMVDG2AFAMOJDHIBKV5JMAFHSI7DB3IC
#\\\|OET7SFRBNYFAVH7BJ3X2GFYCF2KWQ6KJU325FAFKEQRJZJTLQUD \ / AMOS7 \ YOURUM ::
#\[7]2UCN6RPJOFLNAJU56SF3VMCJL4PIA4IMQUF5LG7J6CWODSSWEUCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
