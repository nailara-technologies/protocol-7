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

## much later : static regions regenerated

static parts of a picture are found in advance and replaced by regenerations, at
least psychedelic in style.
- detection : regions that barely change over time, rectangular, on screen long enough
  -- channel logos, lower-third banners, chart and slide frames, held still images.
  pixel variance over time, the frame difference of the base layer gives most of it.
- meaning first : a graph or slide is read before [ ocr or a vision model ], so the
  regeneration carries its content instead of only covering it.
- rendered ahead of play through invoke, mapped onto the region while playing. time is
  no problem, a file can be prepared long before it is watched.
- acceleration : logos, banners and frames repeat per channel. after the first episodes
  most regions come from a per-channel cache, only new slides and graphs cost gpu time.
  a channel's style seed keeps them consistent.
- fair to the creators : what they put in [ the meaning of a slide, a thumbnail's
  composition, a logo's idea ] survives, only the surface style changes. closer to a
  translation than a replacement.
- thumbnails : designed as reference images [ often generated already ], they arrive
  with every list entry. acquire prepares restyled ones while it marks new entries.
  the extraction is ranged : composition and subject kept, the palette moved to the
  owner's color seed, the detail level chosen.

## time to prepare, never hiding

- preparing, analyzing, translating may take its time.
- but an entry is never held back silently : what exists shows at once in the ticker
  line and the lists, marked as preparing. otherwise the owner breaks out of the
  managed channels to search elsewhere, and the whole point is lost.
- the time gained is used : with transcripts, chapters and detections ready, entries
  are prioritized, and whole categories the owner does not want are skipped
  [ listed as skipped, one step away, never deleted ]. that saves hours a day.

## the impatient side : watching it prepare, cancelling early

- a preparing entry can be opened at once : the transcript is read along in real time
  as it is produced, in the owner's style [ the restyling applies to the text too ].
- the owner sees the trigger phrases that say this episode does not fit tonight's mood
  and cancels : the item and its preparation stop, the gpu \ cpu share goes straight to
  the next item or to anything else waiting.
- cancelled is not lost : the transcription can complete later, deferred, at the
  lowest priority, for catching up, statistics, and the detection markers.
- learning from it : a cancel is a label. the chain from the starting pattern to the
  undesirable impact [ which phrases, how early, how sure ] trains the detection, so
  the next such episode is ranked down or flagged before anyone has to read it.
- the cancel reason can be one word or none at all : the moment of cancelling and
  what was on screen right before it already say a lot.



## ready in time, never a hermit : the weekend summary

- prediction serves the owner's own judgement : the remedy [ skip, mask, repair,
  read-aloud ] is ready the moment a known exhausting or uncreative pattern starts,
  offered at once, never decided over the owner's head.
- being shielded from a delivery is not being cut off from its content : the zenki
  still read every transcript, also of what was skipped, cancelled or never opened.
- a summary for the weekend, equal to or better than the scanned material : the
  substance without the noise, so skipping never leaves the owner less informed.
- closely contextualized : every point linked to its episode, minute and chapter,
  any claim one step from its source.
- depth on demand : one line per show by default, opening as far as wanted or
  needed, down to the full transcript.
- its default name : `deduplicated` [ harmony TRUE ] -- "deduplicated, week 50".
  built by the dedup tree over the week's transcripts
  [ `data/md/documentation/reference-tree-architecture.md` ] : the same claim made in
  several shows merges into one node, its reference count and all sources kept, and
  points are ranked by proximity to the semantic core [ the rotating TRUTH \ LOVE \
  AWARENESS triangle ] -- accurate, clear, honest content rises, repetition and noise
  sink. the week's transcripts are the entropy, the summary is what converged.

## guest tracking : following loved guests to their own channels

- guests are named in titles, descriptions and transcripts ; the dedup tree keeps
  each guest as a node across shows and channels.
- the owner's reactions say who is loved [ watched through, replayed, no skips, a
  kept boost ] -- never a single signal.
- the guest's channels usually come with the episode : linked in the description,
  said aloud near the end [ "you can find me at .." ] -- read from both, no search
  needed in most cases.
- a loved guest's own channel is found and offered as a new scan list entry, with
  the episodes that led there : offered, never added silently.

## episodes in the 3d field grid

- each channel holds one pixel on the grid's plane, its episodes stack downward
  beneath it, going back in time : the plane is now, depth is history.
- a column's density shows a channel's rhythm, gaps show pauses, a new episode
  appears at the surface and pushes the column down.
- dedup-tree links between episodes [ the same topic, a shared guest ] can run as
  lines between columns at their depths.
- the node-scale character matrix of the grid [ 5x7 glyphs of node groups, the one
  showing addresses in the v17 test, see SPACE-FLIGHT-AND-LAYERED-SCENES.md ] names
  what is selected and its parameters, like
  the display of a media player appliance : values are often long [ titles, guests ]
  and many [ channel, episode, chapter, mode, receding side ], but mostly known -- so
  known ones show short [ the channel label, `plugskip`, a chapter number ], long ones
  scroll once, and several values take turns in the same field.

## live masking : no future data, replace in kind

the mode is named [plugskip] [ harmony TRUE, also bracketed ] : skipping where future
data exists [ prepared files, transcripts, chapters ], masking where it does not
[ live streams ], one switch per channel.

