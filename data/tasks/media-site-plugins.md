# media site plugins : one set, used by content and mpv

a media page link [ a dj mix, a video page ] can stand in a content playlist or
be given to mpv directly. site knowledge lives in plugins `plugin.media.<site>.*`,
the rest stays general. later steps : youtube, generic [ yt-dlp ], rumble, dynamic
quality, local statistics, sets of sources a fresh system knows [ psytrance dj
mixes ]. THIS TASK IS STEP 1 ONLY : shared core, house-mixes, content, mpv.

state 2026-12-11 : step 1 built ; step 2 built [ 32f9163a75 : youtube, generic,
quality command ] ; step 3 : rumble through the hidden web-browser page
[ yt-dlp gets 403 from rumble's bot check on every route ] ; step 3 built
[ d091c10614 ] ; step 4 built [ 0f98857b83 : feeds, jupiter broadcasting ] ;
step 5 built [ 1b459e2786 : acquire, the differential ] , follow-ups built
[ ca5b1cf29d rumble channel lists, default labels ; 6497ab499c ticker ] ;
state 2026-12-12 : step 6b-1 built -- the backfill scheduler [ acquire.backfill.* :
listed entries already seen without transcript, per channel record, newest first,
channels in turn, paced by base.interval acquire-backfill, only while no new
transcript work waits ; site \ caption sources only, entries that need whisper kept
as 'whisper later' ; `acquire.backfill` shows the counts ]. open : 6b-1b whisper
for the backfill through an idle-only gpu lease [ models : granted only without
holder and waiting, yielded at the first other request ], 6b-1c paging deeper than
a channel's first list page, 6b-2 the dedup tree branches ;
step 6 : transcripts -- the
site's own first [ <podcast:transcript> vtt \ srt in feeds, youtube captions through
yt-dlp --skip-download ], whisper [ ~/whisper-cuda, through the models gpu gate ] as
the catch-all fallback, one shape : timed segments per entry id, with the chapters.
step 6b later : transcripts backwards, very lazily -- new entries at once, older ones
one at a time going back through each channel's history, only while the gpu is idle
[ never while coding holds the lease ] ; site \ caption transcripts backfill fast,
whisper slowly. every episode becomes a branch of the semantic dedup tree, its chapters
sub-branches, repeated content merges with all sources kept. a technical show grows
into a knowledge base [ "when did they first talk about this, what changed since" ],
a plug-heavy show into a database of plugs and their segues -- near-verbatim repeats,
so plugskip recognizes a transition at its first sentence.
free from the same branches : while an episode plays, the other episodes that touched
the topic being discussed right now are listed live [ episode, minute, chapter ]. and
the semantic graph over all recent content lets the network learn by itself what may
be worth discovering -- topics converging across channels, a source nobody watches yet.

audio-only entries without a picture of their own get an audio icon : the live recipe
`audio.spatial-purr-icon <audio path>` [ waveform render, rotation stack, trace ;
the povray glass cylinder works but needs refinement before it improves the look --
the flat recipe stays the default until then ], made from the temp wav acquire already has
for whisper, before it is removed -- no extra download. shown in the content list,
the ticker, the `deduplicated` summary, and in mpv while audio plays alone.

