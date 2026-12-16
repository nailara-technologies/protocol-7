# verification map : slow random checks, and a picture of what they found

status : slices 1 and 2 built, the map and its pictures [ `AMOS7::VerifyMap` ] and a
reader that only reads [ `AMOS7::VerifyMap::Reader` ]. no zenka uses them yet. owner thread 2026-12-16, on top of the trickle
checks and 5 of 7 notes of 2026-11-09
[ `data/ai-mem/claude/vision-2026-11-09-n7fs-mapping-features-from-layout-thread.md` ].

## why

- a usb stick that had lain unused stalled on many places and could still be read.
  after one complete rewrite it read without a stall : flash loses charge, and
  reading shows it before data is lost
- a copy is only worth what its last check says, on a stick as in the network
- a check at fixed times in fixed order is expensive in one go, and predictable

one method for both : few places at a time, drawn at random, remembered in a map.

## what exists

| part | where | use |
|---|---|---|
| a checksum over a nonce and the holder's bytes | `holder_scrub`, `n7fs-receive scrub -nonce` | the question to a holder, two holders compared |
| pieces looked at in turn, 144 per day | `AMOS7::Backup::Run` `_audit` | gets the draw below in place of its cursor |
| names that are checksums | `bin/rename.bmw`, backup pieces, n7fs blobs | say what the content should be |
| whole disk written and read back | by hand so far | becomes the refresh |

## the map

a device or a set is divided into cells, 128 x 128 as a start : about 2 MB per cell
on a 32 GB stick. per cell, in a native line file :

    <cell> <last verified> <last written> <read ms> <retries> <state>

state : `unknown`, `good`, `suspect`, `damaged`, `cleared`. a cleared cell keeps its
retry count.

### the draw

random, weighted by age : two cells are drawn, the one checked longer ago is taken.
pure chance leaves some cells unseen for many rounds, a fixed order can be foreseen.
the randomness comes from `base.prng`. weak cells [ retries, slow ] enter the draw
more often. the rate is small and bounded per pass, as in the backup.

### suspect and cleared

1. a wrong or stalled cell becomes `suspect` and is read again later, past the cache
   of the system [ `O_DIRECT` ], best after the device was plugged in again
2. right again : `cleared`. it was the reading, the place counts as weak
3. the same wrong bytes each time : `damaged`. the bytes come from another copy, are
   written, read and compared
   damaged and right again without a known write is `cleared`, not `good`
4. other wrong bytes each time : the line, the port or the adapter. nothing is written

what is right comes from a logged write, a checksum name, a signed piece or another
holder. never from what happens to be there : that would make damage the truth.

### reading

`read_pass` reads a few drawn cells past the page cache, within limits for time, bytes
and speed. the result says whether direct reads were possible.

- a place that gives no data is `suspect`, right only when asked again is `cleared`
- a worn place and a pulled out stick both answer EIO : three other places are asked, and
  only when none answers the device counts as gone. its cells stay as they were
- without a known checksum a cell can only be readable. that does not clear a cell whose
  content was wrong before. the map does not keep the difference between readable and
  compared, the result of the pass does

## two pictures

**condition** : one look at age and speed. hue is the age of the last check, from fresh
turquoise over blue, violet and magenta to old red, brightness the read speed. suspect
cells pulse yellow, damaged ones white, brighter than all others. cleared ones keep a
pale glow. vivid, no dull grey. cells follow a hilbert curve, so neighbours on the device are
neighbours in the picture and fading shows as patches.

**checksums** : bmw-384 is 48 bytes, exactly 4 x 4 pixels of 24 bit. 128 x 128 cells
make 512 x 512 pixels, lossless, about 800 KB : the picture is the complete list.
two of them give a difference : equal is black, changed glows, changed without a
logged write has its own hue. a cell that differs gets a finer picture of its own.

- on a device in use nearly everything changes : the difference is meant for stored
  sticks, backups and other things that stay as they are
- plain checksums tell whether a known file is there. a picture that leaves the host,
  or lies beside encrypted data, uses a keyed checksum

## refresh in place

