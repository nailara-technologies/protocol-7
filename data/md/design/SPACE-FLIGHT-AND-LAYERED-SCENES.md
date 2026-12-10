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

#,,.,,...,,..,.,.,,,.,..,,,.,,.,,,.,,,..,,..,,..,,...,.,,,,..,..,,..,,.,.,,,.,
#G2VQKFMZEDLTHFPCV4QLTT5OHY7ZTWKQM5DHPBOLS43MRKLUWHDYLZ42TMIQVC6UN6GQV4LMWRKUO
#\\\|STNNJNA52N2Q5DFCE3HZ5B7W25CL2M3YMDUTKTDJLJOQLDPI7QR \ / AMOS7 \ YOURUM ::
#\[7]BLRQHO3KL6RDXMGVWRX4D7DAYA5C5MW4BPWYQOWUVRYTNHR4V6BI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
