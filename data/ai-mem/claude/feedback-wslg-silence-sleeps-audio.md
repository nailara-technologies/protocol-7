---
name: wslg-silence-sleeps-audio
description: wslg audio treats faint noise as silence and lets the channel sleep -- clipped first syllables ; a 13 Hz keepalive tone keeps it awake, inaudible
metadata:
  type: feedback
---

2026-12-27 : tts starts were clipped by ~0.3-0.5 s on every phrase, also on an open held stream.
the idle filler was white noise at +-40 [ about -58 dB ] : wslg took it as silence, slept, ramped up
on speech. +-300 noise kept it awake but was audible. fix : a 13 Hz sine at level 300
[ tts.cfg.player.keepalive_hz \ tts.cfg.player.noise ] -- clean starts, inaudible [ Taeki confirmed ].

also : the idle feed must keep a bounded lead over the wall clock [ tts.cfg.player.ahead_ms = 400 ],
unbounded noise piled up in mpv's input cache and delayed phrases by 45 s. turning mpv's cache off was
NOT the fix [ it did not help the clipping ].

**Why:** a long trial series by ear, three wrong theories [ mpv fade, reopen, cache ] before the measurement.
**How to apply:** any wslg audio output kept open between sounds : feed an inaudible low tone, not faint noise.

#,,,.,,,,,,,,,.,,,,.,,,.,,,..,..,,..,,.,,,...,..,,...,...,..,,,,,,.,,,..,,,..,
#GUCM5VGFGR2F5L2G2N3ZNGXOR4NINJMUSMPG3IFIP7ZLSPAZVX3KJEGICOEN6STPPFGFTPUUP3PAA
#\\\|IAVNHCDIDNUMZ66JNAXXONHNPFKPB4C7G5MHBSHHGHZDWDVG2YU \ / AMOS7 \ YOURUM ::
#\[7]42TCDD4TTMZSZXCWEBURNHTLKWMLXNB5KNA5HBA5RSSY5CRNHECI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
