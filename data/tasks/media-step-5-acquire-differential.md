# media step 5 : acquire, the differential for lists and feeds

design : data/md/design/MEDIA-CHANNEL-SCANNING.md [ "the split", "base layer" ]. THIS
STEP IS THE BASE LAYER FOR LISTS AND FEEDS ONLY : no frames, no detection, no framing.

read first : data/tasks/media-site-plugins.md [ its rules still hold ], src/media.*
[ media.classify, media.resolve, media.feed.*, media.validate_result ],
src/plugin.media.* [ how a list kind returns entries with `id` \ `published` ],
src/content.cmd.add-entry, src/content.process_playlist_entries [ content plays media
page links through media.resolve ], and the acquire zenka : cfg/zenki/acquire/,
src/acquire.init_code [ an empty shell today : AnyEvent, AnyEvent::Curl::Multi --
take it over, drop what is unused ].

## channels

- a channel = one media LIST address [ a show page, an artist page, a channel page,
  a feed ], classified by media.classify as kind list. anything else is refused with
  the reason.
- the channel list lives in acquire's own data dir, native p7 format [ not json \ yaml ],
  one record per channel : address, label, target [ see "delivery" ], the ids already
  seen, the last visit and last change in ntime.
- commands [ command lists, access lists, gen-sub-whitelist ] :
  `acquire.channel-add <address> [ <label> ]`, `acquire.channel-remove <address|label>`,
  `acquire.channels` [ one line each : label, kind \ site, seen count, last change ],
  `acquire.visit [ <address|label> ]` [ visit now, all or one ].
- a freshly added channel marks its current entries as seen WITHOUT delivering them :
  only what appears after that is new.

## visits

- channels are visited in turns, never all at once [ at most 2 in flight ], each
  through media.resolve of its list address [ the plugins and media.feed do the
  fetching ].
- rhythm per channel through `base.interval.next` [ type `acquire-channel` with
  `minutes`, 13 preferred as the base, never 10 \ 600 s ] : a channel without news is
  visited less often [ up to a cap of a few hours ], one that just changed sooner. the
  state per channel is kept with the record.
- new = an entry id not in the seen set. seen sets are bounded [ the newest 500 ids ].
- a failed visit keeps the seen set, logs the reason once per reason, and backs off
  through the same interval state.

## delivery : content awareness

- target `content` [ default ] : each new entry's page link goes to the content zenka
  through `content.add-entry`, oldest first, route-send, never blocking. content
  resolves and plays it the way it already does for media page links.
- target `log` : only a log line per new entry [ label, title, published ].
- acquire never resolves stream addresses for delivery : those expire, content and mpv
  resolve at play time.
- content may not run : deliveries wait in a small per-channel queue and go out on the
  next visit, never lost, never duplicated [ an id counts as seen only after content
  accepted it ].
- cube access : acquire may call content.add-entry, the user may call the acquire
  commands.

## tests

bin/test-scripts/test-media-step-5.pl, no network : add [ list kind only, refusal
reason ], first visit marks seen without delivery, a later visit delivers only new ids
oldest first, failed delivery keeps them queued and unseen, seen set bound, failure
back-off and quiet-channel slowdown through base.interval.next, the record round trip
in the native format. existing media tests still pass [ test-media-plugins,
test-media-step-2 .. 4, test-media-mpv-live ].

## rules

no sha, no json inside. zenka.v7 module lists, command lists, access lists,
`bin/dev/gen-sub-whitelist`. timers through base.interval.next. internal time = ntime.
lowercase comments, `[ brackets ]`, no ` ; ` in log or reply text, perl 5.32,
`bin/format-code -c` clean. every plain open() in src carries :encoding(UTF-8).

do NOT sign, stage, commit, git restore \ checkout \ stash, start, stop or reload
zenki. do not touch files you did not change, nor deps placeholders, nor data/ai-mem.
leave signature lines alone. finish with a short report : what changed, what only a
real run can show, open doubts.

#,,,.,..,,.,,,..,,.,,,,,.,..,,,,,,,,,,.,,,,,.,..,,...,...,.,.,,,,,,,,,..,,,,.,
#46PSD4PAWDCVBGHC4DSUTY2OB5EJX7667EJ3RFT44CA7B3LRDVQ6V3JPYHFTEUUQR2E6BUDO3DMTQ
#\\\|7XFGKF4W46BJFPWUXZKSPDCOGSMRLFWZHXWQWFZB47LG7O3GYGS \ / AMOS7 \ YOURUM ::
#\[7]2MZQDMGY4O5ULY6BDAAQAVLGD3PQBEODLW7FI2YDYLS42KMQVAAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
