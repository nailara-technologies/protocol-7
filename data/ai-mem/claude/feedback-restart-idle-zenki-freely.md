---
name: restart-idle-zenki-freely
description: Taeki 2026-12-29 : restart a zenka without asking when it is not currently in use [ e.g. to load new code ]
metadata:
  type: feedback
---

Restart zenki without asking when they are not currently in use -- e.g. to activate new code after a kimi run or my own change [ reloads often do not recompile changed modules right now ].

**Why:** Taeki 2026-12-29 : "yes, you can restart the zenki, and without asking when not currently used anyway" -- asking each time only slows the review \ live-test loop.
**How to apply:** check the zenka is idle first [ no render in the queue, no playback, no active job ] ; if it is busy or serves Taeki live right now [ tts speaking, mpv playing, a render running ], still ask. a stopped on-demand zenka stays stopped unless the test needs it [ [[no-reload-of-stopped-ondemand-zenki]] ].

#,,..,,,.,.,.,,..,,,.,.,.,,..,.,.,...,...,.,,,..,,...,...,,,.,,.,,,.,,,.,,,..,
#EYQWXB6ATUWP7DOX6ZLJC24HY7ZP3AOD43B6XTLZLEZG4JO4VDDUVOD5Q6FKVQ3WUKZVKVPOWXVNQ
#\\\|7AAGVCQCPK35XI554SCK2IPL5Y6HC7IRIK42TDSLWGXQTONXM4Q \ / AMOS7 \ YOURUM ::
#\[7]4QCMUOOV4J4FNPKJAL2ELNHSM2EL3FZ5CH2BNMQRKQHSESMVSUCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
