# mpv : a walking cat as the progress line

notes of 2026-12-11, owner and claude. PROPOSED, nothing built yet. the cat comes from
the El Gato video loop [ todo AIW : extract El Gato frames from YouTube 4K,
translucent P7 upgrade ] -- this is where those frames go, translucent, so the
picture behind the cat stays visible.

## the picture

a small cat walks along the bottom of the mpv picture while a file plays. its place
along the bottom is the progress : it reaches the right edge the moment the file ends.

- frames : the El Gato loop exported [ todo AIW ], the cat's shape completed into one clean walk
  cycle [ 8 - 12 frames ], kept as a small sprite strip.
- parallax : the cat makes more steps than it advances, a slow drift on a treadmill.
  a ground and one or two background layers scroll at different speeds and take the
  extra motion, so it reads as walking, not sliding.
- drawn by mpv itself : `overlay-add` with bgra frames or the lua osd, small, at the
  bottom, near free in cost.

## pace

- position = `time-pos / duration` : exact, also after a seek [ the cat then trots to
  its new place on a short curve, never jumps ].
- steps follow the music : a tempo estimate from the audio [ next to the call \ meow
  analysis, audio.analyze.* ], once per file is usually enough for a mix. one step per
  beat or per two beats, whichever looks calmer at that tempo. no beat found : a calm
  default pace.

## live streams : no known end

- the expected length comes from known averages : per channel and show [ an episode
  of a podcast, a mix set, a live show of that channel ], learned from earlier plays
  and from feed durations [ the .md `Duration` lines, feed enclosure lengths ].
- the cat walks at the pace of that expected length. as it nears the expected end it
  slows down on a curve, non-linearly, so it never reaches the edge while the stream
  still runs : the last stretch gets longer the closer it comes.
- a stream that runs much longer than expected : the cat keeps creeping, the curve
  stays asymptotic, it never stops dead.
- when the stream ends : the cat finishes its last steps to the edge.

## open

- the walk cycle from the El Gato loop : how many usable frames the export gives.
- whether the background layers come from the video itself [ a strip of its own
  picture ] or are drawn.

#,,,,,,,.,,,.,,..,,,,,.,,,,..,...,,..,,.,,,.,,..,,...,...,.,,,,,.,...,,..,.,,,
#34WRNLN4BOJPSWB6VJYKLERZMVAP6GPNIJH5NEHPSM5TQFIKBPYCMIY4SKQRBK7VEKOQHW2JAAOXI
#\\\|EG6IVWLXG6GD4FZOT74RTYCBAQU6OZHLNF4CJU7CJPKENIX2RO6 \ / AMOS7 \ YOURUM ::
#\[7]JTXKWMGV7ZSZXCWUUAMHZDDNKHRW3V6NYLDBUJMBBEBDIC7UBCBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
