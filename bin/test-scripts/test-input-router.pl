#!/usr/bin/env perl

use v5.32;
use strict;
use warnings;
use English;

use FindBin qw| $RealBin |;
use Test::More;

use lib "$RealBin/../../data/lib-path/pm";
use AMOS7::InputRouter;
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

our ( %data, %code );

use constant TRUE  => 5;
use constant FALSE => 0;

sub links {
    return [
        {   'source_host'     => 'host-a',
            'target_host'     => 'host-b',
            'source_edge'     => 'right',
            'target_edge'     => 'left',
            'source_width'    => 1366,
            'target_width'    => 1366,
            'source_interval' => [ 0, 767 ],
            'target_interval' => [ 0, 767 ],
            'entry_offset'    => 0,
            'pointer_ratio'   => 1,
            'layout_rev'      => 1,
            'reverse'         => 'ba',
        },
        {   'source_host'     => 'host-b',
            'target_host'     => 'host-a',
            'source_edge'     => 'left',
            'target_edge'     => 'right',
            'source_width'    => 1366,
            'target_width'    => 1366,
            'source_interval' => [ 0, 767 ],
            'target_interval' => [ 0, 767 ],
            'entry_offset'    => 0,
            'pointer_ratio'   => 1,
            'layout_rev'      => 1,
            'reverse'         => 'ab',
        },
    ];
}

sub backend {
    my $log = [];
    my $x   = {
        'grab'        => sub { push @$log, [ 'grab',   TRUE ]; return TRUE },
        'ungrab'      => sub { push @$log, [ 'ungrab', TRUE ] },
        'hide_cursor' => sub { push @$log, [ 'hide',   TRUE ] },
        'show_cursor' => sub { push @$log, [ 'show',   TRUE ] },
        'warp'        => sub { push @$log, [ 'warp',   @ARG ] },
        'marker'      => sub { push @$log, [ 'marker', @ARG ] },
        'inject_key'  => sub { push @$log, [ 'key',    @ARG ] },
        'inject_button' => sub { push @$log, [ 'button', @ARG ] },
        'inject_motion' => sub { push @$log, [ 'motion', @ARG ] },
    };
    return ( $x, $log );
}

my $entry = AMOS7::InputRouter->map_entry( links()->[0], 313 );
is_deeply $entry, { 'x' => 0, 'y' => 313 },
    'right-to-left entry preserves the contact offset without a jump';
my $return_entry = AMOS7::InputRouter->map_entry( links()->[1], 313 );
is_deeply $return_entry, { 'x' => 1365, 'y' => 313 },
    'return entry lands on the saved right-edge coordinate';

sub pair {
    my ( $a_backend, $a_log ) = backend;
    my ( $b_backend, $b_log ) = backend;
    my @wire;
    my $source = AMOS7::InputRouter->new(
        {   'local_host'         => 'host-a',
            'peer_host'          => 'host-b',
            'controller'         => TRUE,
            'links'              => links(),
            'backend'            => $a_backend,
            'send'               => sub { push @wire, shift },
            'epoch_seed'         => 'stub',
            'local_input_policy' => 'revoke',
        }
    );
    my $target = AMOS7::InputRouter->new(
        {   'local_host'         => 'host-b',
            'peer_host'          => 'host-a',
            'controller'         => FALSE,
            'links'              => links(),
            'backend'            => $b_backend,
            'epoch_seed'         => 'stub',
            'local_input_policy' => 'revoke',
        }
    );
    my $pump = sub {
        my $frames = 0;
        while (@wire) {
            my $frame = shift @wire;
            my $reply = $target->receive_frame($frame);
            $source->source_reply($reply);
            $frames++;
            die 'stub control pump did not settle' if $frames > 1000;
        }
        return $frames;
    };
    return ( $source, $target, $a_log, $b_log, \@wire, $pump );
}

sub activate {
    my ( $source, $pump, $shift ) = @ARG;
    my @events;
    push @events,
        { 'type' => 'key', 'key' => 'Shift_L', 'pressed' => 1, 'time' => 1 }
        if $shift;
    push @events,
        { 'type' => 'motion', 'x' => 1365, 'y' => 313, 'dx' => 1, 'dy' => 0 };
    $source->capture_batch(@events);
    $pump->();
}

