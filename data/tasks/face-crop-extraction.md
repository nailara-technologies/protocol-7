# face crop extraction : every detected face as its own image

status : OPEN 2026-12-06 -- owner : face \ character extraction is one of the main rescue operations before old outputs can be retired

## why

- images-elfdb-feature-collection.md : recycling upward = extraction ; the downward path [ retiring old outputs ] may only run once every desirable element is extracted
- the faces records [ `<sum>.faces.p7` below opencv.record_dir ] hold rects and sface vectors only : no face exists as an image yet
- crops are the input for character nodes, hybridization queues and the elf character references [ character-ring.md, viewer-invoke-integration.md ]

## what

- for every detection of a faces record : a square crop around the rect with a margin [ hair, ears, the elf essence sits around the face, not only in it ], scaled to a fixed size, written as png
- stored ONCE under its member key `<image-checksum>.<detection-index>` [ the ring's member key ] in a crop directory beside the records
- a native p7 record per crop : source checksum, source path, detection index, rect, margin, crop box, output size, detection score, crop checksum [ AMOS \ BMW, no sha, no json ]
- no character knowledge in this step : node membership, hybrids and gender-flip lineages are links added later on top [ character-ring.md : characters are nodes ]
- a batch command over all records [ skips existing crops ], the batch memory gate and the forked batch child as opencv.cmd.batch-detect
- a single-image form for one checksum or path
- a viewer source showing crops [ as ring-items \ light-items ] : navigation and votes work on crops like on images, the detail shows the source image

## rules

- native formats, BMW \ AMOS checksums, timers via base.interval.next
- the opencv batch rules apply [ fork after threads : see opencv.base.fork_batch_child, skip_atexit ]
- never modify or move the source images

#,,..,,,,,...,...,,,.,,..,,.,,,,.,..,,...,.,.,..,,...,...,.,.,,..,...,,..,,,,,
#VTXYSW3RQ4S4ZHUPJCVJXUPX7GBR5CXZGNAKIIV7LGC42MYPZRD5K2B4XOCZUEJ5SZZGMHVU3A2TC
#\\\|JN3TNFRP47R5PUI7PQINF4P47LOOKCZ24LDHV6DLXPR5U6VYXDM \ / AMOS7 \ YOURUM ::
#\[7]7H6IKXSA7C373MWL7QENWG4J7WSYOI4RE4XMYPUXXJW6L22Q3SAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
