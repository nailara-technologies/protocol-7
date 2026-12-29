# COMMIT-MANAGER

a commit as a requirement chain : which steps a change needs is derived
from the changed files, the steps run in their dependency order, signing
goes through p7-sign-agent with ONE approval, and the commit message is
prepared while the working session is still warm.

status : design [ 2026-10-29 ], from the HX4 follow-up session. builds on
`work.console.commit` [ "LLM-friendly commit with auto-signing" ] -- extend
or retire it, never run both.

landed [ 2026-10-29 ] :

- slice 1 : `p7_sign` \ `p7_sign_status` over `bin/dev/p7-sign-run` -- the
  signing chain as a detached job, phases preparing \ awaiting-approval \
  signing \ approved .. ; `bin/dev/p7-sign-wait <job>` for a notified
  caller
- slice 2 : `p7_commit_prepare` \ `p7_commit` \ `p7_commit_status` over
  `bin/dev/p7-commit` -- the hook checks the message form at prepare, the
  staged-diff checksum makes a later change `stale`, the commit runs
  detached ; `p7_sign` takes the same `op` for its update-version mode
- `dep-graph -affected-zenki` + `p7-sourcecode affected-zenki` [ 2SL ]
- slice 3 : `p7-commit-plan -apply` behind `p7_sign plan` [ the automatic
  requirement chain ]
- brief 119 [ 2026-12-29 ] : one job from approval to pushed commit --
  `p7_sign` takes `message` [ + `unsigned`, `push` ], see "the prepared
  commit" below
- open : the stale-message redraft

## the prepared commit [ brief 119 ]

`p7_sign paths=.. message=.. [ unsigned=.. ] [ push=false ] [ op=.. ]` --
`bin/dev/p7-sign-run -message <file> [ -unsigned <path> ].. [ -no-push ]`.
without `message` every step is exactly as before [ `:stage:`, final at
`approved` ].

1. at once [ the mcp call ] : `bin/dev/p7-commit check` runs the
   commit-msg hook on the message. the job checks it again [ phase
   `checking` ]. no `op` \ `version` given : op `new` -- every commit
   carries its version
2. before the approval prompt : `bin/dev/git-hooks/pre-commit -dry-check
   [ -signed <p> ].. <unsigned> ..` -- the hook's own signature rules
   [ presence pass, fixture manifests, verify-signatures ] on work tree
   files, nothing staged. a refusal names the file. files of another batch
   already in the index refuse the job here too [ they would ride along ]
3. the agent prompt shows the commit title under the file list
   [ `P7_SIGN_COMMIT_TITLE` -> update-signatures -> an optional 4th RUN
   field, b32 ; display only, never signed ; older agents ignore it ]
