# coding : policy store and safe action queue

status : IDEA 2026-11-28 -- owner agreed on the shape ; nothing built.

## why

standing permissions and policies are spread over CLAUDE.md, ~100 memory
files and the conversation. every session re-derives them by reading ;
'for now' ones go stale unnoticed. and before any restart \ reload a model
has to find out itself whether it is safe [ a render running, a sign run
pending, a lease held ] and weigh the impact. the coding zenka can keep
both current, in parallel, for every model [ claude, kimi, a local or a
joining external one ].

## policy store

- one record per policy : scope [ project, host, command, data class ],
  conditions [ context : 'restart without asking, not while a render
  runs' ], validity [ permanent, until revoked, until <date>, 'for now'
  with a review point -- it returns as a question, never goes stale
  silently ], source [ who granted it, when, why ]
- queried, not re-read : `coding.policy may <action> [ <scope> ]` answers
  yes \ no \ ask, with the record [ source, date, the why ]
- fail-closed data classes [ credentials, health, exact location,
  finances ] are policies no context condition overrides
- changes : proposed with a reason, approved by the owner, recorded ;
  repeatedly accepted kinds may become pre-approved [ never judgement or
  character ]
- first contents [ from memory and CLAUDE.md ] : push base freely, no
  force push \ rewrite without the owner ; root ssh to the servers ;
  remote restarts \ reloads without a per-step ask [ name them ] ; never
  print a config file whole ; multiuser off for now [ review ] ; kimi
  never touches files it did not change ; no edit while its sign run is
  pending ; never DELETE a v7 model entry

## safe action queue

- `coding.queue-action <action> [ notify=<target> ]` : eg. a zenka restart.
  the zenka waits until safe, runs it, notifies when done [ or why not ]
- safety conditions per action, kept by the zenka : no render \ gpu lease
  in use, no pending sign run on the files, no commit in progress, no
  place \ drill running, the owner's appointments [ events reminders ]
- the policy store decides whether the action needs the owner at all ;
  the queue only ever runs what a policy allows
- BUILT 2026-11-28 [ local ] : events gate safe:<scope>, coding.safe-check,
  coding.queue-action \ queued-actions ; checks : render, gpu lease of the
  target, jobsite cycle, sign queue, commit, n7fs place \ drill, a turn
- next : remote hosts -- `safe:host@<alias>` checked ON that host [ its
  coding, or a remote route ] ; eg. a teardown on zulum waits for its
  jobsite assessments [ 2026-11-27 the owner skipped one by hand ]
- base layer [ no task zenka needed ] : a generic `<zenka>.working` answered by
  every zenka like `heart` -- `idle`, `working : <item>` per line, or `unknown`
  [ nothing adopted yet, never idle ]. base.working.add <key> <text> \
  base.working.remove <key>, or a zenka hook [ invoke-web reads its queue ].
  safe-check asks it for every scope ; unknown = the fallback probe, else
  working. order : base.cmd.working + registry, invoke-web + jobsite adopt it,
  safe-check switches [ owner idea 2026-11-28 ]
- then : zenki register what they DO at the task zenka [ task.claim +
  task.touch renewals = working, an expired claim = crashed \ hung ; the record
  holds a resume point ] -- safe-check asks for active claims of a zenka \
  host instead of per-zenka probes [ render, jobsite cycle stay as fallback ],
  a restarted zenka resumes its expired claims, a queued teardown can ask
  claimants to finish or park first. invoke-web renders and jobsite cycles
  first [ owner idea 2026-11-28 ]. config controlled : `<zenka>.cfg.
  task_register = auto | on | off` [ host overlay can set it for all ] --
  off : never ; auto [ default ] : check `present task` first, absent =
  register nothing and set a v7-zenki.notify_online wait [ the pattern of
  base.strm.subscribe.wait-online \ on-restart ] ; when task appears or
  restarts, register the work still running then. a missing task zenka
  never blocks or slows the work itself
- a queued action shows in coding.handover until it ran ; it can be
  dropped ; a wait past a limit notifies instead of running late

## rules for the implementer

no sha, no json internally ; native p7 config style ; lowercase comments
with [ ] brackets ; perl floor 5.32 ; new commands need their zenka.v7
list, whitelist and access entries ; timers via base.interval.next ; no
commit, no sign, no reload ; never touch files you did not change.

#,,.,,.,,,...,,..,.,,,...,...,.,,,.,,,,,.,,.,,..,,...,...,.,,,,,,,.,,,,..,...,
#EOEGOBURR2S5IUAQJPDDTCCN35QZADMY5RKEGBE5MNT4K73FVD5ZNKF75UXWGIV2AR4O2TSTZHPSA
#\\\|R4FMO6BQNIQICP7XDMAND6HTQBSHID4KTWRQU2KVDA3EIEWL3N5 \ / AMOS7 \ YOURUM ::
#\[7]67NW7IYGQEY364JG7TLBEI4HRYFU4HHA2W6AACXULOZ3RBHC6OCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

## done -- slice 1 [ 2026-12-02 ]

files :
- `src/coding.policy.read` : versioned native config reader, per-record AMOS
  checksum validation, single-record and all-record reads
- `src/coding.policy.write` : validation, AMOS ids, ntime timestamps, escaped
  whole-store writes, replacement without identity or creation-time changes
- `src/coding.policy.list` : creation-ordered records, exact field filters,
  for-now review-due selection
- `bin/dev/tests/coding-policy-test.pl` : standalone temporary-directory test
- `data/tasks/coding-policy-store-and-safe-queue.md` : this completion note

record shape : action, yes \ no \ ask decision, scope kind \ value, conditions,
validity type \ until \ review, source who \ when \ reason, proposed \ active \
revoked status, created \ updated ntime and checksum. data-class decisions are
restricted to no. no zenka wiring or configuration was added.

test results : `perl bin/dev/tests/coding-policy-test.pl` = 16 passed, 0 failed.
`bin/format-code -c src/coding.policy.read src/coding.policy.write
src/coding.policy.list` = all syntax valid, no reflow requested. the test was
run again after formatting with the same 16 \ 0 result.

live check needed later : load the three modules in a coding zenka with the
real `file.read`, `file.write` and `chk-sum.amos` helpers, then write \ read \
list a record at the default zenka data path. no live zenka check was done in
this slice [ no start, restart or reload permitted ].

#,,,,,.,,,...,,,.,,.,,...,.,.,,,,,.,.,,,,,..,,..,,...,...,..,,,..,..,,,,,,,..,
#KNXKBJYB2QIBN7BHCPSYHJ3JZZ72QASY6K6ZRT54642ZQ2PLPZE3WEKVPHOKXGNDIC4ZLOXLYNZKQ
#\\\|D53I4LD7KYZSLTYG2UB5JDD2P4DBXIQAXU7K7ULZ7QNSGULMFUR \ / AMOS7 \ YOURUM ::
#\[7]N6I5HNUQYFKFTTMMU66RO2L7LEQJPOPRPTJZYCJOSGMOEDEQJ4DA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
