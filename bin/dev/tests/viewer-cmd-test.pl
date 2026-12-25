#!/usr/bin/perl
## [:< ##
## standalone routed viewer command tests [ fake gtk and network ] ##

use v5.32;
use strict;
use warnings;
use English  qw| -no_match_vars |;
use open     qw| :encoding(UTF-8) |;
use Cwd      qw| abs_path |;
use FindBin  qw| $Bin |;
use YAML::XS qw| Load Dump |;
use constant { TRUE => 5, FALSE => 0 };    ## as bin/Protocol-7 ##

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
unshift @INC, "$root/data/lib-path/pm";
require AMOS7::CHKSUM;

my ( %code, %data );
my $ntime = 2455747200000;
$code{'base.ntime'}           = sub { return ++$ntime };
$code{'base.logs'}            = sub { return TRUE };
$code{'format.yaml.load_str'} = sub {
    my $value = eval { Load( $_[0] ) };
    return wantarray ? ( undef, $EVAL_ERROR ) : undef if length $EVAL_ERROR;
    return wantarray ? ( $value, undef ) : $value;
};
$code{'format.yaml.dump_str'} = sub { return Dump( $_[0] ) };

sub load_module {
    my ( $name, $source_name ) = @_;
    $source_name //= $name;
    my $path = "$root/src/$source_name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;

    if ( $name =~ m|\.cmd\.| ) {
        $src
            = "my \$call = ref \$ARG[0] eq 'HASH'\n    ? \$ARG[0] "
            . ": { 'args' => \$ARG[0] };\nmy \$reply = {};\n"
            . $src;
    }
    my $cref = eval "sub {\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
    return $cref;
}

sub read_text {
    my $path = shift;
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $content = do { local $RS = undef; <$fh> };
    close $fh;
    return $content;
}

load_module( 'chk-sum.amos', 'base.chk-sum.amos' );
load_module($ARG) for qw|
    viewer.init_code
    viewer.attach
    viewer.detach
    viewer.session.set-items
    viewer.session.show
    viewer.session.sort
    viewer.session.overlay
    viewer.session.action
    viewer.session.expire
    viewer.cmd.params
    viewer.cmd.reply
    viewer.cmd.attach
    viewer.cmd.detach
    viewer.cmd.list
    viewer.cmd.session.set-items
    viewer.cmd.session.show
    viewer.cmd.session.sort
    viewer.cmd.session.overlay
    viewer.cmd.session.action
    viewer.cmd.session.expire
    viewer.cmd.idle-arm
    viewer.cmd.idle-tick
    viewer.cmd.startup
    |;
## session.show stops the pan spring [ newer than these stubs ] ##
$code{'viewer.live.spring-start'}    //= sub {1};
$code{'viewer.snapshot.cleanup-arm'} //= sub {1};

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

{

    package Viewer::Command::Test::Canvas;
    sub new        { return bless { 'draws' => 0 }, shift }
    sub queue_draw { $_[0]->{'draws'}++ }

    package Viewer::Command::Test::Timer;
    sub new       { return bless { 'active' => 1 }, shift }
    sub is_active { return $_[0]->{'active'} }
    sub cancel    { $_[0]->{'active'} = 0 }
}

my ( @closed, @pushes, @parent_messages );
## the parent pushes state to its viewer child : no child in this test ##
$code{'viewer.parent.push-session'} = sub {
    push @pushes, $_[0];
    return 1;
};
$code{'viewer.parent.send'} = sub {
    push @parent_messages, [ $_[0], $_[1] ];
    return 1;
};
$code{'viewer.window.open'} = sub {
    my $id = shift;
    return { 'mode' => 'true', 'data' => $id };
};
$code{'viewer.window.close'} = sub {
    my $id = shift;
    push @closed, $id;
    delete $data{'viewer.sessions'}{$id}{'window'};
    return { 'mode' => 'true', 'data' => $id };
};

my ( @plugin_loads, @plugin_attaches );
$code{'base.load_plugins'} = sub {
    my $module = shift;
    push @plugin_loads, $module;
    return 1 if $module eq 'plugin.viewer.broken';
    $code{"$module.attach"} = sub {
        push @plugin_attaches, [ $module, $_[0] ];
        return { 'mode' => 'true', 'data' => 'ready' };
        }
        if $module eq 'plugin.viewer.good';
    return 0;
};

