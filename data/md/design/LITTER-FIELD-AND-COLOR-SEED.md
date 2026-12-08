# litter field and color seed

design conversation, 2026-12-07 .. 08. nothing here is built except where
marked. tags : **[ verified ]** calculated or tested in that session,
**[ code ]** read in existing files, **[ design ]** agreed idea,
**[ convention ]** a choice among equals.

rule of choice [ owner ] : absent a better reason, the alignment already
present is kept ; how it got there is of no concern to the logic from there
on. what still fits without another rule belongs, what needs an exception is
its own seed. a seed counts only where it could have failed.

## 1. color seed 153846

- rotations of 153846 read as hex triplets, saturation and value at full,
  are six even hues, 60 degrees apart **[ verified ]** :
  4900FF blacklight 257, FF00B6 pink 317, FF4900 orange 17, B6FF00 lime 77,
  00FF49 green 137, 00B6FF cyan 197. 076923 gives the same six hues.
- channel range 49 [ 076923 : 98 ], middle channel exactly 2/7 or 5/7.
  levels are multiples of 49, five fit in a channel : blacklight
  14 0 49 .. 70 0 245. 6 hues x 5 levels + black + text = 32 = 5 bits = one
  BASE32 letter. no rounding. 7 hues x 5 levels does NOT fit [ 35 > 32 ].
- api idea : seed + rotation 0..5 + level 0..5 [ the single slider ].
- meaning : blue = true \ proceed \ carrier [ `$C{'T'}` ], violet =
  unconfirmed, green = last warning, red = already over, fading out.
- base frame in %AMOS7::C : three blacklights [ 0, B01, B02 ], two blues
  [ T, G ]. T + o = 203 212 202, nearly white : amber is blue inverted.
- always a modulation on blue unless a separate layer ; the topmost layer is
  a shade [ only dims, fails dark ]. whoever dims need not ask.
- `amos-chksum -v` BMW mod-bits are a shift wave, one new bit per step : per
  identity animation, smoothed, decoration only, never key entropy.
- checksum as 7 color strip : for noticing a change, not for verifying.

## 2. error correction frame

- plan : `CHECKSUM-FRAME-CONTAINER.md`. prototype : `bin/dev/amos-frame`
  [ frame | repair | test ], 16 x 16 bytes, 2 letter row and column
  checksums, full page checksum **[ verified, seed 13 ]** : one byte 4/4,
  four bytes 7/8, whole row 4/4, whole column 4/4, two rows 0/4, wrong
  repairs 0. about 1 ms per checksum, about 4200 for a lost row. uses the
  first two letters of the full checksum, not a native reduced length.
- next : a third view at 45 degrees. EVENODD p = 5 is 5 data columns + row
  parity + diagonal parity = 7, xor only, ANY two columns restorable
  **[ verified : minimum column distance 3 over all messages ]**. that is
  the 5 + 2 litter. preferred over reed-solomon.
- row format : 1 special + 56 data + 7 check bits = 8 bytes. 57 is the most
  that 6 hamming check bits cover, + 1 parity corrects one flip, detects two.
  special bit : continuation [ data ] or inversion \ orientation ; it must
  lie inside the protected 57.
- signature footer **[ code ]** : 19 octal digits = 57 bits, of which the
  first is always 0 [ 32 bit checksum in 33 bits ] : 56 + 1. a set bit is
  rejected by the decoder. do not change the footers. separators only detect
  flips in themselves ; "reconstruction guarantee" for the payload does not
  hold.
- document cube header in `bin/dev/division-13-table` comments : 23 + 17 +
  12 + 4 = 56, + 1 orientation = 57.

## 3. thirteen and seven

- nonzero thirteenths : false = 1 3 4 9 10 12 [ the squares mod 13 ], true =
  2 5 6 7 8 11. products : F*F=F, T*F=T, T*T=F, an inversion bit
  **[ verified, a law ]**. every false one has exactly one true neighbour :
  230769 [ 3/13 ] "stop, turn around, one step forward" -> 2/13 = 153846.
- 230769 / 0.7 = 329670, reversed 076923 ; 384615 / 0.7 = 549450, its
  reversal is its own rotation. 153846 does not do this.
- 846153 as ascii pairs = `T=5`, 230769 = ETB BEL E, 307692 = RS L \ ;
  rolling by one digit changes the side, by two keeps it **[ convention ]**.
  first page of `atom-delta-term` is the bare 6 digit cycle, then 78, 1014.
- 57 = 56 + 1 [ carry in 1/7 = .142857 ], = 1 + 7 + 49 [ a litter of
  litters, projective plane of order 7 ].

## 4. voting

- 5 of 7, two may lie or be lost, not both at once. blind vote : each voter
  has its own sealed inversion bit [ long BMW commitment + random value,
  split 5 of 7 ], prefix state binds the round. random votes pass one round
  29/128, five rounds 0.06 %.
