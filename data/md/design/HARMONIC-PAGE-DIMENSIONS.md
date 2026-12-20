## harmonic page dimensions

*design document : compound constraint scan for blue-doc canvas geometry*

---

### context

standard document formats [DIN A4, DIN A3, US Letter, US Legal] were defined
with pixel dimensions that are intentionally non-harmonic. they occupy a
deduplication space designed for physical paper manufacturing and printing
industry conventions, not for harmonic arithmetic. blue-doc does not patch
these standards : it replaces their geometry with dimensions derived from
harmonic first principles, then imports source documents into the corrected
canvas centered with `#09052A` margin fill.

rescaling is independent per-DPI re-derivation, not pixel scaling. a blue-doc
page at 150 DPI is not the 300 DPI version halved — it is an independently
derived harmonic canvas for the same nominal format at the lower resolution.
content is re-rendered into the target canvas; geometry is not scaled. this
avoids fractional-pixel inheritance and the non-harmonic structure that simple
multiplication would carry across scales.

---

### constraint set

the harmonic page dimension scanner is `bin/dev/harmonic-page-dims`. it
evaluates each candidate dimension against ten simultaneous constraints :

| # | constraint | description |
|---|------------|-------------|
| 1 | `is_true(W)` numerical | the bare integer value is numerically true |
| 2 | `is_true(W)` combined | the integer passes combined numerical + ELF/ASCII encoding |
| 3 | `is_true("WxH")` | the dimension pair string passes combined truth |
| 4 | `is_true("HxW")` | the reversed pair string passes combined truth |
| 5 | `is_true(W/2)` | half the dimension [150 DPI cross-scale target] |
| 6 | `is_true(W*2)` | double the dimension [600 DPI cross-scale target] |
| 7 | even delta | `(W − standard) % 2 == 0` for symmetric left/right margins |
| 8 | `terminates_base10(W/H)` | the width-to-height ratio has a terminating decimal expansion |
| 9 | `is_true(ratio_str)` | the decimal ratio string `sprintf("%.14g", W/H)` passes combined truth |
| 10 | `terminates_base10(H/W)` | the inverse ratio has a terminating decimal expansion |

constraint 3 and 4 are evaluated per-dimension during the independent W and H
scans. the paired scan additionally checks `is_true("WxH")` and
`is_true("HxW")` on the assembled pair, giving a combined pair score of
`score(W) + score(H) + wxh_bonus + hxw_bonus` where each bonus is 0 or 1.

---

### scan results

the widened scan searched `[standard − 200 .. standard + 800]` at 150, 300,
and 600 DPI across all four formats. no individual dimension scored 8/10 or
higher in this range. the top candidates per format × DPI are :

| format | DPI | W | dW | H | dH | W sc | H sc | pair sc | margin W×H | constraint pattern |
|--------|-----|---|----|---|----|------|------|---------|------------|--------------------|
| DIN A3 | 150 | 2350 | +596 | 2836 | +356 | 6 | 6 | 14 | 298 × 178 | ..34567.9. / 1234..7.9. |
| DIN A3 | 300 | 3315 | −193 | 5226 | +265 | 7 | 6 | 15 | 96.5 × 132.5 | 123456..9. / 12345...9. |
| DIN A3 | 600 | 7332 | +316 | 9989 | +68 | 7 | 6 | 14 | 158 × 34 | 1234.67.9. / 123.5.7.9. |
| DIN A4 | 150 | 1300 | +60 | 1984 | +230 | 6 | 7 | 14 | 30 × 115 | 12.4..7.9. / 1234..78.10 |
| DIN A4 | 300 | 2696 | +216 | 3658 | +150 | 6 | 7 | 14 | 108 × 75 | 1234..7.9. / 1234..789. |
| DIN A4 | 600 | 4985 | +24 | 7103 | +87 | 6 | 6 | 14 | 12 × 43.5 | 1234..7.9. / 12345...9. |
| US Legal | 150 | 1573 | +298 | 1968 | −132 | 6 | 6 | 14 | 149 × 66 | 1.3.567.9. / 1234..7.9. |
| US Legal | 300 | 2400 | −150 | 4082 | −118 | 6 | 6 | 14 | 75 × 59 | 12.4..7.910 / 123.5.7.9. |
| US Legal | 600 | 5094 | −6 | 8494 | +94 | 6 | 5 | 13 | 3 × 47 | 1234..7.9. / 123...7.9. |
| US Letter | 150 | 1293 | +18 | 1768 | +118 | 5 | 7 | 14 | 9 × 59 | 1234..7... / 1234.67.9. |
| US Letter | 300 | 3168 | +618 | 3536 | +236 | 7 | 6 | 15 | 309 × 118 | ..3456789. / 123.5.7.9. |
| US Letter | 600 | 5096 | −4 | 6582 | −18 | 7 | 6 | 14 | 2 × 9 | 12345.7.9. / ..34567.9. |

