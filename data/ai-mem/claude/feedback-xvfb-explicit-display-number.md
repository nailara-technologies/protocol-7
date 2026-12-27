---
name: xvfb-explicit-display-number
description: never start Xvfb \ an X server without an explicit checked display number : -displayfd alone took :0 and unlinked WSLg's X0 [ 2026-12-25 ]
metadata:
  type: feedback
---

2026-12-25 : mpv.grab.start_xvfb ran `Xvfb -displayfd N` with no number. Xvfb took :0 despite WSLg's live /tmp/.X0-lock, replaced /tmp/.X11-unix/X0 and unlinked it on exit -- WSLg :0 dead until `wsl --shutdown`. fixed 8e661a3dfa [ explicit number 20000-39999, skip sockets \ locks \ listeners ].

**Why:** X-11.chk.early-priv-drop remounts WSLg's ro socket dir rw [ needed for nested xvfb path sockets ], so any uid-1000 X server can unlink X0. a lock file is no protection.
**How to apply:** every X server start [ zenka code, tests, harnesses ] passes an explicit, checked display number. tests \ harnesses that start Xvfb must stop it [ an orphan Xvfb :4791 from a run-76 harness lived 5 h ]. on WSLg never advise `umount /tmp/.X11-unix` : that layer is WSL's wslg.service bind over systemd tmp.mount.

#,,,,,,.,,,..,..,,,,,,,.,,.,,,.,,,,,.,.,.,,,,,..,,...,...,..,,.,,,,.,,..,,,.,,
#LQPEWD7ZZL7Q7M5TSVQ4QJADAYQLL4AULEUVYQIISGT2JAXA2WC55BEJ73A7DJ4ESVV73L2DXYSL2
#\\\|7D3NP54JDT22CZNFOHGLTESWJUVGT5S5B3GHUME4MSH774ZSBOZ \ / AMOS7 \ YOURUM ::
#\[7]V7XY6GJWZ74K4XYINZMTKUAOYQM4AGO4VETAJKLDSNABXB7HFICA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
