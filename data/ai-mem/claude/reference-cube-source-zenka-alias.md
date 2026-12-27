---
name: cube-source-zenka-alias
description: cube command access : access.users \ access.zenki allowlists are the gate ; cfg/zenki/cube/command_aliases source_zenka forwards the caller name so the target can decide itself
metadata:
  type: reference
---

- cube gates every routed command by the caller's authenticated identity against
  cfg/zenki/cube/access.users and access.zenki [ admin = `** ..*.**` wildcard ].
- extra method : a `source_zenka` alias in cfg/zenki/cube/command_aliases makes cube forward
  the source zenka name with the command, so the target zenka decides its own reply.
  safe, but Taeki [ 2026-11-22 ] : usually overkill -- access.zenki is reliable if set up
  correctly. default to access.* ; reach for source_zenka only when the reply must differ
  per caller.

#,,,,,,,.,,.,,,.,,...,...,.,,,,.,,.,.,.,,,,,,,..,,...,...,.,.,.,,,.,.,..,,,..,
#G6JLWTIPIPSOAWH43TNZXDAROVSYQVOGJK4HCSWZT3YSP6Z6LBXLILABAVXXK7ZOUD4L52AAIQQZK
#\\\|WLVHYZGJH56ET6UMJ4FX7YKTF67JKMPDVFGG4JTUXO3MEFK5BN7 \ / AMOS7 \ YOURUM ::
#\[7]4XO2E2LYVSEEV3XELTKUNPUF3ZJAFI2RT4GNJJ7E6NEUIG6E4OAQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
