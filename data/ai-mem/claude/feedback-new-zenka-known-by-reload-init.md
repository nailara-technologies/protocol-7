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

#,,,,,,.,,...,.,,,,,,,...,..,,,,.,..,,.,.,,,.,..,,...,...,..,,...,,.,,...,,,.,
#GNWJVYRRCQJSXT5W5E2HQCH7T6SVK2H7XKK6REFQTNVO64CUXK5XAUHWNSAT7ICLYIG4UV4XBRXIY
#\\\|DWQX5CTGWPBDVKXL5UUKFGDMA653X4GR6URKCGQKA7ZFFTBANFH \ / AMOS7 \ YOURUM ::
#\[7]TY463455SCQ7LVDN2UQ2LIS2WZL6NCKXBQUQVAE5B3YWUNW6PADI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
