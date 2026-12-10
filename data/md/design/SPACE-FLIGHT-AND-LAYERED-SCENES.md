# space flight and layered scenes

design notes from the owner and claude, 2026-12-10. they follow the route
curves on visual.v7.ax\grid-v17-test.html [ webgl, 60 fps with flight ] and
build on NESTING-RULES-AND-PHILOSOPHY.md [ translation vertices ] and
FIELD-OF-ANNOUNCEMENTS-AND-NESTED-ENDPOINTS.md [ deltas, constant bandwidth ].

## routes

- a route has four stages : entry vertex to the grid, the grid route, the
  exit vertex, the perspective \ arrival vertex. centripetal catmull-rom,
  grid steps only advance, a minimum turn radius at entry and arrival.
- the trail is light in the space, not a drawing on top : thin core, faint
  wide glow, width and alpha by depth.
- colour drift along a route can encode relative change as the traveller
  feels it [ curvature, scale change, speed change ] : calm = blue, intense
  = violet. tune by eye, after the look settles.

## the camera dial

one number, the view's offset on the travel state. the journey [ position,
speed, scale along the curve ] runs on its own ; the view inherits it and
modulates it, the journey never changes when the dial turns. release = 0.

- 0 : first person, on the path, banking into turns
- -1 : observer, a chase camera, the trail in context
- -2 : overview, the whole route and its surroundings
- -3 : quadrant \ galaxy, the route as a payload curve on a larger one
- +1 : look ahead along the route, a narrower lens
- +2 : the target in its surroundings at arrival scale
- +3 : into the target, its inner scale

the dial is continuous, whole steps are scale levels. carrier and payload :
the travel position is the carrier, the view offset rides on it without
skewing it. the offset is the translation vertex.

onboard flight needs the path ahead visible, near elements passing close,
a wider focal length at speed and narrowing on approach.

## scale as a route axis

- routes carry waypoints in position and in scale. scale changes pass
  through entry points : common ones [ node group voids, ring gates, screen
  portals ] act as trunks, specific ones open one target only.
- zoom and focal length are curves along the route. radius curves per node
  as prefix : flyby, orbit, slingshot ; the same shape acts differently at
  different scales.
- payload curves live in the parent curve's frame and scale with it without
  skew ; the parent only shows when zoomed out [ level of detail by scale ].
- uneven proportions met at scale transitions are the fingerprint of a
  region, usable to pick its visual style [ fur -> nebula .. ].

## landing in a cube

- each of the 8 cubes misses its innermost corner, facing the central void.
  that gap is the bay door. the approach runs from the void through the
  missing corner along the cube's diagonal ; the subcubes along it are the
  lit approach strip, each one a scale step down, speed easing per step.
- the void is the hub : arrive there, enter any of the 8 cubes.
- inside, the camera switches to free flight until a new route takes off
  back up the strip. the strip doubles as loading time for the interior.

## interiors and layered scenes

- the cube rendered from inside at its address is the reference image ; an
  image model adds the decoration and inhabitants aligned to the subcube
  planes, partly translucent, the data space shining through. cached by
  address, regenerated when the cube's data changes.
- layers stack by shared alignment, no 3d reconstruction : back = data space
  [ canvas \ webgl \ povray ], middle = a live effect layer [ ripples,
  trails, haze ], front = the generated interior.
- povray gives exact optics [ refraction, caustics, fog, light direction ]
  as the reference, the model keeps that light and adds what povray cannot
  [ fur, faces, organic detail ]. inherited properties [ horizon, light,
  perspective ] stop being reasons to discard a generation.
- first test : an elf on a beach over a povray reference with a level
  horizon and a low sun.

## many structures, persistent

- webgl instancing : one geometry, one table of copies per layer, one draw
  call per layer. layers switch by zoom ; far copies collapse to a point
  [ the matrix pixel ]. the limit is overdraw, so additive light and fading
  by distance.
- the instance tables are the scene state : saved and restored in p7 native
  format, synced as deltas through channels, history by keeping the deltas.
- only the current selection loads. selections are named, mergeable, and
  switching cross-fades layer by layer or flies a route between them.

## terminal in space and visual consensus

- a terminal of 80x25 as voxel letters is about 70 000 instances, the size
  the page already runs at 60 fps. far : a glyph atlas, near : voxel
  letters you can fly between.
- vterm visual consensus [ VTERM-BUFFER-SPECIFICATION.md ] : each source is
  an instance layer, additive blending counts agreement, a dissenting source
  shows as a dim ghost. the eye notices, the cryptographic check decides
  and stays fail-closed.
- timing jitter between agreeing sources becomes a shimmer on the glyph
  edges : crisp when calm, shimmer with light jitter, ghosts with real lag.
- each source's hue offset follows its direction from the viewer, its
  strength the distance, so a late source's fringe points where it is.
- the node-scale character matrix is already a consensus display : two
  levels of redundancy. a glyph pixel is a node group of 504 subcubes,
  a few flipped subcubes barely change its sum [ on \ off by majority ] ;
  a character is 35 pixels of a fixed font, a few wrong pixels still
  leave the nearest letter unambiguous.
- seen from behind, the address reads mirrored. a fully symmetric
  address [ symmetric glyphs in a palindrome order, MAM ] is no problem :
  it reads the same either way. the real ambiguity is symmetric glyphs in
  a non-palindrome order : MUY from the front is YUM from behind, both
  valid, nothing in the shapes tells which.
- a ccw hue rotation in the glyph plane resolves it : from behind it
  turns cw, so the direction of the colour flow tells the side. in a
  snapshot the hue gradient's direction hints the same [ hue rising to
  the right = front ].
- or a side colour : the front lit blue, the back as blacklight [ uv
  violet ] -- readable in a single frame, no motion needed.
- the underscore under the first letter is one more marker [ under the
  right end = seen from behind ].
