# mix-view : one record, many views [ plugins ]


## what stays the same for every view
- source : the `.disc` record of a mix [ colour per quarter beat, kick and silence per beat, times ] plus the line of time of the player group
- measured : 52 to 465 KB per mix, xz makes about a third to 40 % of it [ 21 to 159 KB ]
- packed with xz for storing and sending, unpacked once when a view loads it ; `AMOS7::XZSTORE` is looked at first
- one core module answers : colours from beat A to beat B, where is now, when is the next break. no view reads the record itself
- rules for all : only the present glows, the store is still and dark, breaks are gaps and carry no marker, no setting is needed

## light : a view must not compete with what is around it
- measured as perceived lightness [ L*, 0 black to 100 white ]. first case, the tmux line : ground 3, text 45
- average of the store : future at most 9, past 5. the present may glow, up to just below the text
- loud music is equally bright everywhere, so the light goes to the kicks : the line gets darker and clearer at once
- an average is not enough on a translucent surface : a single bright spot under a text can make it unreadable, so the brightest spot has a limit as well
- mid term [ Taeki ] : calculate the available ranges from ground, text and translucency, for views, terminals and background images alike. `AMOS7::Desktop::Color` has the perceptual colour math

## the plugin interface
- place : `src/plugin.mix-view.<name>.*`, in the way of the existing `plugin.viewer.*` and `plugin.media.*`
- a plugin says what it needs [ size, beats before and after now, frame rate ] and has three parts : open, draw, close
- it gets finished colours and the time, never the mix, the player or the network
- a view that fails or is too slow is closed with one log line, the sound and the other views go on
- live sources later fill the same core [ same format, without a future ], so no plugin has to change

## the views, in order
1. tmux : a line of coloured half blocks in the status bar. no window, works over ssh, proves the core
2. strip : translucent gtk3 window based on `ticker.open_window`, clicks go through ; places : free, over a title bar, docked at gkrellm
3. cylinder around the glass : povray renders the empty glass once, the colours are laid on live
4. cylinder within the glass, lying on its side : a translucent spiral tube that stands still, the sound flows in from the right and travels to the left along its turns. the rolling is an impression of that flow, nothing turns
5. the disc in mpv stays as it is, and moves onto the core when that has proven itself

## the sound within the glass, without rendering every frame
- povray renders the glass once per light position, not per moment : a set of light maps, one for each place on the spiral
- live, each map is multiplied with the colour that is at its place now, and all are added up. light adds up, so glow, refraction and reflection in the glass stay right
- the tube stands still, so the light maps stay valid all the time : only the colours move on from place to place
- to be measured first : how many maps are needed, and whether azurum adds them up fast enough. if not : fewer places, or the graphics card
- real renders of single moments stay possible, for icons and as references for text-to-image

## steps and checks
- core with tests : colour and place against the record, a seek, a held line, the end of a mix, a mix without a record
- tmux view here, beside the running music ; you judge whether the idea carries
- plugin interface is fixed only after the second view, so that it comes from two real cases
- strip on azurum [ openbox, picom ], as wslg does not move windows reliably
- glass : one small trial with 13 light maps before the large render

## seen on the tmux line
- Taeki : with the pulse the flat line looks like an upright cylinder that rolls, while it is active
- likely why : even stripes that pass a fixed light and fade to both sides look like a curved surface. the pulse adds the turning
- for the cylinder views : shading, even steps and a fixed light may do most of it, before any glass is rendered. try the flat strip with stripes that get narrower to the sides first

## decided
- the present stands in the middle and glows in a deep blue

## what the views taught us [ 2027-01-02 ]

- `mix-view.glow` is the one light for all views, `mix-view.wake` the moment of
  its next change. the strip is the view `strand` : equal steps of angle make
  the flat strip a cylinder. a lost display ends the zenka [ gtk ], so it gets
  a process of its own before it may open by itself
