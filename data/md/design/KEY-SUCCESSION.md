# key succession : one key names the next

status : the statement and its check [ `AMOS7::KeySuccession` ], the v2 receiver
store [ `AMOS7::KeySuccession::Witness` ], and the pure accepted-key rule
[ `AMOS7::KeySuccession::Accept` ] have tests. no key is rotated, nothing uses them yet.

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
| `reintroduced_key` | the new key was used before, in any spelling |
| `times`, `not_yet_valid` | times out of order, or more than 300 s ahead |
| `old_signature`, `new_signature` | one of the two keys did not sign |
| `equivocation` | the old key has signed two successors for one step |

an old key plus a point of small order has other bytes, and the old secret still signs
for it. so keys are compared by their owner mark too [ `AMOS7::C25519::owner_mark` ] : an
x25519 result, where such points vanish.

the same statement again changes nothing, its signatures are checked all the same. equivocation needs the real signature of
the old key : nobody else can accuse it. the caller keeps that finding in the state,
which then refuses every statement for that sequence.

keys of small order verify nothing [ `AMOS7::N7FS::Sign` ] : no private key belongs
to them, and made-up signatures would pass.

## the witness of a receiver [ `AMOS7::KeySuccession::Witness` ]

one v2 file per identity and role in a directory of the caller. a first key is pinned
explicitly, never on first sight, and a pin is never replaced. the pin can start at a
later statement : `witness_anchor` verifies both signatures and the old key, and the
store retains that sequence and previous id. accepted statements are kept in full with
the receiver time `at`, so another receiver with the same pin can catch up from them.

- written under a lock to a temporary file, synced, renamed. a crash leaves the old or
  the new state
- damaged, shortened, unknown or missing after a pin : refused, never read as empty.
  an empty state would accept an old key again. the lock file remembers the pin
- `last_seen` never goes down. `witness_seen` writes only that watermark at most once
  every 13 hours ; event writes advance it with their receiver time
- active and late equivocations are distinct after reload. both signed statements are
  kept as evidence. refusals and conflict evidence have hard retained limits
- `witness_decide` keeps every `confirm`, `follow`, `pin-only`, and `use-key` event.
  choosing the second successor drops later steps on the displaced branch, so a new
  chain can continue from the chosen statement
- an older copy put back over the store is not noticed here. the head [ sequence, id ]
  is there to be compared elsewhere

## accepted keys and the next step [ `AMOS7::KeySuccession::Accept` ]

`accepted_keys` takes the pin, a loaded record [ or an explicit absent marker ], the
caller's time, and the host policy. it returns at most the newest key and its still
accepted predecessor, the state, clock status, and due notices. `step_allowed` returns
`waiting`, `conflict`, `pin-only`, or `clock`, or nothing when the next step is allowed.

the host ends an old key by admin confirmation or by its own 34-day auto policy ; a
statement's longer wish is capped at 90 days. a later stored step does not bypass an
earlier waiting period. an active conflict suspends the successor and keeps the old key
past its timer. admin `pin-only` always returns to the pin alone, and `follow` resumes
the retained chain. a clock before 2026 or behind `last_seen` ends nothing more and
refuses another step, but what had ended stays ended : a machine that starts in 1970
brings no retired key back.

- `witness_apply` asks `step_allowed` below its own lock : a chain in one call, or
  several callers at once, take one step
- the first proof of two successors counts. a second one would carry a later time and
  lift the conflict
- `witness_forget` starts over, for a pin replaced by hand or a clock that was far ahead
  once : the old store is kept beside, the pin alone counts until the next statement

## what later slices add

the receivers one by one, then the senders. host-root last. until a receiver can follow, its key does
not rotate.

## not solved here

a stolen old key signs a valid successor. that needs an authority above it
[ host-root for services, an owner key for host-root ] and is a separate statement.
keys with a passphrase are never rotated by a timer, only reminded.

#,,.,,,..,..,,,,.,,,,,...,,..,.,.,...,...,.,.,..,,...,...,.,.,,.,,.,,,.,.,,.,,
#3FXQSGMC75J5E66F7BCZBNURW5EAH2RWPELWK5GANAADPLJRITVYG3SQYBJBIRANJVGO3OUL375U6
#\\\|TIHRJTKM64YS7L46JGI6WANGDV2KGM3TETBELCNRMAMPBBLUKTH \ / AMOS7 \ YOURUM ::
#\[7]F5DDZL6KOAPXPZMNNR5LBZGSPKXC5VMMZSKVOIYEHUQYXCVOCSAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
