# media plugins step 4 : feeds, jupiter broadcasting

steps 1 - 3 are built : read data/tasks/media-site-plugins.md [ its rules still
hold ], src/media.* src/plugin.media.* [ house-mixes is the model : an api, async
clients.https.get, no page scraping ], src/mpv.*media* ,
cfg/zenki/mpv/lua/p7-media.lua, and the rss-ticker zenka [ src/rss.ticker.* ,
cfg/zenki/rss-ticker/ ] : it already parses feeds with XML::Feed.

## 1. media.feed : one feed reader for all media plugins

- `media.feed.read( url, callback )` : async through clients.https.get [ never
  blocking ], XML::Feed at that edge only [ rss and atom ], body size limit, hard
  timeout. every entry becomes the step 2 result shape : `page_url`, `url` [ the
  enclosure \ media link ], `title`, `kind` [ audio | video by the enclosure type ],
  `id` [ the entry guid, stable ], `published` [ ntime, undef when missing ],
  `live` [ none ]. every entry through media.validate_result, the newest 20.
- a short cache per feed url [ `media.cfg.feed_cache` minutes, 13 ] so a list
  and a following play do not fetch twice.
- rss-ticker keeps working unchanged : do NOT move or rewrite its code in this step.
  note in the report what of rss.ticker.* could later use media.feed instead.

## 2. plugin.media.jupiterbroadcasting

sites : jupiterbroadcasting.com \ www, jupiterstation.live, extras.show.
- the live page `/live/` [ and `/live` ] : resolve through
  `https://www.jupiterbroadcasting.com/live.json` [ a small json api, read at that
  edge only ] : `audio_url` = the live audio stream, `player => direct`, `live =>
  now`. the video stream `https://jupiter-hls.secdn.net/jupiter-channel/play/
  jupiter.smil/playlist.m3u8` [ answers with a redirect ] is the video choice when
  the playing mpv shows video [ not an `audio` subname instance ] -- keep both in a
  small site table, not spread through the code.
- an episode page `/show/<show>/<number>/` = video \ audio : its file comes from the
  all-shows feed `https://jupiterstation.live/rss` [ enclosures ], matched by the
  episode link \ guid, else by show + number in the title. not found : a plain
  failure with the reason, never a guess.
- a show page `/show/<show>/` = list : the feed entries of that show, newest 20.
- `live.json` also lists `latest_episodes` : usable as a fallback list.
- look-alike and hostile hosts [ jupiterbroadcasting.com.evil.net,
  evil.net/?u=jupiterbroadcasting.com ] : undef. other pages : undef.

## tests

bin/test-scripts/test-media-step-4.pl, no network : saved samples under
data/test-fixtures/media/ [ a trimmed real feed and live.json, real field names,
content shortened ], feed parsing [ rss + atom, missing dates, broken xml, huge
body ], classification incl. hostile hosts, live audio vs video choice, episode
matching, list newest 20. existing media tests [ test-media-plugins.pl,
test-media-step-2.pl, test-media-step-3.pl, test-media-mpv-live.pl ] still pass.

## rules

no sha, no json inside [ json only at the live.json edge ]. zenka.v7 module \ plugin
lists, command \ access lists, `bin/dev/gen-sub-whitelist`. timers through
base.interval.next where they repeat. lowercase comments, `[ brackets ]`, no ` ; `
in log or reply text, perl 5.32, `bin/format-code -c` clean. every plain open() in
src carries :encoding(UTF-8), octets need :raw.

do NOT sign, stage, commit, git restore \ checkout \ stash, start, stop or reload
zenki. do not touch files you did not change, nor deps placeholders, nor
data/ai-mem. leave signature lines alone. finish with a short report : what changed,
what only a real run can show, open doubts.

#,,..,,..,,,,,..,,,,,,,.,,,,,,.,.,,,,,.,,,,,.,..,,...,...,.,.,,.,,,,,,.,,,,,,,
#CMVA2OIYNCL3ADSMYSBBXJXCX5CVTOOCQO7FM5FARL4DRINDNSKS5JTUNFLG3PQ3CV7HF4LISRYGW
#\\\|GADONQXS6X45PBWE4G67QEV44NYLVRPSARA25M74Q2HEFTCXAGI \ / AMOS7 \ YOURUM ::
#\[7]LTZFCURJWEWQW422TH2LZ2E7AANMG3HXEKD5SHG2JIRXEMSEAEBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
