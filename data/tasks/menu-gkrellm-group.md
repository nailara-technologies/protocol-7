# protocol-7-menu : logo and gkrellm as one group

owner's design. the logo [ protocol-7-menu window ] sits top right, gkrellm
below it, horizontally centered on it. start with reading
`src/protocol-7-menu.graphical-startup-init`, `.init_code`, the pointer-stream
modules, `bin/desktop/gkrellm-below-logo` [ the interim start script, its
placement rules stay valid ], `src/base.curve*` and how login-screen uses it,
and the X-11 zenka commands for window geometry \ move \ opacity.

## 1. mouse distance on native xorg

today the pointer comes from a windows hook through shm [ wsl ] : on native
linux the log says `pointer-stream-path : path not available` and the opacity
never changes. add a native source [ XQueryPointer, through gdk in this process :
no subprocess, no polling of another zenka ] used when that path is not
available AND no WAYLAND_DISPLAY \ wsl. it feeds the same opacity code. on
native coordinates are exact : the calibration code must not run for it. the wsl
path stays byte for byte the same in behaviour. also find out why a native host
starts the powershell zenka [ seen in the test ] : the handshake should not ask
for it where there is no windows.

## 2. gkrellm's opacity

gkrellm's toplevel gets _NET_WM_WINDOW_OPACITY [ picom runs with
detect-client-opacity ; set it where picom reads it : the client window, and say
why in the report ]. config keys beside the logo's, in zenka.v7 :
`protocol-7-menu.cfg.gkrellm.opacity.min \ max \ distance` and
`protocol-7-menu.cfg.gkrellm.follow = yes`. its own curve range within
the group distance [ distance to the nearer of the two rectangles ]. find the
window by WM_CLASS gkrellm, cheaply, re-found when it is gone. no gkrellm, no
composite manager : everything stays quiet, no log noise, no error.

## 3. moving the logo : two stages

- stage one, while dragging : gkrellm's opacity falls with the distance from
  where the drag began, reversible, down to `.drag_min = 0.13` at
  `.drag_span = 3` logo widths.
- stage two, on release : it fades on from its CURRENT opacity to 0 along a
  base.curve curve, moves unseen below the logo's new place, fades in.
  durations `.fade_out = 0.3` and `.fade_in = 0.7` s, fade out scaled by the
  opacity left.
- released less than half a logo width away : no fade out, it brightens and
  glides to its place along the curve.
- the mouse distance opacity pauses meanwhile, the fade in ends at the value the
  distance asks for at that moment : no jump, no flicker.
- grabbed again in the middle : the running fade stops, stage one goes on from
  the current opacity.
- gkrellm's place : below the logo, centered, gap 13 px. too little height below
  on that MONITOR [ not the whole virtual screen ] : left of the logo at the top.
  always inside the monitor the logo is on.
- at start of the zenka, and when gkrellm appears : place it once, without a drag.
- wsl \ weston hosts : follow only when the gkrellm window is found on the same
  x display, otherwise nothing changes there.

## structure

pure calculations [ stage one opacity, placement, fade state machine stepping
with a given time ] live in their own small modules without gtk, so a test can
drive them : `bin/test-scripts/test-menu-gkrellm-group.pl`, in the style of the
existing test scripts, also for the edge cases above. animation timer : ~25 ms
only WHILE something moves, never a permanent fast timer. new modules join
`subroutines.load-early` through `bin/dev/gen-sub-whitelist protocol-7-menu`.

call helpers by their REAL runtime names : `src/base.file.zenka_dir.write` is
`<[file.zenka_dir.write]>` [ the base. prefix is dropped for many ] -- grep how
other modules call each one, stubs in a test must use the same names, and the
test checks that every `<[name]>` used exists under that name.

## rules

lowercase comments, `[ brackets ]`, no ` ; ` in log text, perl 5.32 floor,
`bin/format-code -c <file>` clean. do NOT sign, stage, commit, git restore \
checkout \ stash, start, stop or reload zenki. leave signature lines alone, touch
no other files. finish with a short report : what changed, what only a real
display can show, open doubts.

#,,,.,.,,,,..,,.,,.,,,.,,,.,.,.,.,...,,,,,,.,,..,,...,..,,...,.,,,..,,.,.,,..,
#HVFIBTWGSJLVC7J4SZTW65SN367SS4QFD22KOBEYYJEF25TR745DLXSZVI5NBUSHNVWODGEMAEXUG
#\\\|ASB3FZWDVZER5JQWOPWLRKJUSE7JWWVVYOMUR6KGV37REMNTP5D \ / AMOS7 \ YOURUM ::
#\[7]SHV64RRPTKGBBVHXZJ2ERIJSI7RV2ESLHBJTEXNQIEQGSR4DRSDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
