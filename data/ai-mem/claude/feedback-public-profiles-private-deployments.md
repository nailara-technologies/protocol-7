---
name: public-profiles-private-deployments
description: public repo = reusable profiles \ templates [ layouts, configs with placeholders ] : the actual layout of existing infrastructure [ host names, serials, which host runs what ] stays private
metadata:
  type: feedback
---

owner 2026-12-15 : differentiate the two.

- public [ repo, ai-mem ] : profiles and templates that can be reused -- a disk layout, a host-build profile, a zenka setup -- even when they are used on private or production systems. names are placeholders or generic.
- private [ ~/.n/private-notes/ ] : what actually exists -- host names, disk serials, which host has which disk \ role, deployment status, purchase details.

**Why:** with real deployment detail in the public repo there is no private infrastructure left, only access control. the existing layout has no reason to be public.

**How to apply:** before writing a memory file, a cfg file or a report in the repo tree, split it : the reusable part goes public as a profile with placeholders, the instance part [ names, serials, status ] goes to ~/.n/private-notes/. an index line in MEMORY.md never names a real host. extends [[public-repo-generic-network-wording]] and [[no-personal-data-in-repo-tree]].

#,,,,,,.,,,..,..,,...,...,,,.,...,,,.,..,,,,.,..,,...,...,.,.,,.,,,,.,.,.,,,,,
#GDWDBE5EN6I5UNYSNOKQ6ESA7WOL2Q5UGMDVDKAFYVBQWCPCRJNZ4RAQZ76PUWH5XSMS5RDLMQQG2
#\\\|6P35S3MN5J2MQESHVIGBDXTRUSPFDC2VGIE42HLMCYT2IEKHCZC \ / AMOS7 \ YOURUM ::
#\[7]R6ULYN2ZN6LPC7FHNTNTTW2YUVGY72UXLQHXIDMSSTS3I4FPLGCY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
