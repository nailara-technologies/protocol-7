# sections + dedup backfill : never block the acquire loop

## the defect [ 2026-12-13, two acquire kills by v7-zenki ]

after a reload acquire went idle, `acquire.sections.start` ran and blocked the event loop until the heartbeat timed out [ memory pressure elevated at the same time ]. causes :

1. `acquire.sections.start` checks its 1.3 s deadline only between windows. one `media.transcript.dedup` call loads and decodes the embeddings of EVERY candidate transcript [ 7xz unpack + base32 + bmw sum + unpack into perl arrays of 1024 floats per window ] : with ~42 stored files one window can take far longer than the budget.
2. the job cache [ `$job->{'cache'}`, id -> decoded record ] holds perl arrays : ~40 bytes per float, tens of MB.
3. `acquire.sections.init_code` arms its timer on reload too : the pass starts right after every reload.

`acquire.cfg.backfill_sections = no` is set until this is fixed.

## the fix

- `acquire.sections.init_code` : first argument is `$reinit` [ TRUE on reload, FALSE at start-up, see `base.prng.init_code` ] : on reinit do not arm a timer, and drop `<acquire.sections.job>` \ the vector cache so a reload starts clean.
- vector store per process : `<acquire.sections.vectors>` = id -> { model, windows => [ packed 'f<*' strings ], norms => [ .. ] } [ ~4 KB per window ]. filled lazily, a deadline check between files, so loading spreads over calls. cosine on packed strings : unpack per compare is fine, or keep the norm precomputed.
- `media.transcript.dedup` gets a deadline : it returns what it finished plus a resume point [ candidates done ] when the deadline passes ; `acquire.sections.start` keeps that in the job and continues the same window in the next call. a candidate not yet in the vector store = load it [ one file ] then re-check the deadline.
- `media.transcript.sections` read path [ id form ] : same store, and no deadline needed there only if it is never called from the loop : if it is, give it the deadline too, else document that it is for tools \ tests.
- index save : once per job end and on deadline exit is fine [ already so ], but not when nothing changed.

## test [ required ]

- with the real files [ /var/protocol-7/acquire/transcripts, group readable now ] : run the backfill path call by call in a test script and print the wall time of each call : every call <= 1.5 s, including the first call after a cold start, and peak RSS printed.
- synthetic test still passes [ data/scratchpad/test-transcript-sections-and-dedup.pl ].
- never run `p7c acquire.reload` or any reload \ restart of a live zenka : test in a script only.

## rules

- `bin/format-code -c` per file [ floor perl 5.32 ]. no sha, no json. qw| | single words only. comments lowercase, [ ] annotations.
- touch only acquire.sections.*, media.transcript.dedup*, media.transcript.sections* and the test script. never git restore \ checkout \ delete any other file.
- do not commit, do not sign, do not change `acquire.cfg.backfill_sections`.

#,,..,..,,.,,,,.,,.,,,.,,,,,.,,..,,.,,,.,,..,,..,,...,..,,.,.,.,.,,,,,,,,,,..,
#XWSJXPJKMSCNF354HGBAF7JBHQO7ARXDU3Y4QD4Z3F5ZG3EK5WJMNUDYBN56PUYPE4VAVOSQ7XF4G
#\\\|IZCUU4P3JH2TRLI2AKB5O7NULI52ZJU24WQBEGG5S3JKUNQOUAK \ / AMOS7 \ YOURUM ::
#\[7]3NQVEYB7EZAYXFSCZUY2IWOVVLSHW2VMC2ELZRP6ATM3VOPPGWBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
