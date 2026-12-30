# console search -- one engine, three faces

[ brief 121, 2026-12-29 \ brief 124 : levels, windows, anchors, tail, notes ]

all zenki write one combined console : `/dev/shm/.7/STDOUT/<cube-id>`. before this the only way to search it was
grep + sed by hand. a user wants the colours with the matches highlighted. coding models and forensics zenki want plain
records. p7-log and v7-zenki planned console features of their own. all of them sit on one engine, so there is
never a second parser of the console format.

```
                    sources                     engine                        faces
  /dev/shm/.7/STDOUT/<cube-id>  ─┐                                   ┌─ colour : raw escapes + confined match bg
  p7-log files [ next layer ]   ─┼─ bounded read from the end ─ parse ─ filter ─┼─ plain  : `: <pos> : <host>.<zenka> : <text>`
  a tail [ tail_read, built ]    ┘                                   └─ data   : the record hashes [ zenki, tests ]
```

## where the engine lives : `AMOS7::Console::Search`

`data/lib-path/pm/AMOS7/Console/Search.pm`, not a set of `src/` modules. the reason is who has to call it :

- `bin/console-search` and any forensics script run **standalone**. they cannot load `src/` modules [ the loader,
  `%code` and the `<[ ]>` syntax only exist inside a zenka ].
- zenki load an AMOS7 pm the usual way [ `<[base.perlmod.load]>->('AMOS7::Console::Search')` ] and call it by its
  full name. the full name matters because all modules share one package, so short imports would collide.
- the engine keeps no state, uses no timers and needs nothing from `%data`. nothing in it needs the zenka runtime.

## the console format [ what the parser reads ]

each zenka line is written by `base.log.format_entry` with the prefix from `log.format_name` \ `log.name_template` :

```
<name colours>. <host>.<zenka><pad> .<gap colours> <text colours><text><reset>
<name colours>. <host>.<zenka><pad> .<reset>:<text>          [ some early \ loader lines : '.:' ]
```

- `<host>` has no dots. `<zenka>` may have them [ child zenki : `weather.child` ]. the padding is always followed by
  ` .`.
- banner lines [ start-up box, version line ] have no name and end in `\r`. they are kept as records with an
  undefined host \ zenka. they are never dropped.
- v7-zenki wraps a child's non-standard output [ no escape \ no '.' first : perl warnings, devmod lines ] as
  `. : <zenka>  <text>` [ `v7-zenki.handler.process_output_line` ]. these parse with no host \ zenka and level
  unknown : a `zenka=` or `level=` filter leaves them out.
- the colours are 24-bit sgr [ `38;2;r;g;b` \ `48;2;r;g;b` ], plus `0`, `1` and palette forms. any other csi
  sequence is stripped from the plain text.
- the file is a **ring** [ `v7-zenki.callback.stdout_log_rotate` : at 256k it is trimmed in place to whole lines
  totalling at most 128k ]. trims keep the inode and never cut a line or a utf-8 sequence. the file text carries no time.

## line ring

`v7-zenki.stdout_log.lines` shifts in sync with the file : one `[ ntime, byte length ]` entry per newline, including
every newline of a multi-line write. `overrun + array index` is the zero-based absolute line number. existing lines on
start get `[ undef, length ]` once, and direct writes found by a size check are resynced with unknown time and a logged
gap. a flood doubles `max_size` up to `max_size_initial * widen_factor` [ default 8 ] with one loud console line, then
trims normally at the cap. there is no throttling.

`v7-zenki.console-search stamp=<ntime-b32> [ window=<n> ]` binary-searches native ntime, reads that line range from
the file and returns absolute lines. `ring-view=1` returns the `file.line_map`-shaped text view with absolute line,
byte offset and ntime-b32. `bin/console-search -stamp` asks this command through p7c first and uses
`AMOS7::Console::Resolve` when v7-zenki does not answer.

## records [ native fields, no json ]

