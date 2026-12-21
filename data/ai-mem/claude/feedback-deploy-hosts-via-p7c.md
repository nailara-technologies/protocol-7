---
name: deploy-hosts-via-p7c
description: deploying to the laptops works without root : ssh in, p7c v7-zenki.start_once :wait-down: pull-git, then reload only the running zenki that changed
metadata:
  type: feedback
---

2026-12-21, owner : deploy + restart work through p7c on the hosts, no root needed. one host was reached
by its address [ no ssh alias ], the other by its alias with root ssh already in place.
steps : `p7c v7-zenki.start_once :wait-down: pull-git` [ rc 0 = pulled ], then for each changed zenka
that runs : `p7c <zenka>.reload config|source|init`, cube : `p7c reload config`. a zenka process shows as
<hostname>.<zenka> in ps : list them first, never reload a stopped on-demand one.

**Why:** a reload of a stopped on-demand zenka starts it, a full restart is not needed for module changes.
**How to apply:** at session end, after the last push. related : [[remote-chain-needs-set-e]]
[[no-reload-of-stopped-ondemand-zenki]]

#,,..,...,,,.,,.,,,..,.,.,,.,,,.,,..,,.,.,.,,,..,,...,...,.,,,,,.,,..,.,.,,..,
#BCNTMNNPGUTT4IUW36J4WBSWIFHSA3Z2IRWEMNBVJHBOKXKYOKNHB6MFZDJRCO3IIAXOIG5O2I6OY
#\\\|7TRSA4T3Z34E6FJVODPVE3OS2SQQSROQ23LI6RKAFSG3AIBB7A4 \ / AMOS7 \ YOURUM ::
#\[7]WCVZORS4OIPZQ27SST67IR2PIY6UMIOQB4L3OU7DMH6QCPN3IOBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
