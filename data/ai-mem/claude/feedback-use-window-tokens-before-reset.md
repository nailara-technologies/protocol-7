---
name: use-window-tokens-before-reset
description: near the weekly reset, "window share over" is no reason to stop -- unused 5h capacity is lost, use it with parallel runs
metadata:
  type: feedback
---

2026-12-29, 10.9 h before the weekly reset, 46 % of the 5h left : I proposed to wait for the next window because the pace line said "42 % over". Taeki : the remaining 5h tokens must be used now, otherwise the two remaining windows get tight for using the weekly tokens fully -- that is a focus too.

**Why:** the pace line is a speed hint [ Taeki 2026-12-29 ] : it guards against running out early inside a 5h window, but a linear projection only holds while the window stays packed with work ; close to the reset, capacity not used in a window is simply lost.
**How to apply:** in the last windows before a reset compare the weekly rest with what the remaining windows can still take ; when the windows are the bottleneck, fill the current one [ parallel claude_dispatch runs without file overlap ], stop only ~2 h before the reset. related [[usage-bonus-until-jan-3]] [[token-budget-pacing-early-week]].

#,,,,,...,..,,.,.,.,.,.,.,..,,...,,,.,.,,,,,.,..,,...,...,,..,..,,,,.,.,,,.,.,
#GJIVMY4UG7JPA2VQHB7NVLFFTFPKNPATOADKVMK3EACIM5YGTNU2OVTFLSB4BNX6NJ6B75E33H77C
#\\\|EHNKYEBKJGUUU5PTZ5TSW6UYZV2RR4UZGT3Z74IQIKAAO6YUTJM \ / AMOS7 \ YOURUM ::
#\[7]IS4WNU4BRJKPGSNIYJPTRKBENIHTQDMQLACOD6BLQ4BHGADGGGBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
