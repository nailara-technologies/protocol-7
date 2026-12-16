# key succession : one key names the next

status : slice 1, the statement and its check [ `AMOS7::KeySuccession`, tests
`bin/test-scripts/test-key-succession.pl` ]. pure functions : no file, no clock,
no key is rotated, nothing uses it yet.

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

## what later slices add

a durable witness per receiver, catching up after a long absence, the receivers one
by one, then the senders. host-root last. until a receiver can follow, its key does
not rotate.

## not solved here

a stolen old key signs a valid successor. that needs an authority above it
[ host-root for services, an owner key for host-root ] and is a separate statement.
keys with a passphrase are never rotated by a timer, only reminded.

#,,.,,.,.,...,,,,,..,,,.,,...,,..,,,,,...,,.,,..,,...,..,,...,,.,,,,.,...,,..,
#MA3HQOFFPINQJ2L5BEFQW3DWNTZJE55SAAUBSO7KOBAWR6RBA33NEIS3P25H5IB2SHFWIIOVNZA44
#\\\|P3PO5F4TOQABQ25Q62OWLVJN4Z3ZE5Y5LH774E6Q3YJOFIBGSQ5 \ / AMOS7 \ YOURUM ::
#\[7]2TVIH5GW63BJZYUGRCMSX6ABFBSMRSEL6GZ3VJI6SMDYSGXE42DI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
