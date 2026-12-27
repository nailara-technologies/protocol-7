---
name: log-loop-xz-containment
description: fast logging protection = lossless xz containment of repeating log output, never a plain rate limit [ Taeki 2026-12-22 ]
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

#,,,.,,.,,,,,,,,,,.,,,,.,,,,,,.,.,,.,,,..,..,,..,,...,..,,..,,,,,,,..,,.,,.,.,
#64VCT5PNTMBPJJCYWHVOKHGATBIMPISXOMQTAA26UORZOIXI24H7XDTYMD3TU4ZW5DEDMQWFYRB7A
#\\\|O6LEQJ3Q4H2TNTJ4DGUH4C67UB7XL2XH3RHTIAYV57GLAWDCMQS \ / AMOS7 \ YOURUM ::
#\[7]4WPC5C6T3IOP36SJJ4BZVMAGQPPJWOEOSQC2KG53IWIHPKYP3KAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
