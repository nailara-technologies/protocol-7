#!/usr/bin/env perl
use v5.32;
use strict;
use warnings;
use bytes;
use English;

use Cwd qw| abs_path |;
use File::Spec;
use FindBin    qw| $RealBin |;
use File::Temp qw| tempdir |;

BEGIN {
    my $up_dir    = File::Spec->updir;
    my $root_path = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir( $RealBin, $up_dir, $up_dir )
        )
    );
    unshift @INC, File::Spec->catdir( $root_path, qw| data lib-path pm | );
    $main::root_path = $root_path;
}

use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;
use Crypt::Ed25519;
use Crypt::Misc;
use File::Spec::Functions qw| catdir catfile |;

use constant TRUE  => 5;
use constant FALSE => 0;

our %code;
our %data;
our %keys;
my $pass = 0;
my $fail = 0;

sub ok ($;$) {
    my ( $condition, $label ) = @ARG;
    if ($condition) { $pass++; say "  ok   : $label"; return }
    $fail++;
    say "  FAIL : $label";
    return;
}

sub compile_module {
    my $name = shift;
    my $path = File::Spec->catfile( $main::root_path, 'src', $name );
    open my $fh, '<:raw', $path or die "cannot read $path : $!";
    my $source = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> };
    close $fh;
    my $translated = p7_syntax__translate($source);
    my $cref = eval "no bytes; sub {\n# line 1 \"$name\"\n$translated\n}";
    die "compile failed for $name : $EVAL_ERROR" if not defined $cref;
    $code{$name} = $cref;
    return;
}

my $home = tempdir( 'p7-auth-arrival-XXXXXXXX', TMPDIR => 1, CLEANUP => 1 );
my $host_cfg = catdir( $home, qw| host-config | );
mkdir $host_cfg or die "mkdir $host_cfg : $!";

my $clock        = 1000;
my $host_root_id = 'A' x 77;
$code{'base.ntime.b32'}       = sub { return sprintf 'NT%06d', $clock++ };
$code{'base.ntime'}           = sub { return $clock };
$code{'base.host.config_dir'} = sub { return $host_cfg };
$code{'base.get_homedir'}     = sub { return $home };
$code{'base.logs'}            = sub {return};
$code{'base.log'}             = sub {return};
$code{'base.str.os_err'}      = sub { return "$OS_ERROR" };
$code{'crypt.C25519.cmd.host-root-id'}
    = sub { return { qw| mode | => qw| true |, qw| data | => $host_root_id } };
$code{'file.slurp'} = sub {
    my $path = shift;
    open my $fh, '<:raw', $path or return \'';
    my $content = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> };
    close $fh;
    return \$content;
};
$code{'crypt.C25519.key_vars'} = sub {
    return { qw| uid | => $EUID, qw| gid | => $EGID + 0 };
};

foreach my $module (
    qw| trust.key_id trust.statement trust.chain trust.verify
    authorization.owner_public_key authorization.decision_message authorization.verify_approval
    authorization.key_mapping authorization.buffer.arrive authorization.buffer.approve
    keystore.owner_dir keystore.role_link
    plugin.auth.auth-keypair.validate-incoming-tofu |
) {
    compile_module($module);
}

my ( $owner_pub, $owner_priv )
    = Crypt::Ed25519::generate_keypair( "\x11" x 32 );
my ($alice_pub) = Crypt::Ed25519::generate_keypair( "\x12" x 32 );
my ($bob_pub)   = Crypt::Ed25519::generate_keypair( "\x13" x 32 );
my ($carol_pub) = Crypt::Ed25519::generate_keypair( "\x14" x 32 );
my ($dave_pub)  = Crypt::Ed25519::generate_keypair( "\x15" x 32 );
my ( $other_pub, $other_priv )
    = Crypt::Ed25519::generate_keypair( "\x16" x 32 );
my $b32    = sub { Crypt::Misc::encode_b32r(shift) };
my $arrive = sub {
    my ( $pub, $channel, $source, $user, @extra ) = @ARG;
    return $code{'authorization.buffer.arrive'}->(
        {   qw| public_b32 |     => $b32->($pub),
            qw| channel |        => $channel,
            qw| source |         => $source,
            qw| requested_user | => $user,
            qw| requested_role | => qw| cube |,
            qw| now |            => 2000,
            @extra,
        }
    );
};