sub-mode `skip housekeeping` : a show's own announcements and admin parts -- events,
memberships, listener boosts read out, sponsors, the start and end routines. with
chapters it needs no detection [ jupiter broadcasting names them : `Boosts`,
`Sponsors` ], without chapters the transcript finds them [ "before we get started",
"membership", "upcoming events" ]. a separate switch from plug skipping, per channel :
some housekeeping is worth hearing.
boosts decide per boost, not per chapter : a plain thank-you is skipped, one that
sparks a technical or feature discussion is kept -- and marked as a candidate for the
wish list [ the "it would be cool if somebody .." moments ].
soundboard noises go even inside kept parts, above all between boosts : jingles,
airhorns, sound effects -- short loud non-speech bursts, found by the same speech \
music detection as live masking. cut from files, ducked to near silence live.
game sounds are another filter target : a stream that starts as the show and turns
into gaming [ a world of warcraft session after the podcast part ] -- music, effects,
game voices, with only occasional real talk between. the transition is found once
[ game audio takes over, speech turns into short reactions ], the show part kept as
the episode, the gaming part marked as its own segment : skipped or kept per channel,
the few talk segments inside it found by the transcript and offered on their own.
a removed stretch has three treatments, chosen per channel : silenced, replaced
[ psytrance, or another chosen background ], or compacted -- 20 minutes of game audio
with nobody speaking do not have to become 20 minutes of silence, the talk around
them simply moves closer together.

related, not a template : the radio zenka's `radio.filter.jingle` detects jingles by
title metadata [ icy titles ] -- clunky, titles change late or not at all. metadata
stays a cheap hint, the cut itself comes from the audio.

marked on a tile like `reenc-msg` [ transparent window, bold text with a shadow,
cairo, one per mpv instance ] in its own color : turquoise [ about 0, 0.85, 0.8 ],
apart from the violet-blue of the re-encode tile, never grey. the text carries the
state : `[plugskip]` watching, `[plugskip] masking` while a stretch is replaced,
`[plugskip] skipped 3` for a file.
the tile is also the control : a click toggles plugskip for that player, a second
kind of click [ another button or a hold ] opens the overview -- what was skipped or
masked, with times, each part one step away to play anyway. off, it stays as a faint
tile to switch it back on.

in a live stream nothing can be skipped ahead, so unwanted stretches are masked while
they run : the time passes, filled with a high quality alternative.
- music played in the stream : replaced in kind, by psytrance or ambient [ the own
  sources, house-mixes and the local library ], crossfaded in and out on the beat.
- commercials and plugs : the picture and sound replaced by calm nature or space
  scenes with ambient sound, until the show returns.
- detection in real time : speech versus music from the audio [ next to the call
  analysis ], commercials from loudness jumps, black frames, the channel logo
  disappearing, known ad fingerprints learned from earlier masks.
- selective channels : audio and video masked separately -- music under a talking
  host only on the audio channel, a picture-only ad only on the video channel.
- coherent : the alternative stays related to the show's category [ space scenes for
  a space show ], so the whole still reads as one composition.
- return : as soon as the show is back, crossfade back. what was masked stays one
  step away [ the recording, the transcript of that stretch ], never lost.

## examples

- kitten rescue streams : several cameras, pick the one with kittens in view and moving,
  or calling.
- a space station stream : earth lit and in view versus a dark or blank frame.
- a beach webcam : sea and sky framed, piers and passers-by eased out of view.
- podcast \ mix feeds : new episodes only, through media.feed.

## notifications : ticker now, menu later

- ticker [ planned with the step 5 follow-up ] : one persistent status line under the
  key `acquire` [ `ticker.status-set` \ `status-clear` ] -- what is new per channel and
  what waits for content, rewritten on change, cleared when nothing is pending. a
  channel's errors only when it keeps failing.
- later, with a playlist sub-menu : the protocol-7-menu zenka acts on it -- launch a new
  item directly, open a channel's list, snooze media notifications [ all, or one
  channel ] for a while.

## open

- placing the plugskip tile : never placed by hand. the tile takes coordinates that
  already exist : saved ones through `window.place.coords` with `saved-only=1`
  [ instant, never the placement ui ], for a foreign player [ a browser, another mpv ]
  its current window geometry read from x11, default coordinates as the fallback.
  the tile zenka may not know such a window yet : later it recognizes windows by
  category [ a player, a browser ] and creates their tiles automatically.

- where frames are sampled : mpv screenshots of a hidden instance, or ffmpeg on the
  stream address directly [ lighter, no player ].
- how a selection reaches the user : switch a playing mpv, a notification, or a list.

#,,..,..,,.,,,,,,,,.,,,..,.,.,.,.,...,,.,,,,.,..,,...,...,,..,.,,,...,.,,,.,,,
#3HFB7SYFEKGY7MSE3GXHBXW4S462I5OH3OWVLC7YKIEPANEICIWPO63IZEH7MVPXXND7TMAYJK5LA
#\\\|63Q24654OFDQKAYZKHP4JOZCVJQ5L27PQKBYO4FF3GI52USSK2U \ / AMOS7 \ YOURUM ::
#\[7]NBIXLQV72A7BDYVQIE2ZJQMLR5M52AX2T33QIRS6ZEJMP5O2OECI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
