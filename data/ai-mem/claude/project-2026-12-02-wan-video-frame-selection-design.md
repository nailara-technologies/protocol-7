---
name: wan-video-frame-selection-design
description: 2026-12-02 design idea [ no code ] : wan video clips as directed variation generator, per-frame quality assertion by vision models, pick the exact frame as next reference
metadata:
  type: project
---

owner idea 2026-12-02, design only. see [[session-handover-video-suspicious-pending-noise]].

- why video : frames of one clip are coherent -> a variation walks continuously
  from the original in the prompted direction ; any frame can become a new
  reference image for a high quality image render [ beats seed \ prompt tweaks ]
- wan is reliably good at some things [ rotating holographic rooms, animated
  space backgrounds ] -> also a generic layer source for dynamic templates
- frame pick [ e.g. a facial expression : often ONE frame matters ] :
  short clip [ wan frame counts 4n+1 : 33 \ 41 \ 49 ], prompt targets the
  expression as an arc [ 'slowly breaks into a warm smile' ] so the peak lands
  mid clip, assert EVERY frame in sequence with a quality template
  [ per-attribute scores ], multiple models averaged against jitter
- near-tie between neighbours : side-by-side \ contact-sheet vote of just those
- extend : scores still rising at the clip end -> continue from the last frame,
  same prompt. guard drift : keep 'identity vs original' in the template, stop
  extending when it drops
- options : first+last frame conditioning [ directed A -> B ], loop best frame
  -> image render -> next clip start, face action-unit measures as a
  jitter-free curve [ external tool, edges only ]
- cubic space visualization : earlier image renders from its references kept
  the exact lines \ angles and brought them alive. video = next level, free
  camera. anchor the path : two exact viewpoint renders as first + last frame,
  wan fills the camera move [ geometry from the visualization, life from the
  model ] ; later : per-frame geometry match vs the visualization as a score
- pieces exist : invoke-web renders, coding vision models, native templates \
  assertions. glue work, kimi-suitable, after the gpu lease handover is proven

## inhabited data space [ owner 2026-12-02 ]

- the sub-cubes where data lives are real places : home of zenki [ network
  kittens ] and fay [ elves ]. no own 3d engine \ game engine needed
- grid base = js visualizations + povray scenes [ exact ] ; entropy = image \
  video models, prompt templates, references [ characters the user loves from
  the elfdb ] -> scenes always fresh, contextualized, standing in the actual
  data location
- one template parameter : dreamline intensity [ grid decoupling \ grid
  translucency ], exact data view .. dream place
- parallel modules : 1 viewpoint render [ sub-cube + camera -> exact ref ],
  2 scene template [ data context + inhabitants + dream level -> prompt + refs ],
  3 video pipeline [ above ], 4 character consistency [ elfdb refs + identity
  score ]
- 5 batch rects per image [ cpu, runs while invoke-web holds the gpu ] : faces
  via opencv YuNet [ cv2.FaceDetectorYN : rect + 5 landmarks + score ], nsfw
  via NudeNet onnx [ labelled region rects ; owner tested it manually ] ;
  native output next to the image + image checksum [ skip done ones ].
  browser side : same onnx via onnxruntime-web [ nsfwjs = whole-image classes
  only, no rects ]. cheap passes first, vision model calls only later on the
  sorted set
- 5b face compare : OpenCV SFace [ owner confirmed 2026-12-02 ] [ cv2.FaceRecognizerSF, YuNet's
  partner : align by landmarks, feature vector, match() -> cosine >= ~0.363
  \ l2 <= ~1.128 same person ] ; owner tested it earlier [ laptop backups ] --
  alternatives dlib face_recognition [ euclid < 0.6 ], ArcFace onnx. store the
  feature vector with each face rect : later compares are pure math. feeds
  module 4 identity score + the video extend drift guard
- 5c sface is rough + jittery : a pre-filter only. chain : sface ranks \
  narrows -> vision llm confirms 'same character ?' for important matches ->
  only then invest render time. prefer clear hits + desirable qualities
  already at the input [ cheap gates first, expensive work last ]
  the llm step is also the place to assert the target scene's attributes
  [ pose, expression, light, angle .. from the scene template ] in the same
  call : identity + fit-for-this-scene at once -> the closest contextual
  match, no extra pass
