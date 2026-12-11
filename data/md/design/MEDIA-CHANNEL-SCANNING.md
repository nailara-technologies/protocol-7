# media channel scanning : the acquire zenka

notes of 2026-12-11, owner and claude. PROPOSED, nothing built yet. related :
`data/tasks/media-site-plugins.md` [ steps 1 - 4 built ], `FLOW-HOME-MEDIA-AND-MEETING-NETWORK.md`.

## the split

- media plugins answer HOW : a page becomes a stream address [ api, yt-dlp, hidden page,
  .md \ json \ feeds ].
- the acquire zenka answers WHAT IS WORTH IT NOW : it keeps a list of known, validated
  channels, checks them in turns [ channel hopping ], and only acts on what changed.
  acquire is an empty shell today [ AnyEvent, AnyEvent::Curl::Multi ] : taken over.

## base layer : the differential

- lists and feeds : remember the entry ids seen per channel [ the `id` field of the
  media results ]. nothing new = nothing to do. new ids = load only those entries.
- live streams : sample one frame [ and a short audio cut ] per visit, compare with the
  last sample. only enough change goes on to detection.
- a hundred quiet channels cost almost nothing : each visit is one comparison.
- visit rhythm through base.interval.next, per channel : a channel that rarely changes
  is visited less often, one that just changed sooner.

## detection layer : only on the differential

- picture : `opencv.cats-detect` with `record=0` [ detection without a record file ],
  movement from the frame difference itself. further detectors take the same slot.
- sound : `audio.analyze.calls` [ call segments from band energy and quiet gaps, a meow
  sits on a few harmonic peaks ].
- validation : a known channel can be off air, a static slate or a replay. the picture
  itself tells, the stream address cannot.

## later : framing follows the cats

the playing mpv frames the picture on the cats themselves. the detector's boxes
[ `opencv.cats-detect` ] are averaged over the last few samples into one recent cat
rect. mpv's `video-zoom` \ `video-pan-x` \ `video-pan-y` [ `mpv.cmd.zoom` already sets
them ] then move there along a curve, never in a jump :
- eased steps toward the target rect, short at first and slower when close, so
  a cat walking across leads to a calm follow, not a jitter.
- the average and a small dead zone keep one wrong box or a twitch from moving the view.
- no cats for a while : ease back out to the whole picture.
- a manual zoom \ pan by the user wins and pauses following until it is reset.

## later : framing avoids human structures

the same curves, inverted : on a fixed camera [ a beach webcam ] the view eases toward
the most natural part of the picture and away from what people built and from people.
- fixed structures [ piers, buildings, railings, signs ] : marked once per camera,
  since the position never changes -- found by a detector or drawn by hand, kept per
  channel. the avoidance target is computed once and stays stable.
- people : the same yolo model detects them [ coco class person, next to cats ].
  they move, so their boxes go into the same recent average and the view drifts away
  slowly, only as far as the zoom limit allows. if no clean crop exists, it stays.
- slower than cat following : a calm, almost still frame is the point of this mode.
- zooming out is a move too : when an unavoidable object stays in view, the view may
  zoom out to make it smaller in the frame, as long as the wider view brings in no new
  blocked area and the composition holds [ the natural part still fills most of it ].
  each candidate frame is scored : blocked share, size of the largest blocked object,
  natural share -- the view eases toward the best one, in or out.
- both modes share the code : a target area to move to, a weight field to move away
  from, one easing curve.

## examples

- kitten rescue streams : several cameras, pick the one with kittens in view and moving,
  or calling.
- a space station stream : earth lit and in view versus a dark or blank frame.
- a beach webcam : sea and sky framed, piers and passers-by eased out of view.
- podcast \ mix feeds : new episodes only, through media.feed.

## open

- where frames are sampled : mpv screenshots of a hidden instance, or ffmpeg on the
  stream address directly [ lighter, no player ].
- how a selection reaches the user : switch a playing mpv, a notification, or a list.

#,,,,,,..,.,,,,,,,,.,,.,,,...,...,..,,..,,,..,..,,...,...,,,,,.,.,,.,,,.,,.,.,
#HDYLZFGPUJ3H45IRBTUBV5EN3JNLS2VWCRKXL6UBT67BOZV4BX5F4YGWGMD45KH3HCWJKOGFOGHCA
#\\\|AQMN7KYOHPV22IDXV3NUXFWQLSWOD4QZJWVZFP6IU5KP2GBZ4GH \ / AMOS7 \ YOURUM ::
#\[7]43SAL2C7BNENQR7WOTXD3ZZNFKBWWGGCAMFMJKEFQCEI2A4E3CDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
