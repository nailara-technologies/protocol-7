---
name: cube-x11-display-registry
description: Taeki direction 2026-12-25 : generic, context-aware X-11 display management for zenki, cube keeps a displays sub-hash tied to zenka sessions
metadata:
  type: project
---

Taeki 2026-12-25, on viewer `-display` [ brief 66 ] : the viewer only accepts xvfb displays of the X-11 zenka or of its own user, because cube does not pass the caller's name to the target zenka. that rule stays for now.

the wanted direction : a generic X-11 display management for zenki, context aware. cube keeps a sub-hash of displays bound to zenka sessions [ who owns \ may draw on which display ], so other zenki can push results into a view when desired, without a per-zenka uid check.

**Why:** zenki should be able to update a view with their results ; a per-caller uid rule in each zenka does not scale and cube already knows the sessions.
**How to apply:** rights stay out of the viewer [ Taeki agreed ] : viewer.display.access is a stopgap, shrink it to a reachability probe once the cube registry decides. do not widen it by hand ; when display work comes up [ p7-vscr, viewer, X-11 xvfb ], build toward the cube display registry. related : [[prompt-template-trees]]

Taeki 2026-12-25 later : permissions as dot separated grant names [ e.g. display.draw.<id>, display.grab.<id>, display.input.<id> ], given to a zenka permanently [ config ] or dynamically [ granted at runtime, for a session ]. later versions may authorize \ authenticate grants with signatures. open : which displays count [ xvfb only \ real desktop \ remote over links ], lifetime of a display vs its session, what "context aware" covers.

## Taeki decision 2026-12-25 22:0x : no check in the router
- kimi's first version checked display args in base.handler.command.route_to_target : REJECTED. zenki that never use a display must pay nothing [ no per-command parsing \ regex on the hot path ]
- cube keeps registry + grants + lifetime, answers `display-check <session> <grant>`
- the zenka DOING the display action asks, through one shared helper [ base.display.allowed ], cached per session + grant, invalidated on session end \ revoke : viewer, X-11, screenshot

#,,..,,,.,,..,.,,,..,,,,,,,.,,,..,..,,,,,,.,,,..,,...,...,..,,,,.,.,.,,,.,,,.,
#DSGME4A2SG47KWQNST6XATGYY5ZJMUDGF56NOXMTEH2KUHAJX5LFKST2EIXEUT4ZWPJTWFIZWLMBA
#\\\|TLDYKER2ZR42OPR6XJI5SZNFT4DK7EIMMRZCVMPSK3IEF5ZJLOY \ / AMOS7 \ YOURUM ::
#\[7]P3UNOSTJTQKCCNVX3QRYRUDARJBJLGXDXUH7LE3LQX5SIHPZ3QAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
