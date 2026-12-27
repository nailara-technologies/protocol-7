---
name: kitten-relight-renders
description: 2026-12-27 kitten style transfer state : invoke v7, qwen 2.1, 24 steps cfg 6 [ turbo too soft ], template kitten.relight-goa, prompt additions make it worse
metadata:
  type: project
---

- invoke v7 [ invoke.ai 7.0 beta 3 ] at 127.0.0.1:4707, qwen-image 2.1 GGUF. best : 24 steps, cfg 6, negative
  "bad anatomy, redundant bodyparts" [ job 17745, image 5f53fd95-7e2a-401c-acad-f0a7b5eb672c.png, ~7 min ].
  turbo [ lora chatrlabs-omni-turbo-8step, 8 steps cfg 1 neg ' ' ] : soft, hazy, only 40 % faster -> not for kittens
- template data/prompt-templates/kitten.relight-goa.prompt [ layout = labelled : new key in
  prompt-template.parse \ resolve, UNSIGNED, tests 82 ok ] = Taeki's field kittens prompt exactly
- batch ready [ dry run ok ] : p7c invoke-web.batch "5f53fd95-7e2a-401c-acad-f0a7b5eb672c.png
  prompt_template=kitten.relight-goa@<rev> ref_image=/var/protocol-7/invoke-web/refs-kittens/ref-33P6HMNYB2YNQ2Y-1.png,..-0.png
  seed=225885992" [ harmonic seed via is_true ; refs : black inset inpainted, -1 = sitting tabby, the main one ]
- Taeki's prompt tests 17746-17748 : "nebula reflected in their eyes" -> lamp eyes, no pupils ; "lit by a blacklight
  sun" -> flat uniform violet, fur detail lost ; "without masking" did not help. the plain prompt [ 17745 ] is best.
  pending : "under the glowing darkness of a blacklight sun", and positive eye wording "natural iris and pupil,
  faint nebula reflected on the surface" + negative "glowing eyes"
- next : seed generator by chain depth of follow-up assertions [ Taeki's definition needed ], see [[speech-announcement-order]]
- Taeki's technique : intense pass first [ nebula eyes, sun ], then use its result as ref_image with the plain
  prompt -- the excess normalizes over iterations, the glow embeds while fading [ "light up first, then embed" ].
  feature idea : invoke-web.batch chain=<template,..> feeding each result into the next pass. the dark lamp-eye
  renders are wanted too : a separate kitten.night-gaze template
- RESULT 17755 : template kitten.relight-goa-eyes@Z4K4IOQ [ plain base + violet rim light + "natural green-amber
  eyes with detailed iris pattern and round pupils" + "small violet nebula catchlight at the edge of each eye" ],
  negative "bad anatomy, redundant bodyparts, glowing eyes, solid glowing irises, flat lighting", seed 225885992.
  levers : name iris colour \ pattern positively, keep "glowing eyes" negative, no sun \ darkness words, catchlight.
  invoke-web.batch got negative= and to_board= [ unsigned, to_board untested ] ; source must still be in session_queue
- 2026-12-27 later : square + singular template kitten.relight-goa-single [ width= height= batch options ] keeps the
  real kitten ; references decide the room [ negative barely helps ] ; matte cut-outs render as stickers [ need
  soft edge + ground ]. opencv.grab-matte \ opencv.matte [ briefs 99 \ 99b, BiRefNet lite, ~6.9 GB rss cpu,
  UNSIGNED with 98 ] -- the first matte test pushed memory critical next to invoke [ network restarted ].
  qwen alpha isolation works [ job 17767, real rgba, removes neighbours, completes hidden legs ] : template
  isolate.alpha [ var.subject ]. archive idea : lossless video per scene segment, measure on t88sample first
- seed rule [ Taeki 2026-12-27, job 17773 crunch ] : a new seed only when a pass takes a render of the SAME seed at the
  same scale \ position as reference [ noise locks onto its own structures, hdr crunch ]. same seed in parallel over
  unrelated references, or over a rescaled \ recropped render, is fine [ keeps family resemblance across zoom scales ].
- template tree live : style.goa-blacklight [ parent ] , style.holographic [ glue, include ] , kitten.relight ->
  kitten.relight.single , scene.holographic-room \ -inside [ \ .festival ] . batch can not override template vars yet.

#,,,.,...,...,,,.,,.,,,,.,...,.,,,...,.,,,,..,..,,...,...,..,,,,.,,.,,,,,,,.,,
#DKENH5XRHCGRB7YPUU3G7BHU2XJANS4VK6IRAWZGBP2R6F5ERZP4W3UE4HQ2SLBMBMFX32S4CXMBW
#\\\|NVREZXUXUTOVBTDMZE5LQ6RTMXIDIGBLWH7EQAU7SUOKDHUNDSY \ / AMOS7 \ YOURUM ::
#\[7]WCSHCJAZE3AYIEB76GKYJ55WYDBW5K7MI7TX7LIDHFJZVNTYJABA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
