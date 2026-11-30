---
name: base-log-format-auto-fixable
description: '%s' \ '%d' left in a log line = base.log got a format + values : the fix is base.logs, safe to apply automatically [ forensics \ coding self-repair loop ]
metadata:
  type: feedback
---

a log line showing a raw '%s' \ '%d' means `<[base.log]>` was called with a format
string and values -- base.log does not sprintf, `<[base.logs]>` does. both return
TRUE, so `mkdir .. and log or log` chains keep their meaning.

**Why:** owner 2026-11-30 : a safe pattern the forensics \ coding self-repair
feedback loop may fix on its own [ whichever zenki join it ]. 7 files fixed that
day [ base.reload_plugins, forensics.*, openvas \ nessus init_code,
v7-zenki.set_up_zenka_dependencies ].

**How to apply:** single-line scan
`grep -rnP "<\[base\.log\]>->\(\s*\d*,?\s*['\"][^'\"]*%[sd]" src` ; the
multi-line form [ format on its own line ] needs a cross-line check. a
candidate pattern for [[self-repair-safe-patterns]].

#,,.,,,.,,,,.,...,.,,,.,.,,.,,,,,,,..,.,,,...,..,,...,.,.,...,.,,,,,,,..,,...,
#SIREM6CTSVZ6HOOJIFKE4RLSJQHTBCWZLHDVC2IBUTFGLAQE4YX46GK6Y5X4K3WFGHRZQYSEBTB72
#\\\|CIADWWTETOHLSTYYVRPI2ARBJTYSONITOBUGYHVXWUOJRCOPO2F \ / AMOS7 \ YOURUM ::
#\[7]Z2L624LYHMLFNYSYSUR45OM5N62C67OVNGP3X3776A7FBVMX6KAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
