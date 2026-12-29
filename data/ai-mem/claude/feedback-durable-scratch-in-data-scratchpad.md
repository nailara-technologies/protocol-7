---
name: durable-scratch-in-data-scratchpad
description: the session scratchpad in /tmp is wiped by every reboot : anything to keep [ the brief rules block, path lists ] goes to data/scratchpad/
metadata:
  type: feedback
---

the brief rules block lived only in /tmp/claude-1000/s/<id>/scratchpad/rules.md and was lost on reboots [ again 2026-12-29 ], Taeki : "that keeps happening".

**Why:** /tmp is tmpfs-like here, a symlink from it would be wiped with it.
**How to apply:** rules block = data/scratchpad/ready-tasks/rules.md [ append it to each brief from there ] ; durable notes \ path lists of a session in data/scratchpad/claude/ ; the /tmp scratchpad only for throwaway output. related [[ready-task-stack-for-early-resets]].

#,,,,,.,.,.,,,,,.,...,,,.,,,,,.,.,,,,,...,...,..,,...,...,..,,...,,,.,,..,.,.,
#UK6EHKSFYKYZ7KMCS7Q74K4PWRXOBKT3FTDTKXBVKEGDDSWBWDW3C6D7TOOFRYRPELLRQCZMB6NBA
#\\\|WVQSOEMHANGIC6HYWNHIL4U4MNWEYELN46GMX7GJZXKYLWTQQ53 \ / AMOS7 \ YOURUM ::
#\[7]3XEHG4Q6CMLISSAXYRBUFSWABPS2O2RPFHEQCNMWZ2A6GCIPZMBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
