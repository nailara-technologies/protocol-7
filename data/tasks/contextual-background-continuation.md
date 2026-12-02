## contextual background continuation [ wan clips, hubs, slow blends ]

status : IDEA 2026-12-02 -- owner + claude, shape agreed in conversation ; nothing built.
related : data/ai-mem/claude/project-2026-12-02-wan-video-frame-selection-design.md
[ wan clips as directed variations ]

## goal

a background [ desktop, psytrance visuals ] that changes slowly and never jumps, always
somewhat contextualized : outside weather, time of day, season, later more inputs. the
video file is the compressed store of a transition's steps ; frames come out of it on
demand [ ffmpeg -ss .. -frames:v 1 ], blended and written as png for the background.

## the constraint

the current video model takes a START frame or a start video only -- no end frame
[ the ui title says start + end, only the start field is offered : most likely the
model, wan 2.1 i2v ; the end frame needs the FLF2V checkpoint ]. with start-only :
edit before the clip = the clip drifts away from the target ; edit after it = the edit
is a jump. so continuity comes from structure, not from the model.

## structure

1. hub ping-pong [ base ]
   - every clip starts at the hub frame H, plays forward, then backward back to H
   - any number of generations chain seamlessly, in any order, all meeting at H
   - pendulum timing : frame position per leg follows an ease curve
     [ p(t) = ( 1 - cos pi t ) / 2 ] -- speed peaks mid-leg, zero at both turns,
     no snap at the reversal ; below the clip's own frame rate in-between frames come
     from the alpha blend of neighbours [ 2 or 3 frames, the prior one included,
     also hides the model's frame-to-frame flicker ]
   - for music : one cycle per 16 \ 32 bars, the hub return on the phrase

2. slow drift : tiny hub edits per cycle
   - a context change H -> target is split into n small qwen-2.1 edits
     [ H1, H2 .. Hn, low strength each, composition fixed ]
   - each return leg blends into the next Hk while the motion slows near the hub
   - every step stays below perception at slow playback ; over the cycles the scene
     really changes [ dry -> rain, day -> dusk ]

3. real change : A \ B blend between hubs [ start-only model, both ends exact ]
   - A = clip starting at the current end frame L [ exact start, free drift ]
   - B = clip starting at the target T [ T = qwen edit of L ], played REVERSED :
     it ends exactly at T
   - frame-wise blend A -> B with weight 0 -> 1 over the clip : first frame = L,
     last frame = T, the change spread over the whole clip
   - T close to L keeps ghosting low ; reversed motion is the catch -- prompt for
     motion that reads both ways [ light, clouds, slow camera drift ]
   - after it T is the new hub, ping-pong continues there

4. cheaper in-between : start-video continuation with a changed prompt
   - no seam, drift toward the prompt, never an exact target image ; long chains wear
     [ colour shift ] -> re-anchor through 3 now and then

5. upgrade : FLF2V [ first-last-frame model ]
   - the clip itself ends on the contextualized image, no seam, no reversal
   - check : download [ quantized gguf exists for the 14B ], vram fit, whether the
     ui then shows the end frame field ; same pipeline, 3 becomes optional

## timing rule

next hub edit \ clip render must finish before the current segment's display time
ends, with margin. late render : playback slows or holds on the hub [ ping-pong keeps
running on the clips it has ] -- never a jump. renders wait for an idle gpu through the
existing lease [ high load stays in the background ].

## context inputs

weather zenka [ current + trend ], time of day, season, later light outside \ other
sensors ; gathered into the qwen edit prompt and the clip prompt. a change in context
sets the drift target, the edit steps follow at the cycle pace.

## nesting : a tree of parent anchors [ owner 2026-12-02 ]

- a generation can take any frame of a parent video as its reference ; its own frames
  are again parents for further generations -> not a chain but a TREE of renders
- example : a room video as the base layer [ a blue sun moving across the window ],
  a scene rendered into the window from that video's frames, renders again below it
- synchronized layers : siblings share a precise time base from their parent
  [ e.g. the rotation case : one exact grid frame rotation as the early base, layers
  rendered on it separately, combined later ] -> video layers that combine as freely
  as the generations themselves
- so every node records : parent node, parent frame index \ time range, its own frame
  count + rate, the render recipe -- enough to re-render or re-align any branch
- the hub ping-pong and the A \ B blend are operations on nodes of this tree

## owner

- the ffmpeg zenka [ exists : ffmpeg.extract_frame \ frame_count \ rescale ] grows what
  is needed : ping-pong, ease timing, reverse, frame blend, layer combine, png export
- invoke-web stays the renderer, wiring between them later

## open

- background replace path per desktop [ wslg vs native linux ]
- blend in perl \ cairo or ffmpeg filters [ tblend, xfade ] -- ffmpeg can do the A \ B
  frame blend and the reversal offline into one stored file

#,,.,,,.,,,,.,,,.,,..,...,,..,,,,,,.,,...,.,.,..,,...,...,...,,.,,.,.,.,.,,..,
#6YXEOXKEMYKGCZ6PWJDJQ4E4DDZ25NALN5KFXF64Y3LVOZHYVWTGUOE3VY3U3I4QYG6GOESTC5XXI
#\\\|TSTUCGOSM2ZVXITBVZ3BJ7TYZRWL6JA22KD3QOCEFVDJ62KFAJH \ / AMOS7 \ YOURUM ::
#\[7]G6R5DG2ZY27FN6NGY6YZ2PZ5YK2DQ4S4CTAQCMZ7WMPZTJQ4G4DY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

## done [ 2026-12-02, kimi ]

slice 1 built : ping-pong, cosine ease with neighbour alpha blends, reverse, A/B blend,
layer overlay/maskedmerge, inclusive png export, and BMW-named key-value render nodes.
long operations fork workers and reply through non-blocking event io ; command paths use
absolute, whitespace-free arguments ; eased output is one leg at the source rate, video only.
changed : cfg/zenki/ffmpeg/zenka.v7, cfg/zenki/ffmpeg/subroutines.load-early,
src/ffmpeg.{run,validate_path,stream_rate,command_start,handler.operation_result,
ping_pong,ease_timing,reverse_clip,blend_clips,combine_layers,export_png,node_read,node_write}
and src/ffmpeg.cmd.{ping_pong,ease_timing,reverse_clip,blend_clips,combine_layers,
export_png,node_read,node_write}.
checks : bin/format-code -c passed all new src files ; whitelist regenerated ; offline
ffmpeg smoke tests passed for ping-pong, reverse, ease, blend, mask combine and png export.
live check needed : deferred command replies, worker reaping, node_read/node_write through
an initialized ffmpeg zenka, and output inspection on real wan clips [ no zenka restarted ].

#,,.,,,.,,,,.,..,,.,.,,.,,...,,,,,.,,,,..,,.,,..,,...,...,.,.,...,.,,,...,..,,
#EOE4KPENVXCUVRLA5P7PJHKT6AIIPXW7CH5V53YL4BVRBZT7FDCIDZH63YYX5UQPB444P6YIZZFM6
#\\\|HGPBRRCDCUZ6FNYGZS3JJVKEDFUZUM22YBAGM5WCGQNJ74WBUBL \ / AMOS7 \ YOURUM ::
#\[7]UO6J3Y4OF23BN3VNBGLKP45V4SDTA7ZQL6MYYM7GALZ2N6YU72BI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