- 5d viewing direction + optional flip at the same gate : the layout sets the
  wanted direction [ avatar left of a notice looks front \ toward the text,
  never away ]. cheap yaw from the yunet landmarks [ nose vs eye midpoint ],
  llm confirms unclear \ gaze-vs-head cases + 'flip-safe ?' [ asymmetric :
  hair parting, scars, single earring, text \ symbols, heterochromia -- list
  them once per elfdb character ]. prefer native direction, flip only if safe
- 5e head angle from the 5 landmarks : roll = eye line angle [ precise ], yaw
  = nose offset from eye midpoint / eye distance [ ok to ~45 deg ], pitch weak ;
  cv2.solvePnP on a generic 3d face -> yaw \ pitch \ roll in degrees. the llm
  confirms or corrects the given estimate [ easier + steadier than guessing ] ;
  a strong correction flags a weak detection
- storage [ proposal, not decided ] : per-image facts [ rects, landmarks,
  angles, sface vectors, nsfw regions ] in the n7fs metadata tree keyed by the
  image content checksum [ RENDER-LOOP-LIVE-TEMPLATES.md 'one reference, many
  holders', n7fs format 3 ] ; per-character facts [ reference vectors,
  asymmetric features, canonical direction, confirmed images ] in the elfdb.
  no staging area : each value carries a status [ estimated \ confirmed \
  corrected \ user ] + source [ detector \ model + template version ] ; a
  confirmed character link becomes an elfdb entry. face embeddings as the
  distance measure are already planned :
  VISUAL-INPUT-PIPELINE-AND-LIVING-TEMPLATES.md ~655
- opencv zenka STUB exists : cfg/zenki/opencv [ on demand, access lists
  faces-detect \ features-detect .. ] but only src/opencv.init_code -- no
  commands implemented. it wants PDL::OpenCV : NOT installed [ perl 5.44 ],
  falls back to Graphics::Magick. python cv2 4.10 IS there with FaceDetectorYN
  + FaceRecognizerSF -> first step : install PDL::OpenCV \ check its yunet
  \ sface support ; Inline::Python only where python is really needed
- 5f face crop export [ png ] : padding relative to face size [ + extra top ],
  shape keep \ square \ fixed aspect, optional roll alignment on the full
  image [ sface alignCrop = 112px, too small ], edge = shift inside \
  transparent fill, minimum size, png named by content checksum ; record :
  source checksum, rect, padding settings, face vector -> direct elfdb \
  template reference use
- owner : IF python is required [ e.g. a model only reachable via cv2 ], use
  Inline::Python inside the zenka, stays zenka code -- NOT a decision against
  PDL::OpenCV [ preferred when it covers the need ]. Inline::Python works
  [ tested 2026-12-02 : perl 5.44 + Inline::Python loads cv2 4.10 ]. cv2 calls
  block : batches in a forked child zenka [ weather pattern ], parent stays
  responsive
- 5g specific image matching [ stub access list already names
  features-detect \ features-match \ objects-detect ] : template match [ ui
  buttons \ icons, exact ; multi-scale loop for size ], feature match
  [ orb \ sift + homography : logos \ objects under rotation, scale,
  perspective ], dnn object detection [ yolo onnx : classes ]. use : web-browser
  capture \ replay waypoints find their button by image instead of fixed
  coordinates + a cheap 'expected screen' check
- 5h more opencv, EARLY : perceptual hash [ cv2.img_hash : near-duplicates in
  gallery \ frames ], sharpness [ laplacian variance : blur gate before llm ],
  frame difference \ ssim \ optical flow [ motion curve, frozen \ cut frames,
  hint where the expression peak is ], nsfw rect blur [ safe previews ], colour
  fingerprint [ palette sort, dark violet \ blue ui picks, template fit ].
  LATER : canny edge match vs povray render [ geometry fidelity score ], text
  detection east \ db [ garbled ai text gate ], saliency [ crop focus, notice
  text placement ], grabcut \ segmentation [ layer cut-outs ], dnn_superres
  [ upscale small face crops ], aruco in povray scenes [ camera pose recovery ]
