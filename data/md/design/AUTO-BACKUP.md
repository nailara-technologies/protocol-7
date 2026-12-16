# auto backup : changes leave the machine by themselves, sealed

status : design 2026-12-16, slices 1 to 5 built [ one piece ; watcher, spool, restore ; remote holders ; growing
files ; alarms ]. works in front of n7fs, whose
sealing and placing need the root passphrase [ N7FS-SEALING.md ] and so
cannot run unattended.

## goal

- no manual sync : a settled change is on its holders within minutes
- a restored machine is interchangeable with the lost one : work continues
  from the restored state, without a new login and without the services a
  login would need at that moment
- a backup that stopped is noticed, a restore is proven, not assumed

## flow

1. a watcher zenka sees changes below the configured paths and waits until a
   file has settled [ base.interval.next, no fixed interval ]
2. the change is sealed to a public key : no passphrase on the machine, and
   the machine cannot open its own copies
3. the piece goes into a local spool, then append-only to every holder. a
   holder never deletes or replaces on request of the sender
4. each holder confirms by checksum [ BMW ]. unconfirmed pieces stay in the
   spool, a holder that was away catches up
5. at the next unlocked n7fs session the pieces are taken in, only then do
   they leave the holders' incoming area

append-only logs [ chat sessions ] send the added range, not the whole file.
a file that shrank or changed before the known end is sent anew.
databases need a consistent copy : their own backup call, never the live file.

## sets

each set has its own n7fs disk, retention and restore.

| set | holds | retention |
|---|---|---|
| `memory` | private notes, memory files not yet committed | long |
| `claude` | sessions, history, settings | long |
| `kimi` | sessions of both its versions, history, plans, database | long |
| `logins` | the login files of both agents | the last few versions |
| `vault` | the vault file, sealed once more | long |

programs, caches and lock files are in no set.

## logins

- saved by the watcher like any change : tokens are replaced regularly, a copy
  made at an occasional vault unlock would be stale when it is needed
- the newest version counts, old ones are dropped early : fewer copies of
  secrets
- never in the same set as the chats : a chat restore does not touch logins
- a restored login replaces the lost machine. whether two machines can use the
  same login at once depends on the service : not assumed
- restored with mode 0600 and the owner's user, before the agents start
- a login can still expire while nothing runs : the restore checks it and says
  so, it does not fail because of it

## keys

- the private recovery key : in the vault and offline, never readable on the
  machine that is backed up
- keys a new login cannot replace [ ssh, protocol-7 user keys, n7fs root ] : in
  the vault and offline
- the vault passphrase and the recovery key must exist outside the machine :
  otherwise the backup that holds the vault needs the vault to open it

## one sealed piece

`AMOS7::Backup::Piece`, tests `bin/test-scripts/test-backup-piece.pl`. not
frozen until the first piece goes to a holder.

| part | content |
|---|---|
| magic | `P7BK`, format byte 1 |
| label, set | `p7 backup piece:0001`, the set name [ each n/a* ] |
| ntime | 8 bytes, big endian |
| key mark | 16 bytes : which recovery key, not the key itself |
| signer | 32 bytes, ed25519 public key of the sending machine |
| once | 32 bytes, curve25519 public key made for this piece only |
| body | chunks of 1 MiB, each with its 16 byte tag |
| signature | 64 bytes, over label and BMW-384 of all bytes before it |

- a holder can read only the head : set, time and sender. path, machine name,
  mode, time of change and content are inside the body
- the body uses the n7fs content suite [ twofish-ctr, chacha20-poly1305 ]. its
  key comes from the shared curve25519 secret, the recovery key and the whole
  head, through labelled BMW-384 : a changed head opens nothing
- the chunk number and a last-chunk mark are authenticated : a missing or
  moved chunk is refused
- the piece id is the BMW-384 of the whole piece : holders confirm without a key
- sealing proves no origin, anybody with the public key can do it. so a restore
  accepts only pieces signed by a listed machine
- a piece holds at most 64 MiB, larger files go by range
- a piece cannot say that an older one is missing or that it is old itself :
  the restore compares times, the spool tracks what was confirmed

- opening refuses more than 64 MiB too, and a sender that is not listed before
  any hashing
- keys are overwritten after use, but copies made by perl or a library cannot be
  reached. so the watcher seals in a short-lived child process

