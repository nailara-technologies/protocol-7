# p7-deps : host facts and conditional profile entries

status : design only [ 2026-11-30 ] -- after the laptop installs, before raspberry

## the gap

`.deps/profiles.yaml` knows `includes apt cpan cpan_fallback assets description
host_power` : every host installs the same list. X11-Desktop pulls `xorg xinit
xserver-xorg-legacy` on wsl [ wslg is the display ], and the gpu distinction
[ nvidia \ intel ] lives only at runtime [ X-11.init_code picks the monitor
tool, the wsl nvidia-smi since 2026-11-30 ].

`detect-hw` already reads the evidence [ kernel log, firmware, pci \ cpu ids ]
but only ADDS a `hw-<name>` profile -- it cannot exclude or choose.

## direction

- host facts, one place : `wsl`, `gpu` [ nvidia intel vc4 none ], `arch`
  [ amd64 arm64 armhf ], `virt`, `laptop` -- from the detect-hw probes,
  cached beside the check cache
- per entry conditions in the existing comment-free form, e.g.
    - xorg                    [ not : wsl ]
    - nvidia-smi | intel-gpu-tools   [ by : gpu ]
  parsed by read_profile_file, unknown conditions = entry kept + a warning
  [ never silently dropped ]
- check \ status \ install \ repair-after-perl all read the same filtered view
- raspberry : arm packages, vc4 \ v3d gpu tools, X-11 monitor path for them

## already done

- repair-after-perl rebuilds only modules that stopped loading [ no apt lists,
  no assets ] : an upgrade never adds what the host never had

## done [ 2026-12-02 ]

- `AMOS7::deps::hw_detect::host_facts` : wsl [ yes no ], gpu [ nvidia intel
  amd vc4 none -- pci display class, the wsl nvidia-smi, the drm driver on arm ],
  arch [ dpkg, else uname -m ], virt [ systemd-detect-virt, else unknown ],
  laptop [ battery or portable chassis type ] -- same injectable root \ run
- bin/p7-deps : facts probed once per run, kept in `.deps/cache/host.facts`
  as `key = value` lines [ rewritten only on change, clear-cache removes it ],
  `bin/p7-deps host` shows them
- read_profile_file parses a trailing `[ not : a b ]` \ `[ only : gpu=nvidia ]`
  per entry [ before the # comment ] : a term is a fact [ = yes ] or
  fact=value, any term holding decides. an unknown kind or fact keeps the entry
  with one warning per file on STDERR. excluded entries land in the profile's
  `excluded` list, check prints them as a `host excluded` row
- check \ status \ install \ repair-after-perl all go through load_profiles ->
  read_profile_file : one filtered view
- .deps/profiles.yaml : xorg xinit xserver-xorg-legacy carry `[ not : wsl ]`
- `by : gpu` alternatives [ `a | b` ] are not implemented : today such a
  condition warns and keeps the entry as written

still needs a live test :
- a native linux host [ wsl = no ] : check X11-Desktop lists xorg again
- raspberry : gpu = vc4 and arch = arm64 \ armhf from the real probes
- a laptop : battery \ chassis detection
- install as root writes host.facts into the cache dir [ owner of the file ]
- test-p7-deps-output.pl : 2 help checks fail, the same at HEAD [ not from this ]

#,,..,,..,,.,,,..,.,.,,,.,,,,,..,,,..,...,,,,,..,,...,..,,,,.,,,.,...,...,,,.,
#JXGMDMAG4RGFN2PX62K2AKD7YFGG3A3MWXYTMPUIGWAJVVHBN2A4AZMD22DX6QGCP3T6V47DWWPIU
#\\\|KEQQ45RHGNRB2YAQNHE5YNO3QKG6A3KV4EZJNSZET646WBBOO7F \ / AMOS7 \ YOURUM ::
#\[7]A2XMOVM3S6PN7MYEA2JX5IRJ7EO3WEZ5EPDKFS3KMQ2S3F7HEMCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
