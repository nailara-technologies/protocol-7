---
name: user-thin-ui-client-lineage
description: the owner built a thin ui client before : a compiled perl wxwidgets accounting frontend on windows that loaded its code from the server and spoke protocol-7, all logic on the linux backend
metadata:
  type: user
---

the owner's earlier work [ told 2026-12-06 ] : an accounting frontend for a former employer, users on windows with no patience for installing upgrades or restarting anything. the frontend was compiled perl with wxwidgets, it LOADED ITS CODE FROM THE SERVER and talked protocol-7 ; no application logic beyond controlling the ui elements and transmitting their state -- everything else ran on the linux backend.
it also had a TEXT version for the it manager : the [+] button in TerminatorX was wired to spawn a new instance in a new tab per press.

protocol-7 already existed over 10 years at that point : the frontend was not why it was built, the pattern kept fitting it.

a second appliance type for the same employer : old DOS software needing btrieve and IPX networking, virtualized with KVM on a server ; raspberry pis took a session from the VM pool per VNC -- all components ran protocol-7 too.

neither is in the `base` branch [ both lived in the deployment forks of that time ] : do not search the repo for them.

the same pattern returns in the opencv viewer [ gtk only in a forked child, all logic in the parent, `opencv.child.reload source` updates the live window, 723708b309 ] -- see [[session-handover-interop-stall-resident-powershell]].

**How to apply:** ui code is a thin, reloadable surface : state goes over the wire, decisions stay in the zenka ; a ui change should never need the user to restart or reinstall anything. prefer live reload paths over restart instructions.

#,,,.,...,,.,,..,,...,,.,,,..,,,.,.,.,..,,,,.,..,,...,...,..,,,..,..,,,,,,.,.,
#2HEVVI2ELXXJBZY6LUOSYF5HDOPDU463MX6XNSQEDGAGPJVC52PBNJBO4WTB6TLTI6554GYSXBDOQ
#\\\|MVAV2G33MPNP244HLQFOJMQCX4LIZKC4NHDD76ERMTQXG5M2FA5 \ / AMOS7 \ YOURUM ::
#\[7]RJ7BDZJXJXN67HNGOC4J6F3L6SYT3VXJOZUAHP75NVSSF3FQ6QCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
