---
name: registered-is-not-present-check-files
description: 2026-11-29 : deleted 45 Windows invoke models because same-name rows existed in the Linux invoke dbs -- 40 had NO files on Linux [ registered, missing ] ; before a delete, prove the other copy by checksum or file existence, never by a db row \ name
metadata:
  type: feedback
---

2026-11-29 invoke reclaim : the bmw -compare had already said only 9 MiB of the
70 GiB Windows models existed on Linux by checksum. I then matched by NAME
against the Linux invoke dbs, called the 45 hits 'Linux versions', and the
Taeki said drop them. 40 of the 45 Linux rows pointed at paths that do not
exist [ same state as SigLIP, which I had just found missing ]. ~55 GiB gone,
nearly all re-downloadable from their db `source` [ HF repos ], 3 NMKD
upscalers came from a Downloads folder no longer there.

**Why:** a db row \ registered model \ same name proves nothing about bytes on
disk. the checksum compare was the evidence and it contradicted the name
match -- I let the weaker signal win.

**How to apply:** before deleting a 'duplicate', check the other copy on disk :
checksum match [ bmw -lookup ] or at least the file exists with a plausible
size. when two signals disagree [ checksum says unique, name says duplicate ],
stop and say so, never pick the convenient one. relates to
[[deleted-manually-tuned-captures-without-confirming]].

#,,,,,,,,,,.,,.,,,.,,,,.,,...,,.,,..,,,..,,.,,..,,...,...,,..,..,,,.,,.,,,,.,,
#YPCM3MYYIH3AHCLKX3BQLYFESV6XIKFUCGELEBNWI4FN7Z7T7G6E34UUIOZEGKIIJMKR4SNRLHR3O
#\\\|7YYK64NBIZIQG65BFU6QW4XRNL57JVBRMA5F4BOTJHC6D5JODEA \ / AMOS7 \ YOURUM ::
#\[7]KKXXCPIVVIMOCCI5UCET6ISH2ZUMRQC2IFWOOM5F7A3IKJFYKSBI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
