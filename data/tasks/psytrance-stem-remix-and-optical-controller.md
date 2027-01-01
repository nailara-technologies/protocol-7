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

#,,,.,...,.,.,.,.,.,.,.,,,.,.,,.,,.,,,,,.,..,,..,,...,...,.,.,,,.,,,,,.,.,...,
#JLXGENARTPYGDGBQZPHZFY4OIP27QNAN4GYOHLIPGGT6YJXJTJ64GZLVGZKCU66NZBKJPFPOR3TYC
#\\\|AD33KA6N7SO56QPCWPGBKFA7MLUIR4SV4TBLJLSKOF44H2OPKUS \ / AMOS7 \ YOURUM ::
#\[7]GBWABPMEQSXUKF67P5IAFCLZQQADDRZWXR5IKJBYPQS4CC5ZTGCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
