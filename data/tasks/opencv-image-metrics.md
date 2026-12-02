# opencv : cheap image metrics in the records

status : IDEA 2026-12-02 -- owner agreed on the direction ; nothing built. first of four
[ metrics -> viewer -> tags -> character ring ]

## what

per image, in the batch child, written as record fields beside the detections :
- blur : variance of the laplacian [ low = soft \ blurred ]
- exposure : share of pixels clipped at 255 \ 0 per channel, mean brightness [ overburned ]
- colour : coarse hsv histogram, dominant hue [ colour sub-sortings ]

no new model. a new batch kind `metrics` [ and part of `all` ], records `<sum>.metrics.p7`

## notes

- thresholds stay data, not verdicts : the viewer sorts \ filters by them, tags decide
- quality assertion stays separate, not touched here

## proposed answer [ 2026-12-02 ]

- records hold raw values only ; every threshold lives in a tag rule [ image-tag-references.md ]

#,,.,,,.,,,,,,,.,,,,,,.,.,...,,..,..,,,..,,.,,..,,...,...,,..,.,.,,,.,.,.,,.,,
#NQRDLGN3KMWSHOJZD7GRIUP22MTFTI4NFPX3PW5AXGASIJVPFHXKLYZQWKKABVDV2QBUHLU63QCL2
#\\\|6TRYEZEHP5YYALXEHXYTFNRZYY6GKR46KXQXEENP5HAMYKPW4GK \ / AMOS7 \ YOURUM ::
#\[7]5MI3C6ERYILOU2HM32XAHNMOYHZUDWRU3WJDZDSG6YZABIXK2WAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

## done

- added the `metrics` batch kind and included it in `all` before detection kinds,
  so a detection limit cannot suppress the metrics record
- records `<sum>.metrics.p7` contain `metrics.blur`, `metrics.brightness`,
  `metrics.clip.high|low.r|g|b`, `metrics.hsv.saturation`, `metrics.hsv.value`,
  `metrics.hsv.dominant-hue` and `metrics.hsv.hue.0` through `.11`
- clipping and histogram fields are shares from 0 to 1 ; brightness, saturation
  and value use the 0-255 scale ; dominant hue is the bin centre in degrees
- metrics return an empty detection list, leaving detection and label counters at zero
- checked all changed source modules with `bin/format-code -c`, compiled the embedded
  python and verified `detect [ metrics ]` on a synthetic red \ black image

changed files :
- `src/opencv.init_code`
- `src/opencv.detect`
- `src/opencv.batch.run`
- `src/opencv.batch.step`
- `src/opencv.cmd.batch-detect`
- `data/tasks/opencv-image-metrics.md`

#,,,.,,,.,..,,.,.,,.,,...,,.,,...,..,,,,,,,.,,..,,...,..,,...,,..,.,,,,,.,..,,
#KTA3OPGOMKI6V2PS5Y5SVJTLC5WY44LVUYXH353P2BXKL7XZN5OZY7M53LWJRW3V26JCRKBAGAK46
#\\\|FEDFLWTWMMEFWQLZSPMF2O2TM2V7LX3NLJNOHWHVLI2EGKGSWIR \ / AMOS7 \ YOURUM ::
#\[7]33ASGG62IPLT4DOIM47CXQVZWSQASJHAASLIJ7DRFALIR23VSCCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
