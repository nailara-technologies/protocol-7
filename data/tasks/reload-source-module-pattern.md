# reload source : a module name pattern parameter

## why

`<zenka>.reload` [ src/base.cmd.reload ] always reloads every loaded namespace. a change to three acquire.embed.* files then also loads half-edited files of another agent [ 2026-12-13 ] and blocks the loop longer than needed.

## the change

- `<zenka>.reload source <pattern>` : reload only the modules whose name matches. pattern forms : an exact name [ `acquire.embed.finish` ], a prefix with `*` [ `acquire.embed.*` ], several separated by spaces. no pattern = today's behaviour.
- only modules already loaded or listed in `modules.load` match : a pattern never loads a new namespace.
- the reply and the log name the count and the pattern, e.g. `reloaded 16 of 697 subs [ acquire.embed.* ]`.
- the whitelist \ deps steps that the full reload runs stay correct for the subset [ check base.load_modules and register_src_deps callers ].

## log message cleanup [ owner, same pass ]

- on reload the loader logs a ` [new]` marker [ seen with the devmod module ] for modules that are not new : drop it on reload or replace it with an accurate word [ only a namespace really added since the last load is new ].

## follow-ups [ 2026-12-13 ]

- DONE : pattern reload [ 9d8b85c176 ]. open : the ` [new]` marker, owner to paste the line.
- a full reload loads devmod twice [ inside the reload, then again after 'reloading complete' ] : roughly doubles the stall, acquire's heartbeat timed out \ retried on each full reload. load it once.

## rules

- bin/format-code -c per file [ floor perl 5.32 ]. comments lowercase, [ ] annotations. qw| | single words only. no sha, no json.
- test against a test zenka or a script, never reload a live zenka that runs work [ acquire, coding, models ].
- touch only the reload \ loader files you need. do not commit, do not sign.

#,,.,,,,.,,,.,,.,,..,,,,.,...,,,,,,,.,,..,,,.,..,,...,...,..,,,,,,,..,.,.,.,.,
#IKSRD4FFYL7WO7UXJI4DEWP4A5ROE2JCQZNUG3L45EHQBAPX5JTGDDB77XIB676ZMQUS6HV6DZHAK
#\\\|EBGHIRU34VLZWVIW2UZPZNMAUKCXMEGDOC32ZOLG7T7LJ3E6WBX \ / AMOS7 \ YOURUM ::
#\[7]7ORBW7BOT66VVN7DLYGCSGGNDVYQ4NXZ4XT4H2BI4XHL3BQAHGBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
