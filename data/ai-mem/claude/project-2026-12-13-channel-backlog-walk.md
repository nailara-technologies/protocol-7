---
name: channel-backlog-walk
description: direction 2026-12-13 : registered channels walk their backlog as far as possible, fast small model first, larger model selectively
metadata:
  type: project
---

Taeki direction 2026-12-13 : a registered channel's backlog is walked as far back as the platform lists it, not only the first list page.
- step 1 [ dispatched 2026-12-13 ] : list pagination for the backfill, rumble first, generic page step, stops at acquire.cfg.backfill_limit [ 233 ] ; raising the limit per channel is the later lever.
- platform transcripts first [ acquire.transcript.captions_or_whisper : yt captions ], whisper only without them [ rumble mostly ].
- backlog speed : the segment queue \ worker pools [ [[segment-queue-worker-pools]] ] and a smaller whisper model for the backlog only ; an episode whose small model result is too weak [ low avg segment confidence ] goes again through the larger model, selectively.

**Why:** older episodes hold what Taeki searches for [ acquire.transcript-search ], e.g. a story from weeks before the first page.
**How to apply:** keep new episodes on the current model ; backlog work idle-only on the gpu lease ; the confidence fallback needs whisper's per-segment scores kept in the transcript.

#,,,,,...,,.,,...,..,,..,,..,,,,.,,,.,..,,,.,,..,,...,...,,.,,,..,..,,,,,,,..,
#IDXX4UHPMPDSFVWVCHJVN6KI45XMDEZNCGGJYVJG4Z2PFUTDPFUJ7LHPXLC2OFSD6SMVJOYGRDABY
#\\\|AMJBM7YHDA2MVJ76LLIJZK554LEZZOX3QWUHUKQKNQKBBLANFKL \ / AMOS7 \ YOURUM ::
#\[7]G2MFIHOQRR2Z23L7YVUGV7TLH7UTI3PB6XOTQZXVBIANCRD6YOAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
