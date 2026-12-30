# MEMORY-completed — Completed Sessions & System Status

session archive index and current live-system status (queue/roadmap, resolved bugs).

## Completed Sessions
- [topic-completed](topic-completed.md) — all session summaries (Feb 2026 → present)
- [pre-commit signature scoping, 2026-09-13](topic-completed-precommit-signature-scoping-2026-09-13.md) —
  ADR idea 1 done, commit `6ad8a043b`: `:inlist:` flag on verify-p7-signatures/update-signatures
  intersects a candidate file list against the authoritative signed corpus; pre-commit now scopes
  its verify pass to staged files instead of the whole tree. Idea 2 (background inotify-based
  speculative signature precomputation) is still open, not started.
- [X-11 xvfb crash-loop + cleanup, 2026-09-06](project-x11-xvfb-crash-loop-and-cleanup-2026-09-06.md) —
  started as a task-file triage check, ended as a full live fix: 7 bugs found and fixed
  (duplicate job-queuing crash-loop, status/list/stop reading the wrong data structure,
  crash-vs-requested-stop log wording, shared global buffer/first_error + misplaced "done."
  predating multi-server support, xkbcomp log_whitelist). Full `xvfb-start`/`status`/`list`/`stop`
  cycle, including two concurrent displays, now works end-to-end at default verbosity.
  See [[feedback-audit-shared-state-when-multi-instance-bolted-on]] for the reusable git-archaeology
  technique that found bug 6. **Same-day follow-up**: new `X-11.disp-ctl`/`X-11.cmd.xvfb-display`
  let the zenka's 39 existing window-management commands operate on an xvfb auxiliary display via
  `local`-substituted globals, not just the primary — live-verified per-display isolation (aux
  correctly reports no Composite/DPMS support while the primary, queried in parallel, still
  correctly reports its own), zero changes to the 39 existing commands themselves.
  **Same-day follow-up 2**: `xvfb-start` no longer takes a caller-chosen display number at all —
  it auto-allocates one atomically via `base.gen_id` (harmonically-true, collision-checked against
  every live display) plus a reversible `x-<vax-int>` reference label, and every other xvfb command
  now accepts that label as an alternative to the raw number. Caught a live `and`/`=` precedence
  compile warning in the process (`ptd -c` doesn't catch it, the zenka's own restart output did).
  **Same-day follow-up 3**: `mpv[x-id]`/`web-browser[x-id]` subname routing — `base.X-11.get_display`
  now decodes an `x-<label>` subname locally (pure math, no round trip) instead of always querying
  the primary. Found and fixed a real, pre-existing, codebase-wide bug along the way:
  `X11::WM::new()` did a bare `shift` instead of shifting the class first, so every
  `X11::WM->new($X)` call site silently discarded its connection argument and fell back to
  `$ENV{DISPLAY}` — masked for years because the primary's own env coincidentally matched. See
  [[feedback-arrow-call-into-bare-shift-constructor]].
- [task-archiving + kimi dispatch queue, 2026-09-05](project-2026-09-05-task-archiving-and-kimi-dispatch-queue.md) —
  built `bin/dev/task-scan-candidates`, archived 29 landed-but-stale task files, cleared a 4-item
  prioritized dispatch queue: cred-mesh/transport test-harness bug, 4 research-extraction findings,
  `-diff` flag on both `ptd` and `format-code` (all 3 via kimi), and `models.discover` consolidation
  (implemented directly once kimi quota ran out, 2 dead commands removed outright, live-verified).
  Fixed 2 kimi-dispatch-workflow gaps at the template level (stale v7-zenki naming, live console
  tap). See [[feedback-verify-bug-still-open-before-scoping-dispatch]] for the one process gap
  found in my own pre-dispatch check, [[feedback-gen-sub-whitelist-no-arg-full-repo-regen]] for a
  tooling gotcha caught mid-implementation.
- [httpd route-arg parsing fix](topic-httpd-route-arg-parsing-fix.md), [jobsite stray-job recovery](topic-jobsite-stray-recovery.md) — LANDED 20bdf36ff / a52a6a4b8
- [coding-zenka resilience + model switch](project-coding-zenka-resilience-and-model-switch-2026-07-21.md) —
  LANDED b9689d5ad..047c5d338: ask-reply timeout/backend-key bugs, default model switched to
  ZDMAPAY:AR3OCKQ (vision-capable, VRAM-tuned), self-test retry+restart resilience (2 bugs found
  live-testing the fix itself), bin/ptd exclusion regex, SUGGESTION-INTEGRATION-QUEUE.md marked
  blocker-level. task-append backend-lock-leak bug diagnosed + unstuck live, NOT yet code-fixed.
