# psytrance library : stem decomposition, dynamic remix, optical controllers

brief [ 2026-10-02 ]. on the list for ~20 years ; the tools now exist.
software first, hardware later.

## goal [ user ]

take a psytrance library apart into basslines and other elements and remix
it completely dynamically ; similarity sorting prepares fast switching
between members of the same or a compatible category. combined with
touchscreen interfaces and later midi-style hardware.

## phase 1 : decomposition and analysis

- **stems** : demucs [ open source, meta ; drums \ bass \ vocals \ other ]
  on the gpu. full-library runs are long full-load jobs -> after the fan
  repair or with a lowered power limit
  [ `data/ai-mem/claude/project-host-pc-warranty-until-2027-02.md` ]
- **analysis** : essentia or librosa -> tempo, beat grid, key, phrase
  boundaries [ psytrance : 4/4, ~138-148 bpm, 16 \ 32-bar phrases ]
  . darkpsy and hi-tech run faster, 169 measured in the first trial : search
    up to 200 bpm, and check half and double tempo
- **storage** : stems as content-addressed segments [ checksum per stem,
  dedup across the library ] ; metadata per stem : bpm, key, phrase map,
  source track

## phase 2 : similarity

- audio embeddings per stem [ clap, openl3 or similar ] -> vectors
- similarity tree [ reference-tree style ] : same category = same stem
  type + close embedding ; compatible = tempo within stretch range + key
  compatible [ camelot wheel neighbors ]
- precompute nearest compatible neighbors so switching is instant

## phase 3 : live remix engine

- shared beat grid as the clock [ network clock analogy ]
- swaps only on phrase boundaries [ the "when" is predictable, the "what"
  open ]
- constant-power crossfades [ cos \ sin, cos² + sin² = 1 ] ; make-before-
  break handover between stems
- key matching \ time stretching where needed

## phase 4 : interfaces

- touchscreen first [ dark violet \ blue ui, calm defaults ]
- later hardware : magnetically balanced, hovering, translucent controls ;
  blacklight via fiber optics, fluorescent acrylic or resin, polarization
  and blue tint filters ; light translated into sensor values with no
  visible wires, and able to read the mixed result back
  - relevant physics : **photoelasticity** -- transparent plastics under
    polarized light show stress as color fringes ; a camera \ photodiodes
    behind crossed polarizers can read force and deformation optically
  - levitation position : hall sensors or optical tracking of the
    floating element

## materials list [ user, 2026-12-10 ]

already chosen once, postponed only : fluorescent translucent acrylic
plates, laser cutter, plotter, 3D printer, liquid plant resin, fluorescent
ink, fluorescent foil, blue tint foil, uv leds, fiber optics, neon granulate,
polarization foil, antistatic foil. the software side [ tuning-dials-
channel.md : terminal, touch, midi ] needs none of it and comes first.

3D route : shapes as scripts [ openscad, marching cubes for metaball forms ]
rendered locally and printed from the same definition, povray for the glowing
view ; kimi 3D Make [ chat app, k3.1 pro ] for quick objects by hand.

## later : physical crystal displays [ user, 2026-10-18 ]

the same base technology for the translucent crystal display surfaces
[ data/yaml/prompts/image/psytrance-network-kitten.yaml, layers.no_grey ] :
FREQUENCY TRANSPOSITION of uv light supplied through fiber optics.
- uv leds, fiber optics, neon fluorescent translucent foil ; external
  blue-grey and blue tinted foil layers -- the grey likely at least one
  polarization filter [ the darkening grey tint of the colour rules : a
  filter that only attenuates, with a blue bias, never grey light ]
- fluorescent ACRYLIC plates too [ cheap on ebay, comfortable sizes ].
  laser cutting by colour : a co2 laser [ 10.6 um ] is absorbed by the
  acrylic itself and cuts every colour ; a blue diode laser [ ~450 nm ]
  passes through clear, blue and violet plates and fails on exactly the
  colours wanted here. check the material is acrylic [ PMMA ] -- never
  laser-cut PVC [ chlorine gas ] ; polycarbonate cuts badly and burns