- limit : similar glyphs tip first [ O \ Q, 5 \ S, 2 \ Z in base32 ]. a
  font meant for consensus keeps a minimum pixel distance between every
  pair, like a code with a minimum hamming distance.

## spherical maps

- planets and suns as equirectangular maps on spheres [ the xearth idea ].
  real data [ cloud imagery, the iss stream ] is the reference, the model
  upgrades it ; without data the model generates the map. seams : roll by
  half a width and inpaint, poles as separate caps.
- an accumulating map from the iss stream : register each frame by orbit
  position and feature matching, mask what stays fixed in the frame [ dead
  pixels, dishes, arms, tethers ], count good observations per pixel,
  refine where seen often. interruptions only pause refinement.
- lightning is a transient for the map and its own event layer.

## entropy and nature curves

- a local camera's sensor noise [ raw frames, health tests, conservative
  estimate, conditioned by a bmw \ amos hash ] can join base.prng.
  entropy_pool. public sources [ lightning feeds ] only add diversity.
  a model pass adds work, not entropy, unless keyed by a secret reference,
  which then is key material.
- for visuals the scene's structure is the value : clouds as a slow band,
  branches as a middle band, leaves as a fast band, each a curve and a
  virtual dial in the tuning dials channel. colours can balance against the
  room's light and across the bands [ constant total activity ].

## the plus : one and seven, display and control

- the 3d plus [ a core and six spheres on the axes ] is the form at the
  network layer, for zenki, ships and messages alike : anonymous, it shows
  position, orientation and movement only. identity is one zoom level in.
- it is one entity and a group of seven at once : a zenka and its litter.
  the arm length is the grid unit of its layer, so the plus shows its own
  scale. each sphere can be a plus again on zooming in [ 7 x 7 .. ].
- it is the compressed cubic neighbourhood : a cell and its six face
  neighbours. in a trust \ cooperation context each arm shows one relation
  [ bright = active and trusted, dim = idle, missing = no link \ broken ],
  local rules spread along arms into regions, a failure dims the
  neighbours' arms too. a group's plus on the layer above shows relations
  between groups, separate from those within.
- it is also a control surface : the core selects \ zooms into the
  entity, an arm acts on that one relation [ send along it, steer the ship
  towards that neighbour, open or close the link ]. what it shows is what
  it controls, at the scale it shows.

- stator and rotor [ seen in the RESOURCE mode of zenki-unified-cosmos.html,
  a white core with coloured spheres on the arms and a second, rotating set ] :
  - stators are grid aligned : one stator is a node in its place, superimposed
    stators are coupled nodes balancing each other's plane angles.
  - the rotor is the active side : scanning like a radar sweep [ one sector at
    a time, attention time-shared at constant bandwidth ], direction of
    vision, scale [ its radius = the layer it reaches ], field addressing
    [ its angle selects a sector ], processing cycles [ its speed ].
  - in reverse the rotor shows what the entity itself turns around : its
    parent or attractor, seen from the entity's frame.
  - five rotating spheres : a 5-bit state [ 32 values ] or five colours, as in
    the earlier five-colour work.

- 7 + 5 : the seven of the stator are truly 3d and turn with the object
  [ orientation, structure ], the five of the rotor always face the
  observer, a 2d display anchored in a 3d object [ state stays readable
  from any angle ]. together twelve around the core.
- the rotor can stay invisible and only shift the hue of the arms it
  passes : a slow colour wave around the stator, its speed the rhythm. hue
  also carries direction elsewhere, so the rotor shifts within a narrow band
  around each arm's base colour.
- verbose mode draws the hidden causes in their own colours : the rotor,
  a ship's steering carrot, the planned course, the light taken from a
  lane. normal mode shows the result, verbose the mechanism.
- flow relationships [ the RESOURCE mode, actually ] : lines between cores
  fade from one node's colour to the other's [ direction ], coloured
  packets travel both ways in their resource's colour, dashed lines draw a
  flow from a pool to its core. the rotor spheres are what a node has, the
  packets what it gives and receives, the line the relation.

## inverse grid and lane light [ idea, not built ]

- figure and ground : where node groups are not lit or not initialized
  [ separator bits all 000 ], the frame subcubes glow instead, so an empty
  segment shows its waiting structure, not a black hole.
- the frame is also the transport lanes : an idle lane glows evenly. a
  traveller takes the light of the lane around it, the lane darkens in a
  halo and the light gathers into the traveller. the total stays the same,
  only redistributed [ constant bandwidth as light ].
- because the halo is darker, the traveller can be brighter than the lane's
  ambience while the sum does not change : contrast without extra light.
- reading : an evenly lit lane is free, a bright point with a dark halo is
  in use, several travellers make a string of beads. node light against
  frame light per segment shows occupancy against free capacity, one
  display, no separate mode.

## lanes owned by cubes, direction as a stateless check

- a cube is 4 subcubes, the cube spacing 6 : each cube carries its own
  frame one subcube wide [ 1 + 4 + 1 ]. the 2 wide gap exists only where
  two frames touch, each half belongs to the cube on its side.
- a lane is 1 subcube wide. a corridor between four cubes is 2 x 2 in
  cross-section : four lanes, each touching exactly one cube, so each lane
  has an owner -- the cube it runs along.
- each cube's lanes circulate one way around it [ ccw, as the 1001 tunnel
  model ]. where two neighbours' frames meet, their circulations run
  opposite, like meshing gears : a 2 wide gap carries one lane each way,
  full duplex without assignment. in a 2 x 2 corridor the diagonal pairs
  share a direction.
- a traveller rides in the lanes of the cubes it passes, in their
  direction : the direction of travel picks the lane. arriving = changing
  into the target cube's own lane, then turning off into its missing
  corner. the last stretch already belongs to the destination.
- ownership answers whose lane it is : lane light, access and accounting
  per cube, a lane glows in its owner's state.
- close to pcb routing : layers, fixed pitch, lanes per direction, vias as
  scale changes [ the approach strip through the missing corner ].
