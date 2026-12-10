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

#,,..,,,,,,..,,.,,,.,,.,,,.,,,..,,...,.,.,.,.,..,,...,...,...,.,.,,..,.,,,.,.,
#DWR7IM5PPLKH7DX6PAJIHNANBQD3OTWOTPC3DHU5EF2TNWTTUM6XHWTURMESBVLJXWLGQFUES2YLO
#\\\|JCIKD3I4EZQR7K4KOUYRP7PXTG6BR4O47Q5D3VGBGU3I72GDFW6 \ / AMOS7 \ YOURUM ::
#\[7]JY2OQJVWGPVK6ESSNB7QL3W47UAX6PDUNSDKKLJSC4DIMLDO4GDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
