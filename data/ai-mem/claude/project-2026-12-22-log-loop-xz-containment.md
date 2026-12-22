---
name: log-loop-xz-containment
description: fast logging protection = lossless xz containment of repeating log output, never a plain rate limit [ owner 2026-12-22 ]
metadata:
  type: project
---

idea from the zulum jobsite restart loop 2026-12-22 [ init failed before its log opened, so no disk filled -- luck ] :
fast repeating log output goes into automatic xz-compressed containment instead of the plain log.

**Why:** a rate limit loses data. xz of a loop grows far below linear and stays lossless.
**How to apply:** no throttling \ dropping of log lines ; only if a real loop detection fires may anything
beyond compression act : it may compact the stream [ a repeat count over a
pattern ], but the log channel stays high bandwidth -- a throttled channel fills the zenka's send
buffer into a rollover, which is the data loss we avoid. kimi-sized brief once the jobsite fix is live. related [[slow-answer-is-not-absence]]

#,,..,.,,,,..,,..,..,,..,,,,,,...,,.,,.,.,,.,,..,,...,...,...,,,,,,..,.,.,,,,,
#E5TZEXHSCIXAK5CFC2PAHTCYY6BORWQ2GEEREOF5ZCE2WT4G532DMQPISFZJCEBJ4WOLSLZDVVANU
#\\\|DQU3K5ORL3A4LZVDFLTXUAJCDWWLWEDYPHX2WDPNYF62VZG43C2 \ / AMOS7 \ YOURUM ::
#\[7]UBXQ2DSG2FKGFAEW67FPCYNPYYQXR2VHXEZFV6GUQDEDULRK4QBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
