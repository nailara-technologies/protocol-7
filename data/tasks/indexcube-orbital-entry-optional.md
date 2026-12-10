# task : orbital entry in @INDEXCUBE, strategically optional

state 2026-12-10 : `nodes.show-indexcube` shows only the identity anchor after a
nodes restart. `nodes.orbital.init_code` pushes `NODE:<chksum7>:<addr_b32>` via
`base.indexcube.push`, which refuses silently when the C25519 private key is not
loaded yet -- likely the case at init time [ init_code runs before drop_privs ].

owner : orbital tracking should be strategically optional, so it never wakes zenki
that are not needed while resources are low -- or orbits become essential soon,
which would settle it the other way.

shape when picked up :
- the push after the key is loaded [ post-drop callback, re-armed only on reinit ],
  and logged when it is refused, not silent
- a config switch for orbital tracking [ off = no timer, no push, nothing woken ]
- reading the stack [ /indexcube, the page ] must never start an on-demand zenka

owner idea, same day -- what makes orbits essential :
- the own host system seen in orbits too, at the core : the local cube's zenka
  group and the parallel groups on the same machine [ other cube instances,
  other users' protocol-7 ] bridged as a spherical \ radial mirror of local
  proximity. the rings, inside out :
  1. the local cube's zenka group [ the core ]
  2. parallel groups on the same host
  3. the lan
  4. own systems that are provided elsewhere [ rented \ remote, still yours ]
  5. tasks roaming on them
  6. zenki roaming the network on your behalf
  7. requests and discovery
  8. the wider network
  rings 1-4 are places, 5-7 are activity : the inner sphere is what you own,
  the outer what is moving for you, the edge what you meet.
- then orbital tracking is the local map itself : essential and useful at once,
  no longer an optional extra that wakes zenki for nothing.
- arcs on a ring group and separate : an arc is a sector of one ring [ a
  project, a team, a provider, a trust level ], neighbours on the arc belong
  together, a gap between arcs is a boundary. so a ring says how near, its arc
  says what kind -- two coordinates, radius and angle.
- ties into the BMW384 iris [ data/md/development/VORTEX-LAYER-IRIS-CONNECTION.md,
  data/ai-mem/claude/topic-iris-spoke-labels.md ] : 63 rings = the 63 sub-cubes
  of a node group, iris = the vortex from above, the layer stack its slice. the
  orbit map is that iris with live content : rings with arcs as a whole
  computation platform, and its topology a precise spiral made of arcs [ the
  vortex arms frozen at one moment, ccw ], so ring, arc and spiral position
  together address a place.
- and a ring with arcs is one slice of stacked sphere layers : backgrounding an
  arc ring maps it onto its sphere layer [ the ring a latitude of that sphere ],
  bringing it forward lays it flat again as the iris. flat iris and stacked
  spheres are the same data seen two ways [ as the iris \ layer stack \ vortex ],
  the display spheres with mask layers in the design note are those layers.

#,,,,,,..,.,.,...,,,.,...,,.,,,..,.,,,..,,...,..,,...,..,,...,.,,,..,,...,,..,
#NEVGJBYPHBFOU2UALHS3VQOFDWOKKYGBJMYFI3GUYJX2IOENZ5QTY6P4Y7OD4H3PXPZYUFURXUCQW
#\\\|NCDA3YQQQXIYO4OOXU4AJ3RVMK5ZY3YIWM2XM2XQAAL2UATXDXB \ / AMOS7 \ YOURUM ::
#\[7]SKRRFSPBJHQ6V2W7T7UOA5BPIUWU34U6OSJ3FYSSTMIRLZMPRSCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
- resource drops show in the same view [ AMOS7::NRT::drops ] : a drop placed on
  a ring \ arc, its usage proportions assigned and visible as shares of the arc,
  and what governs its use attached as signed entries, read and changed in
  the same view. first terms [ owner ] :
  - action template [ or action reference ] : what is done with the drop
  - dedication proportions [ or dedication profile ] : who gets which share
  the difference between a template and its live use is the presence or the
  type of the P7REFs in it [ unbound slots = a template, bound P7REFs = a
  reference in effect ].
  the default dedication profile is the loves_it tree, proportionally
  weighted : without an explicit profile a drop is shared along what its
  users love, and an explicit profile overrides or blends with it.

dedication order [ owner, same day ] :
- an unassigned drop first falls back to the nearest local parent system it was
  generated or imported in, then follows that system's or session's owner chain
  [ whichever is already pre-mapped ].
- a user sets what is shared : e.g. 13 % of static resources, a share of idle
  processing and transport. that share is what the loves_it tree sees and maps.
- globally the system first saturates its own operation needs [ the user's
  included, plus some burst capacity ] ; sharing follows from what is easy to
  share and when it is easy to share, by category -- and the what may imply
  the when [ static storage any time, idle processing only while idle,
  transport in the quiet hours of its own load ].
  example : at night the room is cold and the system idle -- it renders
  text-to-image work for the network, is compensated, and its heat warms the
  room. waste heat becomes a reason to share. bounded by the host's own
  limits [ the thermal ceiling and gpu lease from the render work ].
  and if the loves_it tree chose the category, the work done is likely work
  you would love yourself : the night render becomes a new track in the
  style you love, made for the network, and the others who love that style
  love it too. sharing turns into a feed of what you would have wished for.
  it helps discovery too : making something for the like-minded draws them
  near, as their zenki sync index differentials with yours to batch their
  requests [ batch pricing ] -- shared taste becomes shared routes and
  cheaper transfers, and those neighbours show up in your rings.
- NRD [ the drops ] are optionally contextualised 4200th fractions of NRT [ the
  tokens ]. NRT are contextualised already by being localised ; once there are
  types, moving between them needs conversion. conversion is the network's
  control and balance point, keeping the proportions between types right at
  every moment, and conversion latency is what makes type proportions stable.
- see read-me/documentation/dev/NRT.NRD.asc

#,,..,..,,,,,,,,.,.,.,,..,,.,,,.,,.,,,.,,,,.,,..,,...,...,..,,...,,,.,,,.,..,,
#PQ7GKAFTT6I2TEVOOKKNPODCSC7QWXJRFL2GFUKTS76L7EIPWTV6WSWVFFSSDK3U67SYLGBQVH354
#\\\|HEMDTD2T4HK5LJ7EIMHYTT4OE5TJSFSPSHSK7JJAAL4ETWC7HLV \ / AMOS7 \ YOURUM ::
#\[7]F77QODIUHGLMTRFYOUVZSOCEST6OM3KGJZL3LM5RAJ63PX7BJOAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
