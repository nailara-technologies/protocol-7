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

#,,,,,.,,,,.,,,.,,,,.,...,,,,,.,.,,..,,..,,..,..,,...,...,.,,,..,,,,,,,..,.,.,
#OSQHRBUWK3EFOD2QKMP2EZE6P5B7LZSI2QISMPTFW33JDLQCOSUKXALSY22FBQHR5ZTZYA24PKZGG
#\\\|VQ76TQZJ3WPXV2KD3QV4P354J5ECVMSBIF3DZSPOTGCBXB4MBWX \ / AMOS7 \ YOURUM ::
#\[7]K4PH25CJ36ZO2SSLSTYPK5SQ4EMCYDOTTJKGC7V6ZIAVGEAIF2DA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
