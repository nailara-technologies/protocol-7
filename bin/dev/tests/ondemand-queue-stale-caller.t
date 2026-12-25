#!/usr/bin/env perl

## a caller that left while its on-demand zenka was starting must not      ##
## strand the callers queued behind it : the old drain ended on the first  ##
## gone caller ['last'], the rest stayed queued, and each later cold start ##
## shifted one stale entry and stranded the live caller silently           ##
## [ brief 67 ]. a gone zenka session fails the rest back                  ##

use v5.32;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use FindBin               qw| $RealBin |;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our %data;
our %code;
our $call;

sub load_module {
    my $name = shift;
    my $path = catfile( $root, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    my $cref = eval "sub {\n" . p7_syntax__translate($src) . "\n}";
    die "$name : $EVAL_ERROR" if $EVAL_ERROR or ref $cref ne qw| CODE |;
    $code{$name} = $cref;
}

package FakeTimer {
    sub new    { bless {}, shift }
    sub cancel { }
}

package main;

my @logs;
my %routes;    ## target cmd_id -> source [ sid, cmd_id ] ##
my $next_cmd_id = 70;
$code{'base.log'}                       = sub { };
$code{'base.logs'}                      = sub { push @logs, [@ARG] };
$code{'base.s_warn'}                    = sub { };
$code{'base.ntime'}                     = sub {1};
$code{'base.cnt_s'}                     = sub { $_[0] == 1 ? '' : 's' };
$code{'event.add_timer'}                = sub { FakeTimer->new };
$code{'base.zenki.ondemand_registered'} = sub { $_[0] eq 'shot' ? 1 : 0 };
$code{'protocol-7.command.send.local'}  = sub { };
$code{'base.sprint_t'}                  = sub {
    my ( $tid, $cid ) = @ARG;
    return $tid eq 'USMP72A'
        ? "${cid}FALSE ondemand zenka start-up error\n"
        : "${cid}FALSE $tid\n";
};
$code{'base.route.add'} = sub {
    my $p  = shift;
    my $id = ++$next_cmd_id;
    $routes{$id} = $p->{'source'};
    return { 'target' => { 'cmd_id' => $id } };
};

load_module($ARG) for qw|
    base.regex
    base.handler.command.route_to_target
    base.zenki.ondemand.handler.startup_reply
    |;

$data{'regex'}{'base'} = $code{'base.regex'}->();
$data{'user'}{'v7-zenki'}{'session'} = { 200 => 1 };

sub reset_state {
    %routes      = ();
    $next_cmd_id = 70;
    @logs        = ();
    $data{'zenki'}{'virtual'}
        = { 1 => { 'name' => 'shot', 'type' => 'ondemand', 'queue' => [] } };
    delete $data{'session'}{$ARG} for keys %{ $data{'session'} // {} };
    $data{'session'}{$ARG}
        = { 'mode' => 'client', 'buffer' => { 'output' => '' } }
        for 100, 101, 102, 300;
}

sub queue_call {
    my ( $sid, $cmd_id, $cmd, $args ) = @ARG;
    my $output = '';
    $code{'base.handler.command.route_to_target'}->(
        {   'session'      => $data{'session'}{$sid},
            'id'           => $sid,
            'user'         => 'unix-user',
            'cmd'          => "shot.$cmd",
            'cmd_id'       => $cmd_id,
            'cmd_id_str'   => "($cmd_id)",
            'cmd_usr_str'  => "shot.$cmd",
            'call_args'    => { 'args' => $args },
            'args_orig'    => $args,
            'command_mode' => 1,
            'output'       => \$output
        }
    );
    delete $data{'zenki'}{'virtual'}{1}{'starting'};    ## each a new start ##
    return $output;
}

sub online {
    $code{'base.zenki.ondemand.handler.startup_reply'}->(
        {   'params'    => { 'v_id' => 1 },
            'cmd'       => 'TRUE',
            'call_args' => { 'args' => q|zenka 'shot' is online [300]| }
        }
    );
}

## the zenka answers : a reply to target cmd_id goes to its source ##
sub zenka_reply {
    my ( $target_cmd_id, $line ) = @ARG;
    my $src = $routes{$target_cmd_id} // return FALSE;
    my $str = $src->{'cmd_id'} > 0 ? "($src->{'cmd_id'})" : '';
    $data{'session'}{ $src->{'sid'} }{'buffer'}{'output'} .= "$str$line\n";
    return TRUE;
}

##[ two gone callers ahead of a live one ]####################################

reset_state();
queue_call( 100, 11, 'capture-to-disk', undef );
queue_call( 101, 12, 'capture-to-disk', undef );
queue_call( 102, 13, 'capture-to-disk', undef );
delete $data{'session'}{$ARG} for 100, 101;    ## timed out during start ##
online();
is( $data{'session'}{300}{'buffer'}{'output'},
    "(71)capture-to-disk\n",
    'live caller behind two gone callers is replayed' );
is( scalar @{ $data{'zenki'}{'virtual'}{1}{'queue'} }, 0, 'queue drained' );
ok( ( grep { $_->[1] =~ m|gone before replay| and $_->[3] == 2 } @logs ),
    'gone callers are counted in a log line' );

##[ stale leftover from an earlier start + a new caller ]#####################

reset_state();
push @{ $data{'zenki'}{'virtual'}{1}{'queue'} },
    {
    'source_id'  => 999,
    'src_cmd_id' => 5,
    'cmd_str'    => 'capture-to-disk',
    'cmd_args'   => undef
    };
queue_call( 102, 21, 'capture-to-disk', undef );
online();
is( $data{'session'}{300}{'buffer'}{'output'},
    "(71)capture-to-disk\n",
    'a new caller behind a stale leftover is replayed' );

##[ plain and deferred replies reach the caller ]#############################

## the cube cannot tell the two apart : a deferred reply is only a later ##
## line on the same route. both must find their caller                   ##
reset_state();
queue_call( 101, 31, 'name',            undef );
queue_call( 102, 32, 'capture-to-disk', undef );
online();
is( $data{'session'}{300}{'buffer'}{'output'},
    "(71)name\n(72)capture-to-disk\n",
    'plain and deferred command both replayed in order'
);
ok( zenka_reply( 71, 'TRUE shot' ), 'plain reply routed at once' );
is( $data{'session'}{101}{'buffer'}{'output'},
    "(31)TRUE shot\n",
    'plain reply reaches its caller'
);
ok( zenka_reply( 72, 'TRUE /var/shot.png' ), 'deferred reply routed later' );
is( $data{'session'}{102}{'buffer'}{'output'},
    "(32)TRUE /var/shot.png\n",
    'deferred reply reaches its caller'
);

##[ zenka session gone before the replay ]####################################

reset_state();
queue_call( 101, 41, 'capture-to-disk', undef );
queue_call( 102, 42, 'capture-to-disk', undef );
delete $data{'session'}{300};
online();
is( $data{'session'}{101}{'buffer'}{'output'},
    "(41)FALSE ondemand zenka start-up error\n",
    'first caller gets a FALSE reply when the zenka is gone'
);
is( $data{'session'}{102}{'buffer'}{'output'},
    "(42)FALSE ondemand zenka start-up error\n",
    'second caller gets a FALSE reply too'
);
is( scalar @{ $data{'zenki'}{'virtual'}{1}{'queue'} },
    0, 'nothing left queued' );

done_testing();

#,,.,,,,,,,,.,..,,.,.,.,,,...,,,,,,,.,.,,,.,,,..,,...,...,,..,,..,,,,,...,,..,
#PS42IYLOJI4GOFI6YJEJAFGCRVPBOGS3N2W7EUBTXAV3XYBU3KP3P76HNJNPIYN4KAI3SQ2LA3SLU
#\\\|KCILQN2FJ6GGVCX5XL4KQVBJL44EREYFG5JHDA3OIDNKYVHXXS7 \ / AMOS7 \ YOURUM ::
#\[7]BAETLPGVTHEPGFGLAXEYR4PV2X4LBZC3BB4DD4XRG6G23MCITUBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
