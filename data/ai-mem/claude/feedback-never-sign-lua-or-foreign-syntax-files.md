---
name: never-sign-lua-or-foreign-syntax-files
description: p7_sign appends a '#' signature block : lua \ other non-# comment files break [ mpv rejected p7-media.lua, 2026-12-13 ]
metadata:
  type: feedback
---

cfg/zenki/mpv/lua/*.lua stay unsigned : p7_sign appends a `#` AMOS7 block, invalid lua, mpv drops the whole script silently [ playback "loading failed", no hook ]. commit such a file with a bump-only sign [ paths cfg/protocol-7.src-ver ] and `git add` it by hand.

**Why:** 80999d0cc6 signed p7-media.lua, every reference play failed until 2026-12-13 late.
**How to apply:** before p7_sign, drop any path whose language has no `#` comment [ lua, js, css, c, json ] ; check `git show HEAD~:<file> | tail` for an existing signature when unsure.

#,,.,,.,,,,,.,,..,,.,,.,,,.,.,...,,,,,.,.,.,.,..,,...,...,,..,..,,,,.,.,.,.,.,
#IQWNYR5S5AYUQGPS3S4HOZS7BK74TB3HFID3N7QELWRMNA4OGV4HIL6C2OV7BUKMCYBRB6VZIKSHQ
#\\\|WX7HPCEJVKSAVHFUDGAY4NM4D5K5SKM2KBBSGZWEPUTKZE6O5WJ \ / AMOS7 \ YOURUM ::
#\[7]GABHJGZ44SFK4Z7APC3VTIARHU5R3YF7ELGIF2JEBBWMMOHJ26CY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
