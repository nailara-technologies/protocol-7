# media step 6c : transcript pipeline, prefetch and chunked whisper

read first : data/tasks/media-step-6-transcripts.md, src/acquire.transcript.*
[ whisper.prepare, whisper.gone, whisper.timeout, whisper.lease, whisper.start,
complete, pump ], src/acquire.cmd.transcript-* [ progress, done, failed ],
src/whisper.* [ the desktop-user whisper zenka ], data/md/design/
MEDIA-CHANNEL-SCANNING.md [ "time to prepare, never hiding" ].

the network side [ ffmpeg fetching audio ] and the gpu side [ whisper ] run in turn
now. they overlap from here on, and fixed time limits are replaced by progress.

## 1 : ffmpeg reports progress, a stall ends it -- not a total limit

- ffmpeg with `-progress pipe:1 -nostats`, its `out_time_us` lines read through the
  stream_child line handler.
- each new position pushes a stall deadline out [ base.interval.next type
  `media-ffmpeg-stall`, about 89 s ] : only silence ends the job, reason `stalled`.
- with a known duration [ ffprobe-free : from the first progress or the resolve
  result when it has one ] the job state shows `fetching <percent>`.
- the fixed `media-ffmpeg-timeout` goes away.

## 2 : chunked : whisper starts before the download ends

- ffmpeg writes segments [ `-f segment -segment_time 600`, 16 kHz mono wav,
  numbered ] into the job's temp dir [ group readable as now ].
- a segment counts as ready when the next one appears or ffmpeg ends.
- the whisper zenka accepts one segment at a time with its offset
  [ `whisper.transcribe <job id> <segment path> <offset seconds>` ], acquire sends
  the next ready one after each done. segment times are shifted by the offset.
- the transcript grows : after each segment the partial transcript is saved
  [ state `partial <segments> <minutes covered>` ] so `acquire.transcript-text`
  already answers for the covered range. the final save replaces it.
- whisper holds the gpu lease across the segments of one job, released after the
  last one. a stall in the download keeps what is transcribed so far.
- each segment file removed once transcribed.

## 3 : prefetch : the next job downloads while whisper works

- while whisper works on job A, the next whisper job's audio is fetched
  [ at most one prefetch, never more than one download at a time ].
- the slot rules from the parking design stay : site \ caption jobs still run in
  between, a prefetched job waits for the gpu like a parked one.

## not in this step

parallel hls segment fetching [ throttling risk ], more than one whisper run.

## tests

extend test-media-step-6.pl and test-whisper-zenka.pl : progress parsing and the
stall deadline [ fake ffmpeg printing progress, then going silent ], segments
handed over in order with offsets, partial state and text for the covered range,
lease held across segments and released after, prefetch of the next job during a
whisper run, segment files removed. all media suites pass [ test-media-plugins,
test-media-step-2 .. 6, test-media-mpv-live, test-whisper-zenka ].

## rules

no sha, no json inside. internal time ntime. timers through base.interval.next.
command modules are named `<zenka>.cmd.<command>`. zenka.v7 command lists, access
lists, `bin/dev/gen-sub-whitelist`. lowercase comments, `[ brackets ]`, no ` ; ` in
log or reply text, perl 5.32, `bin/format-code -c` clean. plain open() in src carries
:encoding(UTF-8), octets need :raw.

do NOT sign, stage, commit, git restore \ checkout \ stash, start, stop or reload
zenki. do not touch files you did not change, nor deps placeholders, nor data/ai-mem,
nor .lua files. leave signature lines alone. finish with a short report : what
changed, what only a real run can show, open doubts.

#,,..,,,.,..,,.,,,...,,,,,,,,,,,.,,,,,,..,,,.,..,,...,...,...,,,,,,,,,,,.,.,,,
#RWIQX6LFFIMK2R7ZAZNY74H4Q7ZCWUASK2ZDK7E7TIPIFB2VWKNEHELSDNBZV6ZLOFI4KZBZJAAKM
#\\\|3ACZ552IFERRBSLHBMOSIKRPV4GCKYGNOOM7YYIDJ2YBU3HXY74 \ / AMOS7 \ YOURUM ::
#\[7]MYJREX2B5SZRYMOG3TSAWNVBXN6J4V6PDFYJIYIE7JOBLFLE6IBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
