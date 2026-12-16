# auto backup : changes leave the machine by themselves, sealed

status : design 2026-12-16, slices 1 to 4 built [ one piece ; watcher, spool, restore ; remote holders ; growing
files ]. works in front of n7fs, whose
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

## watching the backup

- per set and holder : time of the last confirmed piece, size of the spool
- an alarm when changes wait longer than a limit, or no regular holder answers
- a restore test at intervals : it needs the private key, so it runs in an
  unlocked session and reminds when the last one is too long ago

## slices

1. seal and open one piece with the key pair, format and tests
2. watcher, spool and the attached disk, sets `memory` and `logins` first
3. remote holders, append-only receiver, confirmation
4. growing files by range, sets `claude` and `kimi`, vault file
5. alarm and status, restore command and its test
6. taking the pieces into n7fs

#,,,,,..,,...,,,,,..,,...,...,,,.,,,,,.,,,.,.,..,,...,...,...,..,,,.,,.,.,..,,
#27GD3NXHOFIUQUNFGSNUOLNQX4FNUYAHZSODVQSIND7KCZF3JVJXCJUQEDUJI37JXRATWHJTGPJYS
#\\\|U4M2D7CKWKXXWKGHUYVPFOA6GAJAJBOQWBF3ZVSCSAGNE2XWBW7 \ / AMOS7 \ YOURUM ::
#\[7]VFZ6Z2WZKFGJ5IID7W5ALOIV6K6SDFDW5QMEO4TV6X4Q24M5NWAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
