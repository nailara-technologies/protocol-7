---
name: feedback-text-separators-no-semicolon
description: in log \ reply \ notice text never separate items with ' ; ' -- use ':' or '-' or the dot-colon framing [ ': usage report :. a .:. b .:' ] by context ; one informational line beats a multi-line block
metadata:
  type: feedback
---

the owner avoids ' ; ' as a text separator ; llm-written code used it
widely [ 2026-11-28 safe-check reasons, keep-alive pending lists .. ].
use ':' or '-' or something fitting the context. for a list of rows in one
log line the owner chose [ 2026-11-29, src/usage.complete_query ] :

    : usage report :. claude 7d 68.0 268186 .:. claude 5h 0.0 017986 .:

':.' and '.:' frame the block, '.:.' separates rows, numbers zero-padded to
the widest so rows align.

**Why:** visual consistency with the project's own notation ; ';' reads as
code, not as narrative.

**How to apply:** new log \ reply text uses these separators ; base.logs
escapes newlines, so an informational report is one line, not a block.
existing ' ; ' joins [ coding.safe-check reasons ] get changed when touched.

#,,,.,...,,,,,,,.,,..,,,.,,,,,.,.,,..,,,.,,.,,..,,...,...,.,.,,,,,.,.,.,.,..,,
#U6VAGEOLGKSWSD4H5MRQUPFVEMEIT6LG45FVDW7NMRTGQ2EHT5VJDFVANJJNTKX4JCGVTKL5OTQYY
#\\\|MLLFOZFDB24AKZMQFXI2ITLWRQKSB57H7XFH7AQZUCMJ3ZR6RLZ \ / AMOS7 \ YOURUM ::
#\[7]SVACDR2SKH3LXLTI5FJ3AOHXKVAZ5ZV2LDBFWNAEOVWJQ4M2AYAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
