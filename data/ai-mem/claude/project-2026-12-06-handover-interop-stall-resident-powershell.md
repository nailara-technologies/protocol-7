---
name: session-handover-interop-stall-resident-powershell
description: 2026-12-06 : windows interop stall tolerance [ gpu power result timeout, powershell vsock ], resident powershell.exe for mem-used ; live passed under render load, stall paths not yet hit live
metadata:
  type: project
---

2026-12-06 early : invoke rendering [ 30+ images, ~38 s each ] showed two error types with ONE cause -- the gpu-saturated render stalls the wsl vm and windows interop stops answering [ see [[session-handover-render-stalls-lease-log-buffer]] ] :
- `models : gpu power actuator : timed out waiting for result` [ wall-clock timeout counted the vm stall, a late ok was dropped ]
- `powershell : powershell.exe exited 1 [ WSL ERROR : UtilAcceptVsock:281 : accept4 failed 110 ]` [ errno 110 ETIMEDOUT : the windows side never connected back, powershell.exe never started ]

commits [ all pushed, base ] :
- d7ff953535 [ 11100.x ] : powershell.exec respawns once on the vsock error, one stall line per episode + recovered line, <powershell.exec>{'last_failure'} ; mem-used answers 'windows interop stalled', NEVER a stale percent [ invoke-web stores it as a real render stat ] ; gpu power result timeout counts run time only [ a late timer tick = stall, credit capped at armed delay + 3 s ], first timeout resends quietly, backoff after 2 in a row [ result_timeouts reset on ok ] ; models.gpu_power.late_result [ called in apply_level before the backoff gate ] takes a late ok for a timed out request ; models.gpu_power.result_ok shared
- 8d39031038 : resident powershell.exe [ -Command -, stream_child event io, P7END:<ntime> framing, one in flight, 47 s request timeout -> kill + restart ], started post-drop from zenka.v7, end_code kills it ; only mem-used uses it, other cmds stay on exec [ kimi k3.1 high, reviewed ]
- c87b9d18d7 [ 11101.0 ] : resident.next sends a request taken while the restart timer ran [ it was never written, waited 47 s ] ; cube access : powershell may send v7-zenki.gone_child

decisions :
- no shared cross-zenka stall state : each zenka detects the stall itself [ models : late tick, powershell : vsock error ], same log wording ; a shared signal only saves one alarm line
- one plain timeout is a slow answer, not a fault [ [[slow-answer-is-not-absence]] ]

live results : mem-used 0.11-0.22 s idle-ish, up to 2.5 s mid-render [ was seconds per spawn ] ; kill test : back in ~1.3 s, immediate call answered in 1.9 s ; 5 min under render load : 23 \ 23 answered, no stall or error lines.

next :
- the stall paths themselves [ `interop stalled`, `gpu power result slow`, `late result taken` ] have not run live yet : watch the combined log [ [[reference-v7-zenki-log-buffer-and-console]] ] during heavy renders
- windows host memory 89-98 % during the render queue : likely why the vm stalls ; powershell.mem-top-proc when it climbs
- other powershell cmds could move to the resident path [ not long tools : usbipd attach, event-log ]
- from the earlier handover : gpu power curve design still open


later the same day [ opencv \ viewer, commits 434c0608ad .. bbb34510ab ] :
- face crop extraction : opencv.faces-extract \ batch-extract, crops from the ORIGINAL [ most records were detected on 256 px thumbnails, the rect scales by the size ratio ], 5989 crops in /var/protocol-7/opencv/faces/<sum>.<index>.png
- select-image was already built [ 84ded04d70 ] : check git log before dispatching a task doc -- the doc had no status line, now marked BUILT
- viewer : jumping while loading = sorted inserts before the current index [ light-insert moves the position ] ; missing rects = a detail cached from the first record file [ cats before faces, fill-tick rebuilds ] ; rects fade with the image [ fade_rect_power 3 ] and on their own when they arrive late
- a parent RELOAD does not reach the viewer child [ the forked child keeps its code, new windows open in it ] : `p7c opencv.child.reload source` reloads it with the window open [ 723708b309 granted reload \ commands ; live passed ]
- opencv start.cfg : command_line_modules = Gtk3 WITHOUT ##init## [ the introspection INIT block, init stays in the child ]
- task docs : characters are nodes [ many-to-many, hybrids, gender flips one lineage ], weighted references \ qwen lock-in \ reference schedule, layers by entropy, audio-driven frames, curve \ angle \ pose keys, symmetry-aware avatars, blacklight base


late : video face tracks [ 004a4e135e, kimi + my grab fix ] : `p7c opencv.video-tracks <video> [ step=n ]`, `p7c opencv.view tracks` -- NOT run on a real video yet ; owner makes a test video with a moving face, then run + view [ opencv was idle-stopped : the next call loads the new python ]
next : reference schedule patch in the qwen21 fork when the render queue is empty ; angle \ mirror measurement on crops later


2026-12-07 morning [ 445d40a24f d9774ffc94 ] :
- render suspicious on CANCELLED items : invoke logs no cancel, its queue db [ ~/.invokeai-v7 ] has status 'canceled' -> invoke-web.handler.render_status reads it in a timer, logs `render cancelled` at level 1
- link.cfg.timeout 27 -> 32 s [ zulum dropped once during renders ] ; notify-recover powershell idle 120 s [ restart-service -force after a wake ]
- thermal cooling fault : warm room [ thermostat batteries ], card THROTTLED [ fan never at full speed ], long cool phases -> k_obs ~1.8x. the owner dislikes alarms within operating limits [ would switch them off ] : the fault [ hold + notify ] only within thermal.cfg.k.fault_margin [ 5 C ] of the ceiling [ 83 C ], below it one level 1 note `cooling weaker than learned`. `task` was not running : not reloaded, loads it at its next start
- video face tracks : still no test video [ owner in image generation tests ]

#,,.,,.,,,,,.,.,.,...,,,,,.,,,,..,,,.,,,.,,..,..,,...,...,,,.,.,,,,,.,.,.,..,,
#4XTFDXHA7PYN4EKZKYUGDBXMEMOXH5BXL5GJ6V7NYWYAAERNMDVHM27O27FPF2MAKKN6676T63VEY
#\\\|LPKHRXMZI7GLTJAGL73OC4HAI6T2XAISKYGWQOFPH7U2WQPGTEY \ / AMOS7 \ YOURUM ::
#\[7]R5265AA3NWS4BRFHT5VISEKGO7CQD5HAPNNJOEEUPNL32OMUPQBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