my $first = $arrive->( $alice_pub, qw| manual |, qw| console |, qw| alice | );
ok( $first->{'mode'} eq qw| true |, 'manual arrival accepted' );
ok( $first->{'data'}->{'type'} eq qw| key_arrival |,
    'entry type is key_arrival' );
ok( length( $first->{'data'}->{'fingerprint'} ) == 77,
    'full fingerprint stored' );
my $id = $first->{'data'}->{'id'};

my $duplicate
    = $arrive->( $alice_pub, qw| discover |, qw| lan |, qw| alice | );
ok( $duplicate->{'data'}->{'id'} eq $id, 'duplicate merged by fingerprint' );
ok( join( ',', $duplicate->{'data'}->{'channels'}->@* ) eq 'manual,discover',
    'channels appended'
);
ok( $duplicate->{'data'}->{'state'} eq qw| pending |,
    'duplicate count never approves' );
ok( $duplicate->{'data'}->{'first_seen'} == 2000
        && $duplicate->{'data'}->{'last_seen'} == 2000,
    'first and last seen retained'
);

my $unsigned
    = $code{'authorization.buffer.approve'}->( $id, 'A' x 103, 2001 );
ok( $unsigned->{'mode'} eq qw| false |
        && $unsigned->{'data'} =~ m|owner public key not configured|,
    'approval without owner key fails closed with clear reason'
);

$data{'authorization'}{'owner'}{'public_key'} = $b32->($owner_pub);
my $bad_sig = $b32->(
    Crypt::Ed25519::sign( 'wrong decision', $other_pub, $other_priv ) );
my $bad = $code{'authorization.buffer.approve'}->( $id, $bad_sig, 2001 );
ok( $bad->{'mode'} eq qw| false |
        && $data{'authorization.buffer'}->{$id}->{'state'} eq qw| pending |,
    'signature from another key refused'
);

my $message = $code{'authorization.decision_message'}
    ->( $data{'authorization.buffer'}->{$id} );
my $signature
    = $b32->( Crypt::Ed25519::sign( $message, $owner_pub, $owner_priv ) );
my $approved
    = $code{'authorization.buffer.approve'}->( $id, $signature, 2001 );
ok( $approved->{'mode'} eq qw| true |,
    'valid owner-signed approval accepted'
);
my $pin = catfile( $host_cfg, qw| auth remote-keys incoming alice.public | );
ok( -f $pin && !-l $pin, 'approval writes host-local public pin' );
my $link = catfile( $host_cfg,
    qw| auth remote-keys authorized cube alice.public | );
ok( -l $link && readlink($link) eq $pin,
    'approval reuses authorized role link'
);
ok( $code{'file.slurp'}->($pin)->$* eq $b32->($alice_pub) . "\n",
    'only public half stored' );

$host_root_id = 'B' x 77;
my ( $replay, $replay_reason )
    = $code{'authorization.verify_approval'}
    ->( $data{'authorization.buffer'}->{$id}, $signature );
ok( !$replay && $replay_reason =~ m|owner signature not valid|,
    'owner approval cannot be replayed on another host-root id'
);
$host_root_id = 'A' x 77;

my $home_remote     = catdir( $home,        qw| .n remote-keys | );
my $home_incoming   = catdir( $home_remote, qw| incoming | );
my $home_authorized = catdir( $home_remote, qw| authorized cube | );
mkdir catdir( $home, qw| .n | )                or die 'mkdir .n';
mkdir $home_remote                             or die 'mkdir remote-keys';
mkdir $home_incoming                           or die 'mkdir home incoming';
mkdir catdir( $home_remote, qw| authorized | ) or die 'mkdir home authorized';
mkdir $home_authorized                         or die 'mkdir home role';
my $home_pin = catfile( $home_incoming, qw| alice.public | );
open my $home_fh, '>:raw', $home_pin or die "write $home_pin : $!";
print {$home_fh} $b32->($alice_pub), "\n";
close $home_fh;
open my $host_fh, '>:raw', $pin or die "write $pin : $!";
print {$host_fh} $b32->($dave_pub), "\n";
close $host_fh;
my $cross_registry
    = $code{ 'plugin.auth.auth-keypai' . 'r.validate-incoming-tofu' }
    ->( 7, qw| cube alice |, $b32->($alice_pub), qw| peer |, 42 );
