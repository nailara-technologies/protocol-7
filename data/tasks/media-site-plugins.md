# media site plugins : one set, used by content and mpv

a media page link [ a dj mix, a video page ] can stand in a content playlist or
be given to mpv directly. site knowledge lives in plugins `plugin.media.<site>.*`,
the rest stays general. later steps : youtube, generic [ yt-dlp ], rumble, dynamic
quality, local statistics, sets of sources a fresh system knows [ psytrance dj
mixes ]. THIS TASK IS STEP 1 ONLY : shared core, house-mixes, content, mpv.

state 2026-12-11 : step 1 built ; step 2 built [ 32f9163a75 : youtube, generic,
quality command ] ; step 3 : rumble through the hidden web-browser page
[ yt-dlp gets 403 from rumble's bot check on every route ] ; step 3 built
[ d091c10614 ] ; step 4 next : feeds, jupiter broadcasting.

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

#,,,.,,..,..,,...,,,.,...,.,.,.,.,,,.,,,.,...,..,,...,...,,,,,,,,,...,.,.,,,.,
#SSHTYPTTLNSHOQTUOMLZXN6IXXHF7EQN6BZ7ZYNJ2OPXJCXYZTVE6UDKCIS256IX6GT7L4BH2IFC6
#\\\|5ZVC6NFIHDX7JTGX6MNG2YACZUEO2VQV2NZ27WSN7F5DYUTLLNC \ / AMOS7 \ YOURUM ::
#\[7]SL5BEY35ZJHSEUY557Y63JWMNZ4ZMLPMTKSSMNLC6YCHYKCXXYBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