- [session-handover-shm-a](project-2026-11-05-session-handover-shm-a.md) — previous [ 1d367968a ] : shm A live
- [session-handover-claims-top](project-2026-11-05-session-handover-claims-top.md) — previous [ 0d973a15d ] : jobsite stall = missing task.touch grant, claim handling, task.release, system.top ; next : shm A
- [session-handover-pressure-io](project-2026-11-05-session-handover-pressure-io.md) — previous [ 89bd19d39 ] : io pressure, VWF, nshell EIO fix, route collapse + per-session liveness ; next : shm A [ kimi ]
- [session-handover-headless-design](project-2026-11-05-session-handover-headless-design.md) — previous [ bf926a491 ] : login-screen transition modes, headless X-11 \ console hardening \ host-admin log design ; open : devmod-ack, editor fixes
- [session-handover-transport-claims](project-2026-11-05-session-handover-transport-claims.md) — previous [ 0d60550d7 ] : transport non-blocking, oversized packets refused, scan lists in parts, task keep-alive
- [session-handover-lock-mode](project-2026-11-01-session-handover-lock-mode.md) — previous [ 44b7b9331 ] : login chain + lock mode s2a live
- [session-handover-login-screen](project-2026-10-31-session-handover-login-screen.md) — previous [ 377bb2f69 ]
- [session-handover-external-access](project-2026-10-31-session-handover-external-access.md) — previous 2026-10-31 [ c4068daf0 ]
- [session-handover-jobsite-replica](project-2026-10-30-session-handover-jobsite-replica.md) — previous [ c7189ffb7 ] : replica mode live

## System Status
- [next-steps](topic-next-steps.md) — queue, roadmap
- [ncode write-path landed 2026-07-24](project-ncode-write-path-2026-07-24.md) — suggest/apply/assess wired to p7c + live-verified (ptd -c gate, chmod-child grant/restore, file.temp scratch, context modules.load fix); pattern-schema fix (steps synthesis + backreference bug) landed same day via first real claude_dispatch use, see [[topic-ncode-pattern-learning-loop]]; open follow-ups in [[topic-next-steps]]
- letsencr working; reasoning.branch.* LIVE; coding zenka operational
- [signature endline bug](bug-signature-endline-restoration.md) — RESOLVED: state-0/7 harmonized
- [auth.client namespace split](topic-auth-client-namespace-split.md) — LANDED b674ecd80/ae6b1f79b:
  auth.* server/client split, undef-subs buffer + console_report toggle, new base.code.*/base.mod.exists
  primitives. nshell/cube swept clean-ish; coding + ~90 other zenki not yet swept.
- [base.handler.whitelist_miss eval->call_optional migration](project-depgraph-conditional-calls-blindspot.md)
  — LANDED c3870ebe5: crypt/source calls gated on base.mod.exists instead of eval; whitelist regen shrank
  as expected but bin/dev/dep-graph doesn't understand the conditional-call pattern yet.
- [reload modules.load + p7_mod.loaded registry fixes](project-reload-modules-load-registry-fix.md) —
  LANDED 1a3f2a33c: base.cmd.reload now unions modules.load into the reload set (caveat: modules.preload/
  literal load_modules calls still missed); whitelist_miss no longer pollutes base.p7_mod.loaded with
  leaf sub names on self-heal; cube's modules.load gained ascii + format.yaml.
- [sys-deps wiring completion](project-sys-deps-wiring-completion.md) — LANDED 255d8cc43 (+ v7 prereqs
  81403b3b8/c06c9d503/c80dfacfc/e1ca9351e): retired debian zenka's dependency-management stack +
  session's dependency-check half per the sys-deps-zenka-audit disposition table (K3 dispatch); v7
  gained auth.client/ascii/format.yaml in modules.load along the way. Real pipeline bugs in
  AMOS7::deps::* found+fixed during live verification, not just deletion.
- [ondemand-zenki registry wipe](project-ondemand-zenki-registry-wipe.md) — LANDED 255d8cc43:
  v7-zenki.set_up_ondemand_zenki was fed only the added-since-last-run delta, wiping <v7-zenki.ondemand_zenki> to
  empty on reload; broke clean-idle-shutdown detection for every on-demand zenka (restart-loop despite
  restart.disabled). Confirmed live at 0/56, fixed, confirmed 56/56.
