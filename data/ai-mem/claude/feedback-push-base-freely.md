---
name: feedback-push-base-freely
description: Taeki 2026-11-28 : committed work on base may always be pushed to the hub, no per-push ask
metadata:
  type: feedback
---

Taeki 2026-11-28 : "yes, you can always push them, no problem" -- committed commits on `base`
go to the hub [ `git push hub base` ] without asking each time.

**Why:** the hub should stay current ; asking per push only adds a round trip.
**How to apply:** push after commits as part of the normal flow. deploying to the servers
[ pull-git, restarts ] is covered separately by [[remote-root-ssh-restart-authorized]] ;
force pushes and history rewrites still need Taeki.

#,,.,,,,.,.,,,,,,,,.,,..,,,.,,..,,,,.,.,,,..,,..,,...,...,..,,,,.,..,,...,.,.,
#RNJB7ABTJKSWBWZD4ELOBS2IXLYUF6YPMMXW6DJC33KV6DNEDSVYBXDZZ3UD74YWP43NGJRSPAACS
#\\\|6MCXWS7N2JWQRXOTFBPM7AB7MJBGJU2M5LEKW2U5XUIFMCZKBBD \ / AMOS7 \ YOURUM ::
#\[7]LDD635NUSH7P4JTEESNGTYCR4NLQK2X4RRBKW4OMRCSPI62UYYAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
