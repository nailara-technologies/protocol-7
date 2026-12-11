# media plugins step 3 : rumble through a hidden page

steps 1 and 2 are built : read data/tasks/media-site-plugins.md [ its rules still
hold ], src/media.* src/plugin.media.* [ house-mixes, youtube, generic ],
src/mpv.*media* , cfg/zenki/mpv/lua/p7-media.lua, and the web-browser zenka :
src/web-browser.init_code, web-browser.open_window, web-browser.cmd.load_uri,
web-browser.handler.request_starting_signal, web-browser.proxy_setup.

## why a page and not yt-dlp

rumble answers yt-dlp with 403 on every route [ its bot check ]. a real webkit page
passes : tested 2026-12-10 with a standalone webkit2 script, the page loaded, it
requested `https://rumble.com/hls-vod/<id>/playlist.m3u8?..` after about 8 seconds,
and mpv played that address directly [ 1080p h264, `--ytdl=no` ]. the page made 114
requests, most of them ads and tracking.

## 1. web-browser.cmd.media-capture

`web-browser.media-capture <page uri>` -> the first media address the page requests.

- an OFFSCREEN webview inside the web-browser zenka : never shown, never touching the
  visible window, its uri, waypoints or slideshow. one capture at a time is enough
  [ a second request waits or is refused with a clear reason ].
- sub-requests are not navigation : `request_starting_signal` only sees
  navigation-action. use the webview's per-resource signal [ resource-load-started
  on webkit2gtk 4.0 \ 4.1 -- check which exists for real ] and match the request uri.
- match : `.m3u8` first, then `.mp4` \ `.webm`, only from hosts of the page's site
  family [ a site table : rumble -> rumble.com, *.rumble.cloud ]. the first match
  wins, the view is destroyed at once, the address goes back as the reply.
- minimal loading : requests to hosts outside the site family are refused for this
  view [ ads, trackers ] -- the 2026-12-10 run needed none of them. if the page then
  never requests its stream, report that plainly : it decides whether the list must
  grow, do not guess hosts.
- a hard timeout [ `web-browser.cfg.media_capture_timeout`, 34 s ], the view always
  destroyed, also on error. a timeout is a reply with a reason, never a hang.
- proxy : the same rule as media step 2 -- `media.cfg.proxy` empty = no proxy for
  this view, whatever the environment says ; set = that proxy.
- command lists, access lists and gen-sub-whitelist as for any new command.

## 2. plugin.media.rumble

- classify : rumble.com \ www.rumble.com `/v<id>-<slug>.html` [ query dropped ] =
  video. `/c/<name>`, `/user/<name>` = list, but lists are out of scope here : undef
  for now. other rumble pages and look-alike hosts [ rumble.com.evil.net,
  evil.net/?u=rumble.com ] : undef. embed links `/embed/<id>/` = video.
- resolve at play time : ask `web-browser.media-capture` [ route-send, async, the
  zenka never blocks ], answer with the stream address and `player => direct`
  [ mpv plays the address itself, no ytdl hook ]. the address expires : never cache
  it beyond the one play.
- a failure [ timeout, refused, web-browser not running ] goes the paced way that
  exists, with the reason in the log. web-browser is on-demand : a resolve may start
  it, that is fine.
- quality : the m3u8 is a master playlist, mpv picks the variant ; pass the existing
  `media.quality.format` height limit as mpv's `hls-bitrate` \ height option where mpv
  supports it, else leave it to mpv and say so in the report.

## tests

bin/test-scripts/test-media-step-3.pl, no network : rumble classification [ video,
embed, list -> undef, hostile and look-alike hosts ], the match rules [ m3u8 before
mp4, foreign host ignored, first match wins ] as a pure function, the resolve path
with a fake capture reply [ success, timeout, refused ]. existing tests
test-media-plugins.pl test-media-step-2.pl test-media-mpv-live.pl still pass.

## rules

no sha, no json inside. zenka.v7 module \ plugin lists, command lists, access lists,
`bin/dev/gen-sub-whitelist`. timers through base.interval.next where they repeat.
lowercase comments, `[ brackets ]`, no ` ; ` in log or reply text, perl 5.32,
`bin/format-code -c` clean. every plain open() in src carries :encoding(UTF-8).

do NOT sign, stage, commit, git restore \ checkout \ stash, start, stop or reload
zenki. do not touch files you did not change, nor deps placeholders, nor
data/ai-mem. leave signature lines alone. finish with a short report : what changed,
what only a real run can show, open doubts.

#,,,,,...,.,.,...,.,.,,.,,,,.,.,,,.,,,.,,,..,,..,,...,...,...,,.,,,,,,,,.,,..,
#VX5TPIPPDL5EAAVX2BYN2SD7BCDQ6KKPM5JRRSYCNUOB2ZOZWMPZCL6U5AZHDJ3UHKHR77XOPMLYC
#\\\|R75KOHIB3YEZY3UIV5E2EK6STGZYGO3E2NCEA3OTUSQUJGOUZKU \ / AMOS7 \ YOURUM ::
#\[7]NEE7EYG32VMRS5YQTU5AAXX2HXMISRCESHYIUQTMIGTZ234ZEUDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
