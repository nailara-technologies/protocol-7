---
name: main-standby-disk-alternation
description: owner design 2026-12-19 : two complete bootable disks per laptop, standby upgraded in the background, roles alternate, never upgrade the running system
metadata:
  type: project
---

two-disk laptops [ first : the X220T ] keep one main disk and one standby disk, each complete [ efi, root_a \ root_b, swap, /data ] and bootable alone.

- the standby is upgraded in the background, never the running system ; roles alternate at reboot, a failed boot falls back to the untouched other disk
- root_b on the main disk stays free for reinstalls \ experiments : the internal disk is never experimental
- data redundancy through n7fs replicas [ the other disk + holders ], not raid [ different sizes, raid is no backup ]
- different vg names per disk [ e.g. <host>_sys ], names pass bin/is-true + bin/harmony [[names-pass-is-true-harmony]]

**Why:** a whole-disk failure must not take the machine down, and upgrades must never risk the running system.

- the upgraded standby is boot-tested in KVM [ qemu -snapshot ] while the main runs, promoted only after a clean boot + session [ hardware specifics : wlan, tlp, checked at the first real boot ]

- for users as transparent as possible : at most a small styled progress element, details only on request ; the role swap rides the normal next reboot, a message only when the test boot failed

- phases : download first through the osf-cache zenka [ peers hold the apt caches, segmented merkle-verified fetch, resumable ], a fast apply ; or upgrade + test once and copy the tested root to the other partition \\ same-kind hosts [ checksummed ]

**How to apply:** layouts for such hosts give each disk its own complete system ; a later p7 job upgrades the standby disk [ mount, chroot apt, grub entry, verify ] plus a boot-order switch.

#,,..,,.,,.,,,.,.,.,,,,,.,,,.,.,.,...,,,,,..,,..,,...,.,.,,..,,,,,,.,,.,.,,,.,
#WG2RJ2WKFXRGB6H66VFEBV4ZJVRQS4KITU2PCZU5PXDJSOWFS5PAERDO3C6JQ2LJ4HCVJXTCQPDXY
#\\\|VLCXUULI4SZYOZWYYIVX6I3DSRYZPKRKYFJFOV37A2XRQC4SFNQ \ / AMOS7 \ YOURUM ::
#\[7]J6FCEBDDZ7DX6N4DLDS4IAJZFE3BJUU3ZAHAOUBVKH352VHORCBA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
