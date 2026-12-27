---
name: segment-queue-worker-pools
description: design 2026-12-13 : prioritized conversion segment queue for worker pools [ whisper on zulum \ yourum \ gpu in parallel ]
metadata:
  type: project
---

Taeki direction 2026-12-13 : a prioritized conversion segment queue for worker pools.

- episodes cut into segments at silences after speaker leveling, a few seconds of overlap, de-duplicated at stitch time
- each segment carries a priority [ live \ new first, backfill last ]
- workers register with a declared profile [ realtime factor, threads, memory bound or not ] and pull what fits : memory bound -> yourum, big models \ ram -> zulum, gpu local when idle [ gpu lease ]
- measured base : yourum 1.41x, zulum 1.02x realtime cpu-only [ large-v3-turbo int8 ] -> both together ~2.4x, a 2 h episode ~50 min
- clean segments also serve transcript summaries : edges at speaker \ topic pauses, sections [ similarity drops ] snap to segment edges, summaries per new section get coherent units

**Why:** cpu-only hosts are good enough when work is spread ; leveling first makes vad safe again [ vad dropped a quiet guest on unleveled audio ].
**How to apply:** after speaker leveling ; generic enough for other conversions [ not whisper only ]. see [[media-reference-schemes]].

#,,.,,...,,,,,,..,...,,,,,,.,,,,.,,,,,,,,,,..,..,,...,...,..,,.,.,,.,,,..,...,
#KHKYGN4MH4EVT64OETH74FNMSPNRA7M7TS6SDOJGO3KK23V53FIWI6X7CVN243WNPNO52PY3KHRAI
#\\\|P3NYH6MMXN7VF2ZMVK2GAQZTISWGO7D2WPMZHIQFDOVYUCYHR6H \ / AMOS7 \ YOURUM ::
#\[7]635BWB4M5O57TE7AHNWAMNWG4KXDQABUGC3D4RWB6YKGVWSZTOCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
