# character ring : faces grouped by distance

status : IDEA 2026-12-02 -- owner : the most useful, not the simplest ; after metrics + viewer

## what

- the sface vectors already in the faces records [ detection.N.feature, 128 values ]
- pairwise distances [ cosine \ l2, thresholds as in faces-compare ], groups per character
- a ring layout : characters around a circle, spacing by distance, members per character
- reviewed in the viewer [ a wrong grouping must be visible and fixable by hand ]

## notes

- stylized faces are often missed [ elves.png : one of two found ] -- the ring shows what
  was detected, misses stay a separate topic
- ties into character genealogy [ design note 2026-12-02 ]

## proposed answer [ 2026-12-02 ]

- link two faces when they pass the faces-compare limits [ cosine >= 0.363 ], a connected
  group = a character ; merge \ split corrections from the viewer are stored as hand entries
  through the tag mechanism
- shown through a viewer session [ opencv-image-viewer.md ]

## core done [ 2026-12-02 ]

- `opencv.ring.load` decodes every `<sum>.faces.p7` record below `opencv.record_dir`
  and returns sorted face entries with member key, image checksum, source path,
  detection index, rect and feature vector ; the default is
  `/var/protocol-7/opencv/records`
- `opencv.ring.group` links cosine matches using the shared
  `opencv.face.cosine_limit`, also used by `opencv.cmd.faces-compare` ; member keys
  are `<image-checksum>.<detection-index>` and character ids are AMOS checksums of
  their newline-joined sorted member keys
- corrections are an optional hash with `merge` \ `must-link` and `split` \
  `cannot-link` arrays of member-key pairs ; cannot-link constraints also hold
  against indirect transitive joins, and zero-norm vectors are ignored
- `opencv.ring.layout` returns deterministic numeric `x` \ `y` coordinates in
  `0..1`, with distance-weighted character gaps and members on inner rings
- `opencv.ring` returns the character, member-count and layout text summary ; its
  cube access and generated OpenCV subroutine whitelist entries are registered
- verification : `perl bin/dev/tests/opencv-ring-test.pl` [ 11 passed, 0 failed ]
  and `bin/format-code -c` on every new or changed source module


## characters are nodes, not clusters [ owner 2026-12-06 ]

- NO automatic cannot-link for two faces in one image : a prompt for one elf
  often yields two, same or different perspective -- each adds value to the
  SAME character, sometimes the two are already hybridized
- the model is a node graph : character NODES, faces attach to one or more
  nodes with a distance \ weight, a hybrid becomes a NEW node linked to its
  parent nodes [ genealogy ] ; elements mix wildly, more so over time
- the connected-component grouping of ring.group is a first view only, not
  the identity : membership is many-to-many and weighted
- consequence for extraction : a face crop is stored once under its member
  key [ <image-checksum>.<detection-index> ], node memberships are links,
  never an exclusive per-character folder
- gender is not identity : a character can start female, flip to male
  through an androgynous phase and back to female, keeping or even refining
  its full essence -- a node never splits on gender, the flip path stays one
  lineage
- such flip paths are a FILTER of their own [ desirable results ] : select
  \ steer along a gender axis inside one node, later a queue type

#,,,,,.,,,...,.,.,.,,,,.,,,,,,,.,,...,.,.,,,,,..,,...,...,...,,.,,.,.,.,.,,.,,
#37S4LIBYCPCLGZ3XWZVWVBGI2YOHGIAGBUGEPWEARK2IZP4QBYQ5WZUSDBFIYZN3AYBTITBHWJDQM
#\\\|K5HAIF32YCD7V3B7FVYS7IJAJTEYR6ZKBIBHTRNI7SX72B2EOC7 \ / AMOS7 \ YOURUM ::
#\[7]OVHLNRZIPKZUTY7MVKUOMR4WSU7CZCVCASSPXE4BO7PIUVKS3YDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

viewer client done

#,,.,,.,,,...,...,,.,,,.,,,..,..,,,.,,,,.,,..,..,,...,...,...,.,.,.,.,,,,,,.,,
#ID4DQ553WQ5QJ75KSQHLBIDAILVIIIYRJASQVP6TJTUCWNKIFTG3HZPIZOWGGCTHUXGPFI5DWPZLE
#\\\|DBH7GXNAEHWE2BPUY6PDYP25BAVBDQTMP365EUDY6QNQZHSTFWQ \ / AMOS7 \ YOURUM ::
#\[7]3AK7VDGFSOCFBZSB7RVJHECDDEEMONKEFJV2E7WG5R6M2THLRICI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

## ring plugin done [ 2026-12-02 ]

- added `plugin.viewer.ring.geometry`, `plugin.viewer.ring.attach` and
  `plugin.viewer.ring.render`, plus `bin/dev/tests/viewer-ring-plugin-test.pl`
- geometry maps the numeric `opencv.ring.layout` output directly into the allocated
  image area, validates malformed coordinates and marks only the current member and
  its character for highlighting ; the renderer keeps cairo calls thin
- the current item carries `ring-layout => $layout_reply->{'data'}` and its member
  `key` [ or `member-key` ] ; session-level `ring-layout` is also accepted
- a session requests `ring` [ or `plugin.viewer.ring` ] in its attach plugin list ;
  loading is otherwise never attempted, repeated attaches do not reload it, and load
  or render failures disable only the ring plugin while leaving the session alive
- verification : `perl bin/dev/tests/viewer-ring-plugin-test.pl` [ 11 passed, 0 failed ]
  and `bin/format-code -c` passed on all three new source modules

### viewer wiring still needed

- the generic attach-time plugin dispatcher must resolve requested plugin families
  through `base.load_plugins` ; it can then call `plugin.viewer.ring.attach` for the
  idempotent readiness and isolated-failure path. no ring module belongs in the
  viewer's static load list
- after built-in image overlays and before the side panel, `viewer.window.render`
  should call `<[plugin.viewer.ring.render]>->( $session, $context, $image_area )`
  only when that subroutine is loaded ; the renderer itself ignores unselected and
  disabled sessions and returns true without disturbing other rendering
- live check still needed on a real display : readable character ids and member nodes
  at small and large allocations, current-item highlighting after navigation, and one
  failing ring plugin alongside other working session plugins


## viewer wiring done [ 2026-12-02 ]

- viewer.attach loads each requested plugin family once through base.load_plugins and
  calls its attach ; a failing plugin is disabled for that session only, the attach
  succeeds -- the same path in-process and routed [ the duplicate loop in
  viewer.cmd.attach removed ]
- viewer.window.render calls enabled session plugins after the overlays, before the side
  panel ; a render error disables only that plugin
- tests : viewer-session 22, viewer-cmd 18, viewer-ring-plugin 11, viewer-window 13,
  opencv-viewer 16 -- kimi ran out of budget mid-run, claude finished the cmd \ test fixes
- live check : ring drawing on a real display, see the list above

#,,..,.,.,.,.,.,,,.,.,.,,,..,,...,,,,,,,.,.,.,..,,...,..,,,,.,.,.,,,,,...,,..,
#ZKAVRDNEV2Q5MOS5R2W62LKM64T6LJYOYCCDO5HMY4VEANNVIW4LTN2PYZQZAKNAFM4TTZTSSF7E6
#\\\|JEMLFQF6TI3YDLVCUKLEUNIOYQ43AFY2HFV7RWXF5Z62V3DFIRK \ / AMOS7 \ YOURUM ::
#\[7]GWHKTTX4MPDT3FIXMW4CUH2WAM3LBSVRX2BPC2NC5TC4TBOOTEDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
