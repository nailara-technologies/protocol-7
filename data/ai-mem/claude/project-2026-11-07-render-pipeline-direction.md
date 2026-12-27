---
name: render-pipeline-direction
description: Taeki 2026-11-07 : invoke queue unworkable, wants native self-refining render loop over reference image channels ; continuity first ; N7FS = end of data islands
metadata:
  type: project
---

Taeki 2026-11-07, after deleting an 800+ item invoke render queue by hand [ invoke offers no way to edit it ] :

- the linear queue is the problem, not just the missing editor. target : a self-refining feedback system over the reference image channels, choosing work as slots free up, with a brake against overfocusing one category until the queue stacks up
- needed meanwhile as a tool : BATCH EDIT of queued items -- swap a reference image for a better version, apply newly found parameters to matching items, update segments of queued prompts. elfdb already plans DYNAMIC PROMPT TEMPLATES : Taeki calls that the more durable and generic approach [ an item references a template, editing the template updates every item ]. Taeki : templates are STREAM EDITING -- a direction of change is judged desirable once, then applies to future, still unknown input with an expectable quality and style range. tools help whichever construct they control ; transition may be gradual
- gallery needs scaling support for reference images, not doable today without redundancy -> N7FS references [ one node, many holders ] may be the base
- elfdb and similar design plans [ ~62 mentions under data/ ] may already cover part : review them and write a design note [ promised, "whenever convenient", after N7FS stage 3 ]
- continuity matters : Taeki keeps the GPU [ fan needs repair ] to keep things running ; azurum installed and N7FS prioritized to solve the distributed data islands problem for good ; jobsite zenka already moved off the GPU to the remote servers [ a milestone ]

**Why:** steers render tooling and N7FS priorities toward continuous operation and away from manual queue work.
**How to apply:** treat queue tools as interim helpers ; design toward the native loop ; check [[n7fs-current-state]] when storage is involved.

#,,,,,..,,,..,.,,,,.,,.,.,,..,,.,,.,,,,.,,,..,..,,...,...,...,,,,,,,.,.,.,,,,,
#4ZPN3KW2GF35QRDEZUIGSLFMTPKNG55CGR3O2OHTITX7KJ2DZEUC4LRDC3E55UUKDXFVCHG4O2SCW
#\\\|ANDON3UGLIFAUVD4P75ADAACXD6RSCN7U4CBIF23IWDA6JI7PAH \ / AMOS7 \ YOURUM ::
#\[7]F2ND2OKRQEO7ZAHVSSYHVYMDKB5TAMTE6VNQQNFTS2XMEUW5Z6DA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
