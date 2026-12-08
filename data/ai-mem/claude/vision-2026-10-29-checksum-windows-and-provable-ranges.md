---
name: vision-2026-10-29-checksum-windows-and-provable-ranges
description: 2026-10-29 owner + claude : <size>:<chksum> pairs, provably collision-free size ranges per checksum type [ enumeration vs pigeonhole ], collision-free BRANCHES [ uniqueness among actual siblings ], checksums of paths for routing, three window shapes [ fixed \ content-defined \ sliding ]
metadata:
  type: project
---

**checksum design notes [ 2026-10-29 ]** -- grew out of the TJ6 disk
capture [ bit-exact multi-source reconstruction, BMW-384 \ 512 proofs ].

- **identity** : bmw384 is the network-facing identity ; a distribution's
  signed hash [ sha256 .. ] is an ATTRIBUTE `{ algo, hash }` with a
  reverse lookup -- already so in data/md/design/OSF-CACHE-ZENKA.md
  'hash layers'. size travels with it [ `<anchor> <size> <bmw384>` ]
- **`<size>:<chksum>`** : removes the append-until-it-matches forgeries
  and is an instant pre-filter ; the generic collision strength still
  comes from the hash [ known collision attacks keep the length ]
- **provable ranges** : for n bytes there are 2^(8n) inputs -> enumerate
  and prove collision-free up to ~4-5 bytes ; once inputs outnumber
  outputs, collisions MUST exist [ short amos : corrected below, far
  less than 35 bits ; bmw384 : 48 bytes, not enumerable ]. a per-type
  profile : proven-free \ unknown \ guaranteed-colliding sizes
- **collision-free branches** : prove uniqueness among the ACTUAL members
  of a branch, at any size ; a collision splits one level deeper. the
  N7FS layout `<amos>/<bmw>/` is this [ todo 4EO ]. a parent that
  compresses its children's short checksums loses a leaf-level proof
- **checksums of checksums** : a checksum over a path names a route ;
  each hop decides on its prefix -- links VISION-ROUTES-AS-SIGNATURES.md
  and [[topic-checksum-parenting-namespace-trees]]
- **windows must be predictable** [ every holder builds the same tree ] :
  fixed [ disks, bit-exact proofs ; shift-sensitive ] \ content-defined
  [ rolling-hash boundaries, an insert changes only nearby windows ] \
  sliding [ rolling checksum, finds known data at ANY offset ; confirm
  with bmw384 ]. check which shape osf-cache.cmd.merkle uses before N7FS
  settles -- one rule set for both

## measured 2026-12-08 : what the 7 character amos checksum is good for

7 characters = 35 bits written, 32 used [ the last is A I Q Y ], and only
harmonically true values are accepted : it BEHAVES like 25.7 bits.

- decimal numbers 0 .. 3117 : no collision [ enumerated ]. first : 1196 and
  3118 = AVN76UQ. pairs up to 4 \ 5 \ 6 digits : 1 \ 88 \ 9025
- 50000 longer texts : 20 pairs, the same picture
- chance of any collision : 1 % at about 1000 members, 50 % at about 9000
- as a DISTRIBUTION it is excellent : the first 2 \ 3 characters over a
  million inputs are as even as chance [ chi2 \ df 1.05 \ 1.01 ]

| use | fits |
|---|---|
| spreading, sharding, position, colour, rhythm | yes, at any size : sharing a value is harmless there |
| name or id in a group, existence checked on create | yes, to a few thousand ; a collision goes one layer deeper |
| "same content, skip it" | small sets only, else a long bmw behind it |
| damage check | accidental damage : yes. a deliberate change : no |
| proof, identity, access | never alone |

**namespaces and paths** : all 7484 module names are collision free, 6
characters are enough [ bin/dev/check-name-collisions, part of the sign run ].
200000 real paths of 67 characters on average :

| | bytes | paths sharing a value |
|---|---|---|
| amos, over the whole path | 4 | 690 |
| amos, only within its own directory | 4 | 4 |
| BMW-L13 [ chk-sum.bmw.L13-str ] | 8 | 0, also with its first 10 characters |

L13 is for uniqueness. its FIRST characters are uneven [ the first 3 carry 5.8 of
15 bits : AAQ, ABQ lead ], so never shard by them : characters 7 .. 9 are even.
a checksum names a path, it does not give it back : one list has to exist.

related : todo TJ6 [ security \ forensics capture, disk reconstruction ],
[[vision-config-installer-zenka-landscape]] [ layer axis ]

#,,,,,...,,,,,.,,,...,.,,,..,,,,.,,..,.,,,,,,,..,,...,...,.,.,.,,,,,.,.,.,,,,,
#IXFWYQ6BXJI363TNPIT2Y27KEK4HALXQCSMYRO56OR7KMUH4V2Z5IQS3SUHBWRV7YAKGLFHDGEIZA
#\\\|DMNRU7LINY6UTI6KIGQZ23LX77JIBEKHRD7WAF572GR5OZ5PP2M \ / AMOS7 \ YOURUM ::
#\[7]NCQKBNGVCLHUWE6TBZL7ZTNHDZNX42TJ5X22YDOP5S2J3FAFLOAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