- inspiration [ user ] : the rectangular amiga power and disk leds -- an
  evenly lit flat face instead of a point. edge-lit fluorescent acrylic
  segments as their next generation : status lights that follow the
  no-point-source rule by construction
- reflection by shape [ user ] : square \ rectangular media reflect
  internally differently from round ones, and that matters in our
  topology. a square light pipe mirrors its source into a regular GRID
  of virtual images [ kaleidoscope ; why square and hexagonal mixing rods
  homogenize light and round ones do not ] -- the cubic lattice appears
  inside the material by itself. returns with the povray track [ photons,
  interior reflection ]
- holographic [ user ] : interlaced layers coexist in one medium, each
  seen from its own angle -- all it needs to always work is observer
  movement, likely with a tracked viewpoint. known relatives : lenticular
  and parallax-barrier displays, light-field displays, head-tracked
  "window" rendering. the rendered side has it too : a tracked viewpoint
  drives the camera rig [ reference roles ] and the crystal display reads
  differently from each side
- focal length as a tuning dial [ user ] : layers at different depths,
  the focus selects one -- a spatial channel, tuned in context like a
  radio station. angle picks the view, focus picks the depth. known
  relatives : refocusable light fields [ light-field cameras ], multi-
  layer and volumetric displays with real focus cues
- ONE device group [ user ] : the same plates are display, sensor and
  control surface at once, with a magnetic component -- e.g. magnetically
  balanced floating midi faders, fully translucent, read optically [ the
  controller hardware above : levitation, photoelasticity, readback ]
- readout without cameras [ user ] : cheap raspberry pi \ arduino colour
  sensors return the light's colour as a value [ e.g. TCS34725 rgb +
  clear, AS7341 with 11 spectral channels, i2c ] ; filter foil or plates
  in front set the range mapping as desired ; a fiber optic cable can
  carry the light to the sensor, so the sensing point needs no
  electronics. one sensor per channel, far cheaper than cameras
- uv and ir sensing [ user, 2026-10-18 ] : uv ccd cells are cheap too ;
  with ir in combination -- uv + ir cameras and calculated interference
  to visualize human auras, e.g. at a psytrance party. what each band
  measures : near-ir [ ~700-1000 nm, plain ccd \ cmos without the ir
  filter ] sees skin and fabric differently ; THERMAL ir [ 8-14 um, a
  microbolometer, cheap arrays like the MLX90640 32x24 ] sees body heat
  and the warm air rising around moving people -- a real field around
  each dancer ; uv sees fluorescence [ blacklight-lit clothing, skin ].
  the combination renders a live field per person. the data side has
  auras already : space.orbit.aura.build [ data/md/design/
  SPACE-ENGINE-MASTER.md, aura profiles from reference history ]
- variants : liquid resin and fluorescent ink, 3d printed structures ;
  tools needed : a laser cutter, a 3d printer
- when the funds allow ; the rendered versions come first

## later : the goa party use case [ user, 2026-10-18 ]

the system at a party : not only remixing but CREATING the sound [ the
user has ideas how ] -- full rhythm awareness, harmonizing algorithms in
context, the full psychedelic spectrum. audio systems then need capable
graphics cards -- because of OPTICAL AND SPATIAL TRANSLATION [ user ] :
the sound is light and optics in between, generated through spatial
fields ; magnetism likely plays a role, and even kinetics in
gravity-free space [ simulated motion as a sound source ], and field
effects in general [ interference, resonance, propagation ]. a musician can still lead [ user ] -- like FLY-BY-WIRE :
the musician steers intent, the system manages the realtime complexity
underneath [ rhythm, harmonizing, the stems and layers in context ] and
keeps it within what works. the genre this opens [ user ] : DEEP
[ HOLOGRAPHIC ] FRACTAL TRANCE -- goa-trance invented within goa-trance,
each layer a full piece of the style that can be opened further ; depth
through layering and slow change, not speed. the visuals : large hologram-like displays that adjust
to what THEY see [ the uv \ ir sensing above : the dancers' fields feed
back into sound and light ].

primitive display build [ user ] :
- two mosquito nets holding fluorescent grains, glued together with
  resin ; light supplied through fiber optics [ uv, as above ]
