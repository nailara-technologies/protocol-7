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
## audited, a session-bound grant ends with its session, a zenka delegation
## works and ends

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
$code{'base.logs'}  = sub { push @logs, sprintf $ARG[1], @ARG[ 2 .. $#ARG ] };
$code{'base.ntime'} = sub {$now};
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

## session bound ##
@sent = @timers = ();
$r    = $cmd->( 'grant', 'admin 21 unix-admin proxy.exit-a resolve session' );
ok( $r->{'mode'} eq 'true', 'session-bound grant [ granter session ]' );
my ($id3) = $r->{'data'} =~ m|^grant (\S+) |;
ok( $data{'cred-mesh'}{'grants'}{$id3}{'sid'} eq '21',
    'bound to the granter sid' );
ok( ( grep { $ARG->{'command'} eq 'list' } @sent ), 'session table asked' );
ok( scalar @timers,                                 'poll timer armed' );
my $table = "usid proto type mode uname since\n  21  unix  user "
    . " x  admin  1.0\n  30  unix  zenka x  proxy  1.0\n";
$code{'cred-mesh.handler.sessions'}
    ->( { 'cmd' => 'SIZE', 'data' => $table } );
ok( $data{'cred-mesh'}{'grants'}{$id3}{'bound_uname'} eq 'admin',
    'bound session user learned' );
ok( $resolve->( 'unix-admin', 'proxy.exit-a' ),
    'allowed while session lives' );
$code{'cred-mesh.handler.sessions'}->( { 'cmd' => 'FALSE', 'data' => '' } );
ok( exists $data{'cred-mesh'}{'grants'}{$id3},
    'failed session query drops nothing'
);
$code{'cred-mesh.handler.sessions'}->(
    {   'cmd'  => 'SIZE',
        'data' => "  21  unix  user  x  weather  1.0\n "
            . " 30  unix  zenka x  proxy  1.0\n"
    }
);
ok( !exists $data{'cred-mesh'}{'grants'}{$id3},
    'reused sid of another user ends the grant'
);
ok( !$resolve->( 'unix-admin', 'proxy.exit-a' ),
    'refused after session end' );
ok( $audit->() =~ m|grant-ended \Q$id3\E .* session 21|,
    'session end audited' );

## zenka delegation : holder proxy delegates its slot to transport ##
ok( !$resolve->( 'transport', 'proxy.exit-b' ),
    'zenka without delegation refused'
);
$r = $cmd->( 'grant', 'proxy 30 transport proxy.exit-b resolve session 30' );
ok( $r->{'mode'} eq 'true', 'holder zenka delegates its own slot' );
my ($id4) = $r->{'data'} =~ m|^grant (\S+) |;
$r = $cmd->( 'grant', 'proxy 30 transport proxy.exit-a resolve' );
ok( $r->{'mode'} eq 'false', 'holder may not delegate a foreign slot' );
$code{'cred-mesh.handler.sessions'}
    ->( { 'cmd' => 'SIZE', 'data' => $table } );
ok( $resolve->( 'transport', 'proxy.exit-b' ), 'delegated zenka resolves' );
$code{'cred-mesh.handler.sessions'}
    ->( { 'cmd' => 'SIZE', 'data' => "  21  unix  user  x  admin  1.0\n" } );
ok( !$resolve->( 'transport', 'proxy.exit-b' ),
    'delegation ends with the delegating session'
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

#,,,.,.,,,.,.,.,.,..,,..,,.,.,,,,,,..,.,,,..,,..,,...,..,,,,,,,..,.,,,,,,,...,
#XXXUU77WPRE7ETGDBM77NNIDQLNMVVSUJVU3MM3XUVFA75JZSRWJ5GESH7DWR6TQK27FXUI2EUW26
#\\\|CX7M7LJ5NINSGUDWHYTR4UMIB53E2KXYUXCWMX7RPN6LUYY2YQ7 \ / AMOS7 \ YOURUM ::
#\[7]HK3HBDU7N223B7FWENBNATUXNSL4VQEY7BY3LBCHWJYD52TVFSDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