signing key : the existing `<user>.base` key of the user the watcher runs as. it
has no passphrase, and `host-root` would need root. its backup signatures have
their own label. who steals it can forge pieces, not read any. a restore
accepts a LIST of public keys with their valid time, copy in the vault : the
key may change, older pieces must stay usable.

## the watcher

- zenka `backup`, runs as the owner of the data. it starts `bin/p7-backup run` as
  a child per pass, soon again after a change, rarer while nothing changes.
  keys and contents live only in that child
- enabled per host : `v7-zenki.host.zenki.enable = backup` in the host config
- a pass looks at inode, size and times of every file. the content counts : a
  touched file is not sent again. a file that just changed has to settle first
- links and special files are left out. a file is recorded as deleted only after
  a complete look at its directory, never because a directory is missing
- a holder is a directory with a mark and an id of its own [ `p7-backup holder
  <directory>` ]. without the mark, an unmounted disk for example, nothing is
  written there and pieces wait. another id than configured is refused
- a piece is placed whole, never over an existing one, and read back

`~/.n/backup/config`, kept outside the repository :

```
source          = <name of this machine>
set.memory      = ~/.n/private-notes
set.logins      = ~/.claude/.credentials.json
skip.memory     = *.tmp.*
holder.disk     = /<mount point>/p7-backup <id>
holder.far      = ssh:<host alias> <id>
holder.far.sets = memory logins          # optional, else every set
set.chats       = <directory>
grow.chats      = 377
recovery_public = <written by p7-backup keygen>
```

start : write the config, `p7-backup holder <directory>`, `p7-backup keygen` [ asks
for the vault passphrase ], enable the zenka. restore, into a new directory only :
`p7-backup restore <holder directory> <new directory> [ <set> ]`.

## names that are content checksums

a canonical 45 character `[A-Z2-7]` name, with an optional extension, claims the
unpadded base32 of BMW-224 of the content [ `bin/rename.bmw` ]. the last base32
character must be canonical too. a matching name is checked when the file is
sealed, using the bytes already read for that seal. a mismatch is still sealed,
never renamed or changed, and counted as `name_mismatch`. its encoded path stays
in `watch` as `name-mismatch` ; after 2 h it raises `alarm.name-mismatch`, shown
in status and raised like the other file alarms. it ends when a check finds the
content right again, or the path is renamed or gone. a set directory that is
missing or unreadable ends nothing : its files were not looked at.

unchanged known names get a slower look : oldest first, at most 13 files with a
1 s budget per pass, each again after four weeks. `~/.n/backup/names` is plain
native state, one `<b32 path> <last check time> [ bad ]` line per checked file :
the finding and its time in one write. the slow look comes after the delivery,
one large file may take longer than the budget. a failed
or unsettled read is no verdict and stays due. growing sets, sqlite databases
and files over the size limit are not name-checked : their sealed or partial
bytes are not the content such a name describes. an exact canonical name whose
resemblance is only coincidence cannot be told from a damaged content address,
so it is deliberately treated as a claim and alarms on mismatch. near-shaped
names, including non-canonical base32, make no claim.

## growing files

- `grow.<set> = <seconds>` in the config : a file that is written to all the time
  never settles, so its whole lines are taken, at most once in that time
- when everything before the known end is unchanged, only the added range is
  sent, else the file anew. checked over all of it, not only its length
- a file over 64 MiB goes as one whole piece and ranges, up to 1 GiB
- contents are packed before sealing when that saves a tenth [ field `pack` ]. a
  chat shrinks to a sixth or less. unpacking stops at 64 MiB per piece
- an sqlite file is copied by its own backup call, newest rows included.
  its `-wal`, `-shm` and `-journal` files are left out by themselves : restored next
  to the copy they would undo its newest rows. a change in `-wal` alone counts too
- restore starts at the last whole piece and adds the ranges in order. a range
  that came twice does no harm, a missing one is reported, the file is not
  passed off as whole
- content is packed with xz when that saves a tenth [ over 16 MiB in its fast mode ],
  with zlib where `Compress::Raw::Lzma` is missing. pieces made before 2026-12-17 are
  zlib and stay readable. measured : chats 34 % instead of 51 %, images 44..51 % instead
  of 57 %
- each piece names the size of the whole file. a lost last part leaves no gap, so the
  restore compares the size. pieces from before 2026-12-17 carry none : there a full last
  part of 64 MiB is reported. what is there of such a file stays as `<name>.incomplete`
