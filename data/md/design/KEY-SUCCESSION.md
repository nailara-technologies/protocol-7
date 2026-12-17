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

## the login side [ `AMOS7::KeySuccession::Host` ]

switched off unless the zenka says otherwise. off is the login as it always was : the
pinned key and nothing else, no file is read or written.

    plugin.auth.auth-keypair.succession_enabled = yes
    plugin.auth.auth-keypair.succession_auto    = <user> ..
    plugin.auth.auth-keypair.succession_static  = <user> ..

for a user in the second line an old key ends by itself after 34 days, for all others
only when an admin confirms it. the second line is only for keys that exist on one
machine : another one that was off meanwhile would be locked out. keys of users in the
third line stay as pinned, whatever is announced.

- the pinned key stays the anchor and is never rewritten. host, registry and
  authorization are checked with it as before, only the signature may come from a key
  that follows from it
- the store hangs on the pinned key : `~/.n/remote-keys/succession/<zenka>/<user>/<pin>/`.
  another pinned key starts without successors
- `~/.n/remote-keys/succession-known/` remembers which pins have a store. when a store is
  missing or damaged this user is refused : the pinned key could be a retired one. who
  saves or copies `remote-keys` takes all of it
- an older copy of the whole store is not recognized : after restoring `remote-keys`,
  look at each user with a successor and confirm again
- nothing of it may be writable for others or reached by a link
- a store is checked once and again only when its file changes, so a stranger cannot
  keep the zenka busy. the zenka never waits for a lock, it answers `ask again later`
- a client sends `key-succession <statement, base32>` after its login. the session must
  be bound, its key must still count, and the user needs the command in `access.users`
- taken steps, conflicts and refusals are logged at level 0, the same refusal once in 89
  minutes. cube raises the signal `auth.key` for each, `events` shows it as
  `notify.map` says

an admin looks and decides with `p7-keys succession <zenka>:<user>`, as the user that
owns the store : `confirm <step>`, `use-key <id>`, `pin-only`, `follow`, `forget`. a key
pinned by hand with `re-pin` counts alone, also when it had a successor once.

a plain `cube.reload` is needed for this code, `reload source` leaves the old login in
place. switching off brings the pinned key back, also a retired one.

what the sending side has to keep to, not built yet : the new key is safe on disk before
it is announced, the old key stays until EVERY host took the new one, and no other step
before that.

## what later slices add

the receivers one by one, then the senders. host-root last. until a receiver can follow, its key does
not rotate.

## not solved here

a stolen old key signs a valid successor. that needs an authority above it
[ host-root for services, an owner key for host-root ] and is a separate statement.
keys with a passphrase are never rotated by a timer, only reminded.

#,,..,.,.,,.,,,,,,,..,,.,,,..,..,,,,.,...,,..,..,,...,...,..,,...,,..,.,.,,.,,
#AZVMWUZ6HQDW4SXA2BPNC2G2BPGVUNDKQKIM57YORFODBLTODVNUH7F7ZPFYJRGDX327VKOUIQVKU
#\\\|6P5RGDPAEJEBA4WR6CCLAEYYNUNVVF2WOHZFKNNRKEZL5BYDQFT \ / AMOS7 \ YOURUM ::
#\[7]37MUAOGZXGPC36OINOOZOLERGWB7TDQU2P6CZALLNFSFWQ7LJSAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
