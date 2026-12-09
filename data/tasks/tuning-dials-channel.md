# tuning dials : one control channel for scripts, zenki, touch and midi

status : brief, not dispatched [ owner and claude, 2026-12-10 ]. the
infrastructure under psytrance-stem-remix-and-optical-controller.md phase 4
[ touchscreen first, then midi, later the floating optical faders ].

## why

Today's rain field was tuned by editing parameters and re-rendering : density
per layer, dimming, cutoff, pitch spread, the mod 13 step. The same holds for
psytrance sound fonts and synth fields, standing purr waves, and the ascii
displays of numerical results [ bin/harmony, bin/dev/display-D13-collection,
atom-delta-term ] once they have several channels. Tuning by ear and by eye
needs dials, like the offset knobs of an old television or oscilloscope.

## shape

- a script or zenka registers its dials : name, range, current value, curve
  [ linear, logarithmic, stepped ; quarter steps for rotations ]
- one dial set per channel, several channels side by side
- a dial change is a small delta through the channels zenka ; the renderer
  subscribes and redraws or re-renders live
- presets are snapshots of all dial positions : saved, compared, shared ; a
  setting that passed the ear keeps its statistics with it
- all inputs drive the same dials :
  1. terminal : dials drawn in the blue palette, mouse hover + wheel turns
     one [ terminal mouse reporting ], keys for fine steps
  2. touchscreen : the smaller main screen is touch capable ; on the native
     linux host or azurum [ windows does not drive it ] -- drag or circle to
     turn, two fingers for fine steps
  3. midi : controllers map to dials [ alsa sequencer ], learn mode binds a
     knob or fader by touching it and the dial together
  4. later : the floating optical faders of the psytrance brief

## the dial graph

- every dial's value over time, drawn like the psychedelic parameter graph
  of the web-browser zenka, colour by input source [ wheel, touch, midi ]
- the mind maps the shapes : a setting seen as a curve is reproduced faster
  than one remembered as numbers ; presets show as their curves too
- the graph checks the inputs by use : reversals, jumps or jitter from a
  worn wheel or a noisy fader stand out [ the web-browser graph found a
  degrading mouse wheel that reversed at random ]

## first users

- tools/rain_field.py [ /data/audio/rain/ ] : layer densities, gains,
  cutoffs, pitch range, the mod step
- the call rings \ purr renderers : lead, colour, rotation, dimming
- display-D13-collection : offset and scale per channel

## rules

- p7 config style, no json ; BMW \ AMOS checksums, no sha ; perl floor 5.32
- dial timers and repeats through <[base.interval.next]>
- calm defaults, dark violet \ blue, never a bright flash

#,,,.,.,.,,,,,,,,,...,..,,..,,,.,,.,.,..,,..,,..,,...,...,,..,,.,,,,,,.,,,,.,,
#BPIHSLZZPSKJQHRTIMYM53CODUZDQKVBSE3LEETKLY25BA4UV3XQUH3WFEFJNXS2REFTIE4Y6RRM2
#\\\|JT7OWMQITBFZ4OX56MBCAKHOASZ2R4PUHBN3XKBJ6IWSJCQPR2O \ / AMOS7 \ YOURUM ::
#\[7]EHLUJEICH63CBZ7T7BUBYP2O3R5GS7KZAHWWZJRQU643HFINJ2BY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
