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
