---
name: remote-hosts-update-at-session-end
description: remote servers get updated [ pull + restart ] at session end or when a new feature is needed there, not after each commit
metadata:
  type: feedback
---

Taeki 2026-12-12 : update the remote hosts at the end of the session or whenever a feature is needed there -- not per commit. pushing to hub stays immediate [[push-base-freely]].

**Why:** a remote restart per commit adds churn for no gain.
**How to apply:** collect commits, deploy once with the pull + restart chain [[remote-chain-needs-set-e]] at session end \ on demand.

#,,,.,,..,.,,,,.,,,.,,,..,,..,,,,,..,,...,...,..,,...,...,.,.,,..,..,,.,.,...,
#5VTIBBT23DYATOOETDLTR6QPPDA2KPQBBYET7IKJLTWQ3ZXACO25G6O77FRSGUPTQVARSNC67PTC2
#\\\|QAHPZDS3ZWDXXZ67QUZW6J4F46GJBTKMYGRHGOSBPLKAGVT5S2D \ / AMOS7 \ YOURUM ::
#\[7]GOGN4QOYJAFUKEBH5T3V6BLABF6E6NYMUJBD2XBPCB6S7BU3LUBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