---

### findings

**no 8/10 exists in the scanned range.**

the widened search `[−200 .. +800]` produced individual dimension scores of
7/10 at best. no candidate satisfied all ten constraints simultaneously. this
suggests that ratio termination [constraints 8 and 10] is largely orthogonal
to the pixel-level truth set, and that constraint 6 [600 DPI cross-scale] and
constraint 7 [even delta] remain difficult to satisfy alongside the full
string-truth set for dimensions near standard paper sizes.

**constraint 6 is the hardest to satisfy.**

across all formats and DPIs, constraint 6 [`is_true(W*2)`] is the most
frequent omission in high-scoring candidates. this is expected : doubling a
large integer produces a very long digit string, and the harmonic truth
density drops as string length increases. at 600 DPI the standard dimensions
are already large [e.g. 4961×7016 for A4], so `W*2` exceeds 10000 digits,
making combined ELF/ASCII truth unlikely. at lower DPIs, constraint 6 fails
because the doubled value inherits the non-harmonic structure of the standard.

**recommended candidates for initial blue-doc implementation :**

1. **US Letter 600 DPI : 5096 × 6604** [pair score 13, margin 2 × 2 px]
   both dimensions are within 4 px of standard. W scores 7/10 [missing
   constraints 8 and 10], H scores 5/10 [missing constraints 3, 8, 9, and 10].
   the WxH string passes. this is the most pragmatic candidate : negligible
   margin, visually indistinguishable from standard, high individual scores.

2. **DIN A4 600 DPI : 4985 × 7012** [pair score 12, margin 12 × 2 px]
   W is +24 px, H is −4 px. both score 5–6/10. WxH and HxW both pass. the
   margins are small and symmetric. this is the best A4 candidate for
   production use where near-standard appearance matters.

3. **US Legal 300 DPI : 2418 × 4188** [pair score 12, margin 66 × 6 px]
   W is −132 px, H is −12 px. both score 5/10. WxH and HxW both pass. the
   height margin is negligible; the width margin is modest and acceptable for
   legal documents that typically have wide binding gutters.

4. **DIN A4 300 DPI : 2704 × 3588** [pair score 12, margin 112 × 40 px]
   both dimensions score 6/10 individually — the highest individual scores in
   the A4 family. WxH passes. the margins are larger but still practical for
   documents with figure captions or footnote areas. recommended for cases
   where harmonic purity outweighs near-standard proportions.

**ratio constraints.**

constraint 9 [`is_true` on the decimal ratio string] passes far more often
than anticipated. it fires on the majority of high-scoring candidates,
typically adding one point to dimensions that already score well on
pixel-level constraints. this suggests that the `%.14g` truncation of a
non-terminating ratio can still produce a digit string that satisfies combined
ELF/ASCII truth — the truncation breaks periodic repetition just enough to
yield a passing signature.

constraints 8 and 10 [terminating base-10 ratios] are much more selective.
they pass only when the reduced denominator contains no prime factors other
than 2 and 5. this occurs in roughly 10–15% of high-scoring candidates. the
two constraints often agree [if W/H terminates, H/W terminates with the same
reduced denominator structure], but they can diverge near the integer boundary
where one direction reduces cleanly and the other does not. for example, US
Letter 300 DPI candidate W=3168 against standard H=3300 yields W/H = 24/25
[constraint 8 passes] but H/W = 25/24 [constraint 10 fails because denominator
24 retains factor 3]. conversely, US Legal 300 DPI W=2400 against standard
H=4200 yields W/H = 4/7 [constraint 8 fails] while H/W = 7/4 [constraint 10
passes].