- each display is INITIALIZED by a mapping : cameras correlate every
  light strand and level with its target area and colour effect, which
  yields a translation matrix that maps the output onto the resolution
  the display really has [ irregular grain positions included ]
- known technique to build on : camera-based pixel mapping of irregular
  led installations and projector-camera calibration [ light one channel
  at a time or in coded patterns, find where it lands ] -- coded
  patterns [ binary \ gray code ] need log2 N frames instead of N
- re-initialize when the net is moved or a fiber shifts ; the cameras
  can also check the mapping live

## later : computing with the light itself [ user, 2026-10-02 ]

uv source + fiber optics + fluorescent color thresholds can also
CALCULATE : intensities and colors as values, fiber couplers as sums,
filters as weights, fluorescence thresholds as the nonlinear step -- the
formula hardwired in geometry and materials, finetuned by hand.
- prior art : photonic \ optical neural networks ; diffractive optical
  networks [ ozcan lab, ucla, 2018 : 3d-printed passive layers that
  classify at the speed of light ]
- known limits : a few bits of precision [ noise ], drift with
  temperature, fluorescent dyes bleach under uv over time -> needs
  recalibration and a reference channel, like the formation-as-reference
  principle

## rights

splitting and remixing one's own library for personal use is fine ;
publishing remixes of other artists' tracks needs their permission.

## later : the journey through what the present guests love [ user, 2027-01-01 ]

the remix engine, the goa party use case and the event displays combined
[ `data/ai-mem/claude/project-2026-12-20-festival-base-network.md` ].

- the audio equipment prioritises elements and sequences for which it has an
  educated guess that many will love them
- from there it calculates the journey through the pool of loved styles of
  the users who are present
- plus the sensor feedback from the floor
- energetic inertia and phases : even the optimum can not be kept up, calming
  phases are required. when the floor starts to empty, that is the opportunity
  to transition into one [ user ]
- waves of leaving and arriving overlap, for the arrivals it is still the
  beginning of the party : send off the leaving with a calming phase while
  newly energized basslines catch the newcomers, the balance a good dj
  finds [ user ]. separate stems make both possible at the same time
- a dj can still steer it, on an advanced touch screen interface with dynamic
  audio flow visualization. the system thinks ahead and offers a calming
  phase beside a steady one, at the exact matching moment [ user ]
- worked out by claude, open : the offers are visible branches ahead of the
  playhead, each can be heard in the headphones first. without a choice the
  steady one continues, nothing ever stops for a missing answer
- the sound flows on a spiral into a vortex [ user ]. worked out by claude,
  open : one turn = one phrase, so the same angle is the same place in the
  phrase and the change point always lies in the same direction. the future
  is outside, the present at the rim of the vortex, one thread per stem
- basslines align on the spiral arms, and a transfer straight outward revives
  sounds, filters or melodies that have already passed [ user ]. it stays in
  time by construction : same angle = same place in the phrase, only the turn
  changes. so the last turns stay visible inside instead of vanishing. key
  and a changed tempo still have to be matched [ phase 3 ]
- a return waits for the moment when it is least expected and yet most
  fitting [ user ]. worked out by claude, open : both values multiplied, so
  neither alone is enough. it fits the rule of phase 3, the when is
  predictable, the what is open
- listeners will feel that they saw it coming. the better returns are those
  with the shorter felt foreknowledge, down to milliseconds [ user ]. so the
  measure is the lead time of the recognition, not expected or unexpected
- hearing a known track as if for the first time [ user, own practice at
  parties ] : delay the remembered audio until the played one precedes it,
  then focus on all that sounds different from how it was heard so far
  . the memory keeps locking on to the same compounding entropy until its
    noise covers the real experience, even on the best audio system. it
    works completely when the build-up is muted early, by raising what
    already feels and sounds different
  . not fighting it but sabotaging it : it is parasitic and needs the
    feedback loop, its focus is the resonance, not accuracy or diversity.
    the resonance of the actual bass and high frequencies, led into that
    feeding mechanism, dissolves the adapter, and a spiral of the present
    moment dissolves the recording too : its grip is flatter next time
