# powershell zenka : one resident powershell.exe

status : open [ 2026-12-05 ] -- the zenka's original design : powershell stays running

## history

- the first design : socat.exe attached a parent powershell session to protocol-7, child sessions started from it
- then powershell.exe turned out callable from wsl directly : simpler, and the low latency of a running process was dropped on the way, not by decision
- the resident process below brings it back without socat.exe ; parent \ child sessions can sit on top of it later [ a separate session for long tools ]

## why

- powershell.exec starts a fresh powershell.exe per command : under a render the start alone takes seconds, mem-used at a 13 s idle timeout warned in regular operation [ back to 47 s ]
- exec blocks the zenka in its select loop for the whole wait

## shape

- one long-lived powershell.exe [ -NoProfile -NonInteractive -Command - ] started post-drop, its stdin \ stdout through event io handlers [ no blocking select ]
- one command per request, a framed reply : an end marker line with the request id, P7ERR: lines as today
- commands queued, one in flight ; a reply overdue -> kill + restart the resident process, the request fails [ never a silent hang ]
- the restart rhythm from base.interval.next ; idle : stays up [ the start cost is the point ]
- exec stays as the fallback for one-shot tools that must not share the session [ usbipd attach, long event-log reads ]

## check

- mem-used answers in well under a second during a render
- a killed powershell.exe comes back by itself

#,,,,,,,,,.,.,.,.,.,,,...,,,,,..,,,.,,.,,,,..,..,,...,...,,.,,.,,,.,,,..,,,..,
#K4C4LPEF33SYRFHTUN3EOTWUJKIT5F7RL3AJ55OF5X3ZLLQP33QRBF6VTHH32BAW7ZSUXR4R3CSZK
#\\\|OGYGA7I2RHOD5UH7S43V4ICHDFVNQIFJCLJ5VRT63BBKPCAAYO7 \ / AMOS7 \ YOURUM ::
#\[7]CKOIHRZO5BN44EFIYFX3F6FQSEDSXXFW3IUFT4WKRIHPLQG3FAAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
