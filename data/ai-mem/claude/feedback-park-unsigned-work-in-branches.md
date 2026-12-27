---
name: feedback-park-unsigned-work-in-branches
description: unsigned work waiting for a late batch signing may be parked as is on a backup branch [ pushed to hub ] to secure it
metadata:
  type: feedback
---

Taeki 2026-12-22 : when signing is batched at the end [ Taeki resting ], work in progress can be parked as is in branches so it is backed up.

**Why:** an unsigned working tree is lost on a crash or a stray restore ; a branch on hub is a cheap backup.
**How to apply:** for a long unsigned stretch, commit the pending files to a park branch [ e.g. park\<date>-<topic> ] and push it to hub, without touching base ; the real signed commit on base comes later. related : [[push-base-freely]]

#,,.,,,..,.,,,...,.,.,,.,,,,,,,.,,..,,,..,..,,..,,...,...,...,.,.,,..,...,...,
#CB7PJTCGDAFJIOCG3HNRABADZMCJO4MWZNGAUBF3WX2UTAKU62VLC7X6GAPGICIA4SWXFJFOLWJGA
#\\\|HS2QEJVKZDEXFT666GH3D3SPGVB7UUFXMWHTY2DNRXPRCIYQT4E \ / AMOS7 \ YOURUM ::
#\[7]PQ7ARKAWEGBJAJK7QPRXEDVPLQSYT4PNCC72YOKI3IXFDJQRQ2CQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
