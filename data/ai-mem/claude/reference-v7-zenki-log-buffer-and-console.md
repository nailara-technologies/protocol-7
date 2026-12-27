---
name: reference-v7-zenki-log-buffer-and-console
description: v7-zenki live log : /dev/shm/.7/STDOUT/NIW7OAQ [ readable ] or `p7c v7-zenki.show-buffer zenka` ; /var/log files split by hostname
metadata:
  type: reference
---

v7-zenki's live output [ restarts, status transitions, heartbeat timeouts, stalls ] :

- `/dev/shm/.7/STDOUT/NIW7OAQ` -- stdout console, the full context [ protocol-7:taeki 0640, readable from the taeki shell ; Taeki 2026-12-05 ]
- `p7c v7-zenki.show-buffer zenka` -- in-memory ring buffer, ~2k lines [ `v7-zenki.list buffers` lists buffers ]

/var/log/protocol-7 holds both `darksun-11.*` and `DESKTOP-FP4OP26.*` files : the hostname changed across a host reboot, so a file under one name can look stale while writing continues under the other. check both names before calling a log dead.

a cube error cascades restarts of every dependent zenka : see commit b16512baeb [ dependency cascade = unplanned, keeps children + pid files ].

#,,,.,,,,,..,,.,.,..,,,,,,...,,.,,,,.,.,,,..,,..,,...,...,,,,,,.,,.,.,,.,,..,,
#H3HPPBQNBUBHRI2UQDH5B3WZKCBXTKBBUEO5A7YH6FQIAW4WTC2OFPZEFTNJVFETIER24S45EALRK
#\\\|CJY6S6P3DFED3NUCXW3MMJSWMODQBPYYABL77D43ZR74DJBF5HI \ / AMOS7 \ YOURUM ::
#\[7]4WRD2BQB2NE5GAVV2RXXD6O6TIDUP5YR36BPZ4UZLQHBXHAGBQBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
