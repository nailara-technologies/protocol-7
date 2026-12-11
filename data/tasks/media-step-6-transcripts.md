# media step 6 : transcripts, the site's own first, whisper as fallback

read first : data/tasks/media-site-plugins.md [ the state line, steps 6 - 7 ],
data/md/design/MEDIA-CHANNEL-SCANNING.md [ "time to prepare, never hiding", "the
impatient side", "ready in time, never a hermit" ], src/media.* [ media.feed.*,
media.ytdl.*, stream_child usage ], src/plugin.media.* [ jupiterbroadcasting .md
parsing and chapters, youtube, rumble ], src/acquire.* [ deliver, the ticker line ],
and how a gpu user takes the residency lease : src/coding.gpu_lease.request,
src/invoke-web.gpu_lease.request, src/models.cmd.gpu-lease-* .

THIS STEP IS ACQUIRING TRANSCRIPTS ONLY : no summaries, no read-aloud, no cleaning,
no rephrasing, no masking.

## one shape

- a transcript = timed segments [ start and end in seconds, text ] for one entry,
  keyed by the entry `id` [ page url for episodes ], plus its source [ site \ captions
  \ whisper ], language, and the chapters when the entry has them.
- stored in the native p7 format in acquire's data dir, one file per entry [ the file
  name from an AMOS checksum of the id, never sha ]. vtt \ srt \ json only at the edges,
  converted on reading.
- `acquire.transcript <page url|label of a channel + index>` : the state [ none,
  queued, fetching, transcribing <percent>, ready <segments> <source>, failed
  <reason> ], `acquire.transcript-text <page url> [ from-to seconds ]` : the text with
  times, one line per segment.

## sources, cheapest first

1. the site's own :
   - feeds with `<podcast:transcript>` [ vtt or srt, prefer vtt ] : media.feed keeps
     that field in its entries [ url, type, language ] -- the jupiter broadcasting show
     feeds carry it for every episode.
   - youtube : uploaded captions first, automatic captions second, through yt-dlp
     `--skip-download --write-subs --write-auto-subs --sub-langs en.* --sub-format vtt`,
     the same child rules as media.ytdl [ list-form args, --ignore-config, -- before
     the address, hard timeout, size limit, reaped ].
2. whisper as the catch-all fallback [ rumble, house-mixes, anything without ] :
   - the audio fetched to a temp file outside the repo [ resolve through the plugin
     like a play, then ffmpeg to 16 kHz mono ], deleted after.
   - run `~/whisper-cuda/bin/whisper` [ path from config ] as a stream child, model
     from config [ start : small ], output vtt, progress parsed into the percent.
   - only with the gpu residency lease : request it the way coding and invoke-web do,
     release it after, never hold it while waiting for downloads. no lease within a
     limit : stays queued, retried through base.interval.next.
   - one whisper job at a time.

## when

- acquire queues a transcript for every newly delivered entry [ after content accepted
  it ], site sources at once, whisper jobs behind them.
- the ticker line shows transcription only as a short part while something runs
  [ `.:. transcribing : <label> <percent>` ], nothing when idle.
- a failed source falls through to the next, the reasons kept. whisper failing is a
  plain failure with its reason.

## tests

bin/test-scripts/test-media-step-6.pl, no network, no gpu : vtt and srt parsing to
segments [ real trimmed samples, fixtures WITHOUT signature footers ], the feed field,
the fallback order with fake sources, the youtube captions child with a fake yt-dlp,
the whisper path with a fake whisper script and a fake lease [ granted, refused,
released after ], progress parsing, the native round trip, the state command. all
media tests still pass [ test-media-plugins, test-media-step-2 .. 5,
test-media-mpv-live ].

## rules

no sha, no json inside. internal time ntime. timers through base.interval.next.
zenka.v7 module lists, command lists, access lists, `bin/dev/gen-sub-whitelist`.
lowercase comments, `[ brackets ]`, no ` ; ` in log or reply text, perl 5.32,
`bin/format-code -c` clean. every plain open() in src carries :encoding(UTF-8),
octets need :raw.

do NOT sign, stage, commit, git restore \ checkout \ stash, start, stop or reload
zenki. do not touch files you did not change, nor deps placeholders, nor data/ai-mem,
nor .lua files. leave signature lines alone. finish with a short report : what
changed, what only a real run can show, open doubts.

#,,,.,,.,,,..,,.,,,,.,..,,,..,,,,,,,,,,..,.,,,..,,...,...,,,.,,,,,...,,..,...,
#6BKYQS3XNX2V3H2DXHA3ACOSCVFBYRM7VXLVGYM6X7ZWY3N5ZG2ZAHBZ4Z75L3RVC5KJAZIHMAIZM
#\\\|JBXMCQ3TWOVI7KT4VTNJJ2PCKIKINK3RK7GHUVIO2XPC43ZC2J5 \ / AMOS7 \ YOURUM ::
#\[7]EQAHZOIT33GOKH75Y37KEBNX36IACX35LJQNO3MBP25ZQCLNYUBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
