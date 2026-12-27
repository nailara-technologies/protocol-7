---
name: priority-generic-reproducible
description: Taeki priority 2026-12-22 : generic features that speed up work and make hosts \ set-ups reproducible first -- cred-mesh, proxy, remote desktop + input sharing, n7fs redundancy groups [ frees space ], raspberry pi as always-on host
metadata:
  type: project
---

Taeki 2026-12-22, for the 2x weeks [ claude bonus reset + kimi ] : enough work for months, order by what accelerates
everything else. FIRST : interrupted work that needs little to complete -- it unlocks a feature for small cost
[ handover open lists, unsigned \ uncommitted pieces, briefs dispatched but never reviewed, 'live test pending' items ].
then :
- cred-mesh + the proxy [ PROXY-EXIT-ROUTING.md, CREDENTIAL-FABRIC-INTEGRATION-AND-UI.md, CREDENTIAL-LAYERS.md ]
- remote desktop : synergy-like mouse \ keyboard forwarding + visual forwarding [ design run 2026-12-22 ->
  REMOTE-DESKTOP-AND-INPUT-SHARING.md, also read PIXEL-CHANNEL-SURFACE-STREAMING.md, VISUAL-MIDDLEWARE-OMNI-VISION.md ]
- n7fs redundancy map 'first view' [ largest groups, frees disk space early ], then slice 4 two-host compare
- raspberry pi install soon : another always-on host to park the proxy and a wake-on-lan zenka on
- hosts and set-ups easily reproducible [ host-build, p7-deps profiles, standby disk upgrade ]

two measures from Taeki : would it spare the next user the preventable sequence Taeki went through, and
does it remove friction in daily use -- re-creating a host \ set-up by hand counts as friction until it is auto-managed.
so : native components for every covered feature, and use them ourselves -- native state has the safest and fastest
restoration [ own formats, signatures, replicas ], a foreign tool's state is a gap in the rebuild [[p7-config-style-not-json]].
native can be optimized and diversified freely. foreign bridges [ vnc, spice, rdp .. ] are kept beside it as adapters
to the users' status quo and as graceful fallbacks -- never removed as 'obsolete' once the native one exists.

**Why:** generic infrastructure pays off in every later task [[infrastructure-improvements-early]].
**How to apply:** fill kimi \ claude_dispatch windows from this list first, small reproducible slices, each testable alone.

#,,.,,...,,,,,,.,,..,,..,,,,,,...,,,,,..,,.,,,..,,...,...,...,...,.,,,,.,,.,,,
#EF6I2NR54IRYABXQ2DWXZ5WWSAFJTM6D54X3SWFFS2TT3U6J6EEJ7BKWSC3RFJPQPCRHJE45RVHPI
#\\\|CNKUI5QX2DQCAUKODT65JKNG3OTQ3BAXP3UQ4W5WSG6EA7QZDBW \ / AMOS7 \ YOURUM ::
#\[7]SYBFPPDQMPYTO6Q4HFBCEPCEMKMAJ2Q3PH2GIECHV4G7CK7DGCBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
