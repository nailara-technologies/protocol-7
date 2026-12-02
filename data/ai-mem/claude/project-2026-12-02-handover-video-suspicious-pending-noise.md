---
name: session-handover-video-suspicious-pending-noise
description: 2026-12-02 : video renders no longer 'suspicious' [ 8b08b611e9 ], models pending lines throttled [ d314edd5da ] ; both pushed, NOT seen live -- test after the 7d reset
metadata:
  type: project
---

continues [[session-handover-claim-slot-lease-on-demand]] [ its live handover check still open ].

- invoke-web : decode match was l2i only ; video graphs decode via wan_l2v \
  ltx2_latents_to_video \ minimax_h3_latents_to_video -> every video logged
  'render suspicious' at level 0. now (?:l2[iv]|latents_to_video)$ in
  parse_output_line + handler.stats_record. invoke-web reloaded ; expect
  'render done' at level 1 on the next video
- models : 'claim capacity reached' [ per task ] and 'gpu lease held by ..
  no fresh matching cpu backend' [ per holder ] at level 1 once per 13 min,
  repeats level 2 [ <models.task.pending_said> ]
- the owner blocked noisy zenki [ jobsite tasks waiting during long renders ]
  from restarting ; they load the fix when unblocked. test both after the
  7d reset
- invokeai sources : ~/miniconda3/envs/invokeai-v7/lib/python3.12/site-packages/invokeai
  [ never find \/ : it hangs ]

#,,,.,...,,,,,,,.,,,.,,,,,...,,..,,,.,.,,,,..,..,,...,...,,,.,,,.,,..,.,,,,,.,
#3SGUYCQUJTDYV3CBR2UIOCATKIW6FJ5YYNXUMFXDRXHI5HQZJGNRDK4ETKD3JK3BAY4QG4WR7UM4C
#\\\|277FVEL2C45ZTQUZUULY7PDY43II2H3VDN4VBM7MUWRTNC4DKA7 \ / AMOS7 \ YOURUM ::
#\[7]FQMDBWZBEDWMYUNLM3OGND7WNKPGXXBZQVEYWMEEVR4ITGUZOGCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
