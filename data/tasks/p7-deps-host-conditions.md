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

#,,.,,,,,,..,,.,,,.,,,.,,,...,,.,,...,.,,,,.,,..,,...,...,.,,,..,,,.,,,.,,...,
#GXQPEOGJOWPD7FYXVYTIMG4QYY3VMO3LEGDKTJQM3MX2KQIDCIKZ2LW4EKWNRDYBKXAPHPXOFLFVM
#\\\|NYJUDK6ZWNRO54BCWPNCOPIV5MZ3YVTNMMWNMEDSA27NUPRSE6Y \ / AMOS7 \ YOURUM ::
#\[7]3QQ6YIJ7M4MMCF24GR3RA5PFVWDFSFSSXQRH6P75GJDRF5DQFQAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
