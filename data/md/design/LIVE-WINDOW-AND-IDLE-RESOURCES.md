# live window and idle resources

status : ideas of 2026-12-09, design only. the ledger itself is
`RESOURCE-ACCOUNTING-UNIFIED.md`, nothing here changes it.

## 1. live window

a tile that shows a camera picture or a stream, generalized from the
`storchencam` zenka : any source, time and temperature over it. the same box
has a second face for network management [ what is connected, reachable,
changed ], for the own network only. model : the base is free, customization
and maintenance are paid, everything generic returns to the base.

## 2. kitten window

the public stream through `mpv`, silent by default, its owner named and linked.
no captures in the repo, ask the owner before a paid use. on a lost stream :
wait, retry with growing pauses [ `base.interval` ].

a look at a few small frames decides before the window opens :

| state | seen | window |
|---|---|---|
| empty | no cat | closed, looks less often |
| hidden | no cat, but the blanket breathes | opens softly, no label |
| sleeping | cat, little motion | small and dim |
| playing | cat and motion | opens gently |

- two or three equal looks before a change, overlays masked out
- breathing : tiles of the picture, half a minute at a few frames per second,
  a steady rhythm of 0.25 to 1 per second in neighbouring tiles. what all
  tiles share is subtracted : the key frames of the stream pulse as well
- dreaming : short uneven bursts over the breathing, triggers nothing. waking :
  motion that grows and starts to travel
- first step : motion alone, then the detector in `opencv`

## 3. text in space

built as a test page [ `visual.v7.ax/grid-v17-test.html` ]. next : the `ticker`
zenka passes its text on, opt-in, the 2d ticker stays. a formation is
4 + 2 + 4 = 10 subcubes wide, a letter 1 + 7 + 1 + 1 = 10 high with its
underscore. a position letter can be checked by every neighbour, a state
letter is a claim and needs a signature. a network heartbeat needs no
messages : network time modulo 2043 ms [ 1274 on, 769 off ].

## 4. idle resources

- two doors : pay now, or connect hardware and build up over time. the same
  functions for both, a starter allowance from the public pools
- pay never follows a number reported about oneself. the vm price is the
  ceiling [ public ], electricity the floor [ stays on the own machine ], the
  rate is the same for everyone per unit of proven work
- both are starting values. after that use against capacity moves the rate, in
  small steps per frame. a forecast may plan and advise, never set the rate
- paid traffic that expires, empty disk space and a machine that runs anyway
  cost almost nothing : people stay connected at any rate. the own use comes
  first
- caching what is loved frees capacity. that is room, it issues no drops :
  `store` receipts pay for keeping it
- relaying is not payable yet [ `transport` proof is open ]. an idea : the one
  who saves pays, from a prepaid slot, so false claims create no drops. fake
  receivers stay open
- a sold token is a promise : what was sold and not yet delivered stays covered

three gears on a desk : **quiet** [ mouse or keys : 10 percent or paused ],
**idle** [ most of it ], **wanted** [ the owner waits for a result ]. down at
once, up slowly. gpu work in short pieces, large memory is put away, not slowed.

## small and large view, and the tile zenka

A live window has two views : a miniature [ dim, slow ] and a large one
[ fluid, opens on click ]. Size, place and brightness are remembered for each
view and stream, as shares of the screen. Start values : 1/13 and 5/13 of the
screen width, 35 % and 55 % brightness. One player is resized, never two :
a second stream on click would start with a black pause.

`tile` was made for appliances : fixed groups, switched as a whole. It stays
that way by default, and grows in steps that are useful one by one :

1. move instead of restart : when only the place of a tile changed, its window
   is moved. Today any changed entry is put on the start list [ read in
   `tile.process-tile-group`, not yet tested live ]
2. remembered places : moves and resizes by hand are kept per tile, the group
   file holds the defaults, one command resets to them
3. one tile at a time : add, remove, move one tile without switching the group
4. smooth transitions : one time based curve for move, size and opacity, the
   same spring as the grid
5. shared tiles : several children in one tile, as `universal` does it, with
   its waits replaced by events. A still picture is one of the children, so an
   idle tile costs almost nothing

Windows the tile zenka did not place are left alone.

## kitten icons, self-improving

Each kitten on the stream gets an icon, made from its best crops and improved
over time in two modes :

- filter : the crop with a blue tint and its color ranges remapped to the
  owner's palette. Costs almost nothing, runs all the time, keeps a fresh
  candidate for each kitten
- render : the crop rendered again through invoke in a set icon style. Uses
  the gpu lease, only for crops that filter mode found good, or when idle

A vision model rates every candidate in pairs, two questions :

1. is it still this kitten : fur, marks, collar color, against the SOURCE crop
2. is it better than the current best : sharp, clear at icon size, calm

A candidate wins only with a yes to the first. Comparing with the source keeps
the icons from drifting toward what the model likes. Pairs, not scores :
"which one is better" is judged more reliably than "rate from 1 to 10".