only unmounted. per cell : read, check against what it should be where that is known,
keep a copy on another disk, write, read again past the cache, compare, drop the copy.
a stick pulled out midway loses nothing. a cell that is wrong is never refreshed : it
would make the damage permanent.

start rhythm about twice a year, then by what the map shows. spinning disks need the
reading, rarely the writing.

## the map travels along

picture and line file lie on the stick too, so any machine can continue. written once
at the end of a round, two places in turn, with a checksum and the serial of the
stick : a map rewritten per cell would wear one spot. the host keeps its own copy, a
dying stick may take its map along. two maps of the own host are merged by the newest time
per cell. a map from a stick is not trusted : the OLDER time counts, the worse state and
the slower read. it can only ask for more checks, never excuse one. damage it claims is
`suspect` until the own check confirms it, since damage leads to a write.

## in the network

### simplest case : holders compare each other

no stored checksums. the map holds times and results only.

1. a range is drawn, each asked holder gets its OWN nonce and answers
   `bmw( nonce, its name, the bytes )` within a short time
2. when the time is over question and answer go to the others, who compute it from
   their own bytes and vote

one nonce for all would let two dishonest holders recognise that they are in the same
check. an answer must fit its own name, so it cannot be taken from another holder.

### 5 of 7

7 = 3 x 2 + 1 and 5 = 2 x 2 + 1 : two may fail or lie. five equal votes settle the
content and who really holds it, a differing holder is asked again or gets a fresh
copy. fewer than five are `undecided`, more holders are drawn : never a small majority.
five work in parallel, two stand ready, using one recruits the next.

- the seven are drawn, never named by the one that is checked
- one owner, one site or one provider has one vote
- a single holder is not trusted alone

private sets have fewer holders, three for the backup. there the signed piece with its
checksum name decides, no vote is needed.

### what holders must not know

who else was drawn, who asks, that a request is a check at all. it looks like an
ordinary read, the checkers are not on the path of the data, the piece has another
name at each holder. layers do not hide one operator behind several nodes from
itself : finding those is the hard part and stays open.

### below the nodes : the 5th sub-bit vote

not new here, the records are older : `multi-resonant-unified-architecture.md`
[ the seven routes and the two groups ], `fractal-data-architecture-holographic-tty.md`
[ the 7 x 5 matrix, the next layer ], `src/vterm.subbit*` [ running code ].

- one bit becomes **seven sub-bits on seven separate routes**, five have to agree
- votes are counted from zero, +1 or -1. **+5 sets the bit, -5 clears it**. anything
  between is undecided and stays open : a missing vote is no vote against
- some participants carry the sub-bit inverted, and **none knows its group**. so
  nobody can read along, and nobody can aim a vote : the meaning of its own is hidden
- the whole body has **eleven** members : five for set, five for clear, and one that
  holds the secret which is which and routes between them. the direction alternates
  with the even or odd count of the votes so far. until the last vote nothing can be
  read early, and the whole can still be dropped [ owner, `vterm.subbit` : -5 .. 0 .. +5 ]
- a declared bit is itself a vote in the next layer, as often as wanted. 35 bits, five
  rows of seven, is the same shape as an amos checksum

it is the 5 of 7 from above one level lower. seven parallel routes are the
parallelism, the fifth equal sub-bit is the decision.

what carries which promise :

| promise | needs |
|---|---|
| two missing votes, or one wrong one, change nothing | the sum from zero reaching 5 |
| two wrong votes change nothing | counting equal votes, five of seven |
| a captured route says nothing | an inversion drawn per bit and route, from a key |
| four captured routes say nothing even to someone who KNOWS the inversions | more than inverted copies : shares of a 5 of 7 scheme |

the last one is written in the older text as a property of the vote. copies with a
known inversion do not give it, one route would be enough then. shares do, but they
repair less : two missing ones, or one wrong one. to be decided, perhaps both : shares
below, votes over the holders above.

two ways of counting, each has its place :