- first trial, 2027-01-01, one released 49 minute dj mix at 169.05
  bpm [ with a stretch at 159.4 from 20:40 to 22:30, seen only later ], one turn = 16 bars, three bands as colours : 128 turns, the
  beats line up as spokes through the whole mix without any correction.
  breaks show as rings, repeated accents as fields at the same angle. not
  tried yet : a mix with changing tempo, separate stems
- second trial, beat-following, one mix each, so no proof for a style yet :
  . darkpsy 169.0 bpm with one stretch at 159.4, 11 breaks per hour
  . forest  164 -> 172 rising slowly, 14 breaks per hour
  . goa     136 -> 151 rising in steps, 18 breaks per hour, the tracks are
    visible as separate zones
  . morning 146.0 constant, 24 breaks per hour
- built, 2027-01-01 : `audio.beat-course <file>` and `audio.phrase-spiral
  [bars=<n>] <file>` in the audio zenka. one native record plus a raw grid
  per mix [ `/var/protocol-7/audio/beat-course/` ], the source for every
  later reader : povray, graphics-matrix, a live view beside mpv [ beat
  times <-> playback position ]. open : track boundaries, the phrase start,
  spokes still wave by about 15 ms with the sound of the bass
- trance index, first trial [ not a detector yet ] : steady bass pattern times
  change of the upper bands over eight blocks of four bars. one mix each :
  forest 0.57, morning 0.56, darkpsy 0.54, goa 0.54 ; made up dull beat 0.00,
  noise 0.25. the gaps between the styles are too small to rank them
  . expected by the user [ said after seeing these numbers ] : forest highest,
    goa lower as the older style
  . next : five mixes per style, and real opponents [ techno, house,
    progressive ], else it may only measure electronic music with a beat
  . missing in the three loudness bands, which end at 5.4 kHz in mono : sound
    colour moving within a note, wandering notches of phasers and flangers,
    melody returning changed or copied, movement between left and right
  . later : warn of a slow drift to tamer sound and offer what fitted earlier
    that night. a hint, never an alarm, and a calming phase is no drift
- the divider chain, measured on the four stored mixes [ one per style, so
  portraits of four mixes, not of styles ] :
  . splitting 128 beat windows top down into what is new at 1 2 4 8 16 32
    beats : nearly half of the upper band pattern and two thirds of the bass
    is in the single beat already, about half of the upper bands never returns
    in the same form. goa adds at 2 and 4, darkpsy at 2, 4 and 8
  . nothing repeats at 32. an earlier similarity measure showed a peak there,
    most likely made by its own 33 beat average. no accent every 5 beats
  . changes of loudness within 32 beats : morning and forest move bass first,
    the upper bands follow. the idea of treble sinking into the bass is not
    confirmed on that scale ; gliding lines within a sound are not tested
- phrase anchor as key frame [ user ] : find it anew after every break, from
  where things change, not from what repeats
  . built for breaks [ `audio.beat-course.seams`, record v2 ] : the tempo
    decides, the shared angle of the returns only where the tempo leaves the
    count open by about half a beat. forest mix at 26:04 : one beat taken out,
    likely right, not proven. the morning mix moves on by a beat near 27:00
    while the count is right, so an angle alone must never correct
  . an unclear start or end is counted from the nearest clear place [ record
    v3 ] : the morning mix had been guessed at 192 bpm in its first 40 seconds,
    it starts at 146. a clear intro keeps its own tempo
  . open : the start of the phrase itself, track changes
  . found by the user on the running spiral : silent spots keep their angle
    from turn to turn. counted from one kick return to the next, after breaks
    of five beats and more : an exact multiple of 32 beats in 45 percent of
    cases [ forest ], 31 [ morning ], 17 [ goa ], 5 [ darkpsy ], chance 3 ; a
    multiple of 8 in 45 to 51 percent in all four, chance 12. the return is
    strict, the start of a break is much freer
  . so 32 beats is no repeating pattern but the grid of changes. anchor : take
    the grid that most returns of a stretch share. a jump of that angle may be
    a track change, not checked yet
