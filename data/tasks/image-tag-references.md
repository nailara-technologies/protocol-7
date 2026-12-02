# flexible tag references with parent tags

status : IDEA 2026-12-02 -- owner ; nothing built

## what

- tags as references, not strings copied into every record : one tag tree, records point at it
- a tag can have parent tags [ more than one ] : e.g. a parent `safe-for-all-audiences`
  over the tags that qualify, so filtering by a parent includes its children
- tags set by hand in the viewer or derived from detections \ metrics [ nudenet labels,
  blur below a value ], derived ones marked as such
- native format, ids \ checksums, no json

## open

- where the tree lives [ cfg vs data ], how a rename keeps references
- whether a derived tag is stored or computed on read

## proposed answers [ 2026-12-02, claude -- not yet confirmed ]

- tree lives in the data folder [ /var/protocol-7/tags/ ], native tree ; cfg holds only
  starter tags [ safe-for-all-audiences .. ] copied in once
- a tag id = AMOS checksum of first name + creation ntime ; the name is a label, records
  store ids ; a merge leaves an alias old id -> new id
- several parents = a graph without loops : a parent that would close a loop is refused ;
  filtering by a parent includes all descendants
- derived tags are computed on read from a rule on the tag [ `blurry : metrics.blur < 80` ] ;
  only hand tags are stored ; a hand tag wins over a rule, including a hand 'not this tag'

#,,,,,,..,,,.,,,.,.,.,,,,,,.,,..,,,,,,...,..,,..,,...,...,.,.,,,.,,.,,,..,,..,
#ICDUGXKLAJPMBMGGVRRBYYGAFTWBQZB35GPFONYBUIPBCEFZSXVFW5FUOWWS7SKIBWCLTUJ7A4FLY
#\\\|TME6ISGLGMSQAXJJFNS7Z4ZTUBK3GV77IRPXPNHHH3WXC6NINU3 \ / AMOS7 \ YOURUM ::
#\[7]K5YJ3S5W6GOHLYEP4KDSXLBL3LURWNAKIFLGAH7LB6FPPSGER4CA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

## done

- built the shared `tags.*` core with native inline-nested node and alias records under
  `/var/protocol-7/tags` [ overridable with `<tags.data_dir>` for scratch use ]
- create, rename, add-parent, remove-parent, loop refusal, merge aliases, resolve,
  descendants and list are implemented ; viewer and rule evaluation are not included
- starter tags import once from `cfg/tags.starter`
- verification : every `src/tags.*` file passes `bin/format-code -c` and
  `perl bin/dev/tests/tags-core-test.pl` passes 18 assertions

### changed files

- `src/tags.init_code`
- `src/tags.create`
- `src/tags.rename`
- `src/tags.add-parent`
- `src/tags.remove-parent`
- `src/tags.merge`
- `src/tags.resolve`
- `src/tags.descendants`
- `src/tags.list`
- `src/tags.storage.load`
- `src/tags.storage.save`
- `cfg/tags.starter`
- `bin/dev/tests/tags-core-test.pl`
- `data/tasks/image-tag-references.md`

## done [ derived tags and image decisions ]

- added safe metric comparison parsing and evaluation with all six numeric operators
  and `and` / `or` composition ; no perl eval of rule text
- tag nodes now persist an optional rule ; `tags.rule.set` attaches, replaces or removes it
- hand allow / deny decisions use native inline-nested records under
  `/var/protocol-7/tags/images` ; `tags.for-image` combines them with rules and ancestors,
  with hand decisions taking precedence
- metrics are decoded from `/var/protocol-7/opencv/records/<sum>.metrics.p7`
- verification : every changed `src/tags.*` file passes `bin/format-code -c` and
  `perl bin/dev/tests/tags-core-test.pl` passes 32 assertions with 0 failures

### changed files

- `src/tags.init_code`
- `src/tags.ensure`
- `src/tags.storage.load`
- `src/tags.storage.save`
- `src/tags.rule.parse`
- `src/tags.rule.evaluate`
- `src/tags.rule.set`
- `src/tags.image.set`
- `src/tags.image.unset`
- `src/tags.for-image`
- `bin/dev/tests/tags-core-test.pl`
- `data/tasks/image-tag-references.md`

#,,..,...,,..,...,...,,.,,.,.,.,.,.,.,,,,,,..,..,,...,...,..,,.,.,.,,,.,,,,..,
#U3XC4736VK7ZEBCUB34VSS7PHBF2R6P7JELXY7O7DTB3X5RK4MZHN6GAR3WN44JPMQYWROQDJIL42
#\\\|257UUQGBOMA75WMYJ43XP3HLCHNOZEKGSIUFFTXQGRVKOUQRWXR \ / AMOS7 \ YOURUM ::
#\[7]7TMVLD66OCMBXGOD5BSA2CKZKPBJUULYH2MZHYPQ5FN3ZN3REQAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

## commands

