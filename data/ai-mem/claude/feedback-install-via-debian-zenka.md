---
name: install-via-debian-zenka
description: missing commands on a host [ lvm2, xxd .. ] are installed through the debian zenka, not plain apt-get over ssh
metadata:
  type: feedback
---

install a needed package on a protocol-7 host through the debian zenka, not with a direct
`apt-get install` over ssh.

**Why:** Taeki 2026-11-22, after I installed lvm2 on azurum with plain apt to read the old W520 disk.
the zenka keeps installs tracked and consistent with the profile system [ see [[sweep-src-with-remote-perl]] for host differences ].
**How to apply:** check the debian zenka's commands [ `p7c debian.commands` on the host ] and install
through it ; only fall back to apt with Taeki's ok.

#,,,,,...,,.,,,..,,,.,,,,,.,.,,..,..,,..,,,..,..,,...,...,,.,,..,,,..,.,,,,,.,
#KPZ3F4TYMBR46CDXOKM7V5R424ZTDDUGOLZ75XR62BZUJZW2X4GOLCMFCY27GJRXXNH2VH5IPPZC2
#\\\|3XXBM4IG6US7DTU4GVSELZH2HLD5E44VDAYHICFDYSPG7VHW6OK \ / AMOS7 \ YOURUM ::
#\[7]4NEJ6ADPRDYBFDKHSA5GWE4K7I7ICD6LYOKPY653UURIUQ6IEYDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
