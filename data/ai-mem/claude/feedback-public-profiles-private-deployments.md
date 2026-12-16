---
name: public-profiles-private-deployments
description: public repo = reusable profiles \ templates [ layouts, configs with placeholders ] : the actual layout of existing infrastructure [ host names, serials, which host runs what ] stays private
metadata:
  type: feedback
---

owner 2026-12-15 : differentiate the two.

- public [ repo, ai-mem ] : profiles and templates that can be reused -- a disk layout, a host-build profile, a zenka setup -- even when they are used on private or production systems. names are placeholders or generic.
- private [ ~/.n/private-notes/ ] : what actually exists -- host names, disk serials, which host has which disk \ role, deployment status, purchase details.

owner 2026-12-16 : zulum and yourum are public project names, harmless. where a
text means the host itself, prefer the `srv-` labels. no history rewrite for
them. v7.ax and protocol-7.network are public domains [ protocol-7.network more
for the infrastructure, websites planned on both ]. `memory.classify <text>` tells public \ private, `~/.n/private-notes/names.txt`
holds the exceptions.

**Why:** with real deployment detail in the public repo there is no private infrastructure left, only access control. the existing layout has no reason to be public.

**How to apply:** before writing a memory file, a cfg file or a report in the repo tree, split it : the reusable part goes public as a profile with placeholders, the instance part [ names, serials, status ] goes to ~/.n/private-notes/. an index line in MEMORY.md never names a real host. extends [[public-repo-generic-network-wording]] and [[no-personal-data-in-repo-tree]].

#,,..,...,...,..,,...,.,,,...,.,.,.,.,.,.,..,,..,,...,...,.,.,,.,,,,.,...,.,,,
#Y4JRM5BSZPWEXV2MX27SYUGT3STUOTV3KND6O2I3AKTANQNKJVAJ56ATI3CN2L3J5IF7LYNMCT3I2
#\\\|NUROP3MH5RCV7YS47UW6IUCSFIIC5KA3GDVFJWR67SSKO7AH7OZ \ / AMOS7 \ YOURUM ::
#\[7]ZMIQBPLSRAV6RQNJPZ2YFEZRXPICAJERX5KVJAVZ5CWW6ZZADWCQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
