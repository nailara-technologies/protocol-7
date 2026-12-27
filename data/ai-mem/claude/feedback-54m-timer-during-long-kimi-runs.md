---
name: feedback-54m-timer-during-long-kimi-runs
description: start a 54 minute background timer beside any long kimi wait so the one hour prompt cache does not expire
metadata:
  type: feedback
---

while waiting on a kimi run or anything else that can pass an hour, start a background command that exits after 54 minutes, and restart it on each wake until the work is done. one small cached turn replaces a cache revival of about 3 dollars.

**Why:** Taeki 2026-11-08 : two kimi runs passed the hour and the cache expired, once by 3 minutes. 54 rather than 59 leaves room for system lag and network glitches.

**How to apply:** beside the [[kimi-wrapper-exit-not-done]] waiter, run in the background `perl -e 'select undef,undef,undef,3240'` [ foreground sleep is blocked ]. on each wake reply in one line and do no other work.

#,,,.,,.,,..,,,,,,.,.,..,,,..,,.,,,..,...,,.,,..,,...,...,,,,,,.,,,.,,,.,,,.,,
#FMRXHUBT5AQPAXTN6XAXHMMELQEX3ZOODMLMXXFA3HQHULAZJNQPDVBVBZGSM2JBAG6NL6VXZ4A66
#\\\|WHS2UOD7RCUZU7ETZPO3HQX43LOSVUGXC6NVFL5GEB7YSVK7IPI \ / AMOS7 \ YOURUM ::
#\[7]DMI6GQAV6LAZOJJX7AREX472V24E2TRGJ5AZQM4KLHJE7M4KSUAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
