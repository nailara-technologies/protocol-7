---
name: session-handover-elements-cursor-indexcube
description: 2026-12-10/11 : grid elements + profiles + phases, webgl cursor with hue channels, backward history prototype, nodes.show-indexcube live ; long design run [ economy, orbits, suns ] ; next candidates
metadata:
  type: project
---

state at end of session, 2026-12-11 :

- page data/web-root/vhosts/visual.v7.ax/grid-v17-test.html + new grid-elements.js [ LEVELS, ELEMENTS, PROFILES, resolveProfile, FLIGHT_PHASES, blendFlightPhases, resolveFlight ]. commits 718d85ec2b .. 3e45168933.
- ship profiles shuttle \ scout \ freighter \ carrier [ p \ P, ?profile= ] ; docking phase = the old braking, exact. motion is rebuilt only on a profile change, the per-frame blend never writes into it.
- webgl cursor : ray pick of the node group under the pointer, size by apparent size [ spring ], hue channels : distant -> magenta, lean ahead while the size moves, below adds magenta. a present pass redraws only the cursor when the scene is still. violet css hand on buttons. ?cursor.* config.
- grid +y points down on screen, KEPT on purpose [ addresses grow downward, a sky above ] ; PageUp \ PageDown swapped to match.
- AMOS7::History::Backward [ d334085caa ] : complete head + backward differentials, truncate \ squash compact \ read_until_known \ rebase \ exact differences ; bin/test-scripts/test-backward-history.pl 41 ok.
- nodes.show-indexcube + GET /indexcube [ httpd web-relay, global route -- owner accepted ] + page hook [ 06510cbde7 ]. live : nodes restarted, cube `reload config` [ plain, no cube. prefix ], httpd started. stack shows only the identity anchor : the orbital NODE entry push fails at init [ key not loaded ] -> data/tasks/indexcube-orbital-entry-optional.md.
- open decision : how a 13 letter ADDR_B32 maps onto the 3 letter grid address ; for now AAA shows the identity anchor.
- design note SPACE-FLIGHT-AND-LAYERED-SCENES.md grew a lot [ frames as inverted mode, signed lists, @INDEXCUBE behind the view, write back chained + salted, backward history, truth by travel, economy, blinking origin, sub-pixel rooms, two suns ]. economy \ orbit detail in the task file above, to merge into RESOURCE-ACCOUNTING-UNIFIED.md when orbit work starts.
- terms : action template \ reference, dedication proportions \ profile, loves_it tree = default dedication profile, available \ utilized pair.
- next candidates : [ 1 ] orbital push after key load + tracking switch [ task file ], [ 2 ] ADDR_B32 -> grid mapping, [ 3 ] dry dock page on grid-elements.js, [ 4 ] approach as a real flight phase + optics arrival terms, [ 5 ] the blinking origin start-up [ cursor types its address, detaches, flies in ].
- kimi sessions : history session_bee6d508-85cb-4a6b-a9c5-3744dca1d1ea, indexcube session_45c4c372-fa81-4b5a-b364-4419c4035197.

#,,,.,..,,,,,,,,,,,.,,,,.,,,.,...,,..,..,,,..,..,,...,..,,..,,...,...,.,,,,,,,
#DT4WA3NWVYDR5Q4W3IRCF6UOJKRU6ZW3BDBBFEKOH3VKIKX5LN5PNCVXFOGGLZC7ZYB3RFGQZNICK
#\\\|WSHE4FRDOJW6FEIPUYPQQ3H6M3DNU4O2MPCDUO3HREGRKXZ2KU3 \ / AMOS7 \ YOURUM ::
#\[7]2MTHFVOBC4SLWAMUG6FTX5OQFCU3JDQXEMMKXZNU6BOZJJAPJSAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
