# ffmpeg : clean reverse of any length

today : `ffmpeg.reverse_clip <video> <output>` = `-vf reverse -an`, x264
crf. holds every frame in ram, drops the audio.

## wanted

- segmented : split at keyframes into short pieces [ a few seconds, by
  memory not by count ], reverse each, concat in reverse order [ concat
  demuxer, no re-encode at the joins ] -- memory flat for any length
- audio reversed too [ areverse per segment ] ; `:no-audio:` drops it
- keep the source frame rate, pixel format, size ; `:lossless:` [ x264
  qp 0 or ffv1 ] for clips that go back into render trees
- short clips [ fit in the memory gate ] : one pass as today
- async as today, progress at level 2, pieces in the zenka var dir,
  removed after the concat ; a failed piece fails the whole run cleanly
- the existing command keeps its name and argument order

## rules

- native formats, BMW \ AMOS checksums, timers via base.interval.next
- format-code -c, a test with a short synthetic clip [ testsrc + sine ] :
  frame order and audio reversed, same frame count, same duration

#,,..,...,,.,,...,,..,,,,,,,,,,,.,,,.,...,,.,,..,,...,...,,..,.,,,..,,,,.,,,.,
#45Z66MXB7VWJ5ER6YK7L64SK3UQDB47AEYUNFWCH6K7ZWHCJWLSMMMHJICFECCA3LVGKTJ6LZXYWQ
#\\\|6HXHFON2GMD6SIUG5V7475UMXBRAVWTUHPAAHQOKRSHVGT7FVQF \ / AMOS7 \ YOURUM ::
#\[7]25IKNYD2SGF4ZLF5SS65NDKKYE4JMORECYTUCYKMKEJKMS3L4QCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