ok( $cross_registry == 1,
    'home pin A stays unapproved when host registry approved key B' );

$data{'authorization'}{'buffer'}{'rate_limit'} = 1;
my $rate_first
    = $arrive->( $bob_pub, qw| manual |, qw| limited |, qw| bob | );
my $rate_next
    = $arrive->( $dave_pub, qw| manual |, qw| limited |, qw| dave | );
ok( $rate_first->{'mode'} eq qw| true |
        && $rate_next->{'mode'} eq qw| false |
        && $rate_next->{'data'} =~ m|rate limit|,
    'new arrivals rate limited per source'
);
delete $data{'authorization'}{'buffer'}{'rate_limit'};

my $statement = $code{'trust.statement'}->(
    qw| build |,
    {   qw| issuer_pub |  => $owner_pub,
        qw| subject_pub | => $carol_pub,
        qw| name |        => qw| host.user.carol |,
        qw| not_before |  => 1000,
        qw| not_after |   => 3000,
        qw| scope |       => '',
    }
);
my $cert_sig = Crypt::Ed25519::sign( $statement, $owner_pub, $owner_priv );
my $wire = $code{'trust.statement'}->( qw| wire |, $statement, $cert_sig );
my $automatic = $arrive->(
    $carol_pub,  qw| discover |, qw| lan-carol |,
    qw| carol |, qw| chain |,    [$wire]
);
ok( $automatic->{'data'}->{'state'} eq qw| approved |
        && $automatic->{'data'}->{'decision'}->{'method'} eq
        qw| auto_owner_cert |,
    'owner-certified key is the sole automatic approval'
);

my $expiring = $arrive->( $dave_pub, qw| manual |, qw| expiry |, qw| dave | );
my $expired  = $code{'authorization.buffer.approve'}
    ->( $expiring->{'data'}->{'id'}, $signature, 2000 + 86400 );
ok( $expired->{'mode'} eq qw| false | && $expired->{'data'} =~ m|expired|,
    'expired entry cannot be approved' );

my $again = $arrive->(
    $carol_pub,  qw| discover |, qw| lan-carol |,
    qw| carol |, qw| chain |,    [$wire]
);
ok( $again->{'duplicate'}
        && $again->{'data'}->{'id'} eq $automatic->{'data'}->{'id'},
    'a certified key that comes again leaves no second entry'
);

my @pushed;
$code{'zenka.push'}         = sub { push @pushed, shift };
$code{'base.interval.next'} = sub { return 1000 };
## what is kept over a restart ##
my $kept;
$code{'file.zenka_dir.write'} = sub { $kept = $ARG[1]->$*; 5 };
$code{'file.zenka_dir.load'}  = sub { defined $kept ? \$kept : undef };
compile_module($ARG)
    foreach qw| authorization.buffer.keep authorization.buffer.resume |;

foreach my $name (qw| key-not-ours key-reconsider key-submit |) {
    my $path
        = File::Spec->catfile( $main::root_path, 'src',
        "authorization.cmd.$name" );
    open my $fh, '<:raw', $path or die "cannot read $path : $!";
    my $source = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> };
    close $fh;
    $code{$name}
        = eval 'sub { my $call = shift; '
        . p7_syntax__translate($source) . "\n}"
        or die "$name : $EVAL_ERROR";
}
$code{'base.ntime.b32'}
    = sub { return 'NTAAAA' . ( 'A' .. 'Z' )[ $clock++ % 26 ] };
my $new_run = sub {
    delete $data{'authorization.buffer'};
    return $code{'authorization.buffer.resume'}->(2010);
};

$data{'authorization.buffer'} = {};
my ($stranger) = Crypt::Ed25519::generate_keypair( "\x21" x 32 );
my ($guest)    = Crypt::Ed25519::generate_keypair( "\x22" x 32 );
my $sid = $arrive->( $stranger, qw| discover |, qw| s1 |, qw| stranger | )
    ->{'data'}->{'id'};