{
    my ( $source, $target, $a_log, $b_log, $wire, $pump ) = pair;
    activate( $source, $pump, TRUE );
    is $source->state, 'remote-active',
        'release-and-neutral activates the source';
    is $target->state, 'remote-active', 'target acknowledges remote-active';
    is_deeply [ grep { $ARG->[0] eq 'key' && $ARG->[1] eq 'Shift_L' }
            @$b_log ],
        [ [ 'key', 'Shift_L', TRUE ] ],
        'held modifier crosses once without target-side repeated presses';

    $source->capture_batch(
        { 'type' => 'key', 'key' => 'a', 'pressed' => 1, 'time' => 13 },
        { 'type' => 'key', 'key' => 'a', 'pressed' => 0, 'time' => 13 },
        { 'type' => 'key', 'key' => 'a', 'pressed' => 1, 'time' => 13 },
    );
    $pump->();
    is scalar( grep { $ARG->[0] eq 'key' && $ARG->[1] eq 'a' } @$b_log ), 1,
        'source auto-repeat pair collapses and target owns key repeat';

    $source->capture_batch(
        { 'type' => 'button', 'button' => 1, 'pressed' => 1 },
        {   'type' => 'motion',
            'x'    => 1365,
            'y'    => 313,
            'dx'   => 0.5,
            'dy'   => 0
        },
        {   'type' => 'motion',
            'x'    => 1365,
            'y'    => 313,
            'dx'   => 0.5,
            'dy'   => 0
        },
        { 'type' => 'button', 'button' => 4,         'pressed' => 1 },
        { 'type' => 'button', 'button' => 4,         'pressed' => 0 },
        { 'type' => 'button', 'button' => 1,         'pressed' => 0 },
        { 'type' => 'key',    'key'    => 'a',       'pressed' => 0 },
        { 'type' => 'key',    'key'    => 'Shift_L', 'pressed' => 0 },
    );
    $pump->();
    is_deeply [ grep { $ARG->[0] eq 'motion' } @$b_log ],
        [ [ 'motion', 512, 0 ], [ 'motion', 512, 0 ] ],
        'adjacent fixed-point motion retains both fractional contributions';
    is_deeply [ grep { $ARG->[0] eq 'button' } @$b_log ],
        [
        [ 'button', 1, TRUE ],
        [ 'button', 4, TRUE ],
        [ 'button', 4, FALSE ],
        [ 'button', 1, FALSE ]
        ],
        'drag and wheel transitions retain exact order';
    is_deeply [ grep { $ARG->[0] eq 'key' && $ARG->[1] eq 'Shift_L' }
            @$b_log ],
        [ [ 'key', 'Shift_L', TRUE ], [ 'key', 'Shift_L', FALSE ] ],
        'modifier ledger reconciles release after the crossing';

    $source->capture_batch(
        {   'type' => 'motion',
            'x'    => 1365,
            'y'    => 313,
            'dx'   => -1,
            'dy'   => 0
        },
    );
    $pump->();
    is $source->state, 'idle', 'configured return releases the source grab';
    is $target->state, 'idle', 'configured return empties the target epoch';
    ok( ( scalar grep { $ARG->[0] eq 'ungrab' } @$a_log ),
        'return ungrabs local input' );
}

{
    my ( $source, $target, $a_log, $b_log, $wire, $pump ) = pair;
    activate( $source, $pump, FALSE );
    $source->capture_batch(
        { 'type' => 'key',    'key'    => 'a', 'pressed' => 1 },
        { 'type' => 'button', 'button' => 1,   'pressed' => 1 },
    );
    $pump->();
    $target->link_loss;
    $source->link_loss;
    is_deeply [ grep { $ARG->[0] eq 'key' && $ARG->[1] eq 'a' && !$ARG->[2] }
            @$b_log ],
        [ [ 'key', 'a', FALSE ] ], 'link loss releases the injected key';
    is_deeply [ grep { $ARG->[0] eq 'button' && !$ARG->[2] } @$b_log ],
        [ [ 'button', 1, FALSE ] ],
        'link loss releases the injected drag button';
    ok( ( scalar grep { $ARG->[0] eq 'ungrab' } @$a_log ),
        'source link loss releases grabs' );

    my $old = {
        'kind'    => 'key',
        'epoch'   => 'host-a-stub-1',
        'seq'     => 2,
        'source'  => 'host-a',
        'target'  => 'host-b',
        'key'     => 'b',
        'pressed' => 1,
    };
    my $before = scalar @$b_log;
    is $target->receive_frame($old)->{'status'}, 'stale',
        'old epoch is refused after reconnect cleanup';
    is scalar @$b_log, $before, 'refused replay injects nothing';
}

