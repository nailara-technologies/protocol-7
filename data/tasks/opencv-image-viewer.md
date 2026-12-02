# viewer zenka : generic image viewer with attachable sessions

status : IDEA 2026-12-02 -- owner : generic, attachable, fast and native ; nothing built.
opencv is the first client, more zenki will attach [ invoke-web renders, vision-batch,
image-quality, character ring ]

## shape [ proposed ]

- own zenka `viewer` [ on-demand ], owns the native window [ gtk3 + cairo, as
  protocol-7-gtk3 ] -- clients never draw, they describe
- a client zenka ATTACHES a session : `viewer.attach <session-name>` -> session id
  - the session holds : an item list [ image path + its overlay ], the current index,
    a sort field, the client route for actions
  - overlay = native entries : rect x y w h, label, score, colour class ; free fields
    [ metrics, tags ] shown as a side panel
- client -> viewer : `viewer.session.set-items`, `.show <index>`, `.sort <field>`,
  `.overlay <index>` [ update one item ]
- viewer -> client : user actions routed back to the owning zenka by the session's
  route [ `opencv.viewer.action <session> <item> tag-set <tag-id>` ] -- the client
  decides what an action means, the viewer stays generic
- several sessions at once, one window per session or tabs [ open ]
- a session ends on detach, on client disconnect, or idle timeout via base.interval.next

## plugins [ owner 2026-12-02 ]

the viewer grows through the plugin system, the session protocol stays fixed :
- plugin.viewer.* through plugins.load, `viewer.reload plugins` without a restart
- overlay renderers [ rects + labels built in ; landmarks, masks, ring layout as plugins ]
- side panels [ metrics, tag tree, histogram ]
- actions [ keys \ buttons ], still routed back to the client zenka
- a session names the plugins it needs at attach, only those load
- safety : a plugin failing to load disables itself only, never the viewer or a session ;
  plugins reach client data only through the session

## in-process use [ owner 2026-12-02 ]

the viewer.* modules stay safe to load inside any zenka, not only the viewer zenka :
- namespace : all state under <viewer.*>, as every module family does -- nothing in the
  host zenka's other branches
- init_code safe : no side effects at load or init, gtk \ cairo load on the first attach
  [ as opencv.python.ensure ]
- reload safe : a reload keeps live sessions and windows, never adds a second watcher \
  timer \ signal handler [ re-arm only when $reinit, check before adding ]
- gtk : solved already -- several zenki run gtk with a responsive Event loop. follow
  protocol-7-menu [ graphical-init-lazy, graphical-main-loop, graphical-window-init ],
  the window-place zenka [ window.place.* + shared window.gtk.* helpers ] as the simpler
  one in style, web-browser for the complex case ; no own
  gtk scheme. fluid animation, should it be needed : the ticker zenka [ gtk3, text ]
- the same session api either way : a local call when loaded in-process, a routed command
  through the viewer zenka otherwise -- the client code does not change
- the host zenka's event loop drives the window [ no own loop, no blocking ]
- a failure to start the window returns false to the attach, the host zenka goes on

## open

- window per session vs one window with tabs
- remote viewing later : the same session commands over a web surface [ httpd ]
- dark violet \ blue theme by default [ screen brightness ]

#,,,.,,..,,.,,.,.,,,.,...,,..,,,.,,,.,,,.,,..,..,,...,...,,.,,,,.,.,,,.,.,.,.,
#KLUYXOUCM4KKUQ2WX3SLWCQEEBAWJDLSTELIWGRIYWCLQF7JWEWIZKC6V3QZPFHNFR43QYHSK7H5I
#\\\|HXJW3CLFV6WVFEAMBVXK3ABTDYKFVPP346UZB7VYK3M6X6YD44P \ / AMOS7 \ YOURUM ::
#\[7]LUPKJI5EYFAFZVEVCOQUVLATPWPTIWR6HO4YKP4V6OZAJWHLBABI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
