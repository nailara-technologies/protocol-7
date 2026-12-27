---
name: base-log-format-auto-fixable
description: '%s' \ '%d' left in a log line = base.log got a format + values : the fix is base.logs, safe to apply automatically [ forensics \ coding self-repair loop ]
metadata:
  type: feedback
---

a log line showing a raw '%s' \ '%d' means `<[base.log]>` was called with a format
string and values -- base.log does not sprintf, `<[base.logs]>` does. both return
TRUE, so `mkdir .. and log or log` chains keep their meaning.

**Why:** Taeki 2026-11-30 : a safe pattern the forensics \ coding self-repair
feedback loop may fix on its own [ whichever zenki join it ]. 7 files fixed that
day [ base.reload_plugins, forensics.*, openvas \ nessus init_code,
v7-zenki.set_up_zenka_dependencies ].

**How to apply:** single-line scan
`grep -rnP "<\[base\.log\]>->\(\s*\d*,?\s*['\"][^'\"]*%[sd]" src` ; the
multi-line form [ format on its own line ] needs a cross-line check. a
candidate pattern for [[self-repair-safe-patterns]].

#,,..,..,,,..,..,,,..,..,,,,.,.,.,,.,,,,,,,.,,..,,...,...,..,,.,,,...,,.,,.,,,
#ZSGSAP2FMTS2DGQLMIIG3BMFXTLYVDRBHNRRQHHOUQ3HYKACHYIPH7QUXR4HGHIR5PKVEVQWPNH7W
#\\\|ULLMEVVXSLKDH5URO7UCICD6CM7DJXRVYUGFC67JJO355U66LKA \ / AMOS7 \ YOURUM ::
#\[7]2FD3LLS7SIA53EB3KGCQQ5CK5LDYXMMMT6KJYXDGO2WAZHPFU4BY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
