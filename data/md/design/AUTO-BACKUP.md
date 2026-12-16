# auto backup : changes leave the machine by themselves, sealed

status : design 2026-12-16, nothing built. works in front of n7fs, whose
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

#,,.,,.,.,.,,,,,.,,.,,.,,,,,.,.,,,,.,,.,.,...,..,,...,...,,,,,...,,,,,.,,,.,,,
#LSGIKXXAA4KESRAX6S37AIDEOTHMQHUXSKYKET6BD2HEJKTY66NL5JII3CMUEEXLOW5CMWTG7WBU6
#\\\|BYPD772EYFV53CA7IMYGATK6VJQL7B74WMY2NALNK5WEOQS3CDG \ / AMOS7 \ YOURUM ::
#\[7]MWWSKOCVDVOGXDH7YAGFYW2S7YXVK6RRQK4HDEE64TPS34KIQ2CA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
