# native format : nesting and variants

status : step 1 + 2 LIVE [ ec8e9d358d eec52df363 ], step 3 nesting next, title values later.
writer = base.format.inline-nested.encode, reader = base.format.inline-nested.decode.
the reader always accepts every variant and the old form ; the writer selects one.

## variants [ compatible forms of the one native format ]

each use selects the best matching variant through encode options ; defaults
keep the original output byte-identical.

- compact_plain : a plain value is one line ' key  :  value' ; only wrapped or
  multi-line text keeps the dot line, continuation lines and closing ':'
- entries are separated by one framed blank ' :' line
- frame_gap : leading + trailing newline around one frame [ standalone use ]
- key_sort \ value_sort : input | length [ as base.sort ] | length_desc
- key_align : right | left
- files of records [ transcripts ] : the file starts and ends with a newline,
  records separated by one blank line

## step 3 : nesting

a frame may hold child frames inside its framed lines. a child title is
relative : the full path = parent path . child title . key

    .:[ config.users ]:.
    :
    :  .:[ taeki ]:.
    :  :
    :  :  status  :  active
    :  :.
    :.

equals `config.users.taeki.status = active`.

- the reader decodes a child block recursively with the parent path as prefix ;
  results map onto flat dot paths [ native config keys ] or a tree.
- repeated child titles : the first is a plain value, a collision upgrades it
  to an array and pushes the colliding element ; later ones are pushed in
  reading order. no index needed. a consumer treats a single value as a
  one-element list [ media.transcript.decode : a one-segment transcript ].
- optional explicit index : `.:[ segment : 0001 ]:.` [ zero padded, stable
  sort + width ] -- readable, the writer need not produce it.
- a frame with own pairs and child frames : one extra blank framed line
  before the first child sets the child group apart.
- child indent : no extra space prefix for now ; later an auto-compacting
  indent decides the nesting prefix by the total width used and what looks
  too packed or not.
- transcripts nest segments [ and chapters ] inside one `acquire.transcript`
  frame ; the outer frame closes the file with ':.'.

## later : title values [ more complex, further size reduction ]

a frame title may carry values :

- `.:[ segment : 0.07 - 0.13 ]:.` -- name plus value
- `.:[ 0.07 - 0.13 ]:.` inside a `.:[ segment ]:.` frame -- bare value, the
  parent gives the name

resolution, both possible :

- implicit generic defaults [ no mapping named ] : a range `a - b` maps to
  `start` \ `end`, a single value to the title name's own value [ open : the
  exact default key words, e.g. start \ end vs range_start \ range_end ]
- a mapping template, named once per namespace [ e.g. segment -> start end ],
  overrides the default where a namespace needs other keys

a timed transcript segment then keeps only `text` inside its frame -- the
largest expected reduction for short segments.

#,,,,,,,.,,,,,,..,..,,,.,,...,,,,,,,,,..,,.,.,..,,...,...,...,.,.,,.,,,.,,,..,
#YSBNF2OK2DVKSOXVILCBPS5QAJYDW3S3PCGLL3UCW3X6XHNFKVT365RBVRSF7Y6VMTAHAA3WASDFY
#\\\|FOPQCKUV6VOYNDEDOEASJUCDVSYWE63DU2SLNS52ZZGEGOFA3PN \ / AMOS7 \ YOURUM ::
#\[7]APPV6OUBS3RCQ4DDF3EAJ37T6GIKCEJF3AYO5E6VRE7YRQY74UBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

## later : compressed archive form '.7xz'

- `.7xz` = native content, xz compressed, base32 encoded [ ascii, safe in
  frames, logs, replies and the wire ; base32 lines wrapped at 76 \ 78 ].
- recognition : the suffix first ; otherwise the base32 prefix `7U3XUWC2AA`
  [ the xz magic FD 37 7A 58 5A 00 ] says base32 xz ; the inner format is
  named by its frame header once decompressed.
- by hand : `base32 -d file.7xz | xz -dc`.
- transcripts : media.transcript.save writes `.7xz`, the reader takes `.p7`
  and `.7xz`, a migration pass compresses the existing files [ state saved
  first, 8 files per call ]. the 1.0 M sample : xz 95 k, ~152 k as base32.
- native compression waits for the cubic formats ; it would sit around them
  together with the auto-repair signature frame.

#,,,.,,.,,,,,,.,,,,..,.,.,.,,,,,,,.,,,,,,,,,,,..,,...,...,.,,,...,..,,.,.,.,.,
#SR24LCN4B7FQLQACPGKE53ELXRFZTFZY5WSRQ3GTQPC7HPFLJ4EVLROIIGS2QJD7JUOS4SFMSJL4O
#\\\|2XVII3IBBK2H2T2ZVYFMLONQW6DZBW63BWU2NV3BSJU7IEHC7HC \ / AMOS7 \ YOURUM ::
#\[7]5ULUEQB4JYSJW2IKW6I2UCBN5VE6TZCTYGRBEPUL46RFWFF7C4DA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