- the present collects light [ Taeki : "it feels like it is collecting light
  for processing by the sound" ]. wanted, keep it in every view. it comes from
  two movements against each other : with the kick the present flares and the
  stripes beside it duck, then it lets go and they return. the sum of the
  light stays about the same, so it seems to travel in and out
- strand on a real desktop : above a window that fills the screen it is only
  translucent when the compositor stays on [ compositor.cfg.keep_on ].
  screenshots of the root go past the compositor and show black, only the eye
  tells. Taeki : 14 pixels looked thick while opaque, translucent it is right
- a player and its views belong into one player-group : pause, jump and speed
  by hand carry over. next : that group from the configuration of a host
- strand has two looks : `bar` at the top, to look at, and `rims`, two lines of
  2 pixels at both edges with the same light : the screen is the cylinder
- a live source has no future [ Taeki ] : its present stands at the right edge,
  the whole width is past. the place of the present becomes a value of the
  source, and the front of the cylinder turns there with it
- the place of the present is free, each has its reason [ Taeki ] : left the
  sound ends in it, expectation. middle the moment in balance. right memory.
  70 % : only the immediate future, tuned to the speed of recognition and the
  moment of arrival, 3.2 s or 8 beats at 151 bpm. the front of the cylinder
  turns to the present, so there the stripes are widest. two rims may have two
  places : 0 above and 100 below lets the sound run around the screen once
- next look, `drop` [ Taeki ] : a drop that moves to the right, its shape is the
  weight map too. thickness gives opacity, width of the stripes and the fading
  tail, one shape in place of three rules. y = sin t * sin^m( t / 2 ) is thickest
  at 1 - 1 / ( 2 + m ) : m = 1 gives 2/3, m = 4/3 gives 0.7. bass fills it, a break
  stretches it, the volume stays. also the form for the glass
- Taeki's link : 0.7 as a threshold where a branch is let go and repelled, and
  1001. found in our notes : jump-back below a threshold, 70 + gate = 77 and
  77 * 13 = 1001 [ BRANCH-OPEN-CAPACITY-SESSION-DAG ], a closed gate as a pinched
  neck. 0.7 itself as that threshold is not written there
- the drop in a cylinder and PYTAURAZUMA [ Taeki ]. in our notes : a drop on a
  surface is one cycle, its rings the stacked cylinders, a gate jump a drop that
  lands at 0 [ topic-orbital-data-space-archive ]. PYTAURAZUMA is the 13th frame,
  12 sweep and one cleans the canvas [ harmonic-transit-vision-architecture ].
  for the view : 3 bars of 4 beats sweep, the next beat lets the drop go
- a drop in a tight orbit bends, a cashew [ Taeki ] : two of them, half a turn
  apart, fill the circle without a gap. working name `counter-drops`, in place
  of yin and yang. one is what comes and one what was, each thin tail runs
  around the thick head of the other. fits alpha -> omega -> gamma
  [ omega-gate-resonance ] : the present is the gate where the one turns into
  the other, nothing ends there
- round view, first still made from a record : all of time on one ring, time =
  s * tan( angle / 2 )^p. front +-0, the present : back, minus and plus
  infinity in one point. as thick as there is room for time, which gives the two
  counter-drops by itself. p = 1 is calm, p = 2 shows a break minutes ahead
- PY-TAU-RA-ZUMA : `-13 = 5 + 42 = .. = -+0` [ Taeki ]. it can be expanded, the
  `= .. =` are slots for processing statements. for views : record = place =
  light = shape = picture, a slot may be changed while both ends stay
- the gate, the round view after our stargate notes. Taeki's words there : '13
  descends from 12 clock position to activate the link .. the 13 are laser
  mirrors that route blacklight counter-clockwise around the gate-ring'. so :
  the present at 12, what comes on the right, flowing counter-clockwise, minus
  and plus infinity at 6. twelve mirrors outside, one per beat, mirror k holds
  2^k by 13 : its axis [ k mod 3 ] is bass, mid or high, its quarter [ k mod 4 ]
  is its angle, TRUE points to the centre, FALSE lies along the ring. the 13th
  beat is a drop from 12 to the centre, its rings are the start of the next
  round [ the 5th crossing : the end of the child is the parent speaking ].
  13 and 16 beats meet every 208, 13 and bars of 4 every 52
- correction [ Taeki ] : the one that descends can only route into the event
  horizon, to the +1 on the other side. so the centre is a passage : the drop
  vanishes there and no rings come back on this side, they belong to the far
  gate. the 13th here is the 1st there, one shared beat, and 2^12 = 1 by 13
  says the same. rounds that share a beat advance by 12, three bars of 4, and
  meet phrases of 16 every 48 beats [ not 208 ]. to compare live : 12 and 13.
  the far side may be the next round, the next mix or the gate of another host
- judge a view from the corner of the eye too [ Taeki ] : it is seen that way
  most of the time. two movements of the same sound at two speeds, the line
  with every kick and the text over eight beats and more, work there together
- the compressor holds the present up in quiet parts, its floor [ 8 % ] lets
  it nearly vanish in silence : the two do not fight
- text : the sound turns the hue, lightness stays. layers of signal and
  gradient add up, only the sum is limited [ hue 60, chroma 0.15, light 0.04 ]
- a colour that carries a state takes no part in the sound
- measured : the bass is at its full level more than half of the time in
  twelve mixes. for more movement there : against its own recent mean

#,,,.,,..,,,,,.,.,,..,...,.,,,...,,,,,,,.,,.,,..,,...,...,..,,.,,,...,...,...,
#N3XIIO44Z2WCO7SVXRZO5UZ5AMLXKELIC2VZ5TFQWM26EBRAXV6CWAFUCBZAHDDGKBUTWNHONHS3K
#\\\|FK2U5LEU7F5I7ATN3EPMZYMF3RNRWEKMK3MY7BLHXDM7ZNHOAUO \ / AMOS7 \ YOURUM ::
#\[7]KTRRDPPEWQ4AMOG3XK7AW5XR66QE2H233MKMPKD54HFL7FHHKKDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