```
pos       byte offset of the line start in the source   [ valid until the next ring trim ]
host      node name, undef on lines without a name
zenka     zenka name [ dots kept ], undef likewise
text      the message, escapes stripped, the one separating space removed, trailing space trimmed
plain     the whole line without escapes
raw       the whole line as written [ decoded utf-8 ]
spans     [ start, end, fg, bg, bold ] over plain, end exclusive, colours as '2;r;g;b' \ '5;n' \ 'c;n' strings
hits      [ start, end ] match ranges over plain
text_at   offset of the message in plain [ named lines only ]
level     log level read from the colour of the first message character, undef = unknown
context   set on a window line that is no match itself
gap_before set on the first record of each later window group
time      undef in ordinary console search : the line ring supplies it to stamp \ ring-view readers
```

## filters

- `pattern` : **literal** by default, a perl regex only with `regex => TRUE`. `nocase` ignores case. zero-length
  matches give no hit.
- `zenka`, `host` : globs [ `*`, `?` ], anchored. `weather.*` matches the child zenki.
- time window : console lines have no time, so the window is a **position** window instead, `from` \ `to` byte
  offsets. a `from` on a line start keeps that line, a `from` inside a line drops the cut part. positions found by
  one call stay valid for the next call until the ring trims [ the size shrinks, a call can notice that ].
- `last` : the newest N **matching** records [ default 13 ], always returned oldest first. after an anchor
  without `last` the faces use the cap [ 233 ], and the header says ` [ limit N reached ]` when the limit was reached [ older matches may exist ].
- `level` : `0`, `0-1`, `<=1`, `>=2`, `2-`. a line whose colour is no level style [ banners, devmod lines,
  the `.:` loader lines ] is level **unknown** : kept without a level filter, dropped with one.
- `window` \ `window_zenka` : N lines before + after each match. overlapping or touching windows merge,
  `separator_line` [ `: --` ] goes between groups. context lines bypass the filters, `matches` counts matches
  only. `window_zenka` counts the window in that zenka's own line sequence, so adjacency is judged there.
  a window search reads the whole range [ the ring is small ], windows never cross `from` \ `to`.

### log levels : one palette table

the level is only in the colour. the colours and the level styles live in one table,
`AMOS7::Console::Palette` [ `data/lib-path/pm/AMOS7/Console/Palette.pm` ] :

- `bin/Protocol-7` builds `%colors` from `%RGB` [ `p7_load_perl_modules` requires the module, before any log ].
- `src/base.log.format_entry` styles a level from `@LEVEL`. its early log paths [ `log.noerr`, `log.string`,
  `log.fmt`, before `base.log` exists ] take their fg from `early_fg`.
- the engine reads a level back with `level_of( fg, bg, bold )` over the same table.

```
level 0   bold + B02 + p7_fg_0003        early level 0   B00 + p7_fg_0002
level 1   B01 + p7_fg_0004               early level 1+  B00 + p7_fg_0004  -> unknown [ 1 \ 2 \ 3 look alike ]
level 2   B01 + p7_fg_0001
level 3+  B01 + p7_fg_0000
```

a pm and not a src module, because `bin/Protocol-7` needs it before the loader and the engine runs standalone.
the log writers and the engine share it. other ui code [ e.g. `AMOS7::TERM` ] still has rgb values of its own.

### anchors : `from=` \ `to=` take more than positions

```
<pos>                   a byte position [ as before ]
zenka-start:<zenka>     that zenka's newest start in the console
note                    the newest note line
note:<name>             the newest note of that name
note:<ntime-b32>        that one note
```

`from=` keeps the anchor line, `to=` ends before it. `resolve_anchor` gives the position and a notice line.

the start lines, found in the source, newest wins :

- `< awaiting init-code on stdin` : the zenka's own first line [ `bin/Protocol-7`, log.noerr ].
- `<zenka> zenka started [ pid : N ]` : v7-zenki [ `src/v7-zenki.zenka.start` ].
- fallback when neither is in the ring : `instance verification [KEY:..]` [ `src/base.cmd.verify-instance` ], with
  a notice : it comes after init, the init lines are before it.

