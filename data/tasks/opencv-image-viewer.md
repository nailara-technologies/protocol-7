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

## slice 1 done [ 2026-12-02 ]

- added the side-effect-free session core : `viewer.init_code`, `viewer.attach`,
  `viewer.detach`, `viewer.session.set-items`, `.show`, `.sort`, `.overlay`,
  `.action` and `.expire` ; all state lives under `<viewer.*>`
- attach stores the client route and selected plugins, and derives the session id
  from `<[chk-sum.amos]>` of `name:ntime` ; init reloads preserve live sessions
- item free fields survive updates, show clamps, sort is stable and numeric when
  both compared values are numeric, overlay replaces only one item's overlay
- action returns the routed command line without sending it ; expire is an explicit
  sweep using `base.interval.next` type `viewer-session-idle`, with no timer at init
- `viewer.window.ensure` is the lazy graphical hook and currently returns false
  with `window not built yet` ; Gtk3 is not loaded by this slice
- `bin/dev/tests/viewer-session-test.pl` covers the session API, expiry and reload :
  17 passed, 0 failed

## slice 2 plan [ native window and zenka wiring ]

1. implement `viewer.window.ensure` on the first attach : lazy-load Gtk3, Cairo,
   Glib and the Event integration through the existing autoload helpers, initialize
   Gtk once, and follow `protocol-7-menu.graphical-init-lazy` plus the simpler
   guarded signal style of `window.place.open_window` ; use the host Event loop,
   never a second main loop or blocking call, and return false cleanly on failure
2. create one native window per session, stored beneath that session ; draw the
   current image, built-in rect/label overlays, free-field side panel and a dark
   violet/blue theme ; refresh after set-items, show, sort and overlay, and destroy
   the window on detach or expiry ; attach rolls back its session if window startup
   fails
3. wire keys and buttons to `viewer.session.action`, sending the returned line to
   the owning client route only in the window layer ; load requested
   `plugin.viewer.*` renderers, panels and actions with isolated failure handling
4. arm one guarded idle sweep lazily after init, with each delay still obtained
   from `base.interval.next` ; reload keeps windows and never duplicates timers,
   watchers or signal handlers
5. add `cfg/zenki/viewer/zenka.v7` and `start.cfg` : an on-demand viewer zenka,
   shared base modules, the viewer session/window modules and the same Gtk/Event
   dependencies used by protocol-7-menu and window-place ; use a 13-minute
   human-scale idle rhythm, disable managed restart and heartbeat as for other
   on-demand graphical zenki, and keep in-process loading free of zenka config
6. expose these routed commands : `viewer.attach`, `viewer.detach`,
   `viewer.session.set-items`, `viewer.session.show`, `viewer.session.sort`,
   `viewer.session.overlay`, `viewer.session.action`, `viewer.session.expire`, and
   `viewer.reload plugins` ; keep command arguments and `{ mode, data }` replies
   identical to the in-process API
7. extend the standalone test with a mocked window layer, then exercise one real
   viewer zenka with two attached sessions, overlay updates, client actions,
   detach, idle expiry and module reload before enabling the zenka configuration

## slice 2 done [ 2026-12-02 ]

- `viewer.window.ensure` lazy-loads Gtk3, Cairo, Glib and Glib::Event through
  `base.perlmod.autoload`, initializes Gtk once, logs failure and returns false ;
  no main loop is entered by the viewer
- `viewer.window.open`, `.close` and `.render` provide one guarded native window
  per session using `base.gtk.style` and the shared `window.gtk.*` helpers ;
  attach rolls back failed startup, detach and expiry close windows, and item,
  selection, sort and overlay changes queue redraws
- cairo rendering scales the current image to fit, draws class-coloured rect
  overlays with labels and scores, and shows wrapped free fields in a dark
  violet/blue side panel ; missing images leave the session usable
- arrows navigate through `viewer.session.show`, `s` cycles the union of item
  sort fields, and digits call `viewer.session.action` ; optional per-session or
  global `action-words` mappings are supported, and returned lines go only to the
  host-set `<viewer.window.action-hook>`, never directly to a client
- pure scale-fit, overlay geometry and panel text helpers stay display-free ;
  `viewer-session-test.pl` reports 18 passed and `viewer-window-test.pl` reports
  13 passed with fake gtk objects

### slice 2 live checks still needed

- on a real display verify Gtk/Glib::Event responsiveness alongside host network
  events, native focus and close behavior, image formats, resize interpolation,
  overlay text placement and side-panel readability
- exercise two windows with keyboard navigation, sort cycling and digit mappings,
  then reload modules and confirm that windows, handlers and action hooks remain
  single and attached to the correct sessions

## slice 3 plan [ viewer zenka and routed commands ]

1. add the on-demand `viewer` zenka configuration with the shared Gtk/Event
   dependencies, no managed restart or heartbeat, and the 13-minute idle rhythm
2. expose the existing attach, detach and session commands with identical
   arguments and `{ mode, data }` replies ; add plugin reload handling
3. connect the host action hook to the owning client route and load requested
   viewer plugins with per-plugin failure isolation
4. arm one guarded idle sweep lazily, then live-test two attached sessions,
   updates, actions, detach, expiry and reload before enabling the configuration

#,,,.,,..,.,,,.,,,.,,,...,...,..,,..,,.,.,..,,..,,...,...,..,,.,.,..,,..,,...,
#2X7HQYCMBJYGUUFMHKVLIGTXEDWGR2NR47AVR3CHGS535EKHJH37NCHUTTIYCBN3GRHGI6ZEIVX3U
#\\\|PMLPHLQHZN6ETSCFBWSB4LEE5ZYBOETHZ4UZMOOKAXAUOEKBSD2 \ / AMOS7 \ YOURUM ::
#\[7]5NY4F5G73FTLDBCUGZ35WZE2BPPCKOGOKCSJPKS5XFIRZGZHEAAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
