---
name: table-cam-document-variant
description: future idea : document \ book variant or plugin for table-cam - page detection, normalization, page-turn detection, sharpest frame per page
metadata:
  type: project
---

owner 2026-12-20, after the live window ran on real hardware [ zoom, keyboard-only use and snap judged really good ] : a document variant, or at least a plugin, that does what the vendor's windows application does, but better. for later, not scheduled.

owner's points :
- detect the document and normalize it
- detect paging : turning pages of a document or book snapshots each page by itself
- our improvement : compare quality and take the sharpest candidate from the sequence between two page turns
- basic features future users might love, when well integrated

my proposals, not decided :
- page turn = motion in the small raw live frames : moving -> settled -> page is stable. the raw frames already arrive in the window process, no second camera open
- candidates = the full size jpegs of the same stream, a short ring between two turns. score : sharpness on the page area only, minus hands \ fingers in the picture, minus glare. keep the best, perhaps the runner-up for review
- same page seen twice [ turned back, nothing turned ] : compare with the last pages, do not save again
- normalization : page outline, perspective, even light, white balance ; a book also needs the two pages split and the curve near the spine flattened. the original picture always stays, the normalized one is derived
- detection work belongs to the opencv zenka, table-cam stays camera + series ; result later : ocr, searchable pdf
- keyboard-only and hands-busy use : a visible or audible sign that a page was taken

existing parts found 2026-12-20 [ web search, licenses NOT confirmed yet, check the license file before use ] :
- page outline : plain opencv contours first [ light page on a dark table ], else small corner models : docaligner-docsaid [ listed apache-2.0 ], scanic-ml DocCornerNet [ ~1.8 MB onnx ]
- book curve : page-dewarp [ cpu, cubic sheet model ], docuwarp [ UVDoc via onnx runtime, cpu ]
- page turn : DocScan [ android, opencv, background model ], frame differences from an overhead camera
- own : opencv zenka video-tracks already scores frame sharpness [ opencv.init_code, opencv.video-tracks.finalize ]
- owner agreed 2026-12-20 : reuse existing parts for page isolation, page-turn groundwork goes to kimi [ data/scratchpad/kimi-brief-page-turns.md ]

follow-up step, owner 2026-12-20 : blue-doc conversion of the pages, the colour scheme first. references : data/md/design/BLUE-DOC-FORMAT.md [ import pipeline, the two blues #09052A \ #0647C3 ], HARMONIC-PAGE-DIMENSIONS.md, data/tasks/document-scan-archive.md [ master in n7fs + derived layers, table-cam = its scan intake beside sane ], existing first step bin/dev/tests/data/blue-doc-import-test.pl.
my proposals, not decided :
- the fixed fuzz replacement is tuned for flat scans. camera pages have uneven light : divide by the local paper brightness first, then map paper -> ink continuously between the two blues, so soft glyph edges stay
- pictures inside a page are not text : own region. DECIDED by owner 2026-12-20 : selectable, dimmed into the palette or kept in colour, with more intelligent guessing later
- order : outline -> perspective -> even light -> harmonic canvas -> two blues. each a derived layer, the original picture stays the master

blue-doc page proportions, owner 2026-12-20, blind comparison of five pages with equal area [ h / w : A 1.395, B 1.5, C 1.357, D 1.414, E 1.333 ] :
- all five feel different to the owner, so the proportion is a real choice, not only a result of the harmonic numbers
- idea : document categories with their own base ratio. C [ 1.357, wider ] felt good for design documents
- owner : B [ 1.5 ] where the content already is slim, A [ 1.395 ] for books set by us, D [ 1.414 ] for manuals, C for design documents with a wide frame that isolates the payload. default = automatic, closest to the average content rectangle ratio. written into HARMONIC-PAGE-DIMENSIONS.md 'base proportions and frames'
- size rule per dpi : HARMONIC-PAGE-DIMENSIONS.md 'selection rule', `bin/dev/harmonic-page-dims -policy`

**Why:** the vendor app is windows only, and it takes a picture at a moment instead of choosing the best one.
**How to apply:** start with page-turn detection + sharpest frame on recorded sequences [ no camera needed for tests ], then outline and perspective, the book curve last. related : [[drawing-table-control-surface]].

#,,,,,..,,.,.,..,,,,.,..,,,,.,..,,...,...,,,,,..,,...,...,...,,..,,,.,.,.,.,.,
#PMCF724WCOZ34RHUT4UCTWSDLFC4RGIE4XPBMYCCPKTQLTF66QHY6J52XF3ERO5TZ4KDW4DKF2L2W
#\\\|LRFL5ILYNJNQXAS5JAWATIMT3UW5EAHCAXBFBW7NLH74QL7KKQY \ / AMOS7 \ YOURUM ::
#\[7]ZK2TECBMHMFVZZBAR4RUIEHWWHPUGDYVOWD3C5FE5OXKCZOPV6DQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
