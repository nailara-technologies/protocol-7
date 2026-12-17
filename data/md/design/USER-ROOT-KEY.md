# the user root key : keys that sign keys [ design, step 1 built ]

one signed snapshot per user, instead of separate grants, blocks and policies.

## the snapshot [ `AMOS7::KeySnapshot`, built as a pure library ]

one signed object per user says everything : who may sign, which keys count. a host keeps the
newest valid one, replaced as a whole.

- format label, user, time of signing [ ntime ], id of the snapshot before
- signers : name, category [ base \ authorize \ token ], public key
- keys : random installation id, role [ login \ backup ], public key, display name
- keys let in again after a removal, by name
- signatures over the same bytes : public key, type. a new key also signs for itself,
  a login key that becomes a signer once more

a host takes one after the other, each signed by the signers of the one it HAS : the new list
never decides about itself. whoever hands snapshots on keeps the ones in between too, a host
that was off asks for each [ `gap` ]. a time ahead of the clock by more than five minutes is
refused, an older one is ignored.

## what a change needs

| change                             | needed                                |
|------------------------------------|---------------------------------------|
| one key out [ a removal, below ]   | any one signer                        |
| everything else [ a new snapshot ] | signers of two different categories    |
| anything, on this host only        | admin on the host, never passed on    |

- with one category there is only that one to ask : 1 of 1 is today's pin, every host starts
  there and nothing changes until a second category is added
- a lost signer is replaced by the two others, it is never needed for its own replacement

## a removal

a small statement of its own : this key out, belonging to that snapshot, signed by one signer.
it is judged by the snapshot it belongs to, however many came after : what hosts know decides,
not the order it came in. a removed key stays out, also when a snapshot leaves it out and a
later one lists it again, until one says `readmit` for it by name.

- no limit per signer : a limit would depend on the order. so ONE stolen signer can take out
  every key, but never let one in. two other signers undo it, or the admin on the host
- a signer that was replaced still counts for the snapshots of its time. replacing a stolen
  one means : `readmit` every key that stays, then its removals are void
- a key that is login key and signer loses only its login. a signer goes with a new snapshot

## two snapshots after the same one

both with enough signatures : somebody else has the keys. the host notes the rival, raises the
alarm and goes on with its own chain. it does not stop : stopping would depend on the order
too, and would hand a thief a way to stop it. hosts that took different ones stay different
until the admin decides there. a rival with too few signatures changes nothing.

## what a host stores

pin, every snapshot since, one removal per key, the rival : as signed. `state_load` checks all
of it from the pin again, so a changed file lets nobody in. what it cannot see : an older copy
put back whole. the chain is not shortened [ a snapshot is small, changes are rare ].

## rotation

a machine rotates its OWN login key by the succession that is built : old and new both sign.
the snapshot names the machine's first key, the chain hangs below it. removing the installation
ends the whole chain, a thief's part too. both rotating = equivocation = alarm, as today.

- the overlap follows the epochs [ owner ] : announced in the current one, the old key ends
  when it is no longer current or previous AND the new one was used. smooth in normal use
- only the machine itself replaces its key. one that was off kept its last key and nobody
  moved on without it : it gets in after a year, with a notice, unless it was removed
- no base-only rotation : it would make a stolen base permanent

## tokens

1. wrapped random key, one wrap per device and one in the vault : recommended, can be recovered
2. made on demand from the secret answer + passphrase : nothing on disk, but the answer to the
   same challenge is always the same. who records it once together with the passphrase can
   compute ALL later keys, a counter does not help. a challenge that changes per key does, then
   each key needs its own touch : to be tested
3. a card that signs ed25519 itself : best where a device has it, type field

argon2id and hkdf exist in AMOS7::Vault.

## sign agent

signs only source files today. it needs an operation of its own : reads the snapshot, shows the
difference in words, signs exactly these bytes. no general "sign this".

## login

local distrust also applies to user logins [ it does not today ]. every login names key and
machine in its event. removing a key offers to end its open sessions.

## base is used in more places than logins and backups

session keys, discover packets, jobsite sync, indexcube, the default of sign_data. each gets a
key of its own role before base gets a passphrase. zenki under the service user sign with THAT
user's `.base`, the owner's is not involved there.

## order

1. logins and backups ask which key to use [ `AMOS7::KeyRole`, `crypt.C25519.role_key`, the
   login helper, `p7-backup` ]. `~/.n/user-keys/roles` names it, `<user>.base` without that
   file. a line that is not understood refuses, it never falls back. `p7-keys role`
   shows and sets it, renaming a key takes its roles along, removing one with a role is
   refused. built
2. snapshot as a pure library with a table of all cases. built
3. host side below accepted_keys, off by default, test user
4. the agent operation
5. login keys per machine for a test user, then backups [ old signers stay for restores ]
6. update channels
7. passphrase for base, tokens last

#,,.,,.,.,,,,,,,.,,..,.,.,...,,..,,,.,..,,.,.,..,,...,...,.,,,,,.,.,,,.,.,..,,
#BAL4PUX5D2HSJO52PMQOOJKCOSXFKFR43BEMV7DV37XBKKB5BWGYB4YUKQYXX4PMDY7EUGPLOVIFS
#\\\|IYCQAG74W7WOVJDXTGALNM4JNYMAXGQKIIAUAW7MYWUW3FFBWRU \ / AMOS7 \ YOURUM ::
#\[7]FMBCNQW5RU4LOL2YNYYBA3CZQQHT7FRZNPJRFSFBASRNPWTO3UCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
