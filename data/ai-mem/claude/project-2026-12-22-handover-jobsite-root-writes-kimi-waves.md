---
name: session-handover-jobsite-root-writes-kimi-waves
description: 2026-12-22 night : zulum jobsite loop fixed [ file.temp as root in init ], log xz containment, opencv pages, viewer thumbs + gestures + spring-back pan, font scale, history zenka, vector logo -- all pushed
metadata:
  type: project
---

landed 2026-12-22 [ all pushed to hub base, last 16bda9d477 ] :
- jobsite on zulum looped on restarts : init_code writes ran as root, base.file.temp refused the zenka's own
  dir [ owner + group check ] since the 2026-11-21 hardening. a0edb3679b prune deferred, 44aac22520 \ c1bd491e28
  file.temp accepts the zenka user's uid \ gid while euid 0 [ passed by zenka_dir.write ]. live on zulum.
  every host gets it with the next pull, zenki that failed the same way need a restart
- af1376dfc8 startup probe test [ stale, loads cube_heartbeat_set now ]
- c820144a38 opencv.pages through the zenka : frames were read through utf-8, child exit dropped
- ef53c83995 p7-log lossless xz containment [[log-loop-xz-containment]] : live, 13 lines in a window start an episode
- 725da04a5d rni chart, vault mask count from Fortuna, host-build user ed25519 key
- 1259e49295 page frames, table-cam refusal path, nameserv.zone-diff [ read only, not yet run on a real zone ], firefox policy step
- e1aff61757 viewer side panel thumbs + swipe \ pinch \ double tap, 6cb8f91d56 pan limits + spring-back [ live checked ],
  font scale [ screen height / 900 ], history zenka [ cube auth line added by me, needs cube reload config + v7-zenki reload init ]
- 16bda9d477 vector logo [ 4 kimi passes, 0.42 px mean core distance at 128 px, owner to judge the shape ]

lessons : unsigned zenka.v7 keeps v7-zenki from starting a zenka [ sign before live tests ] ; never sign while kimi runs
in the tree [ version bump grabbed its in-progress files ] ; the sign agent skips foreign files by itself.
open : standby disk upgrade design [ kimi, data/md/design/STANDBY-DISK-UPGRADE.md ], zone-diff live run, swipe \ pinch by hand,
font scale on a real laptop, history import of the real places.sqlite, other hosts pull + restarts.

related : [[kimi-tests-miss-zenka-runtime]] [[init-code-runs-before-drop-privs]]

#,,.,,,..,..,,.,.,.,.,.,,,,,,,,.,,,..,..,,,.,,..,,...,...,,,.,.,,,,,.,,,,,,,.,
#OM424RTSCHQQWO3GJ3QIV2XZTI32JLTEDYDH2V5RIBXBTPVT4DE3EZETVDQPYHV6K2HGCD5NGO2AW
#\\\|IUUZBOHDCQ47U3RBYUMFRPOJEV6JW4HGKVQDPYABVYIMDIM7NGI \ / AMOS7 \ YOURUM ::
#\[7]WV2DKZ44Y4CDLCDOPLBS5PFYKAIINRNNLLU5VJXS6BKQQR5DEUCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
