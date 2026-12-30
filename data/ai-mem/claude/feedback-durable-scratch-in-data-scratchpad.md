---
name: durable-scratch-in-data-scratchpad
description: the session scratchpad in /tmp is wiped by every reboot : anything to keep [ the brief rules block, path lists ] goes to data/scratchpad/
metadata:
  type: feedback
---

the brief rules block lived only in /tmp/claude-1000/s/<id>/scratchpad/rules.md and was lost on reboots [ again 2026-12-29 ], Taeki : "that keeps happening".

**Why:** /tmp is tmpfs-like here, a symlink from it would be wiped with it.
**How to apply:** rules block = data/scratchpad/ready-tasks/rules.md [ append it to each brief from there ] ; durable notes \ path lists of a session in data/scratchpad/claude/ ; the /tmp scratchpad only for throwaway output. related [[ready-task-stack-for-early-resets]].

2026-12-30 : the session scratchpad itself is durable now. the claude zenka links empty
`/tmp/claude-<uid>/s/<id>/scratchpad` dirs to `/var/protocol-7/workbench/claude/00000/scratch/<id>`
when a session registers. at a session start check `ls -ld <scratchpad>` : no link and files in it
-> `bin/dev/scratch-link <scratchpad>`. after a crash the files of older ids are in that shelf.
files above 13 MB stay on the host, secrets do not belong there [ it is mirrored ].

#,,,,,...,..,,.,.,,,.,.,,,,.,,,,,,,,,,...,,,,,..,,...,...,.,,,.,.,..,,..,,,..,
#MZWMD3JOTQ6RACBXXZS2CVH4LG7B2LVUP76OZEGWMCPIB3TGX2VYIHITE4TQLQQN6LISKVYDTC4LQ
#\\\|62HU52PJ4QZHKCA5RFR4G6SH3PVXISCIA7BPLJPDERD52AIJSUL \ / AMOS7 \ YOURUM ::
#\[7]QOGERTZAETC42TSZC7G7N5LK73TRF7UK6T2CPXNI64AZTMMSS6DQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
