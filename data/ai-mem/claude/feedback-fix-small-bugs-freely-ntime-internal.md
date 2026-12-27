---
name: fix-small-bugs-freely-ntime-internal
description: Taeki 2026-12-11 : small bugs met on the way may be fixed without asking ; internal time = ntime where possible, never mix ntime and unix time in one calculation
metadata:
  type: feedback
---

stated 2026-12-11 : "feel free to fix such things" -- about a unit bug found while
working [ nodes.orbital.update_position subtracted an ntime start from a unix now ].

**Why:** Taeki prefers defects fixed when found [[fix-immediately-reduces-cognitive-load]].
the first fix switched the start to unix time : Taeki corrected it -- internally
ntime where possible [ 4200 units a second since 2002-06-05 ], only never mixed.

**How to apply:** fix small bugs met on the way, name them in the report, still ask
before a commit [[request-signed-version-before-each-batch-commit]]. a time fix moves
both ends to ntime, converting to seconds only for the math [ / 4200 ].
note : p7_ntime treats a param of 9+ chars as a unix time input.

#,,.,,,.,,...,.,.,,,.,,..,..,,,,,,...,...,,,,,..,,...,...,..,,..,,,..,,,,,..,,
#LFZPSKJFJRAHXEXBUP232NAAOPDFESGK4VYL2S6OCZ35JT3NI35S6R3LLI6RX6MJ2QPO2J6FTCTSS
#\\\|PJ5ERROPOAAOPSZDCA6WSOYE6C7MWWYSVSGAWINFXKARDTTT3TJ \ / AMOS7 \ YOURUM ::
#\[7]ZJPKUFS2ZDSZSN2PM4GUOSBEFDSBT6ILEBJPT34FSEJERLD352DI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