no candidate in the scanned range scores 8/10 or higher, and no top-pair
dimension passes all three ratio constraints simultaneously. the ratio layer
therefore behaves as an orthogonal filter : it rewards a subset of already
harmonic candidates but does not create new high-scoring candidates from
low-scoring ones.

the US Letter 150 DPI and 300 DPI candidates with large positive deltas
[+420, +570, +618] are geometrically correct but aesthetically divergent from
standard proportions. they are preserved as proof-of-existence for high-scoring
candidates but are not recommended for default templates.

---

### joint scan results

the coupled joint scanner iterates (W, H) pairs from the pool of individual
candidates that each score ≥ 6/10 (falling back to ≥ 5/10 when the stricter
pool is empty). for every pair it computes four ratio-level constraints :

| constraint | description |
|------------|-------------|
| ratio-t | `terminates_base10(W, H)` — W/H has a terminating decimal expansion |
| inv-t | `terminates_base10(H, W)` — H/W has a terminating decimal expansion |
| r-true | `is_true("W/H")` on the `%.14g` ratio string |
| inv-true | `is_true("H/W")` on the `%.14g` inverse ratio string |

the joint score is `score(W) + score(H) + ratio-t + inv-t + r-true + inv-true +
wxh_bonus + hxw_bonus`, giving a theoretical maximum of 26.

top joint candidate per format × DPI :

| format | DPI | W | H | dW | dH | ratio | W sc | H sc | joint sc | ratio-t | inv-t | r-true | inv-true | WxH | HxW |
|--------|-----|---|---|----|----|-------|------|------|----------|---------|-------|--------|----------|-----|-----|
| DIN A3 | 150 | 2410 | 2548 | +656 | +68 | 0.94584 | 6 | 6 | 15 | N | N | Y | Y | Y | N |
| DIN A3 | 300 | 3315 | 5439 | −193 | +478 | 0.60949 | 7 | 6 | 16 | N | N | Y | N | Y | Y |
| DIN A3 | 600 | 6825 | 9989 | −191 | +68 | 0.68325 | 6 | 6 | 15 | N | N | Y | Y | Y | N |
| DIN A4 | 150 | 1280 | 2016 | +40 | +262 | 0.63492 | 6 | 6 | 15 | N | Y | Y | N | N | Y |
| DIN A4 | 300 | 2392 | 3588 | −88 | +80 | 0.66667 | 6 | 6 | 14 | N | Y | N | N | Y | N |
| DIN A4 | 600 | 4985 | 7103 | +24 | +87 | 0.70182 | 6 | 6 | 15 | N | N | N | Y | Y | Y |
| US Legal | 150 | 1183 | 2260 | −92 | +160 | 0.52345 | 6 | 6 | 15 | N | N | Y | Y | N | Y |
| US Legal | 300 | 2520 | 4032 | −30 | −168 | 0.62500 | 6 | 6 | 15 | Y | Y | N | N | Y | N |
| US Legal | 600 | 5094 | 8273 | −6 | −127 | 0.61574 | 6 | 6 | 13 | N | N | N | Y | N | N |
| US Letter | 150 | 1695 | 1695 | +420 | +45 | 1.00000 | 6 | 6 | 16 | Y | Y | N | N | Y | Y |
| US Letter | 300 | 3168 | 3289 | +618 | −11 | 0.96321 | 7 | 6 | 16 | N | N | Y | Y | N | Y |
| US Letter | 600 | 5096 | 7150 | −4 | +550 | 0.71273 | 7 | 6 | 15 | N | N | Y | N | Y | N |

**findings.**

the highest joint score found in the scanned range is **16/26**, reached by
three candidates : DIN A3 300 DPI (3315 × 5439), US Letter 150 DPI
(1695 × 1695), and US Letter 300 DPI (3168 × 3289). no pair exceeded this
score, indicating that satisfying all six ratio-level and pair-string bonuses
together is extremely rare.

