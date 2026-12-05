---
name: reference-v7-zenki-log-buffer-and-console
description: v7-zenki live log : /dev/shm/.7/STDOUT/NIW7OAQ [ readable ] or `p7c v7-zenki.show-buffer zenka` ; /var/log files split by hostname
metadata:
  type: reference
---

v7-zenki's live output [ restarts, status transitions, heartbeat timeouts, stalls ] :

- `/dev/shm/.7/STDOUT/NIW7OAQ` -- stdout console, the full context [ protocol-7:taeki 0640, readable from the taeki shell ; owner 2026-12-05 ]
- `p7c v7-zenki.show-buffer zenka` -- in-memory ring buffer, ~2k lines [ `v7-zenki.list buffers` lists buffers ]

/var/log/protocol-7 holds both `darksun-11.*` and `DESKTOP-FP4OP26.*` files : the hostname changed across a host reboot, so a file under one name can look stale while writing continues under the other. check both names before calling a log dead.

a cube error cascades restarts of every dependent zenka : see commit b16512baeb [ dependency cascade = unplanned, keeps children + pid files ].

#,,.,,.,,,,,.,...,...,.,,,,..,...,,.,,,,.,..,,..,,...,...,.,,,.,.,,.,,,..,...,
#DOAI7DCGLEHXGK3HGPZ5PLZGZP4YP6ATJL7BEI4HVLX3O5332ZGCIHRUNKV5G245QWUZS5SZ7ZBOU
#\\\|PP3SR7AUIHYQ6L6EPBJUUAZLIV74IJWPPN6MYWOTMUDCA6KBBCW \ / AMOS7 \ YOURUM ::
#\[7]OKGRFFG3HPSZZNMIRAWQN7HFM4J5JWAEQMAED5A7N7VAQ2GMTWBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
