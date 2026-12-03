# image review : votes, drops, ranking, weighted acquire, safe trash

goal : images stay safe as long as possible, get out of the way as fast as
possible, and every declaration about them is collected and counted.

## slice 1 : viewer keys

- PageUp = up-vote, PageDown = down-vote, Del = drop out of the shown list
- every press counts [ repeats strengthen ] ; drop never touches the file
- keys route as action words to the client zenka [ opencv.viewer.action ],
  like the digit tag actions ; the viewer removes a dropped item itself
  [ viewer.session.drop ] and shows the next one
- panel shows `votes : +N -N drop N`

## slice 2 : vote records [ native, append-only ]

- `<records>/<image-sum>.votes.p7` : one line per event
  `<ntime> <up|down|drop> <context>` [ context = session name \ list ]
- keyed by checksum : votes survive moves, renames and copies
- opencv.votes.add \ opencv.votes.read [ totals + last event time ]

## slice 3 : ranking + review rounds

- `opencv.rank worst=N|best=N [by=votes|quality|both]` : votes, drops and
  quality metrics [ blur, clipping, brightness extremes, classifier scores ]
  -> opens a viewer session, the panel shows why an item ranks there
- confirm one by one or the whole list

## slice 4 : weighted random acquire

- `random-acquire N` picks N images with a weight from votes + quality :
  better ones proportionally preferred, weaker ones proportionally rarer,
  never zero [ a weak one appearing is one more chance to down-vote \ drop ]
- each round's votes feed the next round's weights
- recency : images shown recently are damped [ history position proximity ],
  so a round is not the same set again

## slice 5 : trash means move

- `opencv.trash <sums|list>` : rename into a trash dir on the SAME disk
  [ no usb copy ], relative path kept, an origin record per file
- `opencv.restore <sum>` ; `opencv.trash-purge older=..` a separate step
- records and votes outlive a purge

## recycling : nothing is wasted [ owner 2026-12-03 ]

- trash is not the end : every trashed \ dropped \ down-voted image also
  enters a recycling queue as material [ entropy ] for new characters
- `repeat-faces = N` metric : faces of the SAME identity in one image
  [ wide renders that repeat the character ] -- a ranking signal for
  review, and at the same time the BEST recycling input : many angles of
  one character, a reference model [ qwen edit, the right prompt ] picks
  it up at high quality at once
- little usable material : the model still makes a new character from
  the entropy, which can go into hybridization again
- every image yields at least its background and its colour profile
  [ hsv \ dominant hues from the metrics, the background without the
  characters, contextual-background-continuation.md ] -- no creative loss
  is possible : recycling extracts, cleans and upgrades the elements, the
  extracted parts are better material than the discarded whole
- the extracted elements feed the deduplication with complete material :
  identical \ near-identical parts [ backgrounds, palettes, a character's
  faces at many angles ] collapse into shared nodes -- the size \ node
  reduction is non-destructive, every source stays reconstructable from
  its nodes [ dedup-tree unification ]
- deep visual knowledge : the nodes form a searchable space of elements
  per detected category [ cat fur patterns, faces, backgrounds, palettes,
  textures ]. while an image is shown, the system already matches its
  elements in the background [ idle, under the memory gate ] and keeps
  alternates ready at a relative distance to the current one [ near :
  similar, far : a surprise -- e.g. the cat's fur with a stars \ space
  pattern merged in ] -- unasked, nothing is rendered until chosen
- the viewer offers them per detected element : replace with, or mix in
  as a reference [ a render tree node ] ; the distance is a dial
- tag-for-session key : one key grabs the current element [ any
  category ] into a session group -- quick explorations across
  categories collect the material for the generation \ edit in mind,
  the group later feeds a render tree as references
- the pre-selection learns : every grab, vote, drop and skip refines what
  it offers as already fitting, until the user's feeling and the
  selections align more and more. scoring uses the 13 \ 5 \ 7 harmony
  algorithms [ AMOS7::Assert::Truth, the division by 13 test ] next to
  any other hint or correlation found ; references are fine-tuned with
  their polarity [ a down-vote is a direction too, not only a removal ]
- random element key [ 'r' ] : jumps in the index by a harmonic offset
  [ 13 \ 5 \ 7 based step, not a flat random ], skips elements already
  seen in this session, prefers similarity first [ near the current
  element, the spread widening with each further press ] -- the jumps
  feed the same learning as votes and grabs
