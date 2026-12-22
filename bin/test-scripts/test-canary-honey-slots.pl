#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use File::Temp  qw| tempdir |;
use FindBin     qw| $RealBin |;
use Cwd         qw| abs_path |;
use Time::HiRes ();
use Socket      qw| AF_UNIX SOCK_STREAM PF_UNSPEC |;
use POSIX       qw| WNOHANG |;

## canary phase 1 : cred-mesh honey slots on C4. the real modules of the
## canary layer and of cred-mesh run over the real key holder child
## [ a forked process on a socketpair ], a real private store on a temp dir
## [ real modes, real links ], the real base.interval.next. stubs : the cube
## [ route-send ], the timers [ fired by hand ], the clock [ moved by hand ].
## what only a live zenka shows : see the report

use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up = File::Spec->updir;
    $main::root_path = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    unshift @INC,
        File::Spec->catdir( $main::root_path, qw| data lib-path pm | );
}
use bytes;
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use AMOS7::B32                ();
use AMOS7::13                 ();
use AMOS7::Twofish            ();
use Crypt::Misc               ();
use Crypt::Curve25519         ();
use Crypt::Ed25519            ();
use Crypt::PRNG::Fortuna      ();
use Digest::BMW               ();
use YAML::XS                  ();
use IO::AIO                   ();

*main::encode_b32r = \&AMOS7::B32::encode_b32r;
*main::decode_b32r = \&AMOS7::B32::decode_b32r;

our ( %data, %code, $ARG, @ARG, $call );
my ( $checks, $failed ) = ( 0, 0 );

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $checks++;
    $failed++ if not $cond;
    say $cond ? "ok   : $label" : "FAIL : $label";
}

sub slurp_src {
    my $path = File::Spec->catfile( $main::root_path, @ARG );
    open( my $fh, '<:encoding(UTF-8)', $path ) or die "cannot read $path";
    local $RS = undef;
    return scalar <$fh>;
}

sub slurp_raw {
    return '' if not -f $ARG[0];
    open( my $fh, '<:raw', $ARG[0] ) or return '';
    local $RS = undef;
    return scalar(<$fh>) // '';
}

## the real modules ##
my @names = (
    qw| base.interval.next base.interval.rhythm.non-linear
        base.chk-sum.bmw.512.B32 base.base32.encode
        cred-mesh.resolve cred-mesh.rotate cred-mesh.register
        cred-mesh.consumer_check cred-mesh.store.local cred-mesh.encrypt
        cred-mesh.decrypt cred-mesh.key_holder.child
        cred-mesh.key_holder.parent cred-mesh.util.key_holder.start_child
        cred-mesh.util.key_holder.subkeys cred-mesh.util.key_holder.seal
        cred-mesh.util.key_holder.open cred-mesh.util.key_holder.check
        cred-mesh.util.key_holder.encrypt cred-mesh.util.key_holder.decrypt
        cred-mesh.util.key_holder.sign cred-mesh.util.legacy_consumers
        cred-mesh.cmd.resolve cred-mesh.cmd.grant cred-mesh.cmd.presence-gone
        cred-mesh.cmd.presence-present cred-mesh.cmd.canary-place
        cred-mesh.cmd.canary-test-hit cred-mesh.cmd.canary-retire
        cred-mesh.cmd.canary-rotate cred-mesh.cmd.canary-verify
        cred-mesh.util.complete_approval notify.cmd.cue |
);
{
    opendir( my $dh, File::Spec->catdir( $main::root_path, 'src' ) ) or die;
    push @names, sort grep {m{\Acanary\.}} readdir $dh;
}
foreach my $name (@names) {
    my $src = slurp_src( 'src', $name );
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;
    $code{$name}
        = eval "no bytes; use File::stat; use open qw| "
        . ":encoding(UTF-8) |; sub {\n# line 1 \"$name\"\n"
        . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
}

## stubs : what the zenka runtime gives ##
my $zdir  = tempdir( CLEANUP => 1 );
my $base  = tempdir( CLEANUP => 1 );
my $priv  = "$base/canary-private";
my $clock = 1_900_000_000;            ## unix seconds, moved by hand ##
my $ntime = sub { ( $clock - 1_023_228_000 ) * 4200 };
my ( @logs, @warns, @sent, @timers, $route_die, $timer_die );
my $fortuna = Crypt::PRNG::Fortuna->new;

