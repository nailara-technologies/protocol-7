---
name: character-zenka-idea
description: Taeki idea 2026-12-27 : an elf avatar answers "what are the kittens doing?" -- a character zenka, omnipresent and current while networked
metadata:
  type: project
---

Taeki 2026-12-27, no rush : ask an elf avatar "what are the kittens doing?" and it explains their current state.
needs a concept for a **character zenka** : one character, omnipresent and current across the network.

pieces that exist : grab watch probes every ~13 min [ opencv cats + vision descriptions : pose, faces,
activity, brief 89 ], ranked grabs per session, the elf tts voice [ cpu-female, start preset ], tts avatars,
channels presence \ speech lanes.
missing : the character itself [ persona, memory of recent observations, answer via llm, speak via tts ],
a source subscription model [ the kitten stream as one observed world among others ], one identity across hosts.

**How to apply:** design brief before code ; see [[voice-test-phrase]], [[floor-space-mapping]],
[[transcript-interest-subscriptions-vision]].

Taeki additions 2026-12-27 :
- the same for your own kittens in the next room : dedicated camera \ hardware without thinking twice
- the network becomes state aware and optimizes for their recurring and realtime needs
- silent during normal operation : it only speaks on a change that matters or when asked
- thinks ahead like a person would, but feedback based [ learns what is normal for them, notices the deviation ]
- spoken one-shot requests : "tell me when they awaken" -> the elf notifies reliably, maybe opens the live video
  [ the brief 89 grab watch generalized : a condition instead of a score threshold, an action instead of a capture ]
- the condition check is one assertion : 3 small recent history frames + the current one, in order, to the vision
  model [ lm-vision reference_paths, brief 89 ] -- it sees the change itself, no state tracking of its own needed
- better : ONE composite image, laid out like p7-view -- the current frame large, the earlier frames as a strip of
  small thumbnails in time order [ labelled ]. unambiguous, a single image to assert, works with single-image models
- the composite stays in our style although made for the model : dark base, deep blue \ violet blacklight accents,
  clean labels -- the same image serves the model and Taeki [ see [[no-dull-grey-in-fields]] ]
- Taeki 2026-12-27 : give the models the SAME uis we use [ cubic space, its desktop, p7-view layouts ] -- the layout
  encodes the intelligence [ frame intelligence : the structure steers, balanced and near invisible ], expected to
  work consistently even for smaller models, unlike complex prompt parsing. one surface for model and human, one
  visual grammar learned once [ see topic-network-as-computer.md, frame intelligence ]

#,,,.,,,.,,.,,...,,.,,,..,,.,,,..,,,,,.,,,...,..,,...,...,..,,,,.,...,,.,,,.,,
#VDT7VPEYL36AB7RKC67F7Q4DAEO7PFH6RP62AEGUHDD7GMRJI65ZUGJLB4PSYYH7F7TISQVWFVDI4
#\\\|7WZVS3624BKF2KGTMLV4VQ4BKDUY2YH5TOIUHAI2FHIZLCVPHZL \ / AMOS7 \ YOURUM ::
#\[7]IOX2X5U6YM5YP5PX6GQZRBNX3KY65ZF2U7YF3ADIIQCHGCVUYWBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