| | open stream, one sub-bit after another | fixed group of seven |
|---|---|---|
| rule | sum from zero until +5 or -5 | five equal votes |
| two wrong of seven | +3, goes on with further votes | decided |
| wrong result at 10 % noise | 1 in 59000, 6.2 votes on average | 1 in 5600, 2.5 % undecided |
| why | stops as soon as it is sure enough | two groups of five share three members, more than the two that may lie |

so : the sum inside a stream, equal votes between holders or layers. a member of a
group has one vote, however large its own sum is. `vterm` had mixed the two until
2026-12-16 [ `bin/test-scripts/test-vterm-voting.pl` ]. blind flipping : in the group
three routes stop a decision and five turn it. the open sum has no limit of its own :
it needs one vote per known sender, or one sender could simply go on.

### the key of the 11th member

the phase [ even \ odd ] follows from counting, so it is no secret by itself. it stays
public and shows a lost vote. the direction comes from a key :

    k_vote = hkdf( link secret, transcript, 'p7 sub-bit direction v1' + who sends )
    x      = one bit of prf( k_vote, layer, bit number, route, vote number )
    sent   = sub-bit xor x

- **both ends derive it**, it is never sent. the 11th member is whoever holds `k_vote` :
  it takes `x` off, sums up from zero and declares. the ten others carry and count
- the form is the one the vault and the backup use : one secret, a label per purpose,
  fixed lengths first. each direction has its own key
- **the numbers travel along**, position is never taken from the order of arrival. one
  lost vote would shift all that follow
- **a number is used once.** the same `x` for two votes tells whether both were equal.
  a repeated vote is a new vote with the next number. a new link has a new key
- a nested layer has its own layer number. its declared bits are inverted again before
  they travel as votes

what it gives : with a fresh `x` per route and vote each sent bit is a coin toss to
whoever lacks the key, for one captured route as for all seven. the sum on the way stays
near zero, so nothing can be read early. shares are needed only where the key itself may
be lost, or where no two ends share one.

what it does not give :

- it does not prove who sent a vote. turning a sent bit turns the vote, without knowing
  its meaning : each group of votes carries a mac under a second key with its own label
- times, sizes and the number of votes stay visible

### the same between holders

holders have no common secret with each other, so the asker is the 11th member.

1. it draws a direction per holder and sends a commitment to all of them first
2. each holder gets the right answer or a decoy of the same form, and says whether it
   matches its own bytes
3. after the time is over the directions are opened, everyone can count again

whoever answers `yes` without reading is wrong half of the time, and a holder cannot see
from a vote of another one what it meant. one who HAS the bytes knows whether it lies :
against that only the five of seven helps, not the direction. the asker must not know
the votes before it commits, and it cannot change the directions afterwards.

the checksum above notices. content is sealed before it is split.

## slices

1. `AMOS7::VerifyMap` : cells, draw, states, merge, both pictures. pure, with tests
2. a device reader : bounded passes, past the cache, speed and retries
3. refresh in place with its copy on another disk
4. fs and udev zenki : a known stick is plugged in, its due cells are read
5. the draw in the backup audit, a map per holder
6. holders compare each other, over the existing scrub request

## open

- the line file does not keep WHICH wrong bytes were read : after loading, a cell needs
  two equal wrong reads again before it is `damaged`

- sub-bits as inverted copies, as 5 of 7 shares, or both in two layers
- cells by size or by count on large disks [ 1 TB at 128 x 128 is 61 MB per cell ]
- is the answer time of a spinning disk short enough to rule out asking a friend
- how the write log is kept for devices that other systems write to

#,,..,,..,..,,..,,.,,,,,,,.,,,.,.,..,,.,.,..,,..,,...,...,...,..,,..,,...,..,,
#NKHHLWY7EJL3AMTXLXABGQZUMJGWQULWDOR2QYKKQ5UHJGOSJMHKOVLKY2KMNENF5Z6TZULLNUTLY
#\\\|72ZRL3YNQUA567SJ55RGJJE2NQ44OZWYAGN435KPITZLMFYWSBO \ / AMOS7 \ YOURUM ::
#\[7]UEQHAZ3UP64X5ZOVQMXCUFQGPCL4XNSWL5NXIWWKBAL5Y5PJTKDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
