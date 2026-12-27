---
name: project-2026-10-29-thermal-aware-local-worker
description: DESIGN 2026-10-29 : local gpu stays in the worker pool, gated by gpu temp [ relative to idle baseline, hysteresis ], memory pressure, idle start, day \ night windows, outdoor temp amplifier -- all ranges configurable, refinements = defaults
metadata:
  type: project
---

design : `data/md/design/THERMAL-AWARE-LOCAL-WORKER.md` [ not built yet ].

- heating here is off 22:00-06:00 [ at 06:00 it comes on full until the
  thermostat regulates ] : night gpu heat is WANTED ; a
  night profile looser than day is intended, not a mistake.
- outdoor temp [ `weather.temp`, NOT the stub `weather.current` ]
  amplifies night offsets only ; hard ceiling + memory marks never move.
- 2026-10-29 host freeze had memory pressure too -> memory is its own gate.
- reuse the cold-queue gate [ task.handler.cold-queue-sweep ] + coding
  stretch curve ; the two gpu_temp_update handlers are near-copies ->
  one shared `thermal.*` module first.
- Taeki : configurable ranges = the flexibility wanted ; profiles optional.

related : [[project-2026-10-29-session-handover-jobsite-live-updates]]

#,,.,,...,.,,,,,,,,,,,..,,..,,,..,,,,,,,.,,,.,..,,...,...,...,,,.,,.,,,.,,,,,,
#WQSKE4MZMGYNBZA2XNDNOQFSY2PKXX2PTBVX3M7GDRKC4TK3E2ULMX7ZHANTGWAU3ABTMEW6LZ5TC
#\\\|VHGKAGWOQP3DLESYQBEEGRUREDGPNRDWQXUW2RFONCKHBVX47JQ \ / AMOS7 \ YOURUM ::
#\[7]FCL4WVGAY27BC7KTY35FGVOLCQRHJ4KHIPIUQMSCR3SVRPW6DABA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