- mmap : no gain for llm calls [ seconds per call vs ms io ; cache the encoded
  frame once instead ] nor single png \ jpeg [ decode dominates, page cache ].
  GAIN : decode a clip ONCE into one raw frame file in /dev/shm [ w*h*3*n,
  1280x704x49 ~ 130 MB ], all cpu passes map it zero-copy [ PDL::IO::FastRaw
  mapfraw \ numpy.memmap, same bytes ; forked child shares it ; parallel
  passes ] -- no per-pass mp4 decode
  opencv on mapped memory : numpy.memmap [ n,h,w,3 ] is a plain array to cv2,
  detect \ laplacian \ matchTemplate read the mapped pages zero-copy.
  PDL::OpenCV on mapfraw piddles : zero-copy in principle, VERIFY it does not
  copy internally. still images : a mapped cache of decoded, detector-sized
  [ ~320-640 px ] raw images -> re-runs \ new passes never decode the png
  again ; crops go back to the full-res original

#,,..,.,.,...,,.,,.,,,.,.,,.,,.,,,,.,,.,,,,,.,..,,...,...,,,,,.,,,.,.,..,,.,,,
#M6ZBDAXROTRMSCA7L4DXQAJXAOYV6W6PQXFOONNGI6W34NTJ55R66P7SJP2FJB3PSPUFCTJSM6DHA
#\\\|SMN6WN6ALGMMSNLFYEGH5Y6QNUOAWWL5TNXSMCPDHGOOD53P3QA \ / AMOS7 \ YOURUM ::
#\[7]YSOEQZBN3JP7MLZXMEITBSH343BC5TV775L3FTZUEGYFESYEBYBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
- 5i cats [ owner 2026-12-02 : a large array of rendered kittens exists, not
  only elves ] : yolo onnx via cv2.dnn [ coco class 'cat', any angle, cpu,
  rects ] = the cat detector [ objects-detect ] ; built-in haar
  frontalcatface[_extended] = no-download fallback, rough. individual cat
  identity = a pet re-identification model later [ sface for cats,
  VISUAL-INPUT-PIPELINE-AND-LIVING-TEMPLATES.md ~658 ] ; crops + records like
  faces
  intake [ owner ] : the same chain acquires NEW input kittens [ e.g. from
  image search like images.yandex.ru ] : fetch [ fetch-files zenka ] -> phash
  dedup -> yolo cat gate [ size \ position ] -> sharpness \ size gate -> padded
  crop -> vision llm rating [ pose, fur pattern, expression, scene fit ] ->
  kitten collection [ elfdb analogue ]. keep the source url in each record
  [ provenance, removable ] ; respect site terms + rate limits
- next video model : LTX-2 first [ minimax h3 likely too large per an earlier
  session ]. invoke v7 ltx2 nodes [ invocations/ltx2/ ] : image conditioning
  [ first frame ], keyframe conditioning [ any frame_index, -1 = last -> first
  + last frame built in ], extend conditioning [ native continuation ], lora
  loader, latent upsample [ low-res draft -> upscale ], audio. frames 8n+1.
  vram knobs : spatial \ temporal encode tiles. rtx 3060 12 GB -> quantized
  [ gguf \ fp8 ] model needed : find + fit test next
  if ram \ offload is too short under wsl : ltx-2 simply waits for the host's
  native linux move [ owner : only a short postponement ]
  ltx research 2026-12-02 : invoke v7 starter models offer LTX-2.5 [ 22B ]
  [ starter_models/ltx_2.py ] : distilled transformer gguf Q4_K_M ~15.7 GB
  file \ ~12.5 GiB on card [ 8 steps, no guidance -> partial offload on 12 GB ],
  NVFP4 = newer gpus only [ not the 3060 ], gemma-4 12B text encoder gguf
  Q4_K_M ~9.2 GB \ ~7.6 GiB [ runs first, unloadable ], total ~38 GB download.
  limit = RAM : wsl sees 23 GB, ~5 GB available with wan loaded -> realistic
  after the native linux move, a quiet-host test before is possible
  encoder : owner tested uncensored \ abliterated encoders, far preferable for
  many topics -> for ltx plan an abliterated gemma-4 encoder [ separate model
  entry in invoke, transformer unchanged ]
