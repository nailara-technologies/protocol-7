---
name: notify-online-before-asking-a-zenka
description: notify online before asking a zenka
metadata:
  type: feedback
  agent: claude
  state: reference
  prio: 0
  raised: 3251548036245
  seen: 3251548036245
---

asking an on-demand zenka starts it, also when the caller only wants to know something. one such question at every start of `events` brought up four zenki on a host which had no use for any of them.

**Why:** owner 2026-12-16 : such starts can often be prevented with `present` or `v7-zenki.notify_online` [ without its `:start:` prefix it only waits ]. the notify commands answer once and need rearming ; a lasting STRM status feed is planned.

**How to apply:** before a zenka asks another one at its own start : is the answer worth starting it? if not, notify_online first and ask from the reply handler ; the caller needs `v7-zenki.notify_online` in cfg/zenki/cube/access.zenki.

#,,..,,,,,.,.,...,,..,,.,,,.,,..,,.,.,.,.,,.,,..,,...,...,,,.,.,,,,,.,,,.,.,.,
#Y3ABGUSEKMTU4BRNBHDZEIJZKYUP6F3WMXESUDL22OPJARRTOWRCNOWN4TFWNB7L72XFFPVBZQRDA
#\\\|FOWFVLPBTGXAYPQ76FOPETLGUH75KZAQPTPJHPHSZDETR5SVPZY \ / AMOS7 \ YOURUM ::
#\[7]RWYQF65SXIKTT3ZJMELHGYAHIHFR2TEMSPTHVY2S7MPH47JLAIAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