- backwards echo [ user ] : a slow rise with a sudden end, its end marks the
  entry. direct, or translated into another sound \ pitch, which an exact
  pattern comparison counts as new. the user's reading : the rise collects
  frequencies and aligns them at the reversal point. test on about 90 breaks :
  does a longer or stronger rise go with a stronger entry
- silence and return, measured on the same four mixes :
  . 115 complete silences of up to four beats, 67 of them one beat long. the
    bass is not louder after them, so the stronger feel is not in its level
  . long kick breaks end suddenly in most cases, a slow filtered return with
    a jump at its end is rare [ clear example : morning mix, after 3 minutes ].
    only the lowest band and the last eight beats were searched
  . open : does a silence stay inside the count or add a beat [ the 5 ]
- rule [ user ] : an effect is a corrective exception, never a pattern. it
  grounds the expectation of how the rhythm goes on, and the noise built up
  there. so the index gives no points for the number of effects, and a tool
  for djs remembers what was used that night and mostly stays silent
  . to test : do effects follow stretches where little changed for long
- transfer, defined by the user : amplitude goes from high frequencies, above
  all wideband noise, to low ones sorted by the rhythm. targets : the drum, a
  continuous bass resonance that is no drum [ and from there the drum ], or
  both. noise extraction from high to low
  . to measure : noise share of the upper range [ flat spectrum against clear
    lines ], level of the steady bass tone apart from the kick, kick level
  . counts as transfer only when the fall above predicts the rise below, in
    amount, better than at random places. a fall and a rise alone do not
- predictions, written before any new mix is measured [ the four mixes gave
  the ideas, they are no judges ; then twenty new ones and the opponents ] :
  . after several silences in quick succession the calm is longer than after a
    single one [ four mixes : median 640 against 317 beats, 19 and 52 cases ]
  . more noise wound up before a return, stronger low range after it
  . effects follow long stretches of little change more often than chance
- next for the tracker, from how a dancer finds the beat [ user : sample which
  side is in the sound already, take it as the base, then join the other ] :
  start at the clearest stretches and count outwards in both directions. an
  unclear place becomes a seam between two certain parts, stored with how many
  beats it is open by, and a sharp silence or return next to it may close it
- finer hearing must also tell apart : kick [ by its click ] and a doubled,
  drifting bass in time, and the side to side movement of the treble. first
  look : more of it in breaks [ darkpsy, morning ], not shown to announce the
  return. the forest mix is mono, so stereo may add but never be required
- the spiral turns counter clockwise seen from the front, music from the
  middle outwards
- first live view, trial running as mpv script outside the repo, liked by the
  user. to move into the audio and mpv zenki for any measured mix :
  . two tracks of light for the heels, both strike with the kick. one alone,
    after 32 struck beats the second joins half a beat off, drifts and locks
    on. a start out of step is the honest state. soft pulses, dark in silence
  . the spiral opens as far as the two have found each other, stays dim, and
    runs from the rim to the middle, counter clockwise [ option inward ]
  . thin trail between blue and violet that decays, a faint line 24 beats
    ahead, so the eye need not search the next arm
  . dj view by key only, the audience keeps the surprise : one turn ahead in
    the colours of the coming sound, wide with the kick, thin without, a gap
    in silence, an ice blue dot where the kick returns. markers stand out by
    light, never by a foreign colour
  . tried by the user on a large screen with a compositor : 60 frames per
    second, none dropped. left track blacklight, right one blue [ the first is
    the one the inner rings belong to, unfocused both merge into one colour ]
  . the way ahead is deep blue and follows light and dark of the disk, the
    brightest spot is the present. rule for other displays : the store stays
    still and dark, only the present glows
  . the radius shows the time left without a number. the end needs no end card,
    the path runs out and the display goes dark
  . dj view reach 8 to 512 beats, by keys or a midi fader [ 0 to 127, equal
    ways double it ] : one turn in full, beyond it only returns after long
    breaks
  . next : beats left beside the dot, a second path for a second mix, later
    sensors at the heels so the two meet when the dancer has found the beat
