---
name: rbind-dev-umount-takes-host-pts
description: two chroots with /dev bound at once, the first unmounted first, remove the HOST's /dev/pts : no terminal logins. bind, then --make-rslave
metadata:
  type: feedback
---

/ is mounted shared, so mounts below a bound /dev travel between host and chroots. replayed with
`unshare -m` : `mount --bind /dev` + `--bind /dev/pts` for TWO targets, the first one released
first -> the host has no /dev/pts. the same with one target and `--rbind` + `umount -R`. ssh
commands without a terminal still work, every login with one fails [ sshd : `openpty: No such
device` ], so it is noticed late.

**Why:** a build host had none any more between 2026-12-15 and 12-17, found when the owner could not log
in. which run it was is not proven, host builds and chroots by hand both ran there that day.
**How to apply:** after binding /dev : `mount --make-rslave <root>/dev` [ bin/p7-host-build does ].
afterwards check `grep devpts /proc/self/mountinfo` and one `ssh -tt`. repair :
`mount -t devpts devpts /dev/pts -o nosuid,noexec,gid=5,mode=620,ptmxmode=000`.

#,,,,,,,,,..,,.,.,,,,,,..,,,.,...,..,,,,.,..,,..,,...,...,.,.,,,.,...,...,...,
#VUARYDTHBA7CFR67DT5KPRTMED4EQEYC3ORZQUF7ASQPL67M37EZIV7O4FRUR3KQESKAFKYMHK56U
#\\\|TCMLK5ACAJTLFFI76UGODQLNNYUY4Y7N5XZUG6HLBSLENPMXP7F \ / AMOS7 \ YOURUM ::
#\[7]S5VWRPJB5T76WDJFCMKPOUXOXE3B5QKN5HLPBDPNVLJI2WIBJKCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
