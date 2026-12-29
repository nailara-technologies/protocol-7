---
name: fix-the-sender-not-the-gate
description: a zenka woken against intent = a blind \ linear sender : fix that sender [ notify_online, when-present ], never gate the shared on-demand path
metadata:
  type: feedback
---

2026-12-23 [ 9331d83231 ] : protocol-7-menu woke a terminated settings zenka with blind, linear routed calls. the fix
added a "stopped by hand" hold to the shared on-demand start in v7-zenki.zenka.cmd.start -- every on-demand start of a
terminated zenka is now refused, Taeki's own `mpv[audio].play` included [ found 2026-12-29 ]. Taeki : "that treated a
symptom by breaking the rest" -- on-demand start is delicate and many things rely on it, the breakage leaves them
obsolete or silently not working.

**Why:** the cause was the sender, not on-demand starting. blind linear requests annoy the system and Taeki alike.
the fitting tools already existed : v7-zenki.notify_online, when-present waits, or extending those if needed.
**How to apply:** when a zenka wakes \ acts against intent, find who sent what, and make THAT sender presence-aware
[ notify_online \ when-present, no blind polling ]. never add a refusal to a shared path [ on-demand start, routing,
log layer ] to stop one caller -- list every caller of the shared path first [ see [[security-fix-verify-both-code-paths-not-just-symptom]] ].

#,,.,,.,,,,.,,,.,,..,,.,,,.,,,...,..,,..,,,,,,..,,...,...,,.,,..,,,..,.,,,,.,,
#63BO5GX4UIGSUBYZTHAZI7LGDOL2TQBLOYXBLWGNCVK26GFOI7ZZW6YQ26N4IIVDT7NIZWKVUHCVQ
#\\\|6VEW54V6FNHSL3CR2RT2BYHGCZEPIITKV46T5CECW7K37BMLYX3 \ / AMOS7 \ YOURUM ::
#\[7]P7GV633KQEWRULTOZNUZZVSTTO4F4X2VDGCDUJXQK4HIB2CLGGCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
