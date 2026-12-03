# video face tracks : per-face clips and best-frame review

input : a video. output : one clip per face track [ mode A ] or the best
frames of each track into a vote session [ mode B ].

## shared core : tracks

1. frames via the ffmpeg zenka [ every frame, or every n-th with the boxes
   interpolated between ]
2. opencv face detection per frame [ yunet ]
3. tracks : link detections frame to frame by box overlap, the sface
   identity as a check [ opencv.face.cosine_limit, as the ring ] ; a gap of
   a few frames bridges [ blink, turned head ]
4. a track record per face : source checksum, frame range, boxes per frame,
   identity embedding reference [ native p7 record, no json ]

## mode A : one video per track

- crop box : aspect ratio of the LARGEST rect of the track, fixed output
  size ; the centre follows the face, eased [ no jitter ]
- `:full:` [ or full=1 ] : every frame of the source, no sampling, no interpolation --
  for short videos where all frames are wanted ; default : every n-th
  frame for detection, the clip itself always keeps every source frame
- the clip record names source, frame range, identity : clips can enter the
  render trees as layers [ contextual-background-continuation.md ]

## mode B : best frames into the vote queue

- per frame score : sharpness [ blur metric ], face size, detection
  confidence, frontal pose from the yunet landmarks
- top N per track, spread over the sequence [ no neighbour frames ]
- a viewer session : PageUp \ PageDown \ Del vote, counted per checksum
  [ image-review-votes-trash.md ] ; weighted random-acquire later prefers
  the voted-up ones

## order

core first, then mode B [ no crop path needed, review at once ], then mode
A. the ffmpeg zenka owns the video side, opencv the detection and tracks.

## rules

- native formats, BMW \ AMOS checksums, timers via base.interval.next
- the batch memory gate applies [ a long video is a batch ]

#,,,.,.,,,,.,,,..,,,.,.,,,..,,...,,,.,,,,,..,,..,,...,...,,,.,.,,,,..,,,.,,,.,
#4LVDAZUG6URWNPUPOPZISGSYNIP2RSZOIXU5ALAWORVSNOJRUBH2ZNB5YF6NADBMQ35SYF4AAQ4S4
#\\\|AKFU65WA4WHGVYX4XDYTY5CZUKMI4FNIIZTIRXAJ43H56XSN6OQ \ / AMOS7 \ YOURUM ::
#\[7]NRSOYEDUJI3OA74CJ3QA25BWN2UD5JLEAI3NQICU4QQPMTZYZSDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
