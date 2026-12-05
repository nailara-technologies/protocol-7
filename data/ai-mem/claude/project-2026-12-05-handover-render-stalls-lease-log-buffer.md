---
name: session-handover-render-stalls-lease-log-buffer
description: 2026-12-05 : saturated-gpu render stalls the wsl vm -- invoke claim recovery, lease kept while rendering, nice 11, start-up probe cpu wait, lost log append reply ; next : power curve design
metadata:
  type: project
---

2026-12-05 night : a 480p wan render [ fits vram, 99 % gpu, 144 W at the 84 % driver limit ] stalled the wsl vm without memory pressure. invoke-web froze 01:06-01:17, lease expired 01:13 [ coding got the gpu mid-render ], v7 killed invoke-web \ system \ p7-log, system looped every 27 s.

commits [ pushed by the owner after d10d4ed8d0..f3c5557f88 ] :
- d10d4ed8d0 : invoke-web claim_child re-arms what the ready line arms [ adopted invoke.ai never prints ready -> no lease request, queue idle 22 min ], restores the running item ; models lease tick keeps a silent invoke-web while invokeai-web lives + vram used [ 13 s checks, cap 780 s ] ; invoke-web.renice nice 11 all threads
- 638020b0ed : v7-zenki startup_probe_timeout waits while the zenka's cpu time moves [ busy_ext 6 x 17 s ]
- a9b879d8f4 : log send-buffer : a lost append reply left 'waiting' for good [ v7-zenki logged nothing to file 1 h ] -- seq numbers + reply_lost_secs 77. live zenki keep the OLD watcher closure until restart
- 41af57fb73 : powershell.exec idle timeout param, mem-used 13 s ; coding system_mem_reply error reply = no data
- f3c5557f88 : usage refresh notes level 2

first render after the fixes : uneventful past 50 %, minor ui freezes only.

lessons :
- devmod on v7-zenki itself : add `devmod` to its modules.load + `reload all`, then `unload-devmod` and revert [ or root signal 53 ] -- `p7c v7-zenki.dump <var>` \ `set` then work
- `p7c localtime <ntime>` [ bare cube command ] converts log stamps ; b32 order is A-Z then 2-7
- restart delay already grows x1.2 per start-up error [ zenka_status:213 ] -- not a bug

**Why:** the stall is host-wide gpu saturation : fixes make zenki ride it out, prevention is the power curve.
**How to apply:** next : design note data/tasks/gpu-power-curve.md [ stage 1 curve on the thermal gate, 84 % ceiling ; stage 2 boost ; stage 3 back-port to coding ]. open : usage kimi refresh fires several times per second [ doubled watchdog ? ]. see [[slow-answer-is-not-absence]] [[session-handover-rolling-sessions-reload-grace-n7fs-304]]

#,,.,,..,,.,,,..,,.,,,..,,,,.,,..,,,,,,..,,..,..,,...,...,.,.,..,,,,,,.,,,,..,
#O4RTTASRQRR4BTUROEL2PKJVPPE6L4X3H5UGJO6PJERPAW7ZR3TTXUR4BDBBJ325VBVY6MSDBJJWA
#\\\|TOGLDMCQGEDLI4IS64BKC3MMWSKVV5ZUJ4VWJ3BGXMGMNTDXMMY \ / AMOS7 \ YOURUM ::
#\[7]ZMVLLQQ6E6ZYFYMWY5BPRVX4HPS4SRSJPEK5WRW4ZFZ5PYACNKDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