- stateless direction check : a hop needs only where it came from
  [ relative ] and where it is going [ absolute, translated to a relative
  direction ]. a next hop that does not lead generally towards the stated
  target can be declined without route tables or per-flow state. large
  diversions are refused locally, small ones stay allowed [ corners, lane
  changes, detours around load ]. the lane direction makes it cheaper still :
  travelling in a lane already states the direction.
- quantized routing, interpolated curves : route and path selection run
  on the grid [ lanes, crossings, doorways as discrete steps ], the curve
  is only interpolated from that skeleton -- from grid alignment to grid
  alignment in a single curve layer, beyond that from curve to curve, but
  a grid-aligned parent curve always exists underneath. the skeleton is
  what the network checks and caches, the curve is only its display.
- bridge to @INDEXCUBE : a skeleton is a sequence of discrete cube
  positions, the shape of the @INDEXCUBE stack [ P7REF entries whose
  ADDR_B32 part is a spatial position, see
  CONTEXT-TREE-INDEXCUBE-INTEGRATION.md ]. a hop = push, a return = pop,
  where it came from = the entry below the top, the direction check =
  stack top against the target's address. the page would draw a stack,
  the stack would replay as a flight. open : today the stack holds zenka
  hops [ MODEL -> CUBE -> CODING ], the grid steps would be a finer level
  of the same addressing.
- the whole stack mapped into shared memory [ the tool-SHM path ] : the
  route is one small array of discrete steps, so network and endpoint
  read and update it in place with low latency, no message per change.
  a display maps the same region and draws what is there.
- in the orbital case positions move continuously : the mapped skeleton
  carries the current steps, the curve is re-interpolated from them, so
  the picture follows the data with only the mapping delay.
- locally the network transport drops out of the latency : httpd \
  httpsd or a web zenka read the values straight from SHM, always
  current, when the ui is synced over them.
- the web-browser zenka can read SHM itself and write the values into
  the page's js variables directly [ the webkit side, no request, no
  socket ]. the page behaves as if javascript had shared memory access,
  without the page needing it -- the zenka is the bridge, the page stays
  a plain consumer and works the same when fed over the network.
- the result behaves like a native gtk3 visualization zenka : the
  transport is chosen per place, always the lowest latency available
  [ SHM locally, the zenka bridge in the browser, the network remotely ],
  the visualization itself does not know or care which one feeds it.
- structural gain before any measurement : on the SHM path no cube
  routes the low latency updates, so their rate is decoupled from local
  traffic load -- a busy router no longer slows the picture, and the
  picture no longer adds load to the router.
- writer and reader are decoupled in rate too : the source updates as
  often as it likes, a write in place costs nearly nothing, the reader
  samples only when it needs a value [ once per frame, or not at all when
  hidden -- see data/tasks/idle-render-throttling.md ]. no queue builds
  up, nothing is processed twice, the latest value simply wins.

## node characters : address, references, statistical root [ idea ]

- built : the address x y z side by side, centred on the node group, one
  glyph pixel = one node group, the breathing underscore under the first
  letter marks the start. side by side, not in turn : a sequence in time
  has a phase ambiguity [ which axis, where it starts ], like 6 and 9 for
  rotation -- order by place needs no extra marker.
- centred, the node's own character sits in the middle and the places
  around it can carry references : one per direction [ the 6 faces, the
  12 edges at 45 degrees, the 8 corners ], each the character of the
  neighbour or reference in that direction. a node then reads as a small
  compass of its relations.
- display modes on the same layout : address [ x y z ], references
  [ centre + directions ], one character [ below ].
- one character mode : the character occurring most often in the
  checksum address set stored or routed at the node -- the root of its
  statistical tree. space can use it as a sort key : the node moves
  towards the grid position matching its root, a 3d sorting that shows
  its own state, similar contents gather in similar places.
- the next characters of the statistical tree could follow on demand
  [ zooming in = descending the tree ], the same rule as reading the
  letter by zoom.

## home position : distance as category

- the user's node is the home position. immediate proximity holds the
  own infrastructure and data, around it a neutral ring \ gap for
  routing, beyond it the mapped network sources and targets. a local
  solar system : the direct travelling neighbourhood, the travel group.
- distance maps to category outward from the current user node : own,
  neutral, network, far network. the vastness of space already supplies
  the ordering, no extra classification layer.
- the gap is working space : hyperspace lanes and onboarding paths
  reachable directly after departure, without crossing anyone's
  infrastructure.
- when a route or zenka departs, its local part stays in place [ the
  home anchor of the route ]. seen from the user all routes leave from
  the centre, it looks centralized ; the further a route reaches, the
  more non-local its routing becomes [ routed by the regions it passes,
  not by home ]. centralized in view, distributed in operation.
- fits the stateless direction check : near home the full context is
  known, further out only direction and target are needed.
- the neutral ring can carry display surfaces : a circular or spherical
  array around home, each surface facing outward to the part of the
  network behind it. what it shows is the relationship in that
  direction [ traffic, trust, latency, routes in flight ], not the far
  network itself. looking around = reading your relations by direction,
  the planetarium view of your own network.
- a surface, a layer or a sub-area of one needs only a centre and an
  angle [ direction + angular size ] to be placed : sub-areas nest inside
  their parent's angle, layers stack along the same direction. any
  source fits in seamlessly by declaring where it looks, no layout grid.
- spheres within spheres for auto-arranging : the inner, smaller
  spheres are invisible mask layers that manage the arrangement [ who
  gets which centre and angle ], the next outer sphere holds the actual
  templates of the visible ui components. a component projects outward
  through its mask, so rearranging = changing a mask, the templates stay.
- mask spheres can carry fields instead of regions : one or several
  dedicated to dynamic hue gradients, so colour is arranged the same way
  as space, by direction, and every component inherits the hue of where
  it sits.
- the hue sphere can rotate slowly : components inherit its rotation as
  an offset, so the whole ui drifts through colour together, one angle
  animates everything, neighbours always stay in harmony.
