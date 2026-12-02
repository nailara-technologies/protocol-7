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
