#!/usr/bin/env perl

## links that external tells of, and the host packet of discover ##

use v5.32;
use strict;
use warnings;
use English;
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;

BEGIN {
    my $root
        = abs_path(
        File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir )
        );
    $main::root_path = $root;
    unshift @INC, File::Spec->catdir( $root, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use constant { TRUE => 5, FALSE => 0 };

our ( %data, %code );
my ( $checks, $failed, $ids, @timers, @sent ) = ( 0, 0, 100 );

sub ok {
    my ( $condition, $label ) = @ARG;
    $checks++;
    $failed++ if not $condition;
    say $condition ? "ok   : $label" : "FAIL : $label";
    return;
}

sub source {
    my $name = shift;
    open my $fh, '<:raw', "$main::root_path/src/$name"
        or die "cannot read $name : $OS_ERROR";
    local $RS = undef;
    return <$fh>;
}
foreach my $name (
    qw| nodes.cmd.link-status nodes.callback.link_silent link.report |) {
    my $source = source($name);
    $source = "my \$call = shift;\n$source" if $name =~ m|\.cmd\.|;
    $code{$name} = eval 'sub { ' . p7_syntax__translate($source) . "\n}"
        or die "$name compile : $EVAL_ERROR";
}
$code{'base.gen_id'}           = sub { ++$ids };
$code{'base.logs'}             = sub { };
$code{'event.add_timer'}       = sub { push @timers, shift; undef };
$code{'zenka.push'}            = sub { push @sent,   shift };
$data{'nodes'}{'remote-nodes'} = {};

my $tell = sub {
    $code{'nodes.cmd.link-status'}->( { 'args' => shift } )->{'mode'};
};
my $node = sub { ( values $data{'nodes'}{'remote-nodes'}->%* )[0] };

## what external sends is what nodes understands ##
$data{'external'}{'links'} = {
    'host-a' => {
        'supervised' => TRUE,
        'host'       => 'host-a.example',
        'port'       => 42,
        'transport'  => 'ssh-w'
    },
    'by-hand' => {}
};
$code{'link.report'}->( 'by-hand', 'up' );
ok( !@sent, 'a link by hand is not told' );
$code{'link.report'}->( 'host-a', 'up' );
ok( @sent == 1 && $sent[0]{'command'} eq 'nodes.link-status',
    'a link that is up is told to nodes' );
ok( $tell->( $sent[0]{'args'}{'args'} ) eq 'true',
    'nodes understands the report' );
ok( $node->()->{'link'} eq 'up'
        && $node->()->{'pinning_status'} eq 'pinned'
        && $node->()->{'node_port'} == 42,
    'the node is known with its link'
);

my $since = $node->()->{'since'} = 5;
$tell->( $sent[0]{'args'}{'args'} );
ok( $node->()->{'since'} == 5 && keys $data{'nodes'}{'remote-nodes'}->%* == 1,
    'told again : the same node, for as long as before'
);

package Event {
    sub w    { $_[0] }
    sub data { $_[0]{'data'} }
}
$code{'nodes.callback.link_silent'}
    ->( bless { 'data' => $timers[-1]{'data'} }, 'Event' );
ok( $node->()->{'link'} eq 'silent', 'nothing told : silent, not down' );
$code{'link.report'}->( 'host-a', 'down' );
$tell->( $sent[-1]{'args'}{'args'} );
ok( $node->()->{'link'} eq 'down', 'down is told too' );
ok( $tell->('down host-b b 42 ssh-w') eq 'true'
        && keys $data{'nodes'}{'remote-nodes'}->%* == 1,
    'down of an unknown one makes no entry'
);
ok( $tell->('up host-b b 42') eq 'false'
        && $tell->('up host-b b 42 ssh-w more') eq 'false'
        && $tell->('maybe host-b b 42 ssh-w') eq 'false',
    'anything else is refused'
);

## a host packet, the names of its network cards as they come ##
my ($pattern)
    = source('discover.process_host_packet')
    =~ m{packet_payload !~ (m\|.*?\\n\|);}s;
foreach my $card (qw| wlp2s0 rni-000 eth0.13 |) {
    my $packet
        = "HOST[ host-a ] {\n"
        . ' ' x 19
        . "192.0.2.13  02:00:00:00:00:0d  <$card>\n"
        . ' ' x 13 . "}\n";
    ok( scalar eval "\$packet =~ $pattern", "the card $card is understood" );
}

say "$checks checks, $failed failed";
exit( $failed ? 1 : 0 );

#,,,,,,..,,,,,,..,.,,,..,,.,.,,..,,,.,.,.,..,,..,,...,..,,...,.,,,.,,,,.,,..,,
#QQW3NMAHZMQDRXUSO3UTXUBVPW4357MOYJNZAU5QN2CSISCOJKHJLAQKEGYJPCIPMCERXSCRE3ZBM
#\\\|A4Z6ELXLS3B7NSQ6RUUNKWWGHWFFGLZF6NR2HO4G4MA6Q5E6LSY \ / AMOS7 \ YOURUM ::
#\[7]CKLSAYMILVCYCB7UOEMBLWERQ62QK72YKPLWZNKCC2LZIQK22ABY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
