# idle render throttling : pages and the web-browser zenka step down when unseen

status : brief, not dispatched [ owner and claude, 2026-12-10 ].

## why

The web-browser zenka kept rendering the truth visualization at full rate
while nobody looked at it : about 30 % background usage, and the route curve
test in firefox ran smoother once the zenka was stopped. A kiosk window under
wslg likely never counts as hidden, so webkit's own requestAnimationFrame
throttling never starts. Anything not rendered can be invested elsewhere
[ the resource balance : background work steps down to a low resolution ].

## page side [ all animated pages, e.g. space.v7.ax\visualization.html ]

- pause the render loop on visibilitychange [ document.hidden ] and resume
  on return
- on blur \ long input idle : drop to a slow idle rate instead of full fps,
  back to full on focus or input ; the rates as CURVES entries
- a small shared helper so every visualization page uses the same rule

## zenka side [ web-browser ]

- when the window is minimised, fully covered or idle for a while : mark
  the view hidden to webkit [ check what webkit2gtk offers, e.g. hiding or
  unmapping the widget, or suspending page timers ] so its own throttling
  applies ; restore on show \ focus \ a command
- an explicit command to sleep and wake the view [ for scripted captures :
  wake, capture, sleep ]
- report the state in the zenka status line only when it changes

## check

- cpu of the zenka with the page loaded and the window hidden, before and
  after [ the 30 % should drop near idle ]
- the page resumes exactly where it was, no jump in animation state

## rules

- timers and idle detection through <[base.interval.next]>
- p7 config style, no json ; perl floor 5.32 ; lowercase comments

#,,,,,...,,..,,.,,,,,,,,,,...,..,,..,,...,,.,,..,,...,..,,...,..,,.,.,...,,.,,
#GMI5BNEYF3LDRJIP2DPFG6FKAZUWMRCCCNZXYVAIAPYWBGYNMXPOCNZN4CVU62URBFW5B3CMBELMA
#\\\|NJOV3T3WINI4H3TKDAWC4G6ZQCC4SP5SJMAURCTUVCEFJV2YDHN \ / AMOS7 \ YOURUM ::
#\[7]3MI2EDI6FS3NA46I7GEETJ2ZZJ622EG564XWVM3VEH5V3OUBTOBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
