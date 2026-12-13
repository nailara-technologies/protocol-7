---
name: segment-queue-worker-pools
description: design 2026-12-13 : prioritized conversion segment queue for worker pools [ whisper on zulum \ yourum \ gpu in parallel ]
metadata:
  type: project
---

owner direction 2026-12-13 : a prioritized conversion segment queue for worker pools.

- episodes cut into segments at silences after speaker leveling, a few seconds of overlap, de-duplicated at stitch time
- each segment carries a priority [ live \ new first, backfill last ]
- workers register with a declared profile [ realtime factor, threads, memory bound or not ] and pull what fits : memory bound -> yourum, big models \ ram -> zulum, gpu local when idle [ gpu lease ]
- measured base : yourum 1.41x, zulum 1.02x realtime cpu-only [ large-v3-turbo int8 ] -> both together ~2.4x, a 2 h episode ~50 min
- clean segments also serve transcript summaries : edges at speaker \ topic pauses, sections [ similarity drops ] snap to segment edges, summaries per new section get coherent units

**Why:** cpu-only hosts are good enough when work is spread ; leveling first makes vad safe again [ vad dropped a quiet guest on unleveled audio ].
**How to apply:** after speaker leveling ; generic enough for other conversions [ not whisper only ]. see [[media-reference-schemes]].

#,,.,,,,,,,.,,,..,,.,,...,,..,,,,,..,,.,.,,,,,..,,...,...,...,.,.,...,...,,,,,
#65TKPQDEUPDBZZPB6HJCWH2ZGNPTSYYAN2SOMITICJWPOLOT42FVS7HOVCP3B7ENXHTY7ZMQOKGGI
#\\\|RK5UUG3QCDJC2LEGSTBZH3GIJIDRALBY7FUCDWBTD5UCF6W3D7T \ / AMOS7 \ YOURUM ::
#\[7]5ISKG34MVFLGDJCZ2K2ZSBECRPL4IPTBI4K5EG5VQXR3Z5PVZKDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
