---
name: zenka-paths-via-check-zenka-paths
description: a zenka's data \ etc dirs come from base.path-set-up.check-zenka-paths in init_code, never a manual make_path
metadata:
  type: feedback
---

a zenka that writes under its data dir calls `<[base.path-set-up.check-zenka-paths]>->( TRUE, <mode> )` at the top of its init_code [ example src/window.place.init_code ] : it creates the dir with the zenka user as Taeki and fixes the mode. args : create subdir, dir mode, create etc, etc mode, sub directory, recursive.

**Why:** 2026-12-13 content.index.save failed, /var/protocol-7/content did not exist ; Taeki pointed to the routine over a hand-made make_path [ acquire.init_code still uses make_path ].
**How to apply:** new file-writing zenka code : check its init_code calls the routine, put it in every brief that adds a save.

#,,,.,..,,,,,,...,...,,..,..,,,,,,.,.,,..,,,,,..,,...,...,,.,,,,,,.,.,...,..,,
#7NOMLKSSEO7KMSBXQLPWZUJ3F5GG632FT65TGSZF4YHLLMKNWQRAVKH5X33SJDEM2GP6AIX7NZT26
#\\\|O4BYGEYXHGLUKD6RSBCRRG3T3WMYIHMFWZ6ZTNN5KQI7RVPEYQA \ / AMOS7 \ YOURUM ::
#\[7]3I4BSH2HTVT2MULSMXZASGFNT3DXAFWJ75RUD5MGT7YI2WJDBODQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
