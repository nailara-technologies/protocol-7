package AMOS7::KeySuccession;

## canonical p7 key rotation v1 statements and pure receiver verification.

use v5.32.0;
use utf8;
use strict;
use English;
use warnings;

use constant TRUE  => 5;
use constant FALSE => 0;

use Exporter;
use base qw| Exporter |;
use vars qw| @EXPORT_OK $VERSION |;

our $VERSION = qw| AMOS7::KeySuccession-VERSION.K2A2D4I |;

@EXPORT_OK = qw|
    build_statement
    parse_statement
    signed_bytes
    statement_id
    genesis_state
    verify_statement
    LABEL
    GENESIS
    MAX_STATEMENT
    MAX_FUTURE_SKEW
    |;

use AMOS7::C25519;
use AMOS7::N7FS       qw| b32 unb32 |;
use AMOS7::N7FS::Sign qw| verify |;
use AMOS7::N7FS::Sum  qw| bmw384_bytes bmw_b32 |;

use constant LABEL           => 'p7 key rotation v1';
use constant GENESIS         => 'genesis';
use constant MAX_STATEMENT   => 4096;
use constant MAX_FUTURE_SKEW => 300;
use constant MAX_UINT64      => '18446744073709551615';

my @BODY_ORDER = qw|
    label algorithm identity key_role old_pub new_pub sequence previous
    valid_from old_auth_until issued_at reason
    |;
my @WIRE_ORDER = ( @BODY_ORDER, qw| old_sig new_sig | );
my %REASON     = map { $ARG => TRUE } qw| scheduled manual recovery |;

sub _uint {
    my $value = shift // '';
    return FALSE if $value !~ m|\A\d{1,20}\z| or $value =~ m|\A0\d|;
    return FALSE
        if length($value) == length(MAX_UINT64)
        and $value gt MAX_UINT64;
    return TRUE;
}

sub _uint_compare {
    my ( $left, $right ) = @ARG;
    return length($left) <=> length($right)
        || $left cmp $right;
}

sub _next_sequence {
    my $value = shift;
    my @digit = split '', $value;
    my $carry = 1;
    for ( my $at = $#digit; $at >= 0 and $carry; $at-- ) {
        my $next = $digit[$at] + $carry;
        $digit[$at] = $next % 10;
        $carry = int( $next / 10 );
    }
    unshift @digit, $carry if $carry;
    return join '', @digit;
}

sub _skew_limit {
    my $added = shift;
    $added = _next_sequence($added) for 1 .. MAX_FUTURE_SKEW;
    return $added;
}

sub _identity {
    my $value = shift // '';
    return $value =~ m|\A[A-Za-z0-9][A-Za-z0-9_.:@-]{0,127}\z|;
}

sub _role {
    my $value = shift // '';
    return $value =~ m|\A[a-z][a-z0-9.-]{0,63}\z|;
}

sub _decode32 {
    my $text = shift        // '';
    my $raw  = unb32($text) // return undef;
    return undef if length($raw) != 32 or b32($raw) ne $text;
    return $raw;
}

sub _decode64 {
    my $text = shift        // '';
    my $raw  = unb32($text) // return undef;
    return undef if length($raw) != 64 or b32($raw) ne $text;
    return $raw;
}

sub _valid_previous {
    my $value = shift // '';
    return TRUE if $value eq GENESIS;
    my $raw = unb32($value) // return FALSE;
    return length($raw) == 48 && b32($raw) eq $value;
}

