---
name: combined-console-stdout
description: the combined console of all zenki is /dev/shm/.7/STDOUT/<cube-id> -- read it when debugging new or failing zenki
metadata:
  type: reference
---

All zenki write their console output into one combined stream : `/dev/shm/.7/STDOUT/<cube-id>` [ on this WSL host
2026-12-29 : `/dev/shm/.7/STDOUT/NIW7OAQ`, the same id as the cube unix socket `/var/run/.7/UNIX/NIW7OAQ` ].

**Why:** Taeki 2026-12-29 : it helps with debugging new zenki especially -- start-up errors, compile failures and
early dies show there even when the zenka's own log stays empty [ the log path is not up yet ].
**How to apply:** a new or freshly restarted zenka that does not answer, or a start that seems to do nothing : tail
that file first, before guessing from the zenka log. the id differs per host : take it from `ls /dev/shm/.7/STDOUT/`.

#,,.,,..,,,,.,...,...,..,,,..,...,,.,,,..,,,.,..,,...,...,..,,,.,,,,,,,,.,,,.,
#PXVL62O6WVAFYMQGRDESU5P7FFTFJTNXBCFHI4C4GUYNHGFF7V4BBGX6QBPRLQKEFC72S4ZFTGCXE
#\\\|PVWJ7PKL5F6EPGEFHFBJJ36ALHKVMHJGO6U7TPAC3F6ISX2QC5N \ / AMOS7 \ YOURUM ::
#\[7]XFYUFYGSZKNHVI6CO3QUID5JLE3OP7NCSW3GYZOC5VNBXEIPRQAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
