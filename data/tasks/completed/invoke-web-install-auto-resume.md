# invoke-web : resume model installs paused by a download error

owner 2026-11-29. invoke.ai pauses an install job on a transient download error
[ model_install_default._download_error_callback : status paused, the failed
part keeps its error ]. 2026-11-29 18:07 \ 18:13 all 8 running installs
stopped that way [ downloads through the socks proxy while rendering stalls
the system ], nobody resumed them.

## rule

- an install job [ GET /api/v2/models/install ] with status `paused` and at
  least one `download_parts[]` entry with `error` or `error_type` set is an
  ERROR pause -> resume it [ POST /api/v2/models/install/{id}/resume ]
- a paused job with no part error is a deliberate pause [ user \ ui ] : never
  touched
- per job at most 7 resumes, delays from base.interval.next [ a new type, short
  start, growing, jittered -- no literal \ round interval ] ; after the 7th
  one notification line and the job is left alone
- the watch only runs while some install job is not terminal [ armed by an
  install seen in the list, idle otherwise ]
- one log line per resume : `install <id> resumed after a download error :
  <error_type> : n of 7`

## status

- 2026-11-29 : dispatched to kimi
- 2026-11-29 : review : an idle zenka never looked again [ installs started
  later were never watched ] -> a 13 minute idle look [ type
  invoke-web-install-idle ], the active rhythm from its start when installs
  show up ; resume counts dropped for ids no longer listed [ invoke.ai reuses
  ids after a restart ]. 21 tests pass. live after an invoke-web reload \
  restart

#,,..,,,,,,..,..,,.,.,,..,.,,,.,.,...,,,,,.,.,..,,...,...,,.,,.,.,,..,...,.,,,
#F56DNTRZV6S7M2RVSSG4PPOS6CMTGHLJUIN7GAGFCL6XJ3NEVOI6SDNXYKOJTEJXHK3BSJUQTCZQO
#\\\|VLAR3SXIMGHLMIVH6YAIYQC24PG2APAIWS4KI5VKYJEF5THWENI \ / AMOS7 \ YOURUM ::
#\[7]IWTROBK4L3SF5SIFVPJ7AY3XNL5DTEOL7UFXK5HIKZ6H6OFLVSAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
