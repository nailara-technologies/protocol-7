---
name: project-2026-10-09-session-handover-acme-async
description: handover of the 2026-10-09 session [ ee7ee23f2 .. c64879416, pushed, both remotes on 9883 ] -- letsencr acme flow on the event loop [ stage A + B, live on staging + production ], image metadata stripped from history, nameserv txt records, coding gpu recheck, outer cube = ext-cube decision, dns knock idea
metadata:
  type: project
---

previous : [[project-2026-10-09-session-handover-remote-rollout]].

## landed [ all pushed ; srv-U + srv-F run 3X2YZXGSNY-9883.0 ]

- **history rewrite** : the 3 qwen 2.2 backgrounds carried invokeai_metadata \
  invokeai_graph text chunks [ prompts, seed, models ]. stripped [ pixels
  identical ], renamed by `bin/rename.bmw` [ name = bmw-224 of the bytes ] :
  DRJG.. \ EFKD.. [ kitten ] \ Z5GQ.. ; image commit rebuilt + 4 commits
  cherry-picked, force-pushed hub [ lease ], bundle recreated [ `gbc` alias ],
  remotes rebased [ they carry a local-modifications commit : NEVER hard
  reset them ], local backup branch + reflog gone. old objects still on
  github [ by hash, support request ] and in the remotes' stores until gc
- **letsencr acme flow on the event loop** [ data/tasks/completed/letsencr-acme-async.md ] :
  the old child ran one blocking call [ LWP + sleep ] -- a route-send
  challenge set-up only left AFTER validation [ http-01 never really worked
  for fresh names ; srv-F's protocol-7.network cert came from a reused authz ].
  now `letsencr.child.acme.*` : order record, phase steps [ directory ->
  account -> new_order -> authz -> setup [ reply handler ] -> propagate ->
  respond -> poll -> finalize -> poll order -> download ], one order at a
  time [ queue ], nonce consumed on use, per-order deadline timer, fail
  answers once, reused authz logged at level 1. transport
  `letsencr.child.acme.request` on clients.https [ kimi, k3 ].
  live : local staging [ failure path ] + srv-F production for the fresh
  `ui.data.v7.ax` [ full success path ]. old blocking modules removed.
  tests : test-letsencr-acme-flow 48, -acme-async 43, -enroll 74
- **parent timers** : four used `delay` -> fired at once [ rate limits got
  immediate retries ]. now `after`, confirmed live [ retry in 900 s ]
- **nameserv** : add-txt \ remove-txt [ several values per name ], longest
  zone match, NODATA ; child may route them [ letsencr zenka.v7 access ]
- **coding** : spawn path uses dependency.ok_resolve [ cpu fallback waited
  for a model path nobody requested since cf59de79a ] + gpu_fit_recheck
  [ respawns gpu once vram frees -- invoke had held it ]
- **design** : cube never public ; incoming later through an OUTER cube that
  is itself the gateway [ registers as ext-cube ], a dmz segment ;
  command-relay = optional adapter ; external stays outgoing only
  [ HOST-SETUP.md, command-relay-zenka.md ]. dns knock for per-session
  incoming addresses [ data/tasks/dns-knock-dynamic-ingress.md ]. image
  surfaces [ data/tasks/image-surface-addressing.md, keyword 'room' ]

## open

1. letsencr retry off-by-one : first retry 900 s, not 300 [ attempt +1
   twice in handler_enrollment_reply ]
2. srv-U refuses `taeki` through the ssh forward [ auth-keypair : user not
   authorized ] -- srv-U + srv-F cube bind 127.0.0.1:42 BY DESIGN : dial
   `ssh -L <local>:127.0.0.1:42` + `p-7-r 127.0.0.1:<local> -host <name>`
3. 10 dead letsencr modules [ listed in the acme-async task ]
4. coding : cpu fallback keeps running once the gpu is back
5. dns-01 live : zones, nameserv on srv-U + srv-F, cross-host route to the 2nd
   nameserv, inwx delegation [ user ], wildcard test
6. outer cube \ ext-cube ; p-7-r starting the ssh forward from the host record
7. later : dns knock, image surface addressing [ kitten first ]

## lessons [ see the linked memories ]

- [[route-send-buffers-timer-gets-event]] : reply handlers get ONE hash
  [ params inside ] ; add_timer ignores `delay` -- both hidden by stubs,
  found by the first live run. live-run early, stubs lie about shapes
- a reachability pass [ roots : cmd \ init \ dns providers \ external refs ]
  finds dead modules transitively ; check computed `$code{"..."}` names
- commit hook : descr lines max 55 chars, message = title + empty line +
  `- ` bullets

#,,.,,,,.,.,,,.,,,.,.,,,.,,,,,..,,,,.,,,,,.,.,..,,...,...,..,,,,,,.,,,.,.,.,,,
#4YVXPGKCNGC7YDKA4YD24EZSM4XCON5J5IFQLC7H3VCOSFAZ3BCAH4BDTNOTBQT6O5LTRFMOA5HEE
#\\\|SIBPWY5MLK5NA6TU57VKNPHMUKAOBDSVJILGQPBK4OJKOOXIVX3 \ / AMOS7 \ YOURUM ::
#\[7]4W3IFLAXFWWSGQV2F7WQWLUSYDZDSTEK7ZLHL42UZOWM25RS22AA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
