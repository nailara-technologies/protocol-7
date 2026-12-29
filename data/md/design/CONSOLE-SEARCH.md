# console search -- one engine, three faces

[ brief 121, 2026-12-29 ]

all zenki write one combined console : `/dev/shm/.7/STDOUT/<cube-id>`. before this the only way to search it was
grep + sed by hand. a user wants the colours with the matches highlighted. coding models and forensics zenki want plain
records. p7-log and v7-zenki planned console features of their own. all of them sit on one engine, so there is
never a second parser of the console format.

```
                    sources                     engine                        faces
  /dev/shm/.7/STDOUT/<cube-id>  ─┐                                   ┌─ colour : raw escapes + confined match bg
  p7-log files [ next layer ]   ─┼─ bounded read from the end ─ parse ─ filter ─┼─ plain  : `: <pos> : <host>.<zenka> : <text>`
  a tail \ stream [ next layer ] ┘                                   └─ data   : the record hashes [ zenki, tests ]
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
- the colours are 24-bit sgr [ `38;2;r;g;b` \ `48;2;r;g;b` ], plus `0`, `1` and palette forms. any other csi
  sequence is stripped from the plain text.
- the file is a **ring** [ `v7-zenki.callback.stdout_log_rotate` : at 256k it is trimmed in place to its last 128k ].
  after a trim the first line can be cut, even inside a utf-8 sequence. lines carry **no time**.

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
time      undef for console lines : p7-log lines carry an ntime stamp and fill it [ next layer ]
```

## filters

- `pattern` : **literal** by default, a perl regex only with `regex => TRUE`. `nocase` ignores case. zero-length
  matches give no hit.
- `zenka`, `host` : globs [ `*`, `?` ], anchored. `weather.*` matches the child zenki.
- time window : console lines have no time, so the window is a **position** window instead, `from` \ `to` byte
  offsets. a `from` on a line start keeps that line, a `from` inside a line drops the cut part. positions found by
  one call stay valid for the next call until the ring trims [ the size shrinks, a call can notice that ].
- `last` : the newest N **matching** records [ default 13 ], always returned oldest first.

## bounded reads

the file is opened `<:raw` and read **backwards** in blocks of 64k. each complete line is decoded on its own
[ `Encode` with replacement, so a cut utf-8 sequence after a trim costs one replacement character, never a die ].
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
  [ from=<pos> ] [ to=<pos> ]` : v7-zenki owns it, since v7-zenki writes the file and knows its path.
  - options are peeled off only as **known** `key=` words. the rest is the pattern, spaces kept. a `--` word ends
    the options.
  - `last` is capped at 233.
  - **literal patterns only** : a runaway regex would stall the zenka that supervises every other zenka.
- `bin/console-search [ -options ] <pattern>` : the terminal front end.
  - `-zenka -host -last -budget -from -to -re -i -plain -id -file`.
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
follow    : search( to => <size at the last call> ) as the cursor, then a stream source that hands
            new lines to parse_line one at a time [ the same record shape for live and past lines ]
re-attach : the returning zenka's buffered lines get the same records, marked by a source field
            [ 'buffer:<zenka>' ], so one listing shows the console before, during and after the roam
interactive console : fold-tree rendering [ CONSOLE-FOLD-TREE-PHILOSOPHY ] works on records, never on text :
            a folded zenka is one row with a count, unfold renders its records with render_colour
```

a follow loop must use `base.interval.next` for its re-reads. there is no literal poll interval.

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

- no index and no persistent cursor : the ring is small, and a scan of the whole thing is cheap.
- no rewrite of the console format.
- no time stamps added to console lines [ p7-log carries the time ].

#,,,,,,,,,..,,...,.,,,.,,,,,.,,,.,,.,,,.,,.,,,..,,...,...,,.,,.,,,..,,..,,.,.,
#KEWZZX26PE3YYJANZSYGJVIXI3EI5UXBXXZP2TGQJDZ4ENJPUWBWJNHTXXVCEGDS7ZGRSNM27L7GW
#\\\|UH3JXSQDI76FTOMI53LOTINVLAJSZMKXHLV5UNHY6C5GMQ3G3KB \ / AMOS7 \ YOURUM ::
#\[7]QZJLFHQD5W3XCXKH3A4AI7Y5MCKIMSVSWOVWJKBTAOZIP73FAECQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
