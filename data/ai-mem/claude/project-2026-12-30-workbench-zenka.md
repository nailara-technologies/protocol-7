---
name: workbench-zenka
description: decided 2026-12-30 : a workbench zenka replaces the tracked-tree scratchpad for claude \ kimi \ Taeki, later desktop sessions [ amiga-like ]
metadata:
  type: project
---
Taeki decided 2026-12-30 : a **workbench** zenka [ name passes is-true + harmony ; scratchpad \ drafts fail alone ]
manages the shared scratchpad instead of data/scratchpad/ [ 13 MB, untracked but not ignored -> git add -A \ git clean
risk, no backup, one host ].

scope : brief lifecycle [ ready-tasks -> sent, reports, rules block appended by the zenka ], ownership per agent \
session [ never clean another's files ], p7-backup trigger with implicit hostname subdirs, later sync mode [ other
hosts mirrored read-only, each host writes only its own ], access via p7c [ put \ get \ list \ move ] instead of repo
paths, epoch cleanup \ overlay [[config-ownership-epoch-reinstall]]. later expands to desktop sessions -- Taeki :
"very amiga-like" [[amiga-layers-depth-upgrade]].

address form [ Taeki, harmony TRUE ] : `AMOS7.<user>.workbench.<nnnnn>` e.g. AMOS7.taeki.workbench.00000 -- per user,
several numbered workbenches [ screens ], models as users too [ AMOS7.claude.workbench.00000 + AMOS7.kimi.workbench.00000 also TRUE ].

numbers replace hostname subdirs [ Taeki ] : a new workbench looks up the numbers already initialized in the
backup and takes the next free one -- another host or a later session just gets another number ; host \ session \
ntime are record attributes, not part of the name [ a workbench can move ]. allocation in one place [ backup receiver ]
or taken only once the backup confirms it, against two hosts racing.

open [ later, or by context per host ] : auto-sync vs collect-only to redundant n7fs disks ; unsynced hosts just see
gaps in the sequence -- numbers are unique, not contiguous, gaps are harmless.

ring numbering [ Taeki ] : archiving cleans the lowest numbers first ; rollover early [ e.g. 10k or 50k, not 99999 ],
the range above = implicit overflow space if archiving lags. a number is reused only once its old workbench is
confirmed in the archive, never a live \ unarchived one. threshold [ Taeki ] : 77777 -- `workbench.rollover.77777`
and `77777=00000` pass [ 77777 alone \ AMOS7.taeki.workbench.77777 too ambiguous ] : config key workbench.rollover = 77777.

**Why:** scratch work was lost \ restored by runs and lives on one host. **How to apply:** after the 2026-12-30
reset : short design [ commands, storage, backup + sync job, read bin/p7-backup job format first ], then a kimi brief.
step 2 done 2026-12-30 : briefs \ reports \ loose notes are in `AMOS7.claude.workbench.00000`, shelves ready sent
report parked, read under /var/protocol-7/workbench/claude/00000/, write with
`p7c workbench.write+ bench=<address> name=<shelf>/<file> < <file>`. older notes naming data/scratchpad/<file> :
look in `parked` \ `sent` \ `report`. data/scratchpad/ itself stays : bmw-L13 named imports are the public, tracked
variant [ Taeki ], everything else there is ignored. step 3 live 2026-12-30 between darksun-11 and azurum : one holder per workbench, readable mirrors, `workbench.pass-on
<address> <host>`, `workbench.mirror` [ the WSL host does both directions, azurum can not reach it ]. claude sessions :
end it, `bin/session-mirror azurum:/data/source/protocol-7` [ run on the WSL host ], `/resume` there. sign on one host
at a time, pull there first [ key is on azurum + tachyon too ]. open : archive, rollover, taking over from a lost host.

#,,,.,,,,,.,.,...,..,,.,,,..,,.,,,,,.,.,,,,,.,..,,...,...,,,,,.,.,,..,.,.,.,,,
#FNTOIZU2FVYXQJXQBUC4UUGDJO5M65MQVNTUG37UWR6EDV5KS2UIXLE2PFHU5RFG6IW7PLGMFNCNA
#\\\|NNYZIIN2LV7XGF2JQ56QWTSOMB6U5ZRRAOT42CJER37JDAZD2BI \ / AMOS7 \ YOURUM ::
#\[7]5XPOKBPNGL5QQYZJGIJB2DP6FEPGNSONKWBVASEVSQF6ZRVFD4BA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