- added the on-demand `tags` zenka, running as `<system.amos-zenka-user>` with a
  4200 second idle timeout through `base.zenki.set_ondemand_timeout`
- network commands : `tags.list`, `create <name> [parent]`, `rename <tag> <new-name>`,
  `add-parent <tag> <parent>`, `remove-parent <tag> <parent>`,
  `merge <old-tag> <new-tag>`, `resolve <tag>`, `descendants <tag>`,
  `rule-set <tag> <rule-text>`, `rule-clear <tag>`,
  `image-set <image-sum> <tag> allow|deny`, `image-unset <image-sum> <tag>` and
  `for-image <image-sum>` [ command names after the first are prefixed with `tags.` ]
- all command replies contain `mode` and text `data` ; multiline replies use `size`,
  fields use `:` framing
- direct verification : `perl bin/dev/tests/tags-cmd-test.pl`

### cfg files touched

- `cfg/zenki/tags/zenka.v7` : module loading and cube command access list
- `cfg/zenki/tags/start.cfg` : on-demand startup, protocol-7 user and idle timeout
- `cfg/zenki/tags/subroutines.load-early` : generated with
  `bin/dev/gen-sub-whitelist tags`
- `cfg/zenki/cube/auth.zenki` : zenka authentication entry
- `cfg/zenki/cube/access.users` : explicit `tags.*` grants for `<admin-user>` and
  `<unix-admin>`

### before a first start

- no zenka was started, restarted or reloaded for this change ; on a running instance,
  complete the normal signed deployment and make cube and v7-zenki read the changed
  configuration before the first `tags.*` call
- host access overlays that replace rather than extend the owner grant need the same
  `tags.*` entry
- the first command creates `/var/protocol-7/tags` and imports `cfg/tags.starter` once ;
  no separate data initialization command is needed

#,,,.,.,,,.,,,.,,,,,,,,,,,..,,,.,,,.,,.,.,,,,,..,,...,...,...,.,,,,,.,,,,,...,
#YW5U7QP566SDVNRGKXQDJWGYDN6W6DUIQH7HMFJ42LADJKEFFNVA2VH3QGAHEPTEGCC76YUZEJEUA
#\\\|RFORXUFCN7T47LXMKRHOHQU6735MFVM5TXVEHAKQXHVZLUAQS4I \ / AMOS7 \ YOURUM ::
#\[7]X7BL4LVLV2TUKJEMXI6VK6EBVA56BIATWBJ6THN2OHFL3X643CAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

## starter rules

`cfg/tags.starter` accepts `name | parent | metric rule`, with parent and rule optional.
Parents precede their children. The existing marker keeps the import idempotent : a populated
tag store is not changed when the starter file gains rules later.

The initial thresholds are deliberately conservative general-purpose starting points,
calibrated against the 17 readable records in `/var/protocol-7/opencv/records` :

- `blurry` : `metrics.blur < 80`
- `very-blurry` : `metrics.blur < 30`, with parent `blurry`
- `underexposed` : `metrics.brightness < 30`
- `overexposed` : `metrics.brightness > 220`
- `exposure-issue` : parent of underexposed and overexposed, child of `quality-issue`
- `clipped-highlights` : any of `metrics.clip.high.r`, `.g` or `.b` above `0.1`
- `low-saturation` : `metrics.hsv.saturation < 50`
- `quality-issue` : parent of blurry, exposure-issue, clipped-highlights and low-saturation

The sample is mostly dark, saturated backgrounds : blur median 141.359 [ p10 5.78032,
p90 2351.23 ], brightness median 14.821 [ p10 3.87359, p90 41.7188 ], and saturation
median 232.346. Consequently it exercises the low tails well but provides no evidence for
overexposure or low-saturation cutoffs ; those use ordinary 0-255 scale starting points.
The rules match 7 blurry [ all also very-blurry ], 13 underexposed and 1 clipped-highlights
image in this sample.

`bin/dev/metrics-calibrate [ record-dir [ starter-file ] ]` reads native metrics records,
prints min, median, p10, p90 and max per metric, then effective match counts for every
starter tag [ including inherited parent tags ]. Percentiles use linear interpolation.
The defaults are the paths above and `cfg/tags.starter` ; output is plain native text.

#,,..,,.,,...,,,,,,,,,.,.,,,.,..,,.,,,,..,..,,..,,...,...,.,.,...,,.,,...,.,.,
#DSQ3XNAIFH2FHV2F4UFFWN6RJSMBOCCGJTYLRBVAOEXXQYUSDV7PA2SVGH74AEEVTC6XNN5MH5IEC
#\\\|V6ZF2BKZMV5F7D72FFQ4DK6XS755552R6VLKKIISOWGL6QTKLCJ \ / AMOS7 \ YOURUM ::
#\[7]U3LWDC4HGXKE5WFFDY6BTOXVSKWCID4TSSRHIIX62V7L3S6M3CAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
