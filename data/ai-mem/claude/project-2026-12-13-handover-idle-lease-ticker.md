---
name: session-handover-idle-lease-ticker
description: 2026-12-13 : idle-only gpu lease backfill, live jobs release between segments, native media ids [ base32 ] migrated, roll-up captions merged, ticker \ web-browser fixes, pixel surface design ; next : content id migration, transcript format variants
metadata:
  type: project
---

state at end of session, 2026-12-13 :

- 6b-1b live : `models.gpu-lease-acquire acquire 0 idle` -- granted only while nobody holds \ waits \ hands over and vram admits, decided in the same call [ two ticks ], never yields another side ; an idle holder gives way to any waiter at once. acquire picks 'whisper later' entries after site ones, a refused lease \ new transcript work \ a yield drops the job [ entry kept ], whisper picks rest 233 .. 2584 s. `acquire.cfg.backfill_whisper = 0` turns it off.
- acquire.gpu-lease-yield was missing [ models waited 60 s per handover ] : now a command, granted to models, acks with gpu-lease-released.
- models.gpu-lease-acquire \ release \ renew \ released : owner = cube source_zenka prefix [ command_aliases ], a repeated owner word dropped.
- `p7c acquire.backfill` : 'next :' line names the blocker ; no running + no next line = a LIVE transcript job is active. `models.gpu-lease-state` marks `[ idle-only ]` [ uncommitted at writing ].
- models log shows no lease lines after a reload : verbosity drops when devmod goes off, events still happen.
- ticker [ c8c3fddc8c ] : is-iconified post-decrement unhid every second start ; status updates keep a running animation ; startup recovery stops for an unmapped window [ -32736 ], keeps an on-screen position after 3 attempts. off-screen placement itself = windows host condition [ display power \ reboot ], spookyview disabled.
- web-browser sets system.exit.skip_atexit [ webkit segv in perl exit ] ; skip_atexit stays opt-in, end_code handlers are the atexit equivalent.
- banner fallout : the local external zenka still ran pre-banner code, a restart fixed the zulum link.
- open : idle handback timing not yet seen live [ watcher was running ] ; whisper.cancel vram release unchecked ; 3 old failures in test-models-gpu-lease.pl ; next 6b-1c rumble paging [ kimi ], 6b-2.
- live whisper jobs give the lease back while waiting for audio [ whisper.next, uncommitted at writing ] ; a stream ending meanwhile completes with its segments [ whisper.gone ].
- design agreed for 6b-2 : one embedding scan over ~2 min transcript windows does both -- within an episode : similarity drops = section boundaries, returns = recurring topic ; across the collection : matches = known sections [ intros, ads, retold stories ] for the dedup tree. only new sections get summarized [ light models fit : short, one topic ]. order : window embeddings, then dedup + sections, then summaries. ~12k tokens per hour of speech.
- native media ids LIVE [ media.native_id, base32 of R\Y\J\H\G + raw id ] ; acquire data migrated with `acquire.migrate-native-ids [:apply:]` [ records first, 8 files per call -- one pass blocked the loop, liveness restarted acquire unsaved ]. leftover copy removed by migrate-native-ids, rerun :apply: after the running job, content zenka ids not migrated. base32 subs are base32.encode \ decode [ base.base32.* = old names ].
- roll-up caption repeats : media.transcript.rollup_merge in parse [ 70edd48715 ], stored ones merged with acquire.transcripts-rollup [ 24 files ]. all transcripts repeat-free for summaries.
- design note PIXEL-CHANNEL-SURFACE-STREAMING.md : persistent receiver surface, tile channels, damping fog + move-ahead counter force ; low priority experiments. text quality signals [ filler, vocabulary, repetition, turns ] noted as cheap episode \ channel profile.
- transcript native format : works, slight optimizations wanted [ owner 2026-12-13, not urgent ] -- likely a more compact segment form ; ask the owner which points before changing it.
- transcript native format, owner's points [ 2026-12-13 ], multi-step, in this order :
  1. simple : every line gets a ' ' space prefix ; a separator newline between the elements.
  2. the 3-line ':' form [ ' : ' line, ' : key : value', ' : ' line ] only for WRAPPED text ; a plain value stays one line ' : key : value'. wrapped text is prefixed and followed by ':' as all variables \ values are now.
  3. nesting : frames may nest, the title ' .:[ acquire.transcript.segment ]:.' is a dot separated variable namespace -- a container based compaction [ segments inside one parent frame ] may apply ; a file may need closing when done [ ':.' ].
  - always : a trailing newline after the closing ':.' AND a leading newline at the start, so the payload is cleanly isolated from frames, shells, prior or following stream elements.
  - check the conversion parser notes from the planning first [ the owner says nesting may be written up there ] ; writer = media.transcript.save \ encode, reader = media.transcript.decode -- the reader must keep reading the old form [ 71 files ] or a rollup-like rewrite pass converts them.
  - sub-styles = compatible VARIANTS of the one native format [ owner ] : space prefix or not, separator lines, what to compact in context -- each use selects the best matching variant ; writer takes variant parameters, reader accepts all. transcripts get their own variant.

#,,..,.,.,,,.,,..,,,.,,,.,,..,...,...,.,,,,,.,..,,...,...,.,,,..,,..,,,.,,.,.,
#KYHSHBYKJUEHMFLEPAS5CP7W7IPYJ33ITVSH6LQ7CIT7VPLDTUSRCNGXSCJAQ2E5VLVOOSRW3DZBY
#\\\|ZHBO66SZ2D2NNFKTVQMRGCBZAAK6ASHYOGK7ZJOTA5RSILXJSG7 \ / AMOS7 \ YOURUM ::
#\[7]GJQ3QGDCXRMWQELMJGFXJFEO6UOFE5XS7QKCT25PHNY3CNF5ZQDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
