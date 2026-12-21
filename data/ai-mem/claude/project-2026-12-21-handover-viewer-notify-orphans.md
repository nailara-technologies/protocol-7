---
name: session-handover-viewer-notify-orphans
description: 2026-12-20/21 : page turns, blue-doc size rule, viewer as image viewer [ p7-view, p7-open alt+v, current \ snapshot, panel side ], own notify icons, v7-zenki orphan fix -- all committed
metadata:
  type: project
---

landed 2026-12-20/21 [ all pushed to hub base, last cecf0d321c ] :
- table-cam.record + opencv.pages [ 110f7cccf6 ] : repeat check by tiles, weakest decides [ 0.9 ]
- blue-doc : harmonic-page-dims -policy [ closest, most checks, 2.5 mm limit ], base proportions
  1.5 slim \ 1.414 default \ 1.395 own books \ 1.357 design + wide frame, automatic by median content ratio
- viewer : p7-view [ e8ec06c970 ], viewer.current \ viewer.snapshot [ 31c280da19 : unchanged \ written \
  existing : <path> ], shift+i panel side + bin/p7-open + cfg/p7-open.handlers + openbox alt+v [ 834e8cb1d6 ]
- notify : own icons data/gfx/icons/notify [ bin/dev/gfx/notify-icons.py ], dunst font 21, symbol right,
  category voice -> avatar left, notify.loves in source_zenka aliases [ shows < unix-taeki > ]
- v7-zenki [ cecf0d321c, live on the main laptop ] : process tree ended with its zenka, orphans [ ppid in
  orphan.cfg reaper_pids, default 1 ] ended after 13 min, identity per start time, act = no to observe only
- xsel + xclip in the X11-Desktop profile

open : test-v7-zenki-startup-probe.pl fails at HEAD [ undefined sub, instance_verification line 17 ],
viewer panel shows sum = path + detail-kinds 0, cat photo render, page-turn trial with a real book,
thumbnails + gestures [ like the web-browser 3d visualization ], other hosts pull + v7-zenki reload.
kimi 7d limit hit 2026-12-21, resets ~2026-12-24. notes : ~/.n/private-notes/after-reset-queue-2026-12-19-handover-2.md

related : [[kimi-tests-miss-zenka-runtime]] [[never-sign-lua-or-foreign-syntax-files]]

#,,,.,.,.,.,,,,.,,,,.,.,,,,,.,..,,..,,,..,.,.,..,,...,..,,,,.,.,,,.,,,...,..,,
#JCU2UIG6SXTJ4BL44WLLUXAFTZGNWX5DMDSBL27PFY2UR7NF4TH4MDT26SXUQJF4GPHKP7CWDBSHW
#\\\|TUNKHNCKAZPPK5LMZUVVWB4EELLJY35Y3GRBEOGTM4OD46UQQXP \ / AMOS7 \ YOURUM ::
#\[7]B4AAZMHQIM7PFFKE3MDUN3S56LBTONTMSYNASMZU47PQC2O3MMDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
