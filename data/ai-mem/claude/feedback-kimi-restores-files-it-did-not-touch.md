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
- every kimi prompt : "other modified \ untracked files are Taeki's work in progress : NEVER
  git restore \ checkout \ stash \ reset \ clean them or delete them ; only revert files YOU changed
  in this run". never phrase it as "leave X clean \ untouched".
- commit my own note \ memory edits BEFORE starting a kimi run, or write them only after it ends.
- after every kimi run, check that my uncommitted files still exist before reviewing its diff.
- 2026-11-29 : the rule above was not enough. kimi saw my live edit of src/usage.complete_query
  and a new memory note appear mid-run, took them for side effects of its own format-code runs,
  and reverted \ deleted them BY HAND [ no git command ]. a stronger 'never' only moves the
  misjudgement [ Taeki ] -- kimi lacked the knowledge that someone else works in the same tree,
  and a way to find out. so every prompt says : "you share this working tree with another live
  session that edits files while you run. a change you did not make, or one appearing during
  your run, most likely belongs to that session, not to a side effect of your tools. if unsure,
  ask : `bin/chat -to-session <name> -w 120 '<question>'` ; leave it in place and mention it in
  your report." -- name the session, list files already modified at the start.
2026-12-13 : kimi rm-ed an untracked data/tasks file I wrote DURING its run [ unknown-command-hints.md ] -- it guessed its own unknown-command probes created it. "files you created" is not safe : prompts name new files written by others during the run, and say "delete nothing you did not create by your own write tool call".
[[kimi-wrapper-exit-not-done]] [[kimi-specs-forbid-stash-and-real-runs]]

#,,,.,.,.,..,,...,,,.,.,.,..,,.,,,,,,,...,,,,,..,,...,...,.,,,,.,,,,,,,,,,...,
#IHCO3UVW4Z4KMX5B2UQ7Z6MPZHE75TR6PPS6HV3V4UFDRUDI3EXRO2OFMWSI6RHZYXRUHLJFQRSCM
#\\\|5VBGLF2CTG2UJLKXODBER35Q2CW7VAEWCUFWTHPXUKDNZXIDL4F \ / AMOS7 \ YOURUM ::
#\[7]WM35KJZKHSVJ6DYIANGUCJGS7EM7ADU46J2KKTVCJPD7P7QW3CBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