- [ondemand idle timeout vs active STRM streams](ondemand-idle-timeout-active-streams.md) — LANDED
  9eba08e3d + a4fdfa300: base.event.callback.io-idle-restart now checks base.stream.*'s existing
  session/streams/producer state before re-arming shutdown; on-demand zenki serving live STRM push
  subscribers (graphics-matrix, X-11, nodes, kimi-web, ticker, radio, discover, external, mod-test)
  no longer get shut down mid-subscription every idle cycle. Two follow-up regressions found via
  live testing and fixed in a4fdfa300: 8 producers weren't calling base.stream.close on push
  failure (leaked producer state, permanently blocked re-arming); the idle watcher itself is a
  one-shot that needed an explicit nudge from base.stream.close to notice cleanup happened.
  graphics-matrix.init_code also made reinit-safe (mkdir/timer registration were reload-unsafe,
  unrelated pre-existing bug found in the same session). Both directions live-verified.
- [base.log vs base.logs sprintf confusion](feedback-base-log-vs-logs-sprintf.md) — LANDED 9eba08e3d:
  113 call sites across 63 files were passing a %s/%d template + args to base.log (which never
  sprintfs) instead of base.logs; root-caused a live p7-log crash-loop, then swept codebase-wide via
  kimi k2.7, independently re-verified clean.
- [dependency restart reconnect primitive](project-dependency-restart-reconnect-primitive.md) —
  LANDED 7e83d6915 + a18850091: new v7-zenki.notify_restart + base.zenka.on_restart primitive, so a
  running zenka detects when a dependency it has a stateful relationship with restarts (STRM
  subscribe, SHM handshake) and reconnects automatically. Opus's first pass used instance_id as
  the restart signal -- wrong, v7-zenki.zenka.instance.restart reuses the same instance_id in place --
  corrected to cube_sid, which changes on every restart. Both pilots wired and live-verified:
  protocol-7-menu/powershell pointer-stream (SHM) across two consecutive v7-zenki.restart cycles, and
  base.strm.subscribe's own publisher-restart re-affirm gap (STRM, dispatched to kimi k3,
  independently re-verified) across two consecutive cred-mesh/proxy restart cycles.
- [inline_elf Perl-version infinite loop + 4 more](bug-inline-elf-perl-version-infinite-loop.md) —
  LANDED 30d990d9c..b2a137e64: started as one hang report on `srv-F` after a dist-upgrade to Perl
  5.42.2, ended as a full clean-boot pass across `srv-F` and `srv-U` (5 independent bugs total: the
  inline_elf C bug itself + its dead-code dup, ptd/format-code's P7-macro perl-c false-positive gap,
  .deps/profiles.yaml gaps for graphics-matrix/opencv + a basic-remote-server profile rename, an
  httpsd/web skins-ownership race, a stale web.cmd.skin path). Both hosts clean-start/stop verified,
  all zenki online, no warnings.
- [repo history hygiene + tag-drift fix, 2026-08-06](project-2026-08-06-repo-history-hygiene-and-tag-drift-fix.md) —
  resumed task-archive audit turned up a repo-wide release-tag-drift bug (105/127 tags orphaned,
  mostly pre-existing from a Nov 2025 filter-branch event) surfaced during unrelated history
  hygiene work. New `bin/dev/fix-tag-drift` script + `commit-map` root-cause-split method fixed 124/127,
  deleted 3 genuinely-abandoned-release tags rather than force-matching them.