{
    my ( $source, $target, $a_log, $b_log, $wire, $pump ) = pair;
    activate( $source, $pump, FALSE );
    $source->capture_batch(
        { 'type' => 'key', 'key' => 'a', 'pressed' => 1 } );
    $pump->();
    my $replay = {
        'kind'    => 'key',
        'epoch'   => $target->epoch,
        'seq'     => 2,
        'source'  => 'host-a',
        'target'  => 'host-b',
        'key'     => 'a',
        'pressed' => 1,
    };
    my $before = scalar @$b_log;
    is $target->receive_frame($replay)->{'status'}, 'stale',
        'same-epoch sequence replay is refused';
    is scalar @$b_log, $before, 'replay refusal does not repeat a key press';
}

{
    my ( $source, $target, $a_log, $b_log, $wire, $pump ) = pair;
    activate( $source, $pump, FALSE );
    $source->capture_batch(
        { 'type' => 'key', 'key' => 'a',           'pressed' => 1 },
        { 'type' => 'key', 'key' => 'Scroll_Lock', 'pressed' => 1 },
    );
    ok( ( scalar grep { $ARG->[0] eq 'ungrab' } @$a_log ),
        'source take-back works before the peer replies'
    );
    $pump->();
    is $target->state, 'idle',
        'source take-back releases the target when linked';

    $source->capture_batch(
        { 'type' => 'key', 'key' => 'a',           'pressed' => 0 },
        { 'type' => 'key', 'key' => 'Scroll_Lock', 'pressed' => 0 },
    );
    activate( $source, $pump, FALSE );
    is $target->state, 'remote-active',
        'a new epoch accepts fresh reply sequence numbers';
    $source->capture_batch(
        { 'type' => 'key', 'key' => 'a', 'pressed' => 1 } );
    $pump->();
    $target->capture_batch(
        {   'type'      => 'key',
            'key'       => 'Scroll_Lock',
            'pressed'   => 1,
            'synthetic' => 0
        },
    );
    ok $target->held_off, 'target take-back revokes immediately';
    is_deeply [ grep { $ARG->[0] eq 'key' && $ARG->[1] eq 'a' && !$ARG->[2] }
            @$b_log ],
        [ [ 'key', 'a', FALSE ], [ 'key', 'a', FALSE ] ],
        'target take-back releases every injected key';

    for my $epoch (qw| host-a-stub-20 host-a-stub-21 |) {
        my $attempt = {
            'kind'      => 'enter',
            'epoch'     => $epoch,
            'seq'       => 0,
            'source'    => 'host-a',
            'target'    => 'host-b',
            'entry_x'   => 0,
            'entry_y'   => 0,
            'modifiers' => '',
            'neutral'   => 1,
        };
        is $target->receive_frame($attempt)->{'status'}, 'held-off',
            "$epoch remains held off after a retry";
    }
    $target->grant_local;
    my $granted = {
        'kind'      => 'enter',
        'epoch'     => 'host-a-stub-22',
        'seq'       => 0,
        'source'    => 'host-a',
        'target'    => 'host-b',
        'entry_x'   => 0,
        'entry_y'   => 0,
        'modifiers' => '',
        'neutral'   => 1,
    };
    is $target->receive_frame($granted)->{'status'}, 'ready',
        'only deliberate grant ends held-off state';
}

{
    my ( $source, $target, $a_log, $b_log, $wire, $pump ) = pair;
    activate( $source, $pump, FALSE );
    $source->capture_batch(
        { 'type' => 'key',    'key'    => 'a', 'pressed' => 1 },
        { 'type' => 'button', 'button' => 1,   'pressed' => 1 },
    );
    $pump->();
    $target->safety_timeout;
    is_deeply [ grep { $ARG->[0] eq 'key' && !$ARG->[2] } @$b_log ],
        [ [ 'key', 'a', FALSE ] ], '777 ms safety path releases held keys';
    is_deeply [ grep { $ARG->[0] eq 'button' && !$ARG->[2] } @$b_log ],
        [ [ 'button', 1, FALSE ] ],
        '777 ms safety path releases held buttons';
}