all of them are matched on the zenka field plus anchored text, so a message text cannot fake a start. no start in the
ring = an error, never the whole ring.

the anchor words reuse `from` \ `to` : `since` \ `until` do not pass is-true \ harmony, `zenka-start` does.

## bounded reads

the file is opened `<:raw` and read **backwards** in blocks of 64k. each complete line is decoded on its own
[ `Encode` with replacement, so a cut utf-8 sequence in an externally supplied file costs one replacement character,
never a die ].
the scan stops at `last` matches or at the byte `budget` [ default 1 MiB, more than the whole ring ], whichever
comes first. a line that crosses a block border is carried into the next block. the line left over when the budget
runs out is dropped, never half-parsed. memory use stays at about one block plus the records found.

## faces

### colour [ users ]

`render_colour` walks the raw line once. when a match starts it inserts the highlight background
[ `48;2;121;76;0`, amber ]. when the match ends it inserts `reset` + the exact state that was active at that point
[ bold, fg, bg ]. a colour change **inside** a match is followed by the highlight again. the highlight therefore
covers the match and nothing else, and the line's own colours continue unchanged [ console-highlight-confined ].
the header line has a fixed shape :

```
: console-search : 3 matches : 'offline'
: console-search : 0 matches : 'offline' [ budget reached ]      <- the detail appears only when it carries signal
```

- `p7c v7-zenki.console-search <pattern> [ zenka=<glob> ] [ host=<glob> ] [ last=<n> ] [ plain=1 ] [ nocase=1 ]
  [ level=<spec> ] [ window=<n> ] [ window-zenka=1 ] [ from=<anchor> ] [ to=<anchor> ]` : v7-zenki owns it,
  since v7-zenki writes the file and knows its path.
  - a pattern is optional once `zenka=`, `level=`, `from=` or `to=` is given.
  - `level<=1` \ `level>=2` are peeled too. a shell reads `<` as a redirect : quote the word, or write `level=0-1`.
  - `window` is capped at 34.
  - options are peeled off only as **known** `key=` words. the rest is the pattern, spaces kept. a `--` word ends
    the options.
  - `last` is capped at 233.
  - **literal patterns only** : a runaway regex would stall the zenka that supervises every other zenka.
- `bin/console-search [ -options ] <pattern>` : the terminal front end.
  - `-zenka -host -level -window -window-zenka -last -budget -from -to -re -i -plain -id -file`.
  - `-tail [ <pattern> ]` : the tail face, below.
  - `-note <name> [ <text> ]` and `-notes ..` hand over to `p7c v7-zenki.console-note` \ `console-notes`.
  - regex is allowed here, because it runs in the caller's own process.
  - several cube ids : the newest console is used, with a note on stderr.
  - exits 1 on no match, 2 on an error.

### plain [ coding models, forensics zenki ]

`render_plain` gives one line per record, with no escapes and control characters turned into spaces :

```
: 309297 : host-a.external : [4242] offline : 'peer-x' : 'task.next'
: 0 : - :   protocol-7 srccode ver. : ...
```

it is reached with `plain=1` on the command and `-plain` in `bin/console-search`. the fields are position [ then time
once a source has one ], name, text.

### data [ zenki, tests ]

`search(..)` returns the result hash itself : `records`, `matches`, `lines`, `bytes`, `budget_hit`, `size`,
`path`, `error`. a zenka that wants to fold, group or count works on those records. it never re-parses text.

### tail [ users, built ]

`bin/console-search -tail [ -options ] [ <pattern> ]` prints new lines as they arrive, highlighted, through the
same filter as `search` [ `_matcher` : one filter, one parser ].

- `tail_open` sets a cursor at the end, `tail_read` returns the new complete lines. an incomplete last line waits
  for its newline.
- the cursor keeps the 377 bytes before it and checks them on every read. a ring trim [ in place, the same inode ]
  changes them : the cursor moves to where those bytes are now [ `ring trimmed, cursor moved` ], or, when they are
  gone, reads from the start [ `ring trimmed past the cursor, a gap` ].