- one pass gives each holder 144 s, news first. the rest goes on in the next pass
  [ status `catching-up-<pieces left>` ]
- a holder that was left out for a while, or got fewer sets, is filled again

## holders on other machines

- `bin/p7-backup-receive` there, the forced command of an ssh key that can do
  nothing else. one line of authorized_keys :
  `restrict,command="<path>/p7-backup-receive <directory> <signer key>" ssh-ed25519 ..`
  [ the signer key : `p7-backup signer` on the sending machine ]
- it knows two requests : is this piece here, and take this piece. nothing
  replaces, deletes, lists or reads back. it takes only pieces that match their
  name and are signed by that machine, and keeps 1 GiB of the disk free
- so a stolen ssh key fills no disk, and a taken-over sender can add pieces but
  not touch older ones
- a new holder first gets every older piece from a directory that has them, then
  whatever is new. a damaged copy is replaced by an intact one from another
  directory, or reported. if no configured holder is filled, all is sealed anew
- another machine is contacted only when there is something for it
- a restore needs the pieces as a directory : mount or copy them first

## holders

at least two, at least one at another place from the start. machines at the same
provider site, or in the same building, are one failure domain and count as one
copy. a disk attached to
the machine is a fast first copy, but root there can delete it : it never
counts as the only confirmed copy. machines that are often off join as
catching-up holders and raise no alarm.

`holder.<name>.rate = <megabytes per second>` limits what is sent to a holder on
another machine, for a line that must not be filled. without it there is none.

## watching the backup

- a pass decides what is wrong [ `alarm.<what>` in its report, also in `status` ],
  the zenka raises `backup.alarm`, again each day while it lasts, and
  `backup.well` after. how it is shown : `cfg/zenki/events/notify.map`

| what | when |
|---|---|
| `holder` | no answer for 26 h. `holder.<name>.alarm = <hours>`, 0 : often off, never |
| `damaged` | a holder has copies that are no longer whole, or lost ones that no directory can replace |
| `no-copy` | a piece to be sent has no intact copy, for 2 h |
| `not-readable`, `too-large` | files left out for 2 h |
| `name-mismatch` | content does not match its BMW-224 name, for 2 h |
| `not-filled` | no directory has the older pieces for a holder, for 2 h |
| `not-watched` | the outside watcher did not confirm for 8000 s |
| `state-lost` | `~/.n/backup/watch` was broken : put aside as `watch.broken`, delete it after a look |
| `restore-test` | the last restore without a refusal is 89 days ago |

- after a time without passes [ off, asleep ] holders and files get half an hour
  before they alarm
- every sealed piece is listed by name in `~/.n/backup/pieces/<set>` : what a holder
  should have cannot be learned from what it has
- every holder is asked at least each 13 h, also without news, and has to work out
  the checksum of 144 pieces, the next ones each time. so all copies are gone
  through in turn. a missing one is sent again. a damaged one stays [ nothing
  may be replaced there ] and alarms until someone looks at it
- the zenka cannot report its own end. a finished pass writes
  `/var/protocol-7/backup/last-pass`, and the watcher registry of the `system`
  zenka raises `watch.backup.stale` when that is older than 4181 s : crashed,
  stuck, config broken, never started. the time a machine was suspended does not
  count. to turn the backup off for good : `p7c system.watch-remove backup-stale`
- not covered : protocol-7 as a whole not running, or nobody at the screen

## slices

1. seal and open one piece with the key pair, format and tests
2. watcher, spool and the attached disk, sets `memory` and `logins` first
3. remote holders, append-only receiver, confirmation
4. growing files by range, sets `claude` and `kimi`, vault file
5. alarm and status, restore command and its test
6. taking the pieces into n7fs

#,,,.,...,,,,,,.,,.,.,...,.,.,...,.,.,,,.,,..,..,,...,...,...,..,,,..,,.,,.,.,
#JNUPLA3E54Y2HTI4TV7UGSEMYVAAAO326RNWKK44CBSHFWEN7EOEKKSC3QOLBPSHMZ27RUHEEAZ5I
#\\\|7WFX4T7XC6LJHOA76MFD4SHHUJYSYNVDJ3VRN3CTFFL2WZIIUKZ \ / AMOS7 \ YOURUM ::
#\[7]APFXJI3HQ4O4PTI26PO2FPXG4LMXLLFPIN7VV47RNOQU3C2UCADA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
