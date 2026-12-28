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
- next group [ loves_it, with ref-search round 2 ] : lm-vision.handler.http_analyze loves score is a constant
  [ checksum length checks, always 13 + 1.13 bonus + X-Loves-It header ] -- remove it, then wire the real score from
  the loves_it tree [ embedding nearness, origin chain ]. loves_it tree = the parent layer that remains when funnel
  data is cleared [ LOVES_IT_RESOURCE_ALLOCATION.md ] ; like=loves:<branch> as search steering.
- STATE 2026-12-28 : committed dfddec418f [ opencv inset \ matte ], 7926f9468c [ invoke chain, templates ], 080fe515b3
  [ ai-mem ]. brief 101 ref-search [ UNSIGNED, uncommitted ] live-fixed by me : publish_interest slice precedence,
  openverse 20 per page + paging timer [ handler.page_timer, interval ref-search-provider 2.1 x1.2 cap 8 ], keep
  partial on 429, python.ensure must run <[ref-search.python.source]> first ; /var/protocol-7/ref-search chgrp
  protocol-7 2775. live query running [ task b8lsm3up5 ]. then sign ref-search. running : 5 yandex kitten chains
  [ yx-1..5 in refs-kittens, task b095rmgdl ], grab 33qnlrosa6yn6ja. round 2 list : loves_it pools, best-5 columns
  [ VISUAL-INPUT-PIPELINE-AND-LIVING-TEMPLATES.md ~438 ], forwarding to category pools, user-mode browser provider,
  lm-vision constant loves score removal, ref-search should use check-zenka-paths.

#,,,.,.,.,.,.,,.,,...,.,.,...,...,...,,..,,..,..,,...,...,.,.,..,,,.,,...,,..,
#6N6UE774RKBMIZIH6FVU63WOYHP55RRFGRB5G2VMPEFGCJJUX2FMEQCWBPD7LVLDNFVRWEBAFBUHS
#\\\|ZTLYJHHHM74OT54BWB2JMYSDXDG2BPYRCVZDNJMW6AE3TTOMGEI \ / AMOS7 \ YOURUM ::
#\[7]72POO5D4Q4X5A5I6QSL3PT76J6P5WMNLQKW7YXNOF7PX547V4UCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
- EXAMPLES 2026-12-28 : /var/protocol-7/invoke-web/examples/ [ grid-floor, blacklight-settle, neutral-masters, README.txt ].
  findings : settle without blacklight returns to golden daylight [ neutral masters ] ; "uv as only light source" underexposes
  scenes with nothing fluorescent ; a near-black reference with a bright cut-out is developed as a NEGATIVE [ inverted, blue ->
  amber \ yellow ] ; hard cut-outs on flat ground render as segmentation masks ; fix = soft edge, palette-tinted subject, mid
  brightness, explicit "not inverted". the model rebuilt the node-cloud geometry from a dark grid screenshot [ 17806 ].
  attribute doses follow the gap, mechanism attributes [ blacklight ] = integration frame + drift protection.
- STATE 2026-12-28 late morning : committed + pushed 8eab9a8a85 [ ref-search live ] and 1dbe6ca223 [ ownership restore,
  term-replace whole words ]. UNCOMMITTED, to sign : invoke-web.handler.follow_check [ colour strip, no-rows keeps all ],
  invoke-web.follow.push [ level-1 pushed \ no-images lines ], invoke-web.handler.render_check + invoke-web.render.report
  [ TRACE lines "render check starts" \ "render report : <result>" -- REMOVE before signing ], bin/p7-view [ alarm 47 ],
  new prompt templates kitten.relight.settle \ settle-blacklight \ settle-grid [ unsigned, committed as templates ], this note.
  invoke-web had NOT reported a render since 17778 [ old compiled report ] : restart 2026-12-28 fixed it, follow pushes now.
  open : follow_check still reads no rows from "list sessions" [ log the raw reply once ] ; viewer cold start slow while
  invoke renders ; batch needs ref_image2 + a two-reference base [ taeki runs one 2-ref job in the ui, then base-save ] ;
  invoke-web.wait command ; exposure check between chain passes.
