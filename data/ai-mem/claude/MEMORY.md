# MEMORY — top-level index

auto-loaded every session, only up to about 200 lines \ 24 KB : short lines, new entries go to the top
of their section, never below the signature. handovers and finished work belong in the category files.

## RULES
- [throttle-bulk-transfers-from-wsl](feedback-throttle-bulk-transfers-from-wsl.md) — WSL usb wlan : every bulk transfer with --bwlimit=4M or over a cable, else windows crashes
- [critical-patterns](critical-patterns.md) — READ FIRST when writing module code : route-send, timers, invocation, TRUE = 5, file.slurp, config paths
- [remote-root-ssh-restart-authorized](feedback-remote-root-ssh-restart-authorized.md) — NEVER ASK : deploy our updates to all servers, restart + teardown included
- [refusal-is-no-rule](feedback-refusal-is-no-rule.md) — MEMORY.md is signed + committed with its notes ; a refused step is fixed, never made a rule
- [speech-announcement-order](feedback-speech-announcement-order.md) — spoken phrases : detail first, the outcome word last [ "22 files committed" ]
- [wslg-silence-sleeps-audio](feedback-wslg-silence-sleeps-audio.md) — wslg sleeps on faint noise [ clipped starts ] : 13 Hz keepalive tone, bounded 400 ms ..
- [no-owner-term](feedback-no-owner-term.md) — the user is Taeki in project \ network context, never "owner" : owners = all users, public domain ; code ..
- [ready-task-stack-for-early-resets](feedback-ready-task-stack-for-early-resets.md) — keep ready-tasks/ stocked, dispatch at once on an early-reset notice
- [sign-batch-file-isolation](feedback-sign-batch-file-isolation.md) — never hand a run files that wait in a signed, uncommitted batch
- [cli-usage-flag-options](feedback-cli-usage-flag-options.md) — cli usage under -options, -h \ -help silent aliases only
- [public-profiles-private-deployments](feedback-public-profiles-private-deployments.md) — public = reusable profiles \ templates with placeholders : real ..
- [deploy-hosts-via-p7c](feedback-deploy-hosts-via-p7c.md) — laptops deploy without root : p7c start_once :wait-down: pull-git, then reload only running ..
- [park-unsigned-work-in-branches](feedback-park-unsigned-work-in-branches.md) — unsigned work waiting for batch signing : park as is on a hub branch as ..
- [flood-widen-not-throttle](feedback-flood-handling-widen-not-throttle.md) — floods : widen + loud warn ; any slowdown async, adaptive, per zenka name only
- [failing-zenka-fault-in-shared-layer](feedback-failing-zenka-fault-in-shared-layer.md) — unexplained zenka failure : check shared io \ event layers ..
- [kimi-tests-miss-zenka-runtime](feedback-kimi-tests-miss-zenka-runtime.md) — kimi stub tests pass, running zenka fails [ CORE::stat, gtk in parent, size ..
- [long-zenka-commands-batch-and-save-first](feedback-long-zenka-commands-batch-and-save-first.md) — a long file pass blocks the loop, liveness restarts ..
- [devmod-safe-vs-unsafe-no-enable-loop](feedback-devmod-safe-vs-unsafe-no-enable-loop.md) — devmod-enable = safe [ dump, no eval-code ] and reloads ..
- [public-repo-generic-network-wording](feedback-public-repo-generic-network-wording.md) — public repo : network services described generically ..
- [names-pass-is-true-harmony](feedback-names-pass-is-true-harmony.md) — new names [ hosts, vgs ] pass bin/is-true + bin/harmony [ rc 0 ] : check ..
- [fix-small-bugs-freely-ntime-internal](feedback-fix-small-bugs-freely-ntime-internal.md) — fix small bugs met on the way, name them ; internal time = ..
- [notify-online-before-asking](feedback-notify-online-before-asking-a-zenka.md) — a question to an on-demand zenka starts it : at a zenka's own start use ..
- [test-a-login-in-a-throwaway-vm](feedback-test-a-login-in-a-throwaway-vm.md) — real login tests without Taeki's password : qemu -snapshot + a test user ..
- [slow-answer-is-not-absence](feedback-slow-answer-is-not-absence.md) — a timeout declares a peer absent only after a long silence, never on one slow ..
- [kimi-effort-and-stale-task-briefs](feedback-kimi-effort-and-stale-task-briefs.md) — k3.1 high beat k3 on design ; check a brief is not already built ..
- [fork-after-threads-atexit-hang](feedback-fork-after-threads-atexit-hang.md) — forked child after onnxruntime \ cv2 threads hangs in exit ..
- [busy-zenka-gdb-curcop-and-event-faults](feedback-busy-zenka-gdb-curcop-and-event-faults.md) — 2026-11-26 : busy silent zenka = gdb PL_curcop samples ..
- [dispatch-sign-session-lessons](feedback-2026-11-25-dispatch-sign-session-lessons.md) — dispatched runs never register as live sessions, never guess a ..
- [core-builtins-forked-children-https](feedback-core-builtins-forked-children-https.md) — CORE:: for list-form builtins ; forked children recompile stubs ..
- [text-separators-no-semicolon](feedback-text-separators-no-semicolon.md) — log \ reply text : no ' ; ' separators, use ':' '-' or ': x :. a .:. b .:' ..
- [status-lines-fast-reading](feedback-status-lines-fast-reading.md) — shared reply \ status lines keep a fixed shape : detail only when it carries signal ..
- memory entries : `p7c memory.write 'kind=.. agent=claude <title>'` + body stores and routes public \ private by itself, `memory.move \ close \ prio` ..
- private notes : ~/.n/private-notes/ -- Taeki-private context lives there, outside the repo ; check it before asking
- [unanchored-cli-flag-backgrounds-commands](feedback-unanchored-cli-flag-backgrounds-commands.md) — silent sign abort, empty report = a console command ..
- [timer-intervals-non-linear](feedback-timer-intervals-non-linear.md) — new timers : no round \ linear intervals ; start short, x1.2, jittered cap, 13\15 ..
- [p7-namespace-subs-not-in-src](feedback-p7-namespace-subs-not-in-src.md) — a base.x.y with no src file may be bin/Protocol-7 sub p7_x__y : grep that ..
- [no-sha-no-json-internal](feedback-no-sha-no-json-internal.md) — internal code : BMW \ AMOS checksums, no sha, no json ; sha only for external formats ..
- [kimi-restores-files-it-did-not-touch](feedback-kimi-restores-files-it-did-not-touch.md) — kimi git-restored my notes twice + deleted a memory file ..
- [never-overwrite-other-users-files](feedback-never-overwrite-other-users-files.md) — set-up scripts for protocol-7 \ other users : append + check, never ..
- [p7-config-style-not-json](feedback-p7-config-style-not-json.md) — NATIVE IS THE HUB : formats, ids, ntime native ; extend native, never a classic format ..
- [54m-timer-during-long-kimi-runs](feedback-54m-timer-during-long-kimi-runs.md) — long waits : 54 minute background timer keeps the one hour cache alive
- [kimi-wrapper-exit-not-done](feedback-kimi-wrapper-exit-not-done.md) — kimi_dispatch wrapper exit is NOT completion : wait for pgrep -x kimi-code too ..
- [new-task-command-three-lists](feedback-new-task-command-three-lists.md) — a new zenka command needs its own zenka.v7 list + gen-sub-whitelist, worker ..
- [sync-helpers-need-blocking-cube-socket](feedback-sync-helpers-need-blocking-cube-socket.md) — never flip a shared socket's mode : sync helpers read it ..
- [ondemand-helper-recursion-in-deps-register](feedback-ondemand-helper-recursion-in-deps-register.md) — a new sub on the compile path recurses via ..
- [zenka-open-default-utf8-layer](feedback-zenka-open-default-utf8-layer.md) — every plain open() in src/* carries :encoding(UTF-8) [ bin/Protocol-7 `use ..
- [changed-established-behavior-silently](feedback-changed-established-behavior-silently.md) — 2026-10-11 : switched the unit to Restart=on-failure as a ..
- [security-fix-verify-both-code-paths-not-just-symptom](feedback-security-fix-verify-both-code-paths-not-just-symptom.md) — before widening a shared ..
- [request-signed-version-before-each-batch-commit](feedback-request-signed-version-before-each-batch-commit.md) — each commit gets its own new version via ..
- [amend-env-and-unsigned-files-staging](feedback-amend-env-and-unsigned-files-staging.md) — amend with `AMEND=1 git commit --amend` [ hook wants a new ..
- [deps-markers-stay-unsigned](feedback-deps-markers-stay-unsigned.md) — deps marker files never go to p7_sign [ bump-only run : path ..
- [push-base-freely](feedback-push-base-freely.md) — push committed base work to the hub right away, never ask
- [remote-hosts-update-at-session-end](feedback-remote-hosts-update-at-session-end.md) — remote servers pull + restart at session end or when a feature is ..
- [mcp-sign-commit-workflow](reference-mcp-sign-commit-workflow.md) — 2026-10-30 : sign via p7_sign [ -> p7-signing-agent ], commit via p7_commit_prepare ..
- [sign-amend-before-commit-drops-version](feedback-sign-amend-before-commit-drops-version.md) — p7_sign op amend before the commit exists rewinds the ..
- [warn-dont-restrict-user-choices](feedback-warn-dont-restrict-user-choices.md) — user-facing tools : support every reasonable usage form, WARN on weak ..
- [inline-code-security-graceful](feedback-inline-code-security-graceful.md) — RCM \ NCW : inline C stays user-workable, security layers graceful + always ..
- [token-budget-pacing-early-week](feedback-token-budget-pacing-early-week.md) — pace token use from the START of the 7-day window ; delegate low-risk ..
- [infrastructure-improvements-early](feedback-infrastructure-improvements-early.md) — Taeki 2026-11-23 : workflow \ substrate improvements [ async runs ..
- [init-code-runs-before-drop-privs](feedback-init-code-runs-before-drop-privs.md) — init_code runs BEFORE root.drop_privs : $ENV{HOME} \ getpwuid resolve ..
- [kimi-dispatch-model-verify-before-send](feedback-kimi-dispatch-model-verify-before-send.md) — kimi models : default K3.1 low [ ~1 %\7d per task ] ; k3 = ..
- [format-code-exit-zero-on-warnings](feedback-format-code-exit-zero-on-warnings.md) — format-code -c exits 0 on warnings : read the `::[` lines, never ..
- [use-format-code-not-perl-c](feedback-use-format-code-not-perl-c.md) — any src/* syntax check : bin/format-code -c, never plain perl -c [ loader imports ..
- [no-reload-of-stopped-ondemand-zenki](feedback-no-reload-of-stopped-ondemand-zenki.md) — a reload STARTS a stopped on-demand zenka : reload only running ..
- [base-log-format-auto-fixable](feedback-base-log-format-auto-fixable.md) — raw %s in a log = base.log given a format : base.logs, safe auto-fix for the ..
- [format-code-breaks-chained-p7-subscripts](feedback-format-code-breaks-chained-p7-subscripts.md) — the sign reformat breaks `<zenka.x>{a}{b} //= {}` into ..
- [reload-success-doesnt-guarantee-new-file-loaded](feedback-reload-success-doesnt-guarantee-new-file-loaded.md) — `reload source` excludes plugin.* by ..
- [sweep-src-with-remote-perl](feedback-sweep-src-with-remote-perl.md) — 2026-10-08: floor perl = bin/Protocol-7 `use v5.32.0` [ raised from 5.28 : code ..
- [route-send-buffers-timer-gets-event](feedback-route-send-buffers-timer-gets-event.md) — route-send only buffers until the loop runs [ reply handler + ..
- [search-existing-paths-and-history-first](feedback-search-existing-paths-and-history-first.md) — before building a feature, ncode-search every existing ..
- [deleted-manually-tuned-captures-without-confirming](feedback-deleted-manually-tuned-captures-without-confirming.md) — 2026-08-28 : deleted 117 ..
- [registered-is-not-present-check-files](feedback-registered-is-not-present-check-files.md) — 2026-11-29 : deleted 45 invoke models on a NAME match to ..
- [remote-chain-needs-set-e](feedback-remote-chain-needs-set-e.md) — deploy a host with `:: v7-zenki.start_once :wait-down: pull-git && <restart>` ..
- [never-feed-command-substitution-into-destructive-cmds](feedback-never-feed-command-substitution-into-destructive-cmds.md) — never feed a $( ) result ..
- [tool-probe-empty-args-destructive-default](feedback-tool-probe-empty-args-destructive-default.md) — a destructive default on missing input is the tool's ..
- [fix-immediately-reduces-cognitive-load](feedback-fix-immediately-reduces-cognitive-load.md) — user's stated *why* for always taking the ..
- new html \ ui work is dark by default, no bright full-screen surfaces
- [console-highlight-confined](feedback-console-highlight-confined.md) — console colours : background on the element only, plain spaces around it, one look ..
- [psychedelic-visuals-anti-entropic-desired](feedback-psychedelic-visuals-anti-entropic-desired.md) — psychedelic \ vortex \ fast-cycling visuals ..
- [no-personal-data-in-repo-tree](feedback-no-personal-data-in-repo-tree.md) — never hardcode emails/PII, or real hostnames/IPs of live deployments, into ..
- [never-invent-attribution-headers](feedback-never-invent-attribution-headers.md) — never write copyright \ license \ author \ email headers : a session ..
- [memory-write-path](feedback-edit-memory-via-ai-mem-path.md) — always Read/Edit/Write memory via data/ai-mem/claude/<file>, never the ..
- [settings-json-repair-mode-does-not-persist](feedback-settings-json-repair-mode-does-not-persist.md) — broken .claude/settings.local.json (e.g. trailing ..
- [web-browser ephemeral storage](feedback-web-browser-ephemeral-storage.md) — WebKit ephemeral=1: storage wiped every restart
- [WSLg deiconify limitation](feedback-wslg-deiconify-limitation.md) — Weston/WSLg blocks deiconify at compositor level
- [gtk-wsl-window-positioning](topic-gtk-wsl-window-positioning.md) / [weston-move-unreliable](feedback-weston-move-unreliable-use-compositor-grab.md) — ..
- [editing-p7-owned-data-files-reowns-them](feedback-editing-p7-owned-data-files-reowns-them.md) — hand-editing a protocol-7-owned data file (e.g. a ..
- [rename-scope-policy](feedback-rename-scope-policy.md) — never cite scope/blast-radius as a reason to hesitate on a rename; judge renames on improvement ..
- [terms-upgrade-freely](feedback-terms-upgrade-freely.md) — design \ visualization terms : switch to a more accurate one at once, terms shape later design
- [no-smart-contract-term](feedback-no-smart-contract-term.md) — keep "smart contracts" out of docs : plain technical descriptions until a better generic ..
- [ui-colour-family](feedback-ui-colour-family.md) — terminal \ view colours : blue to violet family, no cyan, no signal yellow, no orange ; values + why
- [no-dull-grey-in-fields](feedback-no-dull-grey-in-fields.md) — visual fields never use dull grey : it sums to white noise and shortens visible reach ..
- [hour-of-day-hedging-not-genuine](feedback-hour-of-day-hedging-not-genuine.md) — citing "the hour"/lateness as a reason to suggest stopping is a ..
- [git-color-forced-verification-pitfall](feedback-git-color-forced-verification-pitfall.md) — this shell's git output is color-forced even when piped ..
- [git-restore-worktree-needs-source-head](feedback-git-restore-worktree-needs-source-head.md) — `git restore --worktree` without --source restores from ..
- [zenka-paths-via-check-zenka-paths](feedback-zenka-paths-via-check-zenka-paths.md) — zenka data \ etc dirs : base.path-set-up.check-zenka-paths in ..
- [imported-names-shared-across-modules](feedback-imported-names-shared-across-modules.md) — one perl package for all modules, the last import wins ..
- [never-sign-lua-or-foreign-syntax-files](feedback-never-sign-lua-or-foreign-syntax-files.md) — p7_sign appends a # block : lua \ js \ c \ xml break [ mpv ..
- [wsl-reload-running-zenka-for-fix](feedback-wsl-reload-running-zenka-for-fix.md) — reload a running WSL zenka for a committed fix without asking ..
- [xvfb-explicit-display-number](feedback-xvfb-explicit-display-number.md) — never Xvfb without an explicit checked number : -displayfd took :0, unlinked ..
- [restart-idle-zenki-freely](feedback-restart-idle-zenki-freely.md) — restart idle zenki without asking [ busy \ live ones still ask ]
- [spectrum-style-extracted](reference-spectrum-style-extracted.md) — blacklight page style already in spectrum.css + spectrum skin : reuse for dashboards
- [fix-the-sender-not-the-gate](feedback-fix-the-sender-not-the-gate.md) — a zenka woken against intent : fix the blind sender [ notify_online ..
- [combined-console-stdout](reference-combined-console-stdout.md) — all zenki console output in /dev/shm/.7/STDOUT/<cube-id> : first stop when a new zenka ..
- [replies-are-protocol](feedback-replies-are-protocol.md) — decorations are information when readers know them [ colours = log level ] : never an ..
- [durable-scratch-in-data-scratchpad](feedback-durable-scratch-in-data-scratchpad.md) — /tmp scratchpad dies on reboot : rules block = ..
- [mcp-restart-kills-dispatched-runs](feedback-mcp-restart-kills-dispatched-runs.md) — a /mcp reconnect ends claude_dispatch runs silently : check open ..
- [use-window-tokens-before-reset](feedback-use-window-tokens-before-reset.md) — near the weekly reset unused 5h capacity is lost : fill the current window ..

## IN PROGRESS
- [kittens-and-dragons](project-2027-01-01-kittens-and-dragons.md) — ZENKI ON A TRAKYU 122420707 and the dragon as a kitten's shadow
- [prepared-messages](project-2027-01-01-prepared-messages.md) — idea : one tap sends an intention with live data, own sentences as templates, mixed language input
- [presence-modes-storage](project-2027-01-01-presence-modes-storage.md) — ideas : latency layers, holder rhythm, hot route segments, presence modes for n7fs
- [contribution-value-ideas](project-2027-01-01-contribution-value-ideas.md) — ideas : loves_it tree, need, alternates, contextual NRD ; input for the resource accounting design
- [session-seed-chain](project-2026-12-31-session-seed-chain.md) — design : each encrypted session derives the next seed from its own history ; exact division by 13
- [situation-handshake](project-2026-12-31-situation-handshake.md) — idea : coordinate by see \ plan \ options on a shared grid, situation as authorization
- [render-origin-record](project-2026-12-31-render-origin-record.md) — design : renders reference their originals with roles, refresh by the same \ similar angles of one sweetie
- [garden-birds-moments](project-2026-12-31-garden-birds-moments.md) — idea : the kitten moment chain for garden birds -> picture frame ; surviving test video
- [data-order-redundancy-first](project-2026-12-30-data-order-redundancy-first.md) — Taeki : redundancy first, then index + categories, then contextual n7fs trees
- [oracle-pattern-engine](project-2026-12-30-oracle-pattern-engine.md) — idea : pattern engine + model as intuition [ context = magnet ] + harmonic visualizer
- [workbench-zenka](project-2026-12-30-workbench-zenka.md) — decided : workbench zenka manages the scratchpad [ lifecycle, ownership, backup + sync ], later desktop sessions
- [config-ownership-epoch-reinstall](project-2026-12-30-config-ownership-epoch-reinstall.md) — design : key ownership, profiles, time as validator, epoch reinstall + overlay, local change comments
- [handover-2026-12-30-night](project-2026-12-30-handover-night.md) — NEWEST : kimi 129 to review, grab 33r4poxalwxiwnq, open list + console notes
- [priority-generic-reproducible](project-2026-12-22-priority-generic-reproducible.md) — Taeki order 2026-12-22 : cred-mesh, proxy, remote desktop, redundancy groups, raspberry pi always-on host ..
- [atom-retirement-plan](project-2026-12-11-atom-retirement-plan.md) — atom lowram "critical" is normal ; retiring it : vhosts to zulum \ yourum, postfix -> SMTPD zenka on several hosts, ..
- [n7fs-host-migration-goal](project-2026-11-08-n7fs-host-migration-goal.md) — NEXT WORK : N7FS sync + blind remote replicas for the native linux move ; decisions, see design ..
- [main-standby-disk-alternation](project-2026-12-19-main-standby-disk-alternation.md) — two complete disks per laptop, standby upgraded in the background, roles alternate, never upgrade the ..
- [kitten-auto-grab-pipeline](project-2026-12-25-kitten-auto-grab-pipeline.md) — activity aware stream grabs -> cat crops -> vision prefilter -> style transfer -> auto best-of before human review
- [usage-bonus-until-jan-3](project-2026-12-29-usage-bonus-until-jan-3.md) — 2x usage bonus until 2027-01-03 : shown 7d percent left is worth more, pace with the larger budget
- [dev-environment-for-models](project-2026-12-29-dev-environment-for-models.md) — direction : tools that remove repeated manual steps, generic + p7c-reachable for every model

## Category files — open the one that matches the topic in play

- **[MEMORY-active.md](MEMORY-active.md)** (72 pointers) — in-flight / recently-landed work.
  open for: x11 (hardening, resolution-profiles, multi-server, bare-name routing), window placement,
  mpv startup/persistence, ascii-frame & ascii-desktop-domains UI, coding & kimi zenka state machines,
  jobsite ui/assessment, streaming transport & reply modes, web-browser capture/replay/waypoints,
  reasoning namespace, orbital/STRM push, credential-fabric transport, ondemand watchdog, p7-log utf8.

- **[MEMORY-reference.md](MEMORY-reference.md)** (65 pointers) — durable how-to + settled rules.
  open for: how a convention works or the "right way" to do something — cube auth. prefix, .cmd. reply
  contract (mode/data STRING), send.local vs base., timer undef-interval, config-reload clobber,
  file-io API, deferred-init callbacks, C25519 config paths, ntime; zenka catalog (site-yaml, git-watch,
  fetch-files/huggingface, usb-backup, invoke-model-manager), tool-SHM architecture, tls-acme,
  unicode-encoding repair, core patterns/templates, nshell SS3-arrow/DECCKM terminal gotcha + live
  debug-status/char-add session probing.

- **[MEMORY-feedback.md](MEMORY-feedback.md)** (72 pointers) — gotchas & failure modes.
  open for: kimi/claude dispatch strategy & infra hardening, dispatch-summarize hang, tasks-completed
  scan distrust, no-sudo on p7-owned files, perl and/or precedence, p7 route-send wire protocol,
  coding-zenka reasoning/edits/inject pitfalls, ncode tooling & access-gap, perltidy self-heal,
  arg calling convention, memory-management/sync timing, git-log false-duplication, webkit-vs-firefox css,
  undef-sub scanner verification (guards/eval-wrapping/dynamic-sprintf-dispatch before renaming),
  swap_subs nested-lifecycle-hook gate (base32/chk-sum.bmw crash-instead-of-defer, e90dd04ae),
  sourcecode corpus-membership/`:inlist:` scoping convention, bin/Protocol-7 CLI argv gotchas
  (-vq positioning, space-joined/re-split file args).

- **[MEMORY-vision.md](MEMORY-vision.md)** (71 pointers) — long-horizon architecture, mostly design-only.
  open for: perspective/navigation geometry, C25519 trust identity & source-spoofing, namespace/routing
  algebra, checksum-addressing trinity, harmonic-mathematics / mod-13 vs Rodin, reference-bubble,
  network-as-computer, dedup-tree unification, coding-as-artform / style-philosophy, write-access security.

- **[MEMORY-completed.md](MEMORY-completed.md)** (26 pointers) — session archive & live status.
  open for: past session summaries (topic-completed), next-steps queue/roadmap, resolved bugs,
  system live-status (letsencr, reasoning.branch.*, coding zenka).

#,,,.,,.,,..,,,,.,.,.,,,.,,,,,,.,,..,,.,.,,..,..,,...,..,,...,,..,,,,,.,.,,.,,
#AOYIVFWWPG5NS5KX3GOA4HI6H2NFJBQ5HFNNC3MUZCUUXHWRL52SUIN5JTNXD5WWG652MUROSE7SI
#\\\|YYRRXTN3A7PV334WWCSA6ME6K3ZP5OVNNMNQYNXM7DIUSEC2EKO \ / AMOS7 \ YOURUM ::
#\[7]4Y64RWGRSS6XBAEDXKGJCVHEGHZVPSQT76KNGRUKMNOBNSU726BI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
