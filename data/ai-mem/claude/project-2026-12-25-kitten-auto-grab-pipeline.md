---
name: kitten-auto-grab-pipeline
description: Taeki vision 2026-12-25 : activity + quality aware auto-grab from kitten streams, cat crops, vision prefilter, style transfer template, auto best-of before human review
metadata:
  type: project
---

name : rescue-kittens [ Taeki, passes is-true + harmony ] -- the kittens rescued from live streams into our style.

Taeki 2026-12-25 evening, after brief 78 [ mpv grab sessions ] was dispatched :

pipeline, every stage automatic before any human review :
1. grab : harmonic time jitter [ base.interval.next ], activity aware -- grab more when the cats move
2. compare cat rects between grabs [ opencv.detect cats, yolo ] : skip near-duplicates, keep new poses
3. cat-only crop [ planned earlier : room-only parts dropped, opencv.face.crop-box style ]
4. sort by sharpness, prefilter the best by vision models [ lm-vision ]
5. a reliable extraction prompt template moves the kittens into our style [ style.blacklight-goa-trance, see [[prompt-template-trees]] ]
6. keep the best renders automatically [ the existing image scoring \ auto-select, as avatar g11 ] -- only then a human looks

sources [ live frames are new : no reverse image search match anywhere, unlike found images ] : live streams [ tinykittens-like channels ] + Taeki's many gigabytes of recorded earlier kittens.

**Why:** a stream gives endless real poses, the pipeline turns them into style material without hand-picking.
**How to apply:** brief 78 = grab sessions only. next briefs in order : cat crop + rect compare, sharpness + vision prefilter, extraction template + auto best-of. draft at data/scratchpad/ready-tasks/79-kitten-auto-grab-pipeline.md

## animation from the old grabs [ Taeki 2026-12-26 : an entire feature area ]
- the old grabs are mpv bursts at ~6 fps [ zenki.scr/00100 : 4653 frames from 2022-12-25 21:47, mpv-shotNNNN in order ] : many sequences can be animated
- stages : cut runs at time gaps + find motion runs with the select cat rects ; style transfer per sequence with fixed seed \ template rev \ previous frame as reference [ flicker is the hard part, see wan-video-frame-selection-design ] ; interpolate or keep a stylized low frame rate
- the grass foam baskets of the old generations : a size scale per litter, frame order gives a growth curve [ series idea : the same kittens weeks older ]
- Taeki : the frame rate is variable, also inside bursts. two intents : bursts to raise the chance of one sharp frame from interesting activity [ pick the sharpest, never animate ], and sequences taken on purpose for a later animation. timing from the file mtimes [ 1 s resolution + shot order ], never an assumed fps. a steady cadence over a longer run hints the animation intent, Taeki decides in review
- Taeki memories 2026-12-26, wanted moments for animation \ renders : the grey newborns so tiny that the mother licked them into place, a kitten rolling backflips pushed by her tongue ; the tiny ears moving in sync while nursing and swallowing [ audible over the water pump noise ]. renders of newborns must keep them newborn [ task.kitten-extract d372a51bab turned them older ]
- Taeki : one grey kitten [ likely the fluffiest ] opened its eyes a week after its siblings, then became the wildest at once : a character arc for a series [ follow one kitten across weeks by fur pattern, its eyes lighting up the first time ]

#,,.,,,.,,,.,,...,,,.,,,.,,,,,,,.,.,.,.,,,,..,..,,...,...,,..,,,,,,.,,,,.,..,,
#MA6PZ4XWFVW74V76TZFXPEKETLQCNE77TKZFQLMUV4LTJW3RN5MLFFM2IKNW2PVORDXXKVBSUW36W
#\\\|5SHCHTC3GTVRDLP6AKYZEGP36FETQ5Z6CHX7NVSRB72PE26MB7E \ / AMOS7 \ YOURUM ::
#\[7]SCIG6YLBPWKZ3LVH3YG32K3R5DPF7S7IRNIR7VR4CJQPMXGJJMCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