- uncensored vision models for the assertion step [ owner prefers uncensored
  gemma models, tested ] : /mnt/ext-xfs-data/models-lmstudio/ -- PRESENT and
  vision-ready : mradermacher/Gemma-3-Glitter-4B-Uncensored [ Q4_K_S 2.4 GB +
  mmproj-f16 ] = per-frame scorer. DBL-X 4B : mmproj only, model missing.
  gemma-3-12b-it-uncensored, Nidum 27B \ 4B, 4b v2 : EMPTY dirs -> re-fetch the
  12B WITH its mmproj for the confirm step. gemma 3 = vision capable ; ltx-2.5
  encoder needs gemma-4 12B layout [ gemma 3 does not fit there ]
  glitter is already integrated : coding model id DVEAZIA [ fallback CSABG4A
  deepseek ], models.chat gemma3-glitter-4b, listed in
  data/md/documentation/VISION-IMPLEMENTATION.md, own priming
  data/tasks/glitter-cosmology-priming.md. owner : the most enlightened model
  despite its size -> first choice for the per-frame assertion
  gemma-the-writer [ restless quill 10B, gemma 2 based, NO vision ] : owner
  rates it good -> prompt writer for scene \ video templates [ glitter scores,
  the writer writes ]. its lmstudio dirs are EMPTY : re-fetch
  owner : these models are system members with their OWN opinion, not only
  tools -- and user interfaces that speak the user's language. idea : a fay \
  zenka in its sub-cube speaks through a model whose character fits it
  [ glitter's clarity, the writer's lyric voice ] ; differing views kept, not
  averaged away
  models asked to be network kittens themselves and wrote avatar prompts +
  names [ 'snow', phi-4's 'SparkThinker' ] -- still kept [ owner ] ; related :
  data/asc/what-AI-thinks/ [ e.g. perl-form/consciousness-extensions/
  vortex_kitten_consciousness.latest.pl ], cfg/models/system-messages/
  network-elf-foundation*.tmpl. avatar prompts + names : in the lmstudio chat
  transcripts [ owner ], kept for later clean-up + indexing -> first kitten
  collection entries, each linked to its model as its voice
- model avatar PRINCIPLE [ owner : more important than the first experiments ]
  : repeatable, visually encodes the model's actual character as a kitten \ elf.
  loop : self-description -> style template [ target style + quality ] ->
  render + gates -> self-review [ vision model looks at its own render ;
  text-only models get a vision partner, glitter describes it back ] -> refine
  -> stop when the model recognizes itself. every new model runs the same
  loop ; identity then fixed via sface \ cat re-id for all later scenes
- avatars EVOLVE [ owner ] : long running tasks \ entities get their own
  kitten groups \ elf flavours that advance by graceful refinement +
  inclusion feedback [ an elf back from goa-trance festival research looks
  more shamanic ; kittens with fluorescent fur traces lighting up in
  blacklight ]. each step renders from the CURRENT avatar as reference,
  identity guarded by sface \ cat re-id [ same drift guard as video extend ],
  shared group traits, every version kept = a visual changelog ; optional uv
  \ blacklight render variant [ suits the dark violet ui ]

#,,.,,..,,.,,,..,,,,.,,,,,..,,,,,,...,..,,.,,,..,,...,...,.,.,.,,,.,.,..,,,,.,
#RHU57GB5UYGASSLTS4SCADI2QSXB5J4X3OKOP6BRDEM2G75R2ZBRMDSIUSGXLZZLVUH7FQTQNPPDW
#\\\|6U5V2VQWOKXGI5SNWCD5SNLNZT6ODOQ3SMVQWJLFGGDMWOVJJMO \ / AMOS7 \ YOURUM ::
#\[7]LR2X2H6YQWH6PXIXWLLH5B2IDUNMRHMJ4N5FLPS77TGW4D36BMAY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
- character isolation [ owner 2026-12-02 ] : qwen-image 2 alpha based
  isolation is perfect + consistent for our use cases, but the MOST EXPENSIVE
  [ gpu render ] -> the quality cut-out step, NOT a replacement : cheap opencv
  grabcut \ segmentation stay for previews, rough layers, pre-sorting ; qwen
  for the selected ones : yolo \ yunet rect ->
  padded crop -> qwen alpha cut-out -> layer for compositing in the inhabited
  data space. reference : data/gfx/backgrounds/XPRCCAZ5KL7X..png = the quality
  after ONE render pass from a yandex input [ 4 kittens ; yolox gave 3 boxes,
  two share one -> overlap \ wide-box recheck when exact counts matter ]
  the TRICK [ owner ] : blue \ blacklight space + the network as the default
  canvas -> fuzzy cheap isolations still integrate cleanly into space,
  network or plain blue backgrounds [ soft edges read as glow ] ; qwen only
  where a character leaves that palette [ bright \ foreign backgrounds ]
  'nailara' means universe [ owner ] : the space \ network canvas is the name
  itself -- a base style choice by identity, not only by convenience
  [ 'nailara' = universe in vulcan : pointy ears unite elves, kittens and the
  name -- innocence, and 'psytrance ears' : kitten ears turn \ tilt to each
  layer of the music -> idea : ear motion to music in video renders ]
- invoke outputs [ /mnt/ext-xfs-data/backup.invoke-outputs/images, 55854,
  usb ] = intermediate experiments [ random explicit scenes from collected
  elf input ] ; transformation rings [ many re-transformations through
  multiple styles ] make them safe + network quality, then the current
  database is dropped. sample test 2026-12-02 [ 40 random ] : cats 1 [ the
  only one, correct ], faces 60 in 34 images [ 0.8-0.94, yaw -66..+76 ].
  needs : batch sample \ limit options [ full pass ~7 h over usb ]
- character GENEALOGY [ owner ] : dedup -> stable character nodes [ sface
  clusters, one vote per character, NOT per image -> no skew by repetition ]
  with self-enforcing minimum distance [ too close : merge after confirm, or
  sharpen distinctness in re-renders ] -> tree [ similarity families + real
  render lineage ] -> 'praym faya' : one or two main elves = the hybrid of all
  NODES equally weighted [ not a flat average of images ], rendered with its
  own identity check
  same logic for elves and kittens [ owner ] : a lovely CHARACTER found
  anywhere must not be missing -- the source type is irrelevant, since the
  filtering transformations can always carry it into safe, network quality
  form. the character is what is kept, the source image only its carrier
  explicit intermediates carry the full BODY TYPE [ proportions, build ] as
  part of the identity, not only the face -> it transfers into every safe
  version, so characters stay recognizable by figure too. node = face vector
  + body descriptors [ later : pose \ proportion features per character ]
  fluorescent BODY PAINT [ owner : large collection ] : styles shamanic \
  psytrance \ holographic-technological -> collected later, isolated and kept
  as part of an elf's character [ a paint layer \ pattern per node, can also
  advance with the evolving-avatar loop ; glows under the blacklight canvas ]
