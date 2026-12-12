---
name: session-handover-transcripts-protocol-registration
description: 2026-12-11/12 handover : whisper pipeline live, compact banner + protocol id HMLZS6A + release AMOS7-v7.13.1, cookie export, p7-deps venv, zenka-register + access baseline
metadata:
  type: project
---

landed [ all pushed to hub base, last 8704e20eb3 ] :

- transcript pipeline step 6c LIVE : 76 min rumble show fully transcribed [ 758 lines ]. fixes :
  ffmpeg proxy = media.cfg.proxy only ; faster-whisper `progress = 100%` counts as done [ cuda
  teardown delays exit ] ; vtt sent as octets, decoded once in acquire.cmd.transcript-done ;
  runner vad_filter + language_detection_segments=4 ; acquire.transcript.state : running job wins
  over the partial file ; `acquire.transcript-fetch :redo: <url>`. ticker is on-demand.
- protocol banner now `\\PROTOCOL-7\\<id>\\`, id HMLZS6A in cfg/network/protocol-version [ the repo
  value ; /etc/protocol-7/protocol-7.proto-version and /var/protocol-7/nodes/... overrides must
  not exist ]. all 5 servers pulled + `:: reload`. release AMOS7-v7.13.1 tagged [ 5e23048cc3 ].
- youtube cookies : web-browser.cookie-export [ libsoup 3 setup in web-browser.init_code ] ->
  acquire refreshes cookies.yt [ placeholder \ 1597 min \ bot check ], deadline drops unanswered
  requests. zenki override lstat via File::Stat : use CORE::lstat.
- rumble capture timeout : one retry after 8 s [ acquire only ].
- p7-deps venv entry type + whisper profile [ AMOS7::deps::venv ].
- bin/admin/zenka-register check|register|reformat [ AMOS7::Zenka::Registration ] : local only,
  never signs \ reloads ; -usr -grant -caller -add-cmd -del-cmd [ by hand ], single-dash options,
  grant lines in base.sort order [ shortest first, then reverse name ]. access.zenki +
  access.users baseline committed ; p7-sign-run reformats requested access files before signing.

lessons :
- `systemctl show protocol-7` [ lowercase ] is a non-existent unit -> fake Restart=no \ inactive ;
  the unit is `Protocol-7` [ Restart=always, exit 76 = :no-restart: ]. teardown restarts.
- a zenka reload mid-job loses in-flight timers \ handles : never reload acquire \ whisper while a
  transcript job runs.
- test `ok( $x =~ m|..|, 'name' )` in list context : a failed match shifts args, test passes falsely.
- after a sign run, format-code may have reformatted the file : re-read before scripted edits.
- `~/.ssh/config` proxy changed to the new address after a reboot [ backup .bak-proxy-7 ].

next : design step 6b [ lazy backwards transcript fetch, dedup branches ], then related-episodes
discovery. owner idea recorded : development signatures with an authorized base at restart
[ data/tasks/zenka-registration-manager.md ].

#,,,,,,.,,..,,..,,,,,,..,,,..,...,,..,.,,,,,,,..,,...,...,,..,,,.,...,.,.,.,,,
#O3EZFV4FRDVD643VGNHA2RVDKOC24EKDF4HYB26UYYRNLAAASN6JHT5RZD4XEIFELPZIADNPER37W
#\\\|ZREPTQIDR7BUITF4EAIDBK4ETI37Z6EXHWJ2SKLENVOJ6RMENMX \ / AMOS7 \ YOURUM ::
#\[7]LUEMI5MRF7TOFAIBXHIMCYJWDBGD35KFC7DPV4HQF2J7TSOZV6CA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