- two mpv as decks, trial outside the repo : audio-pitch-correction=no, the
  second steers its speed from the beat times of both records until the beats
  meet [ from 160 ms apart to below 5 ms in about 25 s, then within 6 ms over
  the real sound server by the positions mpv reports ]. speed moves by about
  2 percent without a jump. open : bar and phrase [ it meets on the nearest
  beat ], heard quality, a mpv as external deck beside another player
  . magnetic to each other [ user ] : the quieter deck gives way. silent, the
    second does all the correcting ; while it fades in the first leans towards
    it in proportion, and the common tempo moves from one to the other, so the
    new one ends at its own speed [ 150.9 to 146.0 bpm, within 3 ms ]
  . on one ray : equal angle is equal place in the phrase, so two lights at the
    same angle show that the phrase fits as well, not only the beat. the silent
    deck jumps there once. as good as the phrase count, see the anchor above
  . both run from the rim inwards : the old mix ends in the dark middle while
    the new one enters at the rim
- visual cross fader [ user ] : one fader value drives both volumes and the
  opacity of two stacked windows, as the universal zenka fades on a switch
  [ `X-11.set_opacity`, needs a compositor ; its fade steps are not time based
  yet ]. without a compositor one overlay draws both paths and blends them.
  mpv embedded in a gtk window only if neither fits
- views from one record : 64 beat spiral [ built ], share per divider step,
  layers growing after a break, gliding lines, echo behind \ ahead in two
  colours. a view shows what was measured, never the assumption itself
- which styles to use [ user ] : forest, full-on, morning, goa, psytrance.
  not progressive, essential parts are missing or tamed down. the label is
  only broad, beats and pattern show what it really is
- lesson : a test signal with a known tempo first. a step error made every
  result before that worthless, and only the control showed it
- input : house-mixes offers a feed per genre with audio links for programs
  [ `/feeds/genre/<genre>` ], the plugin does not use it yet. the api lists
  the artist's conditions for a download [ follow, comment ] : respect them
- a river is still a good view, for one frequency band for example. it flows
  away from the viewer, becoming history [ user ]. so two views : the spiral
  for what comes, the river for what was
- related : loved tracks per crowd in `SCENARIO-TRAIN-JOURNEY-ADAPTIVE-
  BUFFERING.md`, similarity of rhythm in `CONCEPT-NETWORK-INTUITION-
  LAYER.md`, course of a night in `CONCEPT-NESTED-TEMPLATE-VISUAL-
  ABSTRACTION-LAYERS.md` [ all in `data/md/concepts/` ], the unbroken
  journey in `data/yaml/reasoning-templates/synesthetic-space.yaml`
- worked out by claude, open : a path, not an average of all tastes. each
  step a compatible neighbour [ phase 2 ], changed at phrase boundaries
  [ phase 3 ]. only the sum of the present users enters, never a person.
  the sensors correct the guess over phrases, not over beats

## character of the two views [ user, 2027-01-01, seen with sound across a room ]

