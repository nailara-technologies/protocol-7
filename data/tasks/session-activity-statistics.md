# session activity statistics [ return chance for the cache keep-alive, graphs ]

status : IDEA 2026-11-28 -- owner agreed on the shape ; nothing built.

## why

the keep-alive pays when the owner comes back while the cache is warm :
k pings cost ~k x [ 0.1 C + F ] , a return saves ~1.9 C [ C context, F the
ping's own fixed cost ~1K ]. the context size matters little [ it sits on
both sides ] ; the return chance decides. today : a fixed cap [ 6 pings ]
and coding.cfg.keepalive_min_context [ 97K ].

## data [ read-only ]

- claude code transcripts [ ~/.claude/projects/*/*.jsonl ] : timestamps of
  the OWNER's messages only -- not tool results, notices, cross-session
  messages, compactions, keep-alive turns
- kimi sessions where they carry owner prompts
- the result and every graph stay OUTSIDE the repo [ personal rhythm data :
  a /data/<project>-data dir or the owner's private notes ] -- only the
  script and this note are tracked

## shape

- active stretch : owner messages with gaps < ~20 min, chained across
  sessions and projects
- breaks : short [ < 20 min ], nap [ 20 min - 1.5 h ], rest [ longer ]
- factors per break : length of the stretch before and of the last few
  together, weekday, start hour, day \ night
- model : P [ return within the next hour | idle h, stretch length,
  weekday, hour ] -- smoothed, sparse cells borrow from their neighbours
- known appointments [ the events reminders, eg. a video call ] : a planned
  absence with a known end -- keep caches alive across it [ return chance
  high at its end ], unless the model expects sleep right after [ a long
  stretch before, night, the usual pattern after that kind of event ].
  an appointment may carry an optional duration and an 'after : rest'
  hint from the owner. example : a call at 13:00, ~1 h -- bridge 12:40 to
  ~14:15 [ a reminder before it, the end plus a margin ]
- keep-alive rule : ping while P x 1.9 C > 0.1 C + F ; replaces the fixed
  cap and most of the size minimum
- graphs : stretches \ breaks over days, break against the stretch before,
  week x hour map ; neutral, kept with the data

## rules for the implementer

no sha, no json internally [ the jsonl is read at the edge only, numbers
leave ] ; output in native p7 config style ; lowercase comments with [ ]
brackets ; perl floor 5.32 ; never print transcript content, only times ;
no commit, no sign, no reload ; never touch files you did not change.

## done [ 2026-12-02 ]

changed : bin/dev/session-activity-stats [ new ] and this note. no src \ zenka
change, so no zenka.v7 \ whitelist entry.

- reads ~/.claude/projects/*/*.jsonl [ JSON::PP at the edge, prefilter
  before decode ], keeps owner turns only : drops tool results, sidechain \
  meta \ compact-summary turns, command \ notice \ reminder \ cross-session \
  keep-alive \ interrupt text ; resumed copies dedup by timestamp. content
  is never printed or kept
- stretches [ gap -g, 20 min ], breaks nap \ rest [ short = inside a
  stretch by definition, counted 0 ], stretch before + last three
- model : P [ return within 1 h | idle hour 0-11 after the gap, stretch
  class s1 < 1 h \ s2 < 3 h \ s3, day \ night by the idle point ] as
  survival, smoothed 1 2 1 over idle hours and shrunk to the idle-hour
  marginal [ weight 5 ] ; each cell marked ping \ off by
  P x 1.9 C > 0.1 C + F [ -c context K, default 150, -f fixed K, 1 ]
- output native config style, ntime stamps, in
  /data/protocol-7-data/session-activity [ -o, dir 0700, files 0600 ] :
  model.cfg, breaks.cfg, graphs.txt [ text graphs : days x 15 min, break
  kind x stretch before, week x hour ]
- checked : floor perl 5.32 -c, bin/format-code -c, a 30 day dry run into
  a scratch dir [ 3480 owner messages, 269 stretches, ~6 s ]. the default
  data dir is not written yet

needs a live look : the owner-message filter against real sessions [ -v
  prints the class counts ] -- relay \ chat-relay messages may use a prefix
  the filter does not know yet

open choices [ smallest version taken ] :
- keep-alive rule not wired into coding.keepalive.decide : the fixed cap
  [ keepalive_max ] and keepalive_min_context stay. next step : decide
  reads model.cfg [ a cfg path, opt-in ] and looks up the cell by idle
  time, stretch, hour
- weekday and start hour are not model factors yet [ only day \ night ] :
  too sparse at ~270 breaks a month, the week x hour graph shows them
- kimi sessions left out : ~/.kimi/user-history carries no timestamps
- appointments [ events reminders, duration, after : rest ] not built
- graphs are plain text, no image
- C default 150K and the 22-07 night window are guesses

#,,,.,..,,,..,...,...,,,.,..,,...,,,.,,,.,.,,,..,,...,...,,.,,...,.,,,.,,,...,
#SYA5645JHXEW7FLDMGFS4DLSJX6LD4QMF2ZLY6OSU3FPEG2AX4QWHULPID7GBCQ5SWKQI6I3PNBQY
#\\\|H5P2K5PXCFOEALLUKN7UACD7SANCW7EXLURMJWGES6D33NLXNFX \ / AMOS7 \ YOURUM ::
#\[7]BI7XKQ2PMVCUZK5PZQBQJVSA6CPP4SXWB63Z7WJQZZ32DSMYBYAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