sub _body_error {
    my $record = shift;
    return 'label'    if ( $record->{'label'}     // '' ) ne LABEL;
    return 'encoding' if ( $record->{'algorithm'} // '' ) ne 'ed25519';
    return 'encoding' if not _identity( $record->{'identity'} );
    return 'encoding' if not _role( $record->{'key_role'} );
    return 'encoding' if not _uint( $record->{'sequence'} );
    return 'encoding' if not _valid_previous( $record->{'previous'} );
    foreach my $field (qw| valid_from old_auth_until issued_at |) {
        return 'encoding' if not _uint( $record->{$field} );
    }
    return 'encoding' if not $REASON{ $record->{'reason'} // '' };
    return;
}

sub _canonical_body {
    my $record = shift;
    return join '', map {"$ARG $record->{$ARG}\n"} @BODY_ORDER;
}

## names what was said, not how it was signed : another valid signature ##
## below the same statement is the same statement                       ##
sub statement_id {
    my $body = shift // '';
    $body =~ s|old_sig [A-Z2-7]+\nnew_sig [A-Z2-7]+\n\z||;
    return bmw_b32( bmw384_bytes($body) );
}

sub signed_bytes {
    return LABEL . "\0" . bmw384_bytes(shift);
}

sub build_statement {
    my %opt = @_;
    foreach my $side (qw| old new |) {
        my $signer = $opt{"${side}_signer"};
        die "key succession : no ${side} signer\n"
            if not ref $signer
            or not $signer->can(qw| public |)
            or not $signer->can(qw| sign |);
    }
    my $old_pub = $opt{'old_signer'}->public;
    my $new_pub = $opt{'new_signer'}->public;
    die "key succession : signer public key is not 32 bytes\n"
        if length( $old_pub // '' ) != 32
        or length( $new_pub // '' ) != 32;

    my $record = {
        'label'          => LABEL,
        'algorithm'      => 'ed25519',
        'identity'       => $opt{'identity'},
        'key_role'       => $opt{'key_role'},
        'old_pub'        => b32($old_pub),
        'new_pub'        => b32($new_pub),
        'sequence'       => $opt{'sequence'},
        'previous'       => $opt{'previous'},
        'valid_from'     => $opt{'valid_from'},
        'old_auth_until' => $opt{'old_auth_until'},
        'issued_at'      => $opt{'issued_at'},
        'reason'         => $opt{'reason'},
    };
    if ( my $error = _body_error($record) ) {
        die "key succession : invalid $error field\n";
    }
    my $body    = _canonical_body($record);
    my $signed  = signed_bytes($body);
    my $old_sig = $opt{'old_signer'}->sign($signed);
    my $new_sig = $opt{'new_signer'}->sign($signed);
    die "key succession : signer did not return 64 bytes\n"
        if length( $old_sig // '' ) != 64
        or length( $new_sig // '' ) != 64;

    my $wire
        = $body
        . 'old_sig '
        . b32($old_sig) . "\n"
        . 'new_sig '
        . b32($new_sig) . "\n";
    die "key succession : statement too large\n"
        if length($wire) > MAX_STATEMENT;
    return $wire;
}

sub parse_statement {
    my $wire = shift // '';
    return 'too_large' if length($wire) > MAX_STATEMENT;
    return 'encoding'  if utf8::is_utf8($wire);
    return 'encoding'  if $wire !~ m|\n\z| or $wire =~ m|\n\n\z|;
    return 'encoding'  if $wire =~ m|[^\x20-\x7e\n]|;
    my @lines = split m|\n|, $wire, -1;
    pop @lines;
    return 'encoding' if @lines != @WIRE_ORDER;

    my $record = {};
    foreach my $at ( 0 .. $#WIRE_ORDER ) {
        my $field  = $WIRE_ORDER[$at];
        my $prefix = "$field ";
        return 'encoding' if index( $lines[$at], $prefix ) != 0;
        $record->{$field} = substr( $lines[$at], length($prefix) );
    }
    return 'encoding' if _body_error($record);

    $record->{'old_pub_raw'} = _decode32( $record->{'old_pub'} )
        // return 'encoding';
    $record->{'new_pub_raw'} = _decode32( $record->{'new_pub'} )
        // return 'encoding';
    $record->{'old_sig_raw'} = _decode64( $record->{'old_sig'} )
        // return 'encoding';
    $record->{'new_sig_raw'} = _decode64( $record->{'new_sig'} )
        // return 'encoding';
    $record->{'body'}   = join( "\n", @lines[ 0 .. $#BODY_ORDER ] ) . "\n";
    $record->{'signed'} = signed_bytes( $record->{'body'} );
    $record->{'wire'}   = $wire;
    $record->{'id'}     = statement_id($wire);
    return $record;
}

sub _copy_plain {
    my $value = shift;
    return $value if not ref $value;
    if ( ref $value eq 'HASH' ) {
        return { map { $_ => _copy_plain( $value->{$_} ) } keys %{$value} };
    }
    if ( ref $value eq 'ARRAY' ) {
        return [ map { _copy_plain($_) } @{$value} ];
    }
    die "key succession : state must contain plain data only\n";
}

sub genesis_state {
    my %opt = @_;
    die "key succession : invalid genesis identity\n"
        if not _identity( $opt{'identity'} );
    die "key succession : invalid genesis role\n"
        if not _role( $opt{'key_role'} );
    die "key succession : genesis public key is not 32 bytes\n"
        if length( $opt{'current_pub'} // '' ) != 32;
    die "key succession : genesis public key is weak\n"
        if AMOS7::C25519::small_order( $opt{'current_pub'} );
    $opt{'sequence'} //= 0;
    $opt{'previous'} //= GENESIS;
    die "key succession : invalid genesis sequence\n"
        if not _uint( $opt{'sequence'} );
    die "key succession : invalid genesis previous id\n"
        if not _valid_previous( $opt{'previous'} );
    return {
        'identity'     => $opt{'identity'},
        'key_role'     => $opt{'key_role'},
        'current_pub'  => $opt{'current_pub'},
        'sequence'     => $opt{'sequence'},
        'previous'     => $opt{'previous'},
        'valid_from'   => 0,
        'old_keys'     => {},
        'equivocation' => {},
    };
}

sub _state_error {
    my $state = shift;
    return TRUE if ref $state ne 'HASH';
    return TRUE if not _identity( $state->{'identity'} );
    return TRUE if not _role( $state->{'key_role'} );
    return TRUE if length( $state->{'current_pub'} // '' ) != 32;
    return TRUE if AMOS7::C25519::small_order( $state->{'current_pub'} );
    return TRUE if not _uint( $state->{'sequence'} );
    return TRUE if not _valid_previous( $state->{'previous'} );
    return TRUE if ref( $state->{'old_keys'} ) ne 'HASH';
    return TRUE if ref( $state->{'equivocation'} ) ne 'HASH';
    return FALSE;
}

sub _signature_error {
    my $record = shift;
    foreach my $side (qw| old new |) {
        return "${side}_signature"
            if not verify( $record->{"${side}_pub_raw"},
            $record->{'signed'}, $record->{"${side}_sig_raw"} );
    }
    return;
}

sub verify_statement {
    my ( $state, $wire, $now ) = @ARG;
    return 'state' if _state_error($state);
    return 'time'  if not _uint( $now // '' );
    my $record = parse_statement($wire);
    return $record if not ref $record;

    my $same_sequence = $record->{'sequence'} eq $state->{'sequence'};
    if (    $same_sequence
        and $record->{'id'} eq $state->{'previous'} ) {
        my $wrong = _signature_error($record);
        return $wrong if defined $wrong;
        return _copy_plain($state);
    }
    return 'old_sequence'
        if _uint_compare( $record->{'sequence'}, $state->{'sequence'} ) < 0;
    return 'equivocation'
        if exists $state->{'equivocation'}{ $record->{'sequence'} };

    my $expected = _next_sequence( $state->{'sequence'} );
    return 'sequence'
        if not $same_sequence
        and $record->{'sequence'} ne $expected;
    return 'identity' if $record->{'identity'} ne $state->{'identity'};
    return 'role'     if $record->{'key_role'} ne $state->{'key_role'};

    ## a second successor for the step already taken : the key of that step ##
    ## has signed two, which only counts when its signature is real         ##
    if ($same_sequence) {
        my $signed = $state->{'old_keys'}{ $record->{'old_pub_raw'} };
        return 'old_key'
            if ref $signed ne 'HASH'
            or ( $signed->{'statement_id'} // '' ) ne $state->{'previous'};
        return 'old_signature'
            if not verify( $record->{'old_pub_raw'},
            $record->{'signed'}, $record->{'old_sig_raw'} );
        return 'equivocation';
    }
    return 'old_key'  if $record->{'old_pub_raw'} ne $state->{'current_pub'};
    return 'previous' if $record->{'previous'} ne $state->{'previous'};
    return 'reintroduced_key'
        if $record->{'new_pub_raw'} eq $state->{'current_pub'}
        or exists $state->{'old_keys'}{ $record->{'new_pub_raw'} };
    return 'times'
        if _uint_compare( $record->{'valid_from'},
        $record->{'old_auth_until'} ) > 0;
    return 'not_yet_valid'
        if _uint_compare( $record->{'valid_from'}, _skew_limit($now) ) > 0;
    my $wrong = _signature_error($record);
    return $wrong if defined $wrong;

    ## an old key in another spelling [ plus a small order point ] has     ##
    ## other bytes, and the old secret signs for it. last, as it costs the ##
    ## most                                                                ##
    my $mark = AMOS7::C25519::owner_mark( $record->{'new_pub_raw'} )
        // return 'new_signature';
    foreach
        my $known ( $state->{'current_pub'}, keys $state->{'old_keys'}->%* ) {
        return 'reintroduced_key'
            if $mark eq ( AMOS7::C25519::owner_mark($known) // '' );
    }

    my $next = _copy_plain($state);
    $next->{'old_keys'}{ $record->{'old_pub_raw'} } = {
        'sequence'       => $state->{'sequence'},
        'statement_id'   => $record->{'id'},
        'old_auth_until' => $record->{'old_auth_until'},
    };
    $next->{'current_pub'} = $record->{'new_pub_raw'};
    $next->{'sequence'}    = $record->{'sequence'};
    $next->{'previous'}    = $record->{'id'};
    $next->{'valid_from'}  = $record->{'valid_from'};
    return $next;
}

1;

#,,..,,.,,,,.,,,,,,,.,,,.,,..,...,,,.,.,.,.,,,..,,...,...,..,,,..,..,,...,,..,
#YSGG6GQVGDXO72HKSIOIWYNWVZ6CUDULNZNEW45DGERPTMEMBMOOCM5TN2WAIMYYJJ4BYLIK55GMC
#\\\|JUYKAUCK6DO4WC6FUVC3URAZWXRGQCWR4HGBPT6DU54YV3VT473 \ / AMOS7 \ YOURUM ::
#\[7]MW5V5DEZNHXNTADQSSHH7HIUUZOBYMLPMOP3MGVRA7PWX2BC6IAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