{
    my ( $source, $target, $a_log, $b_log, $wire, $pump ) = pair;
    activate( $source, $pump, FALSE );
    $source->capture_batch(
        { 'type' => 'key', 'key' => 'a', 'pressed' => 1 } );
    $pump->();
    my $saved = $target->export_state;
    my ( $replacement_backend, $replacement_log ) = backend;
    my $replacement = AMOS7::InputRouter->new(
        {   'local_host' => 'host-b',
            'peer_host'  => 'host-a',
            'links'      => links(),
            'backend'    => $replacement_backend,
        }
    );
    $replacement->restore_state($saved);
    is_deeply [ grep { $ARG->[0] eq 'key' && !$ARG->[2] } @$replacement_log ],
        [ [ 'key', 'a', FALSE ] ],
        'replacement injector releases the persisted ledger';
}

{
    my ( $source, $target, $a_log, $b_log, $wire, $pump ) = pair;
    $source->capture_batch(
        { 'type' => 'motion', 'x' => 1365, 'y' => 313, 'dx' => 1, 'dy' => 0 },
        { 'type' => 'key',    'key' => 'a', 'pressed' => 1 },
    );
    $pump->();
    is $source->state, 'crossing',
        'a key pressed during entry delays activation';
    is scalar @$wire, 0, 'no activate frame is sent before physical neutral';
    $source->capture_batch(
        { 'type' => 'key', 'key' => 'a', 'pressed' => 0 } );
    $pump->();
    is $source->state, 'remote-active',
        'real release completes the neutral handshake';
    ok( !( scalar grep { $ARG->[0] eq 'key' && $ARG->[1] eq 'a' } @$b_log ),
        'a key held across the entry is suppressed until its next new press'
    );
}

{
    my ( $source, $target, $a_log, $b_log, $wire, $pump ) = pair;
    activate( $source, $pump, FALSE );
    $source->capture_batch(
        { 'type' => 'key', 'key' => 'a', 'pressed' => 1 } );
    $pump->();
    $target->capture_batch(
        {   'type'      => 'motion',
            'x'         => 40,
            'y'         => 40,
            'dx'        => 1,
            'dy'        => 0,
            'synthetic' => 0
        },
    );
    ok $target->held_off,
        'deliberate controlled-host motion revokes by default';
    is_deeply [ grep { $ARG->[0] eq 'key' && !$ARG->[2] } @$b_log ],
        [ [ 'key', 'a', FALSE ] ],
        'deliberate local input releases the ledger';
    $target->capture_batch(
        {   'type'      => 'motion',
            'x'         => 41,
            'y'         => 40,
            'dx'        => 1,
            'dy'        => 0,
            'synthetic' => 1
        },
    );
    ok $target->held_off,
        'injected XTEST motion cannot revoke or re-grant itself';
}

{
    my ( $source, $target, $a_log, $b_log, $wire, $pump ) = pair;
    activate( $source, $pump, FALSE );
    $source->capture_batch(
        { 'type' => 'key', 'key' => 'a', 'pressed' => 1 } );
    $pump->();
    my $malformed = {
        'kind'   => 'motion',
        'epoch'  => $target->epoch,
        'seq'    => 3,
        'source' => 'host-a',
        'target' => 'host-b',
        'dx'     => 'bad',
        'dy'     => 0,
    };
    is $target->receive_frame($malformed)->{'status'}, 'fenced',
        'malformed motion fences the epoch';
    is_deeply [ grep { $ARG->[0] eq 'key' && !$ARG->[2] } @$b_log ],
        [ [ 'key', 'a', FALSE ] ],
        'malformed motion releases the ledger immediately';
}

