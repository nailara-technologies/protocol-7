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

**Why:** a build host had none any more between 2026-12-15 and 12-17, found when Taeki could not log
in. which run it was is not proven, host builds and chroots by hand both ran there that day.
**How to apply:** after binding /dev : `mount --make-rslave <root>/dev` [ bin/p7-host-build does ].
afterwards check `grep devpts /proc/self/mountinfo` and one `ssh -tt`. repair :
`mount -t devpts devpts /dev/pts -o nosuid,noexec,gid=5,mode=620,ptmxmode=000`.

#,,,,,,.,,.,,,.,.,,,,,.,,,,,.,...,,,,,...,,,,,..,,...,...,,..,..,,..,,,.,,.,,,
#5TAI6HBDL6UZLVSLYDIRNTY4FAPIWN6HDKNDZLUNP76XGKOV3KEKZVOLG35OGLIO6YSBSXWM4BUJC
#\\\|H32D62ZBJVW47P3Z43DAJPNTDQMUCTQWCKERGDGV45CURQL6FNW \ / AMOS7 \ YOURUM ::
#\[7]CVH4VAOS54BEAHSIKLTOEXGOWS3RJMQDQQLKM62TO2NRBD4EP4DI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
