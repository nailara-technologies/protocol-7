---
name: fix-small-bugs-freely-ntime-internal
description: owner 2026-12-11 : small bugs met on the way may be fixed without asking ; internal time = ntime where possible, never mix ntime and unix time in one calculation
metadata:
  type: feedback
---

stated 2026-12-11 : "feel free to fix such things" -- about a unit bug found while
working [ nodes.orbital.update_position subtracted an ntime start from a unix now ].

**Why:** the owner prefers defects fixed when found [[fix-immediately-reduces-cognitive-load]].
the first fix switched the start to unix time : the owner corrected it -- internally
ntime where possible [ 4200 units a second since 2002-06-05 ], only never mixed.

**How to apply:** fix small bugs met on the way, name them in the report, still ask
before a commit [[request-signed-version-before-each-batch-commit]]. a time fix moves
both ends to ntime, converting to seconds only for the math [ / 4200 ].
note : p7_ntime treats a param of 9+ chars as a unix time input.

#,,,,,,,,,.,,,...,,,.,,..,,,.,.,.,,,,,..,,,,,,..,,...,...,.,,,..,,,,,,.,.,.,,,
#ERABVOFVQFEN5BFHSE5R7QZONMQXKU76KJ5QLERVGEJCQBXG3336PWPN5KXATD5Z5ELGVB3H7MTSS
#\\\|BQW3P7WSPCMFTGAO6OWNWKZQC74JSNZUXW3CH4BVRGSCM7U6GDS \ / AMOS7 \ YOURUM ::
#\[7]SH52DR6GOUIJ5M7NXA5D6LQKPZTHEGCMVQS5EBDQDBIWMHJHLMAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
