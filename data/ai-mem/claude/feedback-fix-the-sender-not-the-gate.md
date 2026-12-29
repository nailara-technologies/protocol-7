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
confirmed approach [ Taeki 2026-12-29 ] : trace the regression to its commit and brief [ git blame / log -S ], read the original meaning of the mechanism, then consolidate with the updated requirements [ 113 -> 115 -> 116 : call intent declared by the target, caller may only downgrade, interactive admin reads = work, holds without quiet exits ] -- "this is what clears regressions from being an overhead to a lucky catch instead".

#,,..,...,,..,,,,,,,.,,.,,,..,,,,,...,..,,,,,,..,,...,...,..,,,,,,,..,..,,,..,
#ZT5EOK7MAHB3JCRSHPJR2J2YJYQIOJRI5LXELCGCWGJJZR3B4CFPIFXVFQQM57N7KJ5BC76GLBHV6
#\\\|5Y5QANO3VDW3EST5VMD3U5N2MA6OIU7HCKAKS5VKJ4GWTWAI7UJ \ / AMOS7 \ YOURUM ::
#\[7]XODY6PDI3CYAW36K445JDFUXQR5QHCMCIP7IQZNAHZF3R2QZV6DY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
