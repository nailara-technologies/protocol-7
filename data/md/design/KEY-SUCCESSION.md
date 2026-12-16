# key succession : one key names the next

status : slices 1 and 2, the statement and its check [ `AMOS7::KeySuccession`, tests
`bin/test-scripts/test-key-succession.pl`, pure functions ] and the store of a receiver
[ `AMOS7::KeySuccession::Witness`, `test-key-succession-witness.pl` ]. no key is
rotated, nothing uses it yet.

## the statement

plain lines `<field> <value>`, in this order, each once, printable ascii, at most
4096 bytes. exactly one spelling is accepted : upper case base32 without padding,
numbers without leading zeros, a newline at the end.

    label algorithm identity key_role old_pub new_pub sequence previous
    valid_from old_auth_until issued_at reason old_sig new_sig

- both keys sign `p7 key rotation v1`, a zero byte and the bmw-384 of the lines
  before the signatures : the old key hands over, the new one proves it exists
- the id is the bmw-384 of the same lines, without the signatures. another valid
  signature below the same statement is no other statement
- `previous` is the id of the statement before it, `genesis` for the first

## what a receiver checks

it holds plain data : identity, role, current key, sequence, previous id, old keys.
`verify_statement( state, statement, now )` returns the next state, or one word :

| word | meaning |
|---|---|
| `too_large`, `encoding`, `time`, `state` | not readable, or called wrongly |
| `old_sequence`, `sequence`, `previous` | not the next step |
| `identity`, `role`, `old_key` | not for this key |
| `reintroduced_key` | the new key was used before |
| `times`, `not_yet_valid` | times out of order, or more than 300 s ahead |
| `old_signature`, `new_signature` | one of the two keys did not sign |
| `equivocation` | the old key has signed two successors for one step |

the same statement again changes nothing. equivocation needs the real signature of
the old key : nobody else can accuse it. the caller keeps that finding in the state,
which then refuses every statement for that sequence.

keys of small order verify nothing [ `AMOS7::N7FS::Sign` ] : no private key belongs
to them, and made-up signatures would pass.

## the witness of a receiver [ slice 2, `AMOS7::KeySuccession::Witness` ]

one file per identity and role in a directory of the caller. a first key is pinned
explicitly, never on first sight, and a pin is never replaced. accepted statements are
kept in full, so another receiver with the same pin can catch up from them ; a chain
keeps every verified step even when a later one fails. both statements of an
equivocation are kept.

- written under a lock to a temporary file, synced, renamed. a crash leaves the old or
  the new state
- damaged, shortened, unknown or missing after a pin : refused, never read as empty.
  an empty state would accept an old key again. the lock file remembers the pin
- an older copy put back over the store is not noticed here. the head [ sequence, id ]
  is there to be compared elsewhere
- a second successor is noticed at the newest step only. for an older step it is
  refused as `old_sequence`, without keeping it as evidence

## what later slices add

the receivers one by one, then the senders. host-root last. until a receiver can follow, its key does
not rotate.

## not solved here

a stolen old key signs a valid successor. that needs an authority above it
[ host-root for services, an owner key for host-root ] and is a separate statement.
keys with a passphrase are never rotated by a timer, only reminded.

#,,..,,,,,,..,..,,.,.,,,.,,..,,,.,...,..,,,.,,..,,...,...,..,,.,,,,..,,,,,,,.,
#EDB4OE7SEIF2QL3F24JMPJQKBYOI5PW7KGT6TOEFHXREBUSYHTL6INSIMCVJJOCNAVBAALIUPTAEG
#\\\|R5KDQXD2MMGYXVYRGSCF2EFGEVY6FNZ44RHPNS7UYCRDKW6ZR2S \ / AMOS7 \ YOURUM ::
#\[7]2ITR6DOPLEQ4XRVMZHV6CP6GM3OZLHHCOCLNP6WCNUYNHMAMI6DI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
