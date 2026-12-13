# sections : raw vector cache per transcript [ last step before backfill_sections = yes ]

## why

the sections \ dedup pass is bounded per call [ c26706fbb6, ~0.5 s ], except one unit : loading one transcript's embeddings [ `media.transcript.embeddings` : 7xz unpack + base32 + bmw sum ] took 2.6 s for a large file. that unit can not be split.

## the change

- a raw cache file beside the embeddings : `<checksum>.vec` [ name it via a `.path` module like the others ]. content : a small native header [ id, model, window count, dimensions, start \ end per window, bmw sum of the payload ] then the packed `f<` floats of all windows, no compression, no base32.
- written once : when `media.transcript.embeddings.save` completes a record, and lazily by the vector store [ `media.transcript.dedup.vectors` ] the first time it has to decode a 7xz [ that one slow call stays, it happens once per transcript ever ].
- read : the vector store prefers the `.vec` file [ one sysread, sum checked ] ; a missing, stale [ older than the .embed.7xz ] or bad `.vec` falls back to the 7xz path and rewrites it.
- binary file io : explicit `:raw`, atomic temp + rename like the index save.

## test

- extend data/scratchpad/test-transcript-sections-and-dedup.pl : with all .vec files present, a cold vector load of the largest transcript < 0.1 s, and the --benchmark run on the real files [ /var/protocol-7/acquire/transcripts ] shows no call over 1.5 s after the caches exist. print the slowest 3 calls.
- the cache files go next to the real transcripts only if the test can write there : otherwise test on a copy in the scratchpad.

## rules

- bin/format-code -c per file [ floor perl 5.32 ]. bmw \ amos checksums, no sha, no json. qw| | single words only. comments lowercase, [ ] annotations.
- never reload \ restart a live zenka. touch only media.transcript.embeddings*, media.transcript.dedup*, media.transcript.sections*, acquire.sections.* and the test script. do not change acquire.cfg.backfill_sections.
- do not commit, do not sign.

#,,..,.,,,.,,,.,,,,..,,.,,..,,..,,,.,,.,.,,,.,..,,...,.,,,...,.,,,,,.,...,,,.,
#NXKRXN3AQ6M4OZX5U4SEVCFMAOQUYKYNNRCOX4S265C3IAX72R4UXFAXQXOXTU3BTZNVM2XAET7UG
#\\\|TZDABIOKCGMVQ5U7YK3MUA42MUDLJVHJNTXLUQ3F6BXMTBBF4ZQ \ / AMOS7 \ YOURUM ::
#\[7]LE2DOG45JVYSBXHSLD7LF5MDFOXLWB33MB4I224G622QYVE5JSAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
