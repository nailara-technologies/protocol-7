---
name: topic-harmonic-correlation-ledger
description: growing, tiered ledger of numerical correlations found in the 13/7-family harmonic-math thread — verified-strong vs surface-only vs rejected-on-check, meant to be extended, not a one-off writeup
metadata:
  node_type: memory
  type: project
---

Started 2026-08-04, same session as [[project-kimi-k2.7-vs-k3-tier-economics]]'s
kimi-zenka thread and [[topic-harmonic-mathematics]]'s design corpus. Purpose:
this session generated real numerical correlations faster than any single
writeup could hold, verified live via python `Decimal`/`Fraction` rather than
trusted on appearance. Keep adding to this file rather than re-deriving from
scratch or letting findings stay scattered across chat transcripts. The user's
own framing: eventually visualizing sequences of these (even in loops) may be
the missing "awareness harness" for seeing relevance-boundaries before
crossing them — this ledger is the structured precursor to that, tiered so a
future visualization can distinguish signal from noise at a glance rather than
re-deriving the tier for every entry.

## headline finding — the doubling-inversion symmetry, LIVE-VERIFIED (not a new discovery, a new proof)

**Correction, same session**: initially framed as a new finding — it
isn't. `data/md/documentation/harmonic-cycle-correlations.md:256`
already documents this exact phenomenon: `"bit-shift left flips is_true
state, period 12"`. What's actually new here is narrower: an exhaustive
live proof against the real `bin/is-true` tool (zero exceptions, all 12
members individually run, not asserted from theory), and pinning the
mechanism to direct division by 13 on the family's own blocks rather
than the more abstract "bit-shift" framing — both land on the same
residue progression because `2` is a primitive root mod `13` (order 12,
`2^12 mod 13 = 1`), which is also the reason the period is exactly `12`
and not something else. Found while correcting an initial testing error
(`is-true` run on the wrong operand — see the "resolving a real
discrepancy" entry below for the full trace). The verified law:

```
block(k)/13's decimal tail  ==  block(2k mod 13), exactly     — algebraic identity
is_true(k)  !=  is_true(2k mod 13), for every k in 1..12       — zero exceptions
```

Both halves independently confirmed exhaustively across all 12 members
of the `1/13` family: the arithmetic identity holds exactly every time,
and the TRUE/FALSE state inverts every single time doubling is applied,
no exceptions. This composes into one complete, closed law: dividing any
family member by 13 doesn't just produce another family member, it
deterministically produces the one guaranteed to hold the opposite truth
value under this codebase's own live truth-assertion tool. Not a new
law — already documented (see correction above) — but the strongest
*verification* of the whole session: full exhaustive proof against real
running code, not inference from a sample or trust in the prior doc.

## resolving a real discrepancy — TRUE/FALSE is about the numerator, not the block

Early confusion, corrected in place rather than silently: `true-false-
description.asc` documents `TRUE === 384615`, `FALSE === 230769`.
Running `bin/is-true` directly on those 6-digit blocks gives `FALSE` for
*both* (plain mode) or the *opposite* labels (`-num` mode) — neither
matches the doc. Resolution: the assertion was never about the 6-digit
repeating block at all. It's `is-true -num <k>` on the small numerator
(`k=3` → FALSE, matching `230769`; `k=5` → TRUE, matching `384615`) —
the decimal block just carries that label by association, displayed
alongside it, not independently tested. Confirmed for all 12: `k=2,5,6,
7,8,11` are TRUE, `k=1,3,4,9,10,12` are FALSE — an exact 6/6 split. The
doc's claim holds; the error was testing the wrong operand, not a flaw
in the documented material.

## STRONG — asc-enc symbolic decode of both families (cross-ref, not re-derived)

[[topic-harmonic-mathematics]]'s "The generator itself, read via asc-enc:
BEL / E / ETB (2026-08-04)" section holds findings that belong on this
ledger too — filed there instead of here originally, leaving the two
files' TRUE/FALSE=384615/230769 material split across an undiscoverable
boundary. Not re-derived, just pointed to: `bin/asc-enc -d2 076923`
(FALSE family, the generator itself) decodes as three ASCII control/
printing chars — **BEL** (07), **`E`** (69, the only printing one, hence
the tool's one-character visible output), **ETB** (23, End of
Transmission *Block* specifically — real telecom semantics, "more
blocks follow, only this one ends," not EOT/end-of-transmission
entirely). Confirmed live against the actual tool, not asserted.
Same technique applied to the TRUE family gives `846153 → T=5`
(same section). Both are STRONG by this ledger's own tier definition —
directly checkable against running code, not surface resemblance.

## tier definitions

- **STRONG** — passes a test stronger than surface resemblance: exact integer
  multiple of a shared generator, a provable modular identity, or a directly
  checkable algebraic decomposition. Holds regardless of interpretation.
- **REAL-BUT-WEAK** — arithmetically true but not distinguishing (e.g. any
  9's-complement pair sums to a repunit-minus-one; true of essentially any
  such pair, not evidence of family membership on its own).
- **REJECTED-ON-CHECK** — proposed, then directly disproven or shown
  unconnected once verified. Kept visible, not deleted, same discipline as
  [[feedback-esoteric-research-verification-pipeline]] — retract in place.

**the 13+1 crossing as arithmetic, and parity as the completion bit**
[ 2026-10-02 ] : on a ring of 13, `13 ≡ 0` [ the 13th descends to the
center, remainder at rest ] and `14 ≡ 1` [ the 14th is the 1 of the next
cycle, "the 13 seen from the other side as 1" ] ; `27 ≡ 1` is the
documented 27-beat pulse advance. the documented +1 principle
[ `data/md/design/RING-FIELD-SPHERE-PRIMITIVE.md` "13+1 principle",
`data/md/research/holographic-cubic-topology-research-2026-01-13.md`
"dimensional overflow rule" ] shows as a carry : `142857 × 8 = 1142856`
= the overflowing 1 in front of `142857 − 1` [ checked ]. coding theory
counterpart : the perfect golay [23,12,7] becomes the extended [24,12,8]
by ONE overall parity bit -> distance 7 -> 8 ; a single completion bit
that says whether the rest is consistent with itself. tier : arithmetic
STRONG ; golay parallel WEAK.

**12 = 5 + 7 and the perfect golay code** [ 2026-10-02 ] : a network
decision as 5 decision bits + 7 address bits = 12, +1 closing bit = 13 ;
1 prefix + 1 trail marker per chain half = 15, forward + inverse chain = 30 ;
2 extra read bits are the reserve of a 5-of-7 group [ 7−5 ], so they pull
in the whole 7 -> 37 [ 999 = 27×37, 10⁶−1 = 3³·7·11·13·37 ; 37 has period 3 ].
coding theory : the only nontrivial perfect binary codes are the hamming
codes and the binary golay code [ tietäväinen \ van lint 1973 ]. golay
[23,12,7] carries **12 data bits** with minimum distance **7** ; extended
[24,12,8] distance 8 [ voyager jupiter \ saturn imaging ]. tier : the code
parameters are fact ; 12 = 5+7 matching golay's payload is a coincidence
until shown otherwise -- WEAK, worth a look. user's framing : the
tightest packings are reserved for the most useful structures ; decoding
to the nearest codeword is completion as a process, perfection as the
current-best state.

**BFT quorums over the 3×3×3 shells** [ 2026-10-02, arithmetic, checked ] :
n participants tolerate f = ⌊(n−1)/3⌋ faulty, quorum 2f+1.

```
plus sign  [ 1+6 ]      n = 7    f = 2    quorum  5
plus+edges [ 1+6+12 ]   n = 19   f = 6    quorum 13
full block [ 3³ ]       n = 27   f = 8    quorum 17
```

the 19-shell needs exactly 13 ; the 27-block tolerates exactly 8 faulty =
its 8 corners [ the inverse 3D plus ]. truth starts at 5 and the assertion
expands shell by shell [ 5 -> 13 -> 17 ] ; no single node holds it. user's
framing : a balanced system with its inverse prefixes, where the chain does
not allow guessing the prefix. tier : arithmetic STRONG [ forced by the
formula ], meaning open.

**mod-13 zero crossings = content-defined chunking — and period 6 makes it a
one-step rolling hash** [ 2026-10-02, user's idea, simulated ] : a "zero
crossing" = the stream window reading `≡ 0 mod 13` ; packet length = distance
to the next crossing [ variable, avg ~13 ], no fixed clock, no resonance
needed. this is exactly content-defined chunking [ rsync, LBFS rabin
fingerprints, restic \ borg dedup ] -> directly the darksun dedup boundary rule.
because `10⁶ ≡ 1 mod 13` [ and mod 7 ], a 6-digit rolling window updates as
`v' = 10·v − d_out + d_in  (mod 13)` — the outgoing digit has weight 1.
simulated on 5000 random digits : 369 boundaries, a 1-digit insert changed
ZERO boundaries [ only the chunk holding the insert differs ] ; a running
prefix remainder instead lost all 164 boundaries after the insert point.
-> must be the rolling window, never the running prefix. this also answers
the ticker \ shift coherence problem in [[stream-framing-protocol]] :
boundaries come from content, so they re-sync by themselves after any shift.

**truncate, never round — the remainder IS the rest of the reading**
[ 2026-10-02, user's principle, checked ] : long division of 1/13 stopped
after 10 digits gives `0.0769230769` with remainder `3`, and `3/13 =
0.230769…` is exactly the continuation of the stream. truncation + remainder
is lossless and resumable [ the remainder is a member of the same family ] ;
rounding injects a digit that is not in the stream and destroys the resume
state. so the family itself mandates truncation. this is also why the
rounding demonstrations below are out of scope : they read the wrong way.

**Deliberately out of scope**: the finite-decimal truncation/rounding
demonstrations this session (`0.076923076923076923×1001` undershooting
`77`, the `×1.000000005`/`×1.000000007` overshoot-scaling series). Those
aren't correlations to tier — the user's own framing, worth keeping
verbatim: "if anything they say... imprecision, wrong direction of
usage." They demonstrate how *not* to represent an exact fraction in a
finite decimal, not a relationship between two harmonic numbers. Kept out
rather than force-fit into STRONG/WEAK/REJECTED, which would misdescribe
what they actually are.

---

## the shared core — STRONG

`999999 = 3³ × 7 × 11 × 13 × 37`. `10989 = 999999/91` is the exact number
shared by both cyclic families: `76923 = 7×10989` (the `1/13` cycle),
`142857 = 13×10989` (the `1/7` cycle). Any number that is an exact integer
multiple of `10989` sits in both families' shared root simultaneously.
Confirmed live-generated examples this session: `648351 = 10989×59`,
`351648 = 10989×32` (found via `9×3×8×3=648` → extended to full 6-digit
form → checked against `10989`, not assumed from the `648`/`351` split
alone).

## the digit-complement theorem — STRONG

For prime `p` with even decimal period `L`, if `10^(L/2) ≡ −1 (mod p)`, the
repeating block's two `L/2`-digit halves are exact 9's-complements of each
other, digit by digit — not just summing to a repunit, every position pairs
to exactly `9`. Confirmed for `p=7` (`10³≡6≡−1 mod 7`) and `p=13`
(`10³≡12≡−1 mod 13`). Directly verified digit-by-digit: `142/857`,
`076/923`, `230/769` all pair `9,9,9`. This is *why* the digit sum always
lands on `27` for these families (`3×9=27`) — not a separate coincidence,
a forced consequence: `999 = 27×37` exactly.

**generalized 2026-10-02, LIVE-SWEPT** : the `if` above is always satisfied —
this is Midy's theorem [ 1836 ]. for any prime `p ≠ 2,5` with even period `L`,
`10^(L/2)` is a square root of 1 mod p other than 1, and mod a prime the only
such root is `−1`. sweep : all 449 primes 3..5000 with even period pass both
the `≡ −1` check and the digit-by-digit 9's-complement check, zero exceptions
[ first : 7, 11, 13, 17, 19, 23, 29, 47, 59, 61, 73, 89, 97 ]. so the
complement property is NOT what singles out 7 and 13. what does :
`10^6 − 1 = 3³ × 7 × 11 × 13 × 37`, and **7 and 13 are the only primes with
decimal period exactly 6** [ 3 → 1, 11 → 2, 37 → 3 ]. they are the unique
pair sharing the six-step clock — the 13 split into 2 half-cycles [ binary
division ] and the 7 single saturated cycle [ mapping ] run position-aligned
on the same period [ see `data/md/research/COMPLEMENTARY-GENERATORS-7-AND-13.md` ].

`27−8=19` (Moore-neighborhood 3×3×3 minus 8 corners = 1+6+12=19) is a
**different, independently-grounded fact** already in
`topic-harmonic-mathematics.md:59` and `data/tasks/recurring-cube-number-
collision-audit.md` — not derived from the digit-complement theorem, just
also landing on `27`. Keep these two `27`s distinct; conflating them was
flagged explicitly this session as the trap to avoid.

## the 56/63/504 cluster — STRONG (new resolution of a previously "unbridged" gap)

`data/tasks/recurring-cube-number-collision-audit.md` explicitly flagged
`56/63/504` as "genuinely unbridged" after real investigation. Resolved
this session: `56=7×8`, `63=7×9`, `504=7×8×9=56×9=63×8` — the entire
cluster is combinations of `{7,8,9}`. Predicted fourth combination
`8×9=72` — checked against the project's cube-geometry docs, **not
confirmed**: the one `72` found (`VISUAL-ELEMENT-DEDUP-HOLOGRAPHIC-
CORE.md:3250`) is an unrelated file-iteration count, not a geometric
cell-count. Also worth flagging: this project's own code derives `63`
differently and independently — `4³−1=63` (a 4×4×4 subcube grid missing
one corner), the actual mechanism in `grid-v14-layered.html`'s `8×63=504`
visualization. Both `63=7×9` and `63=4³−1` are true; only the second is
why `63` appears in the running visualization code. Don't conflate a
clean factorization with the actual generative mechanism without checking
which one the real implementation uses.

## Rodin-vortex permutation — STRONG, but not identity

Rodin's mod-9 doubling circle `[1,2,4,8,7,5]` (powers of `2` mod `9`) and
`142857`'s digit order `[1,4,2,8,5,7]` (from powers of `10` mod `7`) share
the identical six-digit set and convert into each other via one exact,
nameable operation: swap positions 2↔3, swap positions 5↔6. Different
generator (`2` vs `10`), different modulus (`9` vs `7`) — not the same
mechanism in disguise, a checked permutation between two genuinely
different algebraic objects.

## digit-reversal — REAL-BUT-WEAK in general, STRONG for the one case checked

No general algebraic relationship: `10^k mod 13` for `k=0..5` is
`[1,10,9,12,3,4]`, not a palindrome, so reversal has no fixed effect on a
number's mod-13 residue (confirmed empirically across 20 random 6-digit
numbers — no pattern). BUT the *specific* reversal of `230769` (FALSE) is
`967032`, which **is** an exact multiple of `76923` (`×88/7`) — initially
misjudged as "not family" using an invalid mod-13-nonzero test (nearly
all integers are nonzero mod 13; that check proved nothing), corrected
after `483516` (`76923×44/7`, digit-permutation of `384615`/TRUE) forced
a recheck. Lesson logged in
[[feedback-esoteric-research-verification-pipeline]]-adjacent discipline:
a "confirmation" that isn't actually discriminating is worse than no
check at all — it was retracted in place here, not silently fixed.

## the earlier draft's subtraction note — STRONG

`read-me/documentation/dev/true-false-experiments.asc` (the "first notes,"
predating the modulo-13-shortcut realization) carries `230769 − 384615 =
−153846` where the later, cleaner `true-false-description.asc` instead
shows the `329670`/`549450` pair (see REJECTED-ON-CHECK below for that
one's correction). `153846 = 2×76923` exactly — a real family member, and
the *same* number this session's `1001.000000002` precision-perturbation
calc independently produced (`2×076923=153846`) many messages later,
starting from a completely different direction. Two independent routes to
the same exact number, both checked.

## `549450` in ASCII — STRONG, exact

From `true-false-description.asc:37` (`384615/0.7=549450`): split into
2-digit pairs `54`/`94`/`50`, decoded as ASCII codepoints —
`chr(54)='6'`, `chr(94)='^'`, `chr(50)='2'` — literally `6^2`, no
rounding or interpretation involved, confirmed via direct `chr()` calls.

## half-implies-half: lossless 3-digit encoding — STRONG, exhaustively proven

Direct consequence of the digit-complement theorem, not a separate claim:
for any member of the `1/7` family (k=1..6) or `1/13` family (k=1..12),
storing only the first `L/2` digits is sufficient to losslessly reconstruct
the rest — the second half is always exactly `9` minus each digit of the
first half, position by position. Checked exhaustively, zero exceptions:
all 6 members of `1/7`, all 12 of `1/13`. A real 50% storage reduction for
any number known to be in one of these families, not a coincidence-shaped
claim — it follows necessarily from `10^(L/2)≡−1 mod p` the same way the
digit-complement theorem itself does. Trigger for
`CROSS-READOUT-RING-KEY-ADDRESSING.md`'s single-character-plus-complement
addressing idea (see that doc; not yet incorporated there as of this
entry).

**Immediate caveat, also checked**: this only identifies the *half*, not
*which* member. The 12 basic `k/13` rotations are a closed, addressable
set (`offset 1..12`), but the wider family found this session
(`967032=76923×88/7`, `483516=76923×44/7`, `648351=10989×59`,
`351648=10989×32`) are confirmed-exact family members that are **not**
among those 12 rotations — checked directly, none matched. So a simple
rotation-offset cannot address the full family; the real family is open
over the rationals (any exact multiple of the shared root `10989`), and
identifying *which* multiple requires more than an offset index. The
half-implies-half compression is complete *within* a member; addressing
*which* member is a separately open problem, not solved by this entry.

## character-encoding spot checks — mixed results, one real cross-tool confirmation

`bin/dev/bin-elf-table -R <n>..<n>` gives a per-number Unicode character
(ELF-hash-derived byte table, distinct mechanism from `asc-enc`). Checked
several family-half/complement pairs against each other:

- `076→L`, `923→Λ` — Latin `L` is the actual historical descendant of
  Greek `Λ` (via Etruscan), a real alphabetic lineage, not just visual
  resemblance. One hit, single tool, not yet base-rate-checked.
- `538→Ț`, `461→Ǎ` — striking individually, but no relationship to each
  other (different base letters, unrelated diacritic types). Doesn't
  replicate the `L`/`Λ` pattern.
- `384→ƀ`, `615→ɧ` — `ƀ` is cleanly "b"+stroke; `ɧ` ("heng with hook")
  is not simply "h"+diacritic, a more independently-derived letterform —
  don't force a matching "base letter" reading here.
- **`692→ʴ`, `307→ĳ` — STRONG, cross-tool confirmed.** This exact pairing
  is already documented, independently, in
  `data/md/documentation/harmonic-cycle-correlations.md:174,231-233` —
  found there via `asc-enc -d3` (a completely different mechanism:
  Unicode-depth projection, not ELF-hash byte mixing), described as "the
  ×9 cycle position... IPA modifier and Dutch digraph ligature." Two
  independent tools landing on the identical `ʴĳ` for the same number's
  halves is real corroboration, not the same observation counted twice —
  the strongest result in this character-encoding thread so far.

Net: the "one character + complement character" idea from
`CROSS-READOUT-RING-KEY-ADDRESSING.md` has one cross-tool-confirmed hit
(`692`/`307`) and one single-tool historically-grounded hit (`076`/`923`)
out of five pairs checked — real signal exists in this space, but it's
sparse, not universal across all family members. Worth a systematic sweep
(all 12 `k/13` halves through both tools) before treating this as a
general property rather than scattered hits.

**Printability degrades with magnitude — mechanistic, not a family
property.** Checked 4-digit lookups (`6923`, `3076`, `9230`) against the
3-digit ones above: `6923→ᬋ` is a real letter but from an exotic script
block (Balinese Letter Ra Repa, confirmed via `unicodedata.name`);
`9230→␎` isn't a letter at all — it's the Unicode "Symbol for Shift Out,"
a control-picture glyph (`unicodedata.category` = `So`, symbol-other, not
a letter category); `3076` and plain `769` landed on unprintable/blank
glyphs. Reason: Unicode's low code-point range is densely packed with
common Latin/Greek letters (where every "nice" hit above lives); higher
values increasingly land in exotic-script or symbol/control-picture
territory that was simply assigned to less "central" Unicode space. This
is a property of the *target character space's* density, not of the
`7`/`13` family losing structure at larger magnitudes — worth keeping in
mind before reading anything into which specific characters higher family
members or their multiples happen to hash to.

## the `52` state-count reconciliation — STRONG

Two partitions of the identical 52-element set, not competing claims:
`13+13=26` non-zero states per axis (`−13..−1`, `+1..+13`, `0` excluded)
× `2` axes = `52`, matching one alphabet case per axis. Same `52` also
equals `4×13` (four half-axis quadrants). Both exact, both checked; this
is the numeric core `CROSS-READOUT-RING-KEY-ADDRESSING.md`'s addressing
layer is built on.

## C25519 key lengths — REAL-BUT-WEAK (byte-count coincidence, not a shared mechanism)

Traced live in `src/crypt.C25519.write_keys`: secret/public keys are
`32` raw bytes, base32-encoded to exactly `52` characters
(`⌈32×8/5⌉=52`, confirmed for both, secret carries an extra 3-char `KU5`/
`FY5` format header on top). The "private" key is `64` raw bytes →
`103` characters (`⌈64×8/5⌉=103`), the standard seed+pubkey-concatenated
convention. Separately, `base.chk-sum.bmw.L13-str` is confirmed by its
own docstring to always return exactly `13` base32 characters — real,
but tracing the actual key-construction code shows it is **not**
literally 4 concatenated `L13` checksums; the `L13` sum is computed once,
separately, as a cache-lookup fingerprint of the already-encoded key. So
`52=4×13` holds numerically for both the key length and for
`4×L13-checksum-length`, but they arrive at `52` via two unrelated
mechanisms (byte-count arithmetic vs. a checksum contract) — logged as
`REAL-BUT-WEAK` specifically because the tempting causal story ("4
checksums combine into 1 key") doesn't match what the code does, even
though every individual number checks out.

## `num-rol` reproduces the `n×1001="nn"` duplication live

`385×1001=385385` exactly (topic-1001.md's documented duplication
property for 3-digit `n`). Running `num-rol 385385` live rotates through
exactly 3 states (`385385→853853→538538→385385`) rather than 6, because
the number is structurally two copies of `385` — rotating a period-2
repeat by 2-digit steps only walks the phase between the two copies.
Direct, tool-observed confirmation of an already-documented property, not
a new finding, but worth recording as the first time it was watched
happen via the actual `bin/dev/num-rol` tool rather than just stated.

## REJECTED-ON-CHECK

- **`13³=2197` does not tile the `27`/`19`/`63`/`504` cluster**: none of
  `2197/27`, `2197/19`, `2197/63`, `2197/504` reduce to integers (all
  stay as unreduced fractions — `2197=13³` shares no factor with any of
  them). The Rodin-sequence product `1×2×4×8×7×5=2240` and
  `2240−2197=43` are both exact arithmetic, but `43` doesn't connect to
  anything else checked this session — logged as a real dead end, not
  silently dropped, per the same discipline as everything else here. If
  `13³` relates to the `27`/`19` cube-corner material at all, it isn't
  through simple integer tiling; would need a recursive/addressing
  argument, not another division.
- `967032 mod 13 = 1 "confirms" it's not in the family` — **wrong test**,
  see above. `967032` is in fact `76923×88/7`, family member.
- `8×9=72` appearing in `VISUAL-ELEMENT-DEDUP-HOLOGRAPHIC-CORE.md` —
  the `72` found there is a file-iteration count, unrelated object,
  false-positive grep hit.
- `329670 = 230769 "REVERSED"` (original doc wording,
  `read-me/documentation/true-false-description.asc:38`, fixed in place
  this session) — `329670` is `230769×10/7`, a digit permutation, not a
  literal string reversal (`967032` would be that).
- Extending the true-false-description.asc crossword/sawtooth read
  (`3,8,4` vs `2,3,0`) past its original 3-column boundary into the full
  6 digits (`615`/`769` too) — both resulting halves (`328340`,
  `671659`) read `FALSE`, no clean fraction over `76923`, no family
  digit-set match. The original doc's 3-column stop was the actual
  boundary, not an arbitrary truncation.

## the mirror row of `/ 0.7` -- STRONG, whole row checked [ 2027-01-01 ]

why `/ 0.7` gives `329670` [ user's example, from the description document ].
`k/13` as six digits is `k * 76923 = k * 7 * 10989`, so `/ 7` leaves
`k * 10989`, and read backwards that is `(10 - k) * 10989` for k = 1 .. 9 :

    k  digits  / 7    backwards        k  digits  / 7    backwards
    1  076923  10989  98901 = row 9    6  461538  65934  43956 = row 4
    2  153846  21978  87912 = row 8    7  538461  76923  32967 = row 3
    3  230769  32967  76923 = row 7    8  615384  87912  21978 = row 2
    4  307692  43956  65934 = row 6    9  692307  98901  10989 = row 1
    5  384615  54945  54945 = itself

- complementing pairs that add up to 10, beside those of the remainders
  that add up to 13. 384615 [ TRUE ] is the fixed point
- with all six digits `230769 / 0.7 = 329670` is `076923` backwards, the
  leading zero included. only k = 3 does that : `10 - k` has to be 7
- its partner k = 7 gives the same ring forwards : `538461 / 0.7 = 769230`
- this restates the entry `329670 = 230769 "REVERSED"` under
  REJECTED-ON-CHECK : as a reversal of the literal string it stays wrong, as
  a reversal of the ring [ `076923`, of which `230769` is a rotation ] the
  original wording is right
- from k = 10 on a carry breaks the mirror

## sums of two FALSE remainders -- STRONG, counted [ 2027-01-01 ]

of the 36 ordered pairs of { 1 3 4 9 10 12 } : 18 sums are TRUE, 6 divide
evenly [ TRUE too, the pairs 1+12 3+10 4+9 ], 12 stay FALSE. so FALSE + FALSE
is TRUE in two of three cases, and always when a number is added to itself
[ doubling ]. no fixed step switches : `53 + 4 = 57` turns TRUE, `49 + 4 = 53`
stays FALSE. in binary a 0 bit appended is a doubling : it flips the state of
every number not divisible by 13, an even count of them restores it, so
shifts by 4 or 8 bits never change it. user's observation beside it : many
numbers are made of two complementing ones, like separator bits between
segments. numbers in use : library limit 57 [ TRUE ], 53 = 57 - 4 FALSE,
origin of the 53 not known.

## 7 * 11 / 1001 and the frame 999999 -- STRONG [ 2027-01-01 ]

starting point [ user ] : `7 * 11 / 1001 = 1/13`, `142857 * 7 = 999999`, the
switch file `decimal_to_binary_0050_switch.asc`.

- `1001 = 7 * 11 * 13` : leaving one factor out gives its ring,
  `77k / 1001 = k/13`, `143k / 1001 = k/7`, `91k / 1001 = k/11`
- `n * 1001` writes a three digit segment twice, `n * 999 = 1000n - n` writes
  `n - 1` and then what n lacks to 1000 : `77 -> 076 923`, `143 -> 142 857`.
  both together are the frame, `1001 * 999 = 999999`
- the width of a ring is the smallest count of nines its divisor fits into,
  7 and 13 are the first that need six. the width needs no length field
- the 0050 switch is the same marker at every width : the sum up to `10^k` is
  half of `10^k * ( 10^k + 1 )`, for k = 3 `500500 = 500 * 1001`. by 13 its
  lines repeat after six steps : 3 6 0 6 10 1
- `7 * 7 = 49` leaves 10 : 7 is a square root of ten by 13. so for multiples
  of 7 `/ 0.7` acts like `* 7`, switches TRUE and FALSE, and twice is one
  digit step of the ring. likewise each further factor 7 or 11 switches

## closure : the complement that ends a sequence cleanly [ 2027-01-01 ]

user, as recorded back then : 0050 stood for a heartbeat, the switch from
decimal to binary for an 'audio' mode. 0010 and 0110 are unit and group
separators on a spiral of zeros [ 0110 as group separator also in
BRANCH-OPEN-CAPACITY-SESSION-DAG ]. numbers fray at the end until their
complement is found, every disharmonic sequence has a closure that makes it
end cleanly.

checked, with 'clean' read as 'divides evenly by 13' :
- every number can be closed by appending, and **4 bits are the smallest
  fixed width that always does** : three have 8 values, four have 16, and 13
  remainders have to be met. in decimal it takes two digits
- 53 closes with 1010 [ 858 = 66 * 13 ], 57 with 1011 [ 923 = 71 * 13 ]. that
  923 is also the back half of 076923 is noticed, not explained
- of the 16 values 13 are needed, three are left over
- not claimed : that the 4 bits of the old notes were meant this way

## the 1 at the seam -- arithmetic STRONG, the reading is the user's [ 2027-01-01 ]

reading [ user ] : **the +1 usually means 'is a group, seen as one'**.

- 56 + 1 : `1/7 = 14/98`, so its pairs double, 14 28 56 112 .. the 112 does
  not fit a pair, its hundred moves on as one : 56 + 1 = 57, `14 28 57`. a
  carry is the reading word for word
- 13 + 1 : 14 leaves 1 by 13, the count starts again one level up. compare
  '14 is the container of 13' in EPOCH-CHECKSUM-EXCLUSION-ADDRESSING
- 57 = 7 * 8 + 1 = 49 + 7 + 1, `111` in base 7 : one group of groups, one
  group, one unit. 56 is the full page
- 77 - 1 : `77 * 999 = 77000 - 77 = 076 923`, the same seam from the other
  side, a one borrowed back from the group and spent as units
- 7 * 2 = 14 leaves 1 : by 13 dividing by 7 is doubling. 14 28 56 112 leave
  1 2 4 8. this is why `/ 0.7` and an appended 0 bit both switch TRUE and
  FALSE, the 10 in 0.7 only moves the ring one digit
- `1001 = 1000 + 1` : here the 1000 is the group seen as one, and reversed,
  by 1001 it counts as -1 [ the inversion marker, [[topic-1001]] ]. the same
  reading, with a sign

## every 1000 counts as -1 : signed groups -- arithmetic STRONG [ 2027-01-01 ]

grown from `10^3 = -1 [ mod 1001 ]` [ [[topic-1001]] ] and the user's thoughts
'signed BCD' and 'a hint to our binary octal encoding'.

- two switches, not to be confused : passing a 1001 [ three digits on ]
  negates, the digits become their complement and the ring of 1/13 STAYS the
  same one. `* 2`, `* 7`, `/ 0.7` move to the other ring
- a ring is one group with alternating sign, exact :
  `1/13 = +077 -077 +077 ..`, `1/7 = +143 -143 +143 ..` in steps of 1000.
  written without signs -077 is 923 [ 1000 - 77 ], +077 is 076, one borrowed.
  decimal machines keep negative numbers the same way
- the 923 left open under 'closure' : as a part of the ring it is -77 in the
  sense of `1000 - 77`. that it also divides by 13 is `923 = 1001 - 78`, both
  multiples of 13. 77 itself is NOT one [ it leaves 12 ]
- a cell : three BCD digits and a sign, `4 + 4 + 4 + 1 = 13` bits [ 'three BCD
  groups + carry' in VISUAL-ELEMENT-DEDUP-HOLOGRAPHIC-CORE ]. it holds a whole
  six digit ring. sign and carry are one thing here : what passes a group
  comes back negated. no code uses signed BCD so far
- **it holds in every base** : `b^3 = -1 [ mod b^3 + 1 ]`. binary `1000` is 8,
  `1001` is 9, so one octal digit [ 3 bits ] is the half step :
  `1/9 = 000 111 ..`, the ninths are the octal pairs 07 16 25 34 43 52 61 70,
  each adding up to 7. the marker flips every bit of an octal digit
- noticed, not explained : the octal line of the footer
  [ `amos7.encode_octal_header` ] is 19 digits of 3 bits with a separator
  each and one in front, `19 * 4 + 1 = 77`, built like the cell
  `3 * 4 + 1 = 13`, and `77 = 1001 / 13`. it knows an inverted mode, all
  values 0 flips the line

## design proposal grown from this ledger

`data/md/design/CROSS-READOUT-RING-KEY-ADDRESSING.md` — a speculative,
not-implemented security/key-addressing architecture (BMW-L13 cross,
centered radial-vision self-verification, ring-rotation key cycling,
two-layer alphabet addressing) that grew directly out of this session's
`52=4×13`/`52=2×26` findings. Explicitly NOT the same mechanism as the
C25519 key-length finding above — same product, different, independently
consistent reason. Design-only, several items still open (see that doc's
own "open items" section) — don't treat as verified architecture.

## iteration-counter vs. word "quality" — REJECTED-ON-CHECK

`amos-chksum -v`'s harmonization iteration counter (visible in every
signed file's footer as `amos-iterations-remaining`, free to read) was
proposed as a possible code-quality/typo-detection signal, motivated by
`LOVES`=5 iterations vs `FRICTION`=163. Tested properly with a controlled
comparison before building anything on it:

```
real words:  LOVES=5  TRUTH=32  PEACE=110  HAPPY=96  BEAUTY=112  WISDOM=65  COURAGE=45  HARMONY=73
gibberish:   XQZVWJ=16  PLKJHG=22  QAZWSX=244  MNBVCX=27  ZXCVBN=39  LKJHGF=38  POIUYT=64
typo test:   LOVES=5→LOVEZ=11,LOVES1=76,LOFES=69,LOVSE=3
             FRICTION=163→FRICTON=157,FRIKTION=7,FRICTIOn=25
```

No separation between real words and gibberish (averages `~67` vs `~64`,
heavily overlapping ranges). Decisive disproof from the typo test:
`LOVSE` (a transposition typo) converges *faster* than the correctly-
spelled `LOVES` (`3` vs `5`); `FRIKTION` (one letter changed from
`FRICTION`) drops from `163` to `7` iterations, a `23×` swing from a
single substitution. The iteration counter is highly sensitive to exact
byte content in a way disconnected from meaning or correctness for short
strings — consistent with the counter being the output of an iterative
convergence search (`$Z <<= is_true($Z) ? 2 : 1` in `division-13-table`)
rather than a smooth function of anything a human would call "quality."

**Closed, also REJECTED-ON-CHECK at file level** (2026-08-04,
`data/tasks/iteration-counter-quality-results.md`, K3 dispatch
`kfgs1vanv` complete): the rigorous version ran — 5055-file extraction,
two independent blind LLM scorers [ 9B n=240 rho=+0.057 p=0.38 ; k2.7
n=168 rho=+0.033 p=0.68 ], deterministic style metric on the full
corpus [ n=5055 rho=+0.008 p=0.57 ], and a controlled within-file
distortion-injection test [ 12 typo-class bugs + 2 comment-only
controls across 2 base files, temp-key scratch signing ]. bugs moved
the count in both directions [ 9 down / 3 up, swings to ±25k ],
comment-only controls moved it as much as real bugs [ +8671 / -16023 ],
and identical bodies re-signed under different keys give unrelated
counts [ the counter is key/session-dependent, not even a stable
content property ]. the counter tracks bytes chaotically, not quality.
not a usable review-priority signal.

## open / not yet checked

- The `19-to-19` functional-label resonance (`27−8` vs the 19-bit
  boundary-packet width) — flagged as the strongest remaining open lead
  in `recurring-cube-number-collision-audit.md`, not touched this
  session.
- ~~whether any other small prime satisfies `10^(L/2)≡−1 mod p`~~ —
  RESOLVED 2026-10-02 : every prime with even period does [ Midy's
  theorem, swept to 5000 ], see the generalization under the
  digit-complement theorem ; the real 7/13 distinction is sharing period 6.
- The compartmentalization-template cross-reference
  ([[categorical-compartmentalization]] ↔ kimi TOCTOU fix) suggests
  looking for *other* already-fixed bugs this session that match a
  reasoning-template's abstract principle — not yet swept systematically.
- **felt truth vs asserted truth — ANECDOTAL, open.** Taeki ~2016 at TWC :
  a person with, as Taeki saw it, a strong truth connection judged about 10
  personal numbers [ birthdays, favourites, 5-7 digits ] by feel ; 100 %
  overlap with the numerical check [ Crypt::PRNG::Fortuna data, from
  memory ]. base rates measured 2026-12-28 on 150 random 5-7 digit
  numbers : `-num` 56 %, `-modes 4` 27 %, `-modes 7` 29 %, default 13 %
  [ the default is stricter than each mode alone ]. against `-num` a
  chance 10\10 is about 1 in 1000 IF the judgements were split ; the
  record of the individual answers is lost, so it stays anecdotal. no
  script for human tests exists [ bin/dev/true-false-stats is a charset
  table ]. a reproduction : random numbers near 50 % TRUE, double blind,
  30-50 items, answers stored before the check, several people ; separate
  question : are personal favourite numbers TRUE more often than random ones.
  Taeki : this is only the entry level -- the real measure is assertion chain
  DEPTH [ bin/harmony follows TRUE results recursively until a fixed point ] :
  rank-correlate felt strength with chain depth, far less chance-prone than
  a binary match ; needs a quiet harmony mode that prints the depth.

## four crossings and a zero at the end : PYTAURAZUMA counted -- STRONG [ 2027-01-02 ]

user : 'must cross 4 times 0 and end with 0', the `=` of
`-13 = 5 + 42 = .. = -+0` as bearings at a crossing of zero, `.. ` as slots for
statements, and it is about the absence of hidden context.

- the ring `076923` holds one zero. its rotations move it through all six
  places : x1 first, then **x4 x3 x12 x9 inside, four crossings, and x10
  `769230` at the end**. that is the user's wording to the digit
- section 6 of `harmonic-transit-vision-architecture.md` lists x3 x4 x9 and x10,
  counts 3 + 1 and leaves out x12 `923076` [ place 3, counted from 0 ]
- a zero stands in the FALSE rotations only, all six of them, and in none of
  the TRUE ones
- oscillation : `1/13 = +077 -077 +077 ..`, every partial sum lies on the other
  side of 1/13 than the one before. each step crosses, none arrives
- `1001` read in binary is 9, in decimal it leaves 0 by 13. so a 9 can stand
  for 'modulo 13' by that one reading, not as a number
- no hidden context : `769230 / 10 = 076923` is checked from the value alone
- reading, not derived : a statement counts only while all that follows still
  ends at -+0, like a configuration bound to its assertion target. as a
  consensus it lacks a rule for who may fill a slot

## a closed cut may travel : the remainder is the hidden context -- STRONG [ 2027-01-02 ]

user : 'the clean ending requirement is about capturing a longer waveform
cleanly in stream reading, so travel becomes possible'.

- a stream cut in two : what the second reader has to know of the first piece
  is its remainder by 13, nothing else. cut anywhere the second piece read
  alone is wrong in 18466 of 20000 tries, closed with 4 bits in none
- 4 bits closed every one of 20000 random 64 bit pieces
- limit : this closes the count, not the meaning. a phrase has its own end

## three axes times four quarter turns, and 5 is the quarter turn -- STRONG [ 2027-01-02 ]

user : 'i also see the 3 axis [ segments ] 4 crossings correlation'.

by 13 : `5 * 5 = 12 = -1`, `5^4 = 1`, so **5 [ our TRUE ] is a quarter turn**.
`3^3 = 1`, 3 is a step to the next of three axes. every remainder 1 to 12 is
one axis and one quarter, each exactly once :

    quarter    0         1        2         3
    axis 0     1 FALSE   5 TRUE   12 FALSE  8 TRUE
    axis 1     3 FALSE   2 TRUE   10 FALSE  11 TRUE
    axis 2     9 FALSE   6 TRUE   4 FALSE   7 TRUE

- **the truth state is the quarter** : odd quarters TRUE, whole and half turns
  FALSE, on every axis. 0 is the 13th, it has no axis and no angle
- one bit [ * 2 ] is the next axis and a quarter turn at once, so it visits all
  twelve before it returns : 1 2 4 8 3 6 12 11 9 5 10 7 1, a clock of 12
- one decimal digit [ * 10 ] is the next axis and a half turn : the truth state
  stays, after three digits every axis is home and the sign is turned [ 1000 = -1 ]
- it is the frame count of PYTAURAZUMA, 4 positions x 3 rotations + 1. known
  mathematics [ 12 = 4 * 3 without a common factor ], the match with our
  constants is the find
- the scalar waveform of our notes is in HARMONIC-CUBE-ROUTING-MATHEMATICS, 'the
  4-crossing consent protocol' : four quarters make one full turn, it ends at 0,
  only then all of its character is seen. there four quarters are also called a
  quaternion, that is another four : its parts are axes, not steps of one turn
- physics : sound pressure is a scalar wave. transport without a medium or
  beyond distance is not shown by any of this

## collected perspectives, a first group : the side it is seen from -- OPEN [ 2027-01-02 ]

user : collecting the perspectives is the part that works for the absence of
hidden context. naming them as a group and collecting on will reveal something
about the grouping structure itself. likely a minimal 3D self-realization
process, a loop that sustains itself and does workloads on the side.

    same elements          from here        from the other side
    the shared beat        13th             1st
    the carrier            blue             yellow
    the drop at the gate   gone             arrives
    the two of seven       reserve inside   coupling outside

- all four differ in one thing only, the side. so this group has one axis with
  two polarities. chosen by hand from one talk, so no evidence yet
- three such axes and their centre are 3 * 2 + 1 = 7, the plus node. which the
  other two axes are is open. candidates : scale [ one node or a whole group ],
  time [ comes or was ]
- collect what does not fit too, with the same care, else every group confirms
  itself
- the loop : a group shows a gap, the gap is the next question, its answer
  changes the group. it needs input from outside, a closed one only repeats

## blue first, then the payload : frame and groups of three -- STRONG [ 2027-01-02 ]

user : first it creates its own blue palettes as infrastructure, then the rest
for payload, modules and 'devices'. about the black cube with one blue face,
AZURUM 1 blue, ZULUM 0 black [ azurum-singularity-insights.pl, one generated
file, the origin of the picture is to be asked ].

- the turning cube gives `1 000 1 000 1 000 1`, 13 places : a blue frame of 4 and
  3 groups of three. as a binary number it leaves 1 by 13
- the signature line of every file has the same rule : a frame of 20 and 19 groups
  of three, 77 places. both are 4 * n + 1, n = 3 and n = 19
- with payload the frame is always `,`. when all of the payload is zero the whole
  line turns to `.`, frame and payload [ 'all zulum mode' ], so a line that
  carries nothing is still told from one that is missing
- n = 1, one blue and three, has 5 places
- one blue and three behind it : read as one carrier and three blacklights, not
  derived
- the same order in the running system : the cube starts first, zenki on demand

#,,,,,,,,,,,.,,,.,...,..,,,,,,,,,,..,,,.,,,,,,.,.,...,...,.,.,.,,,,,.,,.,,,.,,
#F2YDSIC5CKKSP5IHU2NVBDR35RRKGXF4W7VKQFXVS2IBBSSKHK43BMKMA3XSQOEMKOEFA7XY25PU2
#\\\|GD2TWHZ5OXB6F5GMN27X3PTMV7D2NIHQ7TLNACQ32G75VKCAYUH \ / AMOS7 \ YOURUM ::
#\[7]C7XVC3Q7GENAZRWO2YLCWAOM245VCODKDZWR35RQMTQCXD727KCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