- another inode = a replaced file : read from its start. a newer cube id [ a cube restart ] : the tail moves to the
  newest console, unless `-id` pinned one.
- the delay between reads comes from `base.interval.next` itself. the script translates the src modules
  `base.interval.next` + `base.interval.rhythm.non-linear` through `AMOS7::Protocol::P7Syntax` [ as the tests do ]
  and reads the rhythm of type `console-tail-read` from `cfg/zenki/v7-zenki/zenka.v7` [ start 0.233, factor 1.3,
  cap 2.7 + jitter ]. new lines reset the rhythm to its start. there is no literal interval.

## notes [ marks that carry a text and outlive their console ]

```
p7c v7-zenki.console-note [ agent=<label> ] <name> [ <text> ]
p7c v7-zenki.console-notes [ <name> | <ntime-b32> | <branch> ] [ begin=<ntime-b32> ] [ all=1 ] [ words=<text> ]
p7c v7-zenki.console-notes archive [ .<kind> ]                          ## archived notes ##
p7c v7-zenki.console-notes archive <ntime-b32> <kind> [ <resolution> ]  ## close ##
p7c v7-zenki.console-notes branch <ntime-b32> <branch>                  ## move ##
bin/console-search -note <name> [ <text> ] \ -notes ..
```

- a note = an ntime-b32 id [ `base.ntime.b32` ], a name, the console id, the byte position, the caller and an
  optional text [ one line, escapes \ control characters removed, 377 characters at most ].
- v7-zenki writes one visible console line, level 1, whatever the console verbosity [ `base.log.forced_console` ] :
  `note <name> <ntime-b32> <text>`. a person reading the console sees it, and `from=note..` finds it.
- the anchor uses the visible line, not the stored position : a ring trim moves every position. a note whose
  line is gone from the ring : its console id is the current one = position 0 with a notice, another console id =
  refused [ FALSE, `its console <id> is gone` ]. listing and text search work for every note. that fallback
  needs the store, so only `p7c v7-zenki.console-search` has it : `bin/console-search -from note..` reads the
  console only and says `not in this console`.
- names : lowercase [ never an ntime-b32 ], `archive` \ `branch` \ `notes` reserved.
- caller : the session user from the transport [ `base.session.user` ]. a routed call arrives as the cube session,
  so `agent=<label>` adds a **claimed** label : `cube:agent:claude`.
- branches : `notes.<name>` by default. `branch` moves a note under a contextual branch [ `notes.zenka.tts.<name>` ],
  the id stays, a lookup by id finds it after a move, `console-notes <branch>` lists a branch.
- closing = archiving, never deleting : `notes.archive.<kind>.<branch without notes.>`, the original branch kept
  as `origin`, plus the closing ntime-b32 and an optional resolution line [ e.g. the fixing commit ]. kinds from
  `v7-zenki.cfg.console-notes.kinds` [ bug-fixed \ completed \ superseded \ dropped \ obsolete, every word
  passes is-true \ harmony ]. archived notes leave the default list, `all=1` takes them into a text search.
- listing lines have a fixed shape, newest first :

```
: console-notes : 2 notes
: <ntime-b32> : notes.zenka.tts.other : NIW7OAQ : cube : second note
: <ntime-b32> : notes.archive.bug-fixed.findings : QQQQQQQ [ gone ] : cube:agent:claude : the tts hold leaks : closed <ntime-b32> bug-fixed : commit 1234abcd
```

- the store : `<var>/v7-zenki/notes/console-notes` [ `base.path-set-up.check-zenka-paths`, sub dir `notes` ],
  native lines, written by temp file + rename, read by `AMOS7::Console::Notes::parse_store`, **never** by the
  config loader [ note text stays data ] :

```
<id> name=<name> branch=<branch> console=<cube-id> pos=<n> caller=<word> [ closed=<b32> kind=<kind> origin=<branch> ]
<id> text <one line>
<id> resolution <one line>
```