- [plan-9/storage 9P subsystem, 2026-08-22](project-plan-9-storage-9p-subsystem-status.md) — LANDED
  1be596633: `storage.9p.*`/`plan-9.*` taken from "never worked since written 2026-03-27" to fully
  live-verified real-directory 9P2000 server+client (new `plan-9` zenka, v7/cube-integrated). Root
  cause was [[feedback-use-constant-vs-data-tree-const]] on both sides at once; also fixed cube
  command-name leading-digit rejection, unwired event loop, socket-vs-fd send bug, `File::stat`
  shadowing on new real-dir export code. **Same-day follow-up LANDED 9e759cc39**: opt-in write
  support (`:rw:` + `:symlinks: reject|contained|allow` on `plan-9.cmd.export-directory`, all
  default to the safe/restrictive option), new `storage.9p.read`/`.write`/`.read-file`/`.write-file`
  client primitives (none existed before — client was read-metadata-only), and live verification of
  the already-written-but-never-tested recursive Twalk/scan descent against a real nested tree with
  contained + escaping symlinks. See [[feedback-data-shadow-and-client-server-config-drift]] for two
  smaller findings from the same round. **Third same-day round**: Tcreate/Tremove dispatched to kimi
  k2.7 (narrow, precedent-pointed task file), independently live-verified afterward — caught a real
  malformed-signature-footer bug in kimi's output during review, see the addendum in
  [[fake-signature-marks-ai-scratch-content]]. **Fourth same-day round**: user-requested port-default
  audit found drift in 6 more files, a `plan-9.client` connection-registry-wipe bug (every connect
  discarded the prior one), and — while live-verifying via `amos-term` for the first time this
  session — 3 unrelated pre-existing bugs (missing `Linux::Inotify2` autoload crashing post_init, a
  `qw|A B| . qw|C D|` scalar-context bug silently truncating a timeout message, a cosmetic var
  shadow). Root-caused the whole port-default class to a second, distinct "config that never
  actually wired up" bug (`plan-9.config`, a dead `return {...}` module) — proved empirically, then
  replaced with `plan-9.default_port` in `cfg/shared-params`, genuinely per-zenka overridable. See
  [[feedback-use-constant-vs-data-tree-const]] (broadened). **Fifth round**: user caught a sharper
  diagnosis than my own memory note — `amos-term.list-dir`/`.read-file` weren't just misnamed, they
  had no `.cmd.` wrapper at all; added both, live-verified end to end. **Sixth round**: `Twstat`
  landed (rename+resize subset, new `decode-stat`/`encode-wstat` codec modules), closing out the
  full 9P message set — no deliberately-deferred message types remain. Caught a real `ptd -c` gap
  along the way (a `0xFFFFFFFFFFFFFFFF` literal's non-fatal "non-portable" warning, invisible to
  `ptd -c`, only visible via `<zenka>.show-buffer compile-errors` after restart — user caught it
  first). See [[feedback-ptd-syntax-check]]. History/next-steps live in the linked file.

