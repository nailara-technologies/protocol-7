---
name: kimi-effort-and-stale-task-briefs
description: 2026-12-02 : k3.1 high beat k3 on a design pass ; low runs need small edge-case fixes ; check a brief's code is not already built before dispatching
metadata:
  type: feedback
---

- k3.1 thinking high vs k3 on the same claim-lease design [ data/tasks/claim-lease-design-k3.1-high.md
  vs the design section in claim-lease-and-quiet-retries.md ] : k3.1 high was more rigorous
  [ generations, offer ack, attempt tokens ] and caught a wrong k3 rule ; k3 was better anchored in
  the existing modules. ~1 % of the 7d each. default : k3.1, high for design \ concurrency,
  low for routine code. owner : the small misses of low runs likely go away with medium [ the
  dispatch tool offers low \ high \ max only ].
- a 'brief, not dispatched' task status can be stale : amos7-config-reader was already built
  [ bb4e12d54f ] and a kimi run rewrote its api, breaking p7-deps \ screen.setup callers -- reverted.

**Why:** a stale brief costs a reverted run ; effort level decides quality more than k3 vs k3.1.
**How to apply:** before dispatching a brief, grep for the modules it names and its git log ;
pick high thinking for design \ concurrency work. related [[kimi-dispatch-model-verify-before-send]]

#,,,.,,..,...,,,,,.,,,.,,,.,.,,,.,,.,,,,,,...,..,,...,..,,...,,.,,,,.,...,..,,
#W3YJNB6CLLLJVHH2IEWGTUG6KD5XWY34YJCS627CD3UTMXTOR3IG344YVI33NCEXG5DLMV2OTJMAW
#\\\|ZNFYJLCU46NO3JHBZXR2O2ZMHMALCZ6PIFHZKHF3NJ7GQ7QJO33 \ / AMOS7 \ YOURUM ::
#\[7]K4MFTPGFISZCTA47HQHA3JXHJINO5AZHECZKLBEHH44S2PE5L6BA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
