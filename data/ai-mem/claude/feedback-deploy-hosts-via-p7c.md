---
name: deploy-hosts-via-p7c
description: deploying to the laptops works without root : ssh in, p7c v7-zenki.start_once :wait-down: pull-git, then reload only the running zenki that changed
metadata:
  type: feedback
---

2026-12-21, Taeki : deploy + restart work through p7c on the hosts, no root needed. one host was reached
by its address [ no ssh alias ], the other by its alias with root ssh already in place.
steps : `p7c v7-zenki.start_once :wait-down: pull-git` [ rc 0 = pulled ], then for each changed zenka
that runs : `p7c <zenka>.reload config|source|init`, cube : `p7c reload config`. a zenka process shows as
<hostname>.<zenka> in ps : list them first, never reload a stopped on-demand one.

**Why:** a reload of a stopped on-demand zenka starts it, a full restart is not needed for module changes.
**How to apply:** at session end, after the last push. related : [[remote-chain-needs-set-e]]
[[no-reload-of-stopped-ondemand-zenki]]

#,,..,,,,,,,.,,,,,.,.,,.,,,.,,.,.,.,,,,.,,.,,,..,,...,...,,..,.,.,.,,,..,,,.,,
#EXLAYQXJQABIVTUIOE4UNT54IFXSQVISYEIWBPUPOHJK6OYKMVDP6OXHHKNPZEX55SRIG7PUEJCQS
#\\\|EH2GH4AOU23QZMOF33RK6I6LJC3ZAUVSK6QE2CRQHQRURKMSNV6 \ / AMOS7 \ YOURUM ::
#\[7]R6D7DL5R35IAZTFWVYJ3IPXZXXROH7AOIJYFW4V2XX5N4CONDIBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