$code{'base.logs'} = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
$code{'base.log'}  = $code{'base.logs'};
$code{'base.s_warn'}
    = sub { push @warns, sprintf $ARG[0], @ARG[ 1 .. $#ARG ] };
$code{'base.ntime'}     = sub { $ntime->() };
$code{'base.ntime.b32'} = sub { encode_b32r( sprintf '%d', $ntime->() ) };
$code{'base.ntime_BASE32_to_numerical'} = sub { decode_b32r( $ARG[0] ) };
$code{'base.time'}                      = sub { Time::HiRes::time() };
$code{'base.perlmod.load'}              = sub { eval "require $ARG[0]; 1" };
$code{'base.perlmod.loaded'}            = sub {
    ( my $f = "$ARG[0].pm" ) =~ s|::|/|g;
    exists $INC{$f};
};
$code{'base.prng.bytes'} = sub { $fortuna->bytes( $ARG[0] ) };
$code{'base.fork'}       = sub {
    my $pid = fork;
    $fortuna = Crypt::PRNG::Fortuna->new if defined $pid and $pid == 0;
    return $pid;
};
$code{'base.exists.sub-process'} = sub { waitpid( $ARG[0], WNOHANG ) == 0 };
$code{'chk-sum.bmw.calculate_L13_sum'} = sub { unpack 'H*', $ARG[0] };
$code{'chk-sum.bmw.512.B32'}           = $code{'base.chk-sum.bmw.512.B32'};
$code{'base32.encode'}                 = $code{'base.base32.encode'};

$code{'file.zenka_dir.data_path'} = sub {$zdir};
$code{'file.zenka_dir.load'}      = sub {
    my $p = "$zdir/$ARG[0]";
    return undef if not -f $p;
    open( my $fh, '<:raw', $p ) or return undef;
    local $RS = undef;
    my $c = <$fh>;
    return \$c;
};
$code{'file.zenka_dir.write'} = sub {
    my ( $rel, $sref, $mode, $perm ) = @ARG;
    my $p = "$zdir/$rel";
    ( my $d = $p ) =~ s|/[^/]+$||;
    mkdir $d if not -d $d;
    open( my $fh, ( $mode eq '>>' ? '>>:raw' : '>:raw' ), $p )
        or return undef;
    print {$fh} $sref->$*;
    close $fh or return undef;
    chmod $perm // 0600, $p;
    return TRUE;
};
$code{'file.zenka_dir.unlink_file'} = sub { unlink "$zdir/$ARG[0]" };

$code{'protocol-7.route-send'} = sub {
    die "route injected\n" if $route_die;
    push @sent, $ARG[0];
    return TRUE;
};
{

    package T;
    sub cancel { $ARG[0]{'live'} = 0 }
}
$code{'event.add_timer'} = sub {
    die "timer injected\n" if $timer_die;
    my $t
        = bless { 'p' => $ARG[0], 'live' => 1, 'after' => $ARG[0]{'after'} },
        'T';
    push @timers, $t;
    return $t;
};
my $fire = sub {    ## fire every live timer once, oldest first ##
    my @due = grep { $ARG->{'live'} } @timers;
    foreach my $t (@due) {
        $t->{'live'} = 0;
        my $p = $t->{'p'};
        $p->{'cb'} ? $p->{'cb'}->() : $code{ $p->{'handler'} }->(undef);
    }
    return scalar @due;
};
my $flush = sub {    ## the writer once, its live timers cancelled ##
    $ARG->{'live'} = 0
        foreach
        grep { ( $ARG->{'p'}{'handler'} // '' ) eq 'canary.writer.flush' }
        @timers;
    delete $data{'canary'}{'writer'}{'timer'};
    $code{'canary.writer.flush'}->(undef);
};
my $fire_h = sub {    ## live timers of one handler, or all cb timers ##
    my $want = shift;
    my @due  = grep {
        $ARG->{'live'}
            and (
            $want eq 'cb'
            ? defined $ARG->{'p'}{'cb'}
            : ( $ARG->{'p'}{'handler'} // '' ) eq $want
            )
    } @timers;
    foreach my $t (@due) {
        $t->{'live'} = 0;
        $t->{'p'}{'cb'}
            ? $t->{'p'}{'cb'}->()
            : $code{ $t->{'p'}{'handler'} }->(undef);
    }
    return scalar @due;
};
$code{'cred-mesh.util.perform_auth'} = sub { { 'header' => "auth:$ARG[1]" } };
$code{'cred-mesh.grants.presence_seen'} = sub {0};
$code{'cred-mesh.grants.may_grant'}     = sub {TRUE};

$data{'system'}{'zenka'}{'name'}        = 'cred-mesh';
$data{'cred-mesh'}{'registry'}          = {};
$data{'cred-mesh'}{'cfg'}{'audit_log'}  = 'audit.log';
$data{'canary'}{'cfg'}{'private_dir'}   = $priv;
$data{'canary'}{'cfg'}{'owner'}         = 'owner unix-owner';
$data{'canary'}{'cfg'}{'batch_seconds'} = 30;
foreach my $type (
    [ 'canary-writer',         0.21, 1.3, 89 ],
    [ 'canary-alarm-summary',  89,   1.3, 987 ],
    [ 'canary-alarm-retry',    3,    1.4, 377 ],
    [ 'canary-presence-retry', 8,    1.2, 377 ],
    [ 'canary-test-expire',    61,   1.3, 233 ],
) {
    $data{'base'}{'interval'}{'cfg'}{'type'}{ $type->[0] } = {
        'start'      => $type->[1],
        'factor'     => $type->[2],
        'cap'        => $type->[3],
        'cap_jitter' => 1,
    };
}

## a known holder secret : the real key holder child over a socketpair ##
{
    my $b32 = encode_b32r( 'U:' . Crypt::Misc::random_bytes(32) );
    $code{'file.zenka_dir.write'}->( 'fabric.secret', \"$b32\n", '>', 0600 );
}
my $holder = $code{'cred-mesh.key_holder.parent'};
ok( $holder->('start'), 'key holder child forked over a socketpair' );
my %ops;
$code{'cred-mesh.key_holder.parent'}
    = sub { $ops{ $ARG[0] }++; $holder->(@ARG) };
my $opens = sub { ( $ops{'OPEN'} // 0 ) + ( $ops{'DECRYPT'} // 0 ) };

## helpers ##
my $hits = sub {    ## the hit frames of the private journal ##
    my ( $frames, $torn, $why ) = $code{'canary.store.read'}->('hits');
    return $frames ? grep { $ARG->{'fields'}{'type'} eq 'hit' } @$frames : ();
};
my $mode_of = sub { my @s = CORE::stat( $ARG[0] ); @s ? $s[2] & 07777 : -1 };
my $slot_id = sub { $data{'cred-mesh'}{'registry'}{ $ARG[0] }{'canary'} };
my $place   = sub {
    local $call = { 'args' => join ' ', 'owner', @ARG };
    return $code{'cred-mesh.cmd.canary-place'}->();
};
my $resolve_cmd = sub {
    local $call = { 'args' => $ARG[0], 'session_id' => 'LINK-1' };
    return $code{'cred-mesh.cmd.resolve'}->();
};
my $present = sub {    ## owner is present from now on ##
    local $call = { 'args' => 'owner ' . $code{'base.ntime.b32'}->() };
    $code{'cred-mesh.cmd.presence-present'}->();
};
my $text_has_no_secret = sub {
    my ( $text, @secrets ) = @ARG;
    return not grep { length $ARG and index( $text, $ARG ) != -1 } @secrets;
};

## 0 : frames in native lines, escaped, chained ##
{
    my ( $text, $sum )
        = $code{'canary.frame.encode'}
        ->( { 'a' => "x\ny%25\r", 'b' => 'two' }, '-' );
    my ( $frames, $torn ) = $code{'canary.frame.decode'}->($text);
    ok( @$frames == 1 && !$torn && $frames->[0]{'sum_ok'},
        'frame : round trip, sum holds' );
    ok( $frames->[0]{'fields'}{'a'} eq "x\ny%25\r",
        'frame : newline, return and percent survive'
    );
    my ( $text2, $sum2 )
        = $code{'canary.frame.encode'}->( { 'a' => 'next' }, $sum );
    my ( $two, $t2 ) = $code{'canary.frame.decode'}->( $text . $text2 );
    ok( @$two == 2 && $two->[1]{'prev'} eq $sum,
        'frame : the second frame names the sum of the first' );
    ( my $cut = $text ) =~ s{sum = [A-Z2-7]+\n\n\z}{};
    my ( $none, $torn3 ) = $code{'canary.frame.decode'}->($cut);
    ok( !@$none && $torn3 == 1, 'frame : a block without its sum is torn' );
}

## 1 : init arms only, no file before the privileges are dropped ##
$code{'canary.init_code'}->();
ok( !-e $priv, 'init : the private store is not made before drop_privs' );
ok( scalar(
        grep {
            $ARG->{'live'}
                && ( $ARG->{'p'}{'handler'} // '' ) eq 'canary.presence.poll'
        } @timers
    ) == 1,
    'init : the presence round is armed'
);
ok( ( $data{'canary'}{'presence_state'}{'type'} // '' ) eq
        'canary-presence-retry'
        && $timers[0]{'after'} == $data{'canary'}{'presence_state'}{'last'},
    'init : the delay is the typed interval, not a literal'
);
ok( !@sent, 'init : defer sends nothing' );
$fire->();    ## the first round asks cube for the presence ##
ok( scalar( grep { $ARG->{'command'} eq 'subscribe-presence' } @sent ) == 1
        && $sent[0]{'call_args'}{'args'} eq 'owner unix-owner',
    'presence : the round subscribes to the owner names'
);
@sent = ();

## 2 : many placements : unique ids, native shapes, no secret in the repo ##
my ( %ids, %values, @slots );
my @types
    = qw| api-key bearer-token basic-auth psk oauth-token session-cookie |;
my $private_label = 'zz-private-label-vault-room-9';
foreach my $n ( 1 .. 48 ) {
    my $slot = sprintf 'svc%02d.token', $n;
    my $r = $place->( $slot, $types[ $n % @types ], 'host-a', $private_label,
        $n );
    die "place failed : $r->{'data'}" if $r->{'mode'} ne 'true';
    push @slots, $slot;
    $ids{ $slot_id->($slot) }++;
    my $raw = $code{'file.zenka_dir.load'}->( "store/$slot.sealed", ':raw' );
    $values{ $holder->( 'OPEN', $slot, $raw->$* ) }++;
}
ok( scalar( keys %ids ) == 48, 'ids : 48 placements, 48 unique canary ids' );
ok( !grep( { $ARG !~ m|\Acanary\.slot\.[A-Z2-7]{50,60}\z| } keys %ids ),
    'ids : canary.slot.<base32 of 32 random bytes>' );
ok( scalar( keys %values ) == 48,
    'values : 48 placements, 48 unique fake values' );
my %shape = (
    'api-key'        => qr{\A[a-z2-7]{40}\z},
    'bearer-token'   => qr{\A[\w-]{43}\z},
    'basic-auth'     => qr{\A[a-z2-7]{10}:[\w-]{24}\z},
    'psk'            => qr{\A[0-9a-f]{64}\z},
    'oauth-token'    => qr{\A[\w-]{64}\z},
    'session-cookie' => qr{\A[A-Z2-7]{26}\z},
);
my $bad_shape = 0;
foreach my $slot (@slots) {
    my $type = $data{'cred-mesh'}{'registry'}{$slot}{'type'};
    my $raw  = $code{'file.zenka_dir.load'}->( "store/$slot.sealed", ':raw' );
    my $v    = $holder->( 'OPEN', $slot, $raw->$* );
    $bad_shape++ if $v !~ $shape{$type};
}
ok( !$bad_shape, 'values : each in the shape of its type' );
my $meta = $data{'cred-mesh'}{'registry'}{ $slots[0] };
ok( !grep( { index( YAML::XS::Dump($meta), $ARG ) != -1 } $private_label,
        'host-a' )
        && $meta->{'consumers'}->@* == 0,
    'registry : the id only, no label, no host, no consumer'
);
my $reg_file = slurp_raw("$zdir/registry.yaml");
ok( index( $reg_file, $private_label ) == -1,
    'registry file : no private label'
);
my $repo_text = join '',
    map { slurp_raw($ARG) }
    glob(
    File::Spec->catfile( $main::root_path, 'cfg', 'zenki', 'cred-mesh', '*' )
    ),
    glob( File::Spec->catfile( $main::root_path, 'src', 'canary.*' ) );
ok( index( $repo_text, $private_label ) == -1
        && index( $repo_text, $slots[0] ) == -1,
    'repository fixtures : no private label, no slot name'
);
ok( $text_has_no_secret->( join( "\n", @logs, @warns ), keys %values ),
    'no fake value in any log or warning' );
ok( $text_has_no_secret->( $reg_file, keys %values ),
    'no fake value in the registry file' );
ok( !grep(
        {          index( $ARG, $slots[0] ) != -1
                || index( $ARG, $slot_id->( $slots[0] ) ) != -1 } @logs,
        @warns ),
    'no slot name and no canary id in any log'
);

## the private store : real modes ##
ok( $mode_of->($priv) == 0700, 'private store : directory 0700' );
my @pfiles = glob("$priv/*");
ok( @pfiles && !grep( { $mode_of->($ARG) != 0600 } @pfiles ),
    'private store : every file 0600' );
my $life = slurp_raw( grep {m{lifecycle}} @pfiles );
ok( index( $life, $private_label ) != -1
        && !grep( { index( $life, $ARG ) != -1 } keys %values ),
    'private store : holds the label, never a value'
);
ok( $code{'canary.chain.verify'}->('lifecycle')->{'ok'},
    'lifecycle : the BMW chain verifies' );
ok( !exists $meta->{'revoked'},
    'placement : no unexpected state on the public side' );

## C4 : a wrong slot still fails to open ##
{
    my $raw
        = $code{'file.zenka_dir.load'}->( "store/$slots[0].sealed", ':raw' );
    ok( !defined $holder->( 'OPEN', $slots[1], $raw->$* ),
        'C4 : the value of one slot does not open for another'
    );
}

## 3 : the six resolve forms, one hit each, never an OPEN ##
my $s0         = $slots[0];
my $id0        = $slot_id->($s0);
my $ops_before = $opens->();
my @replies;
push @replies,
    $code{'cred-mesh.resolve'}->( { 'slot' => $s0, 'context' => {} } )
    ;    ## holder, local
push @replies, $resolve_cmd->("proxy $s0");
push @replies, $resolve_cmd->("transport $s0");
push @replies, $code{'cred-mesh.resolve'}->("console $s0");
push @replies, $resolve_cmd->("stranger $s0");
push @replies, $code{'cred-mesh.resolve'}
    ->( { 'slot' => $s0, 'context' => { 'grant' => 'g-1' } } );
ok( !grep( { defined $ARG && ref $ARG eq 'HASH' && $ARG->{'mode'} eq 'true' }
        @replies ),
    'resolve : no caller ever gets a result'
);
ok( $opens->() == $ops_before,
    'resolve : the holder child saw no OPEN, no DECRYPT' );
ok( $resolve_cmd->("proxy $s0")->{'data'} eq 'resolve failed',
    'resolve : the ordinary failure text' );
$resolve_cmd->("transport $s0");    ## counted in the 8 below ##
ok( @{ $data{'canary'}{'queue'} } == 8,
    'resolve : exactly one queued hit per attempt [ 8 attempts ]' );
ok( !glob("$priv/hits.*"),
          'resolve : nothing is written in the '
        . 'caller path [ the writer is asynchronous ]' );
ok( scalar(
        grep {
            $ARG->{'live'}
                && ( $ARG->{'p'}{'handler'} // '' ) eq 'canary.writer.flush'
        } @timers
    ) == 1,
    'resolve : one writer timer for the whole queue'
);
my $wt = (
    grep {
        $ARG->{'live'}
            && ( $ARG->{'p'}{'handler'} // '' ) eq 'canary.writer.flush'
    } @timers
)[0];
ok( $wt->{'after'} == $data{'canary'}{'writer'}{'state'}{'last'}
        && $data{'canary'}{'writer'}{'state'}{'type'} eq 'canary-writer',
    'resolve : the writer delay comes from base.interval.next'
);

$flush->();
my @h = $hits->();
ok( @h == 8, 'journal : 8 hit frames after the writer ran' );
my %by_consumer;
$by_consumer{ $ARG->{'fields'}{'consumer'} }++ foreach @h;
ok( $by_consumer{'proxy'} == 2
        && $by_consumer{'transport'} == 2
        && $by_consumer{'stranger'} == 1
        && $by_consumer{'console'} == 1
        && $by_consumer{'cred-mesh'} == 2,
    'journal : consumer names recorded'
);
ok( !grep(
        {          $ARG->{'fields'}{'canary_id'} ne $id0
                || $ARG->{'fields'}{'placement'} ne 'joined'
                || $ARG->{'fields'}{'host_label'} ne 'host-a'
                || $ARG->{'fields'}{'label'} !~ m{\A\Q$private_label\E } }
        @h ),
    'journal : every hit joins its private placement'
);
ok( !grep( { $ARG->{'fields'}{'disposition'} ne 'unexpected' } @h ),
    'journal : disposition unexpected, no expected consumer'
);
my %classes = map { $ARG->{'fields'}{'consumer_class'} => 1 } @h;
ok( $classes{'holder'} && $classes{'stranger'} && $classes{'grant-shaped'},
    'journal : holder, stranger and grant-shaped calls told apart'
);
ok( !grep( { $ARG->{'fields'}{'session'} ne 'unknown' } @h ),
    'journal : the consumer session is explicit unknown, not invented'
);
ok( ( grep { $ARG->{'fields'}{'link_session_id'} eq 'LINK-1' } @h ) == 5,
    'journal : the cube link session kept apart from the consumer session'
);
ok( ( grep { $ARG->{'fields'}{'path'} eq 'console' } @h ) == 1
        && ( grep { $ARG->{'fields'}{'path'} eq 'cmd' } @h ) == 5,
    'journal : path local \ cmd \ console'
);
my %ev = map { $ARG->{'fields'}{'event_id'} => 1 } @h;
ok( keys %ev == 8, 'journal : unique event ids' );
ok( $code{'canary.chain.verify'}->('hits')->{'ok'},
    'journal : the BMW chain of the hits verifies'
);
ok( $text_has_no_secret->( slurp_raw( glob("$priv/hits.*") ), keys %values ),
    'journal : no fake value in it'
);

## the journal is append-only : earlier bytes stay ##
my ($hits_file) = glob("$priv/hits.*");
my $before = slurp_raw($hits_file);
$resolve_cmd->("stranger $s0");
$flush->();
my $after = slurp_raw($hits_file);
ok( substr( $after, 0, length $before ) eq $before
        && length $after > length $before,
    'journal : a new hit only appends'
);
ok( $code{'canary.chain.verify'}->('hits')->{'ok'},
    'journal : chain still verifies' );
{
    my $tampered = $after;
    $tampered =~ s{consumer = proxy}{consumer = prxxy};
    open( my $fh, '>:raw', $hits_file ) or die;
    print {$fh} $tampered;
    close $fh;
    chmod 0600, $hits_file;
    my $v = $code{'canary.chain.verify'}->('hits');
    ok( !$v->{'ok'} && $v->{'bad'} =~ m{sum differs},
        'journal : an edited frame is found'
    );
    open( $fh, '>:raw', $hits_file ) or die;
    print {$fh} $after;
    close $fh;
    chmod 0600, $hits_file;
    ok( $code{'canary.chain.verify'}->('hits')->{'ok'},
        'journal : restored, verifies again'
    );
}

## 4 : revoked and retired honey slots still record ##
{
    my $s = $slots[1];
    $data{'cred-mesh'}{'registry'}{$s}{'revoked'} = TRUE;
    my $n = @{ $data{'canary'}{'queue'} };
    $code{'cred-mesh.resolve'}->( { 'slot' => $s } );
    ok( @{ $data{'canary'}{'queue'} } == $n + 1,
        'revoked honey slot : the attempt is a hit'
    );
    local $call = { 'args' => 'owner ' . $slot_id->($s) };
    my $ret = $code{'cred-mesh.cmd.canary-retire'}->();
    ok( $ret->{'mode'} eq 'true', 'retire : answered' );
    $code{'cred-mesh.resolve'}->( { 'slot' => $s } );
    ok( @{ $data{'canary'}{'queue'} } == $n + 2,
        'retired honey slot : the attempt is still a hit'
    );
    ok( !defined $code{'cred-mesh.resolve'}->( { 'slot' => $s } ),
        'retired honey slot : the answer stays a failure'
    );
    ok( $data{'canary'}{'placements'}{ $slot_id->($s) }{'state'} eq 'retired',
        'retire : the private state is retired'
    );
    $flush->();
}

## 5 : ordinary slots as before ##
{
    $code{'cred-mesh.register'}->(
        {   'slot'      => 'plain.basic',
            'type'      => 'basic-auth',
            'consumers' => ['proxy']
        }
    );
    $code{'cred-mesh.store.local'}->( 'write', 'plain.basic', 'user:pw' );
    my $before_queue = @{ $data{'canary'}{'queue'} };
    my $ok           = $code{'cred-mesh.resolve'}->("proxy plain.basic");
    ok( ref $ok eq 'HASH'
            && $ok->{'mode'} eq 'size'
            && $ok->{'data'} =~ m{auth:user:pw},
        'ordinary slot : a listed consumer resolves as before'
    );
    ok( !defined $code{'cred-mesh.resolve'}->("stranger plain.basic"),
        'ordinary slot : a stranger is refused as before'
    );
    ok( @{ $data{'canary'}{'queue'} } == $before_queue,
        'ordinary slot : no canary hit' );
    $code{'cred-mesh.register'}->(
        { 'slot' => $slots[2], 'type' => 'psk', 'consumers' => ['proxy'] } );
    ok( ( $data{'cred-mesh'}{'registry'}{ $slots[2] }{'canary'} // '' ) eq
            $slot_id->( $slots[2] )
            && !$data{'cred-mesh'}{'registry'}{ $slots[2] }{'consumers'}->@*,
        'register : a re-registration keeps the canary and adds no consumer'
    );
    ok( !defined $code{'cred-mesh.resolve'}->("proxy $slots[2]"),
        'register : the re-registered honey slot is still no result'
    );
    my $n   = @{ $data{'canary'}{'queue'} };
    my $rot = $code{'cred-mesh.rotate'}->(
        { 'slot' => $slots[3], 'new_value' => 'x1', 'caller' => 'proxy' } );
    ok( $rot->{'mode'} eq 'false'
            && $rot->{'data'} eq 'not a consumer of this slot'
            && @{ $data{'canary'}{'queue'} } == $n + 1,
        'rotate : an ordinary rotate of a '
            . 'honey slot is a hit and a plain refusal'
    );
    {
        local $call->{'args'} = "owner S1 proxy $slots[4] resolve";
        my $g = $code{'cred-mesh.cmd.grant'}->();
        ok( $g->{'mode'} eq 'false' && $g->{'data'} eq 'not allowed to grant',
            'grant : none for a honey slot'
        );
    }
    $flush->();
}

## 6 : self-test, window, expiry ##
{
    my $s  = $slots[5];
    my $id = $slot_id->($s);
    my $h0 = scalar $hits->();
    $present->();
    @sent = ();
    my $nonce = 'testnonce12345';
    local $call = { 'args' => "owner $id $nonce" };
    my $r = $code{'cred-mesh.cmd.canary-test-hit'}->();
    ok( $r->{'mode'} eq 'true', 'test-hit : answered' );
    $flush->();
    my @hh   = $hits->();
    my $last = $hh[-1]{'fields'};
    ok( @hh == $h0 + 1
            && $last->{'disposition'} eq 'self-test'
            && $last->{'nonce_sum'} eq
            $code{'chk-sum.bmw.512.B32'}->( \"$nonce" ),
        'test-hit : one self-test hit, the nonce only as a checksum'
    );
    ok( index( slurp_raw( glob("$priv/*") ), $nonce ) == -1,
        'test-hit : the nonce is nowhere in the store'
    );
    my ($note) = grep { $ARG->{'command'} eq 'notify.cue' } @sent;
    ok( defined $note
            && $note->{'call_args'}{'args'}
            =~ m{\Ainfo sound=none canary self-test slot host-a holder at },
        'test-hit : default text canary self-test, no alert sound'
    );

    ## a stranger in the open window stays unexpected ##
    local $call = { 'args' => "owner $id $nonce loud" };
    $code{'cred-mesh.cmd.canary-test-hit'}->();
    $resolve_cmd->("stranger $s");
    $flush->();
    @hh = $hits->();
    ok( $hh[-1]{'fields'}{'disposition'} eq 'unexpected'
            && $hh[-2]{'fields'}{'disposition'} eq 'self-test',
        'test-hit : only the resolve the test makes '
            . 'is self-test, a stranger in the window is not'
    );
    ok(
        (   grep {
                $ARG->{'call_args'}{'args'}
                    =~ m{\Ainfo sound=alert canary self-test}
            } @sent
        ) == 1,
        'test-hit : the loud test uses the alert sound'
    );

    ## the same nonce again with no window is unexpected ##
    $code{'cred-mesh.resolve'}
        ->( { 'slot' => $s, 'context' => { 'canary_test' => $nonce } } );
    $flush->();
    @hh = $hits->();
    ok( $hh[-1]{'fields'}{'disposition'} eq 'unexpected'
            && $hh[-1]{'fields'}{'test_window'} eq 'none',
        'test window : a nonce without a window is unexpected'
    );

    ## a window left open runs out : unexpected, and the expiry is recorded ##
    $fire_h->('cb');    ## the timers of the windows used above end ##
    $data{'canary'}{'test'}{'window'}{$id} = {
        'sum'     => $code{'chk-sum.bmw.512.B32'}->( \"$nonce" ),
        'expires' => $ntime->() + 300 * 4200,
        'loud'    => FALSE,
    };
    $code{'canary.test.expire'}->( { 'arm' => $id } );
    my $win = $data{'canary'}{'test'}{'window'}{$id};
    ok( $win->{'rhythm'}{'type'} eq 'canary-test-expire'
            && $data{'canary'}{'test'}{'timers'}{$id}{'after'}
            == $win->{'rhythm'}{'last'},
        'test window : the expiry timer delay comes from base.interval.next'
    );
    $clock += 400;
    $code{'cred-mesh.resolve'}
        ->( { 'slot' => $s, 'context' => { 'canary_test' => $nonce } } );
    $flush->();
    @hh = $hits->();
    ok( $hh[-1]{'fields'}{'disposition'} eq 'unexpected'
            && $hh[-1]{'fields'}{'test_window'} eq 'expired',
        'test window : an expired window is unexpected'
    );
    $fire_h->('cb');
    my ($frames) = $code{'canary.store.read'}->('lifecycle');
    ok(
        (   grep { $ARG->{'fields'}{'type'} eq 'test_window_expired' }
                @$frames
        ) >= 1,
        'test window : the expiry is a lifecycle frame'
    );
    local $call = { 'args' => 'stranger ' . $id . ' nonce12345' };
    ok( $code{'cred-mesh.cmd.canary-test-hit'}->()->{'mode'} eq 'false',
        'test-hit : not for a stranger' );
}

## 7 : presence : unknown, gone, present, reconnect, snapshot race ##
{
    $data{'canary'}{'presence'} = {};
    $data{'canary'}{'held'}     = [];
    @sent                       = ();
    my $s = $slots[6];
    $resolve_cmd->("stranger $s");
    $flush->();
    ok( !grep( { $ARG->{'command'} eq 'notify.cue' } @sent ),
        'presence unknown : the alarm is held, not sent, nothing started'
    );
    ok( @{ $data{'canary'}{'held'} } == 1,
        'presence unknown : one held alarm'
    );
    my ($frames) = $code{'canary.store.read'}->('held');
    ok( ( grep { $ARG->{'fields'}{'type'} eq 'held' } @$frames ) >= 1,
        'held list : persistent frame' );
    ok( ( grep { $ARG->{'command'} eq 'subscribe-presence' } @sent ) >= 1,
        'presence : an alarm held asks the subscription again'
    );
    ok( $data{'canary'}{'presence_state'}{'type'} eq 'canary-presence-retry',
        'presence : typed interval'
    );

    ## gone notice ##
    my $t_gone = $ntime->() + 10;
    {
        local $call
            = { 'args' => 'owner ' . encode_b32r( sprintf '%d', $t_gone ) };
        $code{'cred-mesh.cmd.presence-gone'}->();
    }
    ok( $data{'canary'}{'presence'}{'owner'}{'state'} eq 'gone',
        'presence gone : state kept' );
    ## snapshot race : an older present row loses against the gone notice ##
    $code{'canary.handler.presence_snapshot'}->(
        {   'cmd'  => 'SIZE',
            'data' => 'present owner '
                . encode_b32r( sprintf '%d', $t_gone - 5 )
                . "\nunknown unix-owner\n"
        }
    );
    ok( $data{'canary'}{'presence'}{'owner'}{'state'} eq 'gone',
        'snapshot race : an older present row '
            . 'does not override a newer gone notice'
    );
    ok( !grep( { $ARG->{'command'} eq 'notify.cue' } @sent ),
        'presence gone : still held' );
    ## reconnect : the present notice delivers the held alarm ##
    {
        local $call = {
            'args' => 'owner ' . encode_b32r( sprintf '%d', $t_gone + 50 ) };
        my $r = $code{'cred-mesh.cmd.presence-present'}->();
        ok( $r->{'mode'} eq 'true' && $r->{'data'} eq 'applied',
            'reconnect : the present notice applies'
        );
    }
    my @cue = grep { $ARG->{'command'} eq 'notify.cue' } @sent;
    ok( @cue == 1
            && $cue[0]{'call_args'}{'args'}
            =~ m{\Awarn sound=alert canary slot host-a stranger at [A-Z2-7]+\z},
        'present : visual and alert-sound alarm, '
            . 'kind, generic label, class, time only'
    );
    ok( $text_has_no_secret->(
            $cue[0]{'call_args'}{'args'}, $s,
            $slot_id->($s),               $private_label,
            keys %values
        ),
        'alarm text : no slot name, id, private label or value'
    );
    ## delivery failure : kept, retried on the typed rhythm ##
    my $aid = $cue[0]{'reply'}{'params'}{'alarm_id'};
    $code{'canary.handler.alarm_reply'}
        ->( { 'cmd' => 'FALSE', 'params' => { 'alarm_id' => $aid } } );
    ok( @{ $data{'canary'}{'held'} } == 1,
        'delivery failure : the alarm stays held'
    );
    my ($rt) = grep {
        $ARG->{'live'}
            && ( $ARG->{'p'}{'handler'} // '' ) eq 'canary.alarm.retry'
    } @timers;
    ok( defined $rt
            && $rt->{'after'}
            == $data{'canary'}{'alarm'}{'retry_state'}{'last'}
            && $data{'canary'}{'alarm'}{'retry_state'}{'type'} eq
            'canary-alarm-retry',
        'delivery failure : retry timer from '
            . 'base.interval.next [ canary-alarm-retry ]'
    );
    @sent = ();
    $fire_h->('canary.alarm.retry');
    @cue = grep { $ARG->{'command'} eq 'notify.cue' } @sent;
    ok( @cue == 1, 'delivery failure : the retry sends again' );
    $code{'canary.handler.alarm_reply'}
        ->( { 'cmd' => 'TRUE', 'params' => { 'alarm_id' => $aid } } );
    ok( !@{ $data{'canary'}{'held'} }, 'delivered : the held list is empty' );
    my ($hf) = $code{'canary.store.read'}->('held');
    ok( ( grep { $ARG->{'fields'}{'type'} eq 'delivered' } @$hf ) >= 1,
        'delivered : a delivered frame, the held frames stay'
    );
    ok( $code{'canary.chain.verify'}->('held')->{'ok'},
        'held stream : the chain verifies' );

    ## a restart : the held alarm of an earlier run is read again ##
    $data{'canary'}{'held_loaded'} = 0;
    $data{'canary'}{'held'}        = [];
    $code{'canary.held.load'}->();
    ok( !grep( { $ARG->{'alarm_id'} eq $aid } @{ $data{'canary'}{'held'} } ),
        'restart : a delivered alarm is not held again'
    );
    $data{'canary'}{'presence'} = {};
    $resolve_cmd->("stranger $slots[7]");
    $flush->();
    my $new_aid = $data{'canary'}{'held'}[-1]{'alarm_id'};
    $data{'canary'}{'held_loaded'} = 0;
    $data{'canary'}{'held'}        = [];
    $code{'canary.held.load'}->();
    ok( scalar(
            grep { $ARG->{'alarm_id'} eq $new_aid }
                @{ $data{'canary'}{'held'} }
        ) == 1,
        'restart : an undelivered alarm is held again'
    );

    ## present at the first snapshot : immediate ##
    @sent = ();
    $data{'canary'}{'presence'} = {};
    $code{'canary.handler.presence_snapshot'}->(
        {   'cmd'  => 'SIZE',
            'data' => 'present owner ' . $code{'base.ntime.b32'}->() . "\n"
        }
    );
    ok( scalar( grep { $ARG->{'command'} eq 'notify.cue' } @sent ) == 1,
        'snapshot present : the held alarm goes out at once'
    );
    $code{ 'canary.handler.p' . 'resence_snapshot' }
        ->( { 'cmd' => 'FALSE', 'data' => '' } );
    ok( $data{'canary'}{'presence'}{'owner'}{'state'} eq 'present',
        'snapshot refused : the known state stays' );
    $data{'canary'}{'held'}     = [];
    $data{'canary'}{'inflight'} = {};
}

## 8 : per canary coalescing, no mute across canaries ##
{
    $data{'canary'}{'alarm'}{'state'} = {};
    $present->();
    @sent = ();
    my ( $a, $b ) = ( $slots[8], $slots[9] );
    $resolve_cmd->("stranger $a") for 1 .. 5;
    $flush->();
    my @cue = grep { $ARG->{'command'} eq 'notify.cue' } @sent;
    ok( @cue == 1,
        'coalescing : five hits on one canary, one immediate alarm' );
    my $st = $data{'canary'}{'alarm'}{'state'}{ $slot_id->($a) };
    ok( $st->{'pending'} == 4, 'coalescing : four pending' );
    $resolve_cmd->("stranger $b");
    $flush->();
    @cue = grep { $ARG->{'command'} eq 'notify.cue' } @sent;
    ok( @cue == 2,
        'coalescing : a second canary alarms at once, not muted by the first'
    );
    my $tm = $st->{'timer'};
    ok( defined $tm
            && $tm->{'after'} == $st->{'rhythm'}{'last'}
            && $st->{'rhythm'}{'type'} eq 'canary-alarm-summary',
        'coalescing : the summary delay is typed'
    );
    $fire_h->('cb');
    @cue = grep { $ARG->{'command'} eq 'notify.cue' } @sent;
    ok(
        (   grep {
                $ARG->{'call_args'}{'args'}
                    =~ m{4 more hits, first [A-Z2-7]+, last [A-Z2-7]+}
            } @cue
        ) == 1,
        'coalescing : one summary with the count, first and last time'
    );
    my @h5
        = grep { $ARG->{'fields'}{'canary_id'} eq $slot_id->($a) } $hits->();
    ok( @h5 >= 5,
        'coalescing : every hit is in the '
            . 'journal [ none merged, none dropped ]'
    );
    $fire_h->('cb');    ## quiet round ends the state ##
    ok( !exists $data{'canary'}{'alarm'}{'state'}{ $slot_id->($a) },
        'coalescing : a quiet round ends the state' );
    @sent = ();
    $resolve_cmd->("stranger $a");
    $flush->();
    ok( scalar( grep { $ARG->{'command'} eq 'notify.cue' } @sent ) == 1,
        'coalescing : the next hit after quiet alarms at once again'
    );
    $data{'canary'}{'held'} = [];
}

## 9 : slow, absent, failing receivers do not change the caller ##
{
    my $t0      = Time::HiRes::time();
    my @a       = map { $resolve_cmd->("stranger $slots[10]") } 1 .. 200;
    my $healthy = Time::HiRes::time() - $t0;
    $flush->();
    ( $route_die, $timer_die ) = ( 1, 1 );
    $t0 = Time::HiRes::time();
    my @b      = map { $resolve_cmd->("stranger $slots[10]") } 1 .. 200;
    my $broken = Time::HiRes::time() - $t0;
    ok( !grep( { !defined $ARG || $ARG->{'data'} ne 'resolve failed' } @a,
            @b ),
        'receivers down : the reply of every resolve is unchanged'
    );
    ok( $broken < 2 && $broken < $healthy * 5 + 0.5,
        sprintf(
            'receivers down : same latency class [ '
                . '%.3f s healthy, %.3f s broken for 200 ]',
            $healthy, $broken
        )
    );
    ( $route_die, $timer_die ) = ( 0, 0 );
    my $n = @{ $data{'canary'}{'queue'} };
    ok( $n == 200, 'receivers down : the hits are queued, not lost' );
    $flush->();
    ok( !@{ $data{'canary'}{'queue'} },
        'receivers back : the writer catches up' );
    $data{'canary'}{'held'} = [];
}

## 10 : a full queue is a visible gap, never a backpressure ##
{
    $data{'canary'}{'cfg'}{'queue_max'} = 3;
    @sent = ();
    $resolve_cmd->("stranger $slots[11]") for 1 .. 10;
    ok( @{ $data{'canary'}{'queue'} } == 3
            && $data{'canary'}{'gap'}{'count'} == 7,
        'gap : bounded queue, seven hits counted'
    );
    $flush->();
    my ($frames) = $code{'canary.store.read'}->('hits');
    my @gap = grep { $ARG->{'fields'}{'type'} eq 'gap' } @$frames;
    ok( @gap == 1 && $gap[0]{'fields'}{'count'} == 7,
        'gap : one evidence gap frame with the count'
    );
    ok(
        (   grep { $ARG->{'call_args'}{'args'} =~ m{evidence gap : 7 hits} }
                @sent
        ) == 1,
        'gap : a capacity alarm'
    );
    ok( !$data{'canary'}{'gap'}{'count'}, 'gap : counter reset' );
    $data{'canary'}{'cfg'}{'queue_max'} = 1024;
    $data{'canary'}{'held'} = [];
}

## 11 : the chain over a restart and a partition change ##
{
    my ($frames) = $code{'canary.store.read'}->('hits');
    my $last = $frames->[-1]{'sum'};
    $data{'canary'}{'chain'}{'last'} = {};
    $resolve_cmd->("stranger $slots[12]");
    $flush->();
    ($frames) = $code{'canary.store.read'}->('hits');
    ok( $frames->[-2]{'sum'} eq $last && $frames->[-1]{'prev'} eq $last,
        'restart : the next frame links to the last sum on disk'
    );
    $clock += 86400 * 2;
    $resolve_cmd->("stranger $slots[12]");
    $flush->();
    ok( scalar( () = glob("$priv/hits.*") ) == 2,
        'partition : a new ntime day is a new file'
    );
    ok( $code{'canary.chain.verify'}->('hits')->{'ok'},
        'partition : the chain verifies over both files'
    );
    $data{'canary'}{'placements'}       = {};
    $data{'canary'}{'placement_loaded'} = 0;
    my $pl = $code{'canary.placement.get'}->( $slot_id->( $slots[1] ) );
    ok( ref $pl eq 'HASH'
            && $pl->{'state'} eq 'retired'
            && $pl->{'label'} =~ m{\A\Q$private_label\E },
        'restart : the private placements are read back with their state'
    );
    ok( ( $code{'canary.placement.get'}->( $slot_id->( $slots[2] ) ) // {} )
            ->{'state'} eq 'active',
        'restart : an active placement stays active'
    );
}

## 12 : rotation is a new placement ##
{
    my $old = $slot_id->( $slots[13] );
    local $call = { 'args' => "owner $old rotated.token" };
    my $r = $code{'cred-mesh.cmd.canary-rotate'}->();
    ok( $r->{'mode'} eq 'true', 'rotate : answered' );
    my $new = $slot_id->('rotated.token');
    ok( defined $new && $new ne $old, 'rotate : a fresh canary id' );
    ok( $code{'canary.placement.get'}->($old)->{'state'} eq 'retired'
            && $code{'canary.placement.get'}->($new)->{'state'} eq 'active',
        'rotate : the old placement retired, the new one active'
    );
    local $call = { 'args' => "owner $slots[13] x" };
    ok( $code{'cred-mesh.cmd.canary-place'}->()->{'mode'} eq 'false',
        'place : a name in use is refused' );
    local $call = { 'args' => "stranger zz.new api-key host-a label" };
    ok( $code{'cred-mesh.cmd.canary-place'}->()->{'data'} eq 'not allowed',
        'place : owner only' );
    ok( !exists $data{'cred-mesh'}{'registry'}{'zz.new'},
        'place : nothing made for a stranger'
    );
}

## 13 : the private store fails closed ##
{
    my $good = $data{'canary'}{'cfg'}{'private_dir'};
    @sent = ();
    $present->();
    @logs = ();

    ## a mode too open ##
    chmod 0755, $priv;
    my ( $d, $why ) = $code{'canary.store.dir'}->();
    ok( !defined $d && $why =~ m{mode too open},
        'store : a directory with group or world bits is refused' );
    my $r = $place->( 'late.slot', 'api-key', 'host-a', 'late label' );
    ok( $r->{'mode'} eq 'false'
            && !exists $data{'cred-mesh'}{'registry'}{'late.slot'},
        'store : place fails closed, nothing registered'
    );
    $data{'canary'}{'alarm'}{'state'} = {};
    my $before = @{ $data{'canary'}{'queue'} };
    $resolve_cmd->("stranger $slots[14]");
    $flush->();
    ok( scalar( grep { $ARG->{'command'} eq 'notify.cue' } @sent ) >= 1,
        'store broken : the hit still alarms' );
    ok( @{ $data{'canary'}{'queue'} } >= 1,
        'store broken : the hit stays queued for the journal' );
    ok( scalar(
            grep {
                $ARG->{'live'}
                    && ( $ARG->{'p'}{'handler'} // '' ) eq
                    'canary.writer.flush'
            } @timers
            ) == 1
            && $data{'canary'}{'writer'}{'state'}{'type'} eq 'canary-writer',
        'store broken : the retry is a typed timer'
    );
    ok( !grep(
            { index( $ARG, $base ) != -1 || index( $ARG, $slots[14] ) != -1 }
            @logs ),
        'store broken : the log names no path and no slot'
    );
    my $n_alarm = scalar grep { $ARG->{'command'} eq 'notify.cue' } @sent;
    $flush->();
    ok( scalar( grep { $ARG->{'command'} eq 'notify.cue' } @sent )
            == $n_alarm,
        'store broken : a retry does not alarm the same hit twice'
    );
    chmod 0700, $priv;
    $flush->();
    ok( !@{ $data{'canary'}{'queue'} },
        'store repaired : the queue drains into the journal' );

    ## a journal file with a wrong mode ##
    my $file = sprintf '%s/hits.%06d', $priv,
        int( $ntime->() / ( 86400 * 4200 ) );
    chmod 0644, $file;
    $resolve_cmd->("stranger $slots[14]");
    $flush->();
    ok( @{ $data{'canary'}{'queue'} } == 1
            && ( $data{'canary'}{'store'}{'last_error'} // '' )
            =~ m{file not usable},
        'journal file : a mode other than 0600 fails closed'
    );
    chmod 0600, $file;
    $flush->();
    ok( !@{ $data{'canary'}{'queue'} }, 'journal file : repaired, drained' );

    ## a link in place of the directory ##
    my $real = "$base/real-private";
    mkdir $real, 0700;
    my $link = "$base/linked-private";
    symlink $real, $link;
    $data{'canary'}{'cfg'}{'private_dir'} = $link;
    ( $d, $why ) = $code{'canary.store.dir'}->();
    ok( !defined $d && $why =~ m{is a link},
        'store : a link in place of the directory is refused' );
    ok( $place->( 'late2.slot', 'psk', 'host-a', 'l2' )->{'mode'} eq 'false',
        'store : place refused behind a link'
    );
    ok( !glob("$real/*"), 'store : nothing written behind the link' );

    ## a link in place of the partition file ##
    $data{'canary'}{'cfg'}{'private_dir'} = $good;
    my $day = ( $file =~ m|\.(\d{6})\z| )[0];
    $clock += 86400 * 3;
    my $newday = sprintf '%06d', int( $ntime->() / ( 86400 * 4200 ) );
    symlink "$base/elsewhere", "$priv/hits.$newday";
    $resolve_cmd->("stranger $slots[14]");
    $flush->();
    ok( !-e "$base/elsewhere" && @{ $data{'canary'}{'queue'} } == 1,
        'journal file : a link in place of the file is not followed'
    );
    unlink "$priv/hits.$newday";
    $flush->();
    ok( !@{ $data{'canary'}{'queue'} },
        'journal file : link removed, drained'
    );
    ok( $code{'canary.chain.verify'}->('hits')->{'ok'},
        'journal : the chain survived every failure'
    );
}

## 14 : the alarm path under faults ##
{
    $present->();
    @sent                             = ();
    $data{'canary'}{'held'}           = [];
    $data{'canary'}{'inflight'}       = {};
    $data{'canary'}{'alarm'}{'state'} = {};
    $flush->();

    ## a broken store : every canary still alarms, a new hit gives the ##
    ## backoff way                                                     ##
    chmod 0755, $priv;
    $resolve_cmd->("stranger $slots[15]");
    $resolve_cmd->("stranger $slots[16]");
    $flush->();
    ok( scalar( grep { $ARG->{'command'} eq 'notify.cue' } @sent ) == 2,
        'store broken : hits on two canaries, two alarms'
    );
    ok( @{ $data{'canary'}{'queue'} } == 2,
        'store broken : both stay queued for the journal' );
    $flush->() for 1 .. 6;
    my ($bt) = grep {
        $ARG->{'live'}
            && ( $ARG->{'p'}{'handler'} // '' ) eq 'canary.writer.flush'
    } @timers;
    my $long = $bt->{'after'};
    ok( $long > 1 && $data{'canary'}{'writer'}{'backoff'},
        sprintf 'store broken : the retry grows [ %.2f s ]', $long );
    $resolve_cmd->("stranger $slots[15]");
    my @live = grep {
        $ARG->{'live'}
            && ( $ARG->{'p'}{'handler'} // '' ) eq 'canary.writer.flush'
    } @timers;
    ok( @live == 1
            && !$data{'canary'}{'writer'}{'backoff'}
            && $live[0]{'after'} < $long,
        'store broken : a new hit gives the backoff way, short delay again'
    );

    ## the full queue with a broken store : the dropped canaries and the ##
    ## capacity alarm                                                    ##
    $data{'canary'}{'cfg'}{'queue_max'} = 3;
    @sent = ();
    $resolve_cmd->("stranger $slots[17]") for 1 .. 2;
    $resolve_cmd->("stranger $slots[18]") for 1 .. 2;
    $flush->();
    my @cue = grep { $ARG->{'command'} eq 'notify.cue' } @sent;
    ok( @cue == 3
            && (
            grep { $ARG->{'call_args'}{'args'} =~ m{evidence gap : 4 hits} }
            @cue ) == 1,
        'queue full, store broken : both dropped '
            . 'canaries alarm, one capacity alarm'
    );
    $flush->();
    ok( scalar( grep { $ARG->{'command'} eq 'notify.cue' } @sent ) == 3,
        'queue full, store broken : no second capacity alarm'
    );
    chmod 0700, $priv;
    $data{'canary'}{'cfg'}{'queue_max'} = 1024;
    $flush->() for 1 .. 3;
    my ($frames) = $code{'canary.store.read'}->('hits');
    ok( !@{ $data{'canary'}{'queue'} } && (
            grep {
                       $ARG->{'fields'}{'type'} eq 'gap'
                    && $ARG->{'fields'}{'count'} == 4
            } @$frames
        ) == 1,
        'store repaired : queue drained, the gap frame written once'
    );
    $data{'canary'}{'held'} = [];

    ## session correlation : one list request per round, frames labelled as ##
    ## correlation                                                          ##
    $clock += 200;    ## an earlier ask without a reply is given up ##
    @sent = ();
    $resolve_cmd->("proxy $slots[19]");
    $flush->();
    ok( scalar(
            grep {
                       $ARG->{'command'} eq 'list'
                    && $ARG->{'call_args'}{'args'} eq 'sessions'
            } @sent
        ) == 1,
        'sessions : one list request for the round'
    );
    my ($h_frames)  = $code{'canary.store.read'}->('hits');
    my ($proxy_hit) = reverse grep {
               $ARG->{'fields'}{'type'} eq 'hit'
            && $ARG->{'fields'}{'consumer'} eq 'proxy'
    } @$h_frames;
    $code{'canary.handler.session_correlation'}->(
        {   'cmd'  => 'SIZE',
            'data' => "17 tcp zenka rw proxy NTX\n18 tcp zenka "
                . "rw other NTY\n19 tcp zenka rw proxy NTZ\n"
        }
    );
    ($h_frames) = $code{'canary.store.read'}->('hits');
    my ($corr) = grep {
               $ARG->{'fields'}{'type'} eq 'session_correlation'
            && $ARG->{'fields'}{'event_id'} eq
            $proxy_hit->{'fields'}{'event_id'}
    } @$h_frames;
    ok( defined $corr
            && $corr->{'fields'}{'sessions'} eq '17 19'
            && $corr->{'fields'}{'note'} =~ m{not the proven session},
        'sessions : a correlation frame, labelled, never the proven session'
    );
    ok( $proxy_hit->{'fields'}{'session'} eq 'unknown',
        'sessions : the hit itself still says unknown'
    );
    ok( $code{'canary.chain.verify'}->('hits')->{'ok'},
        'sessions : the chain verifies with the correlation frames'
    );

    ## a send that dies, and a reply that never comes ##
    $data{'canary'}{'held'}           = [];
    $data{'canary'}{'inflight'}       = {};
    $data{'canary'}{'alarm'}{'state'} = {};
    $present->();
    @sent      = ();
    $route_die = 1;
    $resolve_cmd->("stranger $slots[20]");
    $flush->();
    $route_die = 0;
    ok( !keys $data{'canary'}{'inflight'}->%*
            && @{ $data{'canary'}{'held'} } == 1,
        'send died : the alarm stays held, nothing stuck in flight'
    );
    ok( scalar(
            grep {
                $ARG->{'live'}
                    && ( $ARG->{'p'}{'handler'} // '' ) eq
                    'canary.alarm.retry'
            } @timers
        ) == 1,
        'send died : the retry is armed'
    );
    $fire_h->('canary.alarm.retry');
    ok( scalar( grep { $ARG->{'command'} eq 'notify.cue' } @sent ) == 1,
        'send died : the retry sends it' );
    $fire_h->('canary.alarm.retry');
    ok( scalar( grep { $ARG->{'command'} eq 'notify.cue' } @sent ) == 1,
        'no reply yet : not sent twice while the reply is awaited'
    );
    $clock += 200;
    $fire_h->('canary.alarm.retry');
    ok( scalar( grep { $ARG->{'command'} eq 'notify.cue' } @sent ) == 2,
        'no reply for good : the retry sends it again' );
    my $dnd_args = ( grep { $ARG->{'command'} eq 'notify.cue' } @sent )
        [-1]{'call_args'}{'args'};
    my $aid = ( grep { $ARG->{'command'} eq 'notify.cue' } @sent )
        [-1]{'reply'}{'params'}{'alarm_id'};

    ## do-not-disturb : the real notify.cmd.cue holds the text, its true ##
    ## reply is a delivery                                               ##
    {
        my @local;
        $code{'notify.dnd.active'}             = sub {TRUE};
        $code{'notify.channel.publish'}        = sub {TRUE};
        $code{'notify.dnd.store'}              = sub {TRUE};
        $code{'protocol-7.command.send.local'} = sub { push @local, $ARG[0] };
        local $call = { 'args' => $dnd_args };
        my $r    = $code{'notify.cmd.cue'}->();
        my $held = $data{'notify'}{'dnd'}{'held'} // [];
        ok( $r->{'mode'} eq 'true'
                && @$held == 1
                && $held->[0]{'text'} =~ m{\Acanary slot host-a stranger at },
            'do not disturb : notify holds the '
                . 'alarm text itself, nothing popped'
        );
        $code{'canary.handler.alarm_reply'}
            ->( { 'cmd' => 'TRUE', 'params' => { 'alarm_id' => $aid } } );
        ok( !grep( { $ARG->{'alarm_id'} eq $aid }
                @{ $data{'canary'}{'held'} } ),
            'do not disturb : the held reply counts as delivered'
        );
    }

    ## unknown after present : the next alarm is held, and a restart ##
    ## delivers what was held                                        ##
    $data{'canary'}{'held'}     = [];
    $data{'canary'}{'inflight'} = {};
    $present->();
    $code{ 'canary.handler.presence_snap' . 'shot' }
        ->( { 'cmd' => 'SIZE', 'data' => "unknown owner\n" } );
    ok( $data{'canary'}{'presence'}{'owner'}{'state'} eq 'unknown',
        'present, then unknown : the state follows the snapshot'
    );
    @sent = ();
    $resolve_cmd->("stranger $slots[21]");
    $flush->();
    ok( !grep( { $ARG->{'command'} eq 'notify.cue' } @sent )
            && @{ $data{'canary'}{'held'} } == 1,
        'unknown : the alarm is held, not sent'
    );
    my $held_id = $data{'canary'}{'held'}[0]{'alarm_id'};
    $data{'canary'}{'held_loaded'} = 0;
    $data{'canary'}{'held'}        = [];
    $data{'canary'}{'inflight'}    = {};
    $data{'canary'}{'presence'}    = {};
    $code{'canary.handler.presence_snapshot'}->(
        {   'cmd'  => 'SIZE',
            'data' => 'present owner ' . $code{'base.ntime.b32'}->() . "\n"
        }
    );
    ok(
        (   grep {
                       $ARG->{'call_args'}{'args'} =~ m{stranger at}
                    && $ARG->{'reply'}{'params'}{'alarm_id'} eq $held_id
            } @sent
        ) == 1,
        'restart : a present snapshot alone '
            . 'delivers the alarm held by the earlier run'
    );
}

## 15 : guards around the honey slot ##
{
    local $call = { 'args' => 'owner session.honey.test '
            . 'api-key host-a approval trap' };
    ok( $code{'cred-mesh.cmd.canary-place'}->()->{'mode'} eq 'true',
        'approval trap : a honey slot placed under a session.<domain> name'
    );
    my $before = slurp_raw("$zdir/store/session.honey.test.sealed");
    my $r      = $code{ 'cred-mesh.util.complete_approva' . 'l' }
        ->( 'r1', 'honey.test', 'a-real-session-cookie' );
    ok( $r->{'mode'} eq 'false'
            && slurp_raw("$zdir/store/session.honey.test.sealed") eq $before,
        'approval trap : a real credential never lands in a honey slot'
    );
    my $n = @{ $data{'canary'}{'queue'} };
    $code{'cred-mesh.rotate'}->(
        { 'slot' => $slots[22], 'new_value' => 'x', 'caller' => 'proxy' } );
    ok( $data{'canary'}{'queue'}[$n]{'path'} eq 'cmd'
            && $data{'canary'}{'queue'}[$n]{'op'} eq 'rotate',
        'rotate : a routed rotate is recorded as cmd'
    );
    $flush->();
}

## the end ##
ok( $text_has_no_secret->( join( "\n", @logs, @warns ), keys %values ),
    'at the end : no fake value in any log or warning' );

say $failed
    ? "FAIL : $checks checks, $failed failed"
    : "ok : $checks checks, 0 failed";
exit( $failed ? 1 : 0 );

#,,..,.,,,..,,,,,,.,.,...,.,,,,,,,,,.,...,,..,..,,...,...,.,.,,,.,.,,,,.,,,,.,
#JEGYI7RBFSFAXUQ2ZKIGDMER2GGM6KH43GS3OD4A3SYMAMRRZZMPC3DKEUVQ54WP6MWHSYHXRT4V6
#\\\|J6DJ6UIJG6LKQUDIGIZ2LA6NMUT6SZVQKWVTSLSQDYE2BJVQBGM \ / AMOS7 \ YOURUM ::
#\[7]O2Z5DX3OF5O7K56WWGLGV4HBXU4NTP757GU2UC73LHOXC7JOMQBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
