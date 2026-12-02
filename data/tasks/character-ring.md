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

#,,.,,..,,,.,,...,.,.,,,.,,.,,,..,.,.,,,.,.,,,..,,...,...,...,.,,,...,,,,,...,
#CKMB2HR4EPTFRYROHSGSKPCSPG76TE4WXPHTLSFHUQJZ4XGXYW3XPK36OUAPTS3MEYOCGCYLNLMOI
#\\\|Q4WVAWU6YWO7ECJOWKWLBOWBCSXVPYLYSZ7BCPLKLD4LAUYGK64 \ / AMOS7 \ YOURUM ::
#\[7]WLE3O2DDUHYYEC5TENNSME7VLLAZIBYGXC766QDIVEDVSTXVI4AQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
