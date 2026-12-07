# flow is home : media, filters, meetings, routing

notes of 2026-12-07, owner and claude. each section says what is BUILT, what is
PROPOSED, and what is only an IDEA. related : `N7FS-SEALED-REPLICAS.md`,
`DANCING-ZENKI-RHIZOME-STATE.md`, `BRANCH-OPEN-CAPACITY-SESSION-DAG.md`,
`reference-tree-architecture.md` [ non-destructive vector reduction ].

## 1. media plugins

BUILT : `media.*`, `plugin.media.house-mixes`, `cfg/zenki/mpv/lua/p7-media.lua`.
a playlist keeps PAGE links, the stream address is looked up just before an entry
opens. a dj page expands into that dj's mixes. tested in a vm without sound.

measured : youtube and rumble refuse the usual proxy's exit and work directly.
rumble's stream address shows in its page after about 8 s, yt-dlp itself gets 403.

PROPOSED, in this order :
1. `youtube` and `generic` [ yt-dlp ] : h264 up to 1080p first, going out directly.
   the fixed `hls-1058` format goes away.
2. quality by situation : screen, uplink, decoder, then habit per site. a choice by
   hand counts more than an automatic one.
3. `rumble` : a hidden page yields the address, then closes.
4. `media.check <link>` : old workarounds as sensors, cheapest and most excluding
   question first [ direct ? other exit ? page, data or stream refused ? ]. only on
   demand or after a failure.

## 2. flow is home

PROPOSED. doing nothing leads back to the music, a detour ends by itself.
- class `zulum` : whole sets, nothing comes between. `first` : fills in.
  `visitor` : plays once. only the owner's key raises a class.
- volume ceiling as a limiter inside mpv, so no key, command or file passes it. it
  follows the day, the sun as clock. an override ends by morning. existing :
  `mpv.fade` [ sigmoid ]. missing : the ceiling, `set-volume` without a jump.
- sub-genre by SEGMENT and by sound, labels are claims. fixed reference : the sets
  marked `zulum`, never last week's average [ slow drift ].
- dj sets as teachers : tracks are places, human transitions are paths, a track in
  two sets is where one changes over.

WEEKEND TEST, the acceptance test : friday evening to monday morning unattended,
faults injected. no pop-up, no jump in brightness \ loudness \ motion, no silence by
accident, one key home. measured : time until back in flow.

## 3. repetition filter for talk

PROPOSED. the question is "heard before ?", not "true ?". levels : same recording
[ fingerprint ], same words, same meaning. music is excluded, there repetition
carries. phrases that come before repeats become triggers by themselves. cuts stay
visible. profile and filtering stay local. novelty outweighs agreement.
first step : levels one and two on ten recorded shows, result a timeline.

## 4. appliances

PROPOSED. images are a `p7-host-build` that stopped early and finishes at first boot.
keys, identity, password and encryption only there. slices are offline package
sources : `base` plus any one slice installs without network.

## 5. meeting handshake

IDEA. two devices, both or nothing. C25519 is the floor, everything else is added to
it, never instead of it.
- commit to the own key and intent BEFORE seeing the other's.
- shares over separate channels [ radio, sound, screen to camera, motion ]. each is
  error corrected and confirmed before they are combined.
- sensor recordings at full resolution join the key derivation. count real spread,
  not nominal resolution.
- key, seal and heartbeat : separate derivations, the visible never tells the secret.
- success is shown by the cryptography alone [ blue ], nearness only leads there.
- heartbeat : `discover` already sends pairs 0.13 s apart, relaxing by 1.13. the
  pair's beat and the SEAL are drawn from the public transcript. a seal is for
  recognising, the key check is for proving.
- a session is a branch in each side's own tree, no common root. its start is an
  ntime address. agreement given late is asked again after some sleep.
- a new link begins in a sealed child zenka [ fungi test compatibility in one cell ].

## 6. routing as deduplication

IDEA. towards the target many requests merge, towards the user one answer fans out.
a node remembers per address : asked, have, path.
- first measurement, small : how many requests through `cube` are duplicates today ?
  merging only for commands marked safe.
- gates are public [ DNS rhizome ], content and holders never. short checksum at the
  gate, longer with each step.
- worn paths strengthen and fade, about one step in thirteen explores.
- slices with random overlaps verify each other, unconfirmed until a second full path
  agrees. limits count per target. lending an exit is an explicit choice.
- neighbours : some met in person, some random. mass brings bandwidth, no vote.
- the template user's average must not change by one account alone : joins are
  gathered per epoch [ else the difference shows the newcomer's share ].
- order : even-odd turns, snake or hilbert \ moore paths instead of jumps, a folded
  ring [ 0 7 1 6 2 5 3 4 ] : no long roll-over link. address = angle + turn, a spiral
  tells old from new.

## 7. numbers, checked

- 1000 = -1 mod 13 : after three places the remainder r is 13 - r. the true remainders
  2 5 6 7 8 11 are one cycle, 153846, joined at six places.
- odd = 1, even = 0 : 153846 is 111000, 076923 is 010101.
- 1 + .. + 1000 = 500 x 1001, the one row of the 0050 switch file after zero, up to
  ten million, that 13 divides. doubling [ 5 -> 10 ] turns T and F into 1 and 0.
- 1 + .. + 13 = 91, 91 x 11 = 1001. the sums mod 13 run out and back, rest twice,
  and the fourteenth is 1. [ out and back holds for every odd modulus ]
- 53 mod 13 = 1 : false as a number, 5-3 as the opening of a true cycle.

## 8. rules worth keeping

- flip the assumption, not the conclusion. keep it when potential AND efficiency rise.
- growing workarounds are the sensor of a loop. many tests through one exit are one.
- three points [ begin, swap, end ] make a thing its own ruler, a claim that changes
  scale in between is another claim. loudness and dose stay absolute numbers.
- a reduction is non-destructive only if all that worked still does, also what nobody
  wrote down. an unplanned fix is said aloud.
- clamp, balance, isolate, disconnect. nothing may DEMAND feeding, full is a state.

#,,.,,,.,,,.,,,.,,,,,,,,.,,..,.,.,,,.,...,,.,,..,,...,...,...,.,.,.,,,...,.,,,
#CS3POIBYOYPYEW4EBV3PR65ET5LQJGJ6GGR5GI4J57HRXYJISMV5D7DNVIRRLY5CSDIGU4HI5WVBU
#\\\|O4UJZQU2FODZSG5B7TXSZ2R2ZUU3XWE5WQMLA7BXE4AD7PLIKG6 \ / AMOS7 \ YOURUM ::
#\[7]OWYTOJNIHPJUA2ODSVD5WPRLRT7RM5LS47EJWUG7ZPQMMBW3EEDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
