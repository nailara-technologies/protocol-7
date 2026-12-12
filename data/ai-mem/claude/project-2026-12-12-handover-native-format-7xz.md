---
name: session-handover-native-format-7xz
description: 2026-12-12 late : native format variants + nesting live, transcripts nested and archived as .7xz [ 97 migrated ] ; open list walked backwards next session
metadata:
  type: project
---

state at end of session, 2026-12-12 [ follows [[session-handover-idle-lease-ticker]] ] :

- design note : data/md/design/NATIVE-FORMAT-NESTING-AND-VARIANTS.md -- variants, nesting, title values [ later ], .7xz. read it before any format work.
- ec8e9d358d : base.format.inline-nested.encode options compact_plain, frame_gap, key_sort \ value_sort [ input | length = base.sort | length_desc ], key_align. defaults byte-identical. decode reads key lines without a dot line, left-aligned and '*' keys.
- eec52df363 : transcript files start and end with a newline, one blank line between records [ frame_gap per record doubled it ].
- 3bcd83d6e9 : nesting -- child frames inside a frame [ relative titles, path = parent.child.key ], children option in encode, recursive decode, format.inline-nested.tree [ repeated child name -> array on collision ], index title 'segment : 0001' readable. one extra framed blank before a child group. transcripts = one acquire.transcript frame with segment \ chapter children ; flat form still read.
- 2ed8f60b99 : .7xz = xz [ preset 3 ] + base32 [ 76 col lines ] ; recognized by suffix, else prefix 7U3XUWC2AA. media.transcript.pack \ unpack \ stored \ files ; readers take .7xz then .p7. acquire.transcripts-compress [:apply:] with a 1.3 s budget per call. ALL 97 MIGRATED [ 50.5 MB -> 8.9 MB, 0 conflicts ]. a live read through acquire.transcript-text <id> not yet seen -- check on the next whisper transcript.
- show-access stays as it is : it was only the example for separate key \ value sort directions.
- real transcripts : /var/protocol-7/acquire/transcripts [ protocol-7 only ] ; tests run by the owner as `sudo -u protocol-7 perl - < script` [ stdin, the scratchpad is not readable for that user ].
- untracked cfg/zenki/acquire/deps/src-used/devmod* : written at runtime by devmod, not ours, not committed.
- sonnet via claude_dispatch did all three builds [ ~10 min each ] : spec + review + sign here [[claude-dispatch-sonnet-delegation]].

open, walk BACKWARDS from here [ owner ] :
1. content zenka ids -> native ids [ acquire done ] -- sonnet
2. 6b-2 : window embeddings, then sections + dedup tree, then summaries [ design in the 12-13 handover ]
3. 6b-1c rumble paging -- kimi K3.1 low
4. live checks : idle lease handback timing, whisper.cancel vram release, 3 old failures in test-models-gpu-lease.pl
5. format : title values [ generic default keys vs mapping template, start \ end word choice open ], auto-compacting nest indent, refresh bin/dev/tests/format-inline-nested-test.pl [ still points at modules\ ]

#,,,,,,,.,.,.,.,,,...,.,,,...,...,..,,,..,,,.,..,,...,.,.,.,.,.,.,,.,,,.,,.,.,
#3E2YF3CVIQKTKC37BEO7I7GT74NIACATQJOEZKN7PXHLWJGN5Q3E7J5467BFOTBQANYNESUA2QQSS
#\\\|WYXNKP2QKTWI5GTQ36AAS2EMOM5J7GXTAT7ZQELTKXTGNMO7UEO \ / AMOS7 \ YOURUM ::
#\[7]GSASTQNIOMFH3LS5QXUBBLJVG2VRG2BR3ZMROGESTN4KTBY5VICA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
