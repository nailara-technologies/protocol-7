---
name: throttle-bulk-transfers-from-wsl
description: any bulk transfer from or to the WSL host over its usb wlan needs a rate limit [ 4 MB/s at most ] or a cable, else windows crashes hard
metadata:
  type: feedback
---

Every larger transfer on the WSL host gets a limit : `rsync --bwlimit=4M`, n7fs `-bwlimit 4M`,
`scp -l`, curl `--limit-rate`. Without one only over a cable.

**Why:** 2026-12-30 an unthrottled rsync of the renders to azurum [ ~12 MB/s for minutes ] ended in
a windows bugcheck. windows log : 0x1e with 0xc0000094 [ division by zero ], "possibly related
driver : tcpip.sys". the same code and the same address ending [ ..c0ba ] on 2026-11-10 [ twice ],
2026-11-14 and 2026-12-13, the november ones during n7fs pushes. the limit was known in the n7fs
notes only, so a plain rsync forgot it. the stick's windows driver is from 2016.

**How to apply:** before a transfer above some 100 MB look which link it takes. warning sign before
the crash : ssh "message authentication code incorrect". a background copy is done only when names,
sizes and a content sample match, not when the job says 0. /tmp [ scratchpad ] is lost in a crash.
Related : [[durable-scratch-in-data-scratchpad]], [[data-order-redundancy-first]].

Cable, Taeki 2026-12-30 : a cable alone led to port oscillations [ link up \ down ], it needs the
switch set up first. The render copy to azurum:/data/disk/renders waits at 4023 of 113947 files,
databases + videos are complete ; resume with rsync -a --partial, never without a limit or the switch.

#,,.,,,,,,,,.,,.,,,,,,,.,,,,.,.,.,,..,,,,,..,,..,,...,...,..,,...,,,.,.,.,...,
#63VBCYFTL7LV4K4H6VYEJSSTLQEDSLXVPLI66AOS5R4UCWWN2LRLVCMO54ZZGJRKGDQHITY7CKMHI
#\\\|QPYULE57KMJFHMXS2WJLQZ5SI6MUD4FYSR2MMZPP55QWNLZFGVJ \ / AMOS7 \ YOURUM ::
#\[7]57OAP7OVFJB2D7OLTAVBCTTG46O5MMH2MPLVDKB5TYR5VENUH6BA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
