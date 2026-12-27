---
name: inline-code-security-graceful
description: inline C [ ~/.7/inline-code ] security work must stay transparent and always functional for the user -- graceful layers, never a lockout
metadata:
  type: feedback
---

Taeki 2026-11-17 on RCM \ NCW [ data/md/design/INLINE-OBJECT-TRUST.md ] : the user must keep working with inline C objects transparently -- build, edit, rebuild as themselves. every security improvement is a graceful layer on an always-functional base.

**Why:** a security layer that blocks normal use gets circumvented or blocks adoption ; same line as [[warn-dont-restrict-user-choices]].

**How to apply:** strict trust only where keys are held [ signing agent, key-holding processes : pure perl or attested objects only ] ; everywhere else, a missing \ unattested \ root-owned-cache-absent object falls back [ user cache build, or pure perl ] with a WARNING, never a failure. root-owned cache \ chattr +i \ attestation = opt-in tiers that a user build never breaks. no option may leave a process unable to run.

#,,..,.,,,..,,,,,,.,,,,..,,..,...,,..,...,.,,,..,,...,...,.,,,.,.,,.,,...,,,,,
#KGVTJTL3GGPFJGX3I56VFHOYJFJXOCJ6AKIHRYEMIWOI5UDVJQTJFLN4DTHVS5R2KVE7M7R6DYIK6
#\\\|K3I2RBTEMZVKPB6S4RKFNHUCFCXLSL6OLWZDHC5GRCVCZAYRUO6 \ / AMOS7 \ YOURUM ::
#\[7]VYUJHJDJVXXQJDMPRS6J4D32IWNUYIUDEW7STK3YIIP7XMCTCOAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