my $gid = $arrive->( $guest, qw| discover |, qw| s2 |, qw| guest | )->{'data'}
    ->{'id'};
ok( $code{'key-not-ours'}->( { 'args' => $sid } )->{'mode'} eq 'true',
    'a key can be refused' );
ok( $code{'authorization.buffer.keep'}->() && $new_run->() == 2,
    'an open and a refused key are there after a restart'
);
ok( $data{'authorization.buffer'}->{$sid}->{'state'} eq 'refused'
        && $data{'authorization.buffer'}->{$gid}->{'state'} eq 'pending',
    'each with its state'
);
my $back = $arrive->( $stranger, qw| discover |, qw| s1 |, qw| stranger | );
ok( $back->{'duplicate'} && $back->{'data'}->{'state'} eq 'refused',
    'the refused one comes again and is not asked about'
);
ok( $code{'authorization.buffer.approve'}->( $sid, 'A' x 103, 2011 )->{'data'}
        =~ m|not pending|,
    'a refused key cannot be approved'
);

my $good = $kept;
$kept = $good =~ s|state=pending|state=approved|r;
ok( $new_run->() == 1, 'the file never brings an approval' );
$kept = $good =~ s|format=key-arrivals-1|format=other|r;
ok( $new_run->() == 0, 'an unknown format is not read' );
$kept = $good =~ s|requested_user=guest|requested_user=../guest|r;
ok( $new_run->() == 1, 'a line with a bad name is left out' );
$kept = $good;
delete $data{'authorization.buffer'};
ok( $code{'authorization.buffer.resume'}->( 2000 + 86400 ) == 1,
    'an open key that expired meanwhile is gone, the refusal stays'
);

$new_run->();
ok( $code{'key-reconsider'}->( { 'args' => $sid } )->{'mode'} eq 'true'
        && $arrive->( $stranger, qw| discover |, qw| s1 |, qw| stranger | )
        ->{'data'}->{'state'} eq 'pending',
    'reconsidered : the key may ask again'
);
$data{'authorization'}{'buffer'}{'open_max'} = 2;
ok( $arrive->( $dave_pub, qw| discover |, qw| s3 |, qw| dave | )->{'data'}
        =~ m|too many|,
    'a flood of new keys ends at the limit'
);
ok( not(ref $code{'key-submit'}
        ->( { 'args' => 'guest cube ' . $b32->($guest) } )->{'data'} ),
    'a reply is text'
);

## the question in the menu ##
delete $data{'authorization'}{'buffer'}{'open_max'};
compile_module($ARG) foreach qw| authorization.question.text
    authorization.question.submit park.parse_args |;
my %call;
foreach my $name (
    qw| authorization.cmd.key-arrive authorization.cmd.key-answer
    authorization.cmd.key-not-ours protocol-7-menu.cmd.pending-question-add
    protocol-7-menu.cmd.pending-question-answer
    protocol-7-menu.cmd.pending-question-cancel |
) {
    open my $fh, '<:raw',
        File::Spec->catfile( $main::root_path, 'src', $name )
        or die "cannot read $name : $!";
    my $source = do { local $INPUT_RECORD_SEPARATOR = undef; <$fh> };
    close $fh;
    $code{$name}
        = eval 'sub { my $call = shift; '
        . p7_syntax__translate($source) . "\n}"
        or die "$name : $EVAL_ERROR";
}
$data{'authorization.buffer'} = {};
$data{'auth.rate'}            = {};
@pushed                       = ();
my ( $root_pub, $root_priv )
    = Crypt::Ed25519::generate_keypair( "\x31" x 32 );
my ($host_pub) = Crypt::Ed25519::generate_keypair( "\x32" x 32 );
my $vouch = $code{'trust.statement'}->(
    qw| build |,
    {   qw| issuer_pub |  => $root_pub,
        qw| subject_pub | => $host_pub,
        qw| name |        => qw| host-n.cube |,
        qw| not_before |  => time - 99,
        qw| not_after |   => time + 999,
        qw| scope |       => '',
    }
);
my $vouch_wire = $code{'trust.statement'}->(
    qw| wire |, $vouch, Crypt::Ed25519::sign( $vouch, $root_pub, $root_priv )
);
my $packet = join ' ', qw| host-n |, $b32->($host_pub), $vouch_wire,
    qw| 192.0.2.13 |;
