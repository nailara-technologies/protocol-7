# small always-on host [ raspberry pi class, arm64, little ram ]

a reproducible set-up for a small host that stays on : it routes, holds credentials, exits for the proxy and wakes the larger hosts. host names here are examples [ `host-a` = the small host, `host-b` = a build machine of the same architecture, `host-c` = a machine to wake ].

## what runs

| zenka | how | why |
|---|---|---|
| cube, v7-zenki, p7-log, system | always | the server base [ profile `minimal` ] |
| proxy [ transport co-loaded ] | always | one process for both |
| cred-mesh | always | slot holder for proxy \ transport credentials |
| power | on demand [ idle end 33 s ] | wake-on-lan to other hosts |

nothing graphical, no models, no coding \ llm \ whisper \ opencv, no x11 stack.

measured on a development machine [ amd64, 2026-12-22, `bin/dev/p7-measure-set` ] : 98 - 115 MB resident per running base zenka, ~430 MB for cube + v7-zenki + p7-log + system. compile 1 - 2 s for proxy \ cred-mesh \ power, 4 - 7 s for cube \ v7-zenki \ system [ their last real starts ]. expect the whole set near 700 MB on amd64 : a 1 GB board is tight, 2 GB or more is comfortable. run the measure on the device itself once it is up and keep the numbers in the host's private notes.

## install [ debian arm64 ]

1. debian bookworm or later arm64, a user with sudo, network.
2. the tree : `git clone <repo> /usr/local/protocol-7` [ or the path the service unit uses ].
3. dependencies :
   ```bash
   bin/p7-deps install always-on-small    # includes minimal
   bin/p7-deps                            # verify : every module loads
   ```
   the debian packages carry the native modules [ Event, IO::AIO, YAML::XS, CryptX, Compress::Raw::Lzma, IO::Socket::SSL .. ]. `Crypt::Curve25519`, `Crypt::Ed25519` and `Digest::BMW` have no debian package : they build with gcc from `minimal`.
4. service, as root : `bin/p7-deps install-service`, then `enable-service`. none of them starts anything.
5. start set, in `/etc/protocol-7/host-config/v7-zenki.cfg` :
   ```
   load.start_setup = always-on-small
   ```
   [ `cfg/zenki/v7-zenki/start-set-up.always-on-small` ]. a host below `v7-zenki.cfg.lowram_mb` keeps it, there is no `-lowram` variant of this set.
6. start the service, then `p7c list sessions` [ cube ] and `bin/dev/p7-measure-set` on the host.

## prebuilt native modules [ build once, copy ]

a small board compiles slowly and a compiler on a shelf device is one more thing to keep updated. build on `host-b` [ same architecture, same debian release, same perl version ] :

```bash
bin/p7-deps install always-on-small          # on host-b
perl -V:version -V:archname                  # note both
perl -V:installsitearch -V:installsitelib    # cpanm runs as root : the site dirs
tar -czf native-arm64.tgz /usr/local/lib/aarch64-linux-gnu/perl /usr/local/share/perl
```

copy `native-arm64.tgz` to `host-a`, unpack at / [ `tar -C / -xzf` ], then `bin/p7-deps` to verify. perl version and archname must match exactly, otherwise the XS modules refuse to load. gcc can be removed from `host-a` afterwards, but `Inline::C` [ AMOS7::INLINE ] compiles at first use : start every zenka once before removing it.

## cred-mesh notes

- the key holder child starts as root before `root.drop_privs` : the service must start as root on `host-a`, as the unit from `install-service` does.
- `fabric.secret` is plaintext, mode 0600. on a device that can be lifted off a shelf this is the weakest point : full disk encryption with a key not stored on the device, or no real slots on that host until the unattended key question [ CREDENTIAL-LAYERS open question 1 ] is answered.
- approvals : the graphical path [ protocol-7-menu dialogs ] does not exist headless. use the console `approve` fallback over `p7c` \ `:::` from an owner session [ scenario 6 of the fabric doc -- untested on a headless host ].

## wake-on-lan from host-a

the power zenka sends magic packets on every candidate network at once and repeats them a few rounds [ `power.cfg.wake_repeats`, interval type `wake-fallback` ] :

```bash
:: power.add-wol-device host-c aa:bb:cc:dd:ee:ff eth0    # once, iface optional
:: power.wake host-c
```

from another host through `host-a` : `::: host-a power.wake host-c`. the target needs wake-on-lan enabled in firmware and on its interface [ on that host `bin/p7-deps host-power suspending` keeps WakeOnLan persistent ].

## not yet

- the measured numbers are from amd64 : arm64 numbers come from the first real device.
- proxy : the 7 s blocking direct connect and the blocking key holder read stall one loop, felt first on a small host serving several clients.

#,,.,,,.,,,,.,.,,,.,,,..,,,,,,.,.,..,,.,,,,,,,..,,...,...,,..,..,,,.,,.,,,,.,,
#FDXHTTWT7ICZ5XOIXDMFHR6WF7Q3JGLJA52NHCDLANZHG55FT7MS2DDA2WRST4F435GEFW3Q35424
#\\\|6M5VNYSBRWFEGODQ4MQGSV4AD53233NV224ONAZUOKUQGHIHPY7 \ / AMOS7 \ YOURUM ::
#\[7]NSOURY2TH4WQHNRNEBVRQMW5B25HTHIKAI5WNWS2ZYKWX23THQBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
