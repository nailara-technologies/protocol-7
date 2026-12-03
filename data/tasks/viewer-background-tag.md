# viewer : 'background' tag [ shift+B ] and the X-11 background selector

owner 2026-12-03 : while browsing a large library, mark images of desktop
background quality on the spot -- a preselected set for fast choice when
one is wanted now, and the desktop styled in the artwork being worked on
[ keeps inspiration ].

## viewer

- shift+B toggles the 'background' tag on the current image [ b = invoke
  select-image, B = background ] ; the panel shows it like other tags
- the tag lives in the tags zenka like every hand decision [ keyed by the
  image checksum : survives moves \ renames ]
- votes and the background tag are independent [ a down-voted image can
  still be a good background ]

## X-11

- the background selector [ X-11.background-image-list \ list-backgrounds
  \ set_random_image, today one directory : X-11.bg_gfx_directory ] gains
  the tagged set as a source : `p7c X-11.list-backgrounds :tagged:` and the
  random rotation may draw from it
- the tagged set is resolved by checksum through the tags zenka + the
  opencv records [ original-path ], never by a copied list

## background sets [ owner 2026-12-03 ]

- the selector works on named SETS, not one fixed path : a set is a
  directory, a tag [ 'background', or any other tag ], a viewer session
  group, or a saved list of checksums
- sets are enabled \ disabled selectively and natively :
  `p7c X-11.background-sets` [ list, state ], `X-11.background-set-enable
  <name> [off]`, `X-11.background-set-add <name> dir=.. | tag=.. | ..`
  -- stored in X-11's native config state ; the old bg_gfx_directory
  becomes the first set [ 'default' ], nothing breaks
- the rotation draws from the union of the enabled sets [ dedup by
  checksum ] ; optional weights per set
- context layers [ owner 2026-12-03 ] : not every set suits every
  environment. a set is enabled PER CONTEXT, not globally -- context =
  host \ display, the workspace or project in focus, a session group,
  time of day, the active mode [ render work, coding, presenting,
  public screen ]. the enabled sets are the union over the active
  context layers ; switching a context switches sets, a cheap dynamic
  change [ the same context layers the other dynamic changes use ]
- a public \ shared screen context enables only sets marked safe for it
  [ the nsfw records and the tags decide, never the default set alone ]

## rescue cache

- when an image is actually USED as background [ set by the selector ] it
  is copied into a background cache [ X-11 var dir, by checksum ] -- if
  the import path disappears [ usb unplugged, file moved or trashed ] the
  background still works and the image is recoverable from there
- only used images are cached, not every tagged one [ the library stays
  where it is ] ; the cache is bounded [ oldest unused leave first ] and
  never the only copy that is deleted silently

## rules

- native formats, BMW checksums, timers via base.interval.next
- generic : any viewer host gets the key, any image source works

## open

- host \ display, workspace, time-of-day and mode detection still need to
  activate the generic named contexts through `X-11.background-context` ;
  the default context is always active
- viewer session groups remain a future source type ; directory, tag and
  saved checksum-list sets are implemented
- set weights are persisted and reported, but weighted random choice is not
  yet applied
- public-screen activation and its nsfw \ safe-tag policy remain a separate
  integration ; no directory set is implicitly public-safe

#,,,.,...,...,.,,,..,,...,,,,,.,.,.,.,,,.,,.,,..,,...,...,.,.,,,,,,,,,.,,,.,.,
#CXRQE6VDDEQTIRM4LQ2DPC25D2YTS6Q2R5IXCDSXQ2RNT564GFVZXANHQLWS4VOFCUSUI4E7RYHJM
#\\\|FKDG6PBKTPHZRJNOZ76M5SIYZT6A2CPWAC6TPATQUSSCNQFOW2I \ / AMOS7 \ YOURUM ::
#\[7]IYKE4CPAJYQ6XXV6JBZADWUPAJDJMEYNH2ZSBKT4ZNMHO2PVDWCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