$code{'authorization.cmd.key-arrive'}->( { 'args' => $packet } ) for 1 .. 3;
ok( @pushed == 1, 'three packets, one question' );

my $asked   = $pushed[0]{'args'}{'args'};
my $root_id = $code{'trust.key_id'}->($root_pub);
ok( $asked =~ s{[ |]}{}gr =~ m|\Q$root_id\E|,
    'it shows the host root, as host-root-id does'
);
ok( $asked =~ m|192\.0\.2\.13|, 'and the address' );

## the menu : stubs for its surface, its own parsing ##
my @answer;
$code{"protocol-7-menu.$ARG"} = sub {5}
    foreach qw| pending-save pending-indicator-update decision.raise |;
$code{'protocol-7.route-send'}                = sub { push @answer, shift };
$code{'base.time'}                            = sub {1};
$data{'protocol-7-menu'}{'pending-questions'} = [];
compile_module('protocol-7-menu.answer.deliver');
my $menu = sub {
    my ( $command, $args ) = @ARG;
    $code{"protocol-7-menu.cmd.pending-question-$command"}
        ->( { 'args' => $args } );
};
my $open = $data{'protocol-7-menu'}{'pending-questions'};
ok( $menu->( 'add', $asked )->{'mode'} eq 'true' && $open->@* == 1,
    'the menu takes the question' );
ok( join( '|', $open->[0]{'options'}->@* ) eq 'later|not ours|add',
    'with its three answers' );
$menu->( 'add', $asked );
ok( $open->@* == 1, 'asked again : still one question' );

my $nid = $open->[0]{'id'};
$menu->( 'answer', "$nid not ours" );
my ($reply) = grep { $ARG->{'command'} =~ m|key-answer| } @answer;
ok( $reply && $reply->{'call_args'}{'args'} eq "$nid not ours",
    'the answer goes to the zenka that asked' );
my $entry = $data{'authorization.buffer'}{$nid};
$code{'authorization.cmd.key-answer'}->( { 'args' => "$nid add" } );
ok( $entry->{'state'} eq 'pending', 'add alone lets nobody in' );
ok( $code{'authorization.cmd.key-answer'}->( { 'args' => "$nid approve" } )
        ->{'mode'} eq 'false' && $entry->{'state'} eq 'pending',
    'an invented answer is refused'
);
$code{'authorization.cmd.key-answer'}->( $reply->{'call_args'} );
ok( $entry->{'state'} eq 'refused', 'not ours refuses it' );
@pushed = ();
$code{'authorization.cmd.key-arrive'}->( { 'args' => $packet } );
ok( @pushed == 0, 'and it is not asked about again' );

$menu->( 'add', $asked );
ok( $menu->( 'cancel', $nid )->{'mode'} eq 'true' && $open->@* == 0,
    'a question can be taken back' );
$menu->( 'add', 'type=choice question="x" id=a answer-to="v7-zenki.x; y"' );
ok( not( exists $open->[0]{'answer-to'} ),
    'a wrong target for the answer is dropped'
);

say sprintf ': %d passed, %d failed', $pass, $fail;
exit( $fail ? 1 : 0 );

#,,..,,,,,.,.,.,,,,,,,,..,..,,,,.,..,,,..,.,.,..,,...,...,..,,.,.,,..,...,.,.,
#22UPZPROHLXWU5PS7R2X5UQSKR6CKT46DSLGJHLNTYXOKO23L4GYODEE7VJCJRSXCXVTZ7IRDSXEE
#\\\|6WB54LGQH3LVO5AT5VU3YKOPSEQBUO656HVDUN7JPANCWJX4LES \ / AMOS7 \ YOURUM ::
#\[7]6MXZFW5ULCH6QS3CIF3SHXGLSXZQ7KRHAGLK4FHLSFD5LN7CHABA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