- [coding zenka resilience session, 2026-09-23](project-coding-async-backend-acquire-reentrancy-race.md) —
  LANDED across 6 commits (`d3fe2d86f`, `d457519dc`, `3f914c7d4`, `0552ea1f0`, `2aede4c23`,
  `3ed9c106d`, `566ea020b`): reverted a prior session's UTF-8-misdiagnosed encoding-default changes
  (would have corrupted `cred-mesh` credential blobs on next write, caught before any real write
  occurred); found and fixed the ACTUAL root cause — `coding.async.backend_acquire`'s reentrancy
  guard letting two independent callers race a task's in-flight round, see the linked file for
  full detail; `coding.cmd.subscribe-session` listener dedup (same race, viewer-side symptom);
  `coding.cmd.stop-task` can now finalize a stalled pending/subtask task with no live round instead
  of refusing it; OOM-killer redesigned to use hardened `v7-zenki.restart`/`.terminate` before ever
  touching a raw signal, raw channel itself fixed to TERM-then-delayed-KILL instead of bare
  `kill(9,...)`; full chmod-child abandoned-side-effect sweep across 12 coding-zenka files + the
  separate `ncode.cmd.apply` system, see [[feedback-chmod-child-revert-on-failed-grant]]; claude
  usage-refresh queue race fixed (kimi's `on_done_list` pattern ported), see
  [[project-claude-usage-refresh-pending-verification]]. Two kimi dispatches did the mechanical
  sweeps (k2.8 single-file, k3 the ~14-file audit), every finding independently verified before
  commit. Process/tooling lessons from the same session:
  [[feedback-git-color-forced-verification-pitfall]],
  [[feedback-git-restore-worktree-needs-source-head]],
  [[feedback-kimi-dispatch-quota-cutoff-reports-completed]].

- [project-2026-09-17-model-sweep-session](project-2026-09-17-model-sweep-session.md) — session summary: model-sweep
  state machine + task-priority coordination + crash-restart fixes all landed and pushed; the
  actual cpu inference binary (llama-server-cpu) segfault root cause is still OPEN (2 discriminating
  tests identified, not run); 19 gpu-crash candidates (real, not cpu-binary noise) saved to
  `/data/backup/session-state/gpu-crash-candidates-2026-09-17.txt` for deletion-candidate review;
  sweep cursor paused mid-run (`cpu : paused [ circuit-breaker ] : idx=3/90`), resumable once the
  binary issue is fixed.

- [condition-dependency type:name syntax + start-gate fix, 2026-10-26](project-2026-10-26-condition-dep-start-gate-colon-syntax.md) —
  LANDED 7aa570722: `v7-zenki.zenka.cmd.start`'s dependency loop parsed every token as a zenka, so
  a condition dep (`unix_group.httpsd` in letsencr) failed `start_once` and was then refused by
  `zenka.profile_refusal` under any profile with an on-demand allow list (remote-server-lowram) —
  `:ignore-disabled:` never applied to dependency refusals by design. cmd.start + cmd.restart now
  skip `type:name` tokens with a registered `v7-zenki.callback.object.<type>`; the chain resolver
  evaluates the callback and the job waits in 'depending'. Condition syntax switched '.' -> ':'
  (`unix_group:httpsd`) — dots are p7's routing separator, colon the cfg qualifier; old dot spelling
  now inert (hard switch). New 'condition dependencies' section in test-v7-zenki-start-gate.pl;
  live-verified on delta (ondemand start included), user countersigned. Same-day follow-up:
  `v7-zenki.parser.dependency_chain` joined 'zenka_name' for every chained object and warned on
  condition objects — LANDED 1c904b113, renders them as `type:name`.

- [dist-upgrade streaming condenser, 2026-10-26](project-2026-10-26-dist-upgrade-streaming-condenser.md) —
  LANDED 7cfd53b50: the dist-upgrade zenka ran ~1.8s no-ops exiting 0 (backtick buffering +
  help-fallback shape + sudo env_reset stripping DEBIAN_FRONTEND -> whiptail blue-screen blocks).
  Extracted the condenser into AMOS7::deps::aptlog [src/debian.log.condense now a thin wrapper];
  dist_upgr streams through it line-by-line [reader splits the tty `\r` progress protocol], env
  vars travel inline (`sudo DEBIAN_FRONTEND=...`), {ok, failed_step} with exit 1 on failure ;
  p7-deps styles the whole stream with TERM::Frame and uses the house `\b\b` SIGINT clean-exit.
  Live-verified on delta: ~8s real run through v7, framed, unattended.

## older session handovers [ moved from MEMORY.md 2026-11-14 ]
- [cert-watch-daily-renew](project-2026-11-12-cert-watch-daily-renew.md) — previous : letsencr daily renew + cert_watch live on 4 hosts ; first nightly CONFIRMED 11-13 ; real renew srv-U / F ~11-20
- [n7fs-first-live-round](project-2026-11-11-n7fs-first-live-round.md) — previous : first live N7FS round done, all holders checked ; transport fixes ; events harmonic jitter + list events ; open items
- [n7fs-relay-fanout-filters](project-2026-11-11-n7fs-relay-fanout-filters.md) — previous : stage 6 relay, push fan-out, holder filters landed ; hub topology ; next = live deploy
- [session-handover-n7fs-rescue-chain](project-2026-11-11-session-handover-n7fs-rescue-chain.md) — older : N7FS stages 1-5 part 1, drain \ move, first proven rescue copy ; jobsite stall ; open items
- [session-handover-lease-loop-invoke-proxy](project-2026-11-08-session-handover-lease-loop-invoke-proxy.md) — previous : gpu lease loop with models on hold fixed, invoke.ai proxy + restart requeue, qwen21 holds the legacy models ; open items
- [session-handover-n7fs-format3](project-2026-11-07-session-handover-n7fs-format3.md) — previous : N7FS format 3 complete [ stages 1-3, pushed ], dogfood on format 3, virtual render queue design
- [session-handover-chksum-lease](project-2026-11-06-session-handover-chksum-lease.md) — previous : binary amos_chksum, gpu lease live with pause \ resume
- [session-handover-host-labels](project-2026-11-06-session-handover-host-labels.md) — older : host labels, letsencr join fix
- [n7fs-current-state](project-2026-11-05-n7fs-current-state.md) — N7FS researched 2026-11-05 [ OUTDATED : format 3 built 2026-11-07, see the handover ] ; CLI only, no zenka user yet

## session handovers moved from the index 2026-12-03
- [session-handover-invoke-reclaim-yield-resume](project-2026-11-29-handover-invoke-reclaim-yield-resume.md) — 2026-11-29 \ 30 : invoke reclaim, 8 models back, key remap applied, lease loop + output reader + auto-resume fixed, slowdown notice, host reboot
- [session-handover-safe-queue-working-guard](project-2026-11-29-handover-safe-queue-working-guard.md) — 2026-11-29 : safe queue, working, memory guard, invoke-web reinit fixes ; servers pulled, partly reloaded ; later : v7 \ models stall grace by lateness, reload line
- [session-handover-invoke-v7-queue-tools](project-2026-11-28-handover-invoke-v7-queue-tools.md) — 2026-11-28 : invoke.ai v7 live [ merged gallery, gguf encoder, lora ], queue tools, n7fs place oom open
- [session-handover-hotspot-keepalive-drills](project-2026-11-27-handover-hotspot-keepalive-drills.md) — 2026-11-27 : hotspot plugin, cache keep-alive, drill notices, remote pull fixes, heartbeat 19 \ 27 ; tier A drills running
- [session-handover-pulse-stage2-v7](project-2026-11-26-handover-pulse-stage2-v7.md) — 2026-11-26 : pulse for mpv, n7fs safe stop, watcher stage 2 LIVE, v7-zenki spin -> v7 root process draft [ design first, no code ]

- [session-handover-rolling-sessions-reload-grace-n7fs-304](project-2026-12-04-handover-rolling-sessions-reload-grace-n7fs-304.md) — 2026-12-04 : rolling web sessions, complete holders, reload announce DISABLED [ reply lost ] ; next : resilience batch, n7fs 304 tier-A gap
- [session-handover-viewer-lease-fairness](project-2026-12-03-handover-viewer-lease-fairness.md) — 2026-12-03 : viewer live, fair gpu lease [ keep \ interactive \ 77 s ], zulum 11052, unsigned slow-answer fix, viewer child at kimi
- [session-handover-claim-slot-lease-on-demand](project-2026-11-30-handover-claim-slot-lease-on-demand.md) — 2026-11-30 late : stuck claim slot after yield fixed, lease only with gpu work, models.claims, grace 247 s, claim priority plan ; verify one live handover first
- [session-handover-lease-temp-perl-dunst](project-2026-11-30-handover-lease-temp-perl-dunst.md) — 2026-11-30 pm : idle lease ping-pong, gpu temp via wsl nvidia-smi, perl 5.44 repair-after-perl, libgit2 build dep, dunst widest screen, phantom invoke recovery


## session handovers moved from MEMORY.md 2026-12-12
- [session-handover-backfill-deps](project-2026-12-12-handover-backfill-deps.md) — 2026-12-12 late : transcript backfill 6b-1 live, deps cleanup ; next 6b-1b idle gpu lease, 6b-1c rumble paging
- [session-handover-transcripts-protocol-registration](project-2026-12-12-handover-transcripts-protocol-registration.md) — 2026-12-12 : whisper pipeline live, banner + id HMLZS6A + v7.13.1, cookie export, venv, zenka-register
- [session-handover-elements-cursor-indexcube](project-2026-12-11-handover-elements-cursor-indexcube.md) — 2026-12-11 : grid elements, profiles \ phases, webgl cursor hue channels, backward history, indexcube live, next candidates
- [session-handover-rain-routes-beach](project-2026-12-10-handover-rain-routes-beach.md) — 2026-12-10 late : webgl page grid-v17 [ routes, dial, ship flight, lanes, skeleton routes ], design note SPACE-FLIGHT-AND-LAYERED-SCENES, depth lesson, next candidates
- [session-handover-litter-field-color-seed](project-2026-12-08-handover-litter-field-color-seed.md) — 2026-12-08 : design night [ color seed 153846, frame repair, 5 + 2 litter ], open work list

## moved from the top-level index 2026-12-30

- [handover-2026-12-26-rescue-kittens](project-2026-12-26-handover-rescue-kittens.md) — NEWEST : rescue-kittens live, brief 86 overlay detect to review \ test \ sign
- [handover-evening-tts-channels-canary](project-2026-12-22-handover-evening-tts-channels-canary.md) — NEWEST 2026-12-22 evening : n7fs + canary 4 to sign, avatars + channels 6 running
- [session-handover-jobsite-root-writes-kimi-waves](project-2026-12-22-handover-jobsite-root-writes-kimi-waves.md) — NEWEST 2026-12-22 : jobsite root writes fixed, log containment, viewer, history, logo -- all pushed ; open list inside
- [session-handover-viewer-notify-orphans](project-2026-12-21-handover-viewer-notify-orphans.md) — 2026-12-21 : viewer as image viewer, notify icons, v7-zenki orphan fix, blue-doc sizes -- all pushed ; open list inside
- after-reset work queue 2026-12-15 : in ~/.n/private-notes/after-reset-queue-2026-12-15.md -- start the next session there ; NEWEST handover ~/.n/private-notes/after-reset-queue-2026-12-19-handover-2.md [ read HANDOVER 3 at its end ]
- [session-handover-play-ticker-whisper-pids](project-2026-12-13-handover-play-ticker-whisper-pids.md) — NEWEST 2026-12-13 late : whisper de-register, ticker not woken, acquire.play via mpv start fixed ; open : failed episodes, embeddings model path
- [session-handover-acquire-gaps-closed](project-2026-12-13-handover-acquire-gaps-closed.md) — 2026-12-13 evening : sections live, episode list complete, resolver, page_url ; open : play by reference, leveling + segment queue
- [session-handover-window-embeddings-live](project-2026-12-13-handover-window-embeddings-live.md) — 2026-12-13 : bge-m3 window embeddings backfill live, coding idle lease release, stream_child child pids ; next 6b-2 step 2
- [session-handover-native-format-7xz](project-2026-12-12-handover-native-format-7xz.md) — 2026-12-12 late : format variants + nesting live, transcripts .7xz [ 97 migrated ], open list walked backwards
- [session-handover-idle-lease-ticker](project-2026-12-13-handover-idle-lease-ticker.md) — 2026-12-13 : idle gpu lease backfill, live release between segments, native media ids, roll-up ..
- [unix-auth-identity-bypass-fixed](project-2026-09-20-unix-auth-identity-bypass-fixed.md) — FIXED 2026-09-20 [ 421f60f54 ] : unix-socket auth now checks the claimed identity against the ..
- [prng-seeded-without-os-entropy](project-2026-10-06-prng-seeded-without-os-entropy.md) — CLOSED 2026-10-07 : base.prng seeded from OS entropy [ base.prng.entropy_pool ], .base keys regenerated
- [auth-keypair-replayable](project-2026-10-06-auth-keypair-replayable.md) — FIXED 2026-10-06 [ ecaa9b1ac ] : auth wire v2, nonce, labelled sigs, link transcript, server proof, client pin ..
- [host-root-never-created](project-2026-10-06-host-root-never-created-root-held-keys.md) — host-root keys in user-keys\root\ [ root 0700 ], host-root signs cube S, pins = its fingerprint ..
- [link-upgrade-nonce-reuse-fixed](project-2026-10-05-link-upgrade-nonce-reuse-fixed.md) — FIXED 2026-10-05 : link-upgrade ChaCha20-Poly1305 key + nonce reuse across directions ; now a ..
- [cpanm-triggered-inline-elf-utf8-boundary-bug](feedback-cpanm-triggered-inline-elf-utf8-boundary-bug.md) — CLOSED 2026-08-26 [ 67928c32e ad59bfd35 ] : 3 bugs in AMOS7::CHKSUM::ELF + ..

## indexed 2026-12-30, had been in no index

- [bug-fetch-files-huggingface-four-real-bugs-2026-09-10](bug-fetch-files-huggingface-four-real-bugs-2026-09-10.md) — fetch-files.hf-search/hf-list/hf-download/hf-lan-check were never actually working end-to-end -- 11 independent real bugs found and fixed live in one ..
- [bug-forensics-dotted-command-names](bug-forensics-dotted-command-names.md) — RESOLVED 2026-07-31 -- 6 modules codebase-wide (forensics x2, build x1, ext-pkg x1, calc x2) had dot-containing bare .cmd. command names, which ..
- [bug-jobsite-pending-count-leak-nonassessing-cycle](bug-jobsite-pending-count-leak-nonassessing-cycle.md) — FIXED 2026-08-19 — jobsite.state.load only zeroed a stale pending_count when the persisted cycle was itself scanning/assessing, so a stray positive ..
- [bug-nshell-buffer-replay-bare-reset-color-loss](bug-nshell-buffer-replay-bare-reset-color-loss.md) — nshell round-chain rewind/redo replay lost its blue color after a terminal font-size change (SIGWINCH) — root cause was command_reply's SIZE-mode ..
- [project-2026-10-30-session-handover-sign-tools](project-2026-10-30-session-handover-sign-tools.md) — START HERE 2026-10-30 night 2 [ last 15bca6f7b ] : mcp sign \ commit tools in use, sign-agent deny path fixed, p7-sign-run reuses a sane pending ..
- [project-2026-12-02-handover-tags-viewer-ring-kimi-wave](project-2026-12-02-handover-tags-viewer-ring-kimi-wave.md) — 2026-12-02 late : tags \ viewer \ character ring \ invoke-web batch \ jobsite stats \ coding policy all committed, NOTHING live-tested yet ; kimi ..
- [project-2026-12-05-handover-render-stalls-lease-log-buffer](project-2026-12-05-handover-render-stalls-lease-log-buffer.md) — 2026-12-05 : saturated-gpu render stalls the wsl vm -- invoke claim recovery, lease kept while rendering, nice 11, start-up probe cpu wait, lost log ..
- [project-2026-12-06-handover-interop-stall-resident-powershell](project-2026-12-06-handover-interop-stall-resident-powershell.md) — 2026-12-06 : windows interop stall tolerance [ gpu power result timeout, powershell vsock ], resident powershell.exe for mem-used ; live passed under ..
- [project-cold-queue-model-testing-ik-llama-rebuild-2026-07-22](project-cold-queue-model-testing-ik-llama-rebuild-2026-07-22.md) — session landing cold-queue GPU-trigger feature, three coding-zenka task-lifecycle bugs, an ik_llama.cpp rebuild fixing Gemma4 architecture crashes ..
- [session-55](session-55.md) — Session 55 — index search fixes, em-dash removal, feed-dir default rebalance, index.cmd.search exact-match, trailing newline fix, corpus versioning ..
- [session-56](session-56.md) — Session 56 — index terminal, schema v3 cube storage, chunked persist, v7 restart fix, FastText/pluggable model design
- [session-57](session-57.md) — schema v4 cube persist complete, idle watcher + ondemand timeout fixes, prev_chk packing perf, graphical storage design
- [session-58](session-58.md) — 2026-05-28 — inference server crash fixes, llama-server rebuild (CUDA 12.9 / v4547), dist-upgrade, repo root cleanup, coding prompt context fix
- [session-60](session-60.md) — Session 60 — jobsite assessment pipeline fixed end-to-end; YAML parsing, newline transport, control chars, model config
- [session-61](session-61.md) — Session 61 — jobsite pipeline follow-up: umlaut double-encoding fix, model_output buffer gap for no_tools tasks
- [session-62](session-62.md) — httpd web-relay STRM refactor: SIZE→STRM, bytes::length fix, strm_open bugs FIXED (session 63)
- [session-63](session-63.md) — STRM had_local_consumer fix, review tab stage sync bug, web cache %data key fix, encoding investigation
- [session-64](session-64.md) — web cache Mojibake root cause found + fixed; %data key fix + stage sync fix; pending commit
- [session-65](session-65.md) — jobsite data recovery: Mojibake commits, 312 garbage files deleted, backup restore, permission fix, 294 repair_failed jobs reset, scan started
- [session-66](session-66.md) — delta sync /jobs.json, browser UI polish, sort NaN fix, double-plugin-load fix, inline sub extraction
- [session-67](session-67.md) — jobsite dedup false positive fix, status-dir layout, checksum store rewrite, job.read utf8 fix
- [session-68](session-68.md) — MCP dispatch tooling debugging session — auto_summarize root cause found and fixed; new task files; session_catchup tested
- [session-69](session-69.md) — session-69: :twin: zero-downtime restart — full implementation for web, httpd, coding zenki
- [topic-async-tool-loop-debug](topic-async-tool-loop-debug.md) — async tool execution loop debugging history and final fixes — XML tool calls, reasoning_content, loop detection
- [topic-coding-zenka-session10](topic-coding-zenka-session10.md) — May 3 2026 session — inference-backed compaction implemented + verified, :model: keyword, extract-inline-subs work, model hallucination patterns
- [topic-coding-zenka-session7](topic-coding-zenka-session7.md) — Spawning guard, drain pipe lifecycle, context floor semantics, task-append, loop detection
- [topic-coding-zenka-session8](topic-coding-zenka-session8.md) — May 1 session: llama-server rebuild, model comparison, tool JSON repair, nshell fixes, kimi regression cleanup
- [topic-coding-zenka-wedged-backend-queue-gridlock-2026-08-05](topic-coding-zenka-wedged-backend-queue-gridlock-2026-08-05.md) — coding zenka's task queue gridlocked behind one stuck head-of-line task after verify_inference_startup's 120s fail-open ceiling; root cause traced ..
- [topic-zoom-jump-debug-instrumentation](topic-zoom-jump-debug-instrumentation.md) — RESOLVED — zoom-momentum-reversal bug in space.v7.ax visualization.html was a stray click misfiring the empty-space zoom reset; fixed via ..
- [zulum-decoder-wiring-state](zulum-decoder-wiring-state.md) — wiring the zulum entropy generator to the decoder, state and issues

#,,,.,,..,,,,,.,.,.,.,,,,,,,.,...,.,,,...,.,.,..,,...,...,,,,,,.,,,,.,.,.,,.,,
#IUD4OIFWRRYIXT77MVTLRZWITO7N5K3DZHIU7WRARVBYXB4U6KCHVYMTXIIFUF7V4KGB6D5NUIHNU
#\\\|GNLWSXEZNWQOLJAUOE5PE4G4XDOBCMYQOOJMJDOG6RWPTOZIKJ6 \ / AMOS7 \ YOURUM ::
#\[7]R3OHBTIKYJ5YJU2C3HRCWPYX5ZETLRO6RVSIWXO73NFDNZDC2ICI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
