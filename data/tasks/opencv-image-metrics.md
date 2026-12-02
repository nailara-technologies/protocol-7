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
