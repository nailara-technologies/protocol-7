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
