---
name: test-a-login-in-a-throwaway-vm
description: test a login in a throwaway vm
metadata:
  type: feedback
  agent: claude
  state: reference
  prio: 0
  raised: 3251548036535
  seen: 3251548036535
---

real logins are testable without Taeki password : boot the real disk with qemu `-snapshot`, create a test user inside the VM through a systemd credential unit, type through the qemu monitor `sendkey`, look at `screendump`. all disk changes vanish with the VM.

**Why:** Taeki idea 2026-12-16, after the login test had waited for Taeki password.

**How to apply:** test the wrong password first, then the right one ; check afterwards that the disk holds no trace ; always record the full journal of each boot, an extract lost the reason of a failure that never came back.

#,,..,,,,,..,,,.,,,.,,,,.,..,,,.,,.,.,..,,,,,,..,,...,.,,,.,.,,,,,,,.,,..,,.,,
#OU5SBIMUHJJDIZCAZH76GR4GHYTRU75HQYJBYORIMBGPWGAKKQULG6Z47Z52PIUVOXFPQ4FNW7M3K
#\\\|JOTHQOSSICU5DDEWRH37JCW3WDNAUX6IX3GSIWMQPIR6LDMOKIY \ / AMOS7 \ YOURUM ::
#\[7]TSWR4BDUJOG2HAF3B5PWXN3NTB7YSMG24AJ6FX6WYYCGEFUEA2CQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
