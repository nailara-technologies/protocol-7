# a field of announcements : nested endpoints, calm propagation, proportional display

status : design [ owner and claude, 2026-12-09 ]. extends
data/tasks/input-and-window-forwarding.md [ as its part d ], and refers to
SETTINGS-STATISTICS-ZENKA.md, SETTINGS-DEDUP-WAVE-MECHANICS.md, the channels
zenka, the discover zenka and the 8x63 topology
[ data/md/design-specs/fractal-data-architecture-holographic-tty.md ].

## the image

Each rain drop on a plane is a node announcing itself, its ripple the
announcement spreading and fading. Isolated drops are clean announcements,
overlapping ones are collisions that stay separable by their centres. The
surface forgets, so old announcements make room. Density is read without
counting.

## nested endpoints

host > vm > display [ hardware X, xvfb, xspice ] > window

A neighbour host, a guest vm and a local xvfb are the same kind of endpoint
with screens and edges. Only the transport differs by depth : vsock \ spice
into a vm, the encrypted link to a neighbour, direct for a local display.
Addresses nest like the octree, everything inside a host shares its prefix.
The endpoint groups follow the 8x63 topology.

## base state, deltas, inheritance

- a change is recorded as a delta at the level it belongs to, not where it
  was made : a placement tuned in a forwarded vm window belongs to the
  application
- a deeper level inherits everything above and stores only its difference
- promotion : a delta is first kept where it was made and rises a level once
  the same change is seen in a second context
- a new vm or host starts with everything already learned
- deltas are state differences, never replays of a log
- settings decides what a change is and its level [ personal stays within the
  user's hosts, impersonal may spread ] ; channels carries it [ delta since,
  blocking wait, memory sync ] ; discover announces that it exists

## announcement and escalation

- announcement = the category only, sent once as a twin pulse ; time is the
  packet's own timestamp, compared only with that source's earlier ones
- the receiver filters by category priority : ignore, fetch later, fetch now
- escalation from specific to general :
  1. the category announcement at the change
  2. a summary at a slower rhythm, one bit per category changed
  3. the full state comparison through channels on a mismatch or on join
- a lost detail folds into the next general level, never resent alone
- cost scales with the number of categories, not with the number of
  changes : no queue grows while a host sleeps

## calm, privacy, latency

- every blob has the same size and is encrypted
- interval curves never depend on content : a jittered rhythm from
  <[base.interval.next]>, the same busy or idle
- slots instead of immediate sends : an urgent category takes the content of
  the next slot of the steady stream
- a constant bandwidth target per host ; a priority scheduler fills the
  slots, cover fills the rest ; latency per category is the result
- load shows only as longer waits for less important categories, never as
  more traffic
- the total of all shares fits the medium ; a joining host shifts the shares
  slowly along a curve, each share derived from the participants it hears
- planned access instead of contention : idle air is headroom against
  collisions [ aloha ~18 %, slotted ~37 %, planned near the full channel ]
- under load the resolution moves : background coarsens [ stronger
  coalescing, longer intervals, coarser deltas ], priority trunks keep full
  resolution, a base layer per category stays guaranteed

## one parent algorithm for resources

A fixed budget, headroom, priority classes, a resolution ladder per class and
curves for the adjustment. It applies to bandwidth, cpu \ gpu, memory, disk
io, heat and tokens alike, each with its own resolution knobs, and lets
resources be traded against each other [ cpu for compression when bandwidth
is short ].

## proportional display

- each class a ring, brightness its share, the total brightness constant per
  host : boosting one ring dims the others by the same amount
- line sharpness for resolution, rhythm for the slots, colour for the resource
- proportions need no axis and look the same on any host size
- the fixed total tiles hosts into an even field ; waves of propagation and
  anomalies are visible across it
- semantic zoom : field, host, resource, category, single changes ; the same
  grammar at every level ; the display fetches only the resolution looked at
- zoomed out a tile becomes a pixel, its colour the mix of its rings ;
  proportions survive aggregation
- flat layers carry their depth in their address [ morton order, 3 bits per
  level, the octal footer code ] ; grids give fixed boundaries, isolation,
  parallel and partial updates

## the center void and its shape

63 occupied positions and the center void make 4^3. The void is the shared
reference and pulse, where shared state is held once, and the weight sits at
the corners at every scale, like the inverse plus with its 8 lit corners.

As a density with an equal-density surface [ metaballs at the corners, a
negative weight at the centre ] it is a cube with concave faces and corner
spikes. Optically : concave faces as mirrors can focus into the centre,
as glass they spread, inner corners retroreflect. Long paths inside tint it
deep blue, violet toward the spikes.

As an angle filter it works like a directional antenna : less interference,
spatial reuse, phased beams in a grid, a direction for relative discovery.
In the inverse the cones divide the field into cells, fine near the nodes and
merging with distance into visible scale layers, with interference bands
where regular patterns overlap.

## next

- a povray field simulation : nodes with the corner-weighted shape, cones,
  cells and scale layers, announcements as rings
- the call-rings renderer driven by a status stream instead of audio
- zoom transitions as offset layered cross-fades [ shepard tone ], every
  frame carrying its history ; recursive history spirals in
  VORTEX-INTAKE-CUBE-SPACE-MASKS.md

#,,..,.,,,,..,,,.,,,,,,..,.,,,,..,.,.,,..,,,,,..,,...,...,,..,.,,,..,,,.,,,,.,
#7BUSJCOUZKHB3D46MRNC6HZA27R753U7RUGED4RRNB3KWQTREFXJ6HYJPZK7SWZPTWIAVEJNPKTDC
#\\\|AKF3GPPW5F5PCWWH6S6FQAG7RLTDMA6GCZKPEKYYXQ6ZBSUI3SI \ / AMOS7 \ YOURUM ::
#\[7]RFZGWOUY5Y6ALX4M7BQF7FTGR4JMFUTTTRZBKUQ4FTBTDOKDIECI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
