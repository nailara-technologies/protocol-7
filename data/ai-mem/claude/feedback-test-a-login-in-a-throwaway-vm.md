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

real logins are testable without the owner password : boot the real disk with qemu `-snapshot`, create a test user inside the VM through a systemd credential unit, type through the qemu monitor `sendkey`, look at `screendump`. all disk changes vanish with the VM.

**Why:** owner idea 2026-12-16, after the login test had waited for the owner password.

**How to apply:** test the wrong password first, then the right one ; check afterwards that the disk holds no trace ; always record the full journal of each boot, an extract lost the reason of a failure that never came back.

#,,..,,.,,,..,,,.,,..,,,.,,,,,.,,,,,,,,..,,..,..,,...,...,,.,,..,,,,,,,.,,,.,,
#7QCECJKZNFQMX2SYUMZVBHJWZWW4O36DT7VCFFDVWEGDTIXO5532P4UZXI55AKMCQCEZFF6XCZRZ6
#\\\|CQRSVASESKLE2G3VFABMAX6Q3DKXZFHO7KJLY7HXDP37BZUUTMZ \ / AMOS7 \ YOURUM ::
#\[7]QBT55GW33MT3KTSEZZTRVRCV5YSLWVKBFOHQRABFUQ3URLZ3LGDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
