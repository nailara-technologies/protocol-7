#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;
use File::Spec;
use FindBin qw| $RealBin |;
use Cwd     qw| abs_path |;

## cred-mesh explicit grants : the real grant \ revoke \ list-grants, the
## grant store, consumer_check and resolve modules. a console user is refused
## without a grant and allowed with one, an expired grant is refused and
## audited, a session-bound grant ends when cube reports its grantee gone
## [ presence notice, snapshot, present fallback ], a zenka delegation works
## and ends

use constant { TRUE => 5, FALSE => 0 };

BEGIN {
    my $up = File::Spec->updir;
    $main::root_path = abs_path( File::Spec->catdir( $RealBin, $up, $up ) );
    unshift @INC,
        File::Spec->catdir( $main::root_path, qw| data lib-path pm | );
}
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use YAML::XS                  ();

our ( %data, %code, $ARG, @ARG, $call );
my ( $checks, $failed ) = ( 0, 0 );

sub ok ($$) {
    my ( $cond, $label ) = @ARG;
    $checks++;
    $failed++ if not $cond;
    say $cond ? "ok   : $label" : "FAIL : $label";
}

sub slurp {
    my $path = File::Spec->catfile( $main::root_path, @ARG );
    open( my $fh, '<:encoding(UTF-8)', $path ) or die "cannot read $path";
    local $RS = undef;
    return scalar <$fh>;
}

foreach my $name (
    qw| cred-mesh.consumer_check cred-mesh.resolve cred-mesh.rotate
    cred-mesh.register cred-mesh.util.legacy_consumers cred-mesh.grants.audit cred-mesh.grants.load
    cred-mesh.grants.save cred-mesh.grants.prune cred-mesh.grants.check
    cred-mesh.grants.scope_match cred-mesh.grants.may_grant
    cred-mesh.grants.session_poll cred-mesh.handler.sessions
    cred-mesh.cmd.grant cred-mesh.cmd.revoke cred-mesh.cmd.list-grants
    cred-mesh.grants.presence_seen cred-mesh.handler.presence_snapshot
    cred-mesh.handler.present cred-mesh.util.parse_present
    cred-mesh.cmd.presence-gone
    format.kv_block.encode format.kv_block.decode |
) {
    my $src = slurp( 'src', $name );
    $src =~ s|\n#[,.]{70,}.*\z|\n|s;    ## signature block off ##
    $code{$name} = eval 'sub { ' . p7_syntax__translate($src) . "\n }"
        or die "$name compile : $EVAL_ERROR";
}

