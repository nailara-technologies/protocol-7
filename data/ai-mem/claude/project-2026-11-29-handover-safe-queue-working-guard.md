---
name: session-handover-safe-queue-working-guard
description: 2026-11-29 handover -- safe action queue, <zenka>.working, memory guard picks the cause, invoke-web reinit \ stall \ v7-hold fixes, reload loads new plugins, n7fs batch memory fixed ; servers pulled 1a1430e36d, partly reloaded
metadata:
  type: project
---

state is in git [ base, last d9e8fb9e6b, all pushed ]. continues
[[session-handover-invoke-v7-queue-tools]] [ 2026-11-28 ].

## landed [ local host live, servers pulled -- see deploy below ]

- 7cf62d7fd3 reset notices desktop only [ a session message woke the session, every
  window ended 'used' ] ; 499db3fbd5 no keep-alive below 97K context
  [ claude.context-size, 0 after a compaction ]
- 63c2def758 n7fs holder batch uploads bounded [ 768 MiB batch : 2.68 GB -> 0.58 GB ;
  45 of 47 tests pass, retain + tree fail the same on unchanged code ] ; safe action
  queue : events gate safe:<scope>, coding.safe-check, coding.queue-action ;
  invoke-web api timeout 89 s
- f829c70645 + 6c2c26b739 `<zenka>.working` [ idle \ working : .. \ unknown ] in base,
  in all 104 command lists ; invoke-web + jobsite report work ; safe-check asks it first
- c752794757 memory guard : fastest grower first, working \ lease holders last resort,
  owner asked first, one pending kill per pid ; pid-instance matches adopted children ;
  invoke-web restarts its backend after an unplanned end
- 751c151909 invoke-web : init_code skips the orphan check on reinit [ it deleted the
  RUNNING backend's pid file -> 02:06 restart adopted nothing, v7-zenki killed the
  render ] ; queue_watch one atomic update [ per-item updates in an open transaction
  stalled the zenka, renewals starved, lease expired ] ; renewal watchdog + reasons ;
  v7 holds write 'waiting' [ 'held' broke the ui ]
- 2d2ef4d4f8 reload plugins loads new ones ; changed start commands -> 'restart needed' ;
  events notifies once per missing action type ; usage report one line

## later 2026-11-29 [ live on the local host and all four servers ]

- 935923f10a handover_reply copies $1 before base.logs [ UNDEF LOG MSG ] ; cache-keepalive
  .start arms on system.callbacks.initialized [ send.local dropped it before the cube link ]
- 4646075ff8 plugin reload line : `[ N new ]` only when new, counts on error
  [[feedback-status-lines-fast-reading]]
- 5e1e9b9171 + 53280b4772 stall rule, the missing half of claim-lease task 5 : v7-zenki grace
  = base + measured lateness [ cap 34 s ], a late grace defers again, up to 7, log
  `[ grace : N sec : n of 7 ]` ; models lease tick moves touched \ handover start by its
  lateness. evidence : 53 late firings 2..85 s. watch the next render : grace lines, no
  restart. open : the pressure branch out of heartbeat_response_timeout

## open

- SUGGESTED FIRST [ owner 2026-11-29 ] : reclaim /mnt/c/Users/User/Invoke [ outputs 68.3 GiB,
  models 70.1 GiB ] -- bin/bmw-manifest per tree [ -o elsewhere, sources read-only, runs in
  the background for hours ] + a new `--compare a.bmw b.bmw` [ by checksum, not path :
  duplicates, only-in-a with sizes and totals ; add a size column, old manifests stay
  readable ] against v7's images folder and the model dirs. unique outputs -> import into
  v7, unique models -> install in place or move ; owner decides from the lists, nothing
  deleted before. the old ~/.invokeai + ~/.invokeai-qwen21 stay until the model placement
  [ data/tasks/invoke-web-model-placement.md ] : v7 links 221 + 16 models into them

- DEPLOYED 2026-11-29 : yourum zulum delta atom pulled to 1a1430e36d [ heads checked over
  ssh ] ; reloaded source : v7-zenki, events [ + plugins ] everywhere, models + coding on
  yourum zulum [ not running on delta atom ]. the rest [ <zenka>.working in all command
  lists, memory guard, safe queue, n7fs batch, invoke-web ] waits for each zenka's reload
  or a Protocol-7 restart -- owner decides when. remote safe:host@<alias> not built
- why invoke-web stopped answering at 02:06 -- unproven ; next time sample it live
  [ gdb ] before any restart ; the watchdog now logs renewal stops
- v7-zenki ends an unclaimed kept child after 120 s even mid-render -- consider a
  working check \ longer grace
- task notes : session-activity-statistics, coding-policy-store-and-safe-queue
  [ remote hosts, task registration with task_register auto ], invoke-web-batch-ranges-
  and-profiles [ base.curve.eval ranges, lora profiles warn ], reload-plugins done
- nailara logo : data/gfx/nailara/iterations/ v14 + fits [ spokes = main ring, mask at
  phi, inner 0.42 \ 22.5 ; candidate values 23 11.5 42 22.5 ] -> browser zenka loop on xvfb
- ' ; ' joins still in safe-check reasons \ keep-alive text [ change when touched ]

## budget at handover

claude 7d 31 % left [ 74 h ], kimi 7d 40 % left -- kimi used 3 windows' share tonight :
small or no kimi runs for a while ; large contexts cost : start fresh sessions for new work.

#,,,,,,,.,,,.,,,.,,,.,.,,,..,,.,,,,..,,..,.,,,..,,...,...,,..,,,.,..,,,,,,.,,,
#HFOZUF6JAXZAS4IRDE2ZB6UBZH4Q43KKGEF5LR7P2AMZCH37AZALE22ABTFWBPNGHXBGPCVPCAVLA
#\\\|GBM46YT7C7MXB2MJKTNH7YO5SVWF6DFMUUNHRS6VWCR5YREWZGO \ / AMOS7 \ YOURUM ::
#\[7]QUOBSKONU2FJNCDQMWKHHDODJMQZER4P5ZVECFLR74CRYIYFUQBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
