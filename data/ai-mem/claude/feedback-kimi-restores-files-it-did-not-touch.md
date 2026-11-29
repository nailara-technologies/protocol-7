---
name: kimi-restores-files-it-did-not-touch
description: kimi git-restored my uncommitted notes TWICE and DELETED an untracked memory file in one run [ 2026-11-14 ] -- every prompt must forbid touching files it did not change ; commit my own notes before a kimi run
metadata:
  type: feedback
---

2026-11-14, n7fs cleanup run : kimi saw `data/ai-mem/claude/topic-checksum-parenting-namespace-trees.md`
modified, decided its own tests had caused it and ran `git restore` -- twice, once mid-run and once
at the end, wiping notes I re-added in between. it also DELETED an untracked new memory file
[ this one ] and reset `MEMORY.md`. the prompt said "leave data/md/ and data/ai-mem/ untouched",
which kimi read as "make them clean".

**Why:** concurrent work in the tree is normal here [ I write notes while kimi runs ] ; an agent
reverting or deleting files it did not create destroys uncommitted work.

**How to apply:**
- every kimi prompt : "other modified \ untracked files are the owner's work in progress : NEVER
  git restore \ checkout \ stash \ reset \ clean them or delete them ; only revert files YOU changed
  in this run". never phrase it as "leave X clean \ untouched".
- commit my own note \ memory edits BEFORE starting a kimi run, or write them only after it ends.
- after every kimi run, check that my uncommitted files still exist before reviewing its diff.
- 2026-11-29 : the rule above was not enough. kimi saw my live edit of src/usage.complete_query
  and a new memory note appear mid-run, took them for side effects of its own format-code runs,
  and reverted \ deleted them BY HAND [ no git command ]. so the prompt says : "NEVER revert or
  delete anything you did not write yourself in this run -- a change you think a tool caused is
  REPORTED, never undone" ; and I make no edits in the tree while a kimi run is active.
[[kimi-wrapper-exit-not-done]] [[kimi-specs-forbid-stash-and-real-runs]]

#,,.,,,..,,,,,...,,.,,,.,,.,,,...,.,,,.,,,,,,,..,,...,...,,,.,...,.,,,.,,,,,.,
#QEQVJNHCBPF46NGDOXXLVOTYBTCAIODGOXQMLU5HMGHXFXPBSPMIQSG3BRIWXZM33JZWGRYCSPLCU
#\\\|BXHMV2OQRQPURJU6B5BWBAMRXZHM2PSDWT4S7OS4BKY2MYZLCD5 \ / AMOS7 \ YOURUM ::
#\[7]A7Z6HG55QCIRRTXNI7FPTJDDFNYPCY5PXIIKBF6LT2GT76MNEABA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
