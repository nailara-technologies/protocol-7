---
name: session-handover-evening-tts-channels-canary
description: 2026-12-22 evening handover : tts 1-3, canary 1-3, channels 1-5 committed ; n7fs + canary phase 4 to sign ; avatars + channels phase 6 running
metadata:
  type: project
---

committed + pushed to hub base 2026-12-22 [ last 11cdf41056 ] : validation phase 1, vnc-adapter, proxy exit choice \ memory \ race, cred-mesh C4 sealing, fetch-files whole repo download, tts phases 1-3 [ s2 backend, shared gpu reservations via models.gpu-lease-share, spoken sign requests \ Taeki questions ], canary phases 1-3 [ honey slots, honey logins, canary links ], channels phases 1-5 [ lanes, forwarding, speech channel, segments \ re-spoken episodes, desktop lanes ], suspend cycle, models lease test fix.

OPEN at handover :
- Taeki said yes to signing the other session's uncommitted n7fs work [ batch fetch, clock witness : Holder \ Seal \ Placement \ Store \ Tree.pm, bin/n7fs, tests test-n7fs-batch-fetch \ -batch-memory \ -clock-witness ] TOGETHER with canary phase 4 [ src/canary.n7fs.* , AMOS7/N7FS/Canary.pm, cred-mesh \ httpd \ httpsd load-early lines, test-canary-files.pl ]. run tests, then one sign batch.
- while uncommitted AMOS modules sit in the tree every other sign run aborts [ "module version updated outside this run" ] : set them aside [ copy to scratch, git show HEAD > file ], sign, copy back. backups : /tmp/claude-1000/s/987872837131/scratchpad/n7fs-versions/*.pm.full + Canary.pm
- running : opus tts avatars [ brief data/scratchpad/brief-tts-avatars.md ], opus channels phase 6 recording \ replay [ brief-channels-phase6.md ] -- review, sign, commit.
- follow-ups : bin/admin/zenka-register : usage under -options, -h \ -help as silent aliases, look and parsing as bin/amos-chksum [ no args = short hint ], one shared AMOS7::TERM:: color parser replacing the list_options copies in amos-chksum \ ned \ todo \ chat ; Taeki open questions in TTS \ CANARY \ CATEGORIZED-CHANNELS designs ; laptops after thermal repaste [ touch one first, then measure W520 ].
- sign gate traps : short aliases [ file.* event.* base32.* chk-sum.* ], never `<x>{a}{b} //=` [ reformat makes `// =` ], tests compile under loader pragmas.

**Why:** context compaction mid-session. **How to apply:** start here, check git status, the two run reports, then the n7fs + canary batch. see [[flood-widen-not-throttle]] [[park-unsigned-work-in-branches]].

UPDATE late 2026-12-22 [ claude 5h at 91 % ] : committed + pushed up to d2c8897f6a [ n7fs + canary 4 cdb793e2e4, channels 6 + avatars f3536f6672, invoke requester + grants 2bd8ce52da, term options 795753b708, route-send header d2c8897f6a ]. servers srv-U V A F at f3536f6672, changed running zenki reloaded.
DONE : both kimi runs committed [ see git log after d2c8897f6a ] -- the block below is history :
- kimi session_a3400388-cb26-4e5c-842d-2a79b542d4b8 : cube source_zenka alias for 9 tts commands [ cfg/zenki/cube/command_aliases, src/tts.requester, src/tts.cmd.* ] + follow-up : base.handler.command puts the USER name first for human callers too -- owner paths [ priority, owner-question, quiet overrides, tts.owner ] must stay as before, user never a reply target. report kimi-tts-source-zenka-report.txt. DO NOT sign before that follow-up passes.
- kimi session_bddafc98-17dc-45a2-88b5-b4cdaa150132 : protocol-7-menu hue \ intensity provider [ range item, src/protocol-7-menu.hue* , 22 tests ] + follow-up : store slider position s, intensity = s ^ 2.2 shared helper, OKLab blend. report kimi-menu-hue-slider-report.txt.
after commit : the laptop cube must reload access.zenki + command_aliases [ grants since 2bd8ce52da ]. next window : opus tts phase 5, kimi tts phase 4, ticker as first hue consumer, settings zenka [ design SETTINGS-STATISTICS-ZENKA.md ].

NEXT WINDOW [ 2026-12-23, briefs ready in data/scratchpad ] : opus brief-tts-phase5.md [ after kimi phase 4 is committed ], brief-ticker-hue.md, brief-settings-zenka-1.md ; sonnet or opus brief-azurum-live.md [ azurum = Taeki's free test host ]. running at write time : kimi alias-reload fix [ session_d7988be8-fea3-4fd8-bf84-8577fe29aa90 ], kimi tts phase 4 [ session_8490f531-85b4-477a-9533-3bf7dedd328f ]. after the alias fix commit : `p7c reload config` on the WSL cube [ the WSL is not the laptop ].
- alias fix sign job p7-sign-33NIBEMIPWCK6GI-3868997 [ 145 files ] : ticker + tts load-early held out [ opus ticker-hue run cr-1223-005759-3868997-26 and kimi tts phase 4 edit them ] -- they get the base.alias.setup_source_zenka line signed with their own batches. after commit : p7c reload config.

UPDATE 2026-12-23 ~03:00 [ last claude window before the 7d reset ] : committed + pushed up to 9ba8971689 [ ba223173e0 alias reload + kind, tts phase 4, settings zenka 1, ticker hue, AMOS7::Desktop::Color ; 1be504ad14 tts phase 5, azurum fixes ; 9ba8971689 speech target by user + sid, invoke \ settings requesters from the cube alias, p7-deps profiles tts \ desktop-share ].
KEY FINDING : nothing sets param route_source \ route_source_sid on incoming calls -- caller identity comes ONLY from cube aliases [ source_zenka, source_zenka_sid, source_zenka_kind, source_zenka_kind_sid in cfg/zenki/cube/command_aliases ]. dead readers left in tts.requester:73, tts.mediate.gate:19.
UNCOMMITTED [ sign next ] : cfg/zenki/tts/zenka.v7 tts.cfg.owner = <system.AMOS-user> ; cfg/zenki/protocol-7-menu/subroutines.load-early + protocol-7-menu.handler.settings-forward [ before the signature block ].
RUNNING : opus cr-1223-025210-3868997-39 brief-router-cursor-tts-liveness.md [ input-router XFixesShowCursor BadMatch crash loop + X error handler ; tts presence of gone sessions : zenka presences via v7-zenki.zenka.cmd.notify_offline keyed by zenka NAME, user sessions via cube side \ sid ; bounded contend wait ] -- read its ADDENDUM lines. kimi session_65b22855-742f-469d-a860-f7f199461856 : sign run file order \ progress bar broke [ bin/format-code, sourcecode.console.update-signatures, test-sign-progress-order.pl ] -- review, never let it sign.
azurum = Taeki's free test host [ live retests : data/scratchpad/claude-azurum-retest-2-report.txt ] : tts renders live via piper. after the next commit : retest A \ B \ C \ D there, WSL cube restart [ ask first ].
LESSON : never give a run files that sit in a pending sign batch [ broke the alias fix signatures once ] ; background waits started with & send no notification -- use run_in_background.

UPDATE 2026-12-23 ~18:00 : pushed up to c05e6362c8 [ a506e8a080 .. c05e6362c8 : events stale wait, settings phase 2+3, usage anomaly + kimi month + derived week, notify.map reset notices, channels lane counters, p7c\p-7-r newline, v7-zenki new zenka scan + stopped-by-hand + already-running per exact name, menu pending hue, shared-module scanner + client grants, test sweep [ 377\405 ], D1-D9 fixes, slow tests quick defaults ].
kimi plan : no weekly limit any more [ pro-like ], month resets 2027-01-14 ; week derived from the month. pace : claude heavier while 2x lasts [ until 2027-01-03 ], kimi ~3 %\day of the month.
WAITING ON OWNER : n7fs GC D2 -- A fix test clock only [ recommended ] or B release covered packs without grace [ run's change saved /tmp/claude-1000/s/987872837131/scratchpad/Seal.pm.d2-fix, Seal.pm at HEAD ] ; WSL reloads of v7-zenki [ tts reachable ] and events [ reset notices ].
ready-tasks stack data/scratchpad/ready-tasks/ is EMPTY : refill first.
OWNER 18:05 : approved n7fs D2 option A [ fix only the test clock in test-n7fs-retain.pl, Seal.pm stays at HEAD ] and the WSL reloads of v7-zenki + events [ started 18:05, check they came back : p7c v7-zenki.get-instance-ids events, p7c tts.status ].

UPDATE 2026-12-23 ~19:50 : pushed up to 8a9edc1b8a [ n7fs test clock A, p-7-r build-time root, tts + orbital reply shape via base.reply.mode_text, dep-graph init rules, X-11 DISPLAY + mpv pulse wsl-only, multi-key auth <user>.<label>.public [ Taeki approved, LIVE on azurum : taeki.azurum ], X-11 registration, v7-zenki teardown, channels speech LF ].
open : Taeki question -- ssh user on azurum into systemd-journal [ read-only journal for live checks ]. ready-tasks stack empty, no runs active.

#,,.,,.,.,.,.,,.,,,.,,..,,,,,,.,,,,,.,.,,,..,,..,,...,..,,.,,,,,,,,,.,.,.,.,.,
#BW6QMZZP647VZCDP4GPH42FJE6FP2RAYDKBV2OTFLXWHHEFBIBSUVSCLFHDZDV2D3ZUGHZR5EEMWS
#\\\|CWGD4AZFFOGYQ4CCVHTBH575YHD5A3524RJSIWCMAKJG7BI32UL \ / AMOS7 \ YOURUM ::
#\[7]A7CBAS724O4DI7HNRMKMETXIAXLTCVOTFUOKDN3LPOSV6V6R7OCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