## stubs : what the zenka runtime gives ##
my ( @logs, @writes, %files, %store, @sent, @timers );
my $now = 1000 * 4200;
$code{'base.logs'} = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
## unix <-> ntime as base.ntime \ base.n2u_time, b32 as letters for digits ##
my $u0 = 1023228000;
$code{'base.ntime'}    = sub { @ARG ? ( $ARG[0] - $u0 ) * 4200 : $now };
$code{'base.n2u_time'} = sub { $ARG[0] / 4200 + $u0 };
my $b32 = sub { my $v = shift; $v =~ tr|0-9.|A-JZ|; $v };
$code{'base.encode_ntime_to_B32'}       = $b32;
$code{'base.ntime_BASE32_to_numerical'} = sub {
    my $v = shift;
    return undef if $v !~ m|^[A-JZ]+$|;
    $v =~ tr|A-JZ|0-9.|;
    return $v;
};
$code{'base.ntime.b32'}       = sub { 'NT' . int( $now + rand 1e6 ) };
$code{'file.zenka_dir.write'} = sub {
    my ( $path, $sref, $mode, $perm ) = @ARG;
    push @writes, [ $path, $$sref, $mode, $perm ];
    $files{$path} = ( $mode eq '>>' ? $files{$path} // '' : '' ) . $$sref;
    return length $$sref;
};
$code{'file.zenka_dir.load'} = sub {
    exists $files{ $ARG[0] } ? \( my $c = $files{ $ARG[0] } ) : undef;
};
$code{'cred-mesh.store.local'} = sub {
    my ( $op, $slot, $value ) = @ARG;
    return $store{$slot} if $op eq 'read';
    $store{$slot} = $value;
    return TRUE;
};
$code{'cred-mesh.util.perform_auth'} = sub { { 'header' => "auth:$ARG[1]" } };
$code{'cred-mesh.handler.rotation_strm'} = sub { };
$code{'protocol-7.route-send'}           = sub { push @sent, $ARG[0] };
$code{'base.interval.next'}              = sub {7};
$code{'event.add_timer'} = sub { push @timers, $ARG[0]; bless {}, 'T' };
sub T::cancel { }

$data{'system'}{'zenka'}{'name'}         = 'cred-mesh';
$data{'cred-mesh'}{'registry'}           = {};
$data{'cred-mesh'}{'rotation_log'}       = [];
$data{'cred-mesh'}{'cfg'}{'audit_log'}   = 'audit.log';
$data{'cred-mesh'}{'cfg'}{'grants_file'} = 'grants';
$data{'cred-mesh'}{'cfg'}{'grant_users'} = 'admin unix-admin';
$data{'cred-mesh'}{'grants'}             = {};

my $audit = sub { $files{'audit.log'} // '' };
my $cmd   = sub {
    my ( $name, $args ) = @ARG;
    local $call = { 'args' => $args };
    return $code{"cred-mesh.cmd.$name"}->();
};
my $resolve = sub {
    my ( $caller, $slot ) = @ARG;
    my $r = $code{'cred-mesh.resolve'}->( { 'args' => "$caller $slot" } );
    return ref $r eq 'HASH' && $r->{'mode'} eq 'size' ? TRUE : FALSE;
};

$code{'cred-mesh.register'}->(
    {   'slot'      => 'proxy.exit-a',
        'type'      => 'api-key',
        'consumers' => [qw| proxy |],
    }
);
$code{'cred-mesh.register'}->(
    { 'slot' => 'proxy.exit-b', 'type' => 'api-key', 'holder' => 'proxy' } );
$store{$ARG} = "value-$ARG" for qw| proxy.exit-a proxy.exit-b |;

## console user without a grant : refused and audited ##
ok( !$resolve->( 'unix-admin', 'proxy.exit-a' ),
    'console user refused without grant'
);
ok( $audit->()
        =~ m|refused resolve proxy.exit-a unix-admin : not a consumer\n|,
    'refusal audited'
);

## who may grant : a plain user may not ##
my $r = $cmd->( 'grant', 'weather 12 weather proxy.exit-a resolve' );
ok( $r->{'mode'} eq 'false', 'non-granter may not grant' );
ok( $audit->() =~ m|grant-refused weather may not grant proxy.exit-a|,
    'refused grant audited' );

## admin console grants a console user ##
$r = $cmd->( 'grant', 'admin 12 unix-admin proxy.* resolve' );
ok( $r->{'mode'} eq 'true', 'admin grants resolve on a pattern' );
my ($id1) = ( $r->{'data'} // '' ) =~ m|^grant (\S+) |;
ok( defined $id1, 'grant id returned' );
ok( $resolve->( 'unix-admin', 'proxy.exit-a' ),
    'console user allowed with grant'
);
$code{'cred-mesh.rotate'}->(
    {   'caller'    => 'unix-admin',
        'slot'      => 'proxy.exit-a',
        'new_value' => 'x',
    }
);
ok( $store{'proxy.exit-a'} eq 'value-proxy.exit-a',
    'resolve-only grant does not rotate'
);

## grant store : native kv_block, 0600, round trip ##
my ($store_write) = grep { $ARG->[0] eq 'grants' } reverse @writes;
ok( $store_write && $store_write->[3] == 0600, 'grant store written 0600' );
ok( $files{'grants'} =~ m|^:\s+grant\.\Q$id1\E\.grantee\s+:\s+unix-admin|m,
    'grant store is kv_block' );
ok( $files{'grants'} !~ m|value-|, 'no value in the grant store' );
$data{'cred-mesh'}{'grants'} = undef;
$code{'cred-mesh.grants.load'}->();
ok( $data{'cred-mesh'}{'grants'}{$id1}{'scope'} eq 'proxy.*',
    'grant store loads back' );

## list-grants ##
$r = $cmd->( 'list-grants', 'admin 12' );
ok( ( $r->{'data'} // '' ) =~ m|\Q$id1\E\s+unix-admin\s+proxy\.\*|,
    'list-grants shows the grant' );
$r = $cmd->( 'list-grants', 'weather 13' );
ok( ( $r->{'data'} // '' ) eq 'no grants', 'others see no foreign grants' );

## revoke ##
$r = $cmd->( 'revoke', "weather 13 $id1" );
ok( $r->{'mode'} eq 'false', 'non-granter may not revoke' );
$r = $cmd->( 'revoke', "admin 12 $id1" );
ok( $r->{'mode'} eq 'true',                      'admin revokes' );
ok( !$resolve->( 'unix-admin', 'proxy.exit-a' ), 'refused after revoke' );
ok( $audit->() =~ m|grant-revoked \Q$id1\E unix-admin|, 'revoke audited' );

## expiry ##
$r = $cmd->( 'grant', 'admin 12 unix-admin proxy.exit-a resolve for 13' );
ok( $r->{'mode'} eq 'true', 'temporary grant for 13 minutes' );
my ($id2) = $r->{'data'} =~ m|^grant (\S+) |;
ok( $resolve->( 'unix-admin', 'proxy.exit-a' ), 'allowed before expiry' );
$now += 14 * 60 * 4200;
ok( !$resolve->( 'unix-admin', 'proxy.exit-a' ), 'expired grant refused' );
ok( !exists $data{'cred-mesh'}{'grants'}{$id2},  'expired grant removed' );
ok( $audit->() =~ m|grant-expired \Q$id2\E unix-admin proxy.exit-a resolve|,
    'expiry audited' );
$r = $cmd->( 'grant', "admin 12 unix-admin proxy.exit-a resolve until 5" );
ok( $r->{'mode'} eq 'false', 'until in the past refused' );

## session bound : bound to the grantee's presence ##
@sent = @timers = ();
$r    = $cmd->( 'grant', 'admin 21 unix-admin proxy.exit-a resolve session' );
ok( $r->{'mode'} eq 'true', 'session-bound grant' );
ok( $r->{'data'} =~ m|ends when unix-admin is gone|,
    'reply names the grantee binding' );
my ($id3) = $r->{'data'} =~ m|^grant (\S+) |;
ok( !exists $data{'cred-mesh'}{'grants'}{$id3}{'sid'}, 'no sid recorded' );
my ($sub_sent) = grep { $ARG->{'command'} eq 'subscribe-presence' } @sent;
ok( $sub_sent && $sub_sent->{'call_args'}{'args'} eq 'unix-admin',
    'presence of the grantee subscribed' );
ok( !( grep { $ARG->{'command'} eq 'list' } @sent ),
    'no session table poll' );
ok( scalar @timers, 'slow presence check armed' );
$r = $cmd->( 'grant', 'admin 21 unix-admin proxy.exit-a resolve session 21' );
ok( $r->{'mode'} eq 'false', 'a session id is refused, not ignored' );
$r = $cmd->( 'list-grants', 'admin 12' );
ok( $r->{'data'} =~ m|\Q$id3\E.*session : ends when unix-admin is gone|,
    'list-grants shows the binding' );

my $snap = sub {
    $code{'cred-mesh.handler.presence_snapshot'}->(
        {   'cmd'    => $ARG[0],
            'data'   => $ARG[1],
            'params' => { 'names' => ['unix-admin'] }
        }
    );
};
my $gone = sub {
    local $call = { 'args' => "$ARG[0] " . $b32->( $ARG[1] ) };
    return $code{'cred-mesh.cmd.presence-gone'}->();
};
my $grant_of = sub { $data{'cred-mesh'}{'grants'}{ $ARG[0] } };

$snap->( 'TRUE', 'present unix-admin ' . $b32->( $now - 4200 ) );
ok( $grant_of->($id3)->{'bound_since'} == $now - 4200,
    'snapshot records the grantee since' );
ok( $resolve->( 'unix-admin', 'proxy.exit-a' ),
    'allowed while the grantee is present'
);

@sent = ();
$snap->( 'FALSE', 'command not found' );
ok( $grant_of->($id3), 'refused subscription drops nothing' );
ok( $data{'cred-mesh'}{'presence'}{'fallback'}, 'fallback noted' );
ok(
    (   grep {
                    $ARG->{'command'} eq 'present'
                and $ARG->{'call_args'}{'args'} eq 'unix-admin'
        } @sent
    ),
    'present asked as fallback'
);

$gone->( 'weather', $now + 4200 );
ok( $grant_of->($id3), "another user's gone notice does not end it" );
$gone->( 'unix-admin', $now - 8400 );
ok( $grant_of->($id3), 'stale gone notice ignored' );
$gone->( 'unix-admin', $now + 4200 );
ok( !$grant_of->($id3), 'gone notice ends the grant' );
ok( !$resolve->( 'unix-admin', 'proxy.exit-a' ), 'refused after gone' );
ok( $audit->() =~ m|grant-ended \Q$id3\E unix-admin .*: unix-admin gone\n|,
    'gone end audited' );

## two grantees in one size snapshot ##
$r = $cmd->( 'grant', 'admin 21 unix-admin proxy.exit-a resolve session' );
my ($id7) = $r->{'data'} =~ m|^grant (\S+) |;
$r = $cmd->( 'grant', 'admin 21 unix-ops proxy.exit-a resolve session' );
my ($id8) = $r->{'data'} =~ m|^grant (\S+) |;
$snap->(
    'SIZE',
    'present unix-admin '
        . $b32->( $now - 4200 ) . "\n"
        . 'gone unix-ops '
        . $b32->( $now + 4200 ) . "\n"
);
ok( $grant_of->($id7) && !$grant_of->($id8),
    'size snapshot : each row applied'
);
delete $data{'cred-mesh'}{'grants'}{$id7};

## gone and back between two checks ##
$r = $cmd->( 'grant', 'admin 21 unix-admin proxy.exit-a resolve session' );
my ($id5) = $r->{'data'} =~ m|^grant (\S+) |;
$snap->( 'TRUE', 'present unix-admin ' . $b32->( $now - 4200 ) );
$snap->( 'TRUE', 'present unix-admin ' . $b32->( $now - 4200 ) );
ok( $grant_of->($id5), 'same since keeps the grant' );
$snap->( 'TRUE', 'present unix-admin ' . $b32->( $now + 8400 ) );
ok( !$grant_of->($id5), 'another since ends the grant [ gone and back ]' );
ok( $audit->() =~ m|grant-ended \Q$id5\E .*gone and back|,
    'gone and back audited' );

## grantee absent at grant time ##
$r = $cmd->( 'grant', 'admin 21 unix-admin proxy.exit-a resolve session' );
my ($id6) = $r->{'data'} =~ m|^grant (\S+) |;
$snap->( 'TRUE', 'gone unix-admin ' . $b32->( $now - 42000 ) );
$snap->( 'TRUE', 'unknown unix-admin' );
ok( $grant_of->($id6), 'absent grantee : older last_seen keeps the grant' );
$snap->( 'TRUE', 'present unix-admin ' . $b32->( $now + 4200 ) );
ok( $grant_of->($id6), 'first arrival after the grant keeps it' );

## present fallback : last_seen later than the start ends it ##
my $ts = sub {
    my @t = CORE::localtime( $code{'base.n2u_time'}->( $ARG[0] ) );
    sprintf '%04d-%02d-%02d %02d:%02d:%02d', $t[5] + 1900, $t[4] + 1, $t[3],
        @t[ 2, 1, 0 ];
};
my $present = sub {
    $code{'cred-mesh.handler.present'}->(
        {   'cmd'    => $ARG[0],
            'data'   => $ARG[1],
            'params' => { 'user' => 'unix-admin' }
        }
    );
};
$present->( 'FALSE', 'seen no such client' );
$present->( 'FALSE', 'FALSE command route collapsed' );
ok( $grant_of->($id6), 'unparsed present answers end nothing' );
$present->( 'FALSE', 'last seen ' . $ts->( $now - 42000 ) );
ok( $grant_of->($id6), 'last_seen before the start keeps the grant' );
$present->( 'TRUE', 'present since ' . $ts->( $now + 4200 ) );
ok( $grant_of->($id6), 'same since by whole second keeps the grant' );
$present->( 'FALSE', 'last seen ' . $ts->( $now + 42000 ) );
ok( !$grant_of->($id6), 'last_seen later than the start ends the grant' );

## zenka delegation : holder proxy delegates its slot to transport ##
ok( !$resolve->( 'transport', 'proxy.exit-b' ),
    'zenka without delegation refused'
);
$r = $cmd->( 'grant', 'proxy 30 transport proxy.exit-b resolve session' );
ok( $r->{'mode'} eq 'true', 'holder zenka delegates its own slot' );
my ($id4) = $r->{'data'} =~ m|^grant (\S+) |;
$r = $cmd->( 'grant', 'proxy 30 transport proxy.exit-a resolve' );
ok( $r->{'mode'} eq 'false', 'holder may not delegate a foreign slot' );
ok( $resolve->( 'transport', 'proxy.exit-b' ), 'delegated zenka resolves' );
$gone->( 'proxy', $now + 4200 );
ok( $resolve->( 'transport', 'proxy.exit-b' ),
    'delegation is bound to the grantee, not the granter'
);
$gone->( 'transport', $now + 4200 );
ok( !$resolve->( 'transport', 'proxy.exit-b' ),
    'delegation ends when the delegated zenka is gone'
);
ok( !exists $data{'cred-mesh'}{'grants'}{$id4}, 'delegation removed' );

## rotate grant ##
$r = $cmd->( 'grant', 'admin 12 unix-admin proxy.exit-a rotate' );
$code{'cred-mesh.rotate'}->(
    {   'caller'    => 'unix-admin',
        'slot'      => 'proxy.exit-a',
        'new_value' => 'new-a',
    }
);
ok( $store{'proxy.exit-a'} eq 'new-a', 'rotate grant rotates' );
ok( !$resolve->( 'unix-admin', 'proxy.exit-a' ),
    'rotate grant does not resolve' );

ok( !( grep {m|value-|} map { $ARG->[1] } @writes ),
    'no credential value written anywhere'
);

say sprintf '%s : %d checks, %d failed', $failed ? 'FAIL' : 'ok', $checks,
    $failed;
exit( $failed ? 1 : 0 );

#,,,.,..,,,,,,,,,,...,.,,,,.,,..,,..,,.,,,.,.,..,,...,...,.,,,,..,,..,,,,,,,.,
#OSEPF7RPASSRFTWVAKTR52VSFU6UF23KYQ3L3VDGHQ2Z4PF5DZDHSDDENVOFYXKLMXOR7DR4JFFWM
#\\\|OCCDM33HZEHJ4WM6H6T46T6XBW2U764RIYBKI7BRVULVYBZ3YVS \ / AMOS7 \ YOURUM ::
#\[7]UF4FGKI2JO6WZXKDMCC3OPEXPEGGS42T6CZIHQMACNXFYZPH3OBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