{
    for my $name (
        qw| input-router.start input-router.cmd.status
        input-router.backend.open |
    ) {
        my $path = "$RealBin/../../src/$name";
        open my $fh, '<', $path or die "cannot read $path";
        local $RS = undef;
        my $source = <$fh>;
        $code{$name} = eval 'sub { ' . p7_syntax__translate($source) . "\n }"
            or die "$name compile : $EVAL_ERROR";
    }

    my $backend_open = $code{'input-router.backend.open'};
    $data{'input-router'}{'init-state'} = 'starting';
    $code{'input-router.backend.open'} = sub {FALSE};
    ok !$code{'input-router.start'}->(), 'backend failure fails startup';
    is $data{'input-router'}{'init-state'}, 'failed',
        'failed core is recorded for status and restart handling';
    my $status = $code{'input-router.cmd.status'}->();
    is $status->{'mode'}, 'false', 'failed core status is unsuccessful';
    like $status->{'data'}, qr{^state=failed}, 'status names the failed core';

    $code{'base.log'}              = sub {TRUE};
    $code{'base.get_homedir'}      = sub {'/tmp'};
    $code{'base.perlmod.autoload'} = sub {TRUE};
    {
        no warnings qw| once redefine |;
        local *AMOS7::InputRouter::X11::attach = sub { die 'attach failed' };
        ok !$backend_open->(), 'X11 attach exception becomes a failed open';
    }

    my $cfg_path = "$RealBin/../../cfg/zenki/input-router/zenka.v7";
    open my $cfg_fh, '<', $cfg_path or die "cannot read $cfg_path";
    local $RS = undef;
    my $cfg = <$cfg_fh>;
    like $cfg,
        qr{\[input-router\.start\] or \[protocol-7\.command\.send\.local:'cube\.v7-zenki\.restart_own-zenka'\]},
        'failed startup requests the established own-zenka restart';
}

{
    ## a missing link host record is a peer config gap : no fence, one log ##
    my $name = 'input-router.link.open';
    my $path = "$RealBin/../../src/$name";
    open my $fh, '<', $path or die "cannot read $path";
    local $RS = undef;
    my $source = <$fh>;
    close $fh;
    $code{$name} = eval 'sub { ' . p7_syntax__translate($source) . "\n }"
        or die "$name compile : $EVAL_ERROR";

    my ( @logs, @armed, @downs );
    no warnings qw| once redefine |;
    local $code{'base.logs'}
        = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
    local $code{'link.records.list'}      = sub { [] };
    local $code{'input-router.timer.arm'} = sub { push @armed, shift; TRUE };
    local $code{'input-router.link.retry_down'} = sub { push @downs, [@ARG] };
    $data{'input-router'}{'cfg'}{'local-host'}     = 'host-a';
    $data{'input-router'}{'cfg'}{'link-initiator'} = 'host-a';
    $data{'input-router'}{'cfg'}{'peer-host'}      = 'host-b';
    delete $data{'input-router'}{'link'};
    ok !$code{$name}->(), 'missing host record does not open a link';
    ok !$code{$name}->(), 'second attempt still without a record';
    is scalar(@downs), 0, 'missing host record never fences local input';
    is scalar( grep {m{no link host record for host-b}} @logs ), 1,
        'missing host record is reported once';
    is scalar(@armed),    2, 'the retry rhythm keeps looking for the record';
    is $armed[0]{'type'}, 'input-link-retry', 'retry uses the named rhythm';

    ## X11 backend : cursor flag and a non-exiting error handler ##
    my $x11_path = "$RealBin/../../data/lib-path/pm/AMOS7/InputRouter/X11.pm";
    open my $x_fh, '<', $x11_path or die "cannot read $x11_path";
    my $x11 = <$x_fh>;
    close $x_fh;
    my ($c_part) = $x11 =~ m|__DATA__\n(.*?)^#,[,.]{60,}|ms;
    like $c_part, qr{XSetErrorHandler\(p7ir_x_error\)},
        'X11 installs its own error handler';
    like $c_part,
        qr{if \(!p7ir_cursor_hidden\)\s+return;\s+XFixesShowCursor},
        'show cursor only when hidden';
    like $c_part, qr{if \(p7ir_cursor_hidden\)\s+return;\s+XFixesHideCursor},
        'hide cursor only when shown';
    like $c_part, qr{SV \*p7ir_last_error\(\)},
        'the perl side can read the last X error';
}

done_testing;

#,,,.,,,.,..,,...,.,,,,..,.,,,,,.,,..,.,,,..,,..,,...,...,,,.,.,.,,,.,.,.,,..,
#EZXDOQKFZU635PAFKIRI4IKSMQDC2CLPHPYJTIVVOBNWC4JMP4ELLXT46MJZ62EVT5DUMOJXYV3OE
#\\\|M6HRSZQPNKW527KE3L3SUEBHG7BMB7OPA4WOABEACRS65CY74VO \ / AMOS7 \ YOURUM ::
#\[7]64EUKRCDFMTECF6VUX34DSIEJF3GIE4I4WJL7IEQ43FOBJUTVIBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