- grants : `access.cmd.usr.<zenka> = v7-zenki.console-note v7-zenki.console-notes` in `cfg/zenki/cube/access.zenki`.
  grants are per command, so who may list and who may archive \ branch cannot be told apart while both are words of
  `console-notes`. none are added here.

## ntime-b32 as the correlation id [ built, brief 125 ]

one ntime-b32 stamp names one moment across all sources. console notes, p7-log lines and todo items carry it
already, and each of them holds the current time implicitly. `AMOS7::Console::Resolve`
[ `data/lib-path/pm/AMOS7/Console/Resolve.pm`, beside the engine ] takes a stamp and returns native records
`{ source, file, position, place, text, time }`.

| source | carries the stamp | resolved by |
|---|---|---|
| console notes | the note id | `AMOS7::Console::Notes::find_note` on the store, any branch, the archive included. the same ntime written with another precision matches too |
| console | native ntime in the v7-zenki line ring | the v7-zenki command binary-searches the ring and reads its line range. the standalone fallback uses 1. the visible note line `note <name> <id>` 2. the text of a matched p7-log line, same host + zenka 3. the nearest visible note line, marked `approximate` |
| p7-log files | `<ntime-b32> <instance> <level> <text>` per line [ `p7-log.add_line` ] | files that ended before the stamp are skipped [ mtime ]. a valid sparse time map seeks to the last checkpoint before the window, then uses the bounded forward scan. old logs get a reader-built map on demand. absent, disabled or stale maps use the original bisection. `exact` = the same decoded ntime, `mention` = the stamp in the text, `near` = within the drift [ 1.3 s, 13 kept per file ] |
| xz containment | the same line format | `<log>.containment.<unix open time>.<pid>.<n>.xz` : candidates by open time and mtime. a stream map records its first uncompressed line and lets the resolver skip streams already past the window. streaming remains capped at 4 MiB decompressed per file |
| todo items | `added`, `done_at`, `references` | `bin/todo show <id>` resolves each reference |

stamps are never compared as strings : the precision differs [ todo 10 characters, p7-log 15 ] and ascii order is
not base32 order. they are decoded [ `AMOS7::NTIME::b32_to_ntime` ] and compared as numbers. a valid reference
decodes and falls between 2002-06-05 and 2100, because plain uppercase words can decode.

one byte budget [ 8 MiB ] and one file cap [ 233 ] cover all sources. the header says `[ budget reached ]` `[ file cap reached ]`. an unreadable notes store is its own notice, never a silent no match.

faces : `bin/console-search -stamp <ntime-b32> [ -window N ] [ -file \ -id ]`, `bin/todo add -reference
<b32>,.. \ reference \ unreference \ show`. `⌖` in the todo list marks an item with references. the env names
`P7_NOTES_PATH`, `P7_LOG_DIR`, `P7_CONSOLE_DIR`, `P7_CONSOLE_PATH` point the resolver at other paths
[ tests, copies from another host ]. the v7-zenki command word is `stamp=` and uses the line ring directly.

## sparse time maps [ built, brief 127b ]

plain p7-log files, xz containment streams and the console's line-map-shaped view use the same hybrid tuple : decoded ntime, byte offset of the **line start**, absolute line number or `-` when that number is unknown. on disk the native format is append-only during normal writes :

```
source <device> <inode>
prefix <b32>
<changing-b32-tail> <line-start-offset> <line-number-or->
prefix <next-b32>
<changing-b32-tail> <line-start-offset> <line-number-or->
```

the prefix is the stamp except its last four characters. a new `prefix` header starts a segment when the stamp leaves that prefix. readers restore the full stamp and compare decoded ntime numbers, never base32 strings. `source` identifies the file whose map this is. plain readers also reject checkpoints beyond the file size and verify the selected checkpoint's stamp. xz offsets address uncompressed lines, so xz validation uses source identity without comparing those offsets to the compressed size.

