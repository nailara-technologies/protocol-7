# viewer -> invoke.ai : gallery and references from the viewed image

status : BUILT [ 84ded04d70 ] -- 2026-12-06 : face crops upload through ref.upload [ async ], viewer key b

when the viewed path [ or its original-path ] is an invoke.ai output
[ outputs/images\<uuid>.png, also the backup copy : the image_name is the
file name ], invoke.ai already knows it : `GET /api/v1/images/i/<name>`
answers [ checked 2026-12-03 ]. no upload, just another link.

## one wrapper command

- `p7c invoke-web.select-image <path|image_name> [ :ref: | :board:<name> |
  :star: ]` : resolves the image [ known name -> link, else upload ] and
  applies the action ; default action : the reference board. usable from
  anywhere [ shell, other zenki, the viewer ]
- the viewer shortcut is optional : shown only when the current item is
  an invoke path [ outputs\images\<uuid>.png or its backup copy ], it
  routes `invoke-web.select-image <path>` through cube ; the viewer
  knows nothing about the api

## actions [ inside select-image ]

- reference [ key 'f' or similar ] : add the image to the reference
  images. the ui keeps them in client_state 'refImages' [ persisted
  redux, read at ui load ] -- written through
  `POST /api/v1/client_state/<queue>/set_by_key`, not the db. a running
  ui only sees it after a reload : prefer a reference board below until
  a live path exists
- reference board : `POST /api/v1/board_images/` into a board named
  'references' [ created once ] -- shows at once in the gallery, the
  user drags from there
- gallery : star it [ `POST /api/v1/images/star` ] and \ or add it to the
  session board [ the tag-for-session group = an invoke board ]
- not an invoke image [ unknown name ] : `invoke-web.ref.upload` uploads
  it [ exists, scaled ] and then the same actions apply

## rules

- invoke-web owns the api calls [ api_async, quiet_connect while not
  ready ] ; the viewer only sends the action word with the image path
- the board ids are stored in invoke-web's config state, not guessed
- a session group [ tag-for-session ] maps to one board per session

#,,,,,,,,,,.,,,,,,.,.,...,...,,,.,,,.,,.,,..,,..,,...,...,..,,..,,...,,,.,..,,
#K2VR4BNDVE6A4XENMBDOTJN7MPDU7ENZDSKW2AZ46KJKDCQBKWBV7TUB7NFKQZQIE6JLTBM3Z6BFA
#\\\|W5MBFVP7SVPLJNYJL7SVNJLH7BXFWST6BOJPFOH3EH3OIWOJYVQ \ / AMOS7 \ YOURUM ::
#\[7]5XQYFTJA52Q52VY2ONNMXTQBZICUPBLBKHKT5VWCF3N233Q3UQAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