the rule for the audience : the disc may let you sense what is coming, it never
announces it. everything added later has to pass that

  . regular : thin, even path. it shows where we are, the eye goes to the dark
    pattern around it, the whole journey. silences are only a little darker
  . dj : every 16th note ahead with the colour and light of its sound. the head
    eats them, and seems to sway with their light although it moves evenly.
    likely the eye : bright arrives earlier than dark, and lingers. key `g`
    compares : as the music is, stronger, all alike
  . why it needs no legend [ user ] : the first one or two notes of a group are
    eaten and heard, then the same looks on the rest of the ring feel mapped.
    the meaning is made anew each time, colours need not mean the same in every
    mix. needed : alike for one turn, and neighbours easy to tell apart
  . colours stay as they are [ user ] : bass deep blue, mids violet, highs cyan.
    an effect sweeping down is seen going from cyan to violet, above a blue base
    that is felt rather than noticed. a violet bass was considered, not needed
  . blue is in every colour : cyan to violet passes through a clear light blue,
    never through a dull tone. a new colour has to carry blue as well. on a
    kick the blue takes over, between kicks the hues come out : it breathes
  . not the colour alone, their sequence is the felt fingerprint [ user ]. each
    further note adds depth : a few looks are enough, the length tells groups
    apart. so the order and rhythm of the points must stay exact, a smoothed or
    thinned ring would lose the signature
  . watching regular for a while, the mind matches how dense the pattern is to
    the present turn and begins to know what comes
  . then depth : as if looking down on it from a great height. nothing in the
    drawing makes it, it is flat. keep it when something is changed
  . on trial : key `h`, the path glides over the still disc by 0.42 of a ring
    distance, one round per turn. A : ahead, to the side of the head, B : the
    opposite. which one floats and which one sinks is for the eye to say
  . this is the default, it needs no adjustment [ user ]. anything more is an
    overlay, off at the start, and leaves the picture below untouched
  . overlay, idea [ user ] : thin orthogonal spokes to align things. a turn has
    64 beats, so four spokes stand 16 beats or four bars apart
  . checked on 179 returns of the kick after five beats and more [ 2027-01-01 ] :
    from one return to the next a whole number of 16 beats, 22 of 43 in forest
    [ chance 3 ], 25 of 57 in morning [ 3 ], 8 of 37 in goa [ 2 ], 2 of 15 in
    darkpsy [ 1, too few ]. one cross for a whole mix holds in forest and partly
    in morning, not in goa. so it has to be found anew along the way. where it
    shifts : a change of tracks, a cut, or a beat counted wrong, not known yet
  . the cross of the second deck over the one of the first [ user ], aligned
    before its fader opens. turning against each other : the tempos differ.
    standing but offset : whole beats to move. one cross : ready. modes : phrase
    on phrase, return on return, return on the start of a break
  . between the two crosses a force [ user ] : magnetic, repelling or neutral.
    magnetic : near a match the second deck slides in by itself. repelling : it
    keeps away from places that must not meet, two breaks, two basses, and rests
    in the middle between them. neutral : it only shows, the hand decides. the
    force moves the deck that is not heard yet, never the one playing, and a
    hand that holds on is always stronger
  . touch beside the disc [ user ] : vertical is speed, horizontal is offset. the
    side says which deck, left the first and right the second, where their balls
    already are. on a wide screen the disc fills the height, only upright there
    is room above and below. to settle by trying : the strip of each deck, or
    one axis per deck. a swipe counts from where the finger lands, the first
    movement decides the axis, the disc itself stays for tapping a place
  . the two bottom corners, one per deck [ user ] : where the thumbs are when a
    tablet is held, and where the edge of the disc runs diagonally itself
      along the edge : push or brake by hand as on the rim of a record, only
        while the finger moves, then the deck runs on at its own speed
      away from the disc : the beat magnet gets stronger [ user ], towards it
        weaker, it stays where it was left. at the rim the hand holds the record
        itself, further out it lets go and the magnet holds. like a rubber band
    the disc turns counter clockwise, so forward is down and inwards on the left,
    up and outwards on the right, as with a real one. to be tried by hand
  . the hole in the middle shows the magnet [ user ] : background colour when it
    is off. stronger is not brighter, the hue moves into violet at the same or
    slightly less light. on top a faint pulse for how well the decks fit at this
    moment, downwards from there : darker, more saturated. tempos apart : it
    swells and fades slowly, as two strings being tuned, in step : even with the
    kick. only in the dj view. so the dark centre stays part of the depth
    on trial : key `m` strength, `n` an invented second deck. full is 20 0 46
    against 9 5 42. going further at equal light took the blue out, wine red
  . two decks, later : the path of the second lies further round when it runs
    ahead, further back when behind, and sinks onto the first when both are in
    step. small drifts enlarged, the number comes from `player-group`

#,,,,,.,.,..,,,,,,,..,...,,,,,,.,,,.,,,..,.,.,..,,...,...,.,.,,.,,...,,..,,..,
#VHOEXKETDQB7X3445Q26KARBL7QNSCLW2NKTVTW7WSMALDXBM2B2GZWXIQNPOPSOURD63UL6AN6LG
#\\\|J5VBD3GEAK4JTDU5E7Z7RF7XUAF47NF5P6RZXLDJ42JS4INGNKP \ / AMOS7 \ YOURUM ::
#\[7]FTIWDA3ZH2BHNDWKZRNJTHOHRCWIL2TVRLE7LWYB7Y4L4JFJBADY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