`p7-log.add_line` writes `<log>.time-map` beside the log. a new log counts from line 1. an existing log without a map starts at the current end on its next append, with `-` for the unknown absolute line number and no legacy-file read. stamp resolution uses the byte offset, so these maps work immediately. a later full reader-built map has absolute line numbers. after the first checkpoint, `p7-log.time-map.seconds` [ default 1 ] or `.bytes` [ default 65536 ] since the last checkpoint triggers the next append. only checkpoints are written, never log payloads. `p7-log.time-map.recent` keeps the newest `.entries` [ default 233 ] in ram as file, stamp, decoded ntime, offset and line, so a recent reader can seek straight to page-cached lines.

containment writes one forced checkpoint per xz stream, naming its first uncompressed line at offset 0 and line 1. this is cheap with the existing stream state and lets resolution jump directly to or skip a stream. when `AMOS7::Console::Resolve` needs an old plain log without a map, `AMOS7::Console::TimeMaps` builds one only when the map directory is writable and the log fits in half the remaining byte budget. other cases use bisection directly. a short or replaced source invalidates its map and resolution falls back to bisection.

## next layers [ named, not built here ]

each layer adds a **source** or a **face**. none of them adds a parser.

### p7-log query

p7-log writes its own files, plus xz containment streams for fast repeating lines [ `p7-log.containment` ]. their
lines start `<ntime-b32> <instance-id> ..`. the layer adds one source reader to the engine :

```
search( source => 'p7-log', log => <name>, .. )          ## same filters, same result hash ##
  parse : time = ntime, instance = id, host \ zenka from the log name, text as now
  xz    : containment streams decoded in blocks [ no whole-file reads, the same budget counts decoded bytes ]
  time  : with a real time field, from \ to accept ntime as well as positions
```

the face is a `p7-log.query` command : the same option words as `console-search`, colour and plain faces from this
module.

### v7-zenki console expansions [ detach \ re-attach, interactive ]

[ SELF-CONTAINED-ZENKA-VISION §6 \ §7, V7-HOT-SELF-RESTART detach section ] once the stdio of a zenka is a pure data
channel, its console lines reach the combined console through v7-zenki only. a roaming zenka keeps a gap while it
is detached. the expansions use the engine like this :

```
follow    : built as the tail face [ tail_open \ tail_read ], see above
re-attach : the returning zenka's buffered lines get the same records, marked by a source field
            [ 'buffer:<zenka>' ], so one listing shows the console before, during and after the roam
interactive console : fold-tree rendering [ CONSOLE-FOLD-TREE-PHILOSOPHY ] works on records, never on text :
            a folded zenka is one row with a count, unfold renders its records with render_colour
```

the tail uses `base.interval.next` for its re-reads. there is no literal poll interval.

### fasttext forensics

[ FASTTEXT-LOG-AWARENESS ] the forensics \ search zenki take the plain face as their corpus. one line per record and
stable field framing mean no escape codes end up in the training data. for a hit, the `pos` \ `time` fields lead
back to the colour face of the same line. the planned call is :

```
search( path => .., zenka => .., last => <window>, .. ) -> render_plain per record -> model
```

a forensics zenka needs a cube grant for `v7-zenki.console-search` [ `cfg/zenki/cube/access.zenki` ] when it calls
the command. when it runs on the same host it loads the module itself and reads the file directly [ the file is
group readable for the admin group only ].

## non-goals

- no persistent cursor : the in-memory line ring and sparse time maps are enough. notes are marks, not a cursor.
- no rewrite of the console format.
- no time stamps added to console lines [ p7-log carries the time ].

#,,,.,.,.,..,,.,,,.,,,,,,,..,,,.,,,.,,..,,,.,,..,,...,...,..,,..,,.,,,.,.,,,,,
#D4PQ3KVVICGKGJTXJTCRI5GWKUIOEBMYUISW7SJP5244LHNONMOYFRXE25G3JQL54LSQ2UY2466K4
#\\\|QSYKSNWOPBEBR7LEVRSCBNRWECBQHMDK7VBWAWUEHF4AT66CHSH \ / AMOS7 \ YOURUM ::
#\[7]ZSM6RFCR63NHVZVOOPG63KINZK2WJIVMJ2G5SYQT5C36DFPTPSCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
