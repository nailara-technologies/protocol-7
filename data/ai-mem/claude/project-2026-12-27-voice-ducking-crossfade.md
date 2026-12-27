---
name: voice-ducking-crossfade
description: Taeki idea 2026-12-27 : default media handover -- duck the playing mix, the voice announces the next item, slow fade-out overlapping the new media
metadata:
  type: project
---

default behaviour for announcing the next media item [ Taeki 2026-12-27 ] :
1. a playing stream [ e.g. a psytrance mix in the mpv zenka ] fades DOWN some percent [ not mute ] so the voice is clear
2. the elf voice announces what it found and what plays next [ tts ]
3. when the voice has really ended [ brief 96 : mpv position feedback, exact -wait ], the mix fades out on a slow curve
4. the new media starts near the end of that fade, a slight overlap [ a crossfade ]

notes : mpv zenka already has fade [ mpv.cmd.fade, mpv.audio.fade_speed ] ; equal-power curves for the overlap ;
later beat-aware : psytrance phrases [ 16 \ 32 bars ] as the crossfade points.
**How to apply:** a handover command joining mpv fade + tts + the next play, after brief 96 lands.
see [[character-zenka-idea]], [[voice-test-phrase]].

Taeki additions : the same rules decide every handover, by how each item ends and starts [ a track's outro \ intro,
a movie, a podcast episode ]. channel presets per podcast \ channel say whether to skip its intro music or fade
into it. ties to the channels \ acquire episode work [ [[channel-backlog-walk]] ].
- the handover is planned before it starts : the next item's opening audio [ and the current one's tail ] is fetched
  and analysed first -- no fade begins before the plan exists [ Taeki ]. prefetch it during the current item.

#,,,.,,.,,.,.,,,.,..,,...,.,,,.,.,,,.,,..,,,.,..,,...,...,.,,,..,,...,..,,,.,,
#DFIMFYP2NNQGHOQWJTXCIGPEIBKLLWPEMJUHGZCGTBHNTA4E6O23RGZ74P67F56V7EUW2YWALGR6M
#\\\|F55QWOPOUNHVBYD6IMSZBAHGEUCM4O5KM5JMN2OU2IL7DKWCR6L \ / AMOS7 \ YOURUM ::
#\[7]2HI6YX32OAQR7KHLQBRBH5UHBSTDULZ67IIQFAO2PAIRHEQY46BI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
