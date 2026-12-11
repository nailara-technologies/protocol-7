---
name: never-sign-lua-files
description: never pass .lua files to the sign run : its '#' footer is invalid lua, mpv refuses the script [ p7-media.lua, 2026-12-11 ]
metadata:
  type: feedback
---

never pass `.lua` files [ cfg/zenki/mpv/lua/* ] to p7_sign. the signer writes a `#` footer,
which lua refuses [ `luac: unexpected symbol near '#'` ] : mpv fails to load the script at
its next start, silently for a running player. the source set already excludes them
[ `!.lua$` in sourcecode.source_path_set_up ], and a `-- #` footer does not verify either.
lua files are committed unsigned : stage them myself.

**Why:** 2026-12-11 d091c10614 signed p7-media.lua, kimi found it through a failing lua
test, fixed by `bin/Protocol-7 sourcecode strip-signature-footer <file>`.

**How to apply:** before a sign run, drop every `.lua` from the path list, check with
`luac -p` after any sign that touched cfg/zenki/mpv. related : [[amend-env-and-unsigned-files-staging]]

#,,.,,,..,,,.,,.,,,,,,.,.,,.,,..,,...,..,,,.,,..,,...,...,...,.,,,,,,,,.,,..,,
#WBXCV6SN2MPLQCHKALJBS5PLAX2WHWZKWEKWRAQ4WSX3CR7UQODSLCGL3GJSCFYJP3UPHZOXBFXFW
#\\\|K6OJCRJ326RL2P5KOBOOD43LSOMDPYX25YPM3QSQKMBQCPULDUC \ / AMOS7 \ YOURUM ::
#\[7]RLYX32CHUVZPGNQTM7WPIH45NGKGDDXR2NPFBHC7Y5TQP66MQUCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

2026-12-11 refinement : fixture *scripts* in perl [ data/test-fixtures/**/fake-*.pl ] MUST be
signed -- the pre-commit hook refuses unsigned .pl files, and the `#` footer is harmless to perl.
only fixture *data* [ vtt, srt, html, xml, json, md ] and .lua stay unsigned, staged by hand.

#,,,.,,,,,...,,,.,...,,,,,..,,...,,..,,..,,,.,..,,...,...,.,.,.,.,..,,...,,.,,
#7GEFDLF42AQZSWIUJCDV57VZY6KU2CT4MPOOGU2FOV22BIF2KFABGA5Q5EKC7IFGEBXHQWXRTVZLC
#\\\|GZXLQUBVR4HXFY25UELU3QGB7PEZ7PSP2TKLNJTBSAXGS24D2TQ \ / AMOS7 \ YOURUM ::
#\[7]LXR5WCD7PHYJCWCAR35V2A25JL544CGT64PCXL3U4ZF7UKWFPUAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
