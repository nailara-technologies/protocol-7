---
name: garden-birds-moments
description: Taeki idea 2026-12-31 : the kitten moment chain also for garden birds, best moments refined and sent to a picture frame at home ; test video survived
metadata:
  type: project
---

Taeki 2026-12-31, while the grab chain got bursts and raw moment clips : once the chain is complete and refined,
support birds too. everyone with a garden gets the best moments refined automatically and sent to a picture frame
in the living room or similar.

- test data, also meant for documenting the feature : the birds folder of the rescued W520 data on azurum
  [ mp4/birds/P1000617.MP4 ] : 16:16 min, 1080p, 25 fps, 13 Mbit/s, 2017-06-03, Panasonic GX1 at a feeder with peanuts and
  cashews. sparrows and a pigeon close up, long empty stretches between, the picture is upside down
- about 500 GB of such videos existed, most were lost : treat the survivors as irreplaceable, work on copies only

- the story of the video [ Taeki ] : the neon rubber strings defend the feeder against doves. the camera was close-up feedback where
  the next string was needed, until the doves crashed and gave up. test question : list all visits with time, later sparrow \ dove
- Taeki's principle : capture does not speculate what or who it is, it documents. later we know more and already have the data
  -> clip + time stay untouched, any label is a separate note that can be corrected. detection by "differs from the usual scene",
  species asked afterwards [ squirrels, night visitors, things in the sky, infrared cameras : same path ]
- trial 2026-12-31 : ~/.n/test-media/visits.py [ median background at 384 px, visits, best frame per visit ], ~10x real time on the cpu.
  first 85 s : a sharp sparrow picked by itself. lessons : a visitor sitting still through a short clip becomes background [ learn it
  over a longer time ], a shift of the whole picture is no visit

- full run [ 16:16 min in 112 s ] : first 20 of 24 pictures birds, with two rules 21 of 24, the other 3 only show a tip of something
  at the edge [ swinging strings lift their score ]. rules, tuned on this one video only : changed tiles of an 8x8 grid > 60 % = focus \
  camera shift, share left after a 7x7 erosion < 0.015 = only thin lines [ a string swinging after a bird left ]. next : score by the
  solid part only, then try on kitten clips. cv2.phaseCorrelate changed its input array : pass copies

- what Taeki learned over the years of feeding + filming, the best last known state to start from again :
  - food : later peanuts and cashews only, shredded to smaller pieces
  - feet : a hemp string where they land, so that no foot gets caught between the sticks
  - staging area : branches made for bird cages, installed close by in a few places, so that birds wait there for their turn
    instead of fighting over the feeder or crowding the neighbours' balcony
  - neighbours : in the city someone will always make a scene. keep it as invisible to others as possible : loving nature does not
    mean that others do not do the opposite
  - access : which birds can reach the feeder, when, and when that causes problems [ dove defence : neon rubber strings ]
  - feeders : full sunlight limits how long they last
  - sound : close to a city center the audio track is full of emergency vehicles and similar, do not rely on it
  - budget : the food has to be affordable consistently. enough for the human alone is not sufficient, it should be enough to share

- the goal behind it [ Taeki ] : once the network funds itself, a garden with cats and other sweeties, invited and cared for. cats and
  birds safely separated, cats with cozy observation points
- side project idea : cat warning light the birds learn to associate : harmonic blink pattern, neon colours, leds lighting fluorescent
  translucent resin, flashes only when a cat really is close. Taeki's lesson from test plates : UV light washes out some fluorescent
  materials until they are fully translucent. measured : a plate directly on a strong UV lamp took months, probably visible after about
  two weeks. short flashes and the exposure of a resin printer are harmless next to that, full sun is the open question. laser cutter + resin printer were planned
  for such projects already

  - design so far : fluorescent granulate in a replaceable closed cartridge [ cheap, planned wear, never reachable as food ], plus a
    slow fan with fluorescent blades under the feeder that starts smoothly : movement works in full sun, uv blinking at dusk.
    stands still without a cat, wind must not turn it

- detection [ Taeki ] : catch-all question "is an animal in the picture" instead of one species, crops show only the animals.
  measured : all coco animals together found 22 of 24 bird pictures. on kittens it also finds black cats that 'cat' misses, but a
  blanket tent \ tunnel scores 0.6 .. 0.75 as an animal : needs "differs from the usual scene" first. grab-start what=animal, default cat
- next ideas [ Taeki ] : lock in to the main animal type a camera observes, load extra questions for known types. from that reasoning
  chains that trigger events and follow-up assertions : is there still food in the bowl, does it still have water, if visible

- use case [ Taeki ] : defend the cat food bowl on the veranda from other animals, with nuances : no complaint if they only take water.
  so the assertion is who + at which bowl + doing what, the reaction follows from that

**Why:** a fixed camera, rare short visits, long empty time : the same problem as the kitten streams, and useful to many.
**How to apply:** keep the chain species neutral [ detector class, close share, wording as config ], test it on this video.
See [[kitten-auto-grab-pipeline]].

#,,.,,,,.,,,,,.,,,,..,...,,.,,,.,,...,,,.,,,.,..,,...,...,,..,.,.,,.,,.,,,,..,
#CSLRAHLZMYA7DXGD6OBLLRGG7J5REOEPIBSHW3F5SEO6JCJ6CRZMCG7FGND5FYFA52FZ4GVPR3O2O
#\\\|QUU46DEGMNIBZDTFYFNQX26QTPMGKKOETAQEO2W4E4SMFGHDXCK \ / AMOS7 \ YOURUM ::
#\[7]CZIGHV5QVWK4WVVJYZ4C6GEJGMRVW7RWGFYU4UIBBEAFO3F4JCCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
