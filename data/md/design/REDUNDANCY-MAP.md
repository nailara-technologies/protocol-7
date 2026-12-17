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

## public copies count too

generated images that passed the quality threshold and have a category can become public data. who
keeps one [ a background someone likes, a cached part of a page ] is then a holder as well, and the
own copies can shrink :

- own copies = wanted - public copies, never below the floor of the category : 1 as the reference,
  0 only where the network itself keeps the reference
- a public copy counts after a check, not by its claim, and by place : many caches behind one
  provider are one place
- caches come and go : a public copy counts for less than a kept one, and only while its last check
  is recent
- two thresholds, so nothing is copied back and forth : an own copy is given up well above the
  wanted number, and mirrored back as soon as the number nears it, before the last ones are gone
- mirrored back only while the piece is still wanted ; else it may fade out, the recipe [ model,
  seed, prompt ] stays
- publishing cannot be taken back : a category is private until the owner opens it. personal, own
  work in progress and source material never become public by a rule

in the map a public share has its own hue, so a cell that is safe only thanks to others is visible.

## rings : fading instead of deleting

an image has rings of holders around its reference. each ring outward keeps fewer pixels, so a
deletion is a slow scaling down and can be turned back on the way :

- half the width and height per ring = a quarter of the pixels : all outer rings together cost about
  a third of the full image
- losing interest moves an image outward, ring by ring ; new interest moves it inward again
- inward from a full copy that still exists is exact. from a small one it is a new image : upscaled
  in the same style, or rendered again with the small one as reference, in a refreshed style
- a rescued image gets its own checksum and names its source and the step that made it. it never
  takes the place or the name of the original in the counts
- the last ring keeps a thumbnail and the recipe, small enough to never be deleted
- a progressive format [ jpeg xl ] can hold the rings in one file : an outer ring keeps its first
  part, so a checksum of that part is enough to check it
- only for images that can be made again. irreplaceable ones, and references whose fine detail
  counts [ fur ], do not fade

in the map an image that only exists further out is dimmer in its own hue, not missing.

### the last pixel is an address

two ring systems meet here, in opposite directions. on the colour wheel [ the 1x1 pixel of an image :
hue = angle, saturation = distance from the centre, then 2x2, 3x3 .. as the next rings ] detail grows
outward. among the holders it shrinks outward. an image that fades all the way keeps its innermost
pixel, and that is its place on the wheel : deletion ends in a direction, not in nothing.

- the small versions kept by outer rings are the index for similar images at the same time
- a rescue is a search from the core outward : colour, 2x2, 3x3 .. ends among the relatives of the
  image, they are references for rendering it again
- the pixel is a neighbourhood, never an identity : the checksum stays beside it as the name. mean
  colours crowd in the dull middle, those images part only in the next rings
- this is the dark core [ 'magnetar' ] of the earlier notes : nothing is shown there, everything is
  arranged around it, and storage grows with novelty instead of volume

earlier : `data/ai-mem/claude/topic-checksum-parenting-namespace-trees.md` [ colour wheel ],
`data/ai-mem/claude/project-2026-12-02-wan-video-frame-selection-design.md` [ dedup tree ],
`data/tasks/images-elfdb-feature-collection.md`.

### which steps : by purpose

the core ring is there already : `image.analyze.file` measures 1x1, 2x2 and 3x3 mean colours. what
follows it depends on the use, an index names its ladder and only equal ladders compare :

- threes [ 1, 3, 9, 27 ] : a centre cell at every level, thirds as in picture composition, 9x9 = each
  cell of a 3x3 divided again. for layout, similar images, spatial machine vision : a cell address is
  a place in the view [ upper left, centre .. ] and only the cells of interest are divided further
- twos [ 1, 2, 4, 8 .. ] : sizes to store and to fade, as progressive formats and block edges work
- each step of one ladder is computed exactly from the next finer one, between ladders it is not :
  3x3 is measured from the image, never from 2x2 or 4x4
- orientation : a square grid over a landscape or portrait image stretches its cells. the aspect ratio
  is kept beside it, and for vision the cells stay square : 3x3 on the centre plus cells at the two
  sides, or above and below
- moving images : the same cells over time, a change names the cell where something happened

## 3d

the cubic space page [ v17 ] writes one base32 letter per axis, modulo 32, and reads a list of
addresses from `/indexcube` : the three digits above fit as they are. first : one cube, colour
from the map, the pointer names what is in the cell. open :

- beyond the edge addresses repeat : the next block could be the next disk
- its zoom levels step by 20 and 200, a cube inside a cell needs a step of 32
- the transport lattice uses three octets, 256 per side. two address systems, not to be mixed

### a cell and its neighbours [ idea, no building step ]

3x3 in space is 3x3x3 : a centre and 26 neighbours, 6 across the faces [ the plus node ], 12 across
the edges, 8 across the corners [ the inverted node ]. comparing with them gives each cell a radial
view without a central eye : opposite sides = direction, the mean around = something is here, over
time = movement. the picture exists only in the field as a whole.

- centre + 6 faces = 7 : the smallest group for 5 of 7 about what happens at a place
- a cell sees one step. further = more hops, or the coarser level where one cell stands for 27
- two kinds of cube : by checksum neighbours are chance, good as independent witnesses, they show no
  shape. by position [ image, sensors, space ] neighbours are related, good for seeing

cells as an array [ idea ] : the streams of many cells, shifted in time and added, look in one
direction, other shifts of the same streams in another : one recording, many views, also later.

- sharpness comes from the widest distance between elements, 7 elements = 21 pairs
- near field = direction and distance, far field = direction only, a larger array moves the border out
- trunks bundle and fan out again, but keep the time of each stream or compare on the spot : an
  average has lost the direction
- the clocks decide : one ntime step [ 1 / 4200 s ] is about 8 cm of sound, radio needs far finer ones
- first test : microphones on several hosts, known places, one hand clap

## slices

1. a pure library : map of a list, per place, with levels ; compare two, name the cells that
   differ. tests with lost, surplus, cancelled, partly filled disks
2. a reader for one n7fs disk and the map it should have, a command that prints candidates
3. the picture, fixed scale, marks
4. compare between two hosts, root first
5. the 3d view, then icons

#,,,.,...,,.,,,,.,,,.,,,,,,,,,.,,,,.,,,,,,..,,..,,...,...,,,.,...,.,,,..,,.,.,
#PTF6DHENBPXISVC6HQKCFF3Z577KQIFLECNJQ6SQDEMTLYBF6MU6GZHAYAMPFV7ZC5V5P2MSCJVYK
#\\\|GECF5H5RGOITPOCPCZGOIRM3DLJ2PR62XRJ3VC5FTQFOJAMESNL \ / AMOS7 \ YOURUM ::
#\[7]65FZVA5KPK6G3UXA7KVBA7VRE5CGTIU6YLRDH5ZXKHOO7EDNBSCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