$code{'viewer.init_code'}->();
my $attach = $code{'viewer.cmd.attach'}->(
    {   'request' => {
            'name'    => 'native session',
            'route'   => 'client.action',
            'plugins' => [ 'good', 'broken' ],
        }
    }
);
my $id = $attach->{'data'};
ok( $attach->{'mode'} eq 'true'
        && $id =~ m|^[A-Z2-7]{7}$|
        && $data{'viewer.sessions'}{$id}{'name'} eq 'native session',
    'native attach arguments reach the unchanged session core'
);
ok( join( ',', @plugin_loads ) eq 'plugin.viewer.good,plugin.viewer.broken'
        && @plugin_attaches == 1
        && $plugin_attaches[0][1] eq $id
        && $data{'viewer.sessions'}{$id}{'plugin-status'}{'good'} eq 'ready'
        && $data{'viewer.sessions'}{$id}{'plugin-status'}{'broken'}
        =~ m|plugin load failed|,
    'one plugin failure does not detach the session or block another plugin'
);

my $second
    = $code{'viewer.cmd.attach'}->( { 'args' => 'second other.action' } )
    ->{'data'};
ok( $second =~ m|^[A-Z2-7]{7}$| && $second ne $id,
    'positional attach creates a second independent session'
);

my $items = [
    {   'path'    => '/images/first.png',
        'name'    => 'zulu',
        'score'   => 10,
        'metrics' => { 'blur' => 42.5 },
        'overlay' => [
            {   'rect'         => [ 1, 2, 30, 40 ],
                'label'        => 'face',
                'colour-class' => 'face',
            }
        ],
    },
    {   'path'    => '/images/second.png',
        'name'    => 'alpha',
        'score'   => 2,
        'overlay' => [],
    },
];
my $set = $code{'viewer.cmd.session.set-items'}
    ->( { 'args' => $id, 'data' => Dump($items) } );
my $set_data = Load( $set->{'data'} );
ok( $set->{'mode'} eq 'size'
        && @{$set_data} == 2
        && $set_data->[0]{'metrics'}{'blur'} == 42.5
        && $set_data->[0]{'overlay'}[0]{'rect'}[2] == 30,
    'multiline yaml set-items preserves native item and overlay fields'
);
my $invalid = $code{'viewer.cmd.session.set-items'}
    ->( { 'args' => $id, 'data' => '[ broken' } );
ok( $invalid->{'mode'} eq 'false'
        && @{ $data{'viewer.sessions'}{$id}{'items'} } == 2,
    'invalid yaml is refused without replacing current items'
);

my $direct = $code{'viewer.session.set-items'}->( $second, $items );
my $routed = $code{'viewer.cmd.session.set-items'}
    ->( { 'request' => { 'id' => $second, 'items' => $items } } );
my $routed_data = Load( $routed->{'data'} );
ok( $direct->{'mode'} eq 'true'
        && $routed->{'mode'} eq 'size'
        && $routed_data->[1]{'path'} eq $direct->{'data'}[1]{'path'}
        && $routed_data->[0]{'name'} eq $direct->{'data'}[0]{'name'},
    'in-process and routed calls return equivalent native item data'
);

my $shown = $code{'viewer.cmd.session.show'}->( { 'args' => "$id 99" } );
ok( Load( $shown->{'data'} )->{'index'} == 1
        && Load( $shown->{'data'} )->{'item'}{'path'} eq '/images/second.png',
    'routed show retains core index clamping and selected item data'
);
my $sorted = $code{'viewer.cmd.session.sort'}->( { 'args' => "$id score" } );
ok( join( ',', map { $ARG->{'path'} } @{ Load( $sorted->{'data'} ) } ) eq
        '/images/second.png,/images/first.png',
    'routed sort returns the core numeric item order'
);
my $overlay = $code{'viewer.cmd.session.overlay'}->(
    {   'args' => "$id 0",
        'data' => Dump( [
                {   'rect'  => [ 5, 6, 7, 8 ],
                    'label' => 'updated',
                    'score' => 0.75,
                }
            ]
        ),
    }
);
my $overlay_item = Load( $overlay->{'data'} );
ok( $overlay_item->{'overlay'}[0]{'label'} eq 'updated'
        && $overlay_item->{'name'} eq 'alpha',
    'routed overlay replaces only the selected item overlay'
);

my $action = $code{'viewer.cmd.session.action'}
    ->( { 'args' => "$id 0 tag-set review allow" } );
ok( $action->{'mode'} eq 'true'
        && $action->{'data'} eq "client.action $id 0 tag-set review allow",
    'routed action returns the same owning-client command line'
);
my $listed         = $code{'viewer.cmd.list'}->( {} );
my $sessions       = Load( $listed->{'data'} );
my ($listed_first) = grep { $ARG->{'id'} eq $id } @{$sessions};
ok( @{$sessions} == 2
        && $listed_first->{'item-count'} == 2
        && $listed_first->{'plugin-status'}{'good'} eq 'ready'
        && $listed->{'data'} !~ m{gtk-window|canvas},
    'list exposes two native session summaries without gtk objects'
);

my ( @timers, @interval_calls, @sent );
my $glib_loads = 0;
$code{ 'base.gtk.attempt' . '_load.glib_event' }
    = sub { $glib_loads++; return TRUE };