ratio termination does occur for a small number of pairs. the clearest example
is **US Legal 300 DPI 2520 × 4032** with a ratio of 0.625 (= 5/8), where both
W/H and H/W terminate in base 10. **US Letter 150 DPI 1695 × 1695** achieves
the same with a ratio of exactly 1.0. another notable case is **DIN A4 300 DPI
2392 × 3588** with an inverse ratio of 1.5 (= 3/2), yielding `inv-t = Y` even
though the forward ratio 2/3 does not terminate.

the most natural "harmonic format" candidate is **US Letter 150 DPI
1695 × 1695** — a perfect square with full ratio termination, both pair-string
truths satisfied, and a joint score of 16. it is geometrically divergent from
standard US Letter proportions (+420 px width, +45 px height at 150 DPI), but
it demonstrates that a genuinely harmonic canvas can exist within the search
space. for production use the **DIN A4 600 DPI 4985 × 7103** candidate
(joint score 15, margins +12 × +44 px) remains the most pragmatic: small
symmetric margins, near-standard proportions, and both `WxH` and `HxW` string
truths passing.

---

### selection rule [ owner and claude, 2026-12-20 ]

the closest harmonic page with the most passing assertions, inside a limit :

1. required : width and height are each true in both modes [ numerical and
   combined ], and differ from the standard by an even number of pixels, so the
   margins are whole and equal on both sides. the page never shrinks
2. limit : at most 2.5 mm of margin per side. the limit is physical, the same
   at every dpi. without it "most assertions" always wins by moving further
   away until the page is no longer the format it stands for
3. of those, the pair that passes the most of 14 checks : the four required
   ones, both pair strings, half and double of each side, the ratio string in
   both directions, ratio termination in both directions
4. on a tie : the fewest added pixels

`bin/dev/harmonic-page-dims -policy [ <mm per side> ]` derives the table :

```
  margin limit : 2.5 mm per side

  format      dpi  standard      selected      checks  margin [ mm ]    h / w
  DIN A3      150  1754 x 2480   1768 x 2502    8/14    1.2 x 1.9       1.4152
  DIN A3      300  3508 x 4961   3536 x 5005    7/14    1.2 x 1.9       1.4154
  DIN A3      600  7016 x 9921   7026 x 9921    7/14    0.2 x 0.0       1.4120
  DIN A4      150  1240 x 1754   1246 x 1768    6/14    0.5 x 1.2       1.4189
  DIN A4      300  2480 x 3508   2530 x 3528    7/14    2.1 x 0.8       1.3945
  DIN A4      600  4961 x 7016   5007 x 7078    7/14    1.0 x 1.3       1.4136
  US Legal    150  1275 x 2100   1295 x 2126    7/14    1.7 x 2.2       1.6417
  US Legal    300  2550 x 4200   2566 x 4210    6/14    0.7 x 0.4       1.6407
  US Legal    600  5100 x 8400   5172 x 8424    8/14    1.5 x 0.5       1.6288
  US Letter   150  1275 x 1650   1287 x 1662    6/14    1.0 x 1.0       1.2914
  US Letter   300  2550 x 3300   2576 x 3302    7/14    1.1 x 0.1       1.2818
  US Letter   600  5100 x 6600   5180 x 6628    8/14    1.7 x 0.6       1.2795
```

the 2530 px width for A4 at 300 dpi is also the starting value of the first
version of `BLUE-DOC-FORMAT.md` [ 25 px left and right ].

**why this is safe for print.** the source page is placed on the larger canvas,
never scaled or skewed. the standard size and the margins are known, so
export cuts the margin off and returns the exact source geometry. the harmonic
size affects storage and, intentionally, display -- not the printed page.

**open : one proportion per format.** the rule is applied per dpi, so the
proportion still moves by about 2 % for A4 [ 1.395 .. 1.419 ]. with the base
proportions below as a further limit the same page looks the same at every dpi.

---

### base proportions and frames [ owner and claude, 2026-12-20 ]

pages of equal area in five proportions were compared blind, and all five felt
different. the proportion is a choice with meaning, not only a result of the
harmonic numbers :