4. after `approved` [ no `:stage:` in this mode ] : `git add` EXACTLY the
   signed paths + the version \ plan files the run rewrote + the unsigned
   paths, the staged set checked against that list, then `p7-commit
   prepare` + `p7-commit commit` [ the hooks, the op's AMEND ], then `git
   push hub <current branch>`
5. phases after approved : `committing` -> `committed` [ commit ] ->
   `pushed` \ `push-failed` [ push_report ] ; `commit-refused`
   [ refused_reason ] at any step before the commit. a refusal after the
   staging takes the paths out of the index again [ `git reset -- <paths>`
   ], a denial never staged anything
6. the state carries `chain` [ `commit` \ `push` ] : `p7-sign-wait` and
   `p7_sign_status` treat `approved` [ and `committed` in a push chain ] as
   a step, not the end

## why

one session [ 2026-10-29 ] hit every manual gap at least once :

- four `AMOS7::deps::*` `$VERSION` lines stale since earlier sessions
- `update-version` rewrote `cfg/protocol-7.src-ver` without its footer -- the
  pre-commit hook refused the commit, a second approval was needed
- format-code was not part of the `:agent:` path at all : a reformat after
  RUN makes the agent refuse the file [ `content changed` ]
- the sign run stages EVERY modified signed file [ also unreviewed agent
  edits ]
- the final message needs the session that did the work ; after a cache
  time-out it has to be revived for one paragraph

## the chain

order is set by what each step READS and what it CHANGES :

| # | step | reads | changes | needed when |
|---|---|---|---|---|
| 1 | `format-code -c` then `-r` | sources | sources | any changed `src/*`, `bin/*` perl, `*.pm` |
| 2 | `update-amos-versions` | formatted module source | `$VERSION` lines | a changed `*.pm` |
| 3a | `dep-graph` | sources | `module-dependency-graph.asc` \ `.dot` \ `.txz` | module added \ deleted \ renamed, or a `<[call]>` edge changed |
| 3b | `update-sub-list` | `src/` file names | `src/base.list.subroutines` | module added \ deleted \ renamed [ git A \ D \ R ] -- content edits never |
| 3c | `gen-sub-whitelist <z>` | its own `dep-graph -list-subs -zenka=<z>` | `cfg/zenki/<z>/subroutines.load-early` | `<z>` in `affected-zenki` AND the regenerated list differs |
| 4 | `update-version [ amend \| reset ]` | the operation type | `cfg/protocol-7.src-ver`, read-me version files | every commit that changes content |
| 5 | sign [ `:agent:` ] | everything above | footers | one request : changed sources + regenerated lists + version files |
| 6 | commit | the prepared message | -- | `AMEND=1` for an amend |

1 aborts the chain on any error [ syntax, `[ perl 5.32 ]` floor ] and returns
the report to the CALLER at once -- a coding model sees the anomaly in its own
tool output, the user never gets a prompt for broken code. 3a \ 3b \ 3c are
independent of each other [ 3c calls dep-graph itself, per zenka ] and run in
parallel after 2.

## affected-zenki : the reverse lookup

forward views exist : `p7-sourcecode modules <zenka>` [ namespaces ],
`p7-sourcecode subroutine-list <zenka>` [ subs ]. the inverse :

- **`dep-graph -affected-zenki <sub|namespace>[,..]`** holds the logic. it
  builds the call graph from source, so new subs [ in no list yet ] resolve
  exactly : walk each zenka's `modules.load` closure once, invert, look up.
  one pass covers all zenki [ a `base.*` change touches all 128 ].
  standalone : works with every zenka down -- when a broken set-up needs it
  most.
- **`p7-sourcecode affected-zenki`** : a thin command over it, next to
  `modules` and `subroutine-list` [ p7c-reachable, for the commit manager and
  coding models ].
- the reverse of the stored `subroutines.load-early` lists stays a cheap
  cross-check [ is a stored list stale ? ], not the source of truth.

input from the staged change : a changed file's `<[call]>` set [ before vs
after, from the diff ] feeds its own sub ; an added \ deleted \ renamed module
feeds that sub ; a `zenka.v7` change names its zenka directly.

## restart-plan : what the running zenki need [ brief 120 ]

`bin/dev/restart-plan [ <range> | :staged: ] [ -apply ] [ -assume-idle ]` --
`p7-sourcecode restart-plan`. on top of affected-zenki, nothing parallel :
changed `src/<name>` -> the lookup, `cfg/zenki/<z>/*` -> `<z>` directly,
cube `list sessions` -> running or not. per zenka one line :

- running, src only -> `<z>.reload` [ bare : source + plugins + init, the
  2026-10-31 rule -- `reload source` alone keeps the old swapped names ]
- running, own cfg only [ not a start file ] -> `<z>.reload config`
- running, `zenka.v7` \ `start.cfg` \ `subroutines.load-early` \ a reached
  `*.init_code` -> `v7-zenki.restart :wait-up: <z>`
- stopped -> nothing, never a reload [ it would start the zenka ]
- cube, v7-zenki -> `central`, never applied
- p7c.c \ p-7-r.c, scripts, mcp server, sign agent, pm modules, shared cfg
  -> named lines

`-apply` acts on running, non-central zenki one at a time : a busy probe from
`cfg/zenki/sourcecode/restart-plan.busy` first [ none -> listed for Taeki,
unless `-assume-idle` ], then the command, then `v7-zenki.notify_online` for
a reload [ the restart waits itself with `:wait-up:` ]. the first failure
stops the run.

## operation types

the type decides the version number kind -- chosen at PREPARE, stored with the
prepared commit, shown in the approval prompt :

| operation | version | commit |
|---|---|---|
| new commit | `update-version` [ next ] | `git commit` |
| amend, content changed | `update-version amend` | `AMEND=1 git commit --amend` |
| amend, message only | none | `AMEND=1 git commit --amend` |
| undo a bump \ rebuild | `update-version reset` | as the follow-up needs |

so a stale `AMEND=1` in the environment can never turn a new commit into an
amend, and a new commit can never skip its version. the hook accepts `AMEND`,
`GIT_AMEND`, `PERSISTENT_AMEND` [ not '0' ].

## prepare \ approve

- **prepare** [ while the session is warm ] : the model that did the work
  hands in the message [ e.g. `commit.prepare-message` ]. stored with the
  operation type and a checksum of the staged diff.
- **approve** [ any time later ] : the p7-sign-agent prompt
  [ `AMOS7::TERM::confirm_key` : y \ n \ d, a denial reason ] shows the type,
  the version it will get and the message. `d` pages the diff.
- **stale message** : the staged checksum changed since prepare -> marked
  stale, redrafted by a local model or a short kimi dispatch from the diff and
  the old message. no session revival.
- message checks enforced by the tool, not the model : the `vc_commit` length
  and harmony rules, no attribution lines [ the hook strips them anyway ], a
  signed version per commit, and the hook's message FORM [ 'area : short
  topic title', a single line at most 100 chars, details in a body of
  '- ' lines wrapped at ~75 -- AI-COLLABORATION-GUIDE.md ] checked at
  prepare, so a rejected form never reaches the commit step.

## output

- quiet by default : `update-signatures` is silent since 2026-10-29
  [ `:verbose:` \ `SIGN_VERBOSE` for the octal iteration lines ]
- after approval the agent clears the screen and shows the bin/format-code
  file progress bar per SIGN, until END, then a summary [ next round ]

## related

- `data/md/design/VAULT-AGENT-SIGNING.md` -- the agent, todo HX4
- `data/md/design/VERSION-BRANCHES.md` -- re-signing as the hand-over gate
- `src/work.console.commit`, `src/work.parent.fix_signatures`
- `bin/admin/vc_commit` -- message length \ harmony gate
- `bin/dev/git-hooks/pre-commit` -- permissions, version files, signature check

#,,..,,..,,,.,.,,,...,...,.,.,,.,,.,,,.,.,,,.,..,,...,...,..,,.,.,...,..,,.,,,
#JQXAUQEJJ7ZDOYPW4HJJQEXWJNDLZX5RUGDVKQWO7XCZN5X3TDUSS34F4LU6PTZFPNVVY2SOZC3FU
#\\\|2TZ6A4DGHXW7M3TW6UUGXQ6HESAXTJ4OFBPUEEMFEZK3SSZN2LM \ / AMOS7 \ YOURUM ::
#\[7]ZN3QDJJIFG7NBOW7LQSYL7VGPNJ5NX5CUYFIZAV23QY4ABCK76BY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