Built like the purr icons [ src/audio.* ] : versioned steps that can be
combined [ kitten.filter.blue_tint.v1, kitten.render.invoke.v1 .. ], a live
surface for experiments, and one command pinned to the current best recipe
[ as audio.cmd.spatial-purr-icon ]. The povray chain [ src/povray.* ] gives the
palette [ AMOS7::Desktop::Theme ], the icon sizes and the render queue. A third
mode could be a povray figure from the silhouette, in the material of the audio
icons, and the judge can also ask : does it fit the set.

Sound : purring is rarely audible on the stream, meowing is. A kitten's meow,
through spatial-purr, can be the standing wave behind its face, once it can be
told whose meow it is.

Each icon keeps its record : frame, filter or render settings, rounds won.
Looking is done with `cats-detect record=0`, crops are kept only for the few
frames worth an icon.


## calling, a meow library and two generic patterns

A meow library : `/data/audio/meows/`, outside the repo, one short call per
file, faded and evened in loudness. A file added is a call more, no code change.
First five : a siamese mother calling her adopted black kitten [ youtube
02kXaGwR9xM ]. Calls 1 to 3 are the same message repeated, so alike that they
nearly cancel each other inverted [ 16 to 27 % left ] : steadiness is the meaning,
*i mean this, it has not changed*. Calls 4 and 5 sit among bird song, found by
pitch band [ meow 400 - 1800 Hz, birds above 2.5 kHz ].

Boundary : the last loud moment followed by five seconds of quiet [ 20.4 s in
that clip ] is where the message arrived, not only where it got quiet.

Two generic patterns for a calling zenka :

- the patient caller : the same call, steady, more insistent while nothing
  changes, quiet as soon as there is an answer.
- the kitten : volume follows the remaining distance of whoever is coming, so
  they hear how far they still are, and on arrival one stretched call, the
  complaint, then quiet. The complaint confirms the episode ended.

Both share one rule, alarms too : moving towards it only turns it down, never
off. Silence comes only with arrival. If whoever is coming stops or turns away,
it rises again : a reaction is not taken for the answer.

An episode ends when all are counted back together.

## voices in the channel : rings, vortices, complaints

Calls as pictures: `audio.calls` finds tonal calls by spectral flatness, with
meows near 0.03 and rustling at 0.3 - 0.5. `audio.call-rings` draws one ring
per call at its real onset, violet fading to blue, counter-clockwise, 40 ms
ahead of the sound.

Bird chirps are fast frequency sweeps: they get a vortex instead of a ring.
The sharp first tone is its tip, the spiral turns with the sweep, and depth is
time. Detection looks for high pitch with a fast change of frequency.

The bird as pathfinder is the owner's dream image: in a travelling group the
smallest leads, its sharp call pierces the path ahead and opens it like a
tunnel, and the others follow. Like bats and dolphins probing with chirps, the
chirp probes and clears at once. Whoever follows trusts the path is clear and
need not check again, so they glide without resistance. In the network this is
a small fast probe ahead, with the heavy transfer following without re-asking,
like :wait-up: and the gated pull before a restart.

A channel can be like the sea's SOFAR layer, where whales call. The medium
passes some bands and damps others, signals mix at the same rate instead of
taking turns, and each listener finds its pattern by band and shape. Distance
fades old signals, which makes room without deleting: strength tells near and
new from far and old.

A small time offset per hop, or a slow rotation of a ring, shifts older signals
so new close ones do not mask them, like a tape echo. Position on the ring
tells age without a clock.

Network kittens complain: a zenka that finds something it does not like raises
one complaint, a stretched meow with the finding attached, one short line on
the desktop and the full report on request. Never a loop. Many complaints
about one cause are bundled into one finding: a box of kittens all complaining
at once, where the cause is the wall.

Parts that exist : the events notify map with sound profiles, and signals
raised like claude.context.level, and the `complain` profile of
bin/warning-sound, a random meow from the library. Still to add : a signal
wired to it, and bundling.

## a complexity ladder for listening

Sources to train separation on, from simple to hard :

1. one call, a patient caller [ the siamese clip ]
2. a litter, voices spread in pitch and timing [ the kitten chorus ]
3. a dolphin pod, signature whistles : easy to isolate and track, a network
   by relative discovery
4. rain, single drops on a steady floor [ a drop library, resynthesis on a
   division by 13 pattern ]
5. ocean waves, wind
6. a forest : every voice keeps its own band, the other bands are its floor
   [ acoustic niches ] -- kept as the final high resolution test

More voices raise the bandwidth when each finds its niche in pitch, time,
place or signature, they do not drown each other. Audio stays clear of
perceptual loops, only an alarm may repeat.

#,,..,,,.,,,.,...,,..,..,,,,,,.,,,.,.,.,.,...,..,,...,...,..,,,,.,..,,,,,,,.,,
#FAEBJCMWVB6CYQ7GODF5BY4HTJECJOKRLTZSBA54K6JG3DXE5PUJ5GGZXWX7RWTX6SSYGNOLVTIBU
#\\\|G5KLJ6ABXIOLSG25GO5XYYW56XXAZ7632WLZUDO6DI2M4P4UH6I \ / AMOS7 \ YOURUM ::
#\[7]2CKRXFWEPYFSX7ZZMQAZ5V76T3LFIVLLQM4GK7ZYOS777G2S3CDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
