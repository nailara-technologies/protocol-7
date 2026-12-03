---
name: format-code-pipe-mode-qw
description: the sign reformat turns an open() pipe mode '-|' into qw| -| -- '|' ends the qw, the mode becomes '-' : build the mode in a variable
metadata:
  type: feedback
---

the sign run [ format-code -r ] rewrites a quoted open() mode `'-|'` into `qw| -|`.
`|` is the qw delimiter, so the mode becomes `-` and the call dies with
"Unknown open() mode '-'" -- syntax check passes, only a live run shows it
[ 2026-12-03, ffmpeg.stream_rate, fixed ddcd46a0f3 ].

**Why:** the reformatter prefers qw| | for single-word strings and does not
know the pipe char inside is its own delimiter.
**How to apply:** for pipe opens write `my $pipe_from = '-' . '|';` and pass
the variable ; after any sign of a file with a pipe open, grep `qw| -|` in src.
related : [[format-code-breaks-chained-p7-subscripts]]

#,,,,,,,,,,..,...,,,,,,..,,..,,.,,.,.,..,,...,..,,...,...,.,,,.,,,,.,,...,,..,
#YR6YT6MJI3EZSO2HEF62H4CMZNHADYQCK526HTMIANXTUZQWLICM2RFBUGKTELJNFAKHWLW6T4WQY
#\\\|WA3JN4XNR7ULKDQFTG7YUVH6TJONVOLM5GC5LYTATBLNOM35RNO \ / AMOS7 \ YOURUM ::
#\[7]MSHPM3HNOTDNM3IVR3Q6WLY3PGLWWJR3AM4BDWFMLPDHGNIJYKDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
