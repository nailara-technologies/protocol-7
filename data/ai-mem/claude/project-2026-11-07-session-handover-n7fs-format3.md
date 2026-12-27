---
name: session-handover-n7fs-format3
description: START HERE 2026-11-07 : N7FS format 3 complete [ stages 1-3 ], dogfood disk on format 3, render loop design note ; what is open
metadata:
  type: project
---

session 2026-11-07 [ follows [[session-handover-chksum-lease]] ].

done, pushed to hub + pulled on srv-U F V A + azurum :
- 06c6659dd stage 1 : signed journal, references, drops, repair, disk lock
- 7250b67d5 stage 2 : release, reclaim, tombstones, release-epoch [ my review fixed : stale aside bricked repair, empty -reason unreadable tombstone, lost tombstone unnoticed, release silent about the previous epoch's copy ]
- 1df70ca8c stage 3 : hard-linked conversion, assimilate -remove -prune [ fixed : prune removed directories already empty before the import ]
- servers reloaded for the gpu lease \ v7-zenki :hold: \ cube commits : v7-zenki source+init, cube source, coding all [ U A azurum ], models all [ A ]
- dogfood disk 4CGU3KA [ ~/.n/n7fs-dogfood ] : format 3, journal + baseline, both old epochs released, 46 MB, 105 nodes \ 204 listings verify

pattern that worked : kimi builds a stage in sandboxes, then I ATTACK on scratch disks [ crash points, re-imports, real data copy ] -- every stage had defects its own green tests [ 171 \ 69 mutants ] missed. keep that step.

design : data/md/design/RENDER-LOOP-LIVE-TEMPLATES.md -- the VIRTUAL QUEUE : items hold bindings, resolved at dispatch against the current template version ; three open questions for Taeki at its end. see [[render-pipeline-direction]].

open :
- Taeki holds models\task [ do not release ] ; local zenki NOT reloaded for the gpu lease commits [ render running ] -- Taeki's call
- N7FS later : journal checkpoints, crypto-shredding, union sync [ must honor a tombstone only when the journal lists its release ], native zenka signer [ todo 6RH ], checksum search index, link tree
- todo XAH shorten ; start_once mismatch todo offered, not written ; "render queue empty" repeats
- first step of the render loop : verify how invoke-web enqueues before resolve-at-dispatch

#,,,.,.,.,..,,,,.,...,..,,..,,.,,,,..,,,.,,..,..,,...,.,.,.,,,,.,,.,.,,.,,,.,,
#4Z2M72DUW4SNLPNPI6MZXFWBTC3UGQRBHV7ULJF7BIVJ44JEVCPQDHG35NFZ3ORCFD6CR7CCW6UT6
#\\\|5N7BAZ3RSX7G5DJH4Q5PBV7OX73UZV5OAMYNRC6H275NNCGQ4QQ \ / AMOS7 \ YOURUM ::
#\[7]RLLXAMRTBR44GEGNRFB2O574GUZM6BLO3H4ZH47BUM6ZL73V3UCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
