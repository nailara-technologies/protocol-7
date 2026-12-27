---
name: feedback-status-lines-fast-reading
description: shared status \ reply lines [ reload, start, success \ error ] stay fixed-shape for fast reading : no always-on counts or details
metadata:
  type: feedback
---

shared reply lines such as `plugin reload  [ success ]` are built for unambiguous fast reading across all zenki. a detail added unconditionally [ `[ 0 new, 20 reloaded ]` on every reload, 2d2ef4d4f8 ] was not acceptable to Taeki [ 2026-11-29 ].

**Why:** these lines are read as patterns. extra detail and asymmetry between lines cost focus and slow down spotting what changed.

**How to apply:** keep the line shape fixed. add a detail only when it carries signal [ e.g. `[ 1 new ]` only when new plugins loaded, full counts on error ]. any change to a shared reply line : name it and ask first. see [[changed-established-behavior-silently]], [[console-highlight-confined]]

#,,,.,.,.,,,,,.,,,,,,,,,.,...,,..,.,,,,.,,.,.,..,,...,...,,,.,,,.,.,,,,,,,.,,,
#DITPV4OKR7PQK643LWJMHX77UNMBKJ6ZDMCH45SLSC4DZUVZYA4WU2YVP4JPMN63GQLJK74KRFIMO
#\\\|SYOFP3TZSTBXKMVJ6KH6MFACHSDUMPBTFIQBH2BCDF45MOPSR53 \ / AMOS7 \ YOURUM ::
#\[7]IML2CTCJKINA4I4EH3W7537X6EVQOUMC44LFE6LIE4YLOYFJLWAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
