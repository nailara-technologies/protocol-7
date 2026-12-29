---
name: mcp-restart-kills-dispatched-runs
description: claude_dispatch runs are children of mcp-server-p7 : a /mcp reconnect or server restart ends them without a done notice
metadata:
  type: feedback
---

2026-12-29 : run 120 [ cr-1229-174729-39749-1 ] wrote its report at 17:53, then the /mcp disable \ re-enable ended it -- no `"type":"result"` line in its .out, no done message. the report was complete only by luck.

**Why:** the run process belongs to the server that dispatched it, a reconnect replaces the server.
**How to apply:** before asking Taeki for a /mcp reconnect or server restart, check `pgrep -fa "claude -p"` \ the open run ids ; after one, check every open run's .out for a result line and its report instead of waiting for a notice. related [[kimi-wrapper-exit-not-done]].

#,,,.,,,.,...,,,,,.,,,...,..,,,,,,.,,,,,,,.,,,..,,...,...,,,.,.,.,,,.,,.,,,.,,
#65HSQ3EDMQO73XX6T2D2J4UNM32HMPNBVFIGDIWXJ2YBKIQO77RLFRE4MVCCTPGUKXVZGEQYX5PDM
#\\\|NVTF53OOIZSEFSX4RBI336A2MCHXLBGLLRAI55NASOVUKOVLH2X \ / AMOS7 \ YOURUM ::
#\[7]BR276PQFGUXR4ZXYFPNXKNOYYADVVT6DNNN67VCFMDFVQGD3VUDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
