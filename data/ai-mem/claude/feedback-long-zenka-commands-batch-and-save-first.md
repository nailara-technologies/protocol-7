---
name: long-zenka-commands-batch-and-save-first
description: a zenka command that rewrites many files blocks the loop : liveness restarts the zenka unsaved -- save records first, batch file passes per call
metadata:
  type: feedback
---

2026-12-13 : acquire.migrate-native-ids :apply: rewrote 58 transcript files in one call and saved the channel records last. the loop blocked, v7-zenki declared acquire gone and restarted it -- records unsaved, a live 10 h transcript job lost, a half-written file pair left behind.

**Why:** a zenka is single-threaded ; a long synchronous pass looks like a dead process to the liveness check.

**How to apply :** in migration \ cleanup commands save the cheap in-memory state first, then a bounded batch of files per call [ 8 ], report 'later N', run again until 0 ; detect leftovers of an interrupted pass [ see acquire.migrate-native-ids leftover ]. dry run by default, :apply: to write. related : [[slow-answer-is-not-absence]].

#,,.,,,,,,.,,,,.,,,.,,,.,,,.,,...,,.,,,..,,,.,..,,...,...,...,.,.,,,,,.,,,...,
#CI32CYTUHLUOFT7LD4AGDQBI7Q36RW6C7K4SZV7GK6SIATBOSCDM5K4F24DNS4P7WIYIPEYPFRBEW
#\\\|NCS2QWDGHAVFIATKI2OOI2IYJDFRNWGIZW6RPXFD3PGKZN67H3V \ / AMOS7 \ YOURUM ::
#\[7]YH6PNFPA5Z5GUE4RZ7XW6EBQHNKLMT7H5G6IICGHN3MJ24K7KCDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

- 2026-12-12 : a file COUNT is not enough when files differ in size -- acquire.transcripts-compress verified 8 large transcripts in ~16 s ; a time budget per call [ ~1.3 s, at least one item ] keeps the loop responsive. prefer a time budget for new batch commands.

#,,,.,,,,,.,.,,..,.,,,,,,,.,,,,.,,,.,,,,.,,.,,..,,...,...,...,,,.,,,,,..,,.,,,
#IU2WEKDKFEHOPYCPLNPEZPLNEK3W7GZNOTF2LJ2DKXZ5CIWITT4U6TA43YLWHYGEZSFWYAF2CTD3G
#\\\|CRF2YLV5SVKLSTLNWLKKNKEZ46CL2YOID2ZIO35WHXEQ2F3BNQZ \ / AMOS7 \ YOURUM ::
#\[7]EEGVPHSJOGJWPJI3HXVTR5YYZ3477JGAVC3M5F7VSLD3OUHE7WBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
