---
name: session-handover-lease-temp-perl-dunst
description: 2026-11-30 pm : idle lease ping-pong, gpu temp [ wsl nvidia-smi ], perl 5.42 -> 5.44 repair in p7-deps, libgit2 server build cause, dunst on the widest screen, phantom invoke-web recovery
metadata:
  type: project
---

continues [[session-handover-invoke-reclaim-yield-resume]]. commits, none pushed :
9de42d38eb 2d8518a512 273934e7ca f8a50a04f3. all live [ reloads \ restarts done ].

## fixed

- invoke-web idle lease ping-pong : a handover unload set handover_waiting, the
  processor poll requested the lease back without queued work and preempted
  coding every cycle -- now only queued work asks back [ processor_reply ]
- gpu temp gone : apt nvidia-driver-cuda 620.70 put /usr/bin/nvidia-smi ahead of
  the wsl one, the windows kmd is 616.92 -> temperature.gpu '[Invalid Argument]'
  [ the table still showed it ]. X-11 prefers /usr/lib/wsl/lib/nvidia-smi ; a
  feed answering [Invalid Argument] moves to nvidia-smi.exe, a linux recheck on
  base.interval [ type gpu-metric-recheck ] moves it back
- perl 5.42 -> 5.44 [ dist-upgrade ] : p7-deps repair-after-perl rebuilds what no
  longer loads [ old version dirs found beside the new, load test in a fresh
  /usr/bin/perl, broken modules only -- no apt lists ] ; dist-upgrade hands over
  to it ; nothing recorded -> minimal. v7-zenki.sys_deps.probe re-checks with the
  system perl when its own is older [ false 'missing deps' for screen-setup ]
- Git::Native 'not built on servers' was a missing build dep : Alien::Libgit2
  cmake needs libssh2-1-dev [ verified on srv-V, now installed there ]. profile
  coding -> libgit2, out of extended [ nothing calls git.native.open ; the git
  zenka is a shell : 3 modules, no cmd.* ] -- note in cfg/zenki/git/zenka.v7
- dunst on the beamer : wslg weston has no zwlr_layer_shell_v1, on wayland the
  compositor picks the screen [ the first rdp output ] and follow = mouse gets no
  pointer. dunst.startup : wayland only with layer-shell, else x11 + monitor =
  widest screen in /tmp/protocol-7-dunst/dunstrc
- invoke-web : config key invoke-web.recover.lease_grace created
  <invoke-web.recover> [ no kind ] on every start since c752794757 -> requeue ran
  on plain starts ; now invoke-web.cfg.recover_lease_grace
- v7-zenki.cleanup_temp_paths : stat undef -> cando crash broke restart replies
- 7 files base.log with format + values -> base.logs [ [[base-log-format-auto-fixable]] ]
- nessus deps/os bin \ deb were empty files [ 2bf683b189 ] -> directories

## open

- windows update downloading [ 57 % ], reboot after : check X-11 temp feed
  [ linux side, no .exe fallback ] and dunst on the widest screen
- design only : data/tasks/p7-deps-host-conditions.md [ host facts, conditional
  profile entries ; after the laptops, before raspberry ]
- git.native.open : keep for native reads in the git zenka [ owner ], unused today
- ssd [ kompaktbrief ] stuck after logistikzentrum offenburg 26.11. -- seller claim if not here midweek

#,,.,,..,,,.,,,.,,..,,..,,...,..,,..,,...,,.,,..,,...,...,...,..,,..,,,,.,,,.,
#23DYC3OMW4WTJP7DUPH47HELWZLO47QCQTB4S4U7WYFK3E6AN3Z5F4KFQLTDYL3OAKQD7OBXTXD5K
#\\\|PMJ4WOMYZCXGCGD3PPU43OADL46QRDO4LBLZ2BYNWJJAGGZXWBA \ / AMOS7 \ YOURUM ::
#\[7]RJ6DH6ZSYIWL5KDPHSBO6EV6ZNR6RNUPQI4SZKXGTJLRC7D2TUCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
