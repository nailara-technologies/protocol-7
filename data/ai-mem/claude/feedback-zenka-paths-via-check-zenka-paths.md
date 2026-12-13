---
name: zenka-paths-via-check-zenka-paths
description: a zenka's data \ etc dirs come from base.path-set-up.check-zenka-paths in init_code, never a manual make_path
metadata:
  type: feedback
---

a zenka that writes under its data dir calls `<[base.path-set-up.check-zenka-paths]>->( TRUE, <mode> )` at the top of its init_code [ example src/window.place.init_code ] : it creates the dir with the zenka user as owner and fixes the mode. args : create subdir, dir mode, create etc, etc mode, sub directory, recursive.

**Why:** 2026-12-13 content.index.save failed, /var/protocol-7/content did not exist ; owner pointed to the routine over a hand-made make_path [ acquire.init_code still uses make_path ].
**How to apply:** new file-writing zenka code : check its init_code calls the routine, put it in every brief that adds a save.

#,,,.,,,,,...,,..,,.,,.,.,,,,,...,,,,,,,,,,.,,..,,...,...,,..,,.,,.,,,...,.,,,
#XO374FD4XGBVLGHCWCMIPM7WP3ZS7PYVMLLF5T4R642HCUGNENZML2YE5ZBZTKO75VDDCHX7QUKE2
#\\\|OTYDMAMKPTJSBB7XQSLNC6HUS4IDR2FAA2JF4TK36YFADQSDY3V \ / AMOS7 \ YOURUM ::
#\[7]XOPJQ2B4HDMJI2EM44U6BDEXYUBPBUJXTWDFFDE7WLUCOUGJ46CI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
