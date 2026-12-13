---
name: session-handover-window-embeddings-live
description: NEWEST 2026-12-13 : 6b-2 step 1 LIVE -- bge-m3 window embeddings backfill writes .embed.7xz under the idle gpu lease ; coding idle lease release ; stream_child reports child pids ; open : 6b-2 step 2, qw lint + unknown-command hints tasks, vector size
metadata:
  type: project
---

state at end of session, 2026-12-13 [ commits a6e6ba67fe .. 90b26061fa, all on hub ] :

- 6b-2 step 1 LIVE : acquire.embed.* backfill, ~1 transcript \ minute while the gpu is idle [ owner saw 10 .embed.7xz files 00:16-00:24 ]. chain : idle lease 'acquire 0 idle' -> models.get_path_by_amos [ cube grant added ] -> llama-server --embedding -c\-b\-ub 8192 [ port 8013, acquire.cfg.embedding_ctx ] -> 4-window batches as utf-8 bytes, each request carries params { next, count } [ stale replies ignored ] -> append .embed.p7, compress once to .embed.7xz beside the transcript. media.transcript.windows = ~120 s windows. model bge-m3 Q8 = JQU2OFI:RXRLS6Y [ external.models.lmstudio.default_embedding ]. switch : acquire.cfg.backfill_embeddings.
- acquire data dir is 0700 protocol-7 : my user cannot list the files, the owner can [ sudo ls ].
- coding releases the gpu lease after coding.cfg.gpu_lease.idle_release_minutes [ 13 ] without gpu work [ coding.gpu_lease.idle_release \ stop_server ] : before, an idle coding held it forever and idle-only requesters never got the gpu.
- stream_child.start reports every child [ base.zenki.report_child_pid, report default TRUE ] : cube grants register_child \ gone_child for acquire, whisper, usage. orphaned llama-server after a zenka restart was the trigger.
- clients.http.request encodes a decoded body to utf-8 bytes [ wide char in syswrite, Content-Length counted characters ].
- devmod src-deps markers : base.register_src_deps skips the devmod namespace unless modules.load lists devmod.
- stale AnyEvent::Curl::Multi marker removed [ unused ] ; v7-zenki may have held the old scan, owner reloaded v7-zenki -- check the next acquire restart is quiet.
- bugs met : two multi-word qw| | in kimi's code [ reply hash, lease args ], yaml reply via format.yaml.load_str [ YAML::XS dies on decoded text ], size replies carry data as a scalar ref [ base.reply.mode_text ].
- kimi deleted my untracked data/tasks file written during its run [ noted in [[kimi-restores-files-it-did-not-touch]] ].
- open, in order :
  0. DONE later 2026-12-13 [ 3c208a246e 95101bc3ad ] : 6b-2 step 2 sections + dedup built [ kimi ], acquire.cfg.group_read makes /var/protocol-7/acquire 0750 [ readable now ]. real episodes gave 3-7 sections of 4-12 windows. open : sections backfill live after the next acquire restart [ re-arm fix in embed.finish ], dedup not yet seen on a same-channel pair, dedup re-reads candidate embeddings per window [ cache per call ], test script data/scratchpad/test-transcript-sections-and-dedup.pl [ untracked ], summaries of new sections.
  0b. later 2026-12-13 [ 4a6b07a1e7 .. c26706fbb6 ] : qw lint + 23 fixes [ sonnet ], unknown-command hints [ kimi ], embed backfill batches on one lease \ server [ verified : 4 episodes, 1 server ], reload source <pattern> [ live after each zenka's restart ], sections bounded per call [ ~0.5 s, one file load 2.6 s ] but acquire.cfg.backfill_sections = no until that load splits. open : split the single file load then switch sections on, devmod loaded twice per full reload + ` [new]` marker [ data/tasks/reload-source-module-pattern.md ], speaker leveling essential [ Typical Skeptic #2929 reference, check whisper on the guest parts first, data/tasks/media-site-plugins.md ].
  0c. LATEST 2026-12-13 morning [ 05b9892cde .. 7ed4505293 ] :
     - sections ON [ backfill_sections = yes, de56608549 ] : raw .vec cache per transcript [ all 201 written ], dedup index building in memory ; a background job restarts acquire once the index \ first .sections file appears [ needed for the next point ]. CHECK : .sections files exist, no heartbeat timeouts. gap : a config reload to 'yes' does not arm the pass [ only start \ embed finish ].
     - acquire.list episodes [ generic base.cmd.list over <acquire.episodes>, (?i) for case ] + acquire.play <id> [ pos ] -> mpv [ 7ed4505293 ], cube grants mpv.play mpv.command ; live after that acquire restart : test both.
     - deps : uv as pinned release asset [ 05b9892cde ], whisper-cpu + yt-dlp [ curl_cffi ] venv profiles, invokeai check_only profile [ 2c6ccebfc8 ]. GOTCHA : the sign run does not stage .deps/profiles.yaml \ other unsigned types : git add them by hand before the commit.
     - transport : host profiles out of the repo, templates + transport.profile-save \ profile-list, saved dir first [ adb8972093 ] ; nothing uses them yet [ proxy.cfg.transport = direct ].
     - whisper cpu test on #2929 : vad drops the quiet guest [ 9.5 % words ] -> no vad on unleveled audio, leveling before whisper confirmed. host numbers + routing findings in ~/.n/private-notes/.
     - house-mixes : blocks browser fingerprints from data centres, plain clients pass -> media plugins fine, nothing to do.
     - open next : invokeai step 2 [ uv venv ], speaker leveling build, devmod double load + ' [new]' marker, remote hosts update [ zulum \ yourum \ delta pulled to a4cb245c19 only, no restart ].
  0d. 08:4x : the sections pass STALLED silently after writing all 201 .vec [ last write 07:34, acquire idle, no index, no .sections, no log line ] -> FIRST next session : trace acquire.sections.start after the vector phase [ index build \ save never reached ]. acquire restarted : acquire.list episodes works live [ length column empty ] ; acquire.play still untested. this note is NOT committed yet.
  1. [ was ] 6b-2 step 2 : sections [ similarity drops within an episode ] + dedup [ cross-collection matches : intros, ads, retold stories ], then summaries of new sections only.
  2. data/tasks/format-code-multi-word-qw-lint.md [ kimi ].
  3. data/tasks/unknown-command-hints.md [ kimi ] -- base.has_access asserts each hint ; expansion : protocol-level docs, then text desktop onboarding.
  4. vector size later : f16 \ raw bytes in the 7xz payload [ base32 floats 140-840 KB per episode ].
  5. remote hosts updated at session end [ [[remote-hosts-update-at-session-end]] ].
- vision noted : [[transcript-interest-subscriptions-vision]].

#,,,,,,.,,..,,,,.,,.,,,,,,.,,,..,,...,,..,.,,,..,,...,...,,..,.,,,.,.,...,,,,,
#BOTG7XHBGMS6I7PTH62YB7ENDZ4ZS7ZJATIKV7IOTWEUHCWBWCRIBWOMOQFKFN2JXCR36DYWCYV6U
#\\\|KMT3KJ3HGCZVVDSEERMY5TCPZCNJ2S5IF25Z2DKSIR5FWWNUBTL \ / AMOS7 \ YOURUM ::
#\[7]W6HRSQS54OPJ545EWHQII6RLREDKXQNOEJ3QAZXXGWKPDUZ7B2CY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
