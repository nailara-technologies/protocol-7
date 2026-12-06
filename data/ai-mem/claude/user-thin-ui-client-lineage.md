---
name: user-thin-ui-client-lineage
description: the owner built a thin ui client before : a compiled perl wxwidgets accounting frontend on windows that loaded its code from the server and spoke protocol-7, all logic on the linux backend
metadata:
  type: user
---

the owner's earlier work [ told 2026-12-06 ] : an accounting frontend for a former employer, users on windows with no patience for installing upgrades or restarting anything. the frontend was compiled perl with wxwidgets, it LOADED ITS CODE FROM THE SERVER and talked protocol-7 ; no application logic beyond controlling the ui elements and transmitting their state -- everything else ran on the linux backend.

protocol-7 already existed over 10 years at that point : the frontend was not why it was built, the pattern kept fitting it.

that frontend is NOT in the `base` branch [ it lived in the deployment forks of that time ] : do not search the repo for it.

the same pattern returns in the opencv viewer [ gtk only in a forked child, all logic in the parent, `opencv.child.reload source` updates the live window, 723708b309 ] -- see [[session-handover-interop-stall-resident-powershell]].

**How to apply:** ui code is a thin, reloadable surface : state goes over the wire, decisions stay in the zenka ; a ui change should never need the user to restart or reinstall anything. prefer live reload paths over restart instructions.

#,,..,...,,..,,..,.,.,,.,,,..,,..,,,,,...,.,.,..,,...,...,.,,,,..,.,,,,..,,..,
#KZSZLEHWHYLODTKJ3KMNEMWGI3KA7KDNJC5WBUTQ5EKT6PBX3ENLXKCW6A6Q56MWCCERU6QFYDZEC
#\\\|CA56I7GIOS33MH4EZA6VF6GBP6CIXN2K444SOLCD3EWPLKOYKXC \ / AMOS7 \ YOURUM ::
#\[7]742V7PMH6B6BJECNHZN4ZQ2ZLBHHTAGZ7L26WKARHHUV4NLE3YAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
