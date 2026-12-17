# the user root key : keys that sign keys [ design, step 1 built ]

one signed snapshot per user, instead of separate grants, blocks and policies.

## the snapshot

one signed object per user says everything : who may sign, which keys count. a host keeps the
newest valid one, replaced as a whole.

- format label, user id, time of signing [ ntime ], id of the snapshot before
- signers : name, category [ base \ authorize \ token ], public key
- machines : random installation id, display name, role [ login \ backup ], public key
- removed keys that must stay refused
- signatures over the same bytes : signer id, type. a new key also signs for itself

order is the ntime, at least the last one + 1, a time ahead of the clock is refused. the same
snapshot again changes nothing, an older one is ignored.

## what a change needs

the host compares new with current and asks for signatures by what differs.

| difference                       | needed                                |
|----------------------------------|---------------------------------------|
| one key less                     | any one signer                        |
| a new key, a new machine         | base + authorize, or base + token     |
| signers changed, removed key back| two different categories              |
| anything, on this host only      | admin on the host, never passed on    |

- a lost signer is replaced by the two others. it is never needed for its own replacement
- a whole machine is several removals or two categories, one signer cannot sweep
- 1 of 1 with today's pin is the start, nothing changes for a host until its owner raises it

## two snapshots after the same one

the one with two categories wins over the one with a single signer, else a thief of one key
could freeze everything by signing beside the owner. equal strength : the host keeps the
current one, accepts nothing new from either, raises the alarm. two categories over a snapshot
that names both as seen end it.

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
   file. a line that is not understood refuses, it never falls back. built
2. snapshot as a pure library with a table of all cases
3. host side below accepted_keys, off by default, test user
4. the agent operation
5. login keys per machine for a test user, then backups [ old signers stay for restores ]
6. update channels
7. passphrase for base, tokens last

#,,,.,.,,,,.,,.,.,,,,,...,,,.,,,.,,.,,.,.,,,,,..,,...,...,.,.,,,.,..,,...,,.,,
#V6SYHBVODWEZMUTSTMO3W64ODB5O7YLHC3BNZDRSFDLQSHRZ3ZIYBCEZCFTN5EENAU7XTPW5MTUC4
#\\\|UIQZIKBWHTZX4CTBQJALCFAXQGUVJFCC3B5A3Q56JM5EPYISSFA \ / AMOS7 \ YOURUM ::
#\[7]XDEIGD75KREKPQJ5FDUYZ5CWT5PBSZRI4KAQ4QL45F2HGNUKMMCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
