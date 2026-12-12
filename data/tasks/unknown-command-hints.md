# unknown command : contextual hints in the FALSE reply

agents [ kimi, models, users ] probe zenki with common words :

    acquire : command does not exist ['show'] ['tree'] ['log']

the FALSE reply should name what they likely meant, when the caller may
run it.

## where

src/base.handler.command, 'LOCAL COMMAND \ UNKNOWN COMMAND' [ ~l.1272 ] :
the reply `<[base.sprint_t]>->( qw| VPB3EKI |, $cmd_id_str )` and the
existing hook point 'unknown-command'. add the hint there [ or as the
default unknown-command hook ], routing unchanged.

## hint table [ native config, not json \ yaml ]

a shared cfg file [ e.g. cfg/command-hints ], keyword -> alternatives,
with the zenka name filled in :

    help \ ? \ usage \ list        -> commands
    log \ logs \ tail \ show-log    -> show-buffer <zenka> [ the log buffer ]
    show \ get \ tree \ dump \ data -> dump [ devmod ] \ the zenka's list
                                       commands [ list <name> ]
    status \ state \ info          -> heart, <zenka>.status when it exists
    version                        -> verify-instance
    stop \ quit \ exit \ kill      -> v7-zenki.terminate <zenka> [ admin ]

per-zenka additions in its zenka.v7 [ e.g. acquire : progress ->
acquire.backfill ].

## rules

- offer an alternative ONLY when the caller may run it : assert each
  hint with `<[base.has_access]>->( $user, $hint_cmd )` [ src/base.has_access ]
  -- a hint whose command is not configured \ not granted is skipped, so a
  shared table needs no per-zenka pruning and never reveals commands the
  caller may not run.
- also a near match : a known command at edit distance 1-2 [ 'comands' ].
- reply shape stays FALSE : 'command does not exist [ show ] : try
  commands \ dump' -- one line, no ' ; ' separators.
- log line unchanged [ 4W6K5SY ], optionally the hint at log level 2.

## style

module format per CLAUDE.md, lowercase comments, [ ] brackets, multi-word
values as plain strings [ the qw| a b | trap ]. bin/format-code -c every
touched file. do not commit or sign.

## expansion path [ owner 2026-12-12 ] : documentation on protocol level

the hints are step one of documentation served over the same zenka
connection : a client [ agent, model, elf, user ] learns and works through
the one link, no filesystem access, no second protocol for external docs.
- per command : usage, args, examples, related commands [ the .cmd. descr
  headers are the seed ], asked like any command [ e.g. `<zenka>.doc <cmd>` ]
- access-filtered the same way [ base.has_access ] : the docs show only
  what the caller may run
- the hint reply can point to it : 'try commands \ doc dump'
- later : a text based desktop mode for clients -- having learned the
  commands \ features through hints and docs on the same link, they work
  inside it with full knowledge beforehand : inlined onboarding
  [ related : ascii-frame \ ascii desktop domains, nshell ]

#,,.,,.,,,.,,,,,,,.,,,,.,,.,.,,,,,.,.,,..,..,,..,,...,...,.,.,,..,...,,,.,,,,,
#BG66K62ZIHI3MQCP3T5O5WS6IELS443HS5UOCTMJJQIFEMYOWRZMMJUGKMPEL3LZ44ZOWMM4KBLI4
#\\\|C4MKSLXLGIBBDO4YOTYOFXK4D3KDC3Y4DAWZGD57EC73C3YTM2W \ / AMOS7 \ YOURUM ::
#\[7]HPE2KQJOE4D6DB5NV2OCBJXOEE62M2OMOJDD2CJPLY7LSSWMFMBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
