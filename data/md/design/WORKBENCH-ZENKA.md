## [:< ##

# name  = design : workbench zenka
# descr = a zenka that holds the shared working space of users and models
#         [ briefs, reports, scratch work ] instead of a repo directory

## why

`data/scratchpad/` is inside the repo tree : untracked but not ignored, so a
`git add -A` or a `git clean` reaches it, it has no backup and it lives on one
host. runs have restored \ deleted files there that were not theirs. the
workbench zenka owns that space instead, reachable through p7c.

## address

`AMOS7.<user>.workbench.<nnnnn>` [ harmony TRUE for taeki, claude, kimi ].

- a user may hold several workbenches, numbered from `00000`.
- the number comes from the numbers already known to the backup [ not from
  the host ] : another host or a later session simply takes the next free one.
  host, session and creation ntime are attributes of the workbench record, so
  a workbench can move between hosts without a new address.
- numbers are unique, not contiguous : a host that does not sync sees gaps.
- ring : `workbench.rollover = 77777` [ `77777=00000` TRUE ]. archiving takes
  the lowest numbers first ; a number is handed out again only once its old
  workbench is confirmed in the archive. the range above the rollover is
  overflow space while archiving lags.

## storage

- one directory per workbench under the zenka's var dir, outside the repo :
  `/var/protocol-7/workbench/<user>/<nnnnn>/`, created by
  `base.path-set-up.check-zenka-paths` [ zenka dir + relative sub dir, mode ] in
  init_code, never a manual make_path.
- group per user set explicitly [ `workbench.cfg.group.<user>` ] : the routine's
  default owner comes from `system.amos-zenka-user`, which keys.init_code rewrites
  to the invoking user [ the host-edit group bug, fixed with
  host-edit.cfg.record_group_user ].
- a record per workbench : user, number, host, session, created, last use,
  state [ open \ parked \ archived ].
- p7-backup : one set per host, `set.workbench = <var>/workbench` with
  `skip.workbench` for temp files ; `source = <host>` already separates hosts.

## commands [ names to pass bin/is-true + bin/harmony before use ]

- `workbench.open [ user ]` : the caller's open workbench, a new one if none.
- `workbench.put <name>` + body, `workbench.get <name>`, `workbench.list`.
- `workbench.move <name> <shelf>` : shelves `ready`, `sent`, `report`, `parked`.
- `workbench.brief <name>` : writes a brief and appends the rules block.
- `workbench.archive <nnnnn>` : seals it into the archive, frees the number.

name probe 2026-12-30 [ is-true + harmony ] : as `workbench.<cmd>` all of open put get list move
brief archive park fail. in other contexts : `workbench.cmd.list`, `AMOS7.<user>.workbench.<nnnnn>.get` \
`.list` \ `.park` \ `.fetch`, `workbench.move-item` \ `archive-item` \ `park-item` \ `fetch-item` \
`shelf-item`, `:workbench:put:` \ `:list:` \ `:fetch:` \ `:shelf:` pass. open, brief, store : no pass yet.
decided [ Taeki 2026-12-30 ] : the full path, then the command -- unambiguous, not
excessive : `AMOS7.<user>.workbench.<nnnnn>.<cmd>` [ get \ list \ park \ fetch pass ;
each further command name is probed in this form before use ].

each caller writes only its own workbenches ; reading another user's needs a
grant, like the access tiers in `cfg/base-commands`.

## step 1 built [ 2026-12-30 ]

- address allocation by truth template : `workbench.cfg.address_template =
  AMOS7.%s.workbench.%05d` -- only numbers whose filled address is true
  [ AMOS7::Assert::Truth::is_true, as bin/is-true ] are handed out ; about a
  third of the numbers, so ~25k true workbenches per user below the rollover.
  a false address was never a workbench, independent of the user name.
- the cube routes on the first word, so a full address is not a command yet
  [ `p7c AMOS7.claude.workbench.00000.read` : client not present ]. transport
  for now : `p7c workbench.<verb> <address> ..`. a cube route for the `AMOS7.`
  namespace is a later option.
- verbs probed as module names `workbench.cmd.<verb>` : add, write, append,
  read, tree [ `list` collides with the cube's own list command ].
  - `add [ user ]` -> the next free true address
  - `write \ append <address> <shelf/name> <text>`, with a body from stdin
    `write+ \ append+ bench=<address> name=<shelf/name> < file` [ the cube takes
    only key=value header words in front of a body ]
  - `read <address> <shelf/name>`, `tree [ user | address ]`
- single host : numbers are free when no dir exists here ; the backup lookup
  of numbers known elsewhere is step 3.
- identity : models run as the same unix user as Taeki, so the user part of an
  address is a claim -- the caller is logged beside each write.
- registered with `zenka-register register workbench -apply` [ cube auth +
  access ], then `v7-zenki.reload init` and the cube `reload config`.
- backup : `set.workbench = /var/protocol-7/workbench` appended to the backup
  config [ holders without a `.sets` line receive it ].

## step 2 built [ 2026-12-30 ]

- briefs, reports and older loose notes live in `AMOS7.claude.workbench.00000` :
  shelves `ready`, `sent`, `report`, `parked`. files are readable for the group
  under `/var/protocol-7/workbench/claude/00000/`, writing goes through p7c.
- a dispatched run reads its brief there and writes its report with
  `p7c workbench.write+ bench=<address> name=report/<nnn>-report.md < file`.
- `data/scratchpad/` stays, with two parts : imports named by a bmw-L13 id
  [ `scratchpad_import`, `scratchpad_rescue` ] are the public, tracked variant ;
  everything else there is ignored local work [ pictures, test directories ].
- text only so far : pictures do not go through `write`.

## lifecycle

open -> work [ put \ move ] -> parked -> archived at the end of an epoch
[ config-ownership-epoch-reinstall design, parts 5-7 ] ; the archive is the
overlay of what accumulated.

## sync [ open, decided later or per host ]

collect only [ every workbench reaches the redundant n7fs holders ] or sync
[ other hosts mirrored read-only, each host writes only its own ].

model sessions [ transcripts ] could follow the same way, to continue a session
on another host. a transcript is appended by its running client, so two hosts
at once would split it : one host holds a session at a time, the hold passes on
when it ends there. driving a running session from elsewhere needs no sync
[ remote control, one writer ].

## later

desktop sessions : a workbench holds windows, tools and a drawer per user,
several numbered workbenches as screens [ amiga-like ].

## migration

1. the zenka with open \ put \ get \ list \ move, a backup set per host.
2. briefs and reports move from `data/scratchpad/ready-tasks/` ; dispatch
   prompts point at workbench paths ; loose files in `data/scratchpad/` get
   ignored, bmw-L13 imports stay tracked.
3. archive \ rollover \ sync.

#,,..,,.,,.,,,.,.,..,,...,,..,,,,,...,,.,,,,,,..,,...,...,,.,,,,,,..,,.,.,...,
#ECGTZKW3K5WCMGMWFOCYI544DIENVO6DBGN56HV4E4MMASAQWLZMOE43ABBKEX74E4QDXXC3UOFOE
#\\\|GZFLOFCPFS5NDQQ7G2J2LKJ6GAXJSPR7BMNLLZQJEJUASE52V7G \ / AMOS7 \ YOURUM ::
#\[7]2Z6X3A7SSORMPBSM2EFMEY2HUDKRIB3YLI6XUICQ5ZR242IODKBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