- every hue layer can drift on its own : a component's hue = the sum of
  the offsets of all layers above it, so colour relationships nest like
  orbits -- siblings keep their relation inside a group while the group
  drifts against others [ the same parent \ payload rule as the curves ].
- answers the too-dark look of the low bit state : the ambient hue can
  be raised to a bright neon spectrum without lying about state. hue
  flowing [ ccw rotation or other waveforms ] reads as ambience, not as
  an element's state -- state stays in brightness and structure.
  even a snapshot shows it : a smooth gradient across many elements
  says "ambient field", a single element off the gradient says "state".
- categories as fixed hue offsets on the rotating field : a category is
  not a colour but a phase. all colours keep moving, the distance
  between categories stays constant, so they stay apart at every moment
  [ like the rings own \ shared \ transit, each its own offset ].
- the size of the offset carries meaning : small offsets between close,
  related ui elements [ siblings read as one family ], large offsets
  between functional or frame categories [ different kinds read as
  different ]. hue distance = semantic distance, nested like the layers.
- each offset is small, but together they form an immediate, intuitive,
  high-bandwidth overview : the eye reads the whole colour structure at
  once [ what is where, which kinds are present, how they group ].
  combined with state in brightness, one glance shows both what kind
  and how it is -- two channels that do not mix.
- a third channel in the motion itself : a sub-range of an element's hue
  animates relative to the global drift. direction and speed of that
  local sequence show a trend [ memory use rising = running with the
  drift, falling = against it, speed = rate of change ]. the field
  stays the reference, only the deviation from it carries the trend --
  or the other way round, depending on perspective [ seen from the
  element, the global drift is the modulation ].
- this channel exists only in motion : a snapshot shows category and
  state, a moment of watching adds the trends.
- groups can optionally drift against each other too : relative drift
  between groups is one more channel, and every nesting level can carry
  its own -- the capacity is deep.
- the limit is the eye, not the structure : only a few motion layers
  can be told apart at once. so the depth unfolds by focus and zoom
  [ the levels around what is looked at move visibly, deeper and
  farther levels hold still or merge ], the same rule as reading the
  letter by zoom.
- motion itself raises that limit : what moves together is seen as
  belonging together [ common fate ], so layers that look the same in a
  snapshot separate as soon as they move differently. the discernible
  depth in motion is far deeper than in a still image.
- rule : boosted colour is always in motion. a bright hue that holds
  still would be a state, a bright hue that flows is the field -- the
  psychedelic layer is unambiguous by being dynamic.
- the field's motion can follow audio : a psytrance stream in the
  background [ beat and spectrum drive rotation speed and waveform ], or
  audible purring [ the purr-field series ] as a slow breathing
  modulation. audio moves only the ambient field, never state -- the
  rule above keeps it readable.
- microphone or camera can drive it too, reduced to a stream of angles.
  nothing leaks because nothing leaves : the hue is applied as the last
  step, where the viewer is. even with a remote server the browser feeds
  its own local audio [ a local psytrance playback ] straight into the
  colours, the presence never leaves the local node.
- with protocol-7 installed locally it gets simpler still : sensors
  attach to own zenki and groups of them, not to the browser. a browser
  is categorically less trusted than own zenki -- giving it a camera for
  colour reactions alone would be the wrong trade.
- the angle stream stays a presence signal [ rhythm, activity ] : it is
  safe because it stays local, so if it is ever shared, share it as
  deliberately as any presence signal.
- availability comes from that control : knowing where the data is,
  that it is there and who holds it is what makes it usable.
- for later, discovery : there an angle does mean something. a
  direction taken also states the directions not taken [ exclusion ],
  so spherical expansion patterns may suit discovery better than single
  rays. data collected that way can be dedicated to network vision --
  deliberately offered, not leaked.
- feedback loop : a node contributes its perspective back, and the value
  of that perspective completes a holistic yet distributed vision the
  network has of itself.
- vision is memory [ from the transit ring explorations ] : the whole
  ring of clients holds overlapping views, and overlap makes the visual
  memory verifiable -- apart from discovery and routing capacity. see
  CHECKSUM-PARENTING-NAMESPACE-TREES.md section 4 [ user trunk, transit
  ring, parabolic-mirror reflection, still a sketch ].
- owner 2026-12-10 : the transit ring is the first ring that is neither
  yours nor shared with you -- where you handshake into a stream to get
  routing services. so outward from home : own [ yours ], travel group
  [ shared ], the neutral gap, then the transit ring [ foreign, entered
  by handshake ], then the network beyond. the handshake is the border
  crossing, the gap before it is still free of anyone's terms.

## dry dock, gallery and profiles

- the dry dock is a workbench page : one element alone out of the scene
  [ the plus, a rotor, a ship, a lane with its light, a voxel letter, a flow
  line, the spectrum ring ], all its parameters on dials, variants side by
  side, a good setting saved under a name.
- saved settings are profiles or ranges : a named setting or an allowed band
  [ ship calm, rotor shift 0.04 - 0.12 ]. the scene refers to them by name, a
  change in the dock reaches every place using it, ranges keep dials and
  nature curves inside what was tuned. stored in p7 config format ; the url
  overrides are the first, simplest form of it.
- the gallery is the way in : one column of small live previews, variants
  under their element, recognise by eye, click to open in the dock.
- cheap previews : one canvas and one webgl context for all tiles, each tile a
  scissor viewport, elements instanced. only visible tiles draw, at a reduced
  rate, full rate on hover. no iframes [ each a whole page and context,
  browsers cap live webgl contexts ]. the older standalone pages get still or
  short loop posters and run live only when opened.
- flow : gallery to find, dock to tune, profile to save, scene to refer.

## no 2d other than in 3d : perspective resolution

- interface elements are surfaces in the same space and pipeline [ panels,
  labels, dials, gallery tiles ] ; 2d is a face turned to the observer, a
  flat screen the case where all faces meet it head on. one camera, one
  light model, one profile system, the dock tunes a button like a ship.
