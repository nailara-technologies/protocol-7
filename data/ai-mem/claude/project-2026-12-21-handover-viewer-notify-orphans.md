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

later the same day : record fixes [ df fallback feb4e13708, timer interval dfd3e4d2f7 ], page rules
[ 885990c1ee : still stretch without page edge skipped, pick < median/3 sharpness dropped ] -- real
recording book-test-2 [ 5 sheets, one turned ] : 6 pages, 4 rejected, 0 repeats. deployed to ashau
[ p7c pull-git + v7-zenki reload, no root ] and azurum.
open first : opencv.pages through the zenka : child leaves pages/ empty [ 0700 ] and its log lines never
arrive -- python part alone is right. azurum opencv deps [ PDL::OpenCV cpan fails ], table-cam.record keeps
a refused name. owner ideas for kimi : 2d grid alignment check, smallest rect when a paper stack is tidied.
open : test-v7-zenki-startup-probe.pl fails at HEAD [ undefined sub, instance_verification line 17 ],
viewer panel shows sum = path + detail-kinds 0, cat photo render, page-turn trial with a real book,
thumbnails + gestures [ like the web-browser 3d visualization ], other hosts pull + v7-zenki reload.
kimi 7d limit hit 2026-12-21, resets ~2026-12-24. notes : ~/.n/private-notes/after-reset-queue-2026-12-19-handover-2.md

related : [[kimi-tests-miss-zenka-runtime]] [[never-sign-lua-or-foreign-syntax-files]]

#,,,.,..,,,,,,.,,,.,,,.,,,,,,,,.,,,..,.,,,.,,,..,,...,...,,,.,,,,,,,.,,,.,.,,,
#UAFG6MTIR7PUSFHMTDEGWXSFM6FO5NRESBDPUFHX4BPJQBPDEYG573JBU4OTPXQ3YHQFYAU43IU2Y
#\\\|IU7ZRUBQUVALSALT35ECLDWF25RKQWSNJ3ORVKUWMBWHA7WOOOU \ / AMOS7 \ YOURUM ::
#\[7]VHCYEFT2P7R74YZZROT7NABP5TQMSFDTLBMEPFMRJ27EYD4TVGAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