$code{'base.interval.next'} = sub {
    push @interval_calls, $_[0];
    return 13;
};
$code{'event.add_timer'} = sub {
    push @timers, $_[0];
    return Viewer::Command::Test::Timer->new;
};
$code{'protocol-7.command.send.local'} = sub {
    push @sent, $_[0];
    return 1;
};
my $startup       = $code{'viewer.cmd.startup'}->( {} );
my $startup_again = $code{'viewer.cmd.startup'}->( {} );
ok( $startup->{'mode'} eq 'true'
        && $startup_again->{'mode'} eq 'true'
        && @timers == 1
        && !exists $data{'viewer.window.action-hook'}
        && $interval_calls[0]{'type'} eq 'viewer-session-idle',
    'parent startup and a simulated reload '
        . 'keep one idle timer and no gtk hook'
);
ok( @pushes == 5
        && $parent_messages[0][0] eq 'session.update'
        && $parent_messages[0][1]{'param'}{'mode'} eq 'show'
        && $parent_messages[0][1]{'param'}{'index'} == 1,
    'session edits push replay state and selection updates to the child'
);
my $empty_sweep = $code{'viewer.cmd.session.expire'}->( {} );
ok( $empty_sweep->{'mode'} eq 'size'
        && @{ Load( $empty_sweep->{'data'} ) } == 0
        && keys %{ $data{'viewer.sessions'} } == 2,
    'explicit routed expiry returns a native empty list when nothing is idle'
);

$data{'viewer.sessions'}{$id}{'last-activity'} = 0;
$code{'viewer.cmd.idle-tick'}->();
ok( !exists $data{'viewer.sessions'}{$id}
        && exists $data{'viewer.sessions'}{$second}
        && join( ',', @closed ) eq $id
        && @timers == 2
        && $timers[-1]{'handler'} eq 'viewer.cmd.idle-tick',
    'idle tick closes only the expired session and rearms one timer'
);
my $detached = $code{'viewer.cmd.detach'}->( { 'args' => "  $second  " } );
ok( $detached->{'mode'} eq 'true' && !keys %{ $data{'viewer.sessions'} },
    'positional detach trims its session id and removes the remaining session'
);

my $zenka = read_text("$root/cfg/zenki/viewer/zenka.v7");
my $start = read_text("$root/cfg/zenki/viewer/start.cfg");
my $auth  = read_text("$root/cfg/zenki/cube/auth.zenki");
my $early = read_text("$root/cfg/zenki/viewer/subroutines.load-early");
ok( $zenka        =~ m|access\.cmd\.usr\.cube =.*session\.expire|s
        && $zenka =~ m|viewer-session-idle\.minutes = 13|
        && $zenka =~ m|\[viewer\.cmd\.startup\]|
        && $zenka =~ m|access\.cmd\.usr\.child =.*child-ready|s
        && $zenka =~ m|\[zenka\.loop\]|
        && $start =~ m|start\.on-demand\s+= 1|
        && $start =~ m|restart\.disabled\s+= 1|
        && $start =~ m|heartbeat\.disabled\s+= 1|
        && $auth  =~ m|^auth\.setup\.usr\.viewer\s+= :zenka:|m,
    'zenka access, on-demand settings, idle rhythm and cube auth are present'
);
ok( join(
        ',',
        grep { $early =~ m|^\Q$_\E$|m }
            qw|
            viewer.cmd.attach
            viewer.cmd.session.set-items
            viewer.cmd.session.show
            viewer.cmd.session.sort
            viewer.cmd.session.overlay
            viewer.cmd.session.expire
            viewer.cmd.detach
            viewer.cmd.list
            |
    ) eq join(
        ',', qw|
            viewer.cmd.attach
            viewer.cmd.session.set-items
            viewer.cmd.session.show
            viewer.cmd.session.sort
            viewer.cmd.session.overlay
            viewer.cmd.session.expire
            viewer.cmd.detach
            viewer.cmd.list
            |
    ),
    'the generated compile whitelist contains every public viewer command'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,,,,,,.,.,,,,,,,,,,,.,.,.,.,,,.,..,,..,,..,,..,,...,...,.,,,.,,,,,.,.,,,,.,,
#FKW65GSGRBGMLFCD6LCGKDTXEARZVNOKWXOTKFKQATHF2WRXBWYCR6TWLMSR3GXNAC6ULE7BGZXGW
#\\\|NDBTROYNEM6SLFV7I4B6CH7MOSZVY6TO6GQLTQQYBF6SW2UZLKZ \ / AMOS7 \ YOURUM ::
#\[7]FQLCI3RPK45HFGC6YOMOA7OGEW62JHQ47JZ3S3LXHUBBACB7DCBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