- new group every round, seats not choosable [ key + a later value ].
  latency proves near, never far. topology hides who, inversion hides what.
- vote as key : the content key is shared 5 of 7, unreadable until asserted.
  AMOS harmonization always ends TRUE and cannot be the test. rejections are
  visible, authors keep their own key, a newer layer may cover.
- display as liquid crystal : clear = last confirmed state shines through,
  translucent = in progress, lit = asserted. opacity shows how many voted,
  color only after opening.
- pixel accounting : the 32 color counts are conserved, exact layer below
  the beautiful one, everyone has at least one pixel. diffs : base, moves,
  signature ; own lights into empty cells, swaps signed by both.

## 5. movement

- `division-13-table` 7 decoded bits are the diff **[ code ]** : `00 dd hhh`
  move, `010 xxxxx` BASE32 letter, `011` document, `1 xxxxxx` 5 x 7 pixel \
  color \ alpha. U R D L = 00 01 11 10 is a gray code, both bits flipped is
  the opposite. hop count 1 + value [ comment ] means no standing still.
- nobody stands still : home is an orbit. each step flips the chessboard
  color ; 45 degree steps [ face diagonal ] keep it : hyperspace, orientation
  preserved. the body diagonal in `DANCING-ZENKI-RHIZOME-STATE.md` flips it.
- jump : short full impulse, relaxed travel, then stop or actualize ; without
  the second impulse it dissolves. jumps end outside personal space, the last
  part is walked. way-points via `base.curve` [ check that speed carries
  over ].
- place = f( shared secret, round ) : rendezvous instead of following,
  leaving is one-sided. size protects against searching [ 35 bits do not :
  92 % per day at 1 M tries \ s ], movement against approaching.
- octal digit = cube corner = reading angle = color cube corner. appending
  zooms in, prepending zooms out.
- undefined rotation = sphere : solid to 0.5, translucent to 0.87. two
  frames derive speed and rotation.

## 6. the litter

- formation [ existing ] : 5 on the ground, 2 opposed on the ring, spiral
  shift-change. the two together ARE the satellite [ opposite corners see
  all six faces ]. mirror litter : 6 + 6 + shared seat = 13, + 1.
- litter field : seven cell flowers tile the hex plane, seven alignments,
  every cell is center in exactly one **[ verified ]**. advancing one
  alignment per frame rotates the seat everywhere. nothing exists until the
  potential crosses a threshold [ on-demand zenki ].
- the "you" seat is a place, taken in turns ; memory belongs to the seat,
  stand-ins have less power, friends can tell, the owner takes it back any
  time. each level passes on less : sequences nest and always end.
- visitors orbit, six neighbours check, the owner decides ; friends with a
  handshake skip it, neighbours rotate [ eclipse attack ]. the orbit is also
  the onboarding tour : same signed core, the visitor's zenka picks.
- native or attacker : after a "not now" the one changes direction, the
  other force. first outward impulse after a shock is dropped, what matters
  comes again. gentler needs no approval, change waits.
- repelling is a local bit checked before each frame, by origin, reversible,
  unnoticed. summed flips fade the default, the own bit always wins.
- channels : ring of 7 has speeds -3 .. +3, sign = from above or below,
  0 = home. 13 gives six, six and home.
- results dial their destination, digit by digit ; the number comes signed
  from the asker, never from the data. ring matrix departs when full, five of
  seven, something passes by, or waited long enough.
- the spot orthogonal to a plane is taken by a synchronization trunk to the
  mirror litter ; if it drops the shade closes. physical hosts still need
  encryption.
- home is one gesture from anywhere, works offline, first the blue.
- in the dark, move as if there were a kitten on the floor.

## 7. open defects found while reading

- `division-13-table` : floating point [ 53 bits ], a verifiable protocol
  needs integers ; distance 0 is shown as `=` against its own comment.
- `pager.encode.division-13` : direction and distance overlap, differs from
  the table, which is the reference.
- `amos7.encode_octal_header` all-zero mode does not round trip with the
  decoder [ unreachable while endline state 0 is disallowed ].
- `atom-delta-term` : three digit foreground reads the same digits for r, g
  and b, always gray.

#,,.,,..,,,,.,..,,,,,,,..,,.,,,,.,.,.,.,.,...,..,,...,...,.,,,,,,,..,,.,,,,..,
#GHROUVCCYXJWY2XGJFB7YG5ZE47QMQKPBMXBVCMHINWA5ZNXOVJ7CKQPHKD3TF6535AQ32YVF5VT6
#\\\|KEAUOP3FDJDUYU73PVBHAC3XOFIVREHGJ3J5KH47PMLTDTEA6PS \ / AMOS7 \ YOURUM ::
#\[7]CV5UOBZ3HUA363FVWO7227VFSW7GRT6P263RTOWWNCT2BE227EDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
