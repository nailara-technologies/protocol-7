# invoke-web : batch runs over value ranges, lora profiles, image feedback

status : IMPLEMENTED 2026-12-02 -- working tree tests pass ; live checks below.

## why

- repairs : qwen 2.1 repairs over-burnt library images well ; a batch over a
  board \ date \ selection with one repair prompt at cfg 1 [ turbo ]
- studies : how a model follows a request across a value range -- rotation
  angles, proportions, curves -- one sub-batch per source image
- 2026-11-28 : a series ran unnoticed with steps 40 instead of 8 [ inherited
  from another image's parameters ; not broken, so it slipped through ]

## batch

`p7c invoke-web.batch <selection> template="<prompt with [VAR]>" VAR=<range> ..
 [ mode=grid|zip ] [ :dry-run: ]`

- selection : board= \ items= \ last= \ date= \ an explicit image list ; each
  image is the reference of its own sub-batch
- template variables [ANGLE], [ANGLE_A], [SCALE] .. in the prompt [ and in
  ref-transform values ]
- ranges : `5..30:5` step, `0.25,0.5,1` list, `0.01..1.00 n=7` count,
  `curve=<type>` between the ends -- reuse base.curve.eval [ the pure
  type x t -> [0,1] evaluator mpv.handler.audio_fade uses through
  base.curve.register : sine, linear, ease-in \ out \ in-out, quantized
  [ 13 steps ], exponential, gaussian_pulse, heartbeat, hold ; any other
  name = the default sigmoid ] : value_i = from + [ to - from ] x eval[ type, i \ [ n - 1 ] ]
- several variables : grid [ all combinations ] or zip [ stepped together ]
- each result carries its values in metadata and image name : a series sorts
  and compares in order
- a repair is the one-value case

## lora profiles [ warn, never block ]

- a lora declares its run values : turbo -> steps 8, cfg 1
- a job deviating from its lora's profile [ inherited parameters ] is named in
  the log and in queue-set's dry run, with one fix line
  [ `queue-set lora=<turbo> steps=8 cfg_scale=1` ] ; an explicit value on
  the command stays allowed
- cfg 1 with turbo : one pass per step, no unconditional branch -- half the
  work, half the qwen 2.1 reference prefix cache, and the prompt alone
  carries the intent [ negative prompts have no effect there ]

## image feedback [ stage 2 ]

- lm-vision compares each result with the request [ rotated ? by about how
  much ? proportion right ? ] -> a series assessment
  [ 'follows rotation up to ~20 deg' ]
- optional refinement : narrow the range where it changes [ 10 works, 15 does
  not -> 11..14 ]

## rules for the implementer

no sha, no json internally [ invoke.ai's api is the json edge ] ; lowercase
comments with [ ] brackets ; perl floor 5.32 ; reuse invoke-web.queue.select
\ queue.write and the ref-transform paths ; new commands need their zenka.v7
list, whitelist and access entries ; tests small, ulimit -v 524288, TMPDIR on
a real disk ; no commit, no sign, no reload ; never touch files you did not
change.

## done [ 2026-12-02 ]

files :
- `src/invoke-web.batch` : dry-run planning and real submission orchestration
- `src/invoke-web.batch.parse`, `.range`, `.expand` : quoted arguments,
  numeric lists, steps, counts, curves, grid and zip expansion
- `src/invoke-web.batch.select` : pending queue templates through
  `invoke-web.queue.select`, gallery board \ date \ image selection with
  source sessions
- `src/invoke-web.batch.session` : native deep clones, prompt and reference
  substitution, ordered names and value metadata
- `src/invoke-web.batch.profiles` : warning-only lora profile checks and
  queue-set fix lines
- `src/invoke-web.batch.submit` : the existing
  `/api/v1/queue/default/enqueue_batch` path through `invoke-web.api`
- `src/invoke-web.cmd.batch`
- `cfg/zenki/invoke-web/zenka.v7` : command access and turbo profile
- `cfg/zenki/invoke-web/subroutines.load-early` : regenerated whitelist
- `bin/dev/tests/invoke-web-batch-test.pl`

test results :
- `bin/format-code -c` passes on every new src module and the test.
- `ulimit -v 524288 ; TMPDIR=/data/projects/protocol-7/var/tmp-kimi perl
  bin/dev/tests/invoke-web-batch-test.pl` : 31 assertions pass.
- no commit, signature update, zenka start, restart, or reload performed.

needs a live check :
- `invoke-web.commands` exposes `batch` after the normal deployment reload.
- dry runs against real pending items and gallery board \ date selections,
  including stored qwen source sessions and transformed references.
- one single-value real submission : invoke.ai accepts the batch metadata,
  returns item ids, preserves the intended queue order, and `:resume:` works.

#,,.,,,,,,,,.,.,.,,,.,.,,,,,,,,,,,...,,.,,,,.,..,,...,...,,,.,...,,,.,,,,,,..,
#2PJF37WWS4CAARQINPPREUG6DHTVRF7HPH5FMN4MGIKEAJDYAVYL7MDH5XVWX7VY6QRT3GAGWFUSQ
#\\\|44IA5VJEHUXFXFMWQ34EXMUEMEC2AKEHW7DGABCCDUIFSRD74FW \ / AMOS7 \ YOURUM ::
#\[7]U3K2TBOEVRLVZEWFHQXHHKWFUQO7ZR3CYBWQYPJFSSW5FN7IHCCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
