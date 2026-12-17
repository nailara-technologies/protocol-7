# redundancy map : where copies are missing, seen before lists are compared

status : design, nothing built. owner thread 2026-12-17, numbers from a calculation with
made-up and public data of the same day. its neighbour is `VERIFICATION-MAP.md` : that one
asks if a place on a device still reads well, this one if enough copies exist.

## the idea

- the first digits of a piece's content checksum are its cell. the same piece has the same
  cell on every disk, so maps can be laid over each other
- the map is coarse and only points. the exact index completes the few cells it points at :
  map + targeted reads is lossless, and equal parts cost almost nothing
- nothing is copied, deleted or called safe by the map alone

## a cell

| field    | size | what                                                             |
|----------|------|------------------------------------------------------------------|
| count    | 4    | pieces in it                                                     |
| sum      | 16   | keyed 128 bit checksums of them, added modulo 2^128              |
| checked  | 4    | the oldest check in it                                           |

- the count alone is not enough : one lost and one surplus piece cancel out. in the trial up
  to 8 % of the losses were hidden that way, with count and sum none
- added, not xor : two equal copies would cancel
- the key keeps others from computing a replacement that fits. its construction is open
- a cell above is the sum of the cells below : a completed region must add up to what the
  overview said

## steps

- one step for addresses : THREE base32 digits = 15 bits = a cube of 32 per side, one digit
  per axis. 3 digits = 32768 cells, 6 digits about a thousand million
- half steps for the view and for transport : one digit [ x 32 ], or one bit per axis
  [ x 8, the eight blocks of a node ]. one bit per axis is a correct sum, but no range of
  checksums : never an address
- 2 to 10 pieces in the last cell are sensible

## a region

completing is done per region, never for the whole set :

| region                | neighbours are                                                  |
|-----------------------|-----------------------------------------------------------------|
| cells of this map     | a range of checksums, good for comparing disks                  |
| cells of a device     | a stretch of the disk [ `VERIFICATION-MAP.md` ]                 |
| a folder \ a project  | scattered : a mask from the index, laid over either map         |

- states : `coarse`, `completed`, `aging`. only a completed region may decide something
- order : what differs, then where somebody zooms in, then at random and slowly
- image steps that mix neighbours [ blur, patches ] mean nothing on the checksum map

## balance as arithmetic

    sum over all places - wanted copies x everything that should exist = 0 = blue

- PLACES first : two disks of one machine or provider are one place. duplicates inside a
  place are taken out by the exact index before its map is made
- "wanted" differs by category : every piece goes into the second map as often as ITS
  category wants
- a disk that holds a part is compared with the map of what it SHOULD hold, from the
  placement and the receipts. compared with a full disk it would differ always
- not told yet is not lost : pieces newer than the last sync are kept apart
- a plan can be tried on the map before a byte moves. WHERE a copy goes is decided by the
  placement : category, size, quota, free space are not in the map

## which way to compare

bytes to find all differences, two disks, one million pieces :

| missing       | whole list | flat map | levels | bloom table |
|---------------|------------|----------|--------|-------------|
| 1             | 93 MB      | 25 MB    | 3 KB   | 6 KB        |
| 100           | 93 MB      | 25 MB    | 204 KB | 15 KB       |
| 10000         | 93 MB      | 28 MB    | 10 MB  | 1.5 MB      |
| the disk      | 93 MB      | 118 MB   | 119 MB | 150 MB      |

levels first : healthy disks stop at the root, that wins with many disks. the root also shows
when too much differs, then the list is sent. an invertible bloom table inside the regions
that differ is a later improvement, the trial knew the number of differences in advance.
these numbers assume a full copy in every place.

## the picture

- one signed number per cell, colour only when it is shown : 0 = blue. too few copies turn
  over violet and magenta to red, too many over cyan and green to yellow. never grey
- an alarm is also BRIGHTER than blue : in the first trial pictures a lost disk was the
  darkest and a surplus the brightest. and marked by shape, hue alone is not seen by everybody
- age lowers the brightness of blue only, never that of an alarm
- same data, same picture : the grid is fixed and only scaled
- a fingerprint for the eye, as in `bin/atom-delta-term` : the numbers as a quiet blue field,
  bright colours only for what happens. the checksum decides

an ICON needs a second picture : by checksum all healthy disks look alike. character = placed
by what belongs together [ folder, type, size, age ], health = the ring around it. private and
sealed disks show health only.

## the first view : the largest groups

the default overview, for making space and for looking over the distribution. groups [ category,
type, place, folder ] as blocks, the area is the space they take, the colour how well they are
covered. from the index alone, names and sizes : no content is read. a block opens into its
parts, down to the cells of the map.

## recycling

old data is not cleaned up, it is turned into something better : characters, backgrounds and
styles taken out of images, sources of a new version. it becomes redundant when its new form
exists, not before. so space comes back as a result of work, not of deleting.

| state        | means                                                              |
|--------------|--------------------------------------------------------------------|
| `source`     | still to be used, keeps the copies of its category                 |
| `extracted`  | new pieces name it as their origin, it stays as it is              |
| `recycled`   | the owner says the new form replaces it : one copy, then none      |

- new pieces name what they were made from, by checksum : the origin stays known when the old
  file is gone
- a piece is recycled only when every new piece made from it has its copies
- scaling down is a step in between : the small version is a new piece made from the large one
- layered files [ xcf ] hold more than their picture : layers, masks, text. what was taken out
  is listed, so what was not is seen
- the program proposes, the owner decides. nothing goes to `recycled` by itself

## 3d

the cubic space page [ v17 ] writes one base32 letter per axis, modulo 32, and reads a list of
addresses from `/indexcube` : the three digits above fit as they are. first : one cube, colour
from the map, the pointer names what is in the cell. open :

- beyond the edge addresses repeat : the next block could be the next disk
- its zoom levels step by 20 and 200, a cube inside a cell needs a step of 32
- the transport lattice uses three octets, 256 per side. two address systems, not to be mixed

## slices

1. a pure library : map of a list, per place, with levels ; compare two, name the cells that
   differ. tests with lost, surplus, cancelled, partly filled disks
2. a reader for one n7fs disk and the map it should have, a command that prints candidates
3. the picture, fixed scale, marks
4. compare between two hosts, root first
5. the 3d view, then icons

#,,,,,...,,,,,,.,,.,.,,,.,,..,,..,.,,,,,,,,..,..,,...,...,...,...,,,.,,,.,,,,,
#W5YTPNN37LMZT7MTC5LBP4FLGQFCY5VZXISEXLUYNVEM6OCX77QVW6HGDX6YVSQPVU3W3R6CW26B4
#\\\|W64UZYSF24CZ4F3R4KUC5547DEZZRLQETTUD6L4XMRZCZMHQOZM \ / AMOS7 \ YOURUM ::
#\[7]53IZXQ6XNCQRQQZLYCYHVJ3WRD6Y7WDHUFBB3EMUCGBSYAYHBUDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
