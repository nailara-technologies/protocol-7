---
name: never-sign-lua-or-foreign-syntax-files
description: p7_sign appends a '#' signature block : lua \ other non-# comment files break [ mpv rejected p7-media.lua, 2026-12-13 ]
metadata:
  type: feedback
---

cfg/zenki/mpv/lua/*.lua stay unsigned : p7_sign appends a `#` AMOS7 block, invalid lua, mpv drops the whole script silently [ playback "loading failed", no hook ]. commit such a file with a bump-only sign [ paths cfg/protocol-7.src-ver ] and `git add` it by hand.

**Why:** 80999d0cc6 signed p7-media.lua, every reference play failed until 2026-12-13 late.
**How to apply:** before p7_sign, drop any path whose language has no `#` comment [ lua, js, css, c, json ] ; check `git show HEAD~:<file> | tail` for an existing signature when unsure.

2026-12-21 : the same for xml. kimi's openbox profiles [ cfg/zenki/openbox/*.xml ] were signed in a batch, openbox could no longer parse them. stripped back to </openbox_config>, staged unsigned. before a batch sign : leave out .xml \ .lua \ .js \ .c \ .desktop-like foreign files, git add them unsigned.

#,,..,.,.,..,,,,.,...,...,,,,,...,,,,,.,.,,.,,..,,...,..,,...,,,,,..,,,.,,.,,,
#W2X4ESQUWG6X3OOTOYW6FKRV6XZDXT33ZWR7WX3S5I73X3LSFQ3C62S6K3JKLSFZMEXW2C2IARBDU
#\\\|SS53JYJ4XNGA6DYJIF2LZCOHJJF6XGWJZTT6HDFCQ6ZTUIYI5FA \ / AMOS7 \ YOURUM ::
#\[7]J3APK7BA26FWFJXRRWHG3IGEHCOV3YZKRDIYBMGQPMHFFPQIX6AA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
