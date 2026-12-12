# pixel channel surface streaming

design overview from the owner and claude, 2026-12-13. a variable loss
transfer for pictures : the receiver holds a persistent surface, every
region updates on its own, bandwidth decides how fresh, never how whole.
builds on FIELD-OF-ANNOUNCEMENTS-AND-NESTED-ENDPOINTS.md [ deltas, constant
bandwidth ] and SPACE-FLIGHT-AND-LAYERED-SCENES.md [ layered scenes ].

## the surface

- the receiver keeps every pixel's last value, like a liquid crystal cell
  holds its state : a staging ground \ sampling surface in network space.
- no frames, no keyframes : a lost update leaves the old value, the picture
  never breaks, it only ages in its less important parts.
- the sender keeps a model of what the receiver shows and sends the
  difference that matters most next [ the surface is shared state, both
  sides know it ].

## channels

- the unit is a tile [ 4x4 or 8x8 pixels ], not a pixel : a position per
  pixel costs more than its value. every tile is its own channel, tiles
  never wait for each other.
- inside a tile : bit-planes, most significant first -- a tile sharpens in
  steps [ progressive refinement per tile ]. coarse structure before fine
  detail [ low spatial frequency first ].
- colour channels are separate streams with their own weight. the weight
  order is a setting : perceptual [ brightness, then red \ green, then blue
  -- the eye resolves blue worst ], or by meaning [ a dark violet surface
  where hue carries the information ].

## priority

one score per tile and channel decides the next update :

- change : how far the receiver's value is from the source
- perceptual weight : the channel order above, the region's importance
  [ focus, pointer, the active window ]
- age : a tile not refreshed for long rises slowly, nothing stays stale
  for ever

the sender sends the highest scores that fit the bandwidth of the moment.
less bandwidth = slower refresh of low scores, the whole stays visible.

## inertia and the damping fog

- static backgrounds : after its last change a tile's refresh interval
  grows along a curve [ base.interval rhythm : start short, x1.2, jittered
  cap ]. a change drops it back to short at once. the age term rises along
  the tile's own curve.
- noise : the sender keeps a smoothed value per tile and measures change
  against it, not the last raw frame. noise flickers around the average,
  never accumulates, never crosses the threshold -- temporal noise
  reduction at the source, no bandwidth spent. a lasting change crosses it
  within a few steps.
- hysteresis : the threshold to start sending sits above the one to keep
  sending, a tile at the edge does not flicker.
- receiver : values ease toward their target along a short curve, coarse
  bit-planes show no steps.
- guard : inertia must not swallow fine detail [ small text, slow fades ] :
  thresholds by perceptual weight, and a slow sweep at full precision so
  the surface always converges.

## the counter force : move ahead

the damping fog slows everything uniformly ; the buffers give the time
dimension, so what is coming can push through it.

- look-ahead window : the sender holds the newest pictures a short span
  ahead of what it has sent. it sees the future of every tile in that span.
- superseded states fall out : an intermediate value replaced inside the
  window is never sent -- only the state that will hold is.
- persisting changes go first : a change that the newer pictures confirm
  is lasting rises in priority before it would have crossed the damped
  threshold [ predictive read-ahead ].
- motion carries forward : a tile changing in recent steps keeps priority,
  its neighbours along the motion get some -- the region is ready when the
  change arrives.
- out-of-band lane : confirmed, important updates [ focus, pointer, a
  scene cut ] travel as priority packets that bypass the damping -- they
  fall faster through the fog, older queued updates for the same tiles are
  reprioritized or dropped.
- the window length is the latency budget : longer = better choices, later
  arrival. interactive surfaces keep it short, background desktops long.

## uses

- low bitrate background transfer of virtual desktops : every desktop stays
  present as a live, slowly refreshing surface.
- a pixel based 3D overview : desktops \ zenka views as surfaces placed in
  space [ the layered scenes, the camera dial ], near and focused surfaces
  get the bandwidth, far ones age gracefully.
- any picture over a weak or shared link [ remote hosts, ssh-w routes ].

## wire and formats

- native : updates are p7 frames [ tile address, channel, plane, bits ],
  integrity by BMW \ AMOS checksums -- no sha, no json. classic picture
  formats only as converters at the edges.
- the surface itself is the reference : a receiver joining late fills from
  a low-priority full sweep while live updates already arrive.

## experiments [ low priority ]

1. a still picture to a surface over a throttled link : tiles, bit-planes,
   priority by change only -- watch how it fills.
2. a moving picture : change + age priority, measure freshness per region
   at fixed bandwidths.
3. channel weights : perceptual vs. by meaning, judged by eye on the dark
   violet palette.
4. several desktops as surfaces in the webgl grid scene, bandwidth shared
   by distance and focus.
5. loss : drop updates at random, confirm the surface only ages.

## open

- tile size per content [ text wants smaller tiles than video ].
- how the sender's receiver model stays right after loss [ periodic
  checksums per tile region, a re-send on mismatch ].
- colour space for the channels [ native, decided by eye in experiment 3 ].

#,,,.,.,,,..,,,,.,...,,.,,..,,.,,,,.,,,,,,,,.,..,,...,...,..,,.,,,,,,,...,,,,,
#BFPH44Z3PDHWSOZKUUPCIKA45HCBOLCAGITRNUH6UMC4ST5LRKO4G65SRWKP4JCVRP34X3T74CD6C
#\\\|LT2EV5LYVMMMKMGIXMMSNT6HKAJNBXB4WKLIGMOY4EVFBOENN4W \ / AMOS7 \ YOURUM ::
#\[7]6STZDVAVNKOW2PKGTYLA3WM67B52PP7TS3SZEN4ITAJLXTB4U2AA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
