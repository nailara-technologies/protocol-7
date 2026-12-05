# gpu power curve : responsive by default, boostable on purpose

status : stage 1 built, disabled + dry-run by default [ 2026-12-05 ]

## why

- a render that fits the vram saturates the card [ 99 %, 144 W at the 85 % driver limit ] and stalls the wsl vm : zenki miss heartbeats, the gpu lease expired, v7-zenki killed invoke-web and system in loops [ 2026-12-05 night ]
- fixed since : invoke.ai at nice 11 [ d10d4ed8d0 ], lease kept while its render holds the vram, start-up probe waits while a zenka computes [ 638020b0ed ] -- the stalls are survived, not prevented
- the last 15-20 % of power gives a few % of render speed : full power is worth it only when nothing else needs the machine

## what exists

- `src/thermal.*` : duty-cycle gate for coding \ task -- short \ long averages, prediction [ thermal.gate.predict ], learned baseline, hysteresis + dwell, ceiling 83 C, night \ day windows, outdoor amp, tariff weight. output : hold the next round [ thermal.hover.step ]
- X-11 gpu metric streams : temp, power, throttle reason bits [ X-11.handler.read_gpu_metric ], already fed into invoke-web render stats
- the curve samples from those streams [ models.gpu_power.feed_subscribe, by zenka name ] ; nvidia-smi.exe only until they are live -- a windows process start per sample timed out under a render. an ended X-11 feed restarts itself [ X-11.gpu_metric_restart_arm ; throttle had died on an nvidia-smi 'Unknown Error' 2026-12-04 ]
- stall signals : models lease tick lateness, v7-zenki heartbeat stall grace, v7-zenki.pressure [ memory psi only today ]
- the windows driver limit [ ~85 % ] : the hard ceiling, set by the owner

## stage 1 : power curve [ invoke-web renders ]

- same gate inputs, a different output : a power limit level instead of a hold
- inputs : gpu temp trend [ thermal.gate.predict ] + host choke [ event loop lateness, /proc/pressure/cpu some \ full ] + throttle reason bits [ early warning ]
- levels : e.g. 84 -> 75 -> 65 % ; down fast, up slow [ hysteresis like v7-zenki.pressure : enter 3 samples, leave 13 ]
- steps via base.interval.next ; never more often than ~13 s [ a limit change may cost ~1 s on windows ]
- never above the ceiling read at start : the driver setting stays the safety net when the controller is down
- read : from wsl, `nvidia-smi --query-gpu=power.limit,enforced.power.limit,power.default_limit,power.min_limit,power.max_limit` -- rtx 3060 : 144.5 W = 85 % of 170 W default, range 100-200 W ; the driver panel limit IS this value [ checked 2026-12-05 ]
- set : NOT from wsl -- `nvidia-smi -pl` gives 'Insufficient Permissions' as the user AND as root [ tested 2026-12-05 ]. windows side, admin, reproducible from the repo :
  - task definition in the repo [ data/bin/windows/ ] : a scheduled task with highest privileges runs `nvidia-smi.exe -pl <W>`, the target read from a fixed file ; the powershell zenka writes the file and starts the task [ schtasks /run ]
  - `bin/p7-deps install-gpu-power` : idempotent, via wsl interop `Start-Process -Verb RunAs` -- ONE uac confirmation per machine, nothing to remember ; `check-gpu-power` compares the installed task with the repo, as check-service does
  - `p7-deps detect-hw` : wsl + nvidia -> names the step as missing on a new machine
  - without the task : the curve only reads and logs what it would set, the driver setting stays the safety net
- owner : models [ it already arbitrates the gpu lease ] or thermal as a shared zenka-independent module

## stage 2 : boost

- a raised ceiling for a bounded time : by time [ a window, the tariff ], by task [ a lease \ task flag : interactive render, deadline ], or by margin [ temp \ choke well inside the marks ]
- boost ends early on the first warning sign [ temp trend, lateness rising, a throttle bit ] -- before the driver or the vm steps in
- boost above the driver limit needs the owner to raise the driver ceiling ; the controller then keeps the normal level below it

## stage 3 : back-port into coding

- long llama rounds on the gpu : the power curve instead of [ or before ] holding rounds -- a long round keeps control over rising temperature while it runs
- the hold stays for between-rounds cooling ; the curve handles inside a round

## open

- per-level render speed : measure from invoke-web render stats [ time per step vs power ]
- does a limit change mid-render cost anything [ a stall, a cache reload ]
- signal weights : temp vs choke -- the 2026-12-05 stalls were choke at fine temperatures

#,,..,,,.,.,.,.,,,,,.,,..,...,..,,,,.,,,.,,,.,..,,...,...,.,,,..,,..,,.,,,,.,,
#77AONFGCG7DBSELQ262NXEQYABOPV3F6UR5RO7YVO4C67BFPF4ZXIGIPB2UQYH7EA74GQ2WYKQXAY
#\\\|64IRDQKEEUMWSSZHGFTV6426ZXMRZY5YN6AWNVEPERHP57JIOHI \ / AMOS7 \ YOURUM ::
#\[7]TMVZL5MEUT4FSBZCUVCSI7GBJ35UEAFCATPIRA3G6ZBY5SWOX4AA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
