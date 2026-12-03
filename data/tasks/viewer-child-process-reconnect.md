# viewer window in a forked child, reconnect with backoff

## why

2026-12-03 : an x connection loss on :0 ended the opencv zenka [ exit 1 ]
-- the viewer's gtk runs in the parent, gdk's io error handler exits the
process. v7-zenki then ended the running batch child with it.
the x side dropped its clients on a response timeout [ dunst lost :0 in
the same second ] while the host was stalled under memory pressure
[ invoke still rendering ] -- not preventable from a zenka, only
survivable : it will happen again under load. gtk 3 cannot
recover a lost display inside one process : the window must live in a
process that may die.

## shape

- the parent [ opencv, any viewer host ] keeps ALL state : sessions,
  items, current index, sort, panel-hidden, votes, overlays
  [ <viewer.sessions> as today ]
- a forked viewer child per host zenka [ like opencv.base.fork_batch_child :
  socketpair, report_child_pid, skip_atexit ] loads gtk, opens the windows,
  draws, sends keys \ actions back to the parent as commands
  [ the action hook path becomes a real route : child -> parent ]
- the parent pushes state changes to the child [ show index, set items,
  panel toggle, close ] ; the child never owns a decision

## reconnect

- child reaped : sessions with a window stay marked 'window wanted'
- restart delay from base.interval.next [ type viewer-child-restart :
  start short, x1.2, jittered cap ] ; before each start a cheap display
  probe [ xdpyinfo-like : open \ close a connection ] -- unreachable : next
  delay, no gtk start
- on start : replay every wanted session [ items, index, sort, panel,
  overlays ] ; placement from the window-place profile [ no picker ]
- level 1 : one line at loss, one at restore ; retries at level 2

## rules

- the parent never loads gtk [ also keeps forks clean : no fork after gui
  or thread libraries, see feedback-fork-after-threads-atexit-hang ]
- the on-demand hold 'viewer' stays in the parent while a window is
  wanted [ base.zenki.pause_ondemand_timeout ->( 'viewer' ) ]
- snapshot \ view-snapshot route to the child
- tests : the parent side without gtk [ state, replay, backoff ], the child
  side with the existing gtk mocks

## large lists : async, windowed, predictive [ owner 2026-12-03 ]

7 168 images [ 28 563 records ] made `view all` outlast the heartbeat : the
item list was built and replayed in one go.

- the parent keeps a LIGHT list [ checksums + sort keys ] ; details
  [ records, votes, tags, original-path checks ] are built only for a window
  around the current index, in chunks on the event loop [ never blocking ]
- the first chunk shows at once : the window opens on the first item while
  the rest is still being listed
- the child receives only the window, never the whole list
- predictive : the window leans in the browsing direction and widens with
  browsing speed [ fast PageDown \ arrow repeats ] ; stale requests behind
  the user are dropped [ newest wins ]
- the child decodes ahead : the next few images are loaded and scaled to
  the window before they are shown [ an lru of decoded pixbufs ] ; fast
  flipping may show the thumbnail first, the full image replaces it
- sort works on the light list ; a weighted random-acquire round is just
  another light list

#,,.,,..,,.,.,..,,.,.,.,,,,,.,,.,,,,,,.,.,,..,..,,...,...,.,,,...,,,.,.,.,...,
#S3IBO4JWKRVVHUYX2AFA4DEJVG6T3M4WQT7HNZ5CNWW6HBMCNSS2WMUVRXO6GFMXLYYG6PAQNYGVC
#\\\|R3KLLFV7PSUNEWGORCAO2M2ZCHIOT4YYRRCZLS2UQ55CGQ6UTVT \ / AMOS7 \ YOURUM ::
#\[7]SDBNNVJT5ZW2LZ5TRMQVZJXVJRP53CXROKVBSZHJRUZ3XHPMFICI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

## open : window-place leaks while idle [ 2026-12-03 ]

the window-place zenka grew to 3.3 GB in 4.6 h [ ~17 MB \ min while idle,
one coords request in that time ] ; the memory guard could not end it
[ answer timeout ] and killed invoke.ai instead -- a render lost twice.
after a placement the poll timer is cancelled, but Gtk3->main keeps
running inside the zenka [ Glib::Event integration ]. find the growing
path [ sample rss over a few minutes with gdb PL_curcop or Devel::Peek ],
then either fix the loop or leave Gtk3->main when no picker is open.
fixed [ same day ] : the cause was Glib::Event 0.2 itself [ ~5 KB per Event
dispatch, measured 5.5 MB \ min with one 50 ms watcher, flat with a glib
timer pumping event.once ]. base.gtk.attempt_load.glib_event now installs
that pump by default [ base.gtk.use_glib_event = 1 restores the module ] ;
window-place stays flat at 128 MB and answers. still open : the memory
guard ends a zenka that does not answer its exit request by force, instead
of killing the next grower.

#,,,.,.,,,...,...,,,.,.,.,..,,,..,,,.,.,.,.,.,..,,...,...,,.,,.,,,...,,.,,,,.,
#BXF3IXJUIDOHOOOJBXSPTEBX4SZN52CUFQOKV6O4OYPUNODQIC44BLJHYDPBMSEL6VOIW66ZZIQ3G
#\\\|CCXBI6UPVMNAMFR4L7MKOV5GWSW2UCHYL2ANER3KOFEAFYR6UCY \ / AMOS7 \ YOURUM ::
#\[7]YGAWJI2BI7A2F3FATCBBY5SGUG6EADPLCZI6FS7KJCVISC2XCCCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
guard fallback fixed [ same day ] : the "answer timeout" came from the
guard's own instance lookup at v7-zenki [ slow at 98 % ], not from the
zenka. a timed out lookup now ends the selected pid directly [ as an
unmanaged pid ] instead of deferring it ; v7-zenki restarts it.

#,,.,,,,.,.,.,,..,,,,,..,,,,.,,..,,..,,,.,...,..,,...,...,...,.,,,...,...,,,,,
#RWZHTOBXGL4JB6ZX6KXZOSKVTOBREGJTEQ7R3IEXM6T45YDAVHKOWVDAOIJB5HVYSTYFJ24ANNQEE
#\\\|3KRQT2POUSZJGNJYOMZGZV73KWWBL3IZ55WLA4RYQA5ADCLHCYU \ / AMOS7 \ YOURUM ::
#\[7]HSZNHAAKRFDIRRJP2WE5V3NYVJ5ZR6H5OPC5J642GNTHQYMTFMDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