step 7 later : a read-aloud fallback -- when filtering a show fails partly or fully
[ the loudest channels ], the cleaned transcript is read by a lovable female elf
voice [ local tts ] instead of playing the audio. cleaning first : plugs, ads and
sponsor reads cut from the transcript [ marked segments, the chapters help ], the
cut parts listed, never silently lost. general : any show whose delivery is tiring
[ for whatever reason ] can switch to it, per channel. as text it can also be
rephrased : common distortions [ loaded framing, repetition, fear hooks ] turned into
plain statements, or for fun buzzwords swapped for funnier versions in context. a
rewrite is always marked as a version, the original segment one step away.
bad sound is caught on detection, never the default to sit through : a short audio cut
[ the sample acquire takes anyway ] measured for clipping \ distortion, uneven
loudness and noise. alternatives offered in order of change : repair in mpv [ audio
filters such as dynaudnorm \ loudnorm \ afftdn, per file ], then read-aloud, then the
text. offered through the ticker line [ later the menu ], never forced. medium cases :
ladspa plugins loaded only when needed [ mpv lavfi `ladspa=file=..:plugin=..` ] --
multiband compression, de-essing, spectral denoise, eq. later as a filtering audio
buffer zenka : named profiles [ filter chains with parameter ranges for typical
problems ], feedback from measuring the output mapped onto curves that ease the
parameters, a working profile remembered per channel as its next start.
speaker leveling [ owner 2026-12-13 : ESSENTIAL, episodes get skipped for it ] : the
common case is hosts at a normal level and a guest far too quiet [ remote guests,
e.g. the Typical Skeptic channel : its latest episode [ #2929 on rumble, 2026-12 ] is the reference case, quiet guest without distortion ] -- one volume can not fix it, the hosts get too loud. first
step : mpv `dynaudnorm` with a short frame and a capped max gain [ per channel
profile ] levels it live. the exact step : acquire already has the audio and the
whisper segments -- measure loudness per segment [ ebur128 short term ], group the
quiet runs [ a speaker change by level, later by voice embedding ], derive a gain map
and write a leveled copy with ffmpeg in the idle backfill [ cpu only, like the
sections pass ], played in place of the original, the original kept. worst case [ too
quiet AND distorted ] : gain only raises the noise -- offer the read-aloud \ elf voice
recreation of that speaker's segments from the transcript.
whisper as a second client : a quiet guest may be cut as silence by vad \ silence
thresholds before whisper sees it, or transcribed worse near the noise floor. check on
#2929 first : gaps or short segments in the guest parts, words per minute guest vs
hosts. if it suffers, leveling runs BEFORE whisper : one leveled copy, transcription
and playback both use it.
measured 2026-12-13 [ #2929, large-v3-turbo int8 on cpu ] : vad_filter on lost 9.5 % of
the words, all in the quiet guest parts [ minutes 36, 65, 73-75 : full sentences without
vad became fragments with it ]. so : no vad on unleveled audio ; leveling before whisper
is confirmed useful. cpu speed ~1-1.4x realtime : fine for the backlog, not for new episodes.

read first : how existing plugins are loaded and reloaded [ plugin.usage.*,
plugin.storage.*, plugin.events.* and the base plugin loader ], the whole content
zenka [ `content.process_playlist_entries`, the mime type handlers,
`content.handler.weather_urls_reply` : an entry that expands into several ],
`mpv.get_playlist` and its reply handler, `mpv.cmd.play \ append \ append-play`,
`<mpv.audio_params>`, existing async http helpers, cube access.zenki.

## core `media.*`

- `media.classify( url )` : pure, no network, quick. returns undef or
  { site, kind => audio | video | list }. called for every playlist entry.
- `media.resolve( url, callback )` : async, never blocks the zenka, a timeout
  with a clear error. returns { url, kind, title, artist, length, image } or an
  error. never cached on disk : stream addresses expire.
- results of another host are UNTRUSTED : only http(s) addresses, no control
  characters or newlines, nothing a shell or an mpv command line could take as
  an option or a second command. size limit on replies.
- no proxy for media unless configured : `media.cfg.proxy` [ default none ], the
  proxy variables of the environment do not apply. resolving and playing use the
  same way out.

## plugin.media.house-mixes

page `https://www.house-mixes.com/<artist>/<mix>` -> GET
`https://api.house-mixes.com/api/Mixes/<artist>/<mix>` [ json, at this edge
only ] : `mp3Url`, `name`, `artistUsername`, `length` [ mm:ss, also > 60 min ],
`imageUrl`. names such as /mixes/ /genres /magazine/ \ /sitemaps/ are no artists.
an artist page is kind list : `/api/Mixes/artist/<artist>?limit=20` [ json list ].
only mixes with `visible` true. no login, no cookies, one request per entry,
no request loops.

## content

- an entry that classifies as audio \ video gets that type WITHOUT the http mime
  type request [ else the page counts as html ]. the playlist keeps the PAGE link.
- kind list expands as the weather entries do, zenka subnames stay correct.
- everything else as before, byte for byte the same replies.

## mpv

- `get_playlist` asks for `video audio`. an entry that classifies is resolved
  just before it plays, not when the list is loaded.
- a failed entry : log once, go on with the next, never a fast loop when all of
  them fail [ base.interval.next ].
- `mpv.play <page link>` works the same. title and artist shown instead of the
  file address.
- no media link : behaviour unchanged. leave the ytdl format alone, that is step 2.

## rules

call helpers by their REAL runtime names [ many src/base.x files run as
`<[x]>` ] : grep how others call them. zenka.v7 module lists, access lists and
`bin/dev/gen-sub-whitelist` where needed. test
`bin/test-scripts/test-media-plugins.pl` with a saved sample reply, no network,
also hostile replies. lowercase comments, `[ brackets ]`, no ` ; ` in log text,
perl 5.32 floor, no blocking calls, `bin/format-code -c` clean.

do NOT sign, stage, commit, git restore \ checkout \ stash, start, stop or reload
zenki. the tree holds other unfinished work [ bin/p7-deps, protocol-7-menu files,
deps placeholders ] : do not touch it. leave signature lines alone. finish with a
short report : what changed, what only a real run can show, open doubts.

#,,..,,.,,,,.,...,...,,.,,,,.,.,,,,..,,,.,,,.,..,,...,...,,,.,,,.,,,.,...,...,
#ZVUIP56L3ROWXCVXCRQ35CVI6JOIM7QUV72ZFFS46RWSNRNOCJUOXAFGDSR5MPYDQYBDJZ7CIWIC6
#\\\|JJXGQIPJF5VAHGB7R7YFW42UP53OW2KH6FMUQGGMMDU5UHW4JT2 \ / AMOS7 \ YOURUM ::
#\[7]GJN2AJMX7FFC3UKDBOIRP45TFZ35K2YAPX7Y5AZN3SHSJWGX4WDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