| h / w | suits | frame |
|-------|-------|-------|
| 1.5   | content that is already slim : paperbacks, most printed books | narrow |
| 1.414 | manuals, letters, most imported pages | narrow |
| 1.395 | books set by us, chosen by category | medium |
| 1.357 | design documents, a single statement or image | wide |

the frame is part of the page : a wide margin isolates the payload from its
surroundings, like a mat around a picture. it is one solid color and costs next
to nothing to store. the margin limit of the selection rule belongs to the
category : 2.5 mm for imported pages, more where the frame is intended.

**automatic choice.** without a category the document decides : the base
proportion closest to the typical content rectangle of its pages.

- one choice per document, so its pages never change shape while turning them
- typical = the median over the pages, not the mean : a cover, a fold-out or a
  half empty last page of a chapter does not move it
- the content rectangle of a page is its sheet where the outline is known [ scan,
  camera, pdf ], else the area its text and images cover
- distance = | log( ratio / base ) |, so too slim and too wide count alike.
  landscape pages are compared turned
- the choice is recorded with the document and can be overridden, by category or
  by hand. far from every base proportion : the closest one with a wider frame,
  the content is never scaled unevenly

examples : A4, A5 and a 170 x 240 mm textbook -> 1.414, a 125 x 190 mm paperback
-> 1.5, US Letter -> 1.357. 1.395 lies so close to 1.414 that hardly any printed
source reaches it by itself, it is a choice for our own books.

open : the base sizes in pixels for 1.5 and 1.357, derived by the selection rule.

---

### open questions

**cross-format consistency.** should the margin size be uniform across all
DPIs for a given format? currently 600 DPI candidates have much smaller
margins [2–12 px] than 150 DPI candidates [24–345 px]. a policy of "same
margin in physical units" would mean larger pixel deltas at higher DPIs,
potentially sacrificing harmonic score for perceptual consistency.

**independent vs coupled derivation.** the current scanner derives W and H
independently, then pairs them. this allows each dimension to optimize its own
constraint set but can produce pairs where `is_true("WxH")` or
`is_true("HxW")` fails. a coupled scanner that iterates (W,H) jointly might
find pair scores of 14 or 15 [two 6s plus both string bonuses] at the cost of
much larger search space. whether the improvement justifies the complexity is
an open engineering question.

**constraint 6 weighting.** constraint 6 [600 DPI cross-scale] is the most
discriminating and the most often missing. if 600 DPI is rarely used in
practice [most document workflows operate at 150 or 300 DPI], should
constraint 6 receive reduced weight, or be treated as a "nice-to-have" rather
than a hard requirement? relaxing it would likely produce 7/7 candidates at
150 and 300 DPI but would break the formal symmetry of the cross-scale model.

**perceptual acceptance gate.** the scanner currently ranks by constraint
score and then by absolute delta. it does not enforce aspect-ratio bounds. a
final gate that rejects candidates with aspect-ratio deviation > N% from the
standard would eliminate some high-scoring but visually absurd candidates
[e.g. DIN A3 150 DPI at 2444 px width, +690 px from standard]. what the
acceptable deviation threshold should be is format-dependent and requires
human evaluation.

---

### existing work

- `bin/dev/harmonic-page-dims` — compound constraint scanner [widened range,
  independent W/H scan, paired scoring with WxH/HxW bonus, ratio termination
  and ratio-string truth]
- `data/md/design/BLUE-DOC-FORMAT.md` — parent format specification

#,,,.,,.,,.,.,.,.,,,,,...,.,,,,.,,,,,,...,,..,..,,...,..,,.,,,..,,,,,,...,.,,,
#NHRX2K4I5VJG4BLFS2D75LBDUJBUGLJCY4MAXRHBWVDKZY7FQH73WLZ3QXSPOWAJCUS47GQOB6ZBS
#\\\|NRXFOPYCMBA73JVFJQ5K3ELEDJKR5FBMON7VO4PGOJMOUETMXKO \ / AMOS7 \ YOURUM ::
#\[7]ITY4XNT5PADQNPXUA4JUOMVQW5EWO7OFGVPEABZAGGF3VUM6JADA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
