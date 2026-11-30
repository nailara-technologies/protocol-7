---
name: session-handover-invoke-reclaim-yield-resume
description: 2026-11-29 later : invoke reclaim [ manifests, 45 models wrongly deleted ], bmw-manifest -compare \ -index \ -lookup, AMOS7::IO::Yield, invoke-web install auto-resume, wan 2.2 + upscalers in v7, 8 model re-downloads running
metadata:
  type: project
---

continues [[session-handover-safe-queue-working-guard]]. commits, none pushed :
bf7a7a6a8f 58c411f5cb e1dede22fd [ bmw-manifest -compare, size column, flush,
-index \ -lookup ] , 15c1886d92 [ AMOS7::IO::Yield, yield default in
bmw-manifest ] , f1bdd2f04b [ v7-zenki sig_chld : no false 'missing instance
id' ] , 972aa001b7 [ mcp-server-p7 : kimi worker clear retried, pid start
time ] , b7b747f14a + 8966a273d2 [ invoke-web install auto-resume ].

## invoke reclaim [ manifests in /data/asc/bmw/ ]

- windows Invoke/outputs 68.3 GiB : all on linux now [ 6 png imported into
  v7 ] -- DELETE NOT DONE, owner decides
- windows Invoke/models : 45 models deleted on a name match, 40 had NO linux
  files [ [[registered-is-not-present-check-files]] ] ; pornmaster deleted on
  request ; siglip copied to models-invoke [ verified ] and installed in v7 ;
  left : sd-3 gguf [ needs sd3 encoders ] + readme
- linux main install : 113 registered models without files [ the ~500 GB
  wipe ] : /data/asc/bmw/linux-missing-models-by-use.txt ranks them by v7
  gallery use -- top 8 [ 96 % of 17771 images ] downloading into v7's own
  models dir [ system disk, 741 GiB free ; ext disk 56 GiB free ]. 3 of 8
  complete at handover, 5 paused \ resumed by hand
- downloads break under critical memory pressure [ wsl stalls, socks proxy
  10.0.110.7:1040 to the hysteria proxy on atom ] : invoke-web auto-resume
  [ 8966a273d2 counts only resumes without progress ] needs an invoke-web
  RELOAD to be live -- the loaded one still has the burned-count version
- after the 8 : run the key remap [ /data/asc/bmw/remap-image-model-keys.py [ stopped mid-run 2026-11-30 03:4x, rolled back, db quick_check ok ],
  dry run default, -apply needs invoke stopped, backs up db + wal ] --
  dry run 9337 remappable now, 25281 waiting for the downloads. then drop
  perfection-cinematic v10 from v7 \ qwen21 [ no image uses it ]
- open : perfection-realistic-ilxl-v31 [ 1887 images, last today ] shows no
  current model in v7 -- unexplained

## v7 additions

- upscalers : 4x-AnimeSharp, 4x-UltraSharp, 2x_StarSample_V2.0_Lite [ in
  models-invoke/downloads-upscalers-2026-11-29 ] ; nmkd ultrayandere 300k
  lost [ icedrive only ]
- wan 2.2 ti2v-5b : Q8_0 gguf + umt5 Q6_K gguf + Wan2.2_VAE-diffusers [ the
  comfyui vae repack is not detected by v7 : decoder.conv1 vs conv_in ] --
  untested, a 1.3 GB unused repack file left in the folder
- ltx-2 \ minimax h3 : supported by v7, not looked up

## host 2026-11-30

- degraded host [ stalls, timeouts, lease swapping ] : wsl --shutdown was NOT
  enough, a full windows shutdown fixed it -- the cause is on the windows side
- spookyview [ window translucency ] : confirmed, repeated cause of unusable
  desktops [ dark overlay stealing all mouse input after the restart ] --
  autostart off by the owner. replacement idea : an autohotkey v2 script
  [ inactive windows translucent, no input hook, hotkey off ]
- after the reboot : key remap APPLIED [ 26509 images, backup
  invokeai.db.before-remap-20261130-043544 ], no invokeai.pid left : an
  invoke-web start loads the new code without starting invoke

## open

- adaptive yield : live run under contention, zenka wrapper base.io.yield.*
- bmw-manifest -link-tree [ xfs image idea ] not built
- invoke downloads : fewer parallel ones if resumes keep running out

#,,,.,.,.,...,,,.,.,.,,.,,,,.,.,.,..,,..,,,.,,..,,...,...,,..,...,,,.,..,,..,,
#B6CZTOGD46PKDBPJ2QMND3RFC2YJBUGRSPRIEJRNK746VO75LMMDNU7Q3V4NM6JZ6C2IL7HH7R3P4
#\\\|UYFY66PAXZGTG6OLROTCSYIG6AEVQYRBKNHE7A3BEYRYQHJTWUS \ / AMOS7 \ YOURUM ::
#\[7]N23W7N7PG6U7KLLAIOXSBXY5WPMYO2IJQ5URJ5IVLWPLRTL7YWBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
