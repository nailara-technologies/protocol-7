---
name: sound-server-fallback
description: beamer switch hangs wslg pulse ; tts + mpv share pulse.wsl.select_server, windows host first, autostart, stuck stream reselects [ 58ba4ae4a2 ]
metadata:
  type: project
---

2026-12-28 : a beamer switched off and on hung the wslg pulse server [ pactl info hangs, then refused ].
tts played into a stuck held mpv [ "held mpv position stopped at 1.20 of N" ] and stayed silent.

- fixed in 58ba4ae4a2 : src/pulse.wsl.select_server shared by tts and mpv -- explicit cfg, native linux
  keeps its server, on wsl the windows host pulseaudio [ powershell.pulse-start, tcp <gateway>:4713 ] first,
  then wslg, 2 s probes. tts.cfg.pulse_prefer = host, tts.cfg.pulse_host_autostart = 1.
- a stuck held stream closes and reselects before the next phrase : no restart needed.
- base.exec.with_timeout needs IPC::Open3 autoloaded in the zenka's init_code [ tts lacked it : every probe
  failed with "undefined subroutine &main::open3" ] -- check this for any zenka that starts using it.
- a reload does not replace an open held stream : a restart [ or the idle hold close ] does.
- Taeki : the resilient alternative to a stuck host, reboot or no sound.

#,,,.,..,,..,,...,.,,,.,.,..,,,.,,,.,,,..,,,.,..,,...,...,...,...,,,,,,..,,.,,
#PENFN24GLPZKI3J6EGLTXWOLK3A7HY2AWJFWMCVCAU42OOQXLDOFU6B3BNOQYRVT46JY5KURAMHRC
#\\\|6D4KOD6TQMFUY36HAJWLQJCLMBWI3NA6ZTDBPZMLTC7CBJTRC43 \ / AMOS7 \ YOURUM ::
#\[7]X5PLSQ27SK2KHLGDONYHNB6GNMWHPWTMWXLM4UF2T2EJFOWU5ACY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
