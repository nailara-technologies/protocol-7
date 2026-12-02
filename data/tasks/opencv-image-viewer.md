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

## slice 3 done [ 2026-12-02 ]

- added the on-demand `viewer` zenka with shared Gtk/Event integration, display-user
  privilege dropping, disabled managed restart and heartbeat, a 13-minute on-demand
  timeout and the matching `viewer-session-idle` rhythm
- added routed `attach`, `detach`, `list`, `session.set-items`, `session.show`,
  `session.sort`, `session.overlay`, `session.action` and `session.expire` commands ;
  positional scalar arguments and native request hashes reach the same session core,
  structured payloads and replies use YAML rather than JSON, and scalar replies stay
  unchanged
- requested plugins load independently after attach, with a failing plugin recorded
  only on that session ; loaded plugins remain registered for the standard
  `viewer.reload plugins` path
- host startup installs one cube-routed action hook and one guarded idle sweep ;
  repeated startup keeps the existing hook and active timer
- added the cube zenka authentication entry and generated the compile whitelist with
  `bin/dev/gen-sub-whitelist viewer` [ every public command is included ]

### slice 3 files

- `cfg/zenki/viewer/zenka.v7`, `start.cfg` and `subroutines.load-early`
- `cfg/zenki/cube/auth.zenki` [ viewer line only ]
- `src/viewer.cmd.attach`, `.detach`, `.list`, `.session.set-items`, `.session.show`,
  `.session.sort`, `.session.overlay`, `.session.action` and `.session.expire`
- `src/viewer.cmd.params`, `.reply`, `.startup`, `.idle-arm` and `.idle-tick`
- `bin/dev/tests/viewer-cmd-test.pl`

### slice 3 test results

- `perl bin/dev/tests/viewer-cmd-test.pl` : 18 passed, 0 failed
- `perl bin/dev/tests/viewer-session-test.pl` : 18 passed, 0 failed
- `perl bin/dev/tests/viewer-window-test.pl` : 13 passed, 0 failed
- `perl bin/dev/tests/opencv-viewer-test.pl` : 16 passed, 0 failed
- `bin/format-code -c` on every new `src/viewer.cmd.*` module and the new test :
  syntax valid ; the formatter still reports would-reflow notices on some files

### manual steps before a first start

- review, version and sign the new and changed files, including the generated
  whitelist and test, outside this no-sign wave ; regenerate the whitelist again if
  the command list changes
- confirm the target display, display-user permissions and Gtk3, Cairo, Glib,
  Glib::Event and YAML::XS dependencies, then deploy the cube authentication change
- start the on-demand zenka only on an explicit later request ; this slice did not
  start, restart or reload any zenka

### slice 3 live checks still needed

- attach two real sessions through cube, send native YAML item and overlay updates,
  navigate and sort both windows, detach them and check focus, image formats and
  Event/Gtk responsiveness
- press action keys and verify the owning client receives each route ; the current
  `opencv.viewer.action` module is in-process only, so routed OpenCV actions also
  need a client-owned `opencv.cmd.*` adapter and its access entry outside this scope
- request a real plugin, verify failure isolation and `viewer.reload plugins`, then
  wait through the 13-minute expiry and confirm that session windows close and no
  duplicate timer or action hook appears after module reloads

#,,..,..,,,,,,...,.,,,,,,,,,.,..,,,,.,.,,,,..,..,,...,...,.,.,...,..,,.,.,,,.,
#SC62TFVKEAWN5ZBWJUJKL7SWF3RQMQFCRBPAATXUVAFTKK2QKIAYYNZ322KEXNOWGBNKEIJN2JPNC
#\\\|XNASDKQ7WLUOJBAPB3YDDI6JC7VV24HXKREKTDNNJBGZMXOFEYZ \ / AMOS7 \ YOURUM ::
#\[7]AXKUK6AUDV4JYER7BWSTDQGR3DCYL6J44IISJONLCIZCOOW4Z4DY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
