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
