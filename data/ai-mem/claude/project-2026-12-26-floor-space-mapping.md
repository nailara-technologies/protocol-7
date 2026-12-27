---
name: floor-space-mapping
description: Taeki's idea, 2026-12-26 : map stream grabs onto a floor plane in the cube space, translucent kitten overlays, perspective waypoint map
metadata:
  type: project
---

Taeki's idea, 2026-12-26 [ rescue-kittens follow-up, brief 90 candidate, after 89 grab watch ] :

- calibrate each static camera position once [ floor plane -> pitch, roll, fov, height ; segments from brief 86 scene cuts ]
- render our blue cube-space floor with that virtual camera
- without any image model : kittens overlaid translucent, exactly on the floor, like a thumbnail \ display
  into a colour dimension that still sits on the floor
- zoomed out : all grabs spread over one shared floor, each camera viewpoint a waypoint ; fly to one and its
  overlay lines up exactly [ interactive map of matching perspectives ]
- also : blue floor as a second reference image for style transfer [ kittens as silhouettes or not, try both ]

**Why:** builds a parent space mapping -- grabs become places in our space, not loose pictures.
**How to apply:** stage a calibrate + projection [ no model ], stage b waypoint map, style transfer last.
needs one shared room frame across camera positions. see [[kitten-auto-grab-pipeline]], [[cube-x11-display-registry]].

additions by Taeki 2026-12-26 :
- the overlay matches only when viewed orthogonally from the calculated angles : the waypoints solve that, flights between
  them on a dynamic acceleration \ deceleration curve
- clusters grouped by similarity [ not only by place ]
- general : anything with a ground reference [ dancing elves, elves on a beach .. ], not kittens only
- deeper levels : generations merge the worlds into one composite, like the existing style transfer examples with the grid
  references included -- they show sub-pixels in the node groups can be inhabited as rooms, any environment blended in
- placement rule [ the only hard criterion ] : an image's position on the grid plane is free, as long as seen from each
  image's precise waypoint no other image rect overlaps it visually [ absent any further fade-out logic for proximity ].
  similarity clustering is a soft preference inside that constraint, real room positions are not required
- if packing gets complex [ new placements entering already cleared views ] : add structuring geometry, the space grows
  without limit outward. idea : rings, each camera faces inward, new images go on the next outer ring -- behind every
  existing camera, so cleared views stay clear by construction ; the ring length grows with the radius
- layout structures beyond rings : the nailara logo geometry or its rendered recreations mapped onto the plane work too
  [ vortex \ tunnel intent, see [[logo-geometry-vortex-intent]] ] -- its arms and nested levels as placement slots
- the placement geometry is a recognizable fingerprint of a data set : different sets look different at a glance
  [ a distributed fingerprint ], and it doubles as the set's miniature -- zoom or fly into it when opened
- mappable onto tree nodes in space : each node is itself a localized space [ a perspective ], its data set's map lives
  inside it, child nodes nest as miniatures -- the whole data tree becomes navigable space, waypoint to waypoint
- Taeki : a practical start for mapping actual data into the cubic space itself, beyond positions for checksums
- the data set's checksum position seeds the start \ anchor position of its mapping when no existing tree places it,
  so every mapping stays findable again [ deterministic, content addressed ]

#,,,,,...,,,.,..,,,.,,,,.,,,.,.,.,,.,,,,,,...,..,,...,...,..,,,,,,..,,,,.,..,,
#PHTSQDWBRAVHZM2Y4V3PTWDQ2AKGGXVAQINHD6IXOO47EALUKMBEIUS46TI2SGJQV5JJOB6464GDM
#\\\|4RMO622BOWULZZJVSFFYNSH6VBDIED6UMRBPX3ZNC6CGUSUEU63 \ / AMOS7 \ YOURUM ::
#\[7]K73LBEKK6CTPMOC54SRR6UFI77LK2HOCN43IRAPN3QPLMJP62SAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
