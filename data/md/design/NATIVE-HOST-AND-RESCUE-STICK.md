# native host and rescue stick : one build from minimal to full

status : decisions of 2026-12-07, nothing of it built unless it says so. the
parts it rests on have their own documents : `VAULT-FORMAT.md` [ quiet archive,
built ], `LOGIN-SCREEN-ZENKA.md` [ built ], `N7FS-SPEC.md`.

## 1. the goal

everything lost but memory : a public download and remembered words lead back
to a working machine. the same build makes the rescue stick, a minimal set-up
and a full development machine -- each one the former, extended.

until the stick exists : a debian live stick, the public repository,
`bin/p7-deps install vault`, then `p7-vault restore-archive` [ not tested yet ].

## 2. the rescue stick

a regular `bin/p7-host-build` result : usb is one more target, as the raspberry
will be. stages, each one useful without the next :

1. boot : a generic system without personal secrets
2. unlock : words + key file open the quiet vault archive
3. personalise : a random key IN the vault opens a second archive [ account
   settings, ssh access, network ]
4. install : `p7-host-build` onto a real disk
5. refill : n7fs brings the data back from its holders

- the second archive is locked with a random key, never with the words : it
  cannot be guessed, and is replaced without touching the vault archive
- a new machine gets its OWN host identity. the archive carries one emergency
  ssh key the holders accept, revoked alone if exposed
- no disk encryption on the stick : what is secret on it is encrypted already.
  therefore unlocked files live in memory only [ section 6 ], no swap
- the download is unlisted, known by its address only. that keeps it out of
  sight and protects nothing : no password hash, no plain key in the image

## 3. usable from the first screen

readable and dark is a REQUIREMENT of the build, not a finishing touch : a
bright or tiny first screen has stopped a native install before.

- login and lock : the `login-screen` zenka [ start set `desktop-login` ], no
  other display manager. the desktop is the photonic profile
- boot menu and boot messages, before any zenka runs : dark, large text
- text size follows the screen, one key changes it
- test : sit down and work after the first boot, nothing adjusted

open : `p7-host-build` selects neither of the two yet, its boot menu and console
have no theme, the text size of `login-screen` on other screens is unchecked.

## 4. private data on an installed machine

the system partition stays plain and boots without a prompt. one encrypted
partition holds `/home` and `/data` with the n7fs store ; `login-screen` unlocks
it at login, its key protected by the passphrase [ not built ].

- kernel encryption, **twofish-xts, 256 bit** [ `-c twofish-xts-plain64 -s 512` ]
- **no AES anywhere** : the cipher of the key slots is given explicitly too ;
  adiantum is out, it uses AES inside. `p7-host-build` reads `luksDump` after
  formatting and refuses to go on when it names AES
- measured in memory, small 4 core N95 : 346 MiB/s encrypt, 361 MiB/s decrypt
  [ serpent-xts : 283 \ 259 ]. older laptops : measure first
- xts hides content and does not detect tampering : n7fs checksums do, for what
  is in the store
- n7fs itself encrypts remote copies only, `-local-encryption` is stored and not
  enforced

## 5. fast n7fs overlay

n7fs stays out of the path of everyday reads and writes :

- lower layer, read-only : an n7fs snapshot as ordinary files
- upper layer : a normal file system with the changes
- in the background n7fs stores the changes. a new lower layer is taken at the
  next boot or login, never under a mounted overlay

large files that change in place [ databases, vm disks, models ] stay outside :
the first change copies the whole file. open : sharing disk space between store
and lower layer.

## 6. memory file systems

the kernel keeps read files decrypted in its cache, which never goes to swap.
for private files that may end with the power : `tmpfs` with `noswap`, mode 0700
[ kernel >= 6.4 ]. swap is zram, no hibernation.

a future n7fs zenka, always present, manages them : it alone knows which files
have a safe copy.

- one made when the vault opens, emptied and removed at lock or log out
- the size limit follows free memory [ remount ], never below what is in use
- fetchable copies are dropped first, unsaved private files never
- changed files go to the encrypted store in the background and before shutdown
- files stay reachable while the zenka restarts : it manages mounts, no read or
  write passes through it

## 7. the root helper

mounting needs root, the zenka runs unprivileged. the established pattern : a
small child started before `root.drop_privs`, kept on a pipe [ the system zenka's
term child in `system.process.post_init`, `base.start.prio_child`,
`base.start.unlink_child`, the `login-screen` auth helper ].

narrower here, as a mount reaches further than a signal : a fixed set of verbs
[ make, resize, remove ], a NAME instead of a path, the directory and all mount
options built by the helper, sizes checked against a maximum.

## 8. order

1. `p7-host-build` : photonic, `desktop-login`, themed boot, twofish partition
2. the next native install as rehearsal of stage 4
3. the usb target, the second archive
4. n7fs zenka : memory file systems, then the overlay

#,,,,,...,,..,...,,,.,.,,,.,,,,,.,,.,,,..,,.,,..,,...,...,...,.,,,,,.,,,.,,..,
#S6KVGOVYZ2QP5WD5SETVUNTR7BPC6HJ5UXQIZGSS3UELES342JEGLNG2WMRK2724JWR57J5RXNAEG
#\\\|GSQDS7EKWFNAWPLHBVLIWA6Y32CJ2KXMYM3MWIN2LGJTEPCI4VC \ / AMOS7 \ YOURUM ::
#\[7]KSUDTTE53PNI7WWEBGD5APZPDUPVXPSX4WWZVI3G4B7VQ7QB6MCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
