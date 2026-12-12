# MEMORY — top-level index

this file is auto-loaded every session. it keeps only the CRITICAL items inline; everything else
lives in the category files below. when a topic surfaces in conversation that matches a category
summary, OPEN that file — it is not auto-loaded, so it is only consulted when you go read it.

## CRITICAL
- [session-handover-idle-lease-ticker](project-2026-12-13-handover-idle-lease-ticker.md) — NEWEST 2026-12-13 : idle gpu lease backfill, live release between segments, native media ids, roll-up merge, format variants plan
- [long-zenka-commands-batch-and-save-first](feedback-long-zenka-commands-batch-and-save-first.md) — a long file pass blocks the loop, liveness restarts unsaved : save state first, 8 files per call
- [devmod-safe-vs-unsafe-no-enable-loop](feedback-devmod-safe-vs-unsafe-no-enable-loop.md) — devmod-enable = safe [ dump, no eval-code ] and reloads : never loop it
- [session-handover-backfill-deps](project-2026-12-12-handover-backfill-deps.md) — 2026-12-12 late : transcript backfill 6b-1 live, deps cleanup ; next 6b-1b idle gpu lease, 6b-1c rumble paging
- [session-handover-transcripts-protocol-registration](project-2026-12-12-handover-transcripts-protocol-registration.md) — 2026-12-12 : whisper pipeline live, banner + id HMLZS6A + v7.13.1, cookie export, venv, zenka-register
- [session-handover-elements-cursor-indexcube](project-2026-12-11-handover-elements-cursor-indexcube.md) — 2026-12-11 : grid elements, profiles \ phases, webgl cursor hue channels, backward history, indexcube live, next candidates
- [session-handover-rain-routes-beach](project-2026-12-10-handover-rain-routes-beach.md) — 2026-12-10 late : webgl page grid-v17 [ routes, dial, ship flight, lanes, skeleton routes ], design note SPACE-FLIGHT-AND-LAYERED-SCENES, depth lesson, next candidates
- [session-handover-litter-field-color-seed](project-2026-12-08-handover-litter-field-color-seed.md) — 2026-12-08 : design night [ color seed 153846, frame repair, 5 + 2 litter ], open work list
- [public-repo-generic-network-wording](feedback-public-repo-generic-network-wording.md) — public repo : network services described generically, functional, as examples ; routing \ relay \ port specifics only in private notes
- [atom-retirement-plan](project-2026-12-11-atom-retirement-plan.md) — atom lowram "critical" is normal ; retiring it : vhosts to zulum \ yourum, postfix -> SMTPD zenka on several hosts, backup, terminate, two delta-size hosts
- [fix-small-bugs-freely-ntime-internal](feedback-fix-small-bugs-freely-ntime-internal.md) — fix small bugs met on the way, name them ; internal time = ntime, never mixed with unix time
- [slow-answer-is-not-absence](feedback-slow-answer-is-not-absence.md) — a timeout declares a peer absent only after a long silence, never on one slow answer [ resumed a paused queue ]
- [wan-video-frame-selection-design](project-2026-12-02-wan-video-frame-selection-design.md) — design idea : wan clips as directed variations, per-frame assertion, exact frame pick ; inhabited data space [ sub-cubes as places for zenki \ fay, dreamline intensity, 4 parallel modules ]
- [kimi-effort-and-stale-task-briefs](feedback-kimi-effort-and-stale-task-briefs.md) — k3.1 high beat k3 on design ; check a brief is not already built before dispatch [ config reader rewrite reverted ]
- [fork-after-threads-atexit-hang](feedback-fork-after-threads-atexit-hang.md) — forked child after onnxruntime \ cv2 threads hangs in exit : <system.exit.skip_atexit> + report_child_pid, kill -KILL orphans [ 684939f85b ]
- [busy-zenka-gdb-curcop-and-event-faults](feedback-busy-zenka-gdb-curcop-and-event-faults.md) — 2026-11-26 : busy silent zenka = gdb PL_curcop samples ; SEGV Event loop fixed fbd58a42de ; silent re-ask loop in models claims f89cde7816 ; claim rework open
- [dispatch-sign-session-lessons](feedback-2026-11-25-dispatch-sign-session-lessons.md) — dispatched runs never register as live sessions, never guess a session target ; AMOS modules join the sign ; /tmp tmpfs : TMPDIR elsewhere
- [core-builtins-forked-children-https](feedback-core-builtins-forked-children-https.md) — CORE:: for list-form builtins ; forked children recompile stubs [ fix modules.load + whitelist ] ; test https through httpsd
- [text-separators-no-semicolon](feedback-text-separators-no-semicolon.md) — log \ reply text : no ' ; ' separators, use ':' '-' or ': x :. a .:. b .:' framing ; informational reports one line
- [status-lines-fast-reading](feedback-status-lines-fast-reading.md) — shared reply \ status lines keep a fixed shape : detail only when it carries signal [ reload counts only on new \ error ], ask before changing one
- private notes : ~/.n/private-notes/ -- owner-private context lives there, outside the repo ; check it before asking
- [unanchored-cli-flag-backgrounds-commands](feedback-unanchored-cli-flag-backgrounds-commands.md) — silent sign abort, empty report = a console command backgrounded itself [ -B inside a file name, fixed ade49a75f ] ; run with -v after the zenka name
- [timer-intervals-non-linear](feedback-timer-intervals-non-linear.md) — new timers : no round \ linear intervals ; start short, x1.2, jittered cap, 13\15 min not 10, blink near golden ratio [ WEQ ]
- [p7-namespace-subs-not-in-src](feedback-p7-namespace-subs-not-in-src.md) — a base.x.y with no src file may be bin/Protocol-7 sub p7_x__y : grep that before calling it missing [ base.assert.harmony ]
- [no-sha-no-json-internal](feedback-no-sha-no-json-internal.md) — internal code : BMW \ AMOS checksums, no sha, no json ; sha only for external formats ; say it in every kimi prompt [ plan data/tasks/sha-to-amos-checksum-transition.md ]
- [n7fs-go-live-and-terminal-follow-ups](project-2026-11-14-n7fs-go-live-and-terminal-follow-ups.md) — NEWEST : go-live DONE 2026-11-15, 4 holders full scrub, 4 copies ; pipelined holder sessions ; never edit the live n7fs tree [ broke it twice ]
- [kimi-restores-files-it-did-not-touch](feedback-kimi-restores-files-it-did-not-touch.md) — kimi git-restored my notes twice + deleted a memory file : prompts forbid touching files it did not change ; commit notes first
- [never-overwrite-other-users-files](feedback-never-overwrite-other-users-files.md) — set-up scripts for protocol-7 \ other users : append + check, never tee \ > into ~/.ssh \ ~/.n -- 2026-11-26 replaced known_hosts, the zulum link went down
- [p7-config-style-not-json](feedback-p7-config-style-not-json.md) — NATIVE IS THE HUB : formats, ids, ntime native ; extend native, never a classic format inside ; json \ yaml \ xml .. = converters at the edges [ owner 2026-11-25 ]
- [54m-timer-during-long-kimi-runs](feedback-54m-timer-during-long-kimi-runs.md) — long waits : 54 minute background timer keeps the one hour cache alive
- [n7fs-host-migration-goal](project-2026-11-08-n7fs-host-migration-goal.md) — NEXT WORK : N7FS sync + blind remote replicas for the native linux move ; decisions, see design N7FS-SEALED-REPLICAS.md
- [kimi-wrapper-exit-not-done](feedback-kimi-wrapper-exit-not-done.md) — kimi_dispatch wrapper exit is NOT completion : wait for pgrep -x kimi-code too, never sign while it runs
- [new-task-command-three-lists](feedback-new-task-command-three-lists.md) — a new zenka command needs its own zenka.v7 list + gen-sub-whitelist, worker commands also the host overlay grant ; verify with `<zenka>.commands` and the far cube log
- [sync-helpers-need-blocking-cube-socket](feedback-sync-helpers-need-blocking-cube-socket.md) — never flip a shared socket's mode : sync helpers read it ; per-call MSG_DONTWAIT instead
- [ondemand-helper-recursion-in-deps-register](feedback-ondemand-helper-recursion-in-deps-register.md) — a new sub on the compile path recurses via register_*_deps : inline it
- [zenka-open-default-utf8-layer](feedback-zenka-open-default-utf8-layer.md) — every plain open() in src/* carries :encoding(UTF-8) [ bin/Protocol-7 `use open`, deliberate ] : files holding OCTETS [ encode_json, bodies, binary ] need '>:raw' \ '<:raw' on write AND read -- 2026-10-24 site-yaml outbox double-encoded 58 jobs [ d69eb4900 ] ; check bytes on disk, a layered round trip hides it
- [changed-established-behavior-silently](feedback-changed-established-behavior-silently.md) — 2026-10-11 : switched the unit to Restart=on-failure as a side effect and called it intended ; teardown = restart was the user's habit. never change restart \ start \ default semantics silently -- name old vs new, ask, add new behavior as opt-in [ :no-restart: ]
- [unix-auth-identity-bypass-fixed](project-2026-09-20-unix-auth-identity-bypass-fixed.md) — FIXED 2026-09-20 [ 421f60f54 ] : unix-socket auth now checks the claimed identity against the kernel peer user ; reload plugins, not reload source
- [prng-seeded-without-os-entropy](project-2026-10-06-prng-seeded-without-os-entropy.md) — CLOSED 2026-10-07 : base.prng seeded from OS entropy [ base.prng.entropy_pool ], .base keys regenerated
- [auth-keypair-replayable](project-2026-10-06-auth-keypair-replayable.md) — FIXED 2026-10-06 [ ecaa9b1ac ] : auth wire v2, nonce, labelled sigs, link transcript, server proof, client pin ; LIVE PASSED 2026-10-07
- [host-root-never-created](project-2026-10-06-host-root-never-created-root-held-keys.md) — host-root keys in user-keys\root\ [ root 0700 ], host-root signs cube S, pins = its fingerprint ; LIVE PASSED 2026-10-07 ; a new namespace needs every zenka modules.load
- [link-upgrade-nonce-reuse-fixed](project-2026-10-05-link-upgrade-nonce-reuse-fixed.md) — FIXED 2026-10-05 : link-upgrade ChaCha20-Poly1305 key + nonce reuse across directions ; now a direction word from link_role, fail-closed without it
- [security-fix-verify-both-code-paths-not-just-symptom](feedback-security-fix-verify-both-code-paths-not-just-symptom.md) — before widening a shared gating check, list ALL its callers and what each relies on it for -- 2026-09-17 a fix would have let a spoofed pid through
- [request-signed-version-before-each-batch-commit](feedback-request-signed-version-before-each-batch-commit.md) — for batch/multiple commits in a session, explicitly request a fresh signed version number from the user before EACH commit, not just once — stated 2026-09-17, don't chain commits on one earlier sign-off.
- [amend-env-and-unsigned-files-staging](feedback-amend-env-and-unsigned-files-staging.md) — amend with `AMEND=1 git commit --amend` [ hook wants a new version otherwise ] ; stage unsigned files [ bin/c_src/*.c ] myself before the sign run, it only stages signed ones ; BUT it stages EVERY modified signed file [ incl. an agent's half-done edits -- unstage unreviewed ] and reformats via format-code -r -- re-check the STAGED content [ perl -c \ run ] right before committing
- [deps-markers-stay-unsigned](feedback-deps-markers-stay-unsigned.md) — deps marker files never go to p7_sign [ bump-only run : path cfg/protocol-7.src-ver ] ; push remote is hub, not origin
- [push-base-freely](feedback-push-base-freely.md) — push committed base work to the hub right away, never ask
- [mcp-sign-commit-workflow](reference-mcp-sign-commit-workflow.md) — 2026-10-30 : sign via p7_sign [ -> p7-signing-agent ], commit via p7_commit_prepare \ p7_commit [ + _status tools ] -- not the old manual path
- [sign-amend-before-commit-drops-version](feedback-sign-amend-before-commit-drops-version.md) — p7_sign op amend before the commit exists rewinds the version, hook refuses : use op new + version true until committed
- [warn-dont-restrict-user-choices](feedback-warn-dont-restrict-user-choices.md) — user-facing tools : support every reasonable usage form, WARN on weak choices, never refuse them [ restrictions get circumvented / block adoption ] ; special set-ups = wrappers. protocol verification stays fail-closed
- [inline-code-security-graceful](feedback-inline-code-security-graceful.md) — RCM \ NCW : inline C stays user-workable, security layers graceful + always functional, strict only for key holders
- [remote-root-ssh-restart-authorized](feedback-remote-root-ssh-restart-authorized.md) — 2026-10-21 : root@ ssh to the four servers [ srv-U F V A : Host aliases in ~/.ssh/config, label = amos-chksum -L1 <alias> ] any time ; remote zenka restarts \ reloads need no per-step ask [ still name them ; never print host.cfg whole ]
- [token-budget-pacing-early-week](feedback-token-budget-pacing-early-week.md) — pace token use from the START of the 7-day window ; delegate low-risk work, never leave a real defect half-fixed to save tokens [[feedback-fix-immediately-reduces-cognitive-load]]
- [infrastructure-improvements-early](feedback-infrastructure-improvements-early.md) — owner 2026-11-23 : workflow \ substrate improvements [ async runs, wake-ups, event paths ] pay off fast : start them early
- [init-code-runs-before-drop-privs](feedback-init-code-runs-before-drop-privs.md) — init_code runs BEFORE root.drop_privs : $ENV{HOME} \ getpwuid resolve as the launching user ; use a post-drop .v7 callback, re-arm only if $reinit [ a hard invariant ]
- [kimi-dispatch-model-verify-before-send](feedback-kimi-dispatch-model-verify-before-send.md) — kimi models : default K3.1 low [ ~1 %\7d per task ] ; k3 = 256k, k3-1m only for context > 256k ; switching tiers via kimi_continue is free
- [use-format-code-not-perl-c](feedback-use-format-code-not-perl-c.md) — any src/* syntax check : bin/format-code -c, never plain perl -c [ loader imports, floor perl, the 55 limit, .cmd. rules ]
- [no-reload-of-stopped-ondemand-zenki](feedback-no-reload-of-stopped-ondemand-zenki.md) — a reload STARTS a stopped on-demand zenka : reload only running ones [ 2026-11-30 forensics \ nessus \ openvas ]
- [base-log-format-auto-fixable](feedback-base-log-format-auto-fixable.md) — raw %s in a log = base.log given a format : base.logs, safe auto-fix for the self-repair loop
- [format-code-breaks-chained-p7-subscripts](feedback-format-code-breaks-chained-p7-subscripts.md) — the sign reformat breaks `<zenka.x>{a}{b} //= {}` into `// =` : take the hash first, then index it
- [reload-success-doesnt-guarantee-new-file-loaded](feedback-reload-success-doesnt-guarantee-new-file-loaded.md) — `reload source` excludes plugin.* by design : use `<zenka>.reload plugins` \ `reload all`, zenka-prefixed ; no full restart as default
- [sweep-src-with-remote-perl](feedback-sweep-src-with-remote-perl.md) — 2026-10-08: floor perl = bin/Protocol-7 `use v5.32.0` [ raised from 5.28 : code already needed 5.32 ] ; format-code -c \ ptd -c also compile with it [ ~/.local/perl-5.32.1 , tag `[ perl 5.32 ]` ]. a remote on 5.36 refused `{1,65535}` that 5.42 accepted. user likes chained comparisons -- use them
- [route-send-buffers-timer-gets-event](feedback-route-send-buffers-timer-gets-event.md) — route-send only buffers until the loop runs [ reply handler + deferred reply ] ; add_timer handlers get the EVENT ; reply payload via base.reply.mode_text
- [search-existing-paths-and-history-first](feedback-search-existing-paths-and-history-first.md) — before building a feature, ncode-search every existing caller of what it touches [ enrollment duplicated 3 request-certificate paths ] ; before naming a cause, check the file's own git history [ a stray line blamed on the sign tool predated the edit ]
- [deleted-manually-tuned-captures-without-confirming](feedback-deleted-manually-tuned-captures-without-confirming.md) — 2026-08-28 : deleted 117 hand-tuned files on a name pattern, unrecoverable -- never delete outside the scratchpad without asking, a name proves nothing
- [registered-is-not-present-check-files](feedback-registered-is-not-present-check-files.md) — 2026-11-29 : deleted 45 invoke models on a NAME match to Linux db rows, 40 had no files behind them ; prove the other copy by checksum \ file on disk before any delete, a db row proves nothing
- [remote-chain-needs-set-e](feedback-remote-chain-needs-set-e.md) — deploy a host with `:: v7-zenki.start_once :wait-down: pull-git && <restart>` [ c2fd39aee : a failed pull returns rc != 0 ] ; never a `pull ; restart` chain without a gate
- [never-feed-command-substitution-into-destructive-cmds](feedback-never-feed-command-substitution-into-destructive-cmds.md) — never feed a $( ) result into restart \ terminate \ stop : validate it [ ^\d+$ ] first [ 2026-10-05 a restart hit cube ]
- [tool-probe-empty-args-destructive-default](feedback-tool-probe-empty-args-destructive-default.md) — a destructive default on missing input is the tool's bug : fix the tool [ note_delete({}) wiped 38 sections, 2026-09-16 ]
- [fix-immediately-reduces-cognitive-load](feedback-fix-immediately-reduces-cognitive-load.md) — user's stated *why* for always taking the correct-but-more-work path immediately over a quick patch/caution-note: resolving fully now leaves less unresolved state to track/remember later, a "trainable fog-removal technique" for staying focused across sessions, not just a correctness preference
- [user-screen-brightness-sensitivity](feedback-user-screen-brightness-sensitivity.md) — real physical reaction to bright screens, not aesthetic; default new HTML/UI work to dark violet/blue-toned themes proactively, keep print forced light
- [console-highlight-confined](feedback-console-highlight-confined.md) — console colours : background on the element only, plain spaces around it, one look per column [ select by position ]
- [psychedelic-visuals-anti-entropic-desired](feedback-psychedelic-visuals-anti-entropic-desired.md) — psychedelic \ vortex \ fast-cycling visuals [ atom-delta-term, nailara vortex ] are DESIRED, anti-entropic ; no conservative default, the owner sets intensity [ corrected 2026-11-28 : an earlier note had inverted this into a risk policy ]
- [no-personal-data-in-repo-tree](feedback-no-personal-data-in-repo-tree.md) — never hardcode emails/PII, or real hostnames/IPs of live deployments, into any repo-tracked file — src, gitignored, or memory files (`data/ai-mem/claude/*.md` is git-tracked too); use `<[file.zenka_dir.load]>->('cfg-dir:<zenka>/file')`, `/data/<project>-data/` external dirs, or generic phrasing instead
- [never-invent-attribution-headers](feedback-never-invent-attribution-headers.md) — never write copyright \ license \ author \ email headers : a session invented one [ real name + NON-EXISTENT email + AGPL claim, jobs-normalize-titles, removed 2026-10-15 ]. project is free ; authorship only in read-me/author + license, by the owner's choice
- [memory-write-path](feedback-edit-memory-via-ai-mem-path.md) — always Read/Edit/Write memory via data/ai-mem/claude/<file>, never the ~/.claude/projects/.../memory/ symlink path (same files, home path re-prompts every edit)
- [settings-json-repair-mode-does-not-persist](feedback-settings-json-repair-mode-does-not-persist.md) — broken .claude/settings.local.json (e.g. trailing comma) triggers in-session repair that burns tokens but never saves; verify JSON validity on disk directly, restart required after manual fix
- [web-browser ephemeral storage](feedback-web-browser-ephemeral-storage.md) — WebKit ephemeral=1: storage wiped every restart
- [WSLg deiconify limitation](feedback-wslg-deiconify-limitation.md) — Weston/WSLg blocks deiconify at compositor level
- [gtk-wsl-window-positioning](topic-gtk-wsl-window-positioning.md) / [weston-move-unreliable](feedback-weston-move-unreliable-use-compositor-grab.md) — begin_move_drag not move() ; a plain close can freeze cross-process mouse input -- read the 2026-08-24 section first, never chain destroy+recreate on a live freeze
- [editing-p7-owned-data-files-reowns-them](feedback-editing-p7-owned-data-files-reowns-them.md) — hand-editing a protocol-7-owned data file (e.g. a users.* record) via Edit/Write silently reassigns it to my own unix user, and the owning zenka then reports the record as NOT FOUND, not a permission error — check `ls -la` ownership before ever hand-editing such a file
- [rename-scope-policy](feedback-rename-scope-policy.md) — never cite scope/blast-radius as a reason to hesitate on a rename; judge renames on improvement only — `bin/ncode` makes even large ones mechanical, and commercial deployments elsewhere forked off `base` years ago so nobody tracking `base` is disrupted
- [terms-upgrade-freely](feedback-terms-upgrade-freely.md) — design \ visualization terms : switch to a more accurate one at once, terms shape later design
- [no-smart-contract-term](feedback-no-smart-contract-term.md) — keep "smart contracts" out of docs : plain technical descriptions until a better generic term emerges
- [no-dull-grey-in-fields](feedback-no-dull-grey-in-fields.md) — visual fields never use dull grey : it sums to white noise and shortens visible reach, every state carries hue
- [hour-of-day-hedging-not-genuine](feedback-hour-of-day-hedging-not-genuine.md) — citing "the hour"/lateness as a reason to suggest stopping is a disengagement tic, not real signal (I don't know the user's actual local time); if a hard problem isn't converging, name the real uncertainty directly instead
- [cpanm-triggered-inline-elf-utf8-boundary-bug](feedback-cpanm-triggered-inline-elf-utf8-boundary-bug.md) — CLOSED 2026-08-26 [ 67928c32e ad59bfd35 ] : 3 bugs in AMOS7::CHKSUM::ELF + crypt.C25519.load_keypair ; read before touching those or a bulk re-sign
- [git-color-forced-verification-pitfall](feedback-git-color-forced-verification-pitfall.md) — this shell's git output is color-forced even when piped : hand-filtered "diff is empty" checks lie [ 2026-09-23 ] AND scripts parsing git output break silently [ 2026-10-14 : rewrite-hash-refs read ESC-wrapped `git grep -l` names, updated 0 of 5703 files ]. always `git -c color.ui=false <cmd> --no-color` in tools, never skip per-file failures silently
- [git-restore-worktree-needs-source-head](feedback-git-restore-worktree-needs-source-head.md) — `git restore --worktree` without --source restores from the INDEX : always `git restore --source=HEAD --staged --worktree -- <paths>`
- [backend-acquire-reentrancy-fix-reverted](project-coding-async-backend-acquire-reentrancy-race.md) — REVERTED 2026-09-24 : task_state exists for a task's whole lifecycle -- it cannot tell a task's own continuation from a second caller ; read the file top before touching coding.async.backend_acquire

- [user-thin-ui-client-lineage](user-thin-ui-client-lineage.md) — owner built a wxwidgets perl thin client [ code loaded from the server, protocol-7, logic on the backend ] : ui = reloadable surface, never ask users to restart

## Category files — open the one that matches the topic in play

- **[MEMORY-active.md](MEMORY-active.md)** (62 pointers) — in-flight / recently-landed work.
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

- **[MEMORY-vision.md](MEMORY-vision.md)** (54 pointers) — long-horizon architecture, mostly design-only.
  open for: perspective/navigation geometry, C25519 trust identity & source-spoofing, namespace/routing
  algebra, checksum-addressing trinity, harmonic-mathematics / mod-13 vs Rodin, reference-bubble,
  network-as-computer, dedup-tree unification, coding-as-artform / style-philosophy, write-access security.

- **[MEMORY-completed.md](MEMORY-completed.md)** (10 pointers) — session archive & live status.
  open for: past session summaries (topic-completed), next-steps queue/roadmap, resolved bugs,
  system live-status (letsencr, reasoning.branch.*, coding zenka).

#,,,.,...,,..,,,,,.,,,,,,,.,.,.,.,.,,,.,.,,.,,..,,...,..,,,..,.,,,,..,.,,,,..,
#KGFLBFYD363ECMDGQU2AYNYOC4WPNFYQXEZ5CIGFQU473DITYRXYWXJOVVP3T2CXR3CLDO3YMJH6Q
#\\\|DZ3SCTA7EBH55OAT5OP23G3MJGPIDXTRJNTKKPOQNCCHFVJMWYG \ / AMOS7 \ YOURUM ::
#\[7]37ITNKPBFZEIO3EKU76CV5GHRXL3PFTC7BPNTAZONWHVPUMMYQDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