- PROMPT FINDINGS : short descriptive sentence beats labelled sections [ taeki : "a deeply blue and violet blacklight
  hyperspace grid with a protocol-7 network kitten as a native inhabitant visiting." ] ; colour named first anchors the hue,
  monochrome refs drift hue [ red, yellow, green ] under long templates ; never name what to avoid in the positive ;
  "ambience" = air haze ; dose words measured on one seed [ 17818..17822 : none 9.3, immersive 11.1, perfectly 12.6,
  harmonically 17.1 brightness ; "psychedelically balanced" removed the kitten ] ; "feline visitor" = neutral temperament ;
  negative names only the bad variant [ "glowing eyes" not "catchlights" ]. stage plate examples/stage/grid-stage-dark-17816.
  best : kitten-playing-node-17826 [ node as only light source ]. ideas : attribute sliders \ equalizer from measured
  wording ladders, model overlays per model, template gallery = regression tests, state only valid with its process.

#,,,,,..,,..,,..,,.,.,,..,..,,.,,,.,,,,,.,,.,,..,,...,.,.,..,,,..,,,.,,,,,,.,,
#3XOT6SJ6FJN6XCPWSKJHKHCRYJ5EJKSAFHVNQ6OZ6DGXQPKGJFU75NFPBYGG2MMUS2WRLWE4F4XLO
#\\\|KAFOV5MSGCRR5FTAPEPF4AVSJXP3XLEL5R6RM3ZKKPVSQFIX3L5 \ / AMOS7 \ YOURUM ::
#\[7]U4IGE2CTA5WU3EM2YXSAILCIRGLASMCBHJXM2ROYGP27PWM43QDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
- TWO REFERENCES 2026-12-28 : base grid-kitten-base [ taeki's 2-ref ui job 17827, 24 steps ], batch ref_image2=<path>
  fills slot 2 [ src/invoke-web.batch \ batch.parse, UNCOMMITTED, to sign ]. stage + kitten as separate refs : the grid
  is sharp for the first time [ 17828 ]. floor contact : "paws resting on faint circles of violet light" keeps the kitten
  whole and opaque, "ripples" \ "rings under its paws" gave the light effect priority and a cut-out ref turned translucent
  [ 17830..17832 ]. template kitten.grid-visitor, examples stage/visitor-*. a cut-out reference carries its edge in.
- IDEAS taeki 2026-12-28 : the rings are a platform, orbits from further away -- kitten selection screen on its rings,
  rings contract and the kitten becomes a blacklight sphere [ and back ] : the transition between kitten and node,
  the same object at two scales. blacklight sphere as ui focus [ installer row focus ], the kitten kicks it back to a
  missing field, a second kitten watches = online help, murmurs and opens references, then calls the elf.
  "a kitten helped me" = "an elf helped me". the visual state is the network's memory : logic present as visible.
- RINGS AS STATE CHANNEL [ taeki 2026-12-28 ] : the kitten on its circles reads as a magician casting them. rings carry far
  richer zenka state than ears \ eyes : ring count, radius, rotation speed \ direction, glyphs on the rings, gaps, pulse
  rhythm, hue. the kitten stays the identity, the rings its current state -- the same rings around the node sphere at
  other scales. taeki tries the video model on "animate the ring" later ; the precise version is povray \ opengl, each
  ring parameter driven by a real state value [ intentional, not generated ].
- FOLLOW CHECK REMOVED 2026-12-28 : it compared invoke-web's local session id with cube usids, never matched. a gone
  viewer : cube closes the stream, the next push fails, follow.push drops it. reload rule : bare <zenka>.reload,
  `reload source` keeps the old code running [ the stuck render report this morning ].

#,,,,,.,.,,..,,..,,.,,.,.,..,,,,.,,,,,...,,,,,..,,...,...,...,,,.,...,,..,,,,,
#RBNHKLD75VALPZNHTCLPCN65PU6QD67VGBF3Q4AMLD7OT55STURMG5TPVEEW656CKO34ZYC6OFRF6
#\\\|Y4MVGYPEACSIDQZDD6K26VNPB2VVDS4YPLSYNX5PUKOWWWTQFPK \ / AMOS7 \ YOURUM ::
#\[7]CRG3XCTGPSV2DYGTDHNG2EET526I27JH2I2ELAZYDQGNHVWSAMCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