- the widening is progressive in the statistical sense [ a distribution
  over distance that shifts outward per press ], not a flat set : flat
  randomness shows too many non-matching elements, which dilutes the
  mental picture being focused and can end a creative mood
- a style coherence prefilter applies before any random pick : elements
  outside the session's style [ palette, texture, the learned fit ] are
  held back, so even far jumps stay within a coherent range
- never weighted by total-set statistics : the stock is skewed by
  imbalanced redundancy [ one character rendered 500 times, another 3 ] ;
  distances and picks run over deduplicated nodes, so a heavily repeated
  element counts once and rare material is not drowned out
- within a style group its own statistics may weigh [ redundancy there is
  a style signal, not a skew ] ; style groups sit under parent groups
  that keep totally different worlds apart [ e.g. photoreal \ painted \
  abstract ] -- the current entropy pool draws only from the parent
  group of the session, crossing a parent boundary is an explicit choice
- grouping from downscaled fingerprints : the cubic pixel spheres of
  data/md/design/VISUAL-SIMILARITY-CUBIC-SORT.md [ 1x1 colour sample,
  4x4 micro, 13x13 ] -- sort by distance at the coarsest sphere first,
  refine inside a group with the next one ; cheap enough for the whole
  stock, a first parent \ style grouping before any embedding exists.
  compute them in the opencv batch [ one more record kind ] ; reuse
  graphics.matrix.visual.* if it exists, else build on that design
- sphere descent with a knob : the volume \ media wheel [ XF86AudioRaise
  \ Lower Volume steps, its press = XF86AudioMute or the wheel button ]
  turns through a ring of the current level -- level 0 : the 1x1 colours
  as a colour wheel ; a press selects that position and maps the wheel to
  the next finer distinction inside it [ 4x4, 13x13 groups ... ] down to
  single images. a fast pre-selection without looking at every image ;
  a long press \ Backspace climbs one level up. the viewer shows the ring
  [ hue strip of the panel as the level 0 dial ]
  mpv already receives these keys on wsl [ maps them to its volume ] : the
  viewer window gets them as gtk key events while focused ; if a grab is
  needed, register for them the way mpv does [ check its input path ].
  the dial mode is toggled on first [ a viewer key ] ; any grab is taken
  only while the dial mode is on and released when it is toggled off --
  outside it the volume keys keep their normal system meaning
- arrow navigation by similarity : Up \ Down move between style groups
  [ ordered by distance from the current group ], Left \ Right move
  inside the group [ ordered by distance from the current image ]. uses
  whatever attributes exist at the time [ 1x1 \ 4x4 \ 13x13 spheres,
  colour metrics, faces, later embeddings and the learned fit ] -- the
  order improves in accuracy and fit as more is known, the keys stay.
  a plain list order [ name, time ] stays one toggle away
- the dial is generic : what it turns depends on what is selected
  [ sphere ring, r spread, the alternates distance, a reference weight,
  polarity ] -- one input path, the context decides the meaning. other
  rotary \ relative devices [ mouse wheel, jog dials, midi knobs ] map
  the same way : turn = fast navigation or fine-tuning, press = descend \
  confirm
- the queue records per image : faces \ angles found, identity, votes,
  why it was dropped ; render trees take from it like any source

## rules

- native formats only [ no json \ sha ] ; BMW checksums as ids
- timers via base.interval.next

## open : a reload ends the batch child

2026-12-03 : twice a running opencv batch child vanished at an opencv
reload [ `reload source` while waiting for memory, `reload all` at ~ image
300 ] -- no reap line, no completion. find what ends it [ process group
signal, exit path of the reload, v7-zenki child tracking ] ; a reload must
leave a running batch alone. the rerun skips done images [ records + sum
cache ], so nothing is lost but time.

#,,..,.,.,..,,,,.,,.,,,,,,..,,,,.,,..,,..,,,,,..,,...,...,,,,,.,,,.,,,,,.,.,,,
#4BRVSXFHORAMOFTJPSRKSX4ASET3YX74IW6ZMX4P5MYN5H5WFL6U6FOVMV2T55ZEULRGYLEDCMHWM
#\\\|VRDAZHBVTVF7NFXOLO46ZETNETT2VI6Q5W5F5CIOG24SLR33W7H \ / AMOS7 \ YOURUM ::
#\[7]UMB6AWJ6XUGKJ7Q6VDSHRZMZ3Q45MNO2KYER5U56PDAKLFLR7ACI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
