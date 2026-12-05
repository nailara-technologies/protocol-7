# gpu power curve : responsive by default, boostable on purpose

status : design, nothing built [ 2026-12-05 ]

## why

- a render that fits the vram saturates the card [ 99 %, 144 W at the 84 % driver limit ] and stalls the wsl vm : zenki miss heartbeats, the gpu lease expired, v7-zenki killed invoke-web and system in loops [ 2026-12-05 night ]
- fixed since : invoke.ai at nice 11 [ d10d4ed8d0 ], lease kept while its render holds the vram, start-up probe waits while a zenka computes [ 638020b0ed ] -- the stalls are survived, not prevented
- the last 15-20 % of power gives a few % of render speed : full power is worth it only when nothing else needs the machine

## what exists

- `src/thermal.*` : duty-cycle gate for coding \ task -- short \ long averages, prediction [ thermal.gate.predict ], learned baseline, hysteresis + dwell, ceiling 83 C, night \ day windows, outdoor amp, tariff weight. output : hold the next round [ thermal.hover.step ]
- X-11 gpu metric streams : temp, power, throttle reason bits [ X-11.handler.read_gpu_metric ], already fed into invoke-web render stats
- stall signals : models lease tick lateness, v7-zenki heartbeat stall grace, v7-zenki.pressure [ memory psi only today ]
- the windows driver limit [ ~84 % ] : the hard ceiling, set by the owner

## stage 1 : power curve [ invoke-web renders ]

- same gate inputs, a different output : a power limit level instead of a hold
- inputs : gpu temp trend [ thermal.gate.predict ] + host choke [ event loop lateness, /proc/pressure/cpu some \ full ] + throttle reason bits [ early warning ]
- levels : e.g. 84 -> 75 -> 65 % ; down fast, up slow [ hysteresis like v7-zenki.pressure : enter 3 samples, leave 13 ]
- steps via base.interval.next ; never more often than ~13 s [ a limit change may cost ~1 s on windows ]
- never above the ceiling read at start : the driver setting stays the safety net when the controller is down
- actuator : windows side, admin [ nvidia-smi.exe -pl ] -- through the powershell zenka if it has an elevated path, else a small windows service. check first : is -pl the same value as the driver panel limit, or a second one [ the lower wins ]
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

#,,,,,,.,,,.,,.,,,,.,,..,,.,.,,..,,..,,.,,,,,,..,,...,...,,.,,..,,.,,,,.,,,,.,
#BUMT772APCHCO6WMCL5Y2XE6ZZ7ZM4GBWLM7F2OMBT3THCYOKMFXP6QOVYW7OEBF3YMHQ2F7KOX2C
#\\\|FGLIQXLPLVGTCEQHTO4CJANLDERD32EHE3IORQP3WNCHUOXBICH \ / AMOS7 \ YOURUM ::
#\[7]KMC5VYCGFV2PHFJXWLBW2EWVE45RQ72H5QTFUN3QHFBCNBALKOBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
