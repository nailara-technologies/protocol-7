---
name: session-handover-rolling-sessions-reload-grace-n7fs-304
description: 2026-12-04 : rolling web sessions, n7fs complete holders, events refused cursor, reload grace [ announce DISABLED, reply lost ], open : resilience batch, n7fs 304 tier-A gap
metadata:
  type: project
---

## landed 2026-12-04 [ all pushed to hub base ]

- f18f53f853 n7fs drill -from holder names, no signal on usage error ; viewer
  shift+B background tag ; X-11 background sets \ context layers \ rescue cache
- d9ebc998cf web auth rolling ui sessions : lease 26 h [ 93600 ], idle \ max-age
  opt-in [ 0 = off ], tombstone per rotated token, reuse after the 30 s overlap
  revokes the chain [ 401 session_reused ] ; jobsite countdown only last 15 min.
  NOT deployed : reload web \ httpd \ httpsd on the jobsite host + page reload
- b87c2b90cf n7fs holder add -complete : a complete holder takes every node it
  accepts, drain never drops them. yourum + zulum re-registered
  `-categories rescue -complete` [ owner ran it ]
- 99f5db973f events : a refused remote record moves the cursor + is remembered
  [ old placement.complete re-refused on every pull at level 0 ]
- 3727814d23 v7-zenki.reloading start|done [ cube source_zenka_sid alias ],
  heartbeat timeout waits during an announced reload [ reload_grace_secs 233 ],
  first heartbeat answer > 3 s after start ends it, done then answers
  'heartbeat seen' ; 128 whitelists regenerated AND signed [ load-early files
  are signed files : put them in the sign run, not only git add ]
- 868e527e40 base.reload.announce DISABLED [ base.reload.announce_enabled ] :
  live test -- the reload ran, but the deferred reply to p7c never arrived and
  v7's answer came back as 'FALSE-reply to unknown route id' : the reload
  empties the route history \ reply meta. events restarted on the hotfix.

## open, next session

1. reload announce rebuild : keep the reply route [ base.cmd_reply meta +
   route history ] across the reload, or send the notice synchronously before
   the blocking reload. test with two reloads of one zenka [ the first still
   runs the old code ].
2. resilience batch [ owner agreed ] -- render load at 480p video showed :
   - models.gpu_lease.handler.tick : holder expires after 45 s [ timeout 45,
     renew every 15 s ] while invoke-web is stalled by load. expire only when a
     claimant waits, else keep holder + log level 2 ; pressure grace like v7
   - invoke-web emptied the model cache after that expiry with no coding task :
     unload only for a real claimant
   - X-11 nvidia-smi throttle 'Unknown Error' : level 2, one retry
     [ base.interval.next ], level 0 only on the second failure
   - v7-zenki killed opencv after 3 heartbeat timeouts under load [ not a
     reload ] : count absence only after a minimum silence, pressure grace
3. n7fs 304 tier-A contents : seal-recover -list : yourum AND zulum both
   rescue-W520-tierA 104245 of 104549. 9211 missing paths
   [ ~/w520-missing.txt on azurum ] = 7922 empty files + 1285 small shared
   files [ git hook samples, man pages ] + 4 absent at source. placement says
   'rescue target 3 : 256243 nodes at 2' : every node placement KNOWS is on
   both -- so the 304 manifest addresses are probably not nodes on disk
   JXO355A [ /data/N7FS/JXO355A on azurum ] at all : seal \ import side.
   local `n7fs restore JXO355A rescue-W520-tierA <dir> -dry-run` was still
   running [ log ~/w520-local-dry.l ]. place for home-packed [ 154199, 3rd
   copy ] waits until this is clear. the Intel 240G wipe waits too.
   n7fs drill has no -partial [ the refusal text suggests it : fix ].

## also noted

- RESOLVED 2026-12-07 [ owner tested the login, codes arrive again ] :
  kimi.ai : SMS login codes did not arrive, google login is a different
  free account ; terminal kimi still logged in. the credentials backup
  was removed 2026-12-07 on the owner's word. owner prefers
  the old weekly-quota plan over the new monthly cap
- stale keep-alive messages came from an open.wait item of this session :
  cleared with `p7c coding.session-open ... kind=wait id=<job> clear=1`
- an azurum root tmux server [ from 11-23 ] hosts the owner's 'tierB'
  terminal : never kill that server

#,,,.,..,,,.,,.,,,,,.,.,.,,.,,.,.,,..,,,,,.,,,..,,...,...,.,,,.,,,,,.,,,.,...,
#ST4R6CN7XISIFWRANDHLLUUZH2N7UFLLWKXQ5HLERTWMTKO3ZAFOYJVORBP2WYJ6C7TVRYE776LAW
#\\\|AZFVGXHS2C6M26E4GAIQR3BQZISH5DOPW56HXYGEABJIH2MWVR3 \ / AMOS7 \ YOURUM ::
#\[7]GWTTMZMNT3AVDIMA6O3FTLFVVAJICGHSCMCB76EDH7LGQLVNB4DY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