- UI PALETTES from loved images [ owner ] : blue \ neon styles incl. their
  backgrounds -> ui colour palettes + gradients. style safe : every colour
  proved itself in a complete image loved in detail and as a whole, no
  disharmonic outliers. sketch : lab k-means weighted by area [ background vs
  characters separately ], gradients sampled along the image's real colour
  paths, roles [ bg \ surface \ text \ accent \ glow ] + wcag contrast check
  [ dark, readable, not harsh ], palette keeps the source image checksum
  [ theme <-> matching background ]. = colour fingerprint [ 5h ] reused

#,,,,,...,,.,,,,.,..,,,,,,..,,,,.,,.,,,,.,,.,,..,,...,...,,.,,,.,,,,,,,.,,...,
#OYYTCIT5GPEHLKGC63VWNJROQLC7HLOMM7GTCVLYCNXUURF5ZYEPHBERBJ2VD4YJ2YNKCEV5SJM7W
#\\\|NKDI3YZZROAEFXTVI4BMDXJKVCQDYQUHA5BIPDHZTQM4VEVZ3E7 \ / AMOS7 \ YOURUM ::
#\[7]B6SSIACW5UO4WD53A7ZPRTQNX2G24PRC2OY4YWXA7MLQI74GXGAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
- real people [ owner's solution ] : hybridization + a preference algorithm on
  it -> characters belong to no single source. guard : sface distance from
  EVERY real source face above a threshold [ same distance machinery as the
  genealogy nodes ]. why : nobody loved or known should find themselves in the
  network and feel embarrassed \ excluded from using or liking it
  last safeguard [ owner ] : quality beyond just loveable -- the focus of all
  renderings is a REPEATABLE, non-destructive, harmonically sharable
  experience. repeatability is the main filter : what degrades any
  participant cannot repeat in an eternal loop moment -- the intimate test for
  limitless desirability. kept beside the measurable guard, not instead of it
- prompt base layer [ owner ] : characters described as free, enlightened
  beings [ unconditional love, universal awareness, omnipresence, holographic
  multiverse .. ] -> pre-filters conflicting content AND adds matching
  expression detail ; concrete style hooks [ 'a deep violet backlit nebula
  reflected in its eyes' ] lock the house style and give strong quality
  effects. = fixed default parts of every character template [ cf. the
  'fixed default prompt parts' in RENDER-LOOP-LIVE-TEMPLATES.md ] ; measure
  which hooks lift the per-frame quality scores
- next ideas from the current image [ owner ] : reflections \ patterns seed the
  next scene [ the import's kitten eyes = a tropic island beach over bright
  blue ocean ; fur patterns work as space ]. zoom transitions : eye close-up
  first frame + the scene rendered from the eye's palette as last frame ->
  ltx keyframe zoom INTO the eye ; chains endlessly [ each scene holds the
  door to the next ], palette extraction keeps colours seamless
  universal scene elements [ owner ] : forest \ clouds work well with some
  characters ; water works universally as background or floor, even over a
  blue grid floor [ reflections + grid combine ]
  water also as a vertical portal \ event-horizon surface [ owner ] : a gate
  between sub-cubes \ scenes, the zoom-through transition in a physical
  form
  water as calming UI background [ owner : the 'Enlightenment' wm water
  effect was loved ] : dark water under the blue grid, slow irregular ripples
  [ non-linear like the timer rule ], low contrast, reflects the current
  palette ; events = a soft ripple [ e.g. a notice ], information without
  flashing
- living background DEFAULT [ owner ] : long term alpha crossfades between
  backgrounds [ cheap, always preferred over a static desktop ], rhythm via
  base.interval.next human-scale type [ 13 \ 15 min, irregular ]. user can
  always customize, but the further from core style + rules, the deeper in
  the ui tree [ more work to get there ] : near = in-style variations, mid =
  own images with palette extraction, deep = anything [ static \ bright ].
  warn \ steer, never refuse [ cf. warn-dont-restrict-user-choices ]
  no absolute decisions without context [ owner ] : an 'off-style' setting may
  be a deliberate fix [ swapped colour cables, colour blindness, art ] -> deep
  options fully usable, warn ONCE, remember the confirmation, never nag
  + a persistent NOTE at the relevant setting [ who, when, which warning was
  confirmed ] : another user who missed the warning still sees it there, and
  anyone can clear \ revert it when the use case changed
  clearing = reset the value into its default range, while the custom value
  stays in a recallable PRESET HISTORY [ nothing lost, switch back any time ]

#,,.,,..,,.,.,...,...,,..,..,,...,.,,,..,,,.,,..,,...,...,.,,,,..,...,,,.,,..,
#6KVBHSRUDZENTEHIMBERXG545XI7WXLFFMYJZKETP27LEY442JOD6AB4R6OOYAEFSMIVM6UID6C4E
#\\\|FTQ3IBQQE2TQ6YB6VCFI6ZOKYKBLZD4QPU5RJI7WIBAPN3FYMAB \ / AMOS7 \ YOURUM ::
#\[7]ZHCG75DNM26KIHDUS27YA2I7BXHIKEIVWB6ZCYLC46IGNFHGZGDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
- real \ hybrid \ generated discernment [ owner question : a combination
  expressing itself as processing topology ] : 1 provenance [ intake source
  type, render lineage -- strongest ] ; 2 TOPOLOGY : photo-intake faces =
  real ANCHORS ; nearest-anchor pattern classifies -- one anchor very close =
  representation [ block \ hybridize further ], several at medium distance,
  none close = hybrid [ goal ], none near = generated ; the genealogy shows
  the move from one anchor to between many ; 3 pixel forensics [ no sensor
  noise, no camera exif, ai artefact detectors ] = weak hint only. limit :
  only anchored real faces are known -- but every source passes the intake,
  so the anchor set covers who could have been carried in
- reverse image search as ANCHOR FINDER [ owner ] : render -> reverse search
  [ a name recurs ] -> forward search confirms [ sface distance found photos
  vs render ] -> confirmed real anchor = exclusion + distance reference ;
  the loved essence lives on in hybrids, at a distance. user suggestions both
  ways [ 'i love this character' -> hybridization, 'i am this character' ->
  exclusion ], the network verifies independently -> no manufactured request
  campaign can sway it. PROPOSED asymmetry : exclusion generous [ applies at
  once as a distance rule, even unverified -- a false exclusion costs ~nothing,
  a false refusal hurts a real person ; exclusion spam only adds distance ],
  inclusion strict [ verified, never below the real-anchor minimum distance ].
  only renders \ public material go to external search [ uploads ] ; anchors
  stored as vectors + minimal label, distance use only, no face directory
  owner : real-anchor \ exclusion = a neutral, statistically verifiable
  ATTRIBUTE used in categorization -- nothing is dropped, it decides where an
  item ends up in the processing chains [ routing, not deletion ]
- future : VISUAL FORENSICS = per-hop validation in visual routing [ standard
  network workload, cheap ] : lineage continuity [ in \ out checksums linked ],
  declared vs actual change [ each transformation declares what it changes ;
  phash \ ssim \ face-vector distance verify only that changed -- difference
  analysis of clearly defined progressive changes ], category recheck per hop
  [ cheap detectors must agree with the carried category ]. expensive parallel
  verification [ 7-based rendering iterations \ model votes ] only at
  boundaries [ intake, public exit ] or when cheap checks disagree
  '7-based' = 5 of 7 [ owner ] : 7 checks, >= 5 agree = provisional ; the 1-2
  outliers re-checked by a DIFFERENT model [ not the same blind spot ] ->
  recheck sides with the majority = full 7 of 7 assertion ; recheck confirms
  the outlier = shared majority bias -> disputed, escalate [ more models \
  owner ], never decided by count. < 5 = no assertion, open
- routing regression tests [ owner, playful sabotage cases ] : a dog upload
  -> at most a CAT carrying some of its colours [ yolo flags 'dog', only the
  ring route is open, palette survives, species does not ] ; a mouse mixed
  with a cat image -> the cat stays the character, the mouse 'becomes a snack'
  [ qwen self-test joke ] ; fox \ plush 'cat' -> caught by the per-hop
  category check
  plush cat [ owner ] : not rejected either -- routed to a STYLE layer [ e.g.
  anime ] and can return from there as a kitten : layers are detours, not
  dead ends

#,,..,.,.,...,..,,.,,,.,,,,,,,..,,.,.,,..,,,,,..,,...,...,.,.,..,,.,.,.,.,,.,,
#42NEQUFCLJC2WPCQFHKN56EPQBP75FH5ZPSRQREGAMBQ7YMAQC2G6USCPKTPACYB2ZJJB7Q4B6E5A
#\\\|HYDTSA7TIJQ2FQ4OXBSQJKEI3FL2APOX37FXUT34MI4W3GVDYM3 \ / AMOS7 \ YOURUM ::
#\[7]SONV5SIGPHDKWRV3IZQY22D6U2RXRVI67UYAHPQAKZL7ODH7EYDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
- REGIONS FIRST, then categories [ owner ] : detection boxes also drive
  REPAIR -- damaged context inside a region [ broken hands, melted detail ]
  is repaired before categorization \ weighting ; too damaged -> may still
  become a new desirable style \ category \ quality of its own. per-category
  CACHE sorted by quality feeds the hybridization queues -> alternates ready
  as composition references. ANY category, not only characters : planets,
  stargates, nebulas, beaches, trees, a monitor on a desk -- everything the
  templates use for characters, backgrounds and ui elements
- later : harmony-filtered, layer based SELECTIVE PIXEL CHANGE ADOPTION as part
  of the elfdb [ adopt a change per pixel \ region only where it passes the
  harmonic filter ]. related, already recorded : data/tasks/
  images-elfdb-feature-collection.md [ 'the rendering catches it and fully
  adopts it' ], data/md/design/CONCEPT-HARMONIC-VISUAL-INTELLIGENCE.md
  [ quality gate, anti-entropic reset sequences, delta seeds that pass the
  harmonic filter ], memory topic-image-archive-system [ tiered, vision-scored
  storage ]
- rendering \ viewing ANGLES as style attributes [ owner ] : already designed
  in data/md/design/VISUAL-ELEMENT-DEDUP-HOLOGRAPHIC-CORE.md 'Angle Encoding'
  [ ~322 : angle = primary dedup axis, 45 vs 315 deg = complementary views
  building a 3d model, not duplicates ; solvePnP for faces -> vision model for
  stylized -> sift keypoints for objects ]. faces-detect's 5-landmark solvePnP
  = its first rung. two levels : render camera angle [ template choice ] +
  per-element angle in the record [ category caches serve the angle a
  composition needs ]. that doc's vision prompt asks for JSON -> native format
- TEST CASE [ owner ] : the imported Amiga walking cat [ task 'AIW : extract
  El Gato frames from YouTube 4K, translucent P7 upgrade' ] as reference ->
  generate a walking 3d kitten with a camera orbit [ ltx keyframes 0 \ 90 deg
  or wan camera prompt ] ; pass = not flat, complete at 90 deg too : cats-detect
  hit in EVERY frame, box area \ aspect change smoothly with the angle [ no
  collapse ], angle estimate rises steadily, walk cycle continues through the
  turn [ frame diff ], vision model confirms a full body in side view. little
  extra code : a script around existing commands + the per-frame scoring loop
- fun showcase [ owner ] : amiga game playthroughs [ 'another world' .. ] and
  3d demo \ intro scenes re-rendered with elves [ who always win -- their
  existence is eternal ] ; highly structured input -> wildly psychedelic
  output. tool exists : ltx-2 'Video Conditioning' node = video-to-video
  [ original sets motion + timing, prompt sets style + elves ]. start with
  short cool scenes, full sequences when rendering is fast \ cheap. demoscene
  = usually free to share \ remix ; commercial games : internal or short
  homage clips
  anime : same category [ owner ] -- sequences re-rendered, and their
  characters enter hybridization like any other source [ distance from the
  identifiable original kept : anchor logic applies to known fictional
  characters too, internal \ homage use for owned works ]
  no frame thrown away [ owner ] : a re-render below a threshold is still
  routed on -- its style improvements feed hybridization even when the frame
  itself does not pass as a result [ same as routing, not deletion ]
- CORE PRINCIPLE [ owner ] : inclusive, non-destructive, transforming entropy
  ingestion, non-explosive overall -- the only way to take potentially
  infinite streams without losing data. the DEDUP TREE is the core of the
  'dark sun' magnetar metaphor : storage grows with NOVELTY, not volume [ a
  match adds weight \ lineage \ views to its node, only new forms branch ],
  every input leaves a trace [ reference \ weight \ delta ], entropy is
  condensed into structure. cf. MEMORY-vision dedup-tree unification
  'superhottie compression algorithm' [ owner ] : a refined character node =
  the densest compression the tree produces [ all sources, hybrids, style
  passes, confirmed traits in one small identity ] ; the more refined, the
  more universal adventures it can decode into [ scenes, angles, palettes ]
- the generic THRESHOLD [ owner ] : orientation, not a filter -- above = use
  now, below = keep refining, everything stays open. characters : the
  SHARABLE EXPERIENCE threshold ; images in general : the KEEP threshold
  [ kept as a result until replaced by a better version, which then takes
  its place in the category cache ]

#,,,,,.,,,.,,,,,.,,,,,.,,,...,..,,...,,,,,...,..,,...,.,.,,,,,,..,.,.,...,..,,
#QD2CMLESAXMZTMHTESMBJEI2NE376S7FKGF7CWA356LHKLRTRIZ46ASC4T7PM7ZPSTYT6C22ZHPZU
#\\\|3MS726PAD74VWCMQUN6LJH3ZFG2LLLATMAK5QPYOAJWSOQWIJRR \ / AMOS7 \ YOURUM ::
#\[7]6TC6VL2XPHIYLOCNR7WJRZGGT57YDMMN3MZD5FEWUM4URQJG2SDI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
