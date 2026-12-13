# transcript sections + cross-transcript dedup [ 6b-2 step 2 ]

## context

window embeddings are stored beside each transcript as `<checksum>.embed.7xz` [ bge-m3, 1024 floats per ~120 s window ].
read them with `<[media.transcript.embeddings]>->( $id )` -> `{ id, model, windows => [ { start, end, vector => [..] } ] }`.
transcripts : `<[media.transcript.files]>->(<acquire.transcripts_path>)`, `media.transcript.unpack` + `media.transcript.decode`.
the existing backfill pattern to copy : `acquire.embed.pick` [ bounded 1.3 s scan per call, state in `<acquire.embed.scan>` ].

this step is CPU only : no gpu lease, no llm. summaries of new sections are a later step, not this task.

## part 1 : sections [ per transcript ]

- new module `media.transcript.sections` : input the embeddings record, output a list of sections `{ start, end, first, last }` [ window indexes ].
- similarity of adjacent windows = cosine. a boundary is a depth minimum [ texttiling ] : depth = [ left peak - sim ] + [ right peak - sim ], boundary where depth > mean + 0.5 * sd of all depths in that transcript.
- minimum section length 3 windows [ ~6 min ] : merge a shorter one into its more similar neighbour. one-window transcripts = one section.
- each section also carries a centroid vector [ mean of its windows, normalised ] : part 2 and the later summary step use it.
- parameters in `acquire.cfg.sections.*` [ depth_sd 0.5, min_windows 3 ].

## part 2 : dedup [ across all stored transcripts ]

goal : find windows that repeat across episodes [ intros, ads, retold stories ] so later steps skip them.

- no O(N^2) scan : random-hyperplane hash. 64 hyperplanes from a fixed seed [ stored in the index so they never change ], each window -> a 64-bit sign hash, 4 bands of 16 bits as buckets. only windows sharing a bucket are compared with a real cosine.
- a match = cosine >= `acquire.cfg.dedup.min_cos` [ 0.92 ], different transcript ids. matches inside the same transcript are ignored.
- classify per window : `repeat` [ matched in >= 3 transcripts : intro \ ad \ jingle ] or `shared` [ 1-2 others : retold story, cross-reference ]. store the matched ids + windows.

## storage [ native format, no json, no sha ]

- `<checksum>.sections.7xz` beside the transcript : inline nested record `acquire.transcript.sections` with `id`, `model`, children `section` [ start, end, first, last, centroid base32 + bmw sum, like `media.transcript.embeddings.encode` ] and children `match` [ window, kind, other id, other window, cos ].
- one bucket index `dedup.index.7xz` in the transcripts dir : hyperplane seed + bucket -> id:window list. rebuilt when missing [ load all embeddings, within the batch budget across several calls ].
- encode \ decode modules next to the embeddings ones : `media.transcript.sections.encode` \ `.decode` \ `.path` \ `.save`, decode verifies sums like `media.transcript.embeddings.decode`.

## backfill

- `acquire.sections.pick` + `acquire.sections.next` : like `acquire.embed.pick`, a transcript whose `.embed.7xz` is complete and newer than its `.sections.7xz` [ or none ]. a 1.3 s budget per call, save state first.
- a matched OTHER transcript is not rewritten : its matches come from the index when it is read [ `media.transcript.sections` read helper merges index matches ].
- timer via `<[base.interval.next]>->( { type => 'backfill', state => \%state } )`, never a literal interval. switch `acquire.cfg.backfill_sections`.
- new commands \ modules : add to the acquire zenka.v7 modules list and gen-sub-whitelist as the embed modules are.

## rules

- check every src file with `bin/format-code -c` [ floor perl 5.32 ], never plain perl -c.
- internal checksums BMW \ AMOS, no sha, no json. every plain open() carries :encoding(UTF-8) [ binary files : explicit :raw ].
- comments lowercase, `[ ]` for annotations. qw| | only for single words.
- touch only the files this task creates plus acquire zenka.v7 \ whitelist. never git restore, delete or edit any other file.
- do not commit and do not sign.

## done when

- a test script in the scratchpad reads 3 real embedding records and prints sections + matches.
- two transcripts with a shared intro show `repeat` \ `shared` matches.
- format-code -c clean on every new file.

#,,,.,,.,,...,,,,,...,,,,,.,,,,.,,,..,,,,,,.,,..,,...,...,..,,.,,,.,,,,,.,,,,,
#G34NNB6S6U3AL3BLDAQWXFAUHHSPV7GBVP34KXQTDR4XATXNHWD2VSLWMUAJBBAFMZMYV6P2EY2QA
#\\\|WNMNIIB6DMDOQHUKT4C2AMD4PCDJF5AQKIEELTDQNOAKDZ3MRCI \ / AMOS7 \ YOURUM ::
#\[7]XOGO27FTGH7JAVGV7HQT5SAJNSJCWNEAGMLGZ6B3FVT723EGJOBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
