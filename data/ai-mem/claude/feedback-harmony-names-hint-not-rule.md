---
name: harmony-names-hint-not-rule
description: name choices may be checked with bin/harmony \ bin/is-true as an oracle hint, never a hard rule ; NRT ledger namespace is lowercase nested under AMOS7::NRT
metadata:
  type: feedback
---

Taeki 2026-11-16 : `bin/harmony <name>` \ `bin/is-true` may be used [ and offered to agents ] to check names, as an oracle or hint, not a hard rule -- a whole group of names can't always be made all-true logically.

applied : the resource ledger [ data/md/design/RESOURCE-ACCOUNTING-UNIFIED.md ] uses lowercase nested modules under `AMOS7::NRT` as a namespace root only [ AMOS7::NRT itself is FALSE, no NRT.pm ] : ::journal ::move\::transaction ::frame ::drops ::user::account[::transaction] ::market[::rate] all TRUE.

**Why:** Taeki values harmonic names but knows full consistency is not always possible.
**How to apply:** check candidate names, prefer TRUE, keep a FALSE when meaning or group consistency needs it and say so.

#,,..,.,,,,..,.,.,.,,,.,.,.,,,.,,,.,.,,.,,...,..,,...,...,...,.,.,..,,...,...,
#NRP5OWVU6PR47RGVADHDXEDL5SLIUM2NJWNJX7GOWBHVSSF6QSRUVDVR5LGXPLHK3FNN3JWTF3VTW
#\\\|ZNHOHKEY3FG4XWF2SSO4AKYMBX26AQESWYMQUDIHVGGIP3RALTA \ / AMOS7 \ YOURUM ::
#\[7]DRWKEW25PCYD6B6P4YP4TRLLWYZBGIIU2ZQESQFWD2JIF2247ODQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
