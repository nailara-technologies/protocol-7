---
name: new-zenka-known-by-reload-init
description: a new start.cfg is known to v7-zenki at once with `v7-zenki.reload init`, no restart and no waiting for its scan
metadata:
  type: feedback
---

a zenka that got a `start.cfg` while v7-zenki runs answers `no such zenka in setup`.
`reload config` is not enough. `p7c "v7-zenki.reload init"` makes it known at once.
without it the own scan of v7-zenki finds it, up to 14 minutes later.

**Why:** Taeki 2027-01-02, I had been waiting in a loop for the scan.
**How to apply:** after adding or deploying a new zenka : pull, `v7-zenki.reload init`,
then start it. running zenki and links stay untouched, checked that day.

**Order :** `v7-zenki.reload source` first, `v7-zenki.reload init` after it. init runs the code in
MEMORY and also rebuilds p7c \ p-7-r from the sources on disk. 2027-01-02 : a v7-zenki from
2026-12-30 built the new p-7-r.c by its old rules, `[P7_ROOT_PATH]` stayed in the binary, every
probe and pin on that laptop failed [ exit 4, the pin was not checked ]. look for it with
`strings /usr/local/bin/p-7-r | grep P7_ROOT_PATH`, age of the process : `ps -eo lstart,args`.

#,,.,,,,.,.,.,.,.,.,.,,.,,..,,..,,,,.,.,,,,,.,..,,...,...,...,,,,,...,,,.,.,.,
#K3LRNDXO3TPAUSM4Z4ZSABINPYTQE5VBUHZUDCYRNPGNJSH6L5U67JHG53IW76H5OKNXBD2ALS4BS
#\\\|U4BD634HDOIDEISYT6L6TBY7LYIQ6GI5MEVMQI57FQENP7N3CJ4 \ / AMOS7 \ YOURUM ::
#\[7]5NLVNLC53K2FHXTQPQRHIQD6ICFJCGLOQOLDB5TBQMVUX5VS4ABQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