- needs to build once : pixel-exact text when facing the observer, precise
  picking of the surface under the pointer, a hidden plain mirror of
  important controls for screen readers.
- each element declares its view needs [ face the observer, minimum readable
  size, pixel sharp, stay near its node, do not cover higher priority ].
  every frame they are resolved together :
  - profiles and presets give the defaults [ from the dock ]
  - calculations derive values from the scene [ size by distance, angle by
    camera, brightness by surroundings ]
  - dependencies tie elements [ a label follows its node, a panel keeps its
    offset, a child inherits its parent's frame ]
  - layers and priorities settle conflicts [ the lower one moves, shrinks or
    fades ]
  - in parallel, batched or on the gpu, so cost does not grow with complexity
- a layout engine for 3d with a moving observer. concentrated complexity in
  one place, so the rest stays simple. the total of visual attention stays
  constant, priorities decide who gets more of it.

## formations, services and routes as cache

routes were always meant as caching ; this is the 3d view of it, up into
entity behaviour with overlapping, cross-mapped incentives.

- ship sizes as profiles : scout, shuttle, freighter, carrier. a carrier is a
  large plus whose spheres are zenki : it moves in the coarse corridors and
  launches shuttles into the fine ones [ the parent \ child zenka relation in
  flight ], docking through missing corners at its own scale.
- travel groups : regular ones hold fixed positions [ formation flying ],
  dynamic ones follow local rules [ distance, heading, cohesion ] and move as
  one flowing form. from the layer above a group is one plus again.
- elements as programmable matter : the form is held by the members, it
  reconfigures and repairs by rearrangement.
- linked groups see inward [ their links, a maximum stretch ] and ahead [ the
  corridor ] and plan the passage together : a column through a doorway, wide
  in open corridors, no link broken [ connectivity preserving formation
  control ]. a split is very costly, not forbidden : islands keep their role,
  hold a meeting point, rejoin when safe.
- the price of staying linked is agility : straight on as fast as a member,
  in turns only as tight as the outer members and links allow. compact for
  turns, extended for passages, a planned short split where agility matters.
- members slingshot each other and stiffened links pass momentum around :
  fast internal reconfiguration and reorientation by shape change. the group
  path itself still needs thrust or an external slingshot, where the group's
  shape fine-tunes the tidal effect of the pass.
- formations as antennas [ phased arrays : range from the combined aperture,
  bandwidth from parallel streams, beams steered by timing ], as displays
  [ members as pixels drawing larger animated shapes, messages read from
  afar ] and as gates [ a ring formation as a travel portal ].
- services : an organized group offers its formation to others for less than
  self-organizing would cost, in resources and in latency [ setup,
  addressing, handshakes already done : a warm path ]. both sides gain, the
  original purpose keeps priority, shared use yields.
- like mycelium : persistent, traded, rerouting. formations are kept a little
  longer than needed [ a space cache ], absorbing short pauses and following
  lasting needs, not every flicker : latency in reconfiguration is
  efficiency, as with the idle timeout of on-demand zenki.

## space memory : history as template cache

- three tiers : hot [ the formation stands, linked, running ], warm [ released,
  its template kept : positions, links, timing, profile = its instance table ],
  cold [ rebuilt from scratch ]. reinstantiating from a template skips the
  planning, only the members gather. hysteresis steps hot -> warm -> cold.
- the memory is the history : like the 7 layers of pixel values from prior
  cycles [ the dimming history layers ], recent configurations stay close.
  when one drops off the layers it is not lost, only slower to reach.
- deduplication stays the core : templates are addressed by checksum,
  identical formations share one entry, and the dedup tree catalogues what
  proved useful. dropping off the history only moves a template from the fast
  layers to the tree, re-access time grows, the content stays.

## references to recombine

the generic version is a recombination of earlier pages under
data/asc/what-AI-thinks/html-form/visualizations/ :

- zenki-cosmos/zenki-cosmos-fixed-grid.html : free flying suns with own
  velocity, attraction to points, damping near, the 3d plus marker [ six
  axis stars ], position trails. reference for the ship flight model.
- zenki-cosmos/zenki-cosmic-suns.html : trail particles and glow effects.
- spectrum/vortex-toggle-code.html : a starfield with density towards the
  vortex centre, for the far layers where node groups become stars.
- spectrum/psychedelic-spectrum.html : translucent hue rotation over a
  spectrum wheel [ hue as direction, slowly turning ], blacklight \
  fluorescence \ rotation as dials, a fluorescent palette with glowing
  edges as source colours for the consensus layers.

## ship profiles and flight phases

- first profiles on the page : shuttle, scout, freighter, carrier [ p \ P,
  ?profile= ]. the inertia difference reads at once and carries the scale
  impression : a heavy, slow-turning ship looks large without changing size.
- a profile will hold sub-profiles, one per flight phase : transit travel,
  approach, docking, rendezvous, slingshot, hyperspace entry and exit. the
  ship profile sets the character, the phase profile what the character does
  in that moment, the flight blends from one phase to the next.
- profiles mix freely : nested, inherited from, blended. whatever the mix,
  the result is the same three things : the curve through space, the
  acceleration curve along it [ the profile in time ], and the optical
  parameters riding with it [ focal length, zoom, the dial ]. a profile is
  a recipe for those three curves, so any mix stays one flight.
- a travel group as a whole resolves the same way : one curve, one
  acceleration profile, one set of optics for the group, the members'
  places held relative to it [ formation slots, or local rules for dynamic
  groups ]. from the layer above the group is one flight, as it is one plus.

## the backend side of a formation

- on the backend a formation is a signed list : element keys or checksums
  [ AMOS \ BMW ], one per member slot, the list itself signed. the 8 x 63
  on screen is the view of that list.
- referencing elements to a frame is the same : the frame holds a signed
  checksum list of what it frames. a selection frame, a reserved field
  [ the inverted mode ] and a formation differ in what the list says, not in
  the form.
- the cursor picks a node group by its address : with the list behind it,
  the address resolves to a key \ checksum, so what the cursor shows can be
  the element itself, its signature state, or its place in a frame.
- so a selection frame is not only temporary : once its list is signed it
  is kept, a named selection, and selections nest [ a frame of frames, each
  its own signed list ]. a kept selection is the same kind of thing as a
  formation, made by hand instead of by the layout.
- selections overlap : one element can sit in many lists at once, a list
  is a reference, not an owner. the view shows the overlap [ each frame its
  hue or layer, a shared element carries the marks of every frame it is in ].
- @INDEXCUBE decides who is behind : an address is a place, the stack's
  P7REF entries [ TYPE:CHKSUM7:ADDR_B32, signed ] say which element stands
  there now. a push changes the being behind a place without touching view
  or geometry ; the same formation, frame or cursor pick resolves to another
  element. the routing stack and the data behind a view are one chain.
- SHM mapped, the index cube is a tree root : deduplicating [ entries by
  checksum, the same element once however often it is referenced ], low
  latency [ read in place, no message round trip ], and category agnostic
  [ a P7REF names its type, so nodes, zenki, files, profiles, selections
  nest under one root without a schema per kind ]. the view reads that root
  directly : every level, frame and list on screen is a path into it.
- fast enough to sit inside the render itself : the root feeds the visual
  masks and the organisation of the scene [ which mask layer, which hue,
  which frame ], not a lookup after the fact. and type-free enough that the
  same root carries activity : what is shown and what runs [ tasks, zenki,
  transfers ] are entries of one tree, so the view is also where activity
  is placed, moved and distributed.
- convergence : style becomes function once more. the visual state of the
  data space interface is not kept beside the topology, the topology already
  knows it -- on demand, cached, current, at the lowest latency there is.
  it holds while there is one source of truth : the view keeps no state of
  its own that the tree does not have, a cache only ever a copy that the
  root invalidates [ the hard part, and where it would break first ].
- and the way back is free : a change made in the view [ a move, a kept
  selection, a tuned profile ] maps straight back into the data space, as
  everything on screen came from the topology and its state in the first
  place. no translation, only addressing : the address of what was touched
  is the path into the tree. with one source of truth, writing back is the
  same act as the view's next read.
- a write back is chained to the last state address : it names the state
  it was made on, so it cannot be forged without having seen that state or
  predicting it. a salted session with the space itself [ a per session
  nonce mixed into the state addresses, as the auth wire v2 nonce ] makes
  the prediction impossible from outside. a write on a stale state is
  refused and re-read, as a compare-and-swap : two writers never overwrite
  each other silently.
- history continues the address : an address names its start template,
  the chained writes after it are its history, and the last entry is itself
  an address -- of the fully merged view. jump to the last entry and that
  address is the current view, whole. a rebase \ compaction folds a chain
  into one new template address [ the chain kept as provenance, or dropped ],
  so any point in time is one address away, and the present is just the
  newest one. [ see space memory : history as template cache ]
- so the chain is differentials : each entry holds only what changed
  against its predecessor, small and cheap to send, and the last entry is
  the one kept complete, the current view in full. reading the present costs
  one lookup, going back walks the differentials [ or lands on a compacted
  template on the way ]. when a new entry arrives, the old head becomes a
  differential and the new one is complete.
- written backwards : the header is the checksum of the full, unsegmented
  current state, then the current state, then the differentials backwards in
  time [ each leads one step into the past and names the checksum of the
  state it reaches ]. the header and the complete state never change under
  the two operations on the tail :
  - truncation cuts the oldest end : only the recent changes are kept, their
    deep base no longer known, each still verifiable against its checksum.
    a truncated chain is not cut off for good : met again with an older
    copy, it reattaches wherever its remainder still names a state the
    older copy holds [ same checksum = same state ], and rebases cleanly
    onto it. the checksums are the joints, a shared one is enough.
    so truncation is also a transport form : cut the chain at the last
    state the receiver is known to hold, compress the remainder, send only
    that. the receiver rebases it onto its copy at the shared joint -- a
    sync costs the changes since the last common state, nothing more.
    knowing the receiver's state checksum or timestamp, the sender sends
    exactly the difference and nothing about it : no negotiation, no
    announcement of the base. the receiver recognises its own state at the
    joint. with session salted checksums an observer cannot tell which
    state the difference applies to.
    and reading needs no index : read from the head backwards and stop at
    the first checksum already known -- everything newer than it is what is
    new, everything after it is already held. a sync reads only as far as
    the news reaches, a stream can be cut off by the reader at that line.
    the transfer may be scattered : entries travel in any order, over
    different paths, interleaved with other packet groups, as long as the
    target zone appends them in sequence. each entry names the checksums it
    joins, so the order is in the data, not in the transport -- the target
    holds an early arrival until its joint is there.
  - compaction merges neighbouring differentials into one, as squashed
    commits : the intermediate states and their checksums go, the kept
    ones stay [ e.g. release versions only, not every source version ].
    the appliance branch kept only what had run at least once on real
    production hardware -- a state is kept by having been real somewhere.
- the cost moves to the write : a new state is a new header and complete
  state in front, the old state turned into the first backward differential.
  a prepend, not an append -- natural in a tree \ SHM root, in a file it
  means segments with the newest in front.
- N7FS will likely support differential storage and squash compaction
  natively later : the backward history format is meant to map onto it, so
  its data model stays plain [ checksums, full head, differentials ].
- and N7FS itself can take the cube topology : stackable cubes addressed by
  BMW checksums and keys, partly there already in its nested holder \
  sub-disk feature. then the space on screen, the history format and the
  storage share one nesting -- a sub-disk is a sub-cube one layer down.
  the stacking depth is also what pays for N7FS's processing cost : many
  smaller, categorised disks, nested, instead of one large one [ as planned ].
  each stays small enough to scrub, verify and sync quickly ; depth, not
  size, carries the growth.
  and it is a gain, not only a cost offset : the native mapping already is
  most of the distribution logic, only the network routing attaches to it.
  disks mount directly to the network and are reached from anywhere, any
  time, in their later context -- as vm instances or whole host hardware
  later. one resource pool, addressed like everything else in the space.
  mounted to the network, a disk is current and redundant as its definition
  says [ the network keeps the copies ]. and a disk can be a parent index
  tree : it holds the index of a far larger body of data than fits on it or
  on its device, its sub-disks living elsewhere in the pool, fetched on use.
  with P7REF entries a disk can represent an entire running network : its
  zenki and services, their templates and configurations, history, archive
  and current state. and recreate it -- at the same time [ a live replica ]
  or later [ a restore, or a fork from any kept state ].
  dependencies resolve the same way, backwards : from what is to run, walk
  its needs down, virtually at first -- nothing installed until every
  relevant chain is complete -- then apply that as one install profile
  [ the p7-deps profiles ]. as with history : the irrelevant parts are
  there, they are only never read.
  not all or nothing : the resolution knows its branches, so an
  uncompletable branch is split off and rolled back alone while the rest is
  applied, as long as the system stays workable without it. the same as
  zenki today : they keep running through a degrading compile error, the
  broken command compiled into a logging stub, the rest serving.

## the cursor as a channel

- drawn in the scene, sized by the apparent size of the node group under it
  [ a spring eases it ], its hue a second channel : distant \ smaller leans
  magenta, near \ larger blue, a lean ahead while the size still moves, and
  the height against the eye : below adds magenta, above takes it away.
- grid +y points down on screen, kept on purpose : addresses grow downward,
  so above stays open, a sky or horizon over the populated space.
- seen from below, the centre of the address reads like a server room :
  rows of racks to both sides, the lit core in the middle. a home location
  for a session -- its processing core, the place a session starts from
  and returns to [ the home ring's own centre ].
- on approach to a region or ring, the glyph display can show the full
  public key it addresses, and names given to that key : characters make
  locations visitable, a place is recognised and found by what it says.
  the addressing itself is the minimum base topology, and already complete
  enough -- keys and names are layers read off it, nothing added beneath.
- what makes the deep blue matrix real is not its look but how its displays
  are mapped, routed and propagated : each glyph stands for an entry that
  exists, resolves and can be followed. a film can show the rain of
  characters ; here every one of them is an address with something behind it.
- the cubic cues stay and become function too : the hyper grids [ x20,
  x200 .. ] are actual hyperspace lanes, travel on them is faster by their
  scale. entering one is the hyperspace entry phase of a flight profile,
  leaving it the exit -- the grid you see is the network you ride.
  not fake speed : the space is laid out on a latency grid, so a hyper lane
  is a real skip of the nodes in between [ a direct link instead of hop by
  hop ]. faster on screen because it is faster in the network.
- through public space a hyper grid is a grid of more-direct links ; a
  direct tunnel maps onto it as one more lane. everything is in a travel
  state : a place is a key and an address in this space, not a host. ip
  addresses and hostnames matter only at the edges -- own hardware, entry
  points -- where the space touches the physical network.
- validated in transit : every hop checks what passes it, so travel itself
  keeps everything honestly true. your home zenki can be asked for the
  latest confirmed checksums along the route your data takes, and when each
  was confirmed -- how current the assertion is, at any time. truth with an
  age, not a claim [ what is never travelled is only as true as its last
  check ].
  viewing is travel too : once data is seen through the network it moves
  into caches along the way, even data from an external source. every
  cached copy is checked on its way in, so attention itself spreads
  confirmation -- what is looked at stays current, the unlooked-at ages.
  and a guard against external sources : once recorded, an unannounced
  change [ or one unexpected for its type ] shows at once as a difference
  against the cached checksum, visible in the view. the network keeps the
  earlier snapshot, so you can stay on it -- a source cannot silently
  rewrite what was already seen.
  an unchanged answer is worth something too : the request confirms the
  caches are still true, a signed and counted confirmation. so a checksum
  gathers a confirmation count and a last-confirmed time -- how often and
  how recently it was found true, by whom.
  and it is forgiving : a source that relays something by accident and soon
  corrects it leaves a short-lived state with few confirmations, which the
  caches clean up [ compaction drops it, it was never well established ].
  unless it is forensically relevant : then a report references that
  alternating state by its checksum and timestamp, and the reference keeps
  it from being compacted away.
  the report is an entry of its own with its own standalone reputation
  [ confirmations, who signed, who referenced it ] : a well backed report
  propagates quickly, a weak or disputed one is set into a narrowing
  context, seen only where it is relevant, until it is confirmed or fades.
  reports are work : the zenki that built a good one are supported by the
  network with overflow credits, and that team gets to write more of that
  kind -- by being good at it, or by being determined. the reward follows
  the report's own confirmed reputation, not its claim.
  the boost reaches every layer involved : templates, profiles, zenki,
  computation platforms -- whatever took part gains from usage that
  becomes essential [ others come to depend on it ] or earns loves_it
  votes [ others come to like it ]. two signals, one structural, one felt.
  so working for loves_it can be a living : external resource flows
  attach auxiliarily [ electricity, cat food ], and as users move deeper
  into the network they need less external accounting -- what would have
  been routed through it is settled inside.
  the internal economy has its own design and code : keep it close.
  read-me/documentation/dev/NRT.NRD.asc, data/lib-path/pm/AMOS7/NRT/
  [ journal, transaction, drops, frame, user\account ], bin/nrt,
  bin/test-scripts/test-nrt-journal.pl. credits, confirmations and
  loves_it above are meant to settle there, not in a second ledger.

## the blinking origin : cursor, page, map

- below the map of maps there may be one more parent : a blinking pixel in
  space, a signalling operation with its heartbeat. zoomed fully out the
  view already ends there -- a sub-pixel summary, a single lit point, and
  zooming in it opens into the node group, the formation, the field.
- the order of becoming : a cursor first, then a character matrix \ page,
  then a map, and at last what was mapped.
- initialising, the cursor starts with its own node or view address, and
  the address stays part of the topology, at least at first : it draws
  reference mapping and routing to it, announcing the identity to space so
  space can find it back -- for a full duplex, contextualised session.
- the first typing needs a parent viewport and a horizontal and vertical
  offset, to start top left on a screen or in a terminal area. once it has
  written its defining entropy it detaches from the edge, maps itself, and
  follows a flight curve into and between its own characters : they are now
  the topology of that address's index area \ staging level. zooming into
  the characters shows a server room, at the scale of buildings.
- zooming further in, you inhabit a sub-pixel : it becomes a whole room
  around you, decorated in chains and layers by povray renders and
  text-to-image work [ the night renders ] -- every pixel a place that can
  be furnished, the furnishing itself entries in the index.
- first renders of such a room [ owner, text-to-image ] : a kitten on the
  blue grid floor, the node group faint in the background, and around each
  step concentric rings in the floor -- presence drawn as rings, the orbit
  rings at their smallest scale. whoever stands somewhere is the centre of
  their own rings.
- an inhabited node group as the centre of its own small system : a blue
  sun and a blacklight sun orbit it, their light falling through the
  translucent walls into the sub-pixel room -- the room's light conditions
  change with their positions [ a day of two suns, blue and ultraviolet,
  fluorescence where the blacklight reaches ]. the suns can be signals too :
  their phase and brightness a heartbeat of the group they circle.
- the suns take complementing roles in the network, colour matching role :
  - blue : presence and data, also in the addressing context ; slight neon
    hue rotations sort them further [ more psychedelic ones, specific colour
    cycle sequences ].
  - blacklight : resources -- local hubs, or a DMZ ; what orbits there is
    drawn to that category.
- as suns they are transceivers at a useful scale : visible enough across
  the local quadrant for something to be multiplexed onto them, for
  interested sampling, or for guaranteed discovery by the network that
  categorises, maps and connects.
- what a sun can stand for : a shared service whose zenki synchronise and
  coordinate, each participant taking its proportional part of the service
  tasks -- and what you are interested in is automatically close by. or a
  cache, or a reference hub. orbiting a sun is taking part in what it is.
- suns offer a vast range of visual styles and configuration ranges [ size,
  corona, flares, pulse, surface turbulence, ring systems, binary pairs ],
  each mappable onto a category, with any hue modulation on top -- sun
  profiles, tuned in the dry dock like ships.
- a sun's visibility and depth stay contextual : shown by the selected or
  contextual layers, and in proportion to that context. light is
  ultimately accounted for [ shining costs bandwidth ], while trunking or
  relaying lets a sun's light reach further without each viewer paying the
  full way.
- in the end everything you see in network space is there because it is
  explorable with your interest at this moment and a good match for what the
  network knows -- or because it is generic enough for the template user
  [ the default interest profile ]. the view is a match, not a catalogue :
  two visitors to one place see the same structure, lit differently.
  the template user profile has two parts :
  - the generic map : what is there, in proportion to the whole network.
  - the shared relevance : what matters to every user just the same --
    being a user of the network, being on the planet it runs on, or aboard
    a spaceship for that matter [ the context every user shares ].
  and the generic map is not cold statistics : from it each user's
  proportionally equal share of the network overflow is calculated. a
  growing network shows improving statistics and a steadily rising token
  return -- overall efficiency made visible. it is the equated, shareable
  experience base : the available mapped onto the desirable distribution,
  in a context of fairness and logic.
  the most personal number there is -- because it is stripped of identity :
  it is the same for anyone in your place, so it can never be a favour.

## frames as the inverted mode

- a level's own frame stays unseen while its field carries payload : the
  children are the form. a frame appears only in an inverted field mode,
  reserved but uninitialized, or an all-zero payload for the whole field or
  block.
- the same as the AMOS7 octal header [ src/amos7.encode_octal_header \
  amos7.decode_octal_bit_header ] : the separator bits between the 3 bit
  digits are 0 [ ',' ] and carry no sign, and for an all-zero header the
  encoding inverts, the separators turn '.' and the frame becomes what is
  seen.
- selection is the other moment a frame appears : the page already draws one
  for a node group outside the core grid, its edges as a line of small
  sub-cubes [ the edge indicator ]. a selected formation gets the same kind
  of frame one level up.
- the edge indicator : element type and style are right, perhaps already the
  perfect selection frame in a dynamic 3d selection context. open is its
  place and scale : it began as a rendering workaround [ node groups outside
  the core grid were hidden ]. with webgl and recursive relative offsets
  [ not one central perspective : each level placed relative to its parent,
  the formation's central void = a ghost 9th node group slot, the next
  level in, data/md/archive/completed-coding-tasks/recursive-scale-navigation.md ]
  they need no hiding : more node groups, or a propagated field, can be
  drawn, and the indicator then marks the selection where it is, at its own
  level.
- so the node group frame is drawn [ it holds the door ], the formation
  [ 8 x 63 ] has no frame of its own : one appears when it is selected or in
  the inverted mode.

#,,.,,,,.,,,.,.,,,,..,...,,,.,,,,,..,,,,.,..,,..,,...,..,,.,.,..,,,.,,,.,,,..,
#LDBHBMYYH3ZMJCXDLWKVQ2TX34A3LNYSFQMPHWRJTZM7HVMSHMNI65LRNMGIXK35VIZ36LVL5R45I
#\\\|HYI2CAP56KADR2OE3YPW2J2EXOBMGHLUGU7QELTQQQJ6P2IRNRT \ / AMOS7 \ YOURUM ::
#\[7]KFTWXZFD35JJKYJ6A7TWJ4IRIJKJKGOBKEWG3JW3L47JLGDMTGAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
